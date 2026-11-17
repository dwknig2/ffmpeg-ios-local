# Local Cut native iOS app

First installable foundation, targeting iOS 17+. The existing browser studio is separate and preserved.

## Build and sideload without a Mac

Open the repository's **Actions → Build iOS IPA**. A change to `ios/` on main also starts it automatically. When the run succeeds, download **LocalCut-unsigned-IPA**, extract the artifact ZIP, and sign/install `LocalCut-unsigned.ipa` using your existing personal signing tool. No Apple account, certificate, or signing secret is sent to GitHub. The IPA is not installable until your tool signs it. Your tool/account determines entitlements and renewal requirements. GitHub-hosted macOS build usage counts against your account's Actions allowance.

The workflow generates the Xcode project with XcodeGen, runs simulator geometry/trim tests, builds a device app, and packages its unsigned .app inside Payload. It does not upload to TestFlight or App Store Connect.

## Included

- Files import with security-scoped, coordinated copying; persistent local library.
- AVPlayer playback and source dimensions/duration.
- Start/end trim controls and playhead marks.
- Original, landscape, portrait and square crops; vertical crop positioning; orientation-aware, even-pixel export sizing.
- Ten-second test and full-range native HEVC/H.264 MP4 exports, progress, cancellation, unique output names, Files visibility, and system sharing.
- A separate external-display scene when iOS/receiver exposes one. Phone controls remain on the phone and the external canvas plays the source. The app does not promise arbitrary AirPlay resolution or removal of aspect-ratio bars. Use Control Center or wired display connection to test; receiver compatibility needs real-device validation.

The source preview is unfiltered. Export a test to inspect the actual crop. Exports are in Files → On My iPhone → Local Cut → Exports. Stay in the foreground during exports; iOS can suspend jobs in the background. Imports take an additional copy of the original; ensure adequate free storage. Originals outside the app are not overwritten. No cloud upload, telemetry, or background-server dependency is included.

## Encoding limits and next slices

This foundation uses AVAssetExportSession's system-managed HEVC/highest-quality presets. It is not a custom VideoToolbox encoder with forced hardware selection or adjustable bitrate. Unsupported source formats or export presets return errors. HDR/color fidelity, long recordings, crop orientation and audio synchronization need real-device validation before important recordings. Files unsupported by AVFoundation need a future FFmpeg playback/decoding integration.

Next slices: Core Image color/cleanup with preview parity; explicit VideoToolbox bitrate/hardware policies; software FFmpeg backend; richer library/network sources; multiple clips/timeline; result playback on the external canvas. There are no placeholder feature buttons for those unimplemented modules.

On macOS: `brew install xcodegen`, then `cd ios && xcodegen generate`; open LocalCut.xcodeproj. Tests live in LocalCutTests. Linux cannot compile Apple frameworks, so the macOS Actions result is the build authority.
