# Current project state

Branch: `development/v0.3.0` · draft PR #6 retains its existing `rewrite/from-feature-request` base · iOS 27.0 minimum.

Build 31.7 remains the previous automated baseline, documented in [Build 31](BUILD-31.md). Build 28 remains the latest physically accepted reference and Build 18 the previous development rollback. Build 32.10 is the current candidate. Build 32.4 failed compilation in run `52055842838`; the 32.5 and 32.6 workflows were canceled before tests. Build 32.7 run `52059582804` had 189 unit cases (one skipped, 13 failures) and nine UI cases (one failure). Build 32.8 run `52063714739` passed the device build and nine UI tests but four unit assertions failed. Build 32.9 run `52066315425` passed 189 unit cases (one model skip) and eight of nine UI cases; the local-measurement UI test timed out querying a nested link after navigation. Release UI/package steps were not reached. Causes and next correction are recorded in [Build 32](BUILD-32.md). No Build 32 automated or physical acceptance is recorded.

Implemented checkpoints are 32A `5c7fffd`, 32B `01e9b51`, 32C `09c2395`, 32D `265c870`/`7a1c063`/`c13881c`, 32E `5fbbe94`, 32F `6b3a4a9`, 32G `7ddaca2`, 32H `65c716b`, 32H.1 `1b6037d`, 32H.2 `f934feb`, 32H.3 `a1d7c24`, 32H.4 `88e18a9`/`e1c60dd`, 32H.5 `999a331`, and current 32H.6 work. Next: qualify Build 32.10, then inspect test archive and IPA only if packaging completes successfully.

Next checkpoint: commit and push Build 32.10, qualify all automated gates, independently inspect and hash the test archive and unsigned IPA, run the package verifier, update Build 32/HANDOFF/PR #6 with actual evidence, and preserve device follow-up for the owner. Keep FFmpeg frozen, PR #6 draft, all accepted rollback records and LCUT-011 obligations.
