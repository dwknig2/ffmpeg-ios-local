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

## Local Cut 0.3.0 Build 17 — engine switch failed on device

The owner changed FFmpeg to Apple with the other settings at their defaults and rendering failed. The recording's timing, color tags, codec, device model, OS and error log were unavailable. The editor allowed a combination without resolving the source and target together. The specific rejected criterion on that device remains unknown. Build 17 source 918a55049a714347114d6378d0d99a904f099b71 passed automated run 50428295488.

## Local Cut 0.3.0 Build 18 — physical retest passed 13/13

The project owner reported all 13 checks passed. No additional observations were recorded. Device model, OS version and receiver were unspecified.

Build 18 reference · ae3fbaa6f4d6dd4c724b6d62440579e544bc54d1 · [CI 50550932489](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50550932489) · [unsigned IPA artifact 17335791167](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50550932489/artifacts/17335791167). The unsigned IPA SHA-256 is `92c17eabd3e16f01ff530c3be773f634a5583a8b2ff9a19c4b5ae0174aa41732`. The installed copy was identified by build number.

| Area | Owner-reported check | Result |
| --- | --- | --- |
| Engine | Engine selection appears in the primary editor | PASS |
| Engine | Original problematic Android recording imports | PASS |
| Engine | FFmpeg renders with compatible defaults | PASS |
| Engine | Switching to Apple disables incompatible settings or explicitly resolves them | PASS |
| Engine | Apple renders with compatible settings | PASS |
| Engine | Switching back restores previous FFmpeg settings | PASS |
| Playback | AirPlay carries audio and video without Screen Mirroring | PASS |
| Playback | Local playback controls remain available during AirPlay | PASS |
| Playback | Disconnecting AirPlay restores local playback | PASS |
| Rendering | Source inspection cancels successfully | PASS |
| Rendering | Active render cancels successfully | PASS |
| Rendering | Cancelled render retries successfully | PASS |
| Rendering | Previously hanging operations complete or report actionable errors | PASS |

### Extended checklist for future regression testing

The pass covers the 13 results above. Retain the wider checklist for additional coverage, including PiP, independent displays, HDR and long-clip performance.

1. Repeat the engine-only change on the original recording. Record device, OS, source properties, preset, any displayed conflict and final outcome. With a supported uniform 8-bit limited Rec.709 H.264 fixture, switch directly to Apple, test render, export, play and share.
2. With a variable-rate Android recording, verify FFmpeg preservation. Apple must require an explicit compatible clock. Check duration and cadence, then switch back and confirm the original FFmpeg timing.
3. Exercise proxy playback, silent media, missing tags, full range, 10-bit PQ and HLG. Confirm that unqualified paths stay unavailable, that interpretation or conversion requires explicit selection, and that the source remains unchanged.
4. Save distinct effects per engine. Switch twice, relaunch and reset. Check that inactive settings stay parked. Try changing sources and stopping and restarting inspection on a long recording. Check transport responsiveness, battery use, free space and inspection time.
5. Repeat the [routing, cancellation and retry checks](BUILD-14-REMEDIATION.md#device-retest-required), including AirPlay, PiP and independent displays. Confirm earlier exports survive a failed render.

## Local Cut 0.3.0 Build 28 — Phase 3A physical qualification passed 8/8

The owner reported “All checks passed” on 2026-12-21 for the eight Build 28 device checks. This records aggregate acceptance for the silent HEVC Main 8-bit limited-range Rec.709 SDR trial. No separate device details, counter logs or exported provenance were supplied. Phases 3B–3D remain independently unqualified on device.

- [Device checklist](BUILD-28-DEVICE.md) · [CI 50728450041](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50728450041) · [Unsigned artifact 17408505279](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50728450041/artifacts/17408505279)
- Implementation `e9bcf2f9a18f6bd6d0d12cc20379fd5a3492c006`
- Reference unsigned IPA SHA-256 `59a5c1ecdc3000022e36324a027f4f50b8ed4017d9a6f02fb7bf04a36eb59687`
- The [Build 23 baseline](PHASE-3.md) and Build 18 development rollback remain available as references. The HEVC trial is build-scoped. This record changes no runtime behavior.
