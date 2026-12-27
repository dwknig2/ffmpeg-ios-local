# Current project state

Branch: `development/v0.3.0` · draft PR #6 retains its existing `rewrite/from-feature-request` base · iOS 27.0 minimum.

Build 31.7 remains the previous automated baseline, documented in [Build 31](BUILD-31.md). Build 28 remains the latest physically accepted reference and Build 18 the previous development rollback. Build 32.5 is the current candidate. Build 32.4 source `65c716beb765e5375ad9079bf3f3cd4fb223e6a6` failed compile in run `52055842838` on a nonexistent `CropMode.fill` test reference, before automated suites ran. The next candidate corrects it. No Build 32 automated or physical acceptance is recorded.

Implemented checkpoints are 32A `5c7fffd`, 32B `01e9b51`, 32C `09c2395`, 32D `265c870`/`7a1c063`/`c13881c`, 32E `5fbbe94`, 32F `6b3a4a9`, 32G `7ddaca2`, 32H `65c716b`, and the current 32H.1 worktree. The early Build 32.2 run `51558696590` failed with eight unit assertions and two UI assertions. Run `52055842838` failed to compile 32.4 before test execution due to a nonexistent crop enum case. Correct the test reference to `.landscape`, run all checks on the next pushed candidate, and report only exact results.

Next checkpoint: commit and push Build 32.5, qualify all automated gates, independently inspect and hash the test archive and unsigned IPA, run the package verifier, update Build 32/HANDOFF/PR #6 with actual evidence, and preserve device follow-up for the owner. Keep FFmpeg frozen, PR #6 draft, all accepted rollback records and LCUT-011 obligations.
