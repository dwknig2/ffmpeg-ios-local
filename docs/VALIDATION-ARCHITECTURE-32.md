# Build 32 validation and performance

The UI saves a draft without requiring an execution plan. Preview, execution and post-processing each have a separate validation boundary. Runtime reports carry requested and performed depth. Missing evidence is recorded as unknown or omitted with a reason.

## Depths

- **Quick** checks writer completion, nonempty file and streaming digest, essential stream metadata, geometry, approximate duration, color-policy evidence and three representative decoded picture times. It omits full output A/V decode, complete cadence and packet-sample inspection. When the export contract is VFR preservation, interpolation, a color experiment, motion provenance or a compatibility validator requires it, the current native validator runs at a stronger depth and records actual depth.
- **Standard** checks required streams and output characteristics, native decoded timeline and applicable audio offset, color and geometry. Apple native supported jobs use `NativeArtifactValidator` without FFprobe or FFmpeg.
- **Exhaustive** repeats full output validation, fingerprints source and validates provenance evidence where applicable. Auditing a published artifact creates a job-owned hard link, checks its prior digest and performs validation without re-encoding or replacing the completed path.

## Native output validation

The validator is selected from immutable source, codec, resolved output color, timing, audio and backend evidence. An explicit interpretation of unknown source tags remains distinct from source preservation and can use the native validator; output tags and decoded format still must match that resolved policy. Full-range writer support is not inferred from validator availability: the native check reports any emitted range change and blocks publication. The native reader enumerates compressed and decoded samples and PCM for supported contracts. Unsupported metadata or capabilities are not claimed as passed.

`RenderPolicy` reuses selection- and revision-matched immutable source evidence. Standard native VFR preservation validates the bounded selected time range. CFR output needs no duplicate full-source timing pass. Quick sample output uses representative decoded locations when the selected native contract allows it. Provenance records `sourceCacheHit`, source-rescan count, source preparation, stream checks, frame checks, decoded timeline, hashing, publication and actual validation provider. `Apple-native isolation` is evaluated from the render's TaskLocal trace, which records FFmpeg/FFprobe worker and version calls for that job only; process-wide counters are not used to attribute a render.

## Report fields and existing measurements

A `RenderArtifact.report` records requested/performed validation, criterion state, required status, detail, duration and notes. `PerformanceSample` records stage durations, working-set samples, temporary bytes, progress and cancellation cleanup. The editor holds source evidence by source revision and selection generation. Frame comparisons use a PTS-local bounded window and a cache keyed by source revision and processing settings.

The historical Build 31.7 measurement remains the comparison reference only: a 10-second output took 165.3448 seconds total, with 161.6152 seconds in frame checking, 312,344,576 bytes peak RSS and 17,460,942 bytes temporary storage. This was a physical-device report from a 578.9867-second input. The 159.29 seconds unattributed within the frame-check stage was a hypothesis for redundant original-source scan, not a proven root cause.

Build 32 provides deterministic 12-second and 120-second HEVC Main VFR fixture inputs to the same ten-second H.264 conversion request. The automated test prints per-depth stage measurements and asserts the unchanged source-evidence cache is reused. A simulator measurement is not an A18 benchmark. Populate the result table below from the successful workflow and repeat it on the device with Instruments before claiming hardware improvement.

| Fixture source length | Quick total | Quick output decode | Quick source rescans | Standard total | Standard output decode | Standard source rescans |
|---:|---:|---:|---:|---:|---:|---:|
| 12 s | pending | pending | pending | pending | pending | pending |
| 120 s | pending | pending | pending | pending | pending | pending |

## Cancellation and cache interpretation

Cancellation is checked while reading or hashing and before final publication. Job ownership remains held through cleanup. Published output is never reopened for writing. Cache hit means immutable source evidence was accepted after identity, revision and generation checks. A cache miss may legitimately inspect the selected source once; a repeated whole-source scan inside output validation needs a separate measured entry and a reason.
