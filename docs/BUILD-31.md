# Build 31 — runtime processing

## Current candidate · 0.3.0 (31.7)

[Download unsigned ARM64 IPA archive](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/51265089021/artifacts/17635253440) · [Actions run](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/51265089021) · [Test results](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/51265089021/artifacts/17636480823)

Implementation `770fd08ba844d6913e2155da35e49df4788bddff` puts published playback and sharing before export options. Automated gate passed. Physical evaluation pending. This is the first full interactive candidate to pass. GitHub artifact downloads require repository access and are scheduled to expire March 23, 2027. Extract LocalCut-unsigned.ipa and use the existing private sideload process.

| Evidence | SHA-256 |
|---|---|
| IPA archive 17635253440 | `a10a21ec75a3c0d99edaa344eecfdc252084c711074e57ea68f203916379a6b0` |
| Extracted IPA | `43322b9b1f416ee4d26d12ed9641589ed996dd1659b12a618c8b2684c413bcfe` |
| Test archive 17636480823 | `df9867aa4b5783dae65dc715f80bdfa2c2a14f1b9422e82bd4d4b98b882a1590` |

Xcode 27.2, iPhone Air simulator 27.2. Of 184 unit cases, 183 passed and GoalEvaluationTests.testAppleEvaluationWithLocalModel skipped. All 9 UI cases passed. All 4 development scenarios passed again under Release, including entering a console effect and adjusting its generated slider. The Release summary still reports the inspection priority inversion. Investigate with device Instruments. No device, sustained-performance or on-device model qualification is inferred.

Downloaded and hashed both ZIPs. Verified CRC, extracted digest, device ARM64, iPhoneOS SDK 27.2, minimum 27.0 in Info.plist and Mach-O, both scenes, eight framework digests, notices, VFR sample, runtime registry, console, inspector, VT discovery and job and workspace components. No app signature load command or provisioning profile.

### Observed behavior

- Simulator discovery returned 252 filter definitions. 187 matched adapter rules, leaving 65 needing more support. This count is metadata-based. Preflight VT sessions at 320×192 reported OSStatus 0 with 69 H.264 and 89 HEVC properties. Hardware behavior is device-specific.
- RuntimeTests restored two console-configured instances after disabling and enabling the second step. CIExposureAdjust at −2 EV and CIColorControls at 0.1 saturation affected preview pixels. Following cancellation and cleanup, the AVC writer published the VFR fixture. First-frame decoded luma mean changed from 84.7291666667 to 66.0592447917. The original digest and legacy invocation counter stayed unchanged. This demonstrates a modification, without asserting pixel identity between preview and encoded video.
- PlatformTests exercised the example text and JSON, validated their graph, checked GUI-model edits through the console, compared matching presentation frames and installed a portable document on another compatible recording. Tests separately covered a failed edit transaction, invalid keys, disabled unknown instances, origins, affine transforms, undo/redo and dependency review. The second recording was replanned and configured. Repeat the full manual Files and export sequence on the device.

## Continuity

Started from the owner's quick looks and selective reset at d8c4c77dded8d62d14d847817c97a3fd41487d69. Build 30 implementation 78ebe4d7b88bc13efe34bec0f3176643059e07bd and record 9a3226eceeb87966560c2fd2e9e05c5624ce8847 remain in history. The [new architecture](ARCHITECTURE-BASELINE-1.2.md) supersedes the previous engine-first UX. Keep the conflicting rewrite/from-feature-request base unchanged. Build 28 remains physically accepted and Build 18 the previous rollback. Existing [reference movies](fixtures/LocalCut-30.zip) remain suitable.

## Implementation checkpoints

- `8ff268a489c902ac4f9f4e604fbcbc56551e50da` 31A extend per-media recipes with portable ordered effects and versioned writer documents
- `60ebefe0cd1a7136ebc445e0d41baf1f44c158da` 31B discover Core Image metadata and execute checked stacks in preview, Apple composition and AVC writer
- `4ad046b06c3c6ac202d31da675ee9bf04ac8e893` 31C edit ordered runtime effects with metadata controls and original comparison
- `1cfa3007e975009a6561893ffd4afb003ef2668e` 31D share typed console edits, preset review, capability responses and Files recipes
- `6e09750ecf1bf51067fa38da03db00694aec565c` 31E default to Apple, resolve native writer dependencies and collect consequential changes for review
- `cc28b71382011a0d2c44683ab1fbd9c497fd280e` 31F add native Lanczos output sizing, keyframe requests, quick filters and combined restoration
- `a8286c1e0558e06d49360ed5207d8d7c63ee0ef5` 31G.1 isolate early development candidate 31.1 and test dependency review, cancellation and retry
- `79143c3fd1f5454f59b735a66fa28d2bc582977a` 31G.2 add origin tracking, bounded undo and redo, bypass, favorites and typed affine and generator adapters
- `2a0a8d657ef97636396cfc2f6c698e83eb7ea9c5` 31G.3 add structured jobs, script transactions, VT probes and synchronized frame analysis
- `9eed0f8964ff72d5e3b011c23063511fac99e3ad` architecture checkpoint and working agreement
- `ff9d9fb94f712f133a462bd1fe8ef4d6b641f1ad` 31H cross-recording, frame study, transaction and Release UI coverage
- `ea094e377ebae621c987f7fb6d56379d93d6056e` 31.3 custom writer grids, reviewed repairs, Files workspace and examples
- `7d6a2a971d86cdc60341a90e3298777864fcbc14` 31.4 motion threshold controls, encoder reordering requests and executable examples

