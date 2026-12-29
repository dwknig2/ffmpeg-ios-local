# Build 32 — editor liberation and workflow remediation

Architecture authority: [Baseline 1.2.1](ARCHITECTURE-BASELINE-1.2.1.md), including its permanent direct-native execution principle. Build 31.7 is the implementation foundation. Build 28 remains the latest accepted physical reference. Build 18 remains the previous development rollback. Build 32.12 has passed automated qualification; no Build 32 candidate has physical acceptance.

## Implementation increments

| Increment | Commit | Main result |
|---|---|---|
| 32A | `5c7fffd` | Split recipe editing from preview and export preflight. Incomplete drafts and stack edits stay available. |
| 32B | `01e9b51` | Retained source presentation timestamps, separated source/selection evidence and enabled native HEVC and range experiments within validator coverage. |
| 32C | `09c2395` | Added Quick sample validation, bounded representative frame checks, native artifact validation and non-destructive audit of a published output. |
| 32D | `265c870`, `7a1c063`, `c13881c` | Clarified render actions, compared ten-second output work against 12-second and 120-second VFR HEVC sources, and bundled deterministic fixtures. |
| 32E | `5fbbe94` | Kept phone, independent canvas, AirPlay and mirror state distinct. Reconciles external scene lifecycle and preserves the local transport. |
| 32F | `6b3a4a9` | Bounded frame inspection to a local PTS window and capped revision-keyed frame cache. |
| 32G | `7ddaca2` | Added retained session events and streamed ZIP evidence with a manifest and optional source media. |
| 32H | `65c716beb765e5375ad9079bf3f3cd4fb223e6a6` | Removed export-plan gating from edit eligibility, improved engine defaults, added session export on the result screen and corrected regression coverage. Build number 32.4. |
| 32H.1 | `1b6037d60a4865555f04ff2ef7ef180668319e64` | Corrected the CI compile error in the draft-edit regression, made diagnostic export cancellable and removed a duplicate report action. Build number 32.5; workflow canceled before tests. |
| 32H.2 | `f934feb747a057a99644a0b8522a9984bfd4e946` | Corrected the proposed timing test to validate a separate draft without mutating the active recipe. Build number 32.6; workflow canceled before tests. |
| 32H.3 | `a1d7c24` | Preserve the explicit rational frame rate when resetting other settings to source-aware defaults. Build number 32.7; CI failed in tests. |
| 32H.4 | `88e18a9`, `e1c60dd` | Select native validation from resolved output evidence, record render-scoped legacy invocations, retain Quick depth for supported timed jobs, keep parked expert options editable, and make UI launch tests robust to persisted selection. Build 32.8 compiled for iOS 27 and passed the 9-test UI suite, but CI run `52063714739` stopped at four color-trial capability assertions; no package was produced. |
| 32H.5 | `999a331` | Corrected the test boundary between standard 8-bit Rec.709 native validation and explicit experimental Main10/HDR writer-trial contracts. Build 32.9 passed 189 unit tests (one unavailable-model skip) but one UI test timed out on a nested accessibility snapshot; run `52066315425` failed before Release UI or packaging. |
| 32H.6 | `4d9a6a6` | Removed the stale nested-link accessibility query, but CI run `52069569949` exposed a follow-up test mistake: the restoration screen has no `Done` button. Unit tests passed and 8/9 UI tests passed; the simulator gate failed before Release checks and packaging. |
| 32H.7 | `bb2f18d1df3cae0a9e3beff776487a2533f64376` | Kept measurement/share/no-render assertions, navigated back through the existing navigation bar and omitted the stale descendant query. Build 32.11 passed workflow `52072359197`. |
| 32I | `df37434`, `782c3d8`, `0dca2f2`, `ca74c93` | Build 32.12. Applied the permanent native-framework execution rule to AVAssetReader, AVAssetWriter, VideoToolbox, Core Image, Vision, Metal, MPS and Core Video call sites. Removed application capability guesses and arbitrary native parameter caps; added structured native failure evidence; prevented Apple validation fallback to FFmpeg. Xcode 27.2 compile, regression tests and unsigned ARM64 package passed in run `52308766114`. |

