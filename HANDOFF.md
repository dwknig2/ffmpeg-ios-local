# Local Cut — rebuild handoff

Updated 2026-12-06. The user explicitly chose a full rewrite from the original feature request after reporting that playback is unreliable. Treat the existing app on `main` as a behavior reference only. Do not delete the repository or copy its app architecture forward.

## Screen architecture migration (2026-12-11)

The authoritative working branch is `rewrite/from-feature-request` (PR #5). The current source already has focused `MediaLibraryStore`, `EditingProject`, `CaptionStore`, and `RenderCoordinator` observable types composed by `StudioModel`; the heading above describing the broader rewrite is historical context, not a baseline to recreate. `StudioView` still uses `StudioModel` as a broad facade for library, edit, render, playback and caption operations. `ExternalCanvas` receives only the shared `PlaybackController`; its rendering no longer depends on the facade. The focused stores are therefore an established internal architecture, but feature-screen migration is not complete and the facade is not yet removable.

### Timeline isolation checkpoint (2026-12-11)

`EditorTimeline` is a dedicated view with focused `PlaybackController` and `EditingProject` inputs. It owns observation of playback time, duration, selection, speed, volume, and mute alongside the current edit trim range. The editor composition passes only export/inspection disabled state and mark-in/mark-out callbacks, so those cross-store operations remain coordinated by `StudioModel`. `TrimRangeTimeline` moved with it; gestures, accessibility adjustments, source/result scrubbing, and playback controls retain their existing behavior. A regression test verifies playback time updates do not trigger observation of edit recipe state. This checks the observable dependency boundary; it does not measure SwiftUI render counts directly.

At the start of this checkpoint, HEAD was `4d77295105a303f8266ba02ec4998190dc691b09` (`Decouple external canvas from studio facade`), branch `rewrite/from-feature-request`, with a clean working tree. Existing run [48682035166](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/48682035166) completed successfully at 2026-12-11 00:39:09 UTC; its test, unsigned device build, IPA packaging/verification, and artifact upload steps all passed. Existing run [48682016680](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/48682016680) completed successfully at 2026-12-11 00:39:32 UTC with the same steps passing. Both runs tested commit `4d77295`, before this timeline change.

The timeline extraction was committed as `a4f7d3401a77989b1e36c0696a777ec7d1e7626a`; its first Actions validation failed at Swift compile before tests because the extraction script left a malformed `ForEach` key path and truncated the `viewer` body in `StudioView.swift`. The source was restored from `4d77295` and the view extraction reapplied. The correction is `c8bb374f29c28f9d296f47e28a894fd2bc51734f`. Actions run [48684766322](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/48684766322) passed at 2026-12-11 00:52:51 UTC on that exact SHA: all 30 unit tests passed (including `PlaybackTests.testPlaybackTimeObservationDoesNotInvalidateEditRecipeObservation`), the 1 UI launch test passed, unsigned device build succeeded, IPA packaging and executable/primary-scene/eight-framework integrity assertions passed, and both Actions artifacts uploaded. Artifact `LocalCut-unsigned-IPA`, ID `16474650466`, size 9,949,678 bytes, and artifact `iOS-test-results`, ID `16472554356`, size 276,924 bytes, are unexpired (`expired=false`) in the Actions API. Direct artifact download was attempted but the artifact blob endpoint returned HTTP 403 in this environment; availability is verified from the artifact API and successful upload logs, not from a local downloaded copy. The two earlier runs `48682035166` and `48682016680` passed on baseline `4d77295`; they do not validate this timeline change.


### Library view isolation checkpoint (2026-12-11)

Commit `2433015c02cc738f644f7e057d5f868c126fe98f` extracts `LibraryLandingView` and `LibrarySheet` into `ios/LocalCut/LibraryViews.swift`. Both read `MediaLibraryStore` directly; query state is local to the sheet, and title/metadata matching is a pure `MediaItem.matchesLibraryQuery` helper. Import starts through an explicit landing callback and still enters `StudioModel.importFile`; choosing a row goes through `StudioModel.select`, which retains its import/export/inspection guards, stale-output clearing, edit recipe/caption loading, preview refresh, and source playback handoff. The root owns sheet presentation; the sheet gets a binding for Done dismissal and invokes the selection callback before the root dismisses it after the async select completes. The sheet remains selectable while asset loading, preserving prior behavior; active imports and export/inspection still disable selection. `StudioView` no longer owns library query state or library row/landing content, and the library views do not read playback time. Existing manifest compatibility coverage remains, with new matching coverage for title, resolution/duration metadata, whitespace, and misses; the UI launch test now opens and dismisses the Library sheet before opening Files.

Validation for that exact implementation SHA: Actions run [48758815058](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/48758815058) passed on `2433015c02cc738f644f7e057d5f868c126fe98f` at 2026-12-11 10:05:05 UTC. All 31 unit tests passed, including `MediaLibraryTests.testLibraryQueryMatchesTitleAndCatalogMetadata`; the UI suite executed 1 test with 0 failures, including Library sheet presentation/dismissal and Files picker launch. The unsigned device build succeeded. IPA packaging and integrity verification succeeded, including executable, primary scene registration, and all eight embedded native frameworks. Artifact IDs from the Actions API: `LocalCut-unsigned-IPA` ID `16510746290`, 9,945,395 bytes, unexpired; `iOS-test-results` ID `16509447134`, 307,288 bytes, unexpired. The workflow verified IPA contents before upload; a local artifact download/independent IPA inspection was not performed. Local `git diff --check` and `python3 tests/check_commands.py` passed; the latter validates command-generation code, not iOS compilation. The environment has no `xcodebuild`, so Xcode validation came from Actions. Simulator and unsigned-device compilation do not constitute physical-device validation; actual AirPlay receiver and independent external-display routing remain to be retested on hardware.

### Playback viewer isolation checkpoint (2026-12-11)

Implementation commit `3f96d2485913766aa8c9b66943f172d4d00929b6` extracts `PlaybackViewer` into `ios/LocalCut/PlaybackViewer.swift`. It receives the existing shared `PlaybackController` and `LivePreviewCoordinator` as focused observable dependencies, an external-canvas-connected Boolean from the composition root/scene lifecycle, and a binding to the existing fullscreen presentation state. It owns no player, edit state, route state, or duplicate fullscreen state. The parent continues to own the responsive aspect-ratio frame and the fullscreen cover; inline and fullscreen `NativePlayerController` still attach the same AVPlayer. The preview label/overlay, source/output picker, AirPlay route picker, playback error overlay, unavailable state, and external canvas placeholder were moved without behavior redesign. The view does not read playback time; `PlaybackTests.testPlaybackTimeObservationDoesNotInvalidateViewerRouteState` verifies seeking does not invalidate the selection/availability/error observation set. Existing edit observation isolation, player lifecycle/route policy, Core Image preview, and UI launch tests remain.

Actions run [48761251100](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/48761251100) passed at 2026-12-11 10:18:52 UTC on exact implementation SHA `3f96d2485913766aa8c9b66943f172d4d00929b6`: 32 unit tests passed (including the new viewer route observation regression), 1 UI launch test passed, unsigned device build passed, IPA package checks passed (executable, primary scene, all eight native frameworks), and both artifacts uploaded. Actions artifact IDs: `LocalCut-unsigned-IPA` `16510228872`, 9,935,720 bytes, unexpired; `iOS-test-results` `16510933802`, 299,352 bytes, unexpired. Workflow IPA integrity checks completed successfully, but the artifact was not downloaded for independent local inspection. Local `git diff --check` and `python3 tests/check_commands.py` passed. The environment does not have `xcodebuild`; compilation and iOS tests were performed by the macOS Actions runner. No physical-device validation was performed for this checkpoint. AirPlay receiver routing and independent external-display behavior remain explicitly outstanding on physical hardware.

Next recommended cohesive subsystem: isolate the Captions panel from `StudioModel` to `CaptionStore`, passing render/inspection disabled state and caption-generation callback explicitly. Acceptance criteria: cue list, transcription status/progress, edits/removal, cancel, SRT export/share read only `CaptionStore`; generation continues to use the currently selected library source URL through composition-root coordination; do not duplicate cue or selected-source state. Regression coverage: cue persistence per media item, editing/removal and SRT output, generation cancel/error states as feasible with current SpeechTranscriber availability, plus UI presentation/disabled-state coverage. Other `StudioView` facade uses remain for focused edit panels, render/export, assistant, and cross-store composition. Continue keeping physical AirPlay and external-canvas checks device-only.

Preserve the `StudioModel` composition root while migrating each screen to the narrow store it needs. Keep cross-store coordination (select/import -> load edit recipe/captions/preview, render result -> playback) explicit. Avoid observing playback time at the editor root or making playback depend on library/edit state. `PlaybackController` remains the sole player owner and `PlaybackDesk` continues using AVKit. `LivePreviewCoordinator` owns the Core Image source preview. Keep the current native FFmpeg 9.1 package, captions, Apple export and FFmpeg export paths intact. Store decoding and recipe restoration are compatibility boundaries; retain existing decoding tests and add coverage for each changed behavior.

No code changes or validation were made in the 2026-12-11 continuation: this selected execution environment is Linux and has no `xcodebuild`. Existing CI/device evidence above remains the latest recorded validation. Do not report the PR complete until screen migration, new regression coverage, and a fresh macOS workflow run are present.

## Product brief

Build a personal-use multimedia hub that combines a dependable local media player with an editor and flexible transcoder. Use Apple frameworks and services where they fit; use native FFmpeg for formats and operations AVFoundation does not cover. Personal use allows GPL components when their licenses and notices are followed. Do not copy proprietary code or assets.

The motivating workflow is cleaning noisy family recordings, cropping portrait footage, making a short test render, comparing original and output, exporting HEVC, and watching on a TV. Longer term, the user wants media sharing and library capabilities in addition to editing.

Requirements to build in coherent slices:

- Import and organize local media, then play common and unusual files reliably.
- Provide clear Source/Output comparison, timeline scrubbing, trim, crop, playback speed, volume, and fullscreen playback.
- Use hardware encoding when speed matters and software encoding when quality control matters. Support HEVC/H.265 and H.264, with render settings, progress, cancellation, and sharing.
- Provide cleanup/denoise, detail, color, and audio controls, with short test renders for judging changes.
- Support a dedicated external-display canvas for the app and ordinary AirPlay media playback as separate routes. Keep one authoritative playback state across phone, fullscreen, and external display.
- Build the local editing/player foundation before expanding into network media sharing or server features.

## Rewrite branch and current slice

- Rewrite branch: `rewrite/from-feature-request`.
- The first slice replaces dual AVPlayers and custom AVPlayerLayer transport with one `AVPlayer` that swaps between Source and Output items.
- Playback state is represented by phases (`loading`, `ready`, `playing`, `waiting`, `paused`, `ended`, `failed`) rather than inferred from `rate`.
- `AVPlayerViewController` owns native transport inline and fullscreen; `AVRoutePickerView` provides the native AirPlay route picker. SwiftUI models use `@Observable` / `@Bindable` for narrow state updates.
- The same playback controller is handed between inline and fullscreen; only one player controller is mounted at a time. Source trim handles are shown for the original, while the rendered result has its own playhead.
- Per-video edit recipes survive relaunches. Crop, cleanup, color, audio, and export panels expose a confirmation-protected **Reset** action that restores and saves defaults for the current video.
- The source viewer uses an AVFoundation video composition with Core Image for live crop, color, denoise, and sharpen previews. Unsupported FFmpeg effects stay marked for test-render review. The user confirmed this preview works on an iPhone on 2026-12-06; it changes only the source item in the shared player.
- Source preview and Apple export also support rotation and mirroring through Core Image transforms; quarter turns swap the output dimensions. Apple export reuses the composition and uses `AVAudioMix` for native volume reduction. The Apple engine keeps unsupported FFmpeg-only operations clearly marked and disabled.
- The Captions panel uses iOS 26 SpeechTranscriber for on-device recognition in the device language, preserves cues per video, supports text review/removal, and exports SRT. AVFoundation extracts audio first, with FFmpeg decoding formats Apple cannot extract. Subtitle burn-in is not implemented yet.
- Playback unit tests check one-player identity, item switching, route policy, output clearing, transport settings, a generated local movie that reaches ready, playing, seek, and ended states, playback resuming after a scrub, and reopening a valid source after an unreadable item.
- Run `47343002553` passed 27 unit tests and 1 UI launch test, built the unsigned device app, and verified the IPA after the native live preview was added. The user confirmed the live preview works on-device on 2026-12-06.
- Run `47630839295` passed 28 unit tests and 1 UI launch test, including an AVAssetExportSession test for native crop, Core Image adjustments, and AVAudioMix gain; the unsigned device build and IPA verification also passed.
- Run `47638272818` passed 29 unit tests and 1 UI launch test, including native rotation/mirroring composition and Apple export, then built the unsigned device app, verified the IPA, and uploaded artifacts.
- The user confirmed native rotation/mirroring is good to go on-device on 2026-12-08.
- The module extraction passed the Mac runner at commit `a657804`; the playback lifecycle test and prior UI controls passed at `1564bb6`. Inline AVKit transport, source/result playheads, simulator tests, unsigned device build, and IPA verification passed at `f346ab3` in run `46618200466`.

## Rebuild guardrails

- Keep each change on the rewrite branch until the replacement flow is reviewable and validated. The current app branch and its PR remain separate.
- Keep licensed FFmpeg binaries, provenance, and license notices unless a replacement is chosen deliberately. The repository's FFmpeg binaries are a pinned retired FFmpegKit full-GPL build; do not describe them as current upstream FFmpeg.
- Prefer AVFoundation/AVKit/VideoToolbox for supported local playback and export, and keep FFmpeg as the compatibility and advanced processing engine. A source preview is not filtered unless a render or processing pipeline actually makes it so.
- Keep playback ownership in one session object. Views attach native player controllers; they do not create players, own transport state, or install independent periodic observers.
- Observe `AVPlayer.timeControlStatus` and item readiness/errors. Keep UI observation scoped so playback time does not invalidate the whole library/editor unnecessarily.
- Test playback with real media fixtures and UI flows. Simulator success does not prove AirPlay receiver or external-display behavior; validate those on a physical device.
- Do not request signing credentials. The user signs the unsigned IPA with their existing tool. The signing-free workflow is tracked separately in PR #4.

## Repository map

- `ios/project.yml`: XcodeGen project, iOS 17 minimum, native test targets, and embedded FFmpeg frameworks.
- `ios/LocalCut/App.swift` and `Info.plist`: UIKit lifecycle and external-display scene registration. Preserve external-scene support while rebuilding the UI.
- `ios/LocalCut/PlaybackController.swift`: shared rewrite playback session.
- `ios/LocalCut/PlaybackDesk.swift`: AVKit player controller, route picker, and external canvas view.
- `ios/LocalCut/MediaLibraryStore.swift`: library persistence, import, source probing, compatibility preview, and backward-compatible duration/resolution metadata.
- `ios/LocalCut/EditingProject.swift`: trim, crop, codec, and FFmpeg edit intent with a versioned per-video recipe in local preferences.
- `ios/LocalCut/RenderCoordinator.swift`: Apple/FFmpeg export jobs and diagnostics.
- `ios/LocalCut/StudioModel.swift`: composition root and temporary facade for the migrating screens.
- `ios/LocalCut/StudioView.swift`: phone editor shell with timeline, playback settings, focused sheets, and fullscreen.
- `ios/LocalCut/FFmpegService.swift`: native FFmpeg bridge and encoder/filter argument generation. Reassess and split its responsibilities as the export architecture is rebuilt.
- `ios/LocalCut/Geometry.swift`: crop/trim geometry helpers; review before reusing.
- `ios/LocalCut/Notices/`: bundled third-party license and provenance files.
- `ios/LocalCutTests/` and `ios/LocalCutUITests/`: rewrite these around observable user behavior, preserving real FFmpeg encode coverage.
- `.github/workflows/ios-ipa.yml`: macOS simulator checks and unsigned device IPA build/package/upload. It now has no signing or provisioning steps.

## Validation and delivery

The GitHub Actions workflow is the available macOS/Xcode runner. It installs pinned Fastlane 2.242.0, fetches the pinned FFmpeg frameworks, generates the project, runs the `ios test` and `ios unsigned_app` lanes, packages/verifies the unsigned IPA, and uploads the artifact. Fastlane does not sign or provision; the workflow keeps packaging and framework verification explicit. It publishes direct unsigned releases only on `main`.

Commits `a657804`, `1564bb6`, `f346ab3`, `5bb9c27`, and `7b921ce` passed the macOS workflow, including simulator tests, unsigned device build, IPA package verification, and artifact upload. Run `46627826146` executed 17 tests with no failures; run `46628747780` executed 19 with no failures, including legacy manifest decoding and catalog metadata round-trip. Run `46630210120` executed 20 unit tests and 1 UI launch test with no failures, and passed the unsigned device build, IPA verification, and artifact upload. Run `46630975436` validated the test-preview UI update with the full simulator suite, unsigned device build, IPA verification, and artifact upload. Run `47124359869` validated native caption cue/SRT handling and per-video edit reset with 25 unit tests and 1 UI launch test, unsigned device build, IPA verification, and artifact upload. A successful 10-second test render now switches the shared player to Output, starts playback inline, and closes the export panel; failed renders leave the user in the panel. The suite includes scrub-resume and failed-item recovery coverage. The user confirmed on 2026-12-02 that rotation, PiP, AirPlay, and the dedicated external-display playback all work on a physical device.

## FFmpeg version status

Upstream FFmpeg n9.1 is packaged through FFmpegKitNext v9.0.2 source commit `9f04bf1e3c97def70b98e198cb80a57b43ef5b45`, with the FFmpeg 9.1 compatibility patches recorded in `ios/LocalCut/Notices/FFmpeg-PROVENANCE.txt`. Qualification run 46880455463 passed 20 unit tests (including real x264/x265 encoding and denoise coverage), one UI launch test, an unsigned iOS device build, and IPA verification. The user confirmed the FFmpeg 9.1 build works on their iPhone on 2026-12-02. The standard PR workflow also passed in run 46883429789.

## Native pipeline research

The attached AVFoundation search export is useful as a list of directions, not as API documentation or code to copy. The concrete next architecture step for multi-layer compositing or temporal Metal processing would be an isolated `AVVideoCompositing` implementation with explicit request lifetime, concurrency, pixel-buffer format, and seek/reset handling. Vision optical flow needs same-sized frame pairs, and MetalFX's temporal scaler is designed for per-frame rendering upscaling; neither is a drop-in temporal denoiser or video super-resolution feature. Keep the current AVFoundation/Core Image composition as the working native baseline until a Metal path has independent device and export validation.
