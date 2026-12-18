# LCUT-006 staged verification

Starting point 039da5039db21b82d98a03f3e170ded1db67c25a, Build 10, 110 unit tests and one UI test. Local and remote matched. Draft PR #6 remains nonmergeable against rewrite/from-feature-request at b37a8e3b9f175f780213430c7be7ff6dd5735c07. See [lineage evidence](LCUT-007-VERIFICATION.md). No base or history change.

## A — Operation inventory and migration

OperationGraph version 1 derives immutable effective steps from each frozen recipe. The existing per-media v1 persistence key and payload remain authoritative, retaining dormant settings, manual expert text, fractional override and integer FPS. Migration on read leaves original bytes untouched. Decoded graphs must match the canonical reconstruction before use. Each node references preceding inputs by index. Trim on the original microsecond clock feeds two branches.

* Video order follows Build 10. Color policy and applicable conversion precede BWDIF, stabilization, crop, rotation, mirror, deblock, denoise (spatial, nonlocal, temporal or combined), deband, deflicker, brightness/contrast/gamma/saturation, scale, sharpen, timing and encoding. Even-dimension padding/truncation and color tagging are adapter details.
* Audio copy and removal bypass effects. AAC uses noise reduction followed by loudness normalization or manual gain, channel layout and bitrate. Normalization takes precedence over saved gain. Metadata removal follows both branches before MP4 packaging.
* Expert mode is an exclusive confined output path after trim. Codec preferences, rate control, preset and threads remain frozen adapter settings. Playback speed, captions, proxy creation and display routing are outside the export graph.

Build 11 qualified at 2db8dbf070e28e03374981e27325efe94b91ca75 in [run 50366370137](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/50366370137). 113 unit tests and one UI test passed. Artifact 17258891987, tests 17259365047. ZIP SHA-256 e96cedbd4bb70819fada3a9cc26961a55b2c18769bce65c606120261b39bbe7e. IPA SHA-256 de6d4b280d1a4aa84fe6c7c58137ff3c1453a2d20b673174ff85a201d4dd60f0. Independent verification passed ARM64, version, both scenes, notices and eight framework hashes.

## B — Planner

The selected engine is binding. The deterministic planner validates the graph and original identity, requires decoded whole-stream timing, then resolves adapters, color, rational timing and the staged command. Native preset compatibility is checked at execution. The resource record describes single-flight native sessions, explicit threads, temporal window, LUT and temporary timestamp storage. Explicit standard resize is capped at the editor maximum of 3840 pixels and explicit worker requests at 16. Automatic native scheduling remains engine-managed. No total RAM or thermal guarantee is inferred. Expert commands retain their separate confinement and resource semantics.
