# LCUT-008 · Baseline and interpolation qualification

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
