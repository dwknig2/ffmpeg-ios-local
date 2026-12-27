# Current project state

Branch: `development/v0.3.0` · draft PR #6 retains its existing `rewrite/from-feature-request` base · iOS 27.0 minimum.

Build 31.7 remains the previous automated baseline, documented in [Build 31](BUILD-31.md). Build 28 remains the latest physically accepted reference and Build 18 the previous development rollback. Build 32.7 is the current candidate. Build 32.4 failed compilation in run `52055842838` on nonexistent `CropMode.fill`. The 32.5 and 32.6 workflows were canceled before tests: first to correct a proposed-profile assertion, then to preserve an explicit frame-rate choice through Reset. Build 32.7 includes both corrections. No Build 32 automated or physical acceptance is recorded.

Implemented checkpoints are 32A `5c7fffd`, 32B `01e9b51`, 32C `09c2395`, 32D `265c870`/`7a1c063`/`c13881c`, 32E `5fbbe94`, 32F `6b3a4a9`, 32G `7ddaca2`, 32H `65c716b`, 32H.1 `1b6037d`, 32H.2 `f934feb`, and current 32H.3 work. Run `52055842838` failed to compile 32.4 before test execution due to a nonexistent crop enum case. Runs `52057491878` and `52057949903` were canceled before tests after review found two test/configuration mismatches. Qualify the corrected 32.7 candidate and report only exact results.

Next checkpoint: commit and push Build 32.7, qualify all automated gates, independently inspect and hash the test archive and unsigned IPA, run the package verifier, update Build 32/HANDOFF/PR #6 with actual evidence, and preserve device follow-up for the owner. Keep FFmpeg frozen, PR #6 draft, all accepted rollback records and LCUT-011 obligations.
