# Local Cut — handoff for a local Codex CLI session

Updated 2026-12-01. This file preserves project context; inspect the checkout, applicable AGENTS.md instructions, and current CI before editing. No chat history or Cloud-specific credentials are required.

## Immediate task

**Continue finishing the native video-first editor.** The core redesign is implemented and merged: video viewer, phone fullscreen, source/result selection, timeline/transport, focused Crop/Cleanup/Color/Audio/Export panels, external canvas and both export backends are present. Preserve these working paths while polishing usability and fixing concrete bugs.

The latest polish improves landscape phone layout, anchors trim-handle drags to the gesture origin, adds VoiceOver adjustment/value support, and makes advanced FFmpeg diagnostics available from the export sheet for either engine. Keep building on this native editor. Do not restart the app from scratch, substitute a web view for the native editor, or reopen signing work unless a build failure blocks app validation.

Use familiar interaction patterns from CapCut, VSCO, Darkroom and established media players. Original implementation and appropriately licensed open-source components are welcome; there is no requirement to copy proprietary code/assets. The user clarified that all reuse should respect licenses.

### Agreed design requirements

- A large video viewer with an obvious **expand/fullscreen button on the phone**, portrait and landscape fullscreen, and a clear way back to editing. This is implemented; validate on a physical phone when available.
- One authoritative Source/Output playback selection, shared by inline view, fullscreen, phone controls and external canvas. Avoid two AVPlayers/AVPlayerViewControllers independently attempting to AirPlay the source and output.
- A timeline immediately under the viewer: scrubbing, playhead time, trim handles and transport controls together.
- Bottom editing tools: **Crop, Cleanup, Color, Audio, Export**. Focused panels/sheets with appropriate sliders, dropdowns and presets are implemented.
- Easy original/result comparison and short processed preview renders. Clearly distinguish an unfiltered source preview from a rendered result; do not pretend a slider updates a filtered preview unless implemented.
- A clear export sheet covering encoder, quality/bitrate, resolution, FPS, audio, progress and cancellation. Keep advanced FFmpeg arguments/logs accessible without putting implementation details in the normal editing path.
- Preserve import/library, test/full export, result sharing, both export backends and external-display support.
- Responsive layouts, safe areas, readable controls and accessible labels. The iPhone model and iOS version have not been supplied; do not make that a blocker for standard adaptive iPhone/iPad layouts.

The user prefers finishing related functionality as a block and validating it together, not requesting a new sideload/install for each little control. Work autonomously within scope; ask only for genuinely missing information. For instructions the user must perform, keep steps concise and concrete.

## Product direction and real workflow

A personally signed/sideloaded media workstation on iPhone: media library/player + editing/cleanup + flexible transcoding + sharing/network media over time (the user described it as Jellyfin meets Resolve). Use Apple frameworks/kits where practical, native FFmpeg where it adds capability, and preserve both hardware and software encoder choices. The broader media hub is a direction, not functionality already delivered.

Immediate real use: cleaning poorly lit, noisy family recordings, cropping portrait video to a horizontal section, comparing short tests, exporting HEVC and watching over AirPlay on a TV. Some inputs already have severely blocky faces; don't promise that filtering or upscaling recovers missing facial detail. Brightening is not automatically desired.

Personal use means the user is willing to include GPL codecs/components under their licenses. No App Store/TestFlight distribution is requested. They sign the unsigned IPA with their existing tool. Do not request certificates, private keys, Apple account credentials, or a new signing service.

## Repository and verified state

- Private repository: https://github.com/dwknig2/ffmpeg-ios-local
- Working branch: `work`.
- Current editor polish commit: `902ffef0` (`Polish native editor landscape and trim controls`).
- Workflow signing-removal commit: `281db98f` (`Remove signing steps from iOS workflow`). Signing is performed separately on the user's device/tool.
- Native app: version **0.2.1**, build **4**, iOS **17+**.
- Latest macOS runner validation: https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/46607988850. All 12 unit tests (including real FFmpeg encodes) and the UI launch/import test passed; unsigned device build, IPA packaging, IPA verification and artifact upload succeeded. Release publishing is limited to `main`.
- Latest verified release at handoff: `ios-build-10-1`; direct asset is `LocalCut-unsigned.ipa`. Query Releases again before handing out a link.
- Source/output routing fix: `22bdd50`, followed by `4a5a8aa` for explicit audio session setup and output play action.
- Native FFmpeg integration: `ece3e6f`, with follow-up audio/filter fixes through `df3d4f0`.

