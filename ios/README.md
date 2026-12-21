# Local Cut native iOS app

Local Cut requires iOS 27.0 or later. Build with Xcode 27 and an iOS 27 SDK. Record the exact OS build for each device test, including developer betas. The existing browser studio is separate and preserved.

[Build 23 passed all eight device checks](../docs/PHASE-3.md#build-23-physical-qualification). Builds 24–27 exercise native Phase 3 combinations only in Debug tests. The unsigned packages for those builds retain the Build 23 capability limits. For the bounded HEVC Main trial, use the [Build 28 device checklist and fixture](../docs/BUILD-28-DEVICE.md).

[Build 29](../docs/BUILD-29.md) retains the accepted Build 28 HEVC route. Use Open VFR example → Export → Developer mode → Use Apple video only for native experiments. Share last report exports successful provenance or a separate failure report. Check paths and settings before sharing.

## Build and sideload without a Mac

Open the repository's **Actions → Build iOS IPA**. A change to `ios/` on main also starts it automatically. When the run succeeds, download **LocalCut-unsigned-IPA**, extract the artifact ZIP, and sign/install `LocalCut-unsigned.ipa` using your existing personal signing tool. No Apple account, certificate, or signing secret is sent to GitHub. The IPA is not installable until your tool signs it. Your tool/account determines entitlements and renewal requirements. GitHub-hosted macOS build usage counts against your account's Actions allowance.

The workflow generates the Xcode project with XcodeGen, runs simulator geometry/trim tests, builds a device app, and packages its unsigned .app inside Payload. It does not upload to TestFlight or App Store Connect.

## Included

- Choose Import from Photos or Import from Files on launch. In the editor, tap + and select Photos or Files. Photos offers one video at a time, preferring the current representation. The app copies the selected file into its own library for local processing. An iCloud-only video may need a download.
- AVPlayer playback and source dimensions/duration.
- Start/end trim controls and playhead marks.
- Original, landscape, portrait and square crops; vertical crop positioning; orientation-aware, even-pixel export sizing.
- Ten-second test and full-range native HEVC/H.264 MP4 exports, progress, cancellation, unique output names, Files visibility, and system sharing.
- A separate external-display scene when iOS/receiver exposes one. Phone controls remain on the phone and the external canvas follows the shared player. The user reports that all 49 physical-device acceptance checks passed for LocalCut 0.2.1 build 4, including AirPlay receiver routing and independent external-display behavior; device model and OS were not supplied. This report does not establish compatibility with every receiver.
- Per-video edit recipes preserve settings across launches. A confirmed **Reset** action in the edit panels restores and saves defaults for that video.
- On iOS 26 and supported devices, **Captions** uses Apple Speech for on-device transcription in the device language. It saves cues per video, supports text review and deletion, and exports SRT. The first use may download a speech model; AVFoundation extracts audio when possible and FFmpeg handles formats it cannot.

The source preview applies the supported native Core Image subset of crop, transforms, color, denoise, and sharpen settings. FFmpeg-only filters and custom arguments require a test render for review. Exports are in Files → On My iPhone → Local Cut → Exports. Stay in the foreground during exports; iOS can suspend jobs in the background. Imports take an additional copy of the original; ensure adequate free storage. Originals outside the app are not overwritten. No cloud upload, telemetry, or background-server dependency is included.

## Encoding limits and next slices

The Apple path uses AVAssetExportSession's system-managed HEVC/highest-quality presets. It is not a custom VideoToolbox encoder with forced hardware selection or adjustable bitrate. Unsupported source formats or export presets return errors. HDR/color fidelity, long recordings, crop orientation, audio synchronization, and thermal/memory limits remain device- and source-dependent. The user reports 49 physical-device acceptance checks passed for the exact 0.2.1 build 4 candidate, but supplied no per-case logs or device/software identifiers; that report does not establish every media/device combination. Files unsupported by AVFoundation may use a temporary FFmpeg proxy for preview; FFmpeg playback is not universal.

Remaining product work includes broader playback/import compatibility, richer library/network sources, and a multiple-clip timeline. FFmpeg-only settings still require test renders instead of live-preview parity. There are no placeholder feature buttons for those unimplemented modules.

On macOS: install Xcode, Ruby 3.3, Fastlane 2.242.0 (`gem install fastlane --version 2.242.0`), and XcodeGen (`brew install xcodegen`); run `python3 ios/fetch_ffmpeg.py`, then `cd ios && xcodegen generate`. From the repository root, use `fastlane ios test` with `IOS_SIMULATOR_DESTINATION='platform=iOS Simulator,id=<simulator-udid>'` or `fastlane ios unsigned_app` to build the unsigned device app. The GitHub Actions workflow uses the same Fastlane lanes, then packages and verifies the unsigned IPA. No signing credentials or provisioning profiles are used. Tests live in LocalCutTests. Linux cannot compile Apple frameworks, so the macOS Actions result is the build authority.

## Native FFmpeg editing/export (0.2)

FFmpeg is now physically embedded as eight full-GPL XCFrameworks. `python3 ios/fetch_ffmpeg.py` verifies and unpacks the checked-in, qualified FFmpegKitNext XCFramework package before project generation. It contains upstream FFmpeg n9.1 for arm64 iOS device and simulator, built with GPL, x264, x265 and VideoToolbox. The app displays the native version and can list filters/encoders. Build provenance and license notices are under `LocalCut/Notices`; the compressed package checksum is pinned in the fetch script.

The editing block includes BWDIF deinterlacing (normal or double frame rate), HQDN3D/NLMeans/temporal/combined denoising, deblock/deband/deflicker, camera-shake reduction, sharpening, brightness/contrast/gamma/saturation, crop/rotation/flip, aspect-preserving resize with Lanczos/spline/bicubic/bilinear/area/nearest scaling, software x264/x265 or VideoToolbox encoding, CRF/bitrate/preset/thread settings, audio copy/remove/AAC bitrate/gain/loudness/noise reduction/channels, metadata stripping, custom output arguments, exact command display, bounded logs, statistics-based progress and session cancellation. Upscaling uses conventional resampling and cannot recreate missing source detail; it is not neural super-resolution. The live Source preview applies only its supported native Core Image subset; render a test for FFmpeg-only effects. The Apple export is a separate engine and does not apply FFmpeg-only settings.

On iOS 26 and supported devices, the Edit Assistant can use Apple Foundation Models on-device to turn a natural-language request into a constrained, reviewable proposal for the existing FFmpeg controls. The model returns only supported setting choices; Local Cut applies the recipe only after the user reviews it. It never produces or executes FFmpeg commands. Device/model/language unavailability leaves the manual controls available, and older iOS versions show that the assistant requires iOS 26.

Inputs still use AVFoundation for library metadata and primary source playback; unsupported media can use a temporary FFmpeg preview proxy but this is not a universal decoder. Bundling FFmpeg does not add a universal player or a multiple-clip timeline. Native captions can be generated and exported as SRT, but this version does not burn them into the video. FFmpeg exports run in-process on native files, without a-Shell, localhost or WASM. Hardware export availability depends on the device; simulator tests use software encoding and do not verify VideoToolbox. Rotation metadata is auto-applied by FFmpeg before the explicit crop/rotation filters. Output is MP4; custom arguments must target that one output and cannot introduce more inputs/outputs. No shell is invoked.

For sideloading, your signing tool must also re-sign the embedded FFmpeg frameworks. They substantially increase the IPA size. iOS unit tests execute real x264 and x265 encodes with denoising and verify video dimensions and audio; launch UI tests verify FFmpeg is loaded. Keep original media when processing valuable recordings. Native memory/thermal limits and iOS foreground execution rules still apply.

## Playback and external canvas (0.2.1)

Source and output now belong to one playback controller. A segmented **Source / Output** selector determines what the phone controls and the external canvas display. Only the selected player may use streaming AirPlay; when a dedicated external scene is connected, both streaming routes are disabled and that scene presents the selected player directly. There is no separate result preview player or hidden AVPlayerViewController with an independent route.

Playback controls stay on the phone: play/pause, seek, ±10 seconds, speed, mute and volume. A new export does not automatically hijack source playback; choose Output or tap Watch output on player/canvas. Clearing/replacing an output drops its old playback item. Switching selections pauses both players, retains their independent playback positions, and reconnects the presentation surface. Disconnecting a dedicated canvas preserves the selection and returns that player to the phone. Trim markers use source time only; select Source before marking.

The AirPlay button in the phone transport supports normal media streaming when no dedicated scene is connected. The user reports all 49 physical-device acceptance checks passed for 0.2.1 build 4, including AirPlay receiver routing and independent external-display behavior. Device model, OS, test date, and individual results were not supplied; see [the device validation ledger](../docs/DEVICE-VALIDATION.md). Simulator tests additionally cover selection, route policy, output replacement, controls, and disconnect state.

## Native-first media stack and format fallback

[Architecture Baseline 1.1](../docs/ARCHITECTURE-BASELINE-1.1.md#apple-native-direction) freezes FFmpeg expansion. New media enhancements must use qualified Apple frameworks. The current Apple exporter uses AVFoundation and Core Image. [Build 22](../docs/NATIVE-INSPECTION.md) inspects supported originals and checks Apple presets without legacy workers. See Stream details for source and decoder evidence. If native inspection fails, Retry offers explicit FFprobe inspection. Unsupported preview and FFmpeg VideoToolbox checks require separate choices. [Build 23](../docs/NATIVE-VALIDATION.md) shows the selected validator in Export. Supported Apple H.264 limited Rec.709 jobs validate natively. Other configurations retain FFprobe and FFmpeg validation. All eight frameworks remain bundled. Keep the package until replacement and removal gates pass.

When AVFoundation rejects an imported video, Local Cut now attempts a temporary FFmpeg H.264/AAC proxy for AVPlayer preview while retaining the imported original path for FFmpeg export. Apple export is unavailable for that item. This fallback requires enough time and storage to transcode the source; it is not a universal in-place decoder.

FFmpeg version decision (2026-12-02): the bundled package is built from FFmpegKitNext v9.0.2 source at pinned commit `9f04bf1e3c97def70b98e198cb80a57b43ef5b45`, patched to use upstream FFmpeg n9.1. GitHub Actions run 46880455463 qualified arm64 device/simulator XCFrameworks, the app simulator suite, an unsigned device build, and IPA framework verification. The user confirmed the FFmpeg 9.1 build works on an iPhone on 2026-12-02. The app retains the native AVFoundation/VideoToolbox route and uses FFmpeg for compatibility and advanced processing.

### Expert input options and menus

Choose **Export → FFmpeg → Advanced FFmpeg → Use custom FFmpeg arguments**. From Build 16, choose **Input frame rate**, **Decoder threads**, **Missing timestamps** and **Input rotation** from the menus. With a blank output field, choose an H.264 or HEVC preset with AAC or video only, then set **Output frame rate** if needed. No typing is required. To remove a rate override, select **Use source timestamps** or **No rate override** in its own menu.

The two fields introduced in Build 15 have separate scopes. Both are saved per recording. Existing recipes open with a blank input field and unchanged output text. The FFmpeg command preview shows the effective order.

| Field | Example | Effect |
| --- | --- | --- |
| Input options · before -i | `-r 24000/1001` | Regenerate video timestamps from a constant input clock. Playback speed and duration can change. |
| Output options · after -i | `-c:v libx264 -an` | Re-encode the video and omit audio. |
| Alternative output options | `-r 30 -c:v libx264 -an` | Request 30 fps at output, allowing frame duplication or dropping. |

Use a fraction for exact NTSC rates. Decimal 29.97 means 2997/100. Input options accept `-r` or `-r:v`, `-threads` or `-threads:v` with 0–16 decoder threads, `-fflags +genpts` and `-noautorotate`. Each input option may appear once. Do not include a filename, `-i`, trim options or an output path. Specify output options separately. Input `-r` requires video re-encoding.

The order is `-ss START [input options] -i ORIGINAL -t LIMIT [output options] STAGED.mp4`. The original seek time and selected output duration limit still apply. Test renders cap output at ten seconds. Slowing the input can therefore cut off later frames. Input `-r` does not stretch audio or resample audio samples. Audio can drift unless you remove it or explicitly adjust it. Review a test render and the actual frame timing before relying on a retimed export. Source playback remains on its original clock.

This is the iOS expert path for identified 8-bit SDR sources. It preserves staged publication and full output integrity checks. It makes no timing-preservation claim for custom filters or rates. Apple, standard FFmpeg recipes and browser commands ignore the iOS expert input field.

#### Low-light phone recordings

Variable bitrate (VBR) concerns compression. Variable frame rate (VFR) concerns when frames appear. A phone can change both in a dark scene. If the original plays in sync, start with the standard software FFmpeg path and keep original timing. For a constant-rate deliverable use standard output frame rate, or leave the expert input menu on **Use source timestamps** and set **Output frame rate**. Extra frames can be duplicates. No interpolation is implied. Reserve the input rate override for a deliberate change to the clock or a known capture-rate problem. Review a scene with a visible and audible event near the end.

A reproducible host check is available with `python tests/test_vfr_input_scope.py` and FFmpeg with libx264. The six-second synthetic fixture uses variable packet sizes and 30 → 15 → 30 fps, with a dim middle section. On host FFmpeg 7.1.5 the 150-frame source flash and tone were at 5.0000 and 5.0001 seconds. With input 30 fps, the flash moved to 4.0000 seconds while the tone stayed at 5.0001. Output 30 fps produced 180 frames with the original flash and tone times. Actual Android camera timestamps, exposure behavior, decoder support and device synchronization require separate checks.

For deliberate silent retiming in Build 17, choose an input rate, **Choose output preset → H.264 high quality · video only**, and **No rate override** on output. This sets `-c:v libx264 -preset slow -crf 16 -an`. It favors lower compression loss at the expense of encode time and size. Picking a preset replaces output options after confirmation if needed. It leaves input options intact. This preset does not restore missing detail or synthesize in-between frames.

The same host fixture at input 30 fps with this silent preset retained 150 frames in five seconds. Per-frame SSIM after aligning by index measured 0.99316 minimum and 0.99558 mean against the decoded source. This comparison measures compression fidelity on synthetic content only. It cannot establish smooth motion or predict a particular recording's quality. Use an output test and check the final scene, especially when lowering the input rate.
