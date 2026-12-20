import XCTest
@testable import LocalCut

/// Test-only capability probe. Deliberately outside the editor and expert grammar.
@MainActor
final class InterpolationProbeTests: XCTestCase {
    func testBundledFiltersDecodeVariableGapsAndProduceFullGrid() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let service = FFmpegService()
        let source = folder.appendingPathComponent("source.raw")
        let pattern = ["-v", "error", "-f", "lavfi", "-i", "testsrc2=size=160x96:rate=30:duration=3"]
        let raw = ["-frames:v", "90", "-fps_mode", "passthrough", "-pix_fmt", "yuv420p", "-f", "rawvideo"]
        try await service.execute(pattern + raw + [source.path])
        let bytes = 160 * 96 * 3 / 2
        let reference = try FileHandle(forReadingFrom: source)
        defer { try? reference.close() }
        var fingerprints = Set<String>()
        for mode in ["dup", "blend", "mci"] {
            let output = folder.appendingPathComponent(mode + ".raw")
            let select = "select='not(mod(n,2))+eq(n,89)-eq(n,40)-eq(n,42)'"
            let filter = select + ",tpad=stop_mode=clone:stop_duration=0.4,minterpolate=fps=30:mi_mode=" + mode
            let start = ProcessInfo.processInfo.systemUptime
            try await service.execute(pattern + ["-vf", filter] + raw + [output.path])
            let seconds = ProcessInfo.processInfo.systemUptime - start
            let (size, digest) = try ArtifactStorage.digest(output)
            XCTAssertEqual(size, bytes * 90)
            fingerprints.insert(digest)
            let result = try FileHandle(forReadingFrom: output)
            defer { try? result.close() }
            try reference.seek(toOffset: 0)
            var changed = 0
            for i in 0..<90 {
                let original = try reference.read(upToCount: bytes)
                let actual = try result.read(upToCount: bytes)
                if (i % 2 == 0 && i != 40 && i != 42) || i == 89 {
                    if actual != original { changed += 1 }
                }
            }
            print("LCUT008B mode=\(mode) seconds=\(seconds) changedAnchors=\(changed) digest=\(digest)")
        }
        XCTAssertEqual(fingerprints.count, 3)
        XCTAssertThrowsError(try FFmpegOptions.validateCustomOutput(["-vf", "minterpolate=fps=30"]))
    }
}