The user confirmed that native FFmpeg, import, preview, crop and export work on their phone. They subsequently reported source/output AirPlay confusion and unresponsive canvas controls. The routing fix compiled and passed automated tests; full behavior with the actual receiver still needs user validation. Do not claim that simulator tests verify real AirPlay.

## Code map

The old browser prototype is retained in `web/`; focus this task on `ios/`.

- `ios/project.yml`: XcodeGen project definition, iOS targets, embedded framework dependencies and versions. Generated `.xcodeproj` is ignored; edit the YAML/source, not only a generated project.
- `ios/LocalCut/App.swift`: UIKit lifecycle, primary/external scene delegates, SwiftUI root hosting and playback audio session configuration.
- `ios/LocalCut/Info.plist`: explicit scene registrations. Preserve them; an early build lacked an adequate launch verification and the user reported a blank app.
- `ios/LocalCut/StudioView.swift`: native video-first editor, responsive viewer/timeline layout, focused editing sheets, fullscreen player and export sheet.
- `ios/LocalCut/StudioModel.swift`: persistent library, imports, source metadata, edit/export state, Apple export, FFmpeg export, engine logs and inspection.
- `ios/LocalCut/PlaybackController.swift`: owns source/output AVPlayers, explicit selection, route eligibility, transport state, seek/skip/speed/mute/volume and output replacement.
- `ios/LocalCut/PlaybackDesk.swift`: current shared playback controls, AVPlayerLayer display surface, AirPlay route picker and external canvas.
- `ios/LocalCut/FFmpegControls.swift`: focused native editing/export settings and advanced FFmpeg diagnostics.
- `ios/LocalCut/FFmpegService.swift`: native session wrapper plus FFmpegOptions argument builder/quoting.
- `ios/LocalCut/FFmpegBridge.h` / `.m`: Objective-C bridge to the native FFmpegKit APIs; Swift bridging header set in project.yml.
- `ios/LocalCut/Geometry.swift`: orientation-aware Apple crop/export geometry and trim validation.
- `ios/LocalCut/Notices/`: bundled third-party licenses and binary provenance.
- `ios/LocalCutTests/`: geometry, actual FFmpeg encoding, argument generation and playback policy tests.
- `ios/LocalCutUITests/LaunchTests.swift`: verifies app launch, native FFmpeg version display and opening the Files picker. Update/extend UI tests when replacing the form; do not simply delete the launch protection.
- `.github/workflows/ios-ipa.yml`: macOS build/tests, unsigned IPA packaging, bundled-framework verification, direct release upload and artifacts.
- `ios/README.md`: build notes and appended feature history. Some early paragraphs describe the original foundation; use current code and later sections for present capability.

## Existing functionality to retain

### Library and editing/export

Imports from Files with a security-scoped, coordinated copy into Application Support and a persistent JSON library. Original files outside the app are not overwritten. Current source metadata/preview still use AVFoundation, so bundling FFmpeg has NOT yet made the player/importer universal-format.

Trim start/end and playhead marks; original/16:9/9:16/square crops and vertical crop positioning; test renders limited to ten seconds and full selected-range exports; unique MP4 filenames in Documents/Exports; progress/cancel; result playback and system ShareLink/Files sharing.

### Native FFmpeg block

The IPA really contains eight full-GPL FFmpegKit XCFrameworks, not the old browser WASM assets. Completed features:

- Software x264/x265 and native VideoToolbox H.264/HEVC encoder selection.
- CRF or target bitrate, software speed preset, threads, HEVC hvc1 tag.
- HQDN3D, NLMeans, temporal denoising, combined NLMeans/temporal, strength/window, sharpening.
- Brightness, contrast, gamma, saturation; resize, FPS, rotation and flip.
- Audio encode/copy/remove, AAC bitrate, channels, manual gain OR loudness normalization, metadata stripping.
- Custom output arguments, command display/copy, session logs and filter/encoder inspection.

**Known guardrails:** NLMeans strength clamps to at least 1. Manual gain and normalization are separate modes; combining normalization followed by gain exposed an unstable audio conversion path in these binaries. The UI disables gain when normalization is on. Do not reintroduce the combination casually. Custom mode supplies input, trim/duration and one MP4 output path automatically; no shell runs.

