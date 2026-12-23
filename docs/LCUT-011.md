# LCUT-011 · Native source and build evidence

The qualification workflow checks the four Git HEADs of the actual native build against the reviewed pins. It exports source tar files, tracked changes, application code and notices, patch utilities, workflow and SHA-256 manifest. Keep the separate toolchain and provenance files with this bundle. A CI artifact has limited retention. Before distribution, retain the matching kit alongside each exact binary in durable storage and arrange equivalent source access for recipients.

## Build 31 continuity

No dependency or feature expansion in FFmpeg. The installed archive inventory, native section comparison and literal comparison against the retained run 50613987173 candidate again reproduced the three records byte for byte. Prior differences remain unresolved. Preserve the corresponding source evidence and obligations below.

## Build 30 continuity

The application now targets iOS 27.0 with Xcode 27.2. The historical rebuild instructions describe the earlier dependency evidence. No new FFmpeg feature, source pin or framework was added for motion or intelligence. Re-running native_inventory.py against the installed archive and compare_native_sections.py and compare_native_literals.py against the retained run 50613987173 candidate reproduced the three checked-in JSON records byte for byte. This preserves the unresolved binary differences. Matching the promoted framework hashes inside an app verifies packaging only. Retain the source kit, notices and corresponding-source, license and installation obligations.

## Rebuilding

Use an Apple Silicon Mac with Xcode 26.6, its iOS SDK, command line tools, Nix and XcodeGen. Refer to toolchain.txt from the same run for versions. Inspect manifest.json and verify the SHA-256 of each file before use. Extract each tar into an empty workspace. LocalCut.tar contains the iOS project sources. The four upstream archives each contain a named top-level directory. The wrapper includes its locked Nix dependencies.

Follow the qualify-ffmpeg job in ios-ipa.yml at the recorded app commit. Check out the listed wrapper revision in build/ffmpeg-kit-next. Either apply ffmpeg-kit-next.patch to its clean tree or repeat the compatibility edits and the two Python patch steps in the workflow once. Use the workflow steps for a clean rebuild. Inspect the other diffs as records of build-time edits which the wrapper performs itself. The build fetches FFmpeg n9.1, x264 b35605a and x265 4.2. Check actual commits against the manifest. For local mirrors use the supplied tree contents and preserve tag and Git checkout behavior required by the build scripts. The upstream tags alone do not prove historical build identity.

Run the exact nix-ios.sh invocation in ios-ipa.yml. Copy the eight generated XCFrameworks to ios/Vendor/Frameworks as in the verification step. Run xcodegen generate inside ios, then the simulator test, unsigned device build and packaging steps in the workflow. Install only with your own authorized signing and provisioning. No Apple SDK or signing material is part of this source kit.

## Distribution checks

The wrapper and FFmpeg build use GPL options. The static x264 and x265 libraries are part of libavcodec. Review the actual license texts and applicable terms, including version compatibility, patent obligations, application source rights, installation information and distribution channel restrictions with the rights holder before release. Preserve notices. The presence of unrelated legacy license files does not establish linkage. Nothing in this kit grants additional rights to application or third-party code.

## Installed package audit

Run `python3 tools/native_inventory.py ios/Dependencies/*.tar.gz` to reproduce [the native inventory](LCUT-011-INVENTORY.json). The promoted archive contains 16 ARM64 framework binaries across device and simulator and 20 framework license files. All observed dynamic dependencies resolve to system paths or the seven bundled libav frameworks. Embedded configuration strings enable GPL, version3, x264, x265, zlib, AudioToolbox, AVFoundation and VideoToolbox. These are build capabilities. This audit cannot prove absence of statically linked code from load commands alone.

Both reviewed encoder sources (x264/encoder/encoder.c and x265/source/encoder/encoder.cpp) carry GPL version 2 or later headers. The retained GPL 2 texts alone do not describe the full combined build. The application repository lacks a top-level license grant. The maintainer must decide application licensing and approve a distribution mechanism. Neither the CI upload nor this engineering review establishes legal clearance.

CI now defaults to contents read. Only the existing main-branch publication path has write permission in a separate dependent job. It downloads the packaged IPA without checking out repository code. Action references are pinned to full revisions. No publication is enabled for development, PRs or dependency qualification. The restricted FFmpeg argument grammar and its negative regression cases remain in force.

