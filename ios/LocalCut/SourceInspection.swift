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
        "packet=stream_index,pts"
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
        let descriptor = try await Task.detached(priority: .utility) {
            try SourceDescriptor(data: data, selection: selection, revision: revision)
        }.value
        try Task.checkCancellation()
        guard try RenderJob.Revision(source: url) == revision else {
            throw StudioError.message("Source changed during inspection.")
        }
        return descriptor
    }
}
