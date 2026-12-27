# Build 32 regression ledger

| Requirement | Evidence in tree | Latest CI status |
|---|---|---|
| Incomplete or conflicting recipe remains editable; invalid export reports at execution | `RemediationTests.testUnresolvedDraftCanBeEditedAndRestored`, `testLoadedIncompatibleRecipeStaysEditable`, `EditorCapabilitiesTests` | Build 32.8 pending |
| Preserve original timing and avoid implicit CFR | `RemediationTests.testTenSecondCrossCodecSamples`, `RuntimeTests`, `EditorCapabilitiesTests`, `NativeOutput` source-default policy | Build 32.8 pending |
| Explicit unknown color intent in the long source benchmark | 12 s and 120 s VFR HEVC fixture, `.interpret709` selection in benchmark setup | Build 32.8 pending |
| Native quick and standard sample output, native codec validation, recheck without re-encode | cross-codec render fixture and full/limited color trial coverage | Build 32.8 pending |
| Native Apple render records zero FFmpeg/FFprobe calls in its own trace | `ArtifactValidationReport` criterion `Apple-native isolation`; cross-codec and color trial tests | Build 32.8 pending |
| Source cache reuse and different source-length workloads for the same ten-second render | `testTenSecondCrossCodecSamples` logs source length, validation depth and phase timings; asserts hit and zero source rescans | Build 32.8 pending |
| Never overwrite previously published output after failure or cancellation | Existing LCUT-013 storage and coordinator ownership tests | Build 32.8 pending |
| Mirror transition and external display reconnection keep one player | `testMirrorTransitionAndReconnect` and `PlaybackTests` | Build 32.8 pending |
| Frame inspector local PTS work, cache key and bounded capacity | `FrameInspector` and frame-study tests | Build 32.8 pending |
| Retained console event, session ZIP manifest and sensitive field redaction | `RemediationTests.testSessionEvidenceAndDraftConsole` | Build 32.8 pending |
| UI access to result report and diagnostic archive | `DevelopmentTests` export accessibility flows | Build 32.8 pending |
| Command generation and FFmpeg dependency-promotion regression | `tests/check_commands.py`, `tests/test_ffmpeg_promotion.py` | Local run passed |
| VFR input `-r` confinement regression | `tests/test_vfr_input_scope.py` | Local run passed |
| Existing optical-flow fixture metric sanity | `benchmarks/check_results.py` | Local run passed; historical simulation only |

Build 32.2 run `51558696590` did not qualify. Build 32.4 run `52055842838` failed compilation. Runs `52057491878` and `52057949903` were canceled before tests. Build 32.7 run `52059582804` compiled but failed tests: 189 unit tests, one skipped, 13 failures; nine UI tests, one failure. The main causes were a legacy compatibility route for explicit unknown-color interpretation, global rather than job-scoped invocation counters, a test expecting validator support to predict writer behavior, and a race with persisted UI selection. Build 32.8 is pending and must pass the complete workflow before any gate is marked qualified.
