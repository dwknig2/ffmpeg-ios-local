# Native processing · Phase 3 qualification

Build 23 at `94a2c24868fe7b9446ec7ffc4503e5035f09398f` is the accepted automated Phase 2 baseline. [Build 23 IPA](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50684290529/artifacts/17389943294) and [verification](NATIVE-VALIDATION.md). Build 18 remains the device-accepted development rollback. Keep v0.2.1 Build 4 as the release rollback. Keep PR #6 draft on its existing nonmergeable base.

## Production hold

Build 23 physical acceptance is pending. The enabled production matrix stays at Build 23. Task-local qualification overrides are scoped to individual tests in Debug. They have no user-facing setting, launch argument or saved preference. Release builds omit the override. Passing an experimental gate permits the next isolated experiment only. Before production expansion, obtain device acceptance of Build 23 and qualify the new combination separately. Failed or unavailable evidence blocks the corresponding gate. No implicit switch to legacy execution.

### Build 23 physical record to collect

Use the existing Build 23 artifact. Confirm version, build, device model, OS, available space and original clip properties. Record pass, fail or untested with an observation per case. Include the exported provenance where available and exclude private media from logs.

| Case | Evidence needed | Status |
| --- | --- | --- |
| Original low-light Android recording | Import from Photos and Files, confirm orientation, clock, tags and VFR diagnosis | Pending |
| Engine selection | Apple rejects unsupported timing preservation, explicit CFR available, prior settings restored on switching back | Pending |
| Native AVC playback and export | Tagged limited Rec.709 input at zero start, silent and with AAC. Confirm result playback and native provider in provenance | Pending |
| Timing and audio | Fractional trim, markers near start and end, delayed audio, no drift or lost tail | Pending |
| Negative cases | Unavailable color, unsupported codec and nonzero start are handled with the expected limitations | Pending |
| Interruption | Stop inspection, cancel encoding and validation, retry, verify no stale result or lost previous file | Pending |
| Routing | AirPlay audio and video without mirroring, local controls, disconnect, PiP and independent display | Pending |
| Sustained use | Long 720p and 1080p, disk growth, heat, responsiveness, background and relaunch, export replay and sharing | Pending |

### Qualification order

1. **3A HEVC Main.** Verify Main profile, 8-bit 4:2:0 limited Rec.709, native decode, encode, independent validation, staging and publication. Test malformed NAL length, forbidden bit, invalid layer and temporal ID, missing first slice, reserved type, truncation and mutation. Verify Main10 and HDR remain excluded. Reject any legacy worker or version query.
2. **3B native export controls.** Separate video-only intent from source silence and validate actual absence of audio. Resolve explicit quality and average bitrate as mutually exclusive choices against the selected encoder. Exercise unsupported settings and observable output differences. Check dimensions, display transform, range, tags, cancellation and retry.
3. **3C native timing.** Stream AVAssetReader/AVAssetWriter samples against rational clocks. Compare every selected VFR position against original evidence, use explicit CFR grids, test fractional trim boundaries, reordered pictures, gaps, offsets and tail coverage. Do not apply input reinterpretation or synthesize intermediate pictures.
4. **3D high depth and color.** Independently gate Main10, PQ, HLG, limited and full range, and a named tone transform. Require reference decoded signal values and metadata for each combination. Include negative cases for ambiguous or contradictory tags, dynamic metadata, silent precision loss and unauthorized transforms. A successful encode alone is insufficient.

Retain per-increment implementation identities, fixture provenance, test results, package identities and unsupported cases. No product change to licensing, dependency pins, signing or publication. [LCUT-011](LCUT-011.md) proceeds independently.

## 3A · Build 24 qualification

Implementation `ac6bc8c91e504c4529e4c390463463368d1aa0de` passed [50698382600](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50698382600) with 158 unit and 5 UI tests. [Results 17396365248](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50698382600/artifacts/17396365248). [Release configuration IPA 17396315483](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50698382600/artifacts/17396315483) retains the Build 23 routing rules. Independent package verification confirmed ARM64, both scenes, version, notices and framework hashes.

- ZIP SHA-256 `732bd713a2fc3002bf35c1912ec5d352ac5c2662620f53e9a3f02d066695782f`
- IPA SHA-256 `cd04ae8a4fb8edd3c75bb8c461f734dcaf6352077c0ab58fd35a3d2be8dceabc`

