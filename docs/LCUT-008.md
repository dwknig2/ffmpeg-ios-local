# LCUT-008 · Baseline and interpolation qualification

**Historical study.** [Baseline 1.1](ARCHITECTURE-BASELINE-1.1.md#apple-native-direction) supersedes the proposed FFmpeg integration. Retain these measurements for comparison. Current LCUT-008 starts with Apple-native inspection, validation and performance. Any future enhancement work must use qualified Apple frameworks.

## 008A · Build 19

Build 18 (owner 13/13) remains the development rollback candidate. The baseline starts at e74ccec8685ccd314804017455b132fe25533301. Build 19 at 1b0a0056d62ed6845d3770132a43ccd8ba7f7c4e passed [50613566396](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50613566396) with 140 unit and 4 UI tests. Unsigned IPA artifact 17361018020, test results 17361232470. ZIP SHA-256 e223718a8cf8ec8eae0c2d6afb39c4c19f4dac5641951436308141d5bdb0d11a. IPA SHA-256 e2c689f6f762f0c9d820be1ba49fcec35dc40654b5e827f8897dd2c4c8a1372d. Independent package inspection confirmed ARM64, build identity, both scenes, CRC, notices and all eight framework hashes.

Reproduce via ios-ipa.yml on macOS. See RenderCoordinatorTests.testShortAndLongRenderPerformanceBaseline and testEveryCancellableRenderBoundaryAcknowledgesAndCleansBeforeRetry. Search the simulator XCTest console in the result bundle for LCUT008A. [Raw measurements](../benchmarks/build19-simulator.txt) in seconds and bytes. A tagged limited-range 64×96 12 fps H.264 testsrc2 and 48 kHz AAC sine fixture gets a brightness adjustment of 0.05 and full-length software H.264 export. Same device simulator process, short then long, one observation per length. The clock starts at editor refresh after initial metadata and excludes fixture creation. Preview measures native composition creation, excluding display latency. Preflight includes preset and encoder probes. App logs also time metadata reads and proxy generation separately.

| Measure | 3 s | 120 s |
| --- | ---: | ---: |
| Preflight s | 0.936 | 1.379 |
| Preview setup s | 1.041 | 0.007 |
| Render through cleanup s | 1.087 | 5.022 |
| Source metadata + frames s | 0.321 | 0.763 |
| Planning ms | 0.40 | 1.31 |
| Encoding s | 0.104 | 2.830 |
| Validation including frame scan, full decode and hash s | 0.652 | 1.410 |
| Publication ms | 1.95 | 4.45 |
| Peak sampled resident MiB | 241.6 | 248.1 |
| Peak sampled temporary bytes | 73,072 | 2,976,787 |
| Maximum main actor heartbeat interval ms | 54.2 | 56.1 |

Resident memory is process-wide. A nominal 50 ms main actor pulse measures scheduling gaps including timer delay. Temporary logical bytes sample job staging every 250 ms and include the FFprobe report during scans and at parse completion. Short peaks, system caches, atomic write intermediates and native scratch space can escape sampling. Boundary cancellations measured 1.27–140.92 ms from coordinator acknowledgment to cleanup across 12 stages. This excludes touch delivery and does not bound an in-flight decoder. The first preview can include initialization. Repeat cold and warm runs at representative resolutions on devices before setting limits. All source, full decode, digest and publication checks remain enabled.

## 008B · Decision rule before testing

Treat interpolation as a separate, optional synthesis operation with explicit target clock and preserved source times. Input -r reinterprets time. Ordinary output CFR conversion drops or duplicates frames. Neither requests motion estimation. Require exact retained samples at coincident timestamps, complete output coverage and auditable endpoint and fallback decisions. Compare the missing frames to hidden ground truth, including motion and scene cuts. To recommend integration, require lower mean absolute reconstruction and temporal difference errors than duplication and blending across the matrix, no increase in severe errors versus duplication in any stress class, and no synthesis across cuts. Also require representative camera review and measured sustainable resource use, cancellation and thermal behavior on target phones. These are engineering acceptance criteria for this study. No production integration when evidence is incomplete.

## 008B · Host evidence

Run from the repository root with Python 3.12, NumPy 2.3.5, psutil 7.2.2 and FFmpeg/FFprobe 7.1.5. No host package is linked into the app.

```sh
python benchmarks/interpolation.py /tmp/repeat.json
python benchmarks/interpolation_scale.py > /tmp/scale.json
python benchmarks/check_results.py
```

The checker validates the committed [per-frame records](../benchmarks/interpolation-results.json) and [scale measurements](../benchmarks/scale-results.json). Two independent runs matched source and output hashes, frame decisions and quality metrics for all 72 rows. Timings are observations. The synthetic 160×96 limited-range luma fixtures contain moving texture, shadow detail and seeded noise. Stress classes include irregular gaps, five-sample shutter blur, high noise, occlusion, fast motion and a hard cut. Three noise seeds per class. This is a controlled approximation of low-light VFR, with no representative phone footage available for scoring.

Each hidden reference spans 90 ticks at 1/30 s. Select 34 anchors including both ends. VFR spacing ranges from 1 to 6 ticks. FFprobe verifies the exact rational input and output grid. No input reinterpretation or output rate override is used. The FFmpeg minterpolate filter runs in dup, blend or mci mode with default scene detection. Clone padding supplies lookahead at EOF. Limit output to 90 samples and reject a missing tick. Reinsert source anchors and record any raw changes first (zero observed). Only known anchors enter the heuristic. The adaptive experiment falls back to nearest endpoint for a large luma change or gap above four ticks, blends for high local disagreement or median difference, and uses motion compensation otherwise. It still pays for motion estimation. This is a frame-level confidence heuristic, without per-pixel occlusion estimates.

The provenance lists every output tick, surrounding source ticks and method or exact endpoint repeat, plus hashes, seed, graph, clock, duration and versions. A source tick is never marked synthetic. Each method has 612 source and 1,008 missing samples across all cases. The cut fell inside a gap and all four approaches repeated an endpoint there. One cut type cannot qualify general scene detection. Output is a video-only luma study. A/V behavior, chroma accuracy and HDR are untested.

| Method | MAE ↓ | RMSE ↓ | Temporal error ↓ | Severe pixels ↓ | Edge retention ↑ | Mean fps |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Duplicate | 8.499 | 16.626 | 8.000 | 7.476% | 24.91% | 1328 |
| Blend | 7.703 | 14.053 | 6.928 | 6.080% | 21.38% | 1275 |
| Motion compensation | 6.390 | 11.543 | 6.069 | 3.685% | 38.14% | 516 |
| Adaptive | 7.786 | 14.829 | 7.085 | 6.393% | 26.05% | 491 |

Scores average per-clip results. MAE and RMSE use 8-bit luma units on missing samples. Severe pixels have absolute error above 32. The detail proxy averages same-sign reconstructed gradient ratios clipped to 0–1 for reference gradients of at least 24. Temporal error is the mean absolute difference between consecutive reconstruction errors across the whole clip. Hidden sensor noise is inherently unpredictable. Pixel error and edge scores cannot establish perceived naturalness or absence of ghosting.

| Severe pixels by stress | Duplicate | Blend | Motion | Adaptive |
| --- | ---: | ---: | ---: | ---: |
| Irregular | 10.029% | 8.293% | 4.430% | 8.572% |
| Blur | 1.695% | 0.754% | 0.237% | 1.175% |
| Noise | 10.530% | 8.753% | 4.653% | 9.334% |
| Occlusion | 8.707% | 7.270% | 4.819% | 7.286% |
| Fast | 7.783% | 6.902% | 6.043% | 7.007% |
| Cut | 6.113% | 4.507% | 1.929% | 4.987% |

Motion compensation reduced mean absolute error by 24.8% against duplication. On fast motion, blending had lower MAE (7.849 vs 7.944) and temporal error (6.511 vs 7.260). Motion retained 34.35% of strong gradients there versus 43.17% for duplication. Adaptive retained motion on only 248 missing frames, blended 397 and repeated 363. It failed the aggregate quality rule. Do not ship this gate.

The small-fixture throughput includes FFmpeg startup, filtering and raw NUT output plus adaptive decision time, excluding reference generation, additional decoding for analysis and scoring. The test harness stored at most 5,532,374 bytes of intermediate outputs per case. FFmpeg mean sampled peak RSS ranged from 33.1 to 37.9 MiB. The Python controller peaked at 30.4 MiB separately.

### Camera-resolution cost

Two-second testsrc2, 30 fps, alternate frames removed plus a longer gap, 60 outputs, single filter thread, null sink, one run per mode. Linux x86_64 AMD EPYC 9V74 with two CPU quota. 5 ms sampling. These figures include fixture generation but exclude encoding, validation, UI and thermal effects.

| Mode | 720p fps | 720p peak MiB | 1080p fps | 1080p peak MiB |
| --- | ---: | ---: | ---: | ---: |
| Duplicate | 456.54 | 56.9 | 341.08 | 76.9 |
| Blend | 271.71 | 71.6 | 181.64 | 118.6 |
| Motion | 6.10 | 327.2 | 3.14 | 696.7 |

## 008C · Integration withheld

Motion compensation passes the synthetic aggregate comparison. Its host 1080p processing took 19.08 seconds for two seconds of media. Real low-light quality and phone resource limits are unresolved. No selectable interpolation, expert filter expansion, accelerator or backend fallback is added. Motion-compensated block matching does not establish dense optical-flow support. Adaptive confidence and sample provenance require additional application logic.

Next, use a consented set of actual low-light Android originals, including rotation, irregular PTS, long gaps, highlights, faces, occlusions, exposure jumps, pans and hard cuts. Retain originals, record PTS and compare held-out frames against the same baselines. Include blinded playback review for halos, doubled edges and jitter. Profile cold and sustained 720p and 1080p on the oldest supported device and a current device. Measure process footprint, temp space, thermal state, frame latency, responsiveness and mid-filter cancellation through cleanup. Test source revision changes, retry, audio markers and tail coverage. Require bounded working memory, no memory termination, accurate duration, explicit supported policies, complete validation and artifact provenance before considering an opt-in offline mode. Live preview requires a separate frame-time budget.

## Independent Photos increment · Build 20

dd3ee5af29275a72450f92620964d76162451c6c introduced single-video Photos imports. [Run 50613810298](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50613810298) passed all 141 unit tests but failed one of four UI tests waiting for Files. The same test passed in the clean candidate qualification. The exact transient cause remains unknown. 481ecaa9d90e4b4134cd1c69a16cbedacfed9570 uses dedicated PhotosPicker controls, independent of the Files importer, and tests both presentations. [Run 50615232860](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50615232860) passed 141 unit and 5 UI tests. IPA artifact 17362272517, results 17362227631. ZIP SHA-256 730777226264b5907107ec7f5a706716950f9f8aa74d90ff51bcdefae85cda24. IPA SHA-256 e4e33812bc69eef4d48e5c50f55364bbd42fc59255163e60715a9fb3d65f10ae. Independent verification confirmed the ARM64 package, scene roles, version, notices, CRC and eight pinned framework hashes.

The file transfer test verifies byte equality between the supplied file and library copy, retained originals, source inspection, cancellation and failure. System picker presentation was tested separately. Actual video selection on a device, iCloud downloads, Photos edits and repeated selection need physical checks. The current Photos representation may differ from the unmodified camera master.

## Build 21 · Photos input and LCUT-008 feasibility

[CI 50615502145](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50615502145) passed 142 unit and 5 UI tests at bff6df2472081a23f4fa2c9b963374d7d3d50540. [Unsigned IPA 17362128540](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50615502145/artifacts/17362128540) · [test results 17362287905](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50615502145/artifacts/17362287905).

- ZIP SHA-256 `16818f4043c2d76c9cfcf2e27f041885fccc683a6177b8b5c635b5fc74f8c1bf`
- IPA SHA-256 `94609966b037bde8830bb611cd9def3b6064741eaf9d76cde467b6045b64f780`

Choose Import from Photos or Files at launch or use + in the editor. Build 19 qualified the 008A baseline. Build 20 qualified separate picker presentations and file transfer. Build 21 confirmed the bundled interpolation modes in tests. Motion compensation led the synthetic matrix, with high CPU and memory costs at 1080p. 008C remains closed pending real recordings and sustained device measurements. No production interpolation or new acceleration. Build 18 remains the physically validated development rollback. LCUT-011 captured clean rebuild inputs. Historical binary correspondence, application licensing and durable distribution arrangements remain open. Keep PR #6 draft and preserve its base.

Independent inspection verified CRC, version 0.3.0 Build 21, iPhoneOS ARM64, both scene registrations, eight native binary hashes and required notices. [Simulator measurements](../benchmarks/build21-simulator.txt) show the bundled FFmpeg 9.1 minterpolate modes dup, blend and mci produced distinct 90-frame YUV outputs from the irregular 160×96 testsrc2 fixture. Zero retained anchors changed. Elapsed times were 0.103, 0.101 and 0.205 s respectively. The simulator checks mode execution and output size. Host FFprobe independently checks PTS on the host fixtures. The expert grammar still rejects minterpolate. No new runtime library is needed for these block-motion modes. The adaptive controller is an offline Python experiment.
