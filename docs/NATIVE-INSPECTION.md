# LCUT-008 · Phase 1 native media inspection

Base `3c5364fc29606c92c46866502b4159267b8e6d11` on `development/v0.3.0`. Build 18 remains the device-tested development rollback. Build 4 of v0.2.1 remains the accepted release.

## Automated qualification · v0.3.0 Build 22

Implementation `c90d5955e8d2ced5f12489f52f108f464e8fef55` passed [50629750232](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50629750232) with 150 unit and 5 UI tests, zero failures. The unsigned iPhoneOS build passed. Downloaded archives were rehashed and CRC checked. Independent inspection with `tests/verify_ipa.py` confirmed ARM64, 0.3.0 (22), primary and external scenes, notices and all eight inventory executable hashes. No fixture movies, embedded profile or signature directories appeared in the IPA.

| Artifact | SHA-256 |
| --- | --- |
| [Unsigned ZIP 17368355818](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50629750232/artifacts/17368355818) | `126acc597f788574132c61df24aaa6283e8e02b2c77d612d971a0f06cdc79201` |
| LocalCut-unsigned.ipa | `0bfd1039766c3b6d584c667c60ae15c724df245698082049f4d52f7609b6b658` |
| [Test results ZIP 17367494950](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50629750232/artifacts/17367494950) | `d033fef5c4ad0c0f01e66d0e7368bbfa6e8799bf0ade93e483631b3d3e02bd50` |

Run 50628190060 exposed optional format extensions. Runs 50628549567 and 50628766313 exposed zero first timestamps on both leading empty edits. Restricting the reader to the first nonempty presentation range and reading decoded output timing passed both original assertions. Multiple nonempty presentation segments are outside this qualification. Local command generation, six dependency promotion checks, VFR input scope and the existing benchmark result checks passed. Existing Swift 6 migration warnings remain in the Swift 5 build, including actor isolation in preview and library formatting.

## Inspection measurements

Reproduce with `RenderCoordinatorTests.testInspectionCostAgainstBuild21` and search the simulator test console for LCUT22. [Raw measurements](../benchmarks/build22-inspection.txt). Same process and synthetic 64×96, 12 fps H.264 Rec.709 limited, 48 kHz AAC sine as the Build 21 render benchmark. Each duration runs the unchanged Build 21 source read and frame analysis first, then the native provider on the same warmed file. Fixture creation, initial library selection, presets, hardware probes, validation and export are outside the timed region. One observation each.

| Seconds of media | Provider | Inspection ms | Start RSS bytes | Sampled peak RSS bytes | Peak frame report bytes |
| --- | --- | ---: | ---: | ---: | ---: |
| 3 | Build 21 sequence | 312.19 | 255967232 | 255967232 | 12836 |
| 3 | Build 22 native | 90.72 | 255557632 | 256000000 | 0 |
| 120 | Build 21 sequence | 606.98 | 255639552 | 255885312 | 530939 |
| 120 | Build 22 native | 3488.53 | 255885312 | 256114688 | 0 |

The native long scan took 5.75 times as long in this run. Do not extrapolate a speedup from the short clip. The earlier pre-fix run 50628766313 recorded 669 ms native versus 769 ms legacy for the long scan. Host variance and the code change are confounded. Profile compressed timing enumeration, per-frame attachments, PCM delivery and decoder startup separately on physical hardware before optimizing. Keep required coverage intact.

Long scan cancellation to task return measured 102.83 ms for the legacy worker after scan dispatch and 0.83 ms for native at the compressed-to-decoded video boundary. These triggers differ. Neither measures worst-case cancellation during blocked I/O. Approximately 5 ms polling measures process resident memory and logical temporary frame report size. It can miss short peaks, excludes system decoder services and does not measure total OS scratch space. No native frame report was created.

For context, the actual [Build 21 run](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50615502145) at `bff6df2472081a23f4fa2c9b963374d7d3d50540` recorded 327 and 671 ms combined source inspection and frame stages during rendering. Its full render peaks include output staging and validation. It did not isolate inspection RSS, temporary bytes or cancellation latency. The paired comparison above replays those legacy inspection calls in Build 22.

## Evidence boundary

`NativeInspection.read` accepts a local original or staged URL. It loads precise AVURLAsset timing, selects one video track and zero or one audio track and requires one format description per selected track. Core Media supplies format, geometry and track clocks. A bounded ISO BMFF header walk supplements format extensions with explicit nclx range and codec configuration. It visits at most 4,096 boxes along fixed paths, skips media payloads and reads at most 32 bytes per configuration prefix.

