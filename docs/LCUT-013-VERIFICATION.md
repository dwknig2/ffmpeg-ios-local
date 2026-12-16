# LCUT-013 verification record

## Scope

Parent: `43c3f7f676d4ae818af2bffd80ec0a02b02e5c10`, development/v0.3.0, draft PR #6. Version 0.3.0 build 7. PR base remains `rewrite/from-feature-request`; no base change, merge, signing change, tag movement or release performed.

Both backends share `ArtifactValidating` and the production `ArtifactValidator`. `RenderArtifact` binds immutable job, original/output descriptors, report, file size, streaming SHA-256 and application/engine versions. `ArtifactValidationReport` distinguishes passed/failed/indeterminate/not-applicable; a required indeterminate result fails closed. `ArtifactValidationError` exposes policy failures. Filesystem/probe/decode failures also prevent publication.

Exports use `Exports/.lcut-staging-<job UUID>/<intended filename>.mp4` plus an owner marker and `provenance.json`. Publication atomically renames the whole directory to `Exports/LocalCut-<job UUID>` with Darwin `RENAME_EXCL`. The final source/file revision and current coordinator ownership checks precede this non-suspending commit. Cancellation received after this commit cannot retract a published file. No prior export is replaced. Cleanup completes before active-job ownership is released; launch recovery only removes direct, marked staging directories in the app-owned namespace.

## Changed files

- `ios/LocalCut/RenderArtifact.swift`: contracts, policy, full-decode validation, streaming hashing, provenance and atomic storage.
- `ios/LocalCut/RenderCoordinator.swift`: shared validation gate, cancellation, ownership, cleanup and terminal outcome.
- `ios/LocalCut/RenderJob.swift`: staged/final destinations and Codable immutable job snapshot.
- `ios/LocalCut/SourceDescriptor.swift`: Codable inspection evidence and display-rotation metadata.
- `ios/LocalCut/MediaLibraryStore.swift`: Codable/Sendable selection identity.
- `ios/LocalCut/FFmpegService.swift`: custom single-output option/filter confinement.
- `ios/LocalCutTests/RenderArtifactTests.swift`, `RenderCoordinatorTests.swift`: policy/storage/integration and continuation-controlled regressions; existing encoder command expectations now use the actual staged path.
- `ios/project.yml`: build 7. `.github/workflows/ios-ipa.yml` and `tests/verify_ipa.py`: package verification.
- `HANDOFF.md`, architecture baseline, dependency ledger and this record: lifecycle, evidence and limitations.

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

## Qualified evidence

LCUT-013 automated acceptance gate: **passed**. Implementation and CI verification commit: `7d32591b995be2b71b452861c8f998ef2552d26f`. [Run 49518023592](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/49518023592) completed successfully on that exact commit. The actual job logs confirm **86 unit tests and 1 UI test, zero failures**, followed by the unsigned ARM64 device build, package verification and artifact uploads. The six dependency-promotion tests passed in CI; command-generation checks and those six promotion tests also passed locally. Linux validation does not constitute an iOS compile.

| Artifact / integrity evidence | Value |
| --- | --- |
| [Unsigned IPA artifact](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/49518023592/artifacts/16868057872) | `16868057872`, 10,107,025-byte ZIP |
| Test results artifact | `16868457914` |
| ZIP SHA-256 | `aaa696e0223ac4654020226edca398636c1b4fadc51e5586b6a53b683262b0a2` |
| Extracted IPA SHA-256 | `0e4f3743363236bee54bd8f674642fd0a82d8a4d163b6d2799c9b7902ffa24d1` |
| App identity | `0.3.0 (7)`, ARM64, iPhoneOS |
| Artifact availability checked | Both unexpired on 2026-12-16; expiry 2027-03-15 |

Independent inspection on Linux downloaded the artifact through the GitHub connector, compared the ZIP digest to GitHub's artifact digest, checked both ZIP CRCs, extracted the IPA and ran `tests/verify_ipa.py`. It confirmed version/build, the ARM64 Mach-O executable (also checked with `file`), primary and external scene registrations, required notices/provenance and all eight embedded framework executable hashes against `FFMPEG-SOURCES.cdx.json`. The independently computed IPA digest matches the CI verifier's logged digest. The direct CLI artifact redirect failed in this environment; the connector supplied the same ZIP bytes successfully. No accepted artifact was removed or replaced.

Initial run 49514004278 failed compilation because of a validator default-initializer actor-isolation error, corrected in a08611a. Runs 49514325024, 49514627031 and 49517322906 were cancelled as superseded queued runs. Run 49514787009 passed 85 unit tests, one UI test and package checks on `14437755bef9754bbcd7b081e3e4d3456209daee`, before the final cleanup and audio-codec/confinement corrections; it is not the final qualification evidence. Only run 49518023592 is used for acceptance of the final implementation.

The next operational checkpoint is LCUT-007 fixture-driven rational timing and explicit HDR/color policy work, followed by physical-device qualification of build 7's validation cost and existing playback routes. This increment supplies the validation/provenance boundary; it does not qualify those future policies.

## Limits and next operational checkpoint

- Full A/V decode detects reported decoder errors, not visual fidelity, every semantic corruption or edit correctness. Validation adds a full decode and sequential read to export cost; physical-device resource/performance qualification remains outstanding.
- Trim tolerance is max(150 ms, two reported output frame periods), capped at 500 ms. A/V checks compare available container starts/ends with that tolerance; neither proves perceptual synchronization or whole-file cadence.
- Reported/inferred depth, color and HDR metadata are preserved as evidence, not preservation guarantees. Profile is required only when explicitly requested; custom encoder names are mapped only when reliable. Unsupported custom option/filter forms fail before execution.
- Source revision uses size and modification date, not a source digest. Output SHA-256 binds the published bytes; it does not authenticate their origin. External mutation preserving size/date is outside this revision detector.
- Whole-file cadence, exact proxy timestamp mapping, rational timing and explicit HDR/color policies remain LCUT-007. The shared validator/provenance boundary is its foundation, not its implementation.
- Dependency/source/license reconciliation remains open under LCUT-011. No new native dependency or signing behavior was introduced.
- Historical 49/49 physical-device acceptance belongs only to v0.2.1 build 4. New simulator/package results must not be attributed to physical hardware, AirPlay, PiP or external-display runtime qualification.
