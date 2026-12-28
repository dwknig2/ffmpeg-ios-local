# LCUT-008 Phase 2 · native artifact validation

Baseline [Build 22](NATIVE-INSPECTION.md) at `d590d3ac3a9ddbb68364202a84eecece4da78d2c`. This increment changes the validator for a subset of Apple exports. It adds no FFmpeg commands, dependencies or codec support.

## Routing and evidence

The Export panel and `ArtifactValidator` use the same `NativeArtifactValidator.supports` predicate. The job also needs a resolved Apple rate. Routing is fixed before reading output. Unsupported jobs keep the existing compatibility validator. A missing or failed native check cannot trigger a legacy retry. Only the comparison test deliberately uses both validators.

> **Build 32.12 update:** The scope above records the original Build 23 Phase 2 gate and remains historical. Current Apple validator routing no longer encodes that Build 28 qualification matrix. A native-inspected Apple job targeting H.264 or HEVC selects `NativeArtifactValidator`; it then checks the immutable job's actual output evidence and requested criteria. Unknown properties can produce indeterminate validation and prevent publication. Apple jobs do not fall through to FFprobe or FFmpeg.

| Boundary | Native case | Outside the gate |
| --- | --- | --- |
| Source | Native inspection of one H.264 track, 8-bit limited Rec.709 with identified primaries, transfer and matrix, no reported extra HDR side data, first decoded video PTS zero. Optional single AAC track. One nonempty edit segment per track. | HEVC input, high depth, full range, unknown tags, extra reported HDR data, nonzero video start, other audio codecs and compatibility inspection |
| Operation | Existing approved Apple H.264 plan with a resolved rational composition rate. Preserve exact uniform cadence or explicitly convert to CFR. | FFmpeg plans and Apple HEVC stay on compatibility validation. Apple VFR preservation remains blocked by the planner. |
| Output | Local, nonfragmented MP4, one H.264 video, identity transform, expected baked geometry, limited 8-bit 4:2:0 Rec.709 and decoded 420v attachments. Match audio presence and require AAC when present. | Any mismatch, unsupported data layout or missing required output evidence fails this job |
| Assurance | Compressed payloads, reader termination, delivered frames, PCM, exact presentation grid, track coverage, encoded and decoded color, stream policy and writer digest | No guarantee of perceptual fidelity, undetectable encoder damage, absence of decoder concealment, signal synchronization or device performance |

The native route reuses completed native evidence only for the same revision and selection generation. The source stamp checks size and modification time. It is not a source-content hash. The planner still revalidates intent and capabilities. The source is checked again during validation and in the non-suspending publication transaction.

The coordinator takes a streaming SHA-256 of the completed writer file, records it in a job copy and checks ownership before validation. Native validation reopens staging with `NativeInspection`. It checks top-level MP4 lengths, presence of media and a single movie box. Compressed and decoded AVAssetReader passes must reach completed status with nonempty samples for every selected A/V track. AVC samples must have bounded, length-prefixed units with valid headers and a coded slice. Audio packets must contain bytes. Video planes, dimensions, attachment consistency and PCM buffer format and byte coverage are checked as samples arrive. The existing report verifies container, requested codec, geometry, orientation, duration, color contract and identity.

The validator compares each video PTS to its rational frame index within one output tick plus 1 ns. Decoded presentation count must match compressed pictures. Preserve mode also checks the exact number of source positions in the half-open trim using the original uniform clock. Grid coverage tolerance is one frame plus 1 μs. The video edit end must agree with the job within one tick plus 1 ms. Decompressed pictures can lack a duration. Adjacent timestamps establish interior intervals and the nonempty edit end bounds the last frame. The report marks unavailable last-buffer duration indeterminate. A missing PTS, impossible tail or gap fails.

PCM timestamps must be continuous within one track tick plus 1 ns. The decoder must supply actual PCM data. The span and tail check allows up to 2,048 samples for AAC padding. The original decoded offset check remains one frame plus 25 ms, capped at 150 ms. A fully trimmed zero-duration audio buffer requires trim metadata. The flash and tone regression separately measures decoded signal offset on its synthetic marker fixture.

After decoding, the shared finalizer streams SHA-256 again and compares the result to the writer digest. It verifies the staged revision, seals provenance and leaves publication to the existing exclusive directory rename. Cancellation and selection changes retain job ownership through cleanup. A changed byte after the first hash fails even when the media remains playable. AVAssetReader does not provide universal proof against concealment. The report leaves this indeterminate. A syntactically valid change already present when the writer digest is captured may evade detection if it preserves metadata, framing and timing and the decoder reports no error. A full semantic comparison to a lossless reference is outside this gate.

## Reproduction

Run the existing macOS `ios-ipa.yml` workflow. The test suite uses immutable synthetic assets described in [Phase 1](NATIVE-INSPECTION.md). `NativeArtifactTests` imports the 96×64 fractional silent clip and rejects any FFmpeg command, FFprobe worker or FFmpeg version query from selection through publication, cancellation and retry. This gate excludes the separate launch version display, the app's legacy linkage and other test setup. A native reader test cancels after the compressed pass as decoded video begins. A stale-revision test changes only a synthetic copy.