## Rebuild evidence

The independent macOS job at 31e2fdc0e9b1fbb9e05b3949c1d27bd67a372c68 rebuilt the native dependency with Xcode 26.6 (17F113), iOS SDK 26.5, Apple clang 21.0.0 and Nix 2.35.6. [Captured inputs 17361374039](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50613987173/artifacts/17361374039) have ZIP SHA-256 cf97b3820f0a44c725ccebe887781884eed31fee10713d7e4cefbc2a712f48ee and inner archive SHA-256 86dc23906256338819b59e0c1ecbc88a2709c71c9cf548129f5059dd183881c4. Download verification matched all 16 manifest entries. All four captured patches passed git apply --check against the corresponding extracted source. This records the new build's inputs. Historical Build 18 dependency logs do not prove every original checkout. The checked-in dependency remains unchanged.

[Clean qualification 50613987173](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50613987173) passed 141 unit and 4 UI tests, unsigned ARM64 build and packaging on the earlier Build 20 source. Candidate 17362461190, results 17362391615. ZIP SHA-256 bf9159fbc232ff5e457694bd07f46110f363fe022080ef8d0220b547acef0dcc. Candidate dependency SHA-256 3df3b2ebc902b71378a2e20db252acea2709f418c814b8159b787332002585b9. Candidate IPA SHA-256 f5e1d7f711b51070a790704ddcafd61dc71a3b26e22a4fb11096d0b2aa4d5507. Use the standard app run for the Photos retest.

Independent inspection verified both scenes, CRC, ARM64 and all eight candidate device binaries against the rebuilt package. Rebuilding reproduced the enabled feature flags, dynamic dependency sets and all 20 license digests. None of the 16 binaries were byte-identical to the installed package. libavcodec embeds FFMPEG_KIT_BUILD_DATE=20261220 versus 20261219 in the installed dependency. This accounts for at least one difference. Further binary variation remains unexplained. No candidate promotion or release. Keep the historical correspondence and distribution checks open.

## Phase 3 evidence · file-backed Mach-O sections

[Section audit](LCUT-011-SECTIONS.json) compares the installed archive with the unmodified rebuilt candidate from artifact 17362461190. Reproduce using `python3 tools/compare_native_sections.py ios/Dependencies/*.tar.gz /path/to/rebuilt.tar.gz`. The tool reads each single ARM64 slice in memory without modifying either archive. A self-comparison of the installed archive found zero differing sections across 16 executables.

All 16 corresponding C-string sections match after substituting the installed build date 20261219 with 20261220 in memory. Ten of 16 code sections match byte for byte. The remaining six have equal lengths but 251 differing code bytes in total.

| Framework | Device differing code bytes | Simulator differing code bytes |
| --- | ---: | ---: |
| ffmpegkit | 1 | 1 |
| libavcodec | 22 | 20 |
| libavutil | 92 | 115 |

No other file-backed sections differed in this comparison. This excludes Mach-O headers, load commands, signing data and unsectioned content. Byte counts do not establish equivalence, and the code differences remain unattributed. The historical source correspondence, application rights, installation information and durable distribution questions remain open. No candidate promotion or change to the installed dependency.

## Build 29 · Follow-up on the six differing code sections

Reproduce [the literal comparison](LCUT-011-LITERALS.json) with `python3 tools/compare_native_literals.py ios/Dependencies/*.tar.gz /path/to/rebuilt.tar.gz`. Both input archives must match the prior section audit hashes. This separate read-only check accounts for each differing 32-bit word in the six ARM64 code sections.

- The two wrapper slices differ at byte offset 25036. The MOVZ/MOVK pair materializes 20261219 in the installed wrapper and 20261220 in the rebuild, consistent with the C-string date difference.
- Each libavcodec slice has four changed PC-relative 32-bit load encodings. Each points to the same value in its respective binary. The four remaining changed words are a permutation of the referenced constants.
- libavutil has 38 such loads and 18 reordered words on device, and 42 loads and 20 reordered words on simulator. Each changed load also references equal values in both binaries.

This explains the observed byte patterns for this pair only. Matching individual referenced values does not prove control-flow equivalence, exact historical source, binary identity or legal sufficiency. No framework or pin changed. Keep source retention, installation, licensing, patent and any future distribution review open. The private sideloading objective does not erase historical obligations.
