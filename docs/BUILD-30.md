# Local Cut 0.3.0 Build 30

Private sideload development build. Build 28 remains the accepted physical reference, Build 18 the previous development rollback and v0.2.1 Build 4 the release rollback. PR #6 stays draft on the conflicting rewrite/from-feature-request base. [LCUT-011](LCUT-011.md) remains open. Neither an IPA nor a simulator run establishes device acceptance.

## Automated gate passed · physical qualification pending

[Unsigned ARM64 IPA in ZIP](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/51029755813/artifacts/17537979995) · [test bundle](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/51029755813/artifacts/17540036467) · [CI attempt 2](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/51029755813/attempts/2) · [reference ZIP](fixtures/LocalCut-30.zip).

Implementation `78ebe4d7b88bc13efe34bec0f3176643059e07bd` passed on Xcode 27.2 and iPhone Air simulator 27.2. Of 178 unit cases, 177 passed, one model test skipped and zero failed. All 8 UI cases passed, including measurement without a model, manual VFR export and blending. The three development cases passed again in Release. The test-only Apple Evaluations integration compiled. Device inference, optical-flow execution and thermal qualification remain open. The Release test report flagged a potential priority inversion in NativeInspection.swift. Recheck with Instruments under sustained load.

| Download | Artifact ID | SHA-256 |
|---|---|---|
| IPA ZIP | 17537979995 | `1032fbb80f898985667edc2cd962ee4c3386215a3df15d3344d4a666a50fcc49` |
| Extracted LocalCut-unsigned.ipa | same | `0aade960cb627e649d6e8dd853a6b3840247d8346fb85a7cb03d96af7074df01` |
| Test results ZIP | 17540036467 | `66b74329b1c4e77e378126366509c2d4a9ceaebf5dbfb797df8bd25582ca3f0b` |

Both archives were downloaded and checked independently. ZIP CRC, version 0.3.0 Build 30, ARM64 iPhoneOS, SDK 27.2, plist and executable minimum 27.0, primary and external scenes, eight pinned framework digests, notices, VFR resource and device feature markers passed. The app executable had no code signature command and the package had no provisioning profile. The command-generation, six promotion tests, VFR input-scope test, historical benchmark checks and three LCUT-011 archive comparisons also passed. The GitHub-hosted downloads require repository access and expire.

## Configuration and implementation

- Starting point `de629cffec48962aabfae19b969eaf617462e7a7`. Preflight `f49c94faac0bc723e682ee04f08d7dcaf1ad6867` passed [50938558456](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50938558456) before feature integration. Xcode 27.2, both 27.2 SDKs, iPhone Air iOS 27.2, 171 unit + 6 UI and 1 Release repeat. Verified ARM64 iPhoneOS, 27.0 in plist and LC_BUILD_VERSION. Use the final package below, as the preflight build lacks the features.
- LCUT-009 `3dede779a71dd18ed6c366173ee2585481b8d5cb` and `16132cffc690edf1614d4fe0c8301f6cdf6f2989` cover synthesis, provenance, fixtures and Release exercises.
- LCUT-010A `e7f54e8a1379bd192b913f0004b927579b50cfa9` and `e851847b5e79f9bfdbb7291fc262664dc4643b06` cover measurements, local inference, review and fixed goal evaluations.

### SDK and regression findings

Xcode 27.2 could not resolve Evaluations in the application target in run 50945372159. Commit `bf386cf8ce45adfd8aa4878bb7989be5d803c8de` uses the Apple framework in the test target where importable and performs the same four exact checks directly in the sideloaded application. Run 50945849309 exposed missing simulator declarations. Commit `b735e9eeea6267e99c4578cd04aa398d5e5135c7` checks the device target first and isolates VT conversion from the simulator. Both SDKs ship VTFrameProcessor_FrameRateConversion.h with a TARGET_OS_SIMULATOR exclusion. The device build compiles against iOS 26+ declarations, runtime support remains mandatory.

In [50946330328](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50946330328) the writer published successfully. The new performance section displaced report access in the visible list. A relaunch and system Files picker check also failed. Commit `78ebe4d7b88bc13efe34bec0f3176643059e07bd` prioritizes report access, exercises dismissal, allows the system picker time to present, and verifies Release capability markers. Runs 50949562256, 51032820372 and the first attempt of 51029755813 acquired no hosted runner. The latter succeeded on retry.

## Native processor matrix

Open **Export → Developer mode → Use Apple video only**. Use AVC quality or average bitrate with an upright, zero-start, limited Rec.709 SDR 8-bit H.264 original, decoded 420v, identity transform, no effects, original geometry and explicit audio removal. Dimensions must fit the existing 4096 per-axis writer bound and the selected processor. Rotated, HDR, full-range, Main10, HEVC and audio-retaining synthesis are outside this contract. Other existing modes remain separate. Select an explicit output grid to reveal **Between captures**.

