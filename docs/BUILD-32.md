# Build 32 — editor liberation and workflow remediation

Architecture authority: [Baseline 1.2.1](ARCHITECTURE-BASELINE-1.2.1.md). Build 31.7 is the implementation foundation. Build 28 remains the latest accepted physical reference. Build 18 remains the previous development rollback. Build 32.7 is the current automated candidate; no Build 32 candidate has passed CI or physical acceptance yet.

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
| 32H.3 | Pending | Preserve the explicit rational frame rate when resetting other settings to source-aware defaults. Build number 32.7. |

The previous early CI run on 32.2 (`51558696590`, source `c13881c`) failed. It ran 186 unit cases with eight failures and nine UI cases with two failures. Failures identified outdated planner eligibility expectations, full-range native-validator expectations, unknown color tags in the performance fixture and a report action below the visible result. Run `52055842838` for Build 32.4 (`65c716b`) failed during Swift compilation before tests: `RemediationTests.swift` used nonexistent `CropMode.fill`. Build 32.5 (`1b6037d`) passed SDK discovery but workflow `52057491878` was canceled before tests after review found an incorrect assertion checking the current rather than proposed profile. Build 32.6 (`f934feb`) passed device compilation but workflow `52057949903` was canceled before tests after review found Reset discarded an explicit frame-rate choice. Build 32.7 preserves the selected rational rate. CI must still qualify the complete candidate.

## Changed behavior

The export plan no longer controls editor eligibility or editable values. `canRender` indicates current evidence is available so the button can be used. The actual requested execution resolves and explains the plan. Reset uses source-aware defaults without a fallback planner probe. Engine switching starts from the destination engine's defaults, retains compatible common choices and parks the previous profile.

Samples default to Quick in the app. Ordinary final output defaults to Standard. Exhaustive recheck runs against a hard link to the existing published movie and verifies its digest without re-encoding or replacing it. Native H.264 and HEVC Main have native artifact validation where the source and requested path match the validator contract. Full-range AVC is accepted only when the explicit operation and decoded output meet policy. Unknown source metadata in the long-source fixture is explicitly interpreted for this benchmark.

Frame cache holds no more than four bounded entries and rejects stale selection, revision or settings results. The external destination selector remains available through mirroring, reconnect and native AirPlay state. Diagnostic session output records currently available data and filenames in `DIAGNOSTIC-SESSION-32.schema.json`; media is opt-in.

## Verification, package and physical evaluation

Record final exact workflow, counts, archive artifact ID, digest, IPA digest, test-result artifact and actual check outcomes here after the final run. The action workflow is [ios-ipa.yml](../.github/workflows/ios-ipa.yml). It includes normal simulator tests, Release UI tests, unsigned ARM64 build and IPA verification. Package access is private to repository members.

Automated evidence is separate from hardware acceptance. Repeat normal H.264, HEVC Main, short and long Android VFR, color interpretation, full-range passthrough and conversion, experimental writer, cancellation/retry, AirPlay, PiP and external display on iOS 27.4. Record A18 timings and thermal response. Verify invalid export configurations remain editable, source timing remains unchanged unless selected, Quick finishes without whole-source reanalysis, the report can be shared from results, and the full session ZIP omits media by default.

## Known limits

- Screen mirroring remains system-owned. The app reports it and provides independent-canvas and AirPlay destinations where the OS exposes them.
- Quick validation samples selected video positions. It does not claim full A/V decode or whole-output cadence.
- Native unknown-color preservation is not the same as a color-managed conversion. Explicitly interpret absent tags only when the owner accepts that assumption.
- The optional archive may contain source descriptors, report paths or processing choices. Credential fields, URLs and sandbox path strings are redacted. Review before external sharing.
- Existing high-cost work and frame cache needs device Instruments data. Do not infer performance from simulator timing.
- Physical external display, AirPlay, sustained processing, heat, memory and HDR remain outside simulator qualification.

See [regression ledger](REGRESSION-LEDGER-32.md), [performance and validation design](VALIDATION-ARCHITECTURE-32.md), [runtime inventory](RUNTIME-32.md), [console guide](CONSOLE-32.md), [route model](DISPLAY-ROUTING-32.md) and [device checklist](PHYSICAL-ACCEPTANCE-32.md).
