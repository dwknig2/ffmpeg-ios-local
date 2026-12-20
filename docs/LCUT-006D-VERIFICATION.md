# LCUT-006D · Build 18 editor compatibility

## Failure and scope

Build 17 exposed engine selection inside Export. It let a user change the engine without first checking whether the current recipe could run on that original. The owner reported a render failure on device. The precise failing media property is unknown. Variable cadence is one reproducible incompatibility. See the [device ledger](DEVICE-VALIDATION.md).

Development started from 81606d5961c021a4accc35934142364fd93b211d. Draft PR #6 still targets rewrite/from-feature-request and remains nonmergeable. No history, signing, provisioning, dependency, or release changes.

## Editor behavior

| Evidence or selection | Result |
| --- | --- |
| Original still being checked or changed | Both render actions blocked. Stop and retry checks or reselect a changed source. |
| Fresh recording | FFmpeg software, original timing, preserve color. Prefer H.264 for 8-bit H.264 input, HEVC otherwise. Report unsupported inputs. |
| Apple | Require playable original and compatible MP4 preset. Preserve only an exact uniform clock. Offer explicit valid CFR choices for variable or uncertain timing. Require qualified 8-bit SDR. |
| FFmpeg software | Retain qualified VFR and 10-bit HEVC paths. Existing color, filter and resource restrictions apply. Tone mapping requires explicit choice. |
| VideoToolbox | Check the selected codec with the runtime probe and apply the existing limited Rec.709 policy. No automatic fallback. |
| Missing color | Block preservation. Offer explicit interpretation only when permitted. |
| No audio | Disable audio tools, captions and AAC presets. |
| Expert FFmpeg | Keep input and output arguments separate. Allow editing incomplete drafts and block invalid renders. Disable standard effects in expert mode. |

The first engine switch tries the active recipe. If incompatible, the destination can start with separate defaults and the user reviews changed settings. Subsequent switches restore the saved destination profile, subject to fresh checks. Reset targets the active engine and shared trim and crop. It can retain an explicitly chosen clock or color interpretation when preservation is unavailable. Existing saved recipes remain readable.

## Evidence and costs

The editor adds a cancellable whole-stream inspection on selection. Its temporary frame report uses disk proportional to stream length. The cache holds summaries for one selection, keyed by generation and the existing file size and modification time revision. The revision is a change detector. Render-time inspection and output verification remain independent. Large-clip latency, energy consumption and display accuracy need device measurements.

Local checks passed with python tests/check_commands.py, python tests/test_ffmpeg_promotion.py (six tests), python tests/test_vfr_input_scope.py (one synthetic low-light VFR fixture, 150 video-only pairs, minimum SSIM 0.99316) and git diff --check. Host results do not qualify the embedded encoders.

The planner tests use synthetic stream descriptors and decoded timestamp sequences. They cover 24 engine, denoising, timing and deinterlacing combinations, proxy and runtime availability, missing audio, unknown color, 10-bit PQ, saved profiles and reset. The integration fixture drops every fifth frame at index two from a 12 fps FFmpeg test pattern. It checks one scan across repeated edits, actual publication, revision invalidation and retention of the previous export. The UI fixture uses two seconds of tagged 320×180 H.264 at 12 fps with AAC and exercises an engine-only switch through Apple export.

## macOS CI history

- 3448d58852b98b14dbc4eac4a68bdb4a87789386 introduced the editor and shared planning path. [Run 50549270417](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50549270417) passed 138 unit and 3 UI tests. Test bundle 17335105530. Intermediate IPA artifact 17334413036, ZIP SHA-256 9a864a0b700678d3e2c84536b1c828f5748259a60f3826703de14cd5db61c91c, IPA SHA-256 b4394987dacb8b3f6195c036f103c80e67f287dd1c806feb02a64a2570263113.
- 7c3fbb041fb9e35e3aab34febb719b4693377b1e added conflict resolutions, revision handling and end-to-end regressions. [Run 50549769554](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50549769554) failed with one failure in 139 unit tests. All four UI tests passed including the engine-only switch. The active probe cancellation test timed out awaiting the first observable report write. Test bundle 17335102049. This run did not produce a candidate.
- ae3fbaa6f4d6dd4c724b6d62440579e544bc54d1 changed only that test. PTS-only CSV can buffer many frames before the first filesystem write. The test now uses compact frame fields like the production scan and checks file attributes directly. It reports worker errors on timeout. The exact scheduling and buffering on the failed runner are unknown. The five-second guard, 108,000-frame workload, active cancellation, partial output bounds and real worker retry remain in place.

## Build 18 · LCUT-006D · physical retest passed 13/13

Build 17 failed the engine-only switch on device. Build 18 moves engine selection to the editing workspace and evaluates proposed changes through the execution planner. Apple requires explicit CFR for variable timing. FFmpeg preservation remains available for qualified sources. Each engine retains its settings. Source evidence is cached for the selected recording and verified again at export.

[CI 50550932489](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50550932489) passed 139 unit and 4 UI tests on ae3fbaa6f4d6dd4c724b6d62440579e544bc54d1. [Unsigned ARM64 IPA ZIP 17335791167](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50550932489/artifacts/17335791167) · [test results 17335935452](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50550932489/artifacts/17335935452).

- ZIP SHA-256 `755340b3b73c01a5544aac400b2624bac3eebb6fefdc013afb4d79e897a93056`
- IPA SHA-256 `92c17eabd3e16f01ff530c3be773f634a5583a8b2ff9a19c4b5ae0174aa41732`

The owner passed all 13 checks on device, including both engines on the original Android recording, FFmpeg settings restoration, AirPlay without mirroring, cancellation and retry. No observations were recorded. This closes the reported remediation gate. LCUT-011 remains open. Keep PR #6 draft with its existing nonmergeable base.

Job 155979704932 completed the debug simulator tests, unsigned iPhoneOS build and packaging. The active probe test passed in 0.323 s. The UI engine switch test passed on a synthetic uniform source. The original failing recording was unavailable to CI. Test results ZIP SHA-256 dc58e588b4e5e368d7a80f4754778ac83fd1a8654f3de19091231557d03a5f35.

Both successful runs were independently downloaded and checked for ZIP digest, CRC, IPA integrity, version 0.3.0 Build 18, ARM64, primary and external scene delegates, notices and exact executable hashes of the eight embedded frameworks. Neither app contained an embedded provisioning profile, app signature resources or simulator fixture flags.

## Open gates

See the [device results and extended checklist](DEVICE-VALIDATION.md). Build 4 of v0.2.1 remains the accepted rollback. The device retest clears the reported defect prerequisite for subsequent work. Production optical flow and new acceleration still require separate qualification. LCUT-011 licensing and corresponding-source work remains open.