The previous early CI run on 32.2 (`51558696590`, source `c13881c`) failed. It ran 186 unit cases with eight failures and nine UI cases with two failures. Run `52055842838` for Build 32.4 (`65c716b`) failed compilation before tests. Runs `52057491878` and `52057949903` were canceled before tests after review found two test/configuration mismatches. Build 32.7 (`a1d7c24`) compiled for iOS 27 and ran 189 unit tests (one skipped) plus nine UI tests. Run `52059582804` failed with 13 unit assertions and one UI failure. Build 32.8 fixed those causes and ran 189 unit tests (one skipped, four failures) plus all nine UI tests in `52063714739`; the unsigned ARM64 build passed, but Release UI tests and packaging were skipped. Build 32.9 (`999a331`) corrected the standard-validator capability expectation: 189 unit tests passed with one model skip, while one of nine UI tests failed in `52066315425`. The local-measurement screen completed and exposed its share action, but the test queried the stale `localRestoration` descendant after navigating back; XCTest timed out while evaluating an accessibility snapshot. Build 32.10 (`4d9a6a6`) removed that stale query but attempted to tap a nonexistent `Done` button on the pushed restoration screen. In `52069569949`, 189 unit tests passed (one unavailable-model skip, zero failures), 8/9 UI tests passed, and the local measurement/share/no-render assertions completed before the navigation mismatch failed at `DevelopmentTests.swift:46`. The device build passed; the failed test gate skipped Release UI checks and IPA packaging. Build 32.11 restores the navigation bar back action while still omitting the stale descendant query. Run `52072359197` passed the complete automated workflow.

## Changed behavior

The export plan no longer controls editor eligibility or editable values. `canRender` indicates current evidence is available so the button can be used. The actual requested execution resolves and explains the plan. Reset uses source-aware defaults without a fallback planner probe. Engine switching starts from the destination engine's defaults, retains compatible common choices and parks the previous profile.

Samples default to Quick in the app. Ordinary final output defaults to Standard. Exhaustive recheck runs against a hard link to the existing published movie and verifies its digest without re-encoding or replacing it. Native H.264 and HEVC Main have native artifact validation where the source and resolved output path match the validator contract. Each render trace records FFmpeg/FFprobe worker and version invocations; native Apple artifacts must show zero within that job. Full-range AVC remains an experimental writer path: native validation can detect a changed range and prevent publication. Unknown source metadata in the long-source fixture is explicitly interpreted for this benchmark, while provenance retains the original unknown evidence.

Frame cache holds no more than four bounded entries and rejects stale selection, revision or settings results. The external destination selector remains available through mirroring, reconnect and native AirPlay state. Diagnostic session output records currently available data and filenames in `DIAGNOSTIC-SESSION-32.schema.json`; media is opt-in.

## Verification, package and physical evaluation

Build 32.11 passed all workflow gates: 189 unit tests with one unavailable-model skip, 9/9 UI tests, unsigned ARM64 device build, 4/4 Release UI tests and the IPA package verifier. The [workflow](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/52072359197) ran on exact implementation SHA `bb2f18d1df3cae0a9e3beff776487a2533f64376`. Downloadable [unsigned IPA artifact 17962766046](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/52072359197/artifacts/17962766046) (12,301,095-byte artifact archive) has artifact ZIP SHA-256 `9673f97ebda2d424d414a935a469df2cdb916ce8fa776ad947b3cf53defd053f`; the contained 12,388,299-byte IPA SHA-256 is `c29ce84f98826b57da4a4e719f4287b09a1ca5267ebcafbd42add754c52886f2`. [Test results artifact 17962154673](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/52072359197/artifacts/17962154673) is 73,450,638 bytes with archive SHA-256 `43a0870346e93b87b2dfe08742fdda470de322a3922b1abb0e314cd63d1991b4`. Both artifacts were available and unexpired when checked. Independent Linux extraction and `tests/verify_ipa.py` confirmed version `0.3.0`, build `32.11`, minimum `27.0`, SDK `27.2`, thin `arm64`, primary and external scenes, all eight embedded FFmpeg framework hashes, and the matching IPA digest. The action workflow is [ios-ipa.yml](../.github/workflows/ios-ipa.yml). Builds 32.7 through 32.10 remain failed historical candidates; Build 32.11 is automated-only, not physically qualified.

