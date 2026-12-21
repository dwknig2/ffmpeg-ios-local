# Local Cut 0.3.0 Build 29 · Native development IPA

The owner accepted [Build 28](DEVICE-VALIDATION.md) for its tested HEVC Main scope, with eight of eight device checks passed. Build 18 is the previous development rollback. This private sideload build exposes implemented experiments concurrently. Keep PR #6 draft. No release, signing, TestFlight or App Store action is part of qualification.

## Start here

Download the [unsigned ARM64 package](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50781438704/artifacts/17432070966). Extract the IPA and sign it with your usual authorized tool. Keep version 0.3.0 and build 29. [Download all ten reference clips and their SHA-256 manifest](https://raw.githubusercontent.com/dwknig2/ffmpeg-ios-local/7f30d3e80a23115a190fea5947c21c65fb552bd7/docs/fixtures/LocalCut-29.zip). Extract once in Files. Use original files without transcoding. The fixture archive SHA-256 is `05ca829f6c2d41abd0970159dcc0449d750b385f4cbc444792d4c1cdfbe79ca0`. Rebuild it with `python3 tools/build29_fixtures.py`. [Source fixture notes](NATIVE-INSPECTION.md) and [signal references](PHASE-3.md) give the clocks, bar codes and tolerances.

1. Cold-launch the app for the legacy audit. Avoid compatibility inspection, proxies, FFmpeg tools or other jobs during that check. Record device model, OS, free space and input filename.
2. For presets, choose Apple in the primary workspace. Keep compatible H.264 or HEVC defaults. Check the validator shown in Export.
3. For experiments, open **Export → Developer mode → Use Apple video only**. This entry is reachable from either engine, including when a normal Apple preset cannot be selected. It explicitly chooses Apple and removes audio. Start with the balanced AVC tier or select another Writer. Choose timing independently. Tap **Return to Export**, then **Export selected range**. The original recording stays intact. Use **Restore Apple preset** to leave writer mode.
4. Overrides last until disabled, reset, selection change or engine switch. Previously saved effects and geometry may conflict. Clear those edits explicitly. Applied trim changes remain in the shared recipe. Developer changes describe the export. The preview does not simulate final encoding, tone mapping or retiming.
5. **Share last report** exports successful provenance or a separate failure JSON. Review paths, metadata and any custom arguments before sharing. Retained failures are under Files → Local Cut → Processing Reports. The staged video is removed. Successful MP4 and provenance pairs remain under Exports. Store reports privately and remove them when no longer needed.

## Capability and support matrix

| Mode | Current confidence | Boundary |
| --- | --- | --- |
| Apple H.264 preset | Device accepted in Build 23 | Native limited 8-bit Rec.709 AVC, zero start, silent or AAC in the accepted scope |
| Apple HEVC Main preset | Device accepted in Build 28 | Silent upright Main, 8-bit limited Rec.709, zero start, exact uniform cadence, preserved timing and color, no effects |
| AVC quality or bitrate | Experimental | Video only. Compact, balanced and detail target 0.08, 0.2 and 0.5 bits per pixel per frame. Minimum 64 kbit/s, maximum 80000 kbit/s. The encoder may deviate from the target bitrate. |
| Preserve timestamps | Experimental | Whole-source limited AVC with original VFR presentation positions. Temporary evidence uses eight bytes per picture for irregular timing. |
| CFR and fractional trim | Experimental | Limited AVC. Sample-and-hold from the most recent source picture on a rational grid. Half-open trim interval with microsecond boundaries. |
| HEVC Main10 SDR, PQ, HLG | Experimental | Preserve matching 10-bit limited 4:2:0 source, transfer, matrix and primaries. No supplemental HDR metadata. |
| Full-range copy | Experimental | Preserve full-range Rec.709 AVC compressed samples without re-encoding. No bitrate setting. |
| Full to limited | Experimental | Explicit rescaling of full-range AVC to limited Rec.709 AVC |
| PQ to SDR | Experimental | Explicit 1000-nit PQ Reinhard transform to 8-bit limited Rec.709 AVC. CPU scalar processing may be slow. |
| Full-range AVC re-encoding | Known failure on simulator | Direct VideoToolbox test. Limited output must fail validation. If a device emits valid full range, retain the result and verify decoded levels. |
| Unimplemented in this writer | No executor | Audio retention, effects, nonidentity geometry, input-rate reinterpretation, interpolation, dynamic HDR, GPU and ML restoration |

All experimental writers require native source evidence, an upright original at zero start, no effects, dimensions up to 4096 per axis, and video-only intent. Color experiments use the whole uniform-rate clip. A color tag cannot establish display accuracy. The reader can conceal some corruption. Report unknown evidence honestly. Reinterpretation assigns another input clock and may change duration. CFR preserves the intended trim duration while selecting frames. Interpolation creates new pictures. This writer performs neither reinterpretation nor interpolation. The historical restricted FFmpeg functionality remains separate.

## Unified device checklist

Run in any order. Mark PASS, FAIL or UNTESTED per row. Include the report, observed playback behavior, duration, responsiveness, cancellation latency and any heat or storage concerns. For short clips, export the whole range. Use 4000 kbit/s on the bar patterns.

| Check | Expected observation |
| --- | --- |
| 1. Cold launch, main24.mp4, Apple HEVC preset | Silent 320×192, 24 pictures, one second, Main 8-bit limited Rec.709. NativeArtifactValidator and both process counters zero. |
| 2. fractional22.mp4 and a known Build 23 AVC/AAC recording, Apple H.264 preset | First clip has 30 pictures at 30000/1001. Verify the second retains audio, geometry and playback. |
| 3. delayed22.mov, AVC average bitrate at 250 kbit/s | Output has no audio track. The original retains its delayed mono PCM. Confirm the rate request, dimensions and native validator in provenance. |
| 4. Open VFR example or variable22.mp4, AVC quality | Compare compact, balanced and detail on the same clip. Check the resolved budget. Tiny frames can hit the same rate floor. All 21 original positions must survive, with indices 3, 4 and 14 absent on the 24 Hz grid. |
| 5. Same clip, CFR 30000/1001 | Enter 0.125 and 0.6255 seconds and tap Apply trim in seconds. Expect 15 presentations and a 0.5005 s duration. Restore full duration and preservation afterward. |
| 6. main1027.mp4, pq27.mp4 and hlg27.mp4 | Select matching Main10 SDR, PQ and HLG modes separately. Each output has six 320×192 pictures at 12 fps and retains depth and tags. Record unsupported encoders explicitly. |
| 7. full27.mp4, AVC copy full range | Full-range output, six frames, no rate target. Keep this successful file for check 10. |
| 8. full27.mp4, AVC full to limited | Expect limited range. Reference luma endpoints change from 0 and 255 to 16 and 235. |
| 9. pq27.mp4, PQ to SDR | Verify 8-bit limited Rec.709 and the [Reinhard reference levels](PHASE-3.md#signal-references-and-limits). |
| 10. full27.mp4, known range failure | If the encoder emits limited range, expect an explicit range error, shareable failed report and no published MP4. Check the prior copy remains playable. A successful output requires separate full-range signal review. |
| 11. rotated22.mp4, untagged22.mp4 and mismatched modes | Confirm actionable restrictions and no implicit geometry, color or engine change. Disable overrides and check normal editor compatibility. |
| 12. Longer matching source and Android footage | Cancel inspection, encoding and validation where reachable. Retry, verify clean staging, no stale results or overwritten exports, original intact, and stable playback, AirPlay, PiP and external display. Record unsupported source properties. |

A test too short for cancellation is untested for that step. The counters cover all jobs since launch. Separate hardware encoder support, correct signal levels and HDR display behavior in the physical report. LCUT-011 remains open.

## Automated evidence

From `432e8c5c9fb71823df4bbbb1ed567e653416ef46`, the integration commit was `0ce624b0fc4963ef28295ba6fe59d3d0f347e7d8`. Its queued job was superseded before running. The tested implementation is `497eda330efa996b4c479b9d2a7c79ab61dfee09`. [Workflow 50781438704](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50781438704) passed 171 unit and six UI tests. [Test archive 17432121839](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50781438704/artifacts/17432121839). The separate DevelopmentUI scheme ran the new end-to-end UI test again in Release on an ARM64 iPhone 17 Pro simulator with iOS 26.4.1. One passed, none skipped. The same landing-screen example and developer menu were used, without debug launch arguments. The test selected average bitrate, checked HDR and diagnostic menu entries, exported VFR and found both playback and report controls. Physical execution remains to be tested.

Independent download and inspection of [IPA artifact 17432070966](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50781438704/artifacts/17432070966) verified archive integrity, ARM64 iPhoneOS 0.3.0 (29), both scenes, eight pinned framework digests, notices, the bundled VFR reference bytes, developer controls, report and writer identifiers. No signing directory or provisioning profile was present.

| File | SHA-256 |
| --- | --- |
| GitHub IPA ZIP | `50f2598c96f9629da4df5b0b4d69bdadb60d9aa811523622f6980ded77a7c57d` |
| Extracted unsigned IPA | `b4a81528ab47ae1c1c32ed1361f0b71592a5beda2b15afc071aa6d661e4a20fe` |
| Test results ZIP | `9825751b618e469d4b18b09971886d25f608128691469cfd8b9009f65675ca23` |

All eight HEVC damage regressions rejected the staged outputs. The AAC fixture produced silent outputs of 26,891 bytes at 250 kbit/s and 14,815 bytes at the detail tier's 64 kbit/s floor. The separate PCM fixture passed video-only removal with no legacy counter increase. VFR and CFR tests checked the positions and duration specified above. Main10 SDR, PQ, HLG, full-range remux, explicit range rescaling and Reinhard output each had maximum sampled code error zero on the synthetic patterns. Direct full-range AVC re-encoding produced 420v instead of 420f. Validation blocked publication. The test read back a rejected report with observed limited range and encoder digest, and verified no staged directory or destination remained.

Local command generation, six dependency promotion tests, VFR input scope and benchmark result checks passed. The installed inventory and earlier LCUT-011 section analysis reproduced exactly. [LCUT-011 follow-up](LCUT-011.md) is recorded at `2a22a7efbf8c18e276827e0d85da8acd870cc49b`. No new FFmpeg path, dependency, release or signing changes.
