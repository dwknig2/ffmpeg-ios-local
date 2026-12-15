# LocalCut 0.2.1 build 4 — release candidate notes

## Candidate identity

- Implementation: `4fe8a4d8c2741eed9c11eb4c16fc6044aa8cab35`
- Unsigned IPA: [Actions artifact 16611802671](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/48961945839/artifacts/16611802671)
- IPA SHA-256: `e83c1dd8324a72cc9f07d610418e54307995a33e580bf117b1b092789a87c814`
- Automated validation: [Actions run 48961945839](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/48961945839) and [PR run 48961952390](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/48961952390)
- Physical-device acceptance: user reports all 49 acceptance checks passed on this candidate, including AirPlay receiver and independent external-display behavior. Device model, OS, test date, and per-test results were not supplied; see [DEVICE-VALIDATION.md](DEVICE-VALIDATION.md).

This candidate was published unchanged as [v0.2.1](https://github.com/dwknig2/ffmpeg-ios-local/releases/tag/v0.2.1) on 2026-12-12; the publication workflow verified the accepted unsigned IPA digest. Personal signing is still required. This clarification is on the development branch only; the release tag remains unchanged.

## Highlights

- One shared AVPlayer across source/output selection, inline and fullscreen AVKit transport, AirPlay routing, and the external canvas.
- Persistent per-media editing recipes, timeline trim/scrub, crop and transform controls, Core Image source preview, captions review/SRT export, and a constrained on-device Edit Recipe Assistant where supported.
- Apple AVFoundation export and native FFmpeg 9.1 processing/export paths, including test renders, progress, cancellation, sharing, and output playback handoff.
- Focused feature views and stores; cross-store coordination remains in `StudioCompositionRoot`.

## Known limitations

- The IPA is unsigned and must be signed by the user's established personal tool. The workflow does not sign, provision, upload to TestFlight, or publish an App Store build.
- Source playback and metadata rely on AVFoundation. Unsupported sources may require a temporary FFmpeg proxy, which consumes time and storage; FFmpeg is not a universal in-place player.
- The Core Image live preview covers the native subset of edit settings. FFmpeg-only effects and custom output arguments require a test render for review. The Apple engine does not apply FFmpeg-only effects.
- Captions can be transcribed on supported iOS 26 devices and exported as SRT; subtitle burn-in is not implemented. Foundation Models for Edit Recipe Assistant also require supported iOS 26 hardware/software and availability.
- The Apple export uses system-managed presets; it does not expose forced hardware selection or arbitrary bitrate control. Hardware/thermal limits and foreground execution constraints remain device-dependent.
- FFmpeg output is MP4. Custom arguments are limited to one input/output under the app's existing validation. The current framework package is full-GPL and includes x264/x265; notices and provenance are included in the repository.
- Physical-device acceptance is user-reported as 49/49 for this exact candidate, but no device/software identifiers or test logs were supplied. The report does not establish compatibility with every device or source format.