### Build 32.12 automated qualification

The [Xcode 27.2 workflow](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/52308766114) passed on workflow head `fcbceeb0e61f2970f087e6e0a5f6308984c23f28`; the application source/test candidate is `ca74c935d2e0d18b728bfbefac0fc967e263bbac`. The workflow pinned Fastlane `2.243.0`, passed dependency-promotion checks and iOS 27 SDK preflight, built an unsigned ARM64 device app, passed **189 unit tests (1 expected unavailable-model skip; 0 failures)**, **9/9 normal UI tests**, and **4/4 Release development-control UI tests**. It then packaged the unsigned IPA, passed `tests/verify_ipa.py`, and uploaded both artifacts. The Release suite includes `testVideoOnlyWriterFromLandingScreen`, which passed in 62.4 seconds. An earlier run `52300686676` on the same application source failed that Release test; the succeeding rerun had no application-source changes. The intermittent failure's root cause is not established, so the regression test remains enabled and the earlier failure remains part of the record.

Download the [unsigned ARM64 IPA artifact 18057354341](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/52308766114/artifacts/18057354341) (12,334,911-byte artifact ZIP). Artifact ZIP SHA-256: `24f3fec1f4ba9441ba9c2177e6e048e1e1ccdcc471d0b85c07452c92cc9db423`. The contained 12,421,733-byte `LocalCut-unsigned.ipa` SHA-256 is `fd90af3351c4fda90582189172e45a0b53a983e21e90defc6f8a45a4a903cef1`. The [test-results artifact 18058717222](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/52308766114/artifacts/18058717222) is 122,633,972 bytes with ZIP SHA-256 `39e7bace5d47370fa700cbd3938c30453ef08e97f10e2d95e0b48430bdac437c` and contains both `.xcresult` bundles plus Release summary/test JSON.

Independent Linux extraction verified ZIP CRC, `0.3.0 (32.12)`, iOS minimum `27.0`, iOS SDK `27.2`, thin ARM64 Mach-O, primary and external scene registration, the Build 29+ development controls and fixture, and all **8/8 embedded framework SHA-256 values** against the dependency inventory. Xcode's Release result also contains priority-inversion runtime warnings at `NativeInspection.swift:193` in UI tests. Tests passed, but this remains an unqualified responsiveness issue for physical investigation. The best-effort activity JSON export used an incorrect test identifier and emitted an error; the complete Release `.xcresult`, summary and test-tree JSON were still archived and all four Release tests passed. This does not alter the qualification result.

Build 32.12 is **automated-only**, not device-qualified. Evaluate it on hardware using `docs/PHYSICAL-ACCEPTANCE-32.md`; Build 28 remains the accepted physical reference, Build 18 the rollback, FFmpeg remains frozen, PR #6 remains draft, and LCUT-011 obligations remain open.

Independently verified embedded framework SHA-256 values:

| Framework | SHA-256 |
|---|---|
| `ffmpegkit.framework` | `4c917b1a799c601bb525b888c041a0075effdccf3887f6144f20836ae6caa893` |
| `libavcodec.framework` | `5a1727df34f9cef84be8f52064adde034a5e0fd567af291250011db65e67d24a` |
| `libavdevice.framework` | `11edff10bb1f34ce6f57e9b4fb062547adc37c7b78c0d31e4e2eea25e2201b82` |
| `libavfilter.framework` | `f7fb22a8822fd734952dcfc19f0024c7aa0b4e086ee64d9001bc0281c0aba9a9` |
| `libavformat.framework` | `605670e30caef6dd95a172bd48842ee5123e3dda32d4269e716aa6a3ad914318` |
| `libavutil.framework` | `0058c777934db4038db1d82bf763db115ad9ac5434f21c79fc13deff594ca43e` |
| `libswresample.framework` | `2a67fcdf161dd6822943f3c00dc7c1755532f1414541b290b4054b703ab8741d` |
| `libswscale.framework` | `7dd3bba6c59ffdafe20789f7df6ff01bd7a0a8d20bb9e05b5527d0d3afd65ff8` |

