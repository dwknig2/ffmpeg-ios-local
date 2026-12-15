# LCUT-013 verification record

## Scope

Parent: `43c3f7f676d4ae818af2bffd80ec0a02b02e5c10`, development/v0.3.0, draft PR #6. Version 0.3.0 build 7. PR base remains `rewrite/from-feature-request`; no base change, merge, signing change, tag movement or release performed.

Both backends share `ArtifactValidating` and the production `ArtifactValidator`. `RenderArtifact` binds immutable job, original/output descriptors, report, file size, streaming SHA-256 and application/engine versions. `ArtifactValidationReport` distinguishes passed/failed/indeterminate/not-applicable; a required indeterminate result fails closed. `ArtifactValidationError` exposes policy failures. Filesystem/probe/decode failures also prevent publication.

Exports use `Exports/.lcut-staging-<job UUID>/<intended filename>.mp4` plus an owner marker and `provenance.json`. Publication atomically renames the whole directory to `Exports/LocalCut-<job UUID>` with Darwin `RENAME_EXCL`. The final source/file revision and current coordinator ownership checks precede this non-suspending commit. Cancellation received after this commit cannot retract a published file. No prior export is replaced. Cleanup completes before active-job ownership is released; launch recovery only removes direct, marked staging directories in the app-owned namespace.

## Regression traceability

| Requirement | Coverage |
| --- | --- |
| Apple/FFmpeg success | Existing real synthetic-media coordinator exports now pass shared validation and publication |
| Missing/empty/truncated/unreadable output | DamagedOutputValidator integration cases and filesystem/hash tests |
| Streams/duration/dimensions/codec | Pure descriptor policy cases, including missing video/audio, invalid/nonfinite duration and mismatches |
| Indeterminate metadata/custom output | Optional unknown color/depth, required unknown profile, explicit custom codec, custom layout/trim independence |
| Rendering cancellation | Existing Apple preparation and FFmpeg queued/running cancellation tests |
| Validation cancellation/retry/exactly-once | Continuation-controlled ValidationGate; late cancellation cannot alter published terminal outcome |
| Source revision and selection generation | ValidationGate changes revision or reselects the same media before commit |
| Collision/publication failure | Exclusive directory move fails, staged bytes remain; retry succeeds without replacing a completed export |
| Cleanup/recovery/preservation | Scoped marker recovery, cancellation cleanup, successful prior file preservation and cleanup after publication |
| Destination confinement | Reject extra operands, file-writing options, secondary inputs and unsupported filters before custom execution |

## Verification status

Pending final CI result and independently downloaded package inspection. Local command-generation checks and six FFmpeg dependency-promotion tests pass. Linux cannot compile or execute AVFoundation/XCTest. The initial CI compile failure in run 49514004278 was corrected by making the stateless validator initializer nonisolated. Superseded queued runs 49514325024 and 49514627031 were cancelled.

## Limits and next operational checkpoint

- Full A/V decode detects reported decoder errors, not visual fidelity, every semantic corruption or edit correctness. Validation adds a full decode and sequential read to export cost; physical-device resource/performance qualification remains outstanding.
- Trim tolerance is max(150 ms, two reported output frame periods), capped at 500 ms. A/V checks compare available container starts/ends with that tolerance; neither proves perceptual synchronization or whole-file cadence.
- Reported/inferred depth, color and HDR metadata are preserved as evidence, not preservation guarantees. Profile is required only when explicitly requested; custom encoder names are mapped only when reliable. Unsupported custom option/filter forms fail before execution.
- Source revision uses size and modification date, not a source digest. Output SHA-256 binds the published bytes; it does not authenticate their origin. External mutation preserving size/date is outside this revision detector.
- Whole-file cadence, exact proxy timestamp mapping, rational timing and explicit HDR/color policies remain LCUT-007. The shared validator/provenance boundary is its foundation, not its implementation.
- Dependency/source/license reconciliation remains open under LCUT-011. No new native dependency or signing behavior was introduced.
- Historical 49/49 physical-device acceptance belongs only to v0.2.1 build 4. New simulator/package results must not be attributed to physical hardware, AirPlay, PiP or external-display runtime qualification.
