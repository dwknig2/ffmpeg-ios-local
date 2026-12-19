import XCTest
@testable import LocalCut

final class ExpertOptionTests: XCTestCase {
    func testMenuSelectionsBuildOneInputAndSeparateOutputRate() throws {
        var options = FFmpegOptions()
        options.useCustom = true
        options.custom = "-c:v libx264 -an"
        options = try ExpertOption.inputRate.setting("24000/1001", in: options)
        options = try ExpertOption.decoderThreads.setting("4", in: options)
        options = try ExpertOption.generatePTS.setting("+genpts", in: options)
        options = try ExpertOption.rotation.setting("-noautorotate", in: options)
        options = try ExpertOption.outputRate.setting("30", in: options)
        let saved = try JSONDecoder().decode(FFmpegOptions.self, from: JSONEncoder().encode(options))
        XCTAssertEqual(try ExpertOption.inputRate.value(in: saved), "24000/1001")
        XCTAssertEqual(try ExpertOption.outputRate.value(in: saved), "30")
        let command = try saved.arguments(input: URL(fileURLWithPath: "/in.mp4"), output: URL(fileURLWithPath: "/out.mp4"),
                                          start: 1, duration: 3, crop: .original, position: 0.5)
        XCTAssertEqual(command, ["-y", "-ss", "1.0", "-r", "24000/1001", "-threads", "4", "-fflags", "+genpts",
                                 "-noautorotate", "-i", "/in.mp4", "-t", "3.0", "-c:v", "libx264", "-an", "-r", "30", "/out.mp4"])
        for menu in [ExpertOption.inputRate, .decoderThreads, .generatePTS, .rotation, .outputRate] {
            options = try menu.setting(nil, in: options)
            XCTAssertNil(try menu.value(in: options))
        }
        XCTAssertEqual(try options.inputArguments(), [])
        XCTAssertEqual(try FFmpegOptions.tokenize(options.custom), ["-c:v", "libx264", "-an"])
    }

    func testMenuChangesOnlyItsOwnTokensIncludingQuotedText() throws {
        var options = FFmpegOptions()
        options.customInput = "-threads:v  3   -r:v '17/1'"
        let other = #"-metadata "title=Family's clip -r 20"  -vf "scale=640:-2,setsar=1" -an"#
        options.custom = other + "  -r 25"
        XCTAssertEqual(try ExpertOption.inputRate.value(in: options), "17/1")
        options = try ExpertOption.inputRate.setting("30000/1001", in: options)
        XCTAssertEqual(options.customInput, "-threads:v  3   -r 30000/1001")
        options = try ExpertOption.outputRate.setting("60000/1001", in: options)
        XCTAssertEqual(options.custom, other + "  -r 60000/1001")
        XCTAssertEqual(try ExpertOption.decoderThreads.value(in: options), "3")
        options.customInput = "-i /unowned.mov"
        XCTAssertThrowsError(try ExpertOption.inputRate.setting("30", in: options))
        options.custom = "-r 24 -r 25"
        XCTAssertThrowsError(try ExpertOption.outputRate.setting("30", in: options))
        options.custom = "-vf 'unfinished"
        XCTAssertThrowsError(try ExpertOption.outputRate.setting(nil, in: options))
    }
}
