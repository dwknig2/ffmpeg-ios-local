# LocalCut physical-device validation ledger

## LocalCut 0.2.1 build 4

| Field | Record |
| --- | --- |
| Implementation SHA | `4fe8a4d8c2741eed9c11eb4c16fc6044aa8cab35` |
| Actions run | [48961945839](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/48961945839) |
| Unsigned IPA artifact | [16611802671](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/48961945839/artifacts/16611802671) |
| IPA SHA-256 | `e83c1dd8324a72cc9f07d610418e54307995a33e580bf117b1b092789a87c814` |
| Physical result | **User reports 49 of 49 acceptance checks passed.** |
| Explicitly reported coverage | AirPlay receiver routing and independent external-display behavior were included and passed. |
| Attribution | User report, recorded 2026-12-12. |

The user supplied the aggregate result and the two route-specific inclusions above. No device model, iOS version, test date, logs, or individual test observations were supplied. This ledger does not infer them or reconstruct the 49 individual outcomes. The artifact was independently inspected for package integrity separately from the user-reported device acceptance; those are distinct kinds of evidence.

## Future device reports

For a later implementation SHA, add a separate entry with its exact IPA artifact and digest. Preserve the reporter attribution. Add device/software identifiers or test-by-test details only when provided by the tester; do not copy this aggregate result to a different build.

## Local Cut 0.3.0 Build 13 — failed physical-device acceptance

Owner report for 5ff9a83aa4de234e76aa267896f62a1928b835bc, run 50370842531, IPA artifact 17261001091, IPA SHA-256 0c113e4730e7a83d2de046396837789b5b71d7180869ae4adf3f5c4e3324d4b6. Local playback controls became unavailable during AirPlay until mirroring stopped. Audio and video required both AirPlay selection and Control Center Screen Mirroring. Active renders could not be cancelled. Multiple operations hung. Device, OS, receiver, clips and stage logs were not supplied. Automated results do not supersede these failures.

LCUT-008, LCUT-009 and LCUT-010 are suspended pending remediation and device retesting. LCUT-011 evidence collection may continue. Preserve the separate Build 4 acceptance record.

## Local Cut 0.3.0 Build 14 — pending device retest

Automated remediation candidate 390acb5cb0ba73d24f2600cb5f222aa780168860, run 50425846533, [unsigned artifact 17283677790](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50425846533/artifacts/17283677790), IPA SHA-256 bb577087e946c549b3af026580a05a3bedeffdd7fed4a67bb0d3caa27d2a22e8. Follow the [route, cancellation and retry checklist](BUILD-14-REMEDIATION.md#device-retest-required). No physical result has been recorded.
