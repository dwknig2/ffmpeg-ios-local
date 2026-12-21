# Build 28 · Phase 3A physical qualification

**Physical qualification passed 8/8.** The owner reported “All checks passed” on 2026-12-21 for the eight Build 28 device checks. This records aggregate acceptance for the silent HEVC Main 8-bit limited-range Rec.709 SDR trial. No separate device details, counter logs or exported provenance were supplied. Phases 3B–3D remain independently unqualified on device. Build 23 remains the prior validated baseline. Keep Build 18 as the development rollback and v0.2.1 Build 4 as the release rollback. This candidate expires with build number 28. Do not promote HEVC on simulator evidence.

## Prepare a clean run

1. Download the [unsigned ARM64 package](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50728450041/artifacts/17408505279), extract the IPA, sign it with your usual authorized tool and preserve version 0.3.0 and build 28. The recorded IPA hash applies before signing.
2. Download [main24.mp4](https://raw.githubusercontent.com/dwknig2/ffmpeg-ios-local/e9bcf2f9a18f6bd6d0d12cc20379fd5a3492c006/ios/LocalCutTests/Fixtures/main24.mp4) to Files. Use the original file to avoid conversion. It is the same 26,400-byte test movie used in the automated gate. SHA-256 is `650ec30fae720f0883a5363f17cf17df47b0ad4c83a600e993d5c929b61fb991`.
3. Fully quit and relaunch Local Cut. Record the device model and iOS version. Start with the HEVC check. Avoid compatibility inspection, FFmpeg tools, proxy creation and unrelated jobs until the zero-call check is complete. The counters include all worker starts and version queries in this process, including prior jobs.
4. Mark each check PASS, FAIL or UNTESTED. Record exact failures, the two counter values and any unexpected changes. A missing preset, unavailable evidence or fallback cannot count as a pass.

## Device checklist

| Check | Expected result |
| --- | --- |
| Import from Files | Apple inspection completes without a compatibility prompt. The original plays a silent, moving test pattern for one second. |
| Select Apple in the workspace, then Export | Choose HEVC, Keep original, Preserve source color, original geometry, no effects and the entire clip. The panel identifies the Build 28 trial and NativeArtifactValidator. |
| Export selected range | Export completes and the result plays without a black frame, rotation, unexpected crop or visible color shift. Expect silent HEVC Main, 8-bit 4:2:0 limited Rec.709 SDR, 320 × 192, 24 frames at 24 fps, starting at zero. |
| Legacy audit | The result reports **workers 0 · version queries 0**. Record both values before opening other tools. |
| Inspect Files → Local Cut → Exports | A new job directory contains an MP4 and provenance.json. Check the fields below. The original file remains unchanged. |
| Cancel and retry | Keep the first successful file. Cancel another export before completion. Expect cancellation, no partial published job and a successful retry in a new directory. The first export must still play. |
| Scope limits | With Apple and HEVC selected, changing cadence or applying effects must be unavailable or block rendering. The [Main10 PQ negative control](https://raw.githubusercontent.com/dwknig2/ffmpeg-ios-local/e9bcf2f9a18f6bd6d0d12cc20379fd5a3492c006/ios/LocalCutTests/Fixtures/pq27.mp4) must never offer the native 3A trial. Do not authorize compatibility processing for this check. |
| H.264 regression | Reuse a Build 23 supported H.264 limited Rec.709 recording with Apple and H.264 selected. Confirm native validation, playback and expected audio. |

The one-second clip can finish before cancellation. A completed export is not a cancellation pass. If necessary use a longer silent, unrotated Main 8-bit 4:2:0 limited Rec.709 clip with an exact constant cadence and zero start. Record its properties or leave the cancellation check untested.

## What to verify in provenance.json

- `applicationVersion` is `0.3.0 (28)`. The job identifies Apple and HEVC. The source and output have separate descriptors.
- `processingEngineVersion` identifies AVAssetReader inspection and NativeArtifactValidator using AVAssetReader, Core Media and Core Video for Phase 3A.
- In `report.criteria`, the required HEVC Main, decoded timeline, decoded format, decode integrity and encoder bytes checks pass. The Phase 3A process audit is informational and records the counters before sealing. The app also reads the counters immediately after publication.
- `job.encoderDigest` equals `sha256` for that MP4. Output bytes can differ by device and encoder. The input fixture hash is not an expected output hash.
- Decoder concealment remains indeterminate. Reader completion, compressed framing, timeline coverage and matching hashes cannot prove the absence of all concealed codec errors.

The trial uses the Apple preset, native evidence and native validation. Existing compatibility paths remain outside the trial. Phase 3B–3D writer, timing and HDR experiments are unavailable in the Release IPA. [LCUT-011](LCUT-011.md) remains open.

## Automated qualification

Starting point `2cdbdac488bacfaef5deef98504bcf48fc5c17e1`. The initial routing change passed [50727007397](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50727007397). Adding the process audit exposed a caption modifier compile failure in [50727192483](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50727192483). Use only the corrected candidate below.

Implementation `e9bcf2f9a18f6bd6d0d12cc20379fd5a3492c006` passed [50728450041](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50728450041) with 168 unit and 5 UI tests, zero failures. [Test results 17407877083](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50728450041/artifacts/17407877083). The HEVC test cancels during output inspection, retries and reads back the published provenance. Legacy worker and version hooks fail the test on invocation. The clean control passed. The downloaded test results confirm rejection of all eight mutations covering the forbidden bit, layer, temporal ID, oversized unit, missing first slice, reserved NAL type, truncation and post-encoding byte mutation.

Independent inspection of [artifact 17408505279](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50728450041/artifacts/17408505279) confirmed version and build, ARM64, both scene registrations, notices and eight embedded binary hashes. The Release executable includes the HEVC candidate and audit strings. No writer, full-range or color trial type names or fixture movies were found.

- ZIP SHA-256 `9a7d0f9638e8f7925caab85a1fdd75e43376d92002630b7c05504edc0517d9b7`
- IPA SHA-256 `59a5c1ecdc3000022e36324a027f4f50b8ed4017d9a6f02fb7bf04a36eb59687`
