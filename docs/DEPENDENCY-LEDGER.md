# Local Cut native dependency ledger

## Phase 3

Builds 24–27 keep the existing bundled archive and use system AVFoundation, Core Media, Core Video and VideoToolbox for native trials. Synthetic test movies belong only to the test bundle. No new FFmpeg path or pin. [LCUT-011 section comparison](LCUT-011-SECTIONS.json) records unresolved differences in six of sixteen device and simulator binaries. The [source and licensing checklist](LCUT-011.md) remains open.

## Scope and evidence, 2026-12-12

The [partial CycloneDX inventory](FFMPEG-SOURCES.cdx.json) covers the native FFmpeg build inputs and eight embedded device framework executables. The component versions for the frameworks come from each framework's Info.plist. The FFmpegKitNext wrapper and upstream FFmpeg have independent versions. The archive pin in ios/fetch_ffmpeg.py matches the digest recorded in ios/LocalCut/Notices/FFmpeg-PROVENANCE.txt. Both builds passed the archive check during CI.

| Evidence | Accepted release | Initial development build |
| --- | --- | --- |
| Source | 4fe8a4d | 4710e1f |
| Actions run | [48961945839](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/48961945839) | [49032399148](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/49032399148) |
| Actions artifact | 16611802671 | 16641148867 |
| IPA SHA-256 | e83c1dd8324a72cc9f07d610418e54307995a33e580bf117b1b092789a87c814 | 374ccf8b08f29e634fedc0a0deebd2124c4d6d876bb75ce3c320221e965aaad2 |
| Bundle version | 0.2.1 (4) | 0.2.1 (4) |

Each Actions ZIP digest was checked before reading its IPA. All eight device framework executables compared equal across these two IPAs. The embedded libavutil configuration lists GPL, version3, libx264, libx265, zlib, AudioToolbox, VideoToolbox and AVFoundation. The IPAs include the FFmpeg provenance file, FFmpegKitNext GPL-3.0 notice and x264/x265 GPL-2.0 notices. Matching framework executables do not establish identical app behavior or complete source coverage. Only the accepted IPA has the owner's reported 49/49 device result.

## Reproduction inputs

