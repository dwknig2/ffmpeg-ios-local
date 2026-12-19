import AVFoundation
import XCTest
@testable import LocalCut

@MainActor
final class FFmpegTests: XCTestCase {
    func testBundledCodecsAndEditingPipelineActuallyEncode() async throws {
        XCTAssertFalse(FFmpegService.version.isEmpty)
        let service = FFmpegService()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = folder.appendingPathComponent("source with spaces.mp4")
        try await service.execute(["-y", "-f", "lavfi", "-i", "testsrc2=size=64x96:rate=10", "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000", "-t", "1", "-c:v", "libx264", "-preset", "ultrafast", "-threads", "1", "-pix_fmt", "yuv420p", "-c:a", "aac", input.path])
        for (codec, denoise) in [("H.264", "Combined"), ("HEVC", "HQDN3D")] {
            var options = FFmpegOptions()
            options.codec = codec; options.denoise = denoise; options.preset = "ultrafast"
            options.strength = 2
            options.threads = 1; options.contrast = 1.05; options.sharpen = 0.2
            options.deinterlace = "BWDIF 2x"
            options.deblock = true; options.deband = true; options.deflicker = true; options.stabilize = true
            options.scaleFilter = "Spline"
            options.audioDenoise = true; options.audioNoiseReduction = 18
            options.volume = -2; options.normalize = true
            let output = folder.appendingPathComponent(codec + ".mp4")
            let args = try options.arguments(input: input, output: output, start: 0, duration: 1, crop: .landscape, position: 0.5)
            try await service.execute(args, log: { print($0) })
            XCTAssertGreaterThan(try Data(contentsOf: output).count, 500)
            let asset = AVURLAsset(url: output)
            let tracks = try await asset.loadTracks(withMediaType: .video)
            let size = try await tracks[0].load(.naturalSize)
            XCTAssertEqual(size.width, 64)
            XCTAssertEqual(size.height, 36)
            let audio = try await asset.loadTracks(withMediaType: .audio)
            XCTAssertFalse(audio.isEmpty)
            let videoRange = try await tracks[0].load(.timeRange)
            let audioRange = try await audio[0].load(.timeRange)
            XCTAssertEqual(CMTimeGetSeconds(audioRange.start), CMTimeGetSeconds(videoRange.start), accuracy: 0.15)
            XCTAssertEqual(CMTimeGetSeconds(audioRange.duration), CMTimeGetSeconds(videoRange.duration), accuracy: 0.2,
                           "Audio filters must preserve synchronization with the encoded video")
        }
    }
    func testExpertInputAndOutputRatesHaveDistinctScopes() throws {
        var options = try JSONDecoder().decode(FFmpegOptions.self, from: Data(#"{"custom":"-r 30 -c:v libx264 -an","useCustom":true}"#.utf8))
        let source = URL(fileURLWithPath: "/one file.mp4")
        let output = URL(fileURLWithPath: "/staged.mp4")
        func command() throws -> [String] {
            try options.arguments(input: source, output: output, start: 2, duration: 10, crop: .original, position: 0.5)
        }
        XCTAssertEqual(options.customInput, "")
        XCTAssertEqual(try command().prefix(5), ["-y", "-ss", "2.0", "-i", source.path])
        options.customInput = "-threads 2 -r '24000/1001' -fflags +genpts -noautorotate"
        XCTAssertEqual(try command(), ["-y", "-ss", "2.0", "-threads", "2", "-r", "24000/1001", "-fflags", "+genpts",
                                      "-noautorotate", "-i", source.path, "-t", "10.0", "-r", "30", "-c:v", "libx264", "-an", output.path])
        options.customInput = "-r 29.97"
        XCTAssertEqual(try options.inputArguments(), ["-r", "2997/100"])
        options.useCustom = false
        XCTAssertFalse(try command().contains("2997/100"))
    }

    func testInputScopeCannotAddInputsOutputsOrOverrideTrim() throws {
        var options = FFmpegOptions()
        options.useCustom = true
        options.custom = "-c:v libx264 -an"
        for text in ["-r", "-r 0", "-r -12", "-r 1/0", "-r 1.2.3", "-r 2147483648", "-r 24 -r:v 30",
                     "-r 30 -i extra.mov", "-r 25 extra.mp4", "-f concat", "-ss 8", "-t 3", "-threads 17",
                     "-fflags +discardcorrupt", "-vf scale=320:-2", "-protocol_whitelist file", "-r '25 -i bad'"] {
            options.customInput = text
            XCTAssertThrowsError(try options.inputArguments(), text)
        }
        options.customInput = "-r 30"
        XCTAssertThrowsError(try options.validateExpertOptions(["-c:v", "copy"]))
        XCTAssertThrowsError(try options.validateExpertOptions(["-codec:v", "copy"]))
    }

    func testArgumentsAndCustomQuoting() throws {
        var options = FFmpegOptions()
        options.encoder = "VideoToolbox"; options.codec = "HEVC"; options.bitrate = 6000
        let input = URL(fileURLWithPath: "/source with spaces.mov"), output = URL(fileURLWithPath: "/output.mp4")
        var args = try options.arguments(input: input, output: output, start: 5, duration: 10, crop: .original, position: 0.5)
        XCTAssertTrue(args.contains("hevc_videotoolbox")); XCTAssertTrue(args.contains("6000k"))
        options.denoise = "NLMeans"; options.strength = 0.5
        let lowStrength = try options.arguments(input: input, output: output, start: 0, duration: 1, crop: .original, position: 0.5)
        XCTAssertTrue(lowStrength.contains { $0.contains("nlmeans=s=1.0") })
        XCTAssertFalse(args.contains("-crf")); XCTAssertFalse(args.contains("-preset"))
        XCTAssertTrue(args.contains(input.path)); XCTAssertTrue(args.contains("hvc1"))
        options.useCustom = true; options.custom = "-vf \"scale=640:-2\" -c:v libx264 -an"
        args = try options.arguments(input: input, output: output, start: 0, duration: 1, crop: .square, position: 0.5)
        XCTAssertTrue(args.contains("scale=640:-2")); XCTAssertFalse(args.contains("hevc_videotoolbox"))
        XCTAssertThrowsError(try FFmpegOptions.tokenize("-vf \"unfinished"))
        options.custom = "-i another.mov"
        XCTAssertThrowsError(try options.arguments(input: input, output: output, start: 0, duration: 1, crop: .original, position: 0.5))
    }

    func testCustomArgumentsReplaceStandardOptionsInExactOrder() throws {
        let input = URL(fileURLWithPath: "/source recording.mov")
        let output = URL(fileURLWithPath: "/rendered result.mp4")
        var options = FFmpegOptions()
        options.codec = "H.264"
        options.rotation = "90°"
        options.width = 640
        options.audio = "Copy"
        options.useCustom = true
        options.custom = #"-map 0:v:0 -vf "scale=320:-2,setsar=1" -c:v libx265 -an -metadata "title=Family's clip""#

        let prefix = ["-y", "-ss", "2.0", "-i", input.path, "-t", "4.0"]
        let custom = try options.arguments(input: input, output: output, start: 2, duration: 4, crop: .square, position: 0.25)
        XCTAssertEqual(custom, prefix + ["-map", "0:v:0", "-vf", "scale=320:-2,setsar=1", "-c:v", "libx265",
                                         "-an", "-metadata", "title=Family's clip", output.path])
        XCTAssertTrue(FFmpegOptions.display(custom).contains(#"'title=Family'\''s clip'"#))

        options.useCustom = false
        let standard = try options.arguments(input: input, output: output, start: 2, duration: 4, crop: .square, position: 0.25)
        let graph = #"crop=w=trunc(min(iw\,ih*1.0)/2)*2:h=trunc(min(ih\,iw/1.0)/2)*2:x=(iw-ow)/2:y=(ih-oh)*0.25,transpose=1,scale=640:-2:scaler=lanczos"#
        XCTAssertEqual(standard, prefix + ["-map", "0:v:0", "-map", "0:a:0?", "-vf", graph,
                                           "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "23",
                                           "-preset", "veryfast", "-c:a", "copy", "-movflags", "+faststart", output.path])
    }

    func testMalformedAndUnsupportedCustomArgumentsKeepExistingErrors() {
        var options = FFmpegOptions()
        options.useCustom = true
        let cases = [
            ("-vf \"unfinished", "Close all quotes and remove trailing backslashes."),
            ("-vf scale=640:-2\\", "Close all quotes and remove trailing backslashes."),
            (" \n ", "Enter output options only, without ffmpeg, input, or filenames."),
            ("ffmpeg -an", "Enter output options only, without ffmpeg, input, or filenames."),
            ("-i 'another source.mov'", "Enter output options only, without ffmpeg, input, or filenames.")
        ]
        for (command, message) in cases {
            options.custom = command
            XCTAssertThrowsError(try options.arguments(
                input: URL(fileURLWithPath: "/source.mov"), output: URL(fileURLWithPath: "/output.mp4"),
                start: 0, duration: 1, crop: .original, position: 0.5
            )) { error in
                XCTAssertEqual(error.localizedDescription, message, command)
            }
        }
    }

    func testNewFiltersAndScaleChoicesBuildValidArguments() throws {
        var options = FFmpegOptions()
        options.deinterlace = "BWDIF 2x"
        options.denoise = "Combined"
        options.strength = 2
        options.temporalWindow = 17
        options.stabilize = true
        options.deblock = true
        options.deband = true
        options.deflicker = true
        options.width = 2560
        options.scaleFilter = "Spline"
        options.audioDenoise = true
        options.audioNoiseReduction = 18

        let args = try options.arguments(
            input: URL(fileURLWithPath: "/source.mov"),
            output: URL(fileURLWithPath: "/output.mp4"),
            start: 0,
            duration: 4,
            crop: .original,
            position: 0.5
        )
        let videoFilter = try XCTUnwrap(args.firstIndex(of: "-vf")).advanced(by: 1)
        let graph = args[videoFilter]
        XCTAssertEqual(graph, [
            "bwdif=mode=send_field:parity=auto:deint=interlaced",
            "deshake=rx=16:ry=16:edge=mirror",
            "deblock=filter=weak:block=8",
            "nlmeans=s=2.0:p=7:r=15",
            "atadenoise=s=17",
            "deband",
            "deflicker=mode=median:size=5",
            "scale=2560:-2:scaler=spline"
        ].joined(separator: ","))
        XCTAssertTrue(args.contains("afftdn=nr=18.0"))
    }

    func testAudioFiltersAreGeneratedOnceInStableOrderForEncodeCopyAndRemove() throws {
        let input = URL(fileURLWithPath: "/audio-source.mov")
        let output = URL(fileURLWithPath: "/audio-output.mp4")
        var options = FFmpegOptions()
        options.audioDenoise = true
        options.audioNoiseReduction = 18
        options.normalize = true
        options.volume = -6
        options.channels = 2

        var args = try options.arguments(input: input, output: output, start: 2, duration: 5, crop: .original, position: 0.5)
        let filterIndex = try XCTUnwrap(args.firstIndex(of: "-af"))
        XCTAssertEqual(args[filterIndex + 1], "afftdn=nr=18.0,loudnorm=I=-16:TP=-1.5:LRA=11")
        XCTAssertEqual(args.filter { $0 == "-af" }.count, 1)
        XCTAssertFalse(args[filterIndex + 1].contains("volume="), "Normalization replaces manual gain")
        XCTAssertEqual(args[args.firstIndex(of: "-ac")! + 1], "2")
        XCTAssertEqual(args[args.firstIndex(of: "-ss")! + 1], "2.0")
        XCTAssertEqual(args[args.firstIndex(of: "-t")! + 1], "5.0")

        options.normalize = false
        args = try options.arguments(input: input, output: output, start: 2, duration: 5, crop: .original, position: 0.5)
        let gainFilterIndex = try XCTUnwrap(args.firstIndex(of: "-af"))
        XCTAssertEqual(args[gainFilterIndex + 1], "afftdn=nr=18.0,volume=-6.0dB")
        XCTAssertEqual(args[gainFilterIndex + 1].components(separatedBy: "volume=").count - 1, 1)

        options.normalize = false
        options.volume = 6
        args = try options.arguments(input: input, output: output, start: 0, duration: 1, crop: .original, position: 0.5)
        XCTAssertTrue(args.contains { $0.contains("volume=6.0dB") }, "FFmpeg retains its supported amplification path")

        options.audio = "Copy"
        args = try options.arguments(input: input, output: output, start: 0, duration: 1, crop: .original, position: 0.5)
        XCTAssertTrue(args.contains("copy"))
        XCTAssertFalse(args.contains("-af"), "Copied audio must not receive filters or gain")
        XCTAssertFalse(args.contains { $0.contains("volume=") })

        options.audio = "Remove"
        args = try options.arguments(input: input, output: output, start: 0, duration: 1, crop: .original, position: 0.5)
        XCTAssertTrue(args.contains("-an"))
        XCTAssertFalse(args.contains("-af"), "Removed audio must not receive audio filters")
    }

    func testCropCleanupAndColorFiltersComposeInEstablishedOrder() throws {
        var options = FFmpegOptions()
        options.deinterlace = "BWDIF 2x"
        options.stabilize = true
        options.rotation = "90°"
        options.flip = "Horizontal"
        options.deblock = true
        options.denoise = "Combined"
        options.strength = 2
        options.temporalWindow = 17
        options.deband = true
        options.deflicker = true
        options.brightness = 0.12
        options.contrast = 1.25
        options.gamma = 1.1
        options.saturation = 1.4

        let args = try options.arguments(
            input: URL(fileURLWithPath: "/source.mov"),
            output: URL(fileURLWithPath: "/output.mp4"),
            start: 0,
            duration: 4,
            crop: .landscape,
            position: 0.25
        )
        let filterIndex = try XCTUnwrap(args.firstIndex(of: "-vf")).advanced(by: 1)

        XCTAssertEqual(args[filterIndex], [
            "bwdif=mode=send_field:parity=auto:deint=interlaced",
            "deshake=rx=16:ry=16:edge=mirror",
            "crop=w=trunc(min(iw\\,ih*1.7777777777777777)/2)*2:h=trunc(min(ih\\,iw/1.7777777777777777)/2)*2:x=(iw-ow)/2:y=(ih-oh)*0.25",
            "transpose=1",
            "hflip",
            "deblock=filter=weak:block=8",
            "nlmeans=s=2.0:p=7:r=15",
            "atadenoise=s=17",
            "deband",
            "deflicker=mode=median:size=5",
            "eq=brightness=0.12:contrast=1.25:gamma=1.1:saturation=1.4",
            "scale=trunc(iw/2)*2:trunc(ih/2)*2:scaler=lanczos"
        ].joined(separator: ","))
    }

    func testFFmpegOptionsDecodeOlderSavedRecipesWithDefaults() throws {
        let legacy = Data(#"{"codec":"H.264","denoise":"HQDN3D"}"#.utf8)
        let options = try JSONDecoder().decode(FFmpegOptions.self, from: legacy)

        XCTAssertEqual(options.codec, "H.264")
        XCTAssertEqual(options.denoise, "HQDN3D")
        XCTAssertEqual(options.deinterlace, "Off")
        XCTAssertFalse(options.deblock)
        XCTAssertEqual(options.scaleFilter, "Lanczos")
        XCTAssertFalse(options.audioDenoise)
    }
}