Automated evidence is separate from hardware acceptance. Repeat normal H.264, HEVC Main, short and long Android VFR, color interpretation, full-range passthrough and conversion, experimental writer, cancellation/retry, AirPlay, PiP and external display on iOS 27.4. Record A18 timings and thermal response. Verify invalid export configurations remain editable, source timing remains unchanged unless selected, Quick finishes without whole-source reanalysis, the report can be shared from results, and the full session ZIP omits media by default.

## Known limits

- Screen mirroring remains system-owned. The app reports it and provides independent-canvas and AirPlay destinations where the OS exposes them.
- Quick validation samples selected video positions. It does not claim full A/V decode or whole-output cadence.
- Native unknown-color preservation is not the same as a color-managed conversion. Explicitly interpret absent tags only when the owner accepts that assumption.
- The optional archive may contain source descriptors, report paths or processing choices. Credential fields, URLs and sandbox path strings are redacted. Review before external sharing.
- Existing high-cost work and frame cache needs device Instruments data. Do not infer performance from simulator timing.
- Physical external display, AirPlay, sustained processing, heat, memory and HDR remain outside simulator qualification.

See [regression ledger](REGRESSION-LEDGER-32.md), [performance and validation design](VALIDATION-ARCHITECTURE-32.md), [runtime inventory](RUNTIME-32.md), [console guide](CONSOLE-32.md), [route model](DISPLAY-ROUTING-32.md) and [device checklist](PHYSICAL-ACCEPTANCE-32.md).

## 32I — direct native framework execution

Root [AGENTS.md](../AGENTS.md) now records the permanent owner directive. The [native execution audit](NATIVE-EXECUTION-32.md) details the source changes and limits. Apple codec observations in editor evidence are now advisory only; AVAssetExportSession is asked again at execution. Apple source-preserve color and valid irregular source timestamps reach native execution rather than being rejected by the previous local capability matrix. Preserve requests no longer relabel output as Rec.709. Native validator coverage remains a separate publication boundary; a missing validator now creates an indeterminate required criterion, leaves the staged output unpublished, and does not run FFmpeg/FFprobe.

The native writer no longer imposes fixed bitrate, output-dimension or 24-operation limits before AVFoundation/Core Image can evaluate structurally valid requests. `canApply`, `canAdd`, return statuses, nil results and framework errors are retained as native diagnostics in failed-job reports. The iOS Simulator SDK used by Xcode 27.2 does not declare `VTFrameRateConversionConfiguration`. `MotionRenderer` therefore reports that exact compile-time API boundary on simulator, while device builds call the declaration and query runtime support. This is an SDK target difference, not evidence that simulator runtime support returned false. Build 32.12 qualification is recorded above.


## Build 32.13 SDK modernization checkpoint

Build 32.13 implementation started at `626c9d4` and modernized the primary AVAssetExportSession path. Build 32.13.1 at `7e590262a5d950ed8a42eb753f9df3a2107f3930` updates the development UI test to query the visible Run button by button label and assert enabled/hittable state. Workflow `52470947820` is running. The initial workflow `52466685981` exposed a compile error because Xcode 27.2's `AVAssetExportSession.State` has pending, waiting and exporting progress cases, but no completed/failed/cancelled cases. That source was corrected in `4a4a99d5ebdfa0a9966f55fe9e6960c3954e6d30`. Its full simulator test run later failed at `DevelopmentTests.testConsoleStackToGeneratedControl` because the helper searched accessibility identifiers for the visible `Run` label. This was a test locator mismatch, not evidence the app hid Run. The suite did not qualify and produced no candidate IPA.

The 32.13.1 run and package status will be recorded here after CI finishes. Async export uses `export(to:as:)` and `states(updateInterval:)`; task cancellation drives cancellation. Existing reader and writer call sites still emit iOS 27 deprecation warnings and are not yet migrated. No claim of complete SDK modernization is made. The Xcode workflow also reports priority-inversion warnings in source inspection and cancellation UI tests. Their causes remain unproven.