The [qualification run](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/46880455463) used [this workflow](https://github.com/dwknig2/ffmpeg-ios-local/blob/ca577e80bbcf957fe912c3e83151ca6b6ce92353/.github/workflows/ios-ipa.yml). Its qualification job matches the one at 4710e1f. The workflow changes FFmpeg from n9.0.2 to n9.1, omits the obsolete OpenGL configure switch and removes references to two obsolete headers in the wrapper. The [pinned source script](https://github.com/arthenica/ffmpeg-kit-next/blob/9f04bf1e3c97def70b98e198cb80a57b43ef5b45/scripts/source.sh) specifies the x264 commit and x265 tag. The inventory records the FFmpeg and x265 tag resolutions observed on 2026-12-12. Historical build logs or archived source snapshots are still needed to verify the exact commits fetched at build time.

## Open release checks for LCUT-011

- Reconcile linked and statically included dependencies, system libraries and retained notices. The inventory excludes the simulator executables, build tools and web editor.
- Recover and archive the exact source trees, patches, toolchain identifiers, build options and installation instructions. Verify a clean rebuild and review distribution terms and corresponding source availability before another release. The inventory is incomplete.
- Separate the publishing job from PR validation. The build workflow currently declares contents write at workflow scope. Review permissions and action pins separately before changing the publication path.
- Restrict expert arguments through a tested option and operand policy before treating custom FFmpeg output as confined to a single destination.

## LCUT-013 build 7

Artifact hashing uses Apple's system CryptoKit SHA-256 with 1 MiB reads; no third-party production dependency was added. Atomic publication uses Darwin's exclusive rename on the existing export filesystem. Native FFmpeg pins, framework inventory and signing behavior are unchanged. The package verifier now compares all eight embedded device executable SHA-256 values to this inventory and verifies ARM64, version/build and both scene registrations.

The custom argument path now rejects additional output operands, file-writing options/scripts, secondary inputs and filters outside an explicit linear subset. This establishes the staged destination boundary for this increment; broader LCUT-011 source/license/security qualification remains open. Final run/artifact/digest evidence is recorded in [LCUT-013 verification](LCUT-013-VERIFICATION.md).

Qualified build 7: implementation/verification commit `7d32591b995be2b71b452861c8f998ef2552d26f`, run `49518023592`, unsigned IPA artifact `16868057872`, test results `16868457914`. Independent ZIP SHA-256 `aaa696e0223ac4654020226edca398636c1b4fadc51e5586b6a53b683262b0a2`; IPA SHA-256 `0e4f3743363236bee54bd8f674642fd0a82d8a4d163b6d2799c9b7902ffa24d1`. All eight embedded executable hashes match the inventory. The package identifies as 0.3.0 (7) and registers both scenes. No v0.3.0 physical-device acceptance is claimed.

## LCUT-007 dependency capability discovery (2026-12-17)

Build 8 retains the exact Build 7 package and framework hashes. Run `49965874863` at `3b2636e5d5528680d0366b05df6ebfb3c5385cef` demonstrates that the pinned software x265 does not support `yuv420p10le`: FFmpeg substituted `yuv420p`; the Main10 decoded-sample/depth/transfer tests failed. HEVC availability never establishes 10-bit/HDR capability. The requested 10-bit output now prohibits implicit pixel-format fallback.

The static x265 multilib package passed candidate run 50314594373 and standard run 50320143611. The archive SHA-256 is de8860881a6c8477b284e00b1434ba50b02e4e18d3866fef6b45fb1d50547b33. The updated CycloneDX inventory covers the eight device binaries independently matched against the archive and both Build 9 IPAs. For Build 7 and 8 use the inventory at 7d18afc. See [qualification history](LCUT-007-VERIFICATION.md). Source licensing and physical device qualification remain separate.

## LCUT-006 Builds 11–13

No dependency, framework pin or signing changes. Independent package checks matched all eight device executables against the Build 10 inventory at each [automated gate](LCUT-006-VERIFICATION.md). Metal, MPS and Core ML are reserved planner targets only. LCUT-011 licensing, exact source capture, corresponding-source delivery and rebuild verification remain open.

## Build 14 remediation dependency

Qualification source 4741305908d9933337276a60b57ee1afb9caa539 adds ios/enable_probe_cancellation.py to the existing FFmpegKitNext source workflow. The packet and decoder loops check the session flag and the input context carries the same session ID for interrupt callbacks. Keep this patch with the x265 multilib and compatibility patches in the LCUT-011 corresponding-source set. No signing or licensing change.

[Run 50422803077](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50422803077) passed the 118 unit and one UI baseline, unsigned build and package steps. Test results 17283716671. Candidate artifact 17284265423 has ZIP SHA-256 ded3c9472ca73cd93e46c3c4f2976b74654990937a75a6a32c5a4df034ed5061 and dependency archive SHA-256 bec7735684c0ca2a0b145b9808f86ecd6e3fb239ca5e8c71f5f98706838827a7. The qualification-only Build 13 IPA SHA-256 is a4fc7e0838c486d5d46470d0e8fc62741eb41488fa46c217cb29cd4b401cddc0. Independent verification matched both scenes, ARM64, notices and all eight device binaries byte for byte to the package before promotion. CycloneDX v3 records these binaries. Use the inventory at a683089221522edb1c69170d6b36fc00c5ee239e for the previously issued Build 13.

## Build 18 — LCUT-006D

[Run 50550932489](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50550932489) retained the existing promoted dependency. Independent inspection of artifact 17335791167 matched all eight framework binaries to the CycloneDX v3 SHA-256 inventory and verified the bundled notices. See [Build 18 package evidence](LCUT-006D-VERIFICATION.md). LCUT-011 licensing and corresponding-source obligations remain open.

## LCUT-011 independent follow-up

The [source capture, clean rebuild and distribution assessment](LCUT-011.md) and [both-slice inventory](LCUT-011-INVENTORY.json) supersede the earlier workflow permission and native inventory notes. Action pins, isolated publication permissions, actual checkout verification and archive capture are implemented. The historical binary correspondence and licensing gates remain open. The application still uses the package with SHA-256 bec7735684c0ca2a0b145b9808f86ecd6e3fb239ca5e8c71f5f98706838827a7.

## Build 22 · native inspection

[Qualification record](NATIVE-INSPECTION.md) confirms first-party inspection with AVFoundation, Core Media and Core Video. No new dependency or promotion. The downloaded ARM64 IPA retains all eight previously inventoried executables with matching hashes. Final integrity checks and compatibility features still require the package. Preserve all notices and [LCUT-011](LCUT-011.md) obligations.

## Build 23 · native validation

[Phase 2 evidence](NATIVE-VALIDATION.md) records a qualified simulator path with no legacy calls from selection to publication. The unsigned IPA still embeds the same eight pinned framework executables. Independent package verification matched every hash. Existing compatibility functions, associated notices and LCUT-011 remain in force. No dependency or signing change.
