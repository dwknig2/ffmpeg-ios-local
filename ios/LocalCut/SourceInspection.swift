import Foundation

enum SourceInspection {
    static let entries = [
        "format=format_name,start_time,duration",
        "stream=index,codec_type,codec_name,profile,width,height,pix_fmt,bits_per_raw_sample,avg_frame_rate,r_frame_rate,time_base,start_pts,duration_ts,color_primaries,color_transfer,color_space,color_range,channels,channel_layout,sample_rate",
        "stream_side_data=side_data_type,rotation,red_x,red_y,green_x,green_y,blue_x,blue_y,white_point_x,white_point_y,min_luminance,max_luminance,max_content,max_average,dv_profile,dv_level",
        "packet=stream_index,pts,dts,duration"
    ].joined(separator: ":")

    @MainActor
    static func read(_ url: URL, selection: MediaSelection) async throws -> SourceDescriptor {
        let measurementStart = ProcessInfo.processInfo.systemUptime
        defer { PerformanceSample.logDuration("source metadata", from: measurementStart) }
        guard url.isFileURL else { throw StudioError.message("Expected a local import.") }
        let revision = try RenderJob.Revision(source: url)
        let runner = NativeFFmpegRunner(.probe)
        let service = FFmpegService(runner: runner)
        try await service.execute(["-v", "error", "-protocol_whitelist", "file",
                                   "-read_intervals", "%+#512", "-show_entries", entries,
                                   "-of", "json", "-i", url.path])
        guard let data = runner.data else { throw StudioError.message("Source inspection unavailable.") }
        let colorRunner = NativeFFmpegRunner(.probe)
        let colorService = FFmpegService(runner: colorRunner)
        try await colorService.execute(["-v", "error", "-protocol_whitelist", "file", "-read_intervals", "%+#32",
            "-show_entries", "stream=index:frame=stream_index:frame_side_data=side_data_type,red_x,red_y,green_x,green_y,blue_x,blue_y,white_point_x,white_point_y,min_luminance,max_luminance,max_content,max_average,dv_profile,dv_level",
            "-of", "json", "-i", url.path])
        let frameData = colorRunner.data
        let descriptor = try await Task.detached(priority: .utility) {
            guard var root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw StudioError.message("Invalid source inspection document.") }
            if let frameData, let frames = (try JSONSerialization.jsonObject(with: frameData) as? [String: Any])?["frames"] as? [[String: Any]],
               var streams = root["streams"] as? [[String: Any]] {
                for index in streams.indices {
                    let id = streams[index]["index"] as? Int
                    if let frame = frames.first(where: { ($0["stream_index"] as? Int) == id && $0["side_data_list"] != nil }) {
                        let existing = streams[index]["side_data_list"] as? [[String: Any]] ?? []
                        streams[index]["side_data_list"] = existing + (frame["side_data_list"] as? [[String: Any]] ?? [])
                    }
                }
                root["streams"] = streams
            }
            return try SourceDescriptor(data: JSONSerialization.data(withJSONObject: root), selection: selection, revision: revision)
        }.value
        try Task.checkCancellation()
        guard try RenderJob.Revision(source: url) == revision else {
            throw StudioError.message("Source changed during inspection.")
        }
        return descriptor
    }
}

extension SourceInspection {
    /// FFprobe writes decoded-frame records directly to an owned temporary file.
    /// No complete frame/timestamp array or verbose probe output is retained in RAM.
    @MainActor
    static func analyzeFrames(_ url: URL, timeline: TimelinePass? = nil, inspecting: SourceDescriptor? = nil) async throws -> [Int: CadenceEvidence] {
        let report = FileManager.default.temporaryDirectory.appendingPathComponent("lcut-frames-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: report) }
        let scan = RenderTrace.current?.monitorScan(report)
        defer { scan?.cancel() }
        let service = FFmpegService(runner: NativeFFmpegRunner(.scan))
        try await service.execute(["-v", "error", "-protocol_whitelist", "file", "-i", url.path,
            "-show_frames", "-show_entries", "frame=stream_index,pts,pkt_dts,duration,color_transfer,color_primaries,color_space,color_range,pix_fmt:frame_side_data=side_data_type,red_x,red_y,green_x,green_y,blue_x,blue_y,white_point_x,white_point_y,min_luminance,max_luminance,max_content,max_average", "-of", "compact=p=0:nk=0", "-o", report.path])
        scan?.cancel()
        try Task.checkCancellation()
        RenderTrace.current?.native("Parsing decoded frame records")
        let trace = RenderTrace.current
        let parsing = Task.detached(priority: .utility) {
            let result = try parseFrames(report, timeline: timeline, inspecting: inspecting)
            if let trace {
                let bytes = PerformanceSample.temporaryBytes(timeline?.job.stagingDirectory, report: report)
                await trace.observeStorage(bytes)
            }
            return result
        }
        return try await withTaskCancellationHandler { try await parsing.value } onCancel: { parsing.cancel() }
    }

    static func parseFrames(_ url: URL, timeline: TimelinePass? = nil, inspecting: SourceDescriptor? = nil) throws -> [Int: CadenceEvidence] {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let cursor = try timeline.map { try TimelinePass.Cursor($0) }
        var pending = Data(), summaries: [Int: CadenceEvidence] = [:]
        let inspectedVideo = (timeline?.descriptor ?? inspecting)?.video
        func consume(_ data: Data) throws {
            let line = String(decoding: data, as: UTF8.self)
            let pairs = line.split(separator: "|").compactMap { part -> (String, String)? in
                let values = part.split(separator: "=", maxSplits: 1)
                return values.count == 2 ? (String(values[0]), String(values[1])) : nil
            }
            let fields = Dictionary(pairs, uniquingKeysWith: { _, last in last })
            if inspectedVideo != nil, pairs.contains(where: { key, value in
                key == "side_data_type" && ["dovi", "dolby", "2094", "dynamic hdr"].contains(where: value.lowercased().contains)
            }) {
                throw StudioError.message("Dynamic HDR processing is unsupported.")
            }
            if let inspectedVideo {
                try TimelinePass.Cursor.checkColor(fields, video: inspectedVideo)
            }
            guard let raw = fields["stream_index"], let stream = Int(raw), stream >= 0, stream < 1024 else { return }
            if let cursor, stream == cursor.pass.descriptor.video?.index, let pts = fields["pts"].flatMap(Int64.init) {
                try cursor.consume(pts)
            }
            var summary = summaries[stream] ?? CadenceEvidence(scope: .decodedWholeStream)
            summary.consume(pts: fields["pts"].flatMap(Int64.init), dts: fields["pkt_dts"].flatMap(Int64.init), duration: fields["duration"].flatMap(Int64.init))
            summaries[stream] = summary
        }
        while let data = try handle.read(upToCount: 65536), !data.isEmpty {
            try Task.checkCancellation()
            pending.append(data)
            var begin = pending.startIndex
            for newline in pending.indices where pending[newline] == 10 {
                guard newline - begin <= 65536 else { throw StudioError.message("Frame record exceeds analysis bound.") }
                try Task.checkCancellation()
                try consume(Data(pending[begin..<newline]))
                begin = newline + 1
            }
            pending.removeSubrange(..<begin)
            guard pending.count <= 65536 else { throw StudioError.message("Frame record exceeds analysis bound.") }
        }
        if !pending.isEmpty { try consume(pending) }
        guard !summaries.isEmpty else { throw StudioError.message("No decoded frame timing evidence.") }
        try cursor?.finish()
        return summaries
    }
}