| Selection | Mechanism and evidence | Limitation |
|---|---|---|
| Preserve timestamps | Entire original, presentation-by-presentation verification | No fractional trim in this mode |
| Frame duplication | Last presentation at or before each requested time | No recovered motion |
| Frame blending | Linear time-weighted interpolation of both 420v planes | Can ghost. No motion estimate |
| VideoToolbox interpolation | VTFrameProcessor with frame-rate conversion, quality priority and fractional phase | Runtime support, dimensions, 420v negotiation and session must all succeed. Internal confidence is opaque |
| Vision flow + Metal | Two high-accuracy optical-flow requests per pair, RG32F fields, MPS Gaussian guidance, Metal warp with residual and reverse consistency gating | Requires supported revisions, working device, MPS, compatible textures and compute pipeline. Rejects unsupported execution |
| Adaptive block motion | CPU, independent forward and reverse luma patch searches, 16×16 tiles, residual and consistency weights, nearest sample at occlusions | ±15-pixel search, coarse boundaries. Can miss faster motion and repeated patterns |

All experiments remain selectable. There is no automatic switch after processor failure. A gap above the selected 25–500 ms threshold, a detected scene cut or a missing right neighbor holds the left image. The heuristic compares sparse luma distance and histogram changes. It can mistake flashes for cuts. Occlusion decisions within synthesized images do not imply that every pixel was synthesized. Grid conversion can drop off-grid captures. A grid changes sampling, never playback speed. Input reinterpretation is separate and unavailable in this writer.

The reader retains an adjacent pair, caches one pair of motion fields, uses a bounded output pool and waits for writer readiness. Metal resources belong to the job. Cancellation waits for in-flight framework calls before cleanup. The published frames.csv contains rational output and source times, decision and adaptive confidence where measured. Its digest, counts, throughput, sampled process RSS and thermal state accompany the job. Neither counts nor checksums certify pixel accuracy.

## On-device intelligence matrix

Open **Edit assistant → Measure and review restoration**. The original stays local. Measurements work without an available language model.

| Feature | Evidence and limits |
|---|---|
| Timing | Whole decoded timeline extrema. Recent exponential mean (weight 0.25) divided by first eight mean intervals after at least 18 presentations. A rising ratio can indicate capture deterioration |
| Preview analysis | Up to six distinct previews, maximum dimension 384. Mean gray, fraction below 48, flat-region residual, horizontal edge strength and softness, 8-pixel boundary excess and large differences between previews. Vision counts previews with faces when available |
| Interpretation | LanguageModel capability checks on SystemLanguageModel.default. Requires local availability, locale and guided generation. Pass one preview when vision is supported, with additional attachment type check from 27.2. Otherwise use measured text. Dynamic profile offers a read-only measurement tool when supported |
| Review | Five generated goal flags, no generated numbers or commands. A deterministic Apple preset proposes spatial cleanup and exposure. A separate silent writer offers high-quality adaptive 30 fps when requested. Each alternative shows omissions and planner conflicts. Applying replaces Apple options, preserves trim/crop and requires a separate export |
| Evaluation | Four fixed on-device text cases test exact flags and permission for motion and silence. No model judge. Report the model variant, latency and both scores. This small set cannot certify broader intent recognition |

The image statistics depend on preview conversion, resize and content. They cannot isolate sensor noise, motion blur, codec damage, facial identity or lost detail. A sampled transition count is not a complete scene scan. No temporal denoiser or facial reconstruction is implemented. Review reports for private paths and clip information before sharing. No cloud, Private Cloud Compute, API key or third-party model is involved.

## Reference and measurement method

[Reference ZIP](fixtures/LocalCut-30.zip) contains raw grayscale Y reference PNGs, positions.csv, SHA256SUMS.txt and Files-importable videos. MotionFixtureTests creates the 320×192 AVC copies using AVAssetWriter. Retain the two attachments under docs/fixtures/build30 and run `python tools/build30_fixtures.py` to reconstruct the ZIP. Compare the two encoded clips visually only. Use the raw generator for numeric scores.

Fixture commit `526f31e2ec6f22d5be8c84247a9af509e679c00e` preserves the two native test attachments from run 50946330328. Archive SHA-256 `7ad2b24a3d36dcdbd3958a583b2b28415e62a19a6603ce97539c9ec2fa7a05d6`. Lowlight-vfr SHA-256 `f11078119034fd20bc347160054190951a3e6e990d37f46f34b9529c3bed943d`. Lowlight-30 SHA-256 `caaf479d5f847f20d82bc46d079a03072b6cd3e3eff2d2123ff0f3fd9f6f6324`. Both movies present exactly one second. The VFR track has 640 media ticks. Its unit-rate edit presents 600 of them at 600 Hz from zero. The packaging script independently checks every position using the media timescale, plus the movie duration and edit list.

