# Current project state

Branch: `development/v0.3.0` · draft PR #6 retains its existing `rewrite/from-feature-request` base · iOS 27.0 minimum.

Build 32.11 remains the last automated baseline on `bb2f18d1df3cae0a9e3beff776487a2533f64376`. Run `52072359197` passed 189 unit tests with one unavailable-model skip, all 9 UI tests, the unsigned ARM64 device build, 4/4 Release UI tests, IPA verification and artifact uploads. Independent extraction verified version/build, iOS minimum, architecture, both scenes and embedded framework hashes. The [IPA artifact](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/52072359197/artifacts/17962766046) ZIP SHA-256 is `9673f97ebda2d424d414a935a469df2cdb916ce8fa776ad947b3cf53defd053f`; the contained IPA SHA-256 is `c29ce84f98826b57da4a4e719f4287b09a1ca5267ebcafbd42add754c52886f2`. Build 32.12 is the current direct-native execution remediation candidate under [the audit](NATIVE-EXECUTION-32.md); it is not compiled or tested because this workspace has no Swift/Xcode toolchain. No Build 32 physical acceptance is recorded.

Implemented checkpoints are 32A `5c7fffd`, 32B `01e9b51`, 32C `09c2395`, 32D `265c870`/`7a1c063`/`c13881c`, 32E `5fbbe94`, 32F `6b3a4a9`, 32G `7ddaca2`, 32H `65c716b`, 32H.1 `1b6037d`, 32H.2 `f934feb`, 32H.3 `a1d7c24`, 32H.4 `88e18a9`/`e1c60dd`, 32H.5 `999a331`, 32H.6 `4d9a6a6`, and 32H.7 `bb2f18d`. The exact CI run passed and its IPA was independently extracted and checked.

Next checkpoint: run the Xcode 27.2 CI workflow against the exact Build 32.12 implementation commit, correct any compile/regression failures, and verify the unsigned ARM64 IPA before physical evaluation. Keep FFmpeg frozen, PR #6 draft, all accepted rollback records and LCUT-011 obligations.
