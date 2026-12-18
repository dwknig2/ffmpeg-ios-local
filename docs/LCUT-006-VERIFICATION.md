# LCUT-006 staged verification

Starting point 039da5039db21b82d98a03f3e170ded1db67c25a, Build 10, 110 unit tests and one UI test. Local and remote matched. Draft PR #6 remains nonmergeable against rewrite/from-feature-request at b37a8e3b9f175f780213430c7be7ff6dd5735c07. See [lineage evidence](LCUT-007-VERIFICATION.md). No base or history change.

## A — Operation inventory and migration

OperationGraph version 1 derives immutable effective steps from each frozen recipe. The existing per-media v1 persistence key and payload remain authoritative, retaining dormant settings, manual expert text, fractional override and integer FPS. Migration on read leaves original bytes untouched. Decoded graphs must match the canonical reconstruction before use. Each node references preceding inputs by index. Trim on the original microsecond clock feeds two branches.

* Video order follows Build 10. Color policy and applicable conversion precede BWDIF, stabilization, crop, rotation, mirror, deblock, denoise (spatial, nonlocal, temporal or combined), deband, deflicker, brightness/contrast/gamma/saturation, scale, sharpen, timing and encoding. Even-dimension padding/truncation and color tagging are adapter details.
* Audio copy and removal bypass effects. AAC uses noise reduction followed by loudness normalization or manual gain, channel layout and bitrate. Normalization takes precedence over saved gain. Metadata removal follows both branches before MP4 packaging.
* Expert mode is an exclusive confined output path after trim. Codec preferences, rate control, preset and threads remain frozen adapter settings. Playback speed, captions, proxy creation and display routing are outside the export graph.