`testGroundTruthComparison` evaluates both validators on job-owned copies. The valid clip contains 30 frames at 30000/1001. Mutations include a 40-byte tail cut, malformed file, forbidden IDR bit, oversized NAL, changed SEI text after the writer hash, wrong transfer, missing color tags and a substituted display matrix. The VFR fixture violates the requested grid. The expected result comes from the mutation, independent of legacy behavior. The test-only comparison sends the original job to the Build 22 path without the new writer receipt.

`testNativeValidationStageCosts` uses the existing synthetic 64×96, 12 fps, limited Rec.709 H.264 and 48 kHz AAC fixture. Fixture creation precedes the worker guard. It exercises Apple encoding, validation and publication. The per-pass counters use monotonic elapsed time from reader construction through completion. The video column excludes the attachment loop, which is timed separately. Compressed time adds both tracks. PCM includes delivery, timing and payload checks. These wall times include scheduling and progress costs. Render totals include encoding, validation and both hashes. Only one simulator observation per duration, with no sustained thermal or real-camera claim.

## Build 23 automated qualification

Implementation `cb8f7b0a3b8bafc03943bb6ae681163732247dc8` passed [CI 50684290529](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50684290529) with 155 unit tests and 5 UI tests, zero failures. The Build 22 baseline was 150 and 5. Local command generation, six dependency promotion tests, VFR input scope, benchmark checks and whitespace checks passed. The downloaded ZIP archives matched the Actions digests. Independent IPA inspection confirmed iPhoneOS 0.3.0 (23), ARM64, primary and external scenes, notices, CRC and all eight inventory hashes. No test movies, embedded provisioning profile or signature directories were present.

| Artifact | SHA-256 |
| --- | --- |
| [Unsigned ZIP 17389943294](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50684290529/artifacts/17389943294) | `f6c3d7f8eb058f2afa8f08dae0d97f733badd45c73cddcd49fb246e03caccd0a` |
| LocalCut-unsigned.ipa | `39da2a120df4b59234f1317c14f7a45454757c5f4f5a61a39eea770af0cd77b9` |
| [Test results ZIP 17390221988](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50684290529/artifacts/17390221988) | `aa63a4913718245bdb1025e26e37e952229f00973cb886de9780afce4958b857` |

Runs 50680428001 and 50680581540 rejected good video because decoded buffer durations were unavailable. Run 50682279599 passed after the interval and track-tail change. Its diagnostic trace showed 1,440 decoded presentations at 7,500-tick intervals on a 90 kHz video track, no decoded duration values, 1,440 compressed pictures with 7,500-tick durations and 5,760,000 PCM samples on the 120-second fixture. The final run removed diagnostic dumps, isolated the rotation and missing-tag mutations from cadence, strengthened packet checks, added cancellation and stale-source coverage and displayed the selected validator.

### Ground truth and [raw results](../benchmarks/build23-validation.txt)

| Fixture | Required | Native | Legacy comparison |
| --- | --- | --- | --- |
| Unchanged fractional clip | Accept | Accept | Accept |
| Cut 40 bytes from movie tail | Reject | Reject | Accept |
| Invalid IDR header, oversized NAL, malformed container | Reject each | Reject each | Reject each |
| Changed SEI after writer digest | Reject | Reject | Accept |
| Unspecified nclx primaries, transfer and matrix | Reject | Reject | Accept |
| PQ tag on the 8-bit reference, display rotation, wrong presentation grid | Reject each | Reject each | Reject each |

Native matched 10/10. The legacy comparison had no writer digest. Unspecified container fields can coexist with in-band color data. The native contract requires the explicit output evidence here. These tests do not estimate detection rates for arbitrary corruptions. The compatibility cases remain subject to those limitations.

### Stage measurements

| Media length | Compressed A/V ms | Video ms | PCM ms | Attachments ms | Sum ms | Full render s | Peak RSS bytes | Peak temporary bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 3 s | 9.32 | 23.45 | 44.66 | 0.38 | 77.81 | 0.936 | 263405568 | 67752 |
| 120 s | 75.39 | 548.08 | 136.26 | 15.64 | 775.38 | 14.768 | 267829248 | 3630442 |

The sum covers four reader components only. It excludes file hashing, track loading, policy evaluation, sealing and publication. RSS and temporary storage are sampled across the entire render. Video was the largest observed long-clip reader cost. These figures cannot establish an improvement over Build 22 source inspection or phone performance.

### Build 23 physical qualification

The owner reported [eight passes in eight device checks](PHASE-3.md#build-23-physical-qualification) with no observations. Sustained 720p and 1080p operation was stable and responsive. Per-pass timings, audio offsets, silent video and edit lists were not separately reported.

### Next gate

Prepare separate device qualification of HEVC Main 8-bit limited Rec.709 SDR. Continue profiling both hash passes. Extend the corruption corpus with damaged but syntactically decodable slices and AAC payloads. Qualify each additional source, codec or color combination independently. Preserve the Build 18 device rollback, v0.2.1 Build 4 release rollback and open [LCUT-011 obligations](LCUT-011.md).