The Apple export path uses AVAssetExportSession's system-managed HEVC/H.264 presets. FFmpeg-only controls do not apply to it. Preserve that distinction in the UI.

Source preview is currently UNFILTERED. Users render a test to see processing. Real-time processed preview is a possible improvement, not a feature to claim without implementation.

### Playback and external display

`PlaybackController` owns the only source and output players. Only the selected player may stream via AirPlay. Dedicated external scene mode disables both streaming routes and displays the selected player via AVPlayerLayer while the phone keeps controls. Phone rendering is hidden when the dedicated scene is active; avoid competing renderers.

New output does not automatically hijack Source. The explicit Watch output action selects/plays it. Switching pauses the other player, clearing output releases the old item/falls back to Source, and dedicated-scene disconnect preserves selection. Trim markers apply to source time, never output-relative time. Preserve these semantics through inline/fullscreen transitions.

AirPlay media streaming and an independent external app scene are different system modes. Receiver/connection support determines whether an independent scene is available. No promise of arbitrary wireless resolution or elimination of aspect-ratio bars. Do not advertise ordinary mirroring as an independent full-resolution canvas.

## Build and delivery

Local Codex can edit on any supported OS. Compiling/running Apple frameworks requires a Mac with Xcode or the existing GitHub-hosted macOS workflow; Codespaces/Linux alone cannot do that.

On a Mac with Xcode/command line tools and Python 3:

```sh
brew install xcodegen
python3 ios/fetch_ffmpeg.py
cd ios
xcodegen generate
open LocalCut.xcodeproj
```

The fetch script gets a **pinned** third-party binary mirror revision `8006263515e85a382052fd6388ed57b6a019811c` of FFmpegKit full-GPL 6.0. FFmpegKit is retired; these are not freshly rebuilt/audited binaries. Preserve provenance and license notices. `ios/Vendor/` and generated Xcode projects are ignored and must be fetched/generated in a fresh checkout.

Existing workflow `Build iOS IPA` runs on pushes to `main` or `work` touching `ios/**` or the workflow, on matching PRs, or manual dispatch. It performs no signing or provisioning:

1. Fetch frameworks and generate Xcode project.
2. Run geometry, FFmpeg and UI tests on an installed iPhone simulator.
3. Build the unsigned iPhone app, wrap `.app` inside `Payload/` as an IPA.
4. Assert executable, scene registration and all eight native frameworks are in the IPA.
5. Publish the actual `.ipa` as a GitHub prerelease asset on main, plus Actions artifacts.

Actions artifacts wrap even an IPA in another ZIP; **give the user the direct Release asset** for signing. Their tool must sign the embedded frameworks as well as the app. No TestFlight/App Store Connect setup is involved. Releases currently hold unsigned ~12.7 MB IPAs.

`actions/checkout@v7.0.1` and `actions/upload-artifact@v7.0.2` use Node 24. The old Node 20 warnings were build-tool warnings and are fixed in the latest workflow, not an app issue.

## Validation and next-session execution

The latest full suite passed 13 tests: 6 geometry, 2 FFmpeg, 4 playback policy, and 1 launch/import UI. FFmpeg tests generate actual media and encode via x264/x265 with crop/denoise/color/audio; they are not only mocks. Route policy tests do not reproduce a real receiver. The unsigned device build also passed; real-device orientation, fullscreen and AirPlay behavior still need phone validation.

Before editing, inspect git status/branch and preserve user work. The core UI/fullscreen/timeline/panel/export work is already implemented. For current polish, run the existing simulator and media checks on the macOS GitHub runner. Use screenshots or UI interactions when available to assess layout/orientation/fullscreen enter/exit and transport ownership. Validate phone layouts in portrait/landscape and iPad if available. Clearly report what still needs physical-device testing.

If working on a Mac, use the LocalCut scheme and an available iPhone simulator; `.github/workflows/ios-ipa.yml` contains the precise xcodebuild commands. If local host is Linux/Windows, do not claim local iOS compile success; use GitHub Actions when ready. GitHub authentication in the local CLI must come from the user's own `gh`/Git setup; Cloud credentials do not transfer.

Do not ask the user to re-explain the project or reconfigure signing. Ask for phone model/iOS version or reference screenshots only if useful, and proceed with adaptive layouts in the meantime. The most recent request is to continue locally with this handoff, not to silently start a new redesign in this Cloud session.