The in-app benchmark moves a patterned patch four pixels per tick against a dark noisy background, interrupts it with an occluder, cuts at tick 16 and withholds 19 of 30 frames. Only the withheld positions are scored, including intentional holds. MAE uses 8-bit luma codes. Temporal error is mean absolute change in signed reconstruction residual between successive withheld positions. Severe error counts absolute differences above 32. Detail is horizontal absolute-gradient energy relative to reference. Noise and ringing can raise it above 100%. Throughput includes pattern generation and scoring. RSS is sampled process memory, not GPU allocation or incremental peak. Thermal raw values 0–3 mean nominal through critical.

The earlier [72-case comparison](LCUT-008.md) motivated separate noise, occlusion, gap and cut checks. Its mean reconstruction errors for duplication, blend, motion and adaptive were 8.499, 7.703, 6.390 and 7.786 respectively. Different inputs and algorithms preclude direct ranking against this benchmark. The earlier adaptive mode did not consistently win. Record fresh results on both devices before choosing any default.

## Qualified simulator measurements

[Raw benchmark records](../benchmarks/build30-simulator.txt) come from the successful attempt of run 51029755813. The numeric scores matched those in 50946330328. Native movie attachments vary across encodes. Use the fixed reference ZIP for byte comparisons.

| Method | MAE | Temporal error | Severe % | Detail % | Withheld frames/s | Process RSS MiB | Generated / held |
|---|---:|---:|---:|---:|---:|---:|---:|
| Duplicate | 23.11 | 25.03 | 13.21 | 103.70 | 19.79 | 485.8 | 0 / 19 |
| Blend | 21.85 | 23.41 | 12.30 | 90.13 | 14.71 | 485.9 | 12 / 7 |
| Adaptive | 21.71 | 24.64 | 12.72 | 101.01 | 10.12 | 485.6 | 12 / 7 |

Adaptive retained more gradient energy than blending and slightly improved MAE. Blending had lower severe and temporal error. The cut holds contribute large errors to every method. No universal winner is established. Thermal readings were nominal throughout the measured endpoints. Vision failed to create the motion flow estimator. VT frame conversion requires a physical device. Neither has measured performance here.

The existing twelve stage cancellation tests measured 1.83–201.80 ms to cleanup, longest at encoding. These are controlled pipeline checks. Measure cancellation during an actual Vision, VT and adaptive job on each device. Local analysis of variable22 took 1.663 s for five distinct previews. Its decoded interval range was 41.67–125 ms. No model inference latency, goal accuracy, actual camera footage or sustained thermal measurements were available on this simulator.

## Unified device acceptance

Record model, OS build, beta status, battery and starting thermal state on both iOS 27.3 devices. Use the same original files and preserve originals, reports, frame logs and a prior good export.

1. Verify Build 30 and repeat Build 28 HEVC Main limited Rec.709 and H.264 playback, AirPlay without mirroring, local transport, PiP and independent display. Check Apple/FFmpeg switching without changing the active source.
2. Run variable22.mp4 with preservation (21 presentations), then 24/1 blend (21 originals plus three synthesized). Verify one-second duration, silent output and zero legacy starts. Confirm rotated22.mp4 cannot enter synthesis.
3. Run lowlight-vfr.mp4 at 30/1, 125 ms with every method. Expect 11 original positions plus 19 holds for duplication. For synthesis expect 12 generated plus seven holds. Compare with lowlight-30.mp4 at the cut, occluder and gap. Change the gap and inspect the manifest. Check 30000/1001 fractional trim separately.
4. Record VT session support, Vision/Metal/MPS execution or exact errors. Share the benchmark twice per device, cold and warm. Inspect face edges, ghosts, blur, flicker and invented texture on actual Android night footage. Compare to duplication before selecting a method.
5. On sustained 720p and 1080p jobs share performance and thermal reports. Cancel in processing and validation, retry immediately after cleanup and change source. Verify responsiveness, prior export survival, no partial output and no processor fallback. Check the known full-range AVC failure remains diagnostic.
6. Offline, measure with intelligence disabled. Then use an available local model with the example request. Save measurements, variant, modality, tool availability, latency and fixed evaluation scores. Test requests to keep sound and timestamps. Check unsupported goals and image-borne instructions cannot trigger edits or exports. Cancel, switch clips and verify stale proposals cannot apply.
7. Review each alternative and its conflicts. Apply one intentionally. Verify the actual export matches the selected plan, with the expected audio and timing. Record discrepancies before any support promotion.

## API evidence

Reviewed current SwiftUI Expert guidance and Context7, then checked Apple's [frame-rate conversion](https://developer.apple.com/documentation/videotoolbox/vtframerateconversionconfiguration), [Vision optical flow](https://developer.apple.com/documentation/vision/vngenerateopticalflowrequest), [multimodal prompting](https://developer.apple.com/documentation/foundationmodels/analyzing-images-with-multimodal-prompting), [dynamic profiles](https://developer.apple.com/documentation/foundationmodels/composing-dynamic-sessions-with-instructions-and-profiles) and [Evaluations](https://developer.apple.com/documentation/evaluations/evaluating-language-model-responses). The linked SDK and runtime checks govern actual availability.
