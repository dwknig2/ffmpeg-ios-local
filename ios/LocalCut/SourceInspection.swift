import Foundation

/// Reuse the FFmpegService queue and cancellation ownership for native FFprobe.
@MainActor
private final class ProbeRunner: FFmpegRunning {
    private(set) var data: Data?

    func start(_ arguments: [String], log: @escaping (String) -> Void,
               progress: @escaping (Double) -> Void,
               completion: @escaping (Int32, String) -> Void) -> Int64 {
        LCFFmpeg.probeArguments(arguments) { code, output in
            Task { @MainActor in
                self.data = output
                completion(code, "")
            }
        }
    }

    func cancel(_ session: Int64) { LCFFmpeg.cancelSession(session) }
}

enum SourceInspection {
    static let entries = [
        "format=format_name,start_time,duration",
        "stream=index,codec_type,codec_name,profile,width,height,pix_fmt,bits_per_raw_sample,avg_frame_rate,r_frame_rate,time_base,start_pts,duration_ts,color_primaries,color_transfer,color_space,color_range,channels,channel_layout,sample_rate",
        "stream_side_data=side_data_type,rotation,red_x,red_y,green_x,green_y,blue_x,blue_y,white_point_x,white_point_y,min_luminance,max_luminance,max_content,max_average,dv_profile,dv_level",
        "packet=stream_index,pts,dts,duration"
    ].joined(separator: ":")

    @MainActor
    static func read(_ url: URL, selection: MediaSelection) async throws -> SourceDescriptor {
        guard url.isFileURL else { throw StudioError.message("Expected a local import.") }
        let revision = try RenderJob.Revision(source: url)
        let runner = ProbeRunner()
        let service = FFmpegService(runner: runner)
        try await service.execute(["-v", "error", "-protocol_whitelist", "file",
                                   "-read_intervals", "%+#512", "-show_entries", entries,
                                   "-of", "json", "-i", url.path])
        guard let data = runner.data else { throw StudioError.message("Source inspection unavailable.") }
        let colorRunner = ProbeRunner()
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

@MainActor
private final class FrameScanRunner: FFmpegRunning {
    func start(_ arguments: [String], log: @escaping (String) -> Void, progress: @escaping (Double) -> Void,
               completion: @escaping (Int32, String) -> Void) -> Int64 {
        LCFFmpeg.scanArguments(arguments) { code in Task { @MainActor in completion(code, "Frame analysis") } }
    }
    func cancel(_ session: Int64) { LCFFmpeg.cancelSession(session) }
}

extension SourceInspection {
    /// FFprobe writes decoded-frame records directly to an owned temporary file.
    /// No complete frame/timestamp array or verbose probe output is retained in RAM.
    @MainActor
    static func analyzeFrames(_ url: URL, timeline: TimelinePass? = nil) async throws -> [Int: CadenceEvidence] {
        let report = FileManager.default.temporaryDirectory.appendingPathComponent("lcut-frames-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: report) }
        let service = FFmpegService(runner: FrameScanRunner())
        try await service.execute(["-v", "error", "-protocol_whitelist", "file", "-i", url.path,
            "-show_frames", "-show_entries", "frame=stream_index,pts,pkt_dts,duration,color_transfer,color_primaries,color_space,color_range,pix_fmt:frame_side_data=side_data_type,red_x,red_y,green_x,green_y,blue_x,blue_y,white_point_x,white_point_y,min_luminance,max_luminance,max_content,max_average", "-of", "compact=p=0:nk=0", "-o", report.path])
        let parsing = Task.detached(priority: .utility) { try parseFrames(report, timeline: timeline) }
        return try await withTaskCancellationHandler { try await parsing.value } onCancel: { parsing.cancel() }
    }

    static func parseFrames(_ url: URL, timeline: TimelinePass? = nil) throws -> [Int: CadenceEvidence] {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let cursor = try timeline.map { try TimelinePass.Cursor($0) }
        var pending = Data(), summaries: [Int: CadenceEvidence] = [:]
        func consume(_ data: Data) throws {
            let line = String(decoding: data, as: UTF8.self)
            if timeline != nil && ["dovi", "dolby", "2094", "dynamic hdr"].contains(where: { line.lowercased().contains($0) }) {
                throw StudioError.message("Dynamic HDR processing is unsupported.")
            }
            let pairs = line.split(separator: "|").compactMap { part -> (String, String)? in
                let values = part.split(separator: "=", maxSplits: 1)
                return values.count == 2 ? (String(values[0]), String(values[1])) : nil
            }
            let fields = Dictionary(pairs, uniquingKeysWith: { _, last in last })
            if let cursor {
                try cursor.checkColor(fields)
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
            while let newline = pending.firstIndex(of: 10) {
                try consume(Data(pending[..<newline]))
                pending.removeSubrange(...newline)
            }
            guard pending.count <= 65536 else { throw StudioError.message("Frame record exceeds analysis bound.") }
        }
        if !pending.isEmpty { try consume(pending) }
        guard !summaries.isEmpty else { throw StudioError.message("No decoded frame timing evidence.") }
        try cursor?.finish()
        return summaries
    }
}