The fixed test-only movie `main24.mp4` has SHA-256 `650ec30fae720f0883a5363f17cf17df47b0ad4c83a600e993d5c929b61fb991`. It uses the existing offline synthetic testsrc2 fixture process with x265 Main, hvc1, 320×192, 24 pictures at 24 fps on a 24 kHz clock, limited 8-bit 4:2:0 Rec.709 and no audio. No generator or new legacy command is added to the app or CI. The DEBUG-only scope checks selection, native preset availability, Apple encoding, compressed and decoded inspections, SHA-256 and publication. Neither the legacy worker nor its version getter was called. The control clip passed. All eight mutations failed as required. Three invalid header fields, oversized unit, missing first slice and reserved type failed the HEVC parser. Truncation failed opening. The post-encode byte mutation failed the digest comparison even though the decoder returned pictures. Main10 PQ/HLG were rejected by the gate. This is a silent, single-layer Main sample qualification. It grants no device, HDR or general HEVC clearance.

## 3B · Build 25 qualification

Implementation `fb03d960955dc00226e2fe7d73564332be6ec68d` passed [50700385858](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50700385858) with 159 unit and 5 UI tests. [Results 17396357605](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50700385858/artifacts/17396357605). [Release configuration IPA 17397205193](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50700385858/artifacts/17397205193) verified independently with the unchanged production gate.

- ZIP SHA-256 `3f7a7090ef54a33c27de3d4e45601f58db950af0e4fd6d8ad727ec0bbfe99634`
- IPA SHA-256 `ae7c447402c18fdb03557c695a37cfb575948a9bc4aa7417ce06594992729a15`

The Debug writer trial freezes the control in the recipe and graph, resolves it through the planner and uses AVAssetReader and AVAssetWriter with the VideoToolbox H.264 High profile constant, an explicit average bitrate and frame reordering disabled. There is no direct hardware-session claim. Quality tiers are target-rate presets of 0.08, 0.2 and 0.5 bits per pixel per frame, with a 64 kbit/s floor and an 80 Mbit/s upper limit. An explicit bitrate replaces the tier. The rate target is an encoder request. Neither exact file size nor constant perceptual quality is guaranteed.

The original 64×96 12 fps two-second AVC fixture includes AAC. The experiment explicitly removes audio and checks the absence of audio in the published file. At 250,000 bit/s the result occupied 26,891 bytes. The detail tier at the 64,000 bit/s floor produced 14,815 bytes. Both passed native validation with 24 pictures, original resolution, identity display transform and limited Rec.709. Invalid bitrate and nontrial Apple removal were rejected. The writer excludes nonidentity transforms and unrelated effects to avoid applying unverified geometry or dropping operations. It does not implement retained-audio muxing. Existing preset paths remain available.

## 3C · Build 26 qualification

Implementation `d8303b4d2d8072cd903f823ad7c29e3f99e2cdac` passed [50702309599](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50702309599) with 160 unit and 5 UI tests. [Results 17397860252](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50702309599/artifacts/17397860252). [Release configuration IPA 17397363528](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50702309599/artifacts/17397363528) verified independently.

- ZIP SHA-256 `cb6bf19e171de01d8f60b21f1e6212784e6b87ae9df6dbf13cc39ad5d7aa3917`
- IPA SHA-256 `05615da413040cb25c558f61680c0ff5db7e236e38b3af662ceced7c59e145d5`

Debug only. The native video-only trial reads decoded presentation order and appends CVPixelBuffers at original times when preserving. Variable timing has no implied CFR clock. An average rate may inform a quality-tier budget, never output timing. Job-owned disk evidence holds eight bytes per source presentation. The validator checks each output position within one output tick plus one nanosecond and requires exact coverage. The test independently decoded the published variable22 movie and compared every PTS exactly against the 24 Hz grid with indices 3, 4 and 14 absent. All 21 matched.

For explicit CFR the writer holds the latest source frame at each rational output point. The next frame owns the point at equality. No interpolation, speed change or input rate reinterpretation occurs. A 125 ms to 625.5 ms trim produced 15 presentations at n × 1001/30000 s, with a 500.5 ms movie duration within 50 μs. Both tests used original identity-oriented limited Rec.709 AVC, no audio and no effects. Original VFR preservation is limited to whole-source video. Arbitrary trimmed VFR and retimed audio are unqualified. No live editor setting enables these experiments.
