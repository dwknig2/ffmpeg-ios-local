# Build 32 regression ledger

| Requirement | Evidence in tree | Latest CI status |
|---|---|---|
| Incomplete or conflicting recipe remains editable; invalid export reports at execution | `RemediationTests.testUnresolvedDraftCanBeEditedAndRestored`, `testLoadedIncompatibleRecipeStaysEditable`, `EditorCapabilitiesTests` | Build 32.6 pending |
| Preserve original timing and avoid implicit CFR | `RemediationTests.testTenSecondCrossCodecSamples`, `RuntimeTests`, `EditorCapabilitiesTests`, `NativeOutput` source-default policy | Build 32.6 pending |
| Explicit unknown color intent in the long source benchmark | 12 s and 120 s VFR HEVC fixture, `.interpret709` selection in benchmark setup | Build 32.6 pending |
| Native quick and standard sample output, native codec validation, recheck without re-encode | cross-codec render fixture and full/limited color trial coverage | Build 32.6 pending |
| Source cache reuse and different source-length workloads for the same ten-second render | `testTenSecondCrossCodecSamples` logs source length, validation depth and phase timings; asserts hit and zero source rescans | Build 32.6 pending |
| Never overwrite previously published output after failure or cancellation | Existing LCUT-013 storage and coordinator ownership tests | Build 32.6 pending |
| Mirror transition and external display reconnection keep one player | `testMirrorTransitionAndReconnect` and `PlaybackTests` | Build 32.6 pending |
| Frame inspector local PTS work, cache key and bounded capacity | `FrameInspector` and frame-study tests | Build 32.6 pending |
| Retained console event, session ZIP manifest and sensitive field redaction | `RemediationTests.testSessionEvidenceAndDraftConsole` | Build 32.6 pending |
| UI access to result report and diagnostic archive | `DevelopmentTests` export accessibility flows | Build 32.6 pending |
| Command generation and FFmpeg dependency-promotion regression | `tests/check_commands.py`, `tests/test_ffmpeg_promotion.py` | Local run passed |
| VFR input `-r` confinement regression | `tests/test_vfr_input_scope.py` | Local run passed |
| Existing optical-flow fixture metric sanity | `benchmarks/check_results.py` | Local run passed; historical simulation only |

Build 32.2 CI run `51558696590` did not qualify. It ran 186 unit cases with eight failed assertions and nine UI cases with two failed assertions. Run `52055842838` failed compilation before tests because the draft-edit regression referenced nonexistent `CropMode.fill`. Build 32.5 uses `.landscape`. Update counts and table cells from the successful candidate only.