Each track gets two sequential AVAssetReader passes. The first requests original samples, traverses multiplexed sample timings and retains signed PTS/DTS, duration and reorder summaries. The second requests bi-planar video or PCM and summarizes presentation timing. Audio observations count decoded buffers. AVAssetReader applies edits, so its clock describes the asset presentation. Raw container packet timestamps can differ. A track ID identifies the AV track. The descriptor index is local to this provider.

The existing `CadenceEvidence` distinguishes compressed reorder from decoded regressions. `MediaRatio` derives a rate from the presentation span and interval count. This inferred rate never proves CFR. A continuous scan establishes observed cadence only for samples the reader delivered. Exact integer conversion rejects lossy clock changes. Color tags and requested decoder layouts are separate. A CVPixelBuffer format describes decoder output only. Unknown source values stay unknown. Neither compression tags nor decoded attachments demonstrate accurate HDR reproduction.

Processing runs outside the main actor with one buffer at a time, autorelease pools and constant-size timing summaries. The UI gets progress on first buffer, every 128 buffers and at pass boundaries. Task cancellation interrupts the reader and is checked inside sample loops. Selection generation, a per-attempt token and the original file revision guard cached results. Apple preset checks consume this evidence directly. Apple render preparation reinspects the original. No source scan is run per control change.

## Fixtures and scope

The test bundle under `ios/LocalCutTests/Fixtures` contains fixed offline-generated clips. Inputs use FFmpeg 7.1.5 testsrc2 at 96×64 for one second, normally 24 fps on a 24,000 Hz track. AVC uses libx264, three B-frames with adaptive placement and scene cuts disabled, 8-bit 4:2:0 and limited Rec.709 except where noted. HDR uses libx265 Main10, 4:2:0 limited range with BT.2020 primaries and nonconstant-luminance matrix. The signal patterns test tags and timing only. Native tests load these bytes directly with a failure hook on the legacy worker entry point for encode, probe and scan.

| Fixture | Ground truth |
| --- | --- |
| fractional22.mp4 | 30 pictures at 30000/1001, 1,001 ticks per frame at 30 kHz, reordered compressed PTS, silent |
| variable22.mp4 | Remove zero-based pictures 3, 4 and 14 without retiming. 21 pictures with a maximum gap of 3,000 ticks |
| nonzero22.mp4 | Shift by six frames, first presentation at 250 ms |
| delayed22.mov | 480 Hz sine in mono 48 kHz signed 16-bit PCM for 750 ms. Audio starts 12,000 ticks after video starts at zero |
| rotated22.mp4 | Copy with a 90-degree display transform |
| untagged22.mp4 | Omit color tags, expect unknown transfer and primaries |
| pq22.mp4 and hlg22.mp4 | HEVC Main10, respectively SMPTE ST 2084 and ARIB STD-B67 |

Signed, missing, duplicate, regressing and unrepresentable times also use direct Core Media and cadence tests. The staged fixture is a copy in a job-owned directory. It must remain unpublished. The native regression covers original selection, Apple preset checks, plan preparation and reselection. The separate performance test deliberately exercises both providers.

## Remaining boundary and Phase 2

Explicit compatibility inspection remains available when Apple cannot inspect a source or lacks required evidence. Unsupported preview requires a separate FFmpeg proxy choice. The FFmpeg-wrapped VideoToolbox probe requires an explicit check in Export. FFmpeg execution still resolves its original with the compatibility provider. The launch version display, caption extraction fallback, compatibility encoders and filters, tests and eight-framework package remain in scope for later retirement. LCUT-011 remains open.

Every export still uses FFprobe for original and staged descriptors and frame checks and FFmpeg for full mapped A/V decode. For Apple-native preparation the validator regenerates the original comparison timeline in the same clock domain as the staged check, resolves the plan again and rejects timing or color disagreement. It retains validation of dynamic and changing metadata, decoded offsets, streaming SHA-256, provenance, revision checks and exclusive publication. No native inspection result authorizes publication by itself.

Next, run a native validator in shadow against known corrupt and valid staged outputs. Require independent evidence of complete coverage of all applicable streams, reader termination, truncation and concealed decode errors, timeline and A/V marker agreement, color and depth changes, cancellation and retry. Prove zero legacy calls through publication before switching any qualified case. Keep the current validator for all remaining cases. Repeat on supported devices with long Android VFR, HDR, edit lists, thermal and memory pressure, routing and cancellation. No device, HDR display or independent integrity qualification follows from this simulator run.