## Use it

[Capability inventory, registry and limitations](RUNTIME-31.md) · [Console and external automation](CONSOLE-31.md) · [Recipe schema](RECIPE-31.schema.json) · [Request schema](JOB-31.schema.json) · [Reference files](examples/31)

Start with Open VFR example. Use Effects or Console and then Export. Motion, quality & audio opens native choices with related controls resolved together. Silent compatible VFR can use the AVC writer directly. For sound and irregular timing, choose explicitly between a compatible preset clock and video-only preservation. Inspect the plan before running. The advanced compatibility picker still offers the frozen legacy path. Runtime effects need a native adapter. Bypass explicitly to compare with legacy.

## Physical evaluation

1. Keep Build 28 and a copy of your project data. Check the candidate version, device, OS, thermal state and free space. Use a copy of a short recording. Save its digest.
2. Open the VFR example. Search for CIExposureAdjust in Effects, check its metadata, add it and set inputEV to −2. In Console read `get 1 inputEV`. Set it to −1. Verify the generated slider changed. Add CIColorControls with inputSaturation=0.1. Move, duplicate, disable, undo, redo, reset a parameter and re-enable. Check global bypass.
3. Use Before and After. Inspect the same PTS with wipe, difference, edge and pair modes. Zoom and pan a textured region. Capture a snapshot. Check short-loop playback. Record any preview mismatch. Recheck after changing preview size.
4. Restore the two-step stack, darken by two stops, validate and export. Check visibly darker and desaturated output. Compare decoded frames at matching timestamps and inspect the digest and report. The actual saved video must show the change. Verify the original and a prior successful export are intact.
5. Save JSON and a preset. Clear the stack, restore JSON, then apply it to another compatible recording. Import lowlight.txt and test transaction rollback with an invalid key. Try a missing filter in a copy of the JSON. Confirm repair retains it disabled, other steps survive and no job starts automatically.
6. Import the example validation and execution requests. Confirm review and cancellation work before applying. Save a result and match request, job and output digest. Save a workspace and inspect the files externally. Confirm there are no copied recordings or private databases.
7. Select a clip with audio. Request motion and check the combined audio, codec and timing changes. Cancel once and check prior settings. Try an explicit custom grid, adaptive thresholds, Lanczos and keyframe interval on suitable AVC. Verify frame provenance. Try a rejected combination, cancel a long render during validation and retry. Confirm no stale publication.
8. Repeat normal H.264, accepted HEVC Main, FFmpeg compatibility, VFR, HDR trials, captions, AirPlay, PiP and independent display checks. Run a sustained low-light Android recording. Log processor failures, memory, heat, preview latency and cancellation response. Record device observations separately from automation.

## Roadmap

Prioritize device findings and usability. Measure representative filters on long footage before changing preview caching. Add typed LUT and auxiliary-file adapters, session-specific encoder controls and native PCM processing as demand warrants. Validate any broader HDR surface separately. Keep LCUT-011 evidence work independent. A future worker requires durable ownership transfer and single-writer publication before any entitlement change.

## Integration ledger

Runs use the [existing workflow](../.github/workflows/ios-ipa.yml) with no release or signing step on this branch. Component checkpoints do not qualify later interfaces. Each run identifies its own source tree.

| Run | Scope and result |
|---|---|
| [51251364660](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/51251364660) | 60ebefe, engine only. 179 unit passed, one skipped, 8 UI passed, 3 Release repeats passed. IPA artifact 17630827291, ZIP SHA-256 50e06fb1383444007cc63ab5e177226b7d241c7b400b7b4cd929e215ead3b0f1, IPA ba73efb35998e254a5434c7ec9918156819ebedb50acb320a7e1f69d21ed0a38. Independently verified package. Predates interactive controls. |
| [51251927345](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/51251927345) | 6e09750, first full editor attempt. Failed detached legacy VFR intent, simulator model service and UI tests. |
| [51252404937](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/51252404937) | 31.1, a8286c1, failed cached VFR export and engine menu UI. |
| [51253205776](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/51253205776) | 31.2, 2a0a8d6, cached VFR failure and stall preparing UI runner. |
| [51254324769](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/51254324769) | 31.3, ea094e3, no runner acquired. No test claim. |
| [51254957179](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/51254957179) | 31.4, 7d6a2a9, model service, detached VFR and UI failures. |
| [51255713004](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/51255713004) | 31.5, 2531133cb1ffb190183184ed104e3fa05b0b5b76, separated standalone intent from app defaults. Standalone Apple H.264 kept a HEVC default and triggered the legacy sentinel. Compatibility and measurement controls also needed layout fixes. |
| [51260542025](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/51260542025) | 31.6, 1feac15755eb42b28d1927d3975e992f3e6758f8, source codec and advanced navigation fixes. 183 unit passed, one model skip. UI 8/9. Recording in artifact 17633223602 showed successful Apple export with playback action below the visible form. |

The simulator may advertise model availability while ModelManager rejects inference. The evaluation now probes actual simulator inference before assessing consent. It still requires the original consent score when subjects are available. Failed editor attempts did not produce an independently qualified early interactive IPA. The app checks requested operations at planning and at execution, keeping the prior publication and cancellation gates.

Local verification passed command generation, six dependency promotion tests, VFR input scope, historical benchmark checks, the three LCUT-011 archive comparisons and sample JSON validation against the schemas. The [fixture archive](fixtures/LocalCut-30.zip) SHA-256 is `7ad2b24a3d36dcdbd3958a583b2b28415e62a19a6603ce97539c9ec2fa7a05d6`.
