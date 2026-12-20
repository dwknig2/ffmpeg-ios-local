# LCUT-011 · Native source and build evidence

The qualification workflow checks the four Git HEADs of the actual native build against the reviewed pins. It exports source tar files, tracked changes, application code and notices, patch utilities, workflow and SHA-256 manifest. Keep the separate toolchain and provenance files with this bundle. A CI artifact has limited retention. Before distribution, retain the matching kit alongside each exact binary in durable storage and arrange equivalent source access for recipients.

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
