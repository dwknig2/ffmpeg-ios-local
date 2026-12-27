# Build 32 regression ledger

| Requirement | Evidence in tree | Latest CI status |
|---|---|---|
| Incomplete or conflicting recipe remains editable; invalid export reports at execution | `RemediationTests.testUnresolvedDraftCanBeEditedAndRestored`, `testLoadedIncompatibleRecipeStaysEditable`, `EditorCapabilitiesTests` | Build 32.11 automated pass |
| Preserve original timing and avoid implicit CFR | `RemediationTests.testTenSecondCrossCodecSamples`, `RuntimeTests`, `EditorCapabilitiesTests`, `NativeOutput` source-default policy | Build 32.11 automated pass |
| Explicit unknown color intent in the long source benchmark | 12 s and 120 s VFR HEVC fixture, `.interpret709` selection in benchmark setup | Build 32.11 automated pass |
| Native quick and standard sample output, native codec validation, recheck without re-encode | cross-codec render fixture and full/limited color trial coverage | Build 32.11 automated pass |
| Native Apple render records zero FFmpeg/FFprobe calls in its own trace | `ArtifactValidationReport` criterion `Apple-native isolation`; cross-codec and color trial tests | Build 32.11 automated pass |
| Source cache reuse and different source-length workloads for the same ten-second render | `testTenSecondCrossCodecSamples` logs source length, validation depth and phase timings; asserts hit and zero source rescans | Build 32.11 automated pass |
| Never overwrite previously published output after failure or cancellation | Existing LCUT-013 storage and coordinator ownership tests | Build 32.11 automated pass |
| Mirror transition and external display reconnection keep one player | `testMirrorTransitionAndReconnect` and `PlaybackTests` | Build 32.11 automated pass (simulator) |
| Frame inspector local PTS work, cache key and bounded capacity | `FrameInspector` and frame-study tests | Build 32.11 automated pass |
| Retained console event, session ZIP manifest and sensitive field redaction | `RemediationTests.testSessionEvidenceAndDraftConsole` | Build 32.11 automated pass |
| UI access to result report and diagnostic archive | `DevelopmentTests` export accessibility flows | Build 32.11 automated pass; Release UI 4/4 |
| Command generation and FFmpeg dependency-promotion regression | `tests/check_commands.py`, `tests/test_ffmpeg_promotion.py` | Local run passed |
| VFR input `-r` confinement regression | `tests/test_vfr_input_scope.py` | Local run passed |
| Existing optical-flow fixture metric sanity | `benchmarks/check_results.py` | Local run passed; historical simulation only |

Build 32.2 run `51558696590` did not qualify. Build 32.4 run `52055842838` failed compilation. Runs `52057491878` and `52057949903` were canceled before tests. Build 32.7 run `52059582804` compiled but failed tests: 189 unit tests, one skipped, 13 failures; nine UI tests, one failure. Build 32.8 run `52063714739` compiled and passed the UI suite, but four unit tests asserted that the standard 8-bit Rec.709 validator should support distinct experimental Main10/HDR writer-trial inputs. Build 32.9 run `52066315425` passed 189 unit tests with one model skip but failed one UI test after measurement because a stale deep-link query timed out while requesting an accessibility snapshot. Build 32.10 run `52069569949` also passed 189 unit tests (one skip) but failed one UI test because the restoration screen does not provide a Done button; eight of nine UI tests passed. Build 32.11 fixed the UI navigation and passed 189 unit tests with one skip, all 9 UI tests, 4 Release UI tests, unsigned ARM64 package verification and artifact upload in run `52072359197`. The result is automated simulator evidence only.
