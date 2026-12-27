# Build 32 — editor liberation and workflow remediation

Architecture authority: [Baseline 1.2.1](ARCHITECTURE-BASELINE-1.2.1.md). Build 31.7 is the implementation foundation. Build 28 remains the latest accepted physical reference. Build 18 remains the previous development rollback. Build 32.11 is the current automated candidate; no Build 32 candidate has passed CI or physical acceptance yet.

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
| 32H.7 | Pending | Keep measurement/share/no-render assertions, navigate back through the existing navigation bar, and omit the stale descendant query. Build number 32.11; run the complete workflow before qualification. |

The previous early CI run on 32.2 (`51558696590`, source `c13881c`) failed. It ran 186 unit cases with eight failures and nine UI cases with two failures. Run `52055842838` for Build 32.4 (`65c716b`) failed compilation before tests. Runs `52057491878` and `52057949903` were canceled before tests after review found two test/configuration mismatches. Build 32.7 (`a1d7c24`) compiled for iOS 27 and ran 189 unit tests (one skipped) plus nine UI tests. Run `52059582804` failed with 13 unit assertions and one UI failure. Build 32.8 fixed those causes and ran 189 unit tests (one skipped, four failures) plus all nine UI tests in `52063714739`; the unsigned ARM64 build passed, but Release UI tests and packaging were skipped. Build 32.9 (`999a331`) corrected the standard-validator capability expectation: 189 unit tests passed with one model skip, while one of nine UI tests failed in `52066315425`. The local-measurement screen completed and exposed its share action, but the test queried the stale `localRestoration` descendant after navigating back; XCTest timed out while evaluating an accessibility snapshot. Build 32.10 (`4d9a6a6`) removed that stale query but attempted to tap a nonexistent `Done` button on the pushed restoration screen. In `52069569949`, 189 unit tests passed (one unavailable-model skip, zero failures), 8/9 UI tests passed, and the local measurement/share/no-render assertions completed before the navigation mismatch failed at `DevelopmentTests.swift:46`. The device build passed; the failed test gate skipped Release UI checks and IPA packaging. Build 32.11 restores the navigation bar back action while still omitting the stale descendant query. No Build 32 package is qualified yet.

## Changed behavior

The export plan no longer controls editor eligibility or editable values. `canRender` indicates current evidence is available so the button can be used. The actual requested execution resolves and explains the plan. Reset uses source-aware defaults without a fallback planner probe. Engine switching starts from the destination engine's defaults, retains compatible common choices and parks the previous profile.

Samples default to Quick in the app. Ordinary final output defaults to Standard. Exhaustive recheck runs against a hard link to the existing published movie and verifies its digest without re-encoding or replacing it. Native H.264 and HEVC Main have native artifact validation where the source and resolved output path match the validator contract. Each render trace records FFmpeg/FFprobe worker and version invocations; native Apple artifacts must show zero within that job. Full-range AVC remains an experimental writer path: native validation can detect a changed range and prevent publication. Unknown source metadata in the long-source fixture is explicitly interpreted for this benchmark, while provenance retains the original unknown evidence.

Frame cache holds no more than four bounded entries and rejects stale selection, revision or settings results. The external destination selector remains available through mirroring, reconnect and native AirPlay state. Diagnostic session output records currently available data and filenames in `DIAGNOSTIC-SESSION-32.schema.json`; media is opt-in.

## Verification, package and physical evaluation

Record final exact workflow, counts, archive artifact ID, digest, IPA digest, test-result artifact and actual check outcomes here after the final run. Builds 32.7 through 32.10 are failed regression runs and do not qualify a package. The action workflow is [ios-ipa.yml](../.github/workflows/ios-ipa.yml). It includes normal simulator tests, Release UI tests, unsigned ARM64 build and IPA verification. Package access is private to repository members.

Automated evidence is separate from hardware acceptance. Repeat normal H.264, HEVC Main, short and long Android VFR, color interpretation, full-range passthrough and conversion, experimental writer, cancellation/retry, AirPlay, PiP and external display on iOS 27.4. Record A18 timings and thermal response. Verify invalid export configurations remain editable, source timing remains unchanged unless selected, Quick finishes without whole-source reanalysis, the report can be shared from results, and the full session ZIP omits media by default.

## Known limits

- Screen mirroring remains system-owned. The app reports it and provides independent-canvas and AirPlay destinations where the OS exposes them.
- Quick validation samples selected video positions. It does not claim full A/V decode or whole-output cadence.
- Native unknown-color preservation is not the same as a color-managed conversion. Explicitly interpret absent tags only when the owner accepts that assumption.
- The optional archive may contain source descriptors, report paths or processing choices. Credential fields, URLs and sandbox path strings are redacted. Review before external sharing.
- Existing high-cost work and frame cache needs device Instruments data. Do not infer performance from simulator timing.
- Physical external display, AirPlay, sustained processing, heat, memory and HDR remain outside simulator qualification.

See [regression ledger](REGRESSION-LEDGER-32.md), [performance and validation design](VALIDATION-ARCHITECTURE-32.md), [runtime inventory](RUNTIME-32.md), [console guide](CONSOLE-32.md), [route model](DISPLAY-ROUTING-32.md) and [device checklist](PHYSICAL-ACCEPTANCE-32.md).
