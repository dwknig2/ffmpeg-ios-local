# Build 31 — runtime processing

## Continuity

Started from the owner's quick looks and selective reset at d8c4c77dded8d62d14d847817c97a3fd41487d69. Build 30 implementation 78ebe4d7b88bc13efe34bec0f3176643059e07bd and record 9a3226eceeb87966560c2fd2e9e05c5624ce8847 remain in history. The [new architecture](ARCHITECTURE-BASELINE-1.2.md) supersedes the previous engine-first UX. Keep the conflicting rewrite/from-feature-request base unchanged. Build 28 remains physically accepted and Build 18 the previous rollback. Existing [reference movies](fixtures/LocalCut-30.zip) remain suitable.

## Implementation checkpoints

- `8ff268a489c902ac4f9f4e604fbcbc56551e50da` 31A extend per-media recipes with portable ordered effects and versioned writer documents
- `60ebefe0cd1a7136ebc445e0d41baf1f44c158da` 31B discover Core Image metadata and execute checked stacks in preview, Apple composition and AVC writer
- `4ad046b06c3c6ac202d31da675ee9bf04ac8e893` 31C edit ordered runtime effects with metadata controls and original comparison
- `1cfa3007e975009a6561893ffd4afb003ef2668e` 31D share typed console edits, preset review, capability responses and Files recipes
- `6e09750ecf1bf51067fa38da03db00694aec565c` 31E default to Apple, resolve native writer dependencies and collect consequential changes for review
- `cc28b71382011a0d2c44683ab1fbd9c497fd280e` 31F add native Lanczos output sizing, keyframe requests, quick filters and combined restoration
- `a8286c1e0558e06d49360ed5207d8d7c63ee0ef5` 31G.1 isolate early development candidate 31.1 and test dependency review, cancellation and retry
- `79143c3fd1f5454f59b735a66fa28d2bc582977a` 31G.2 add origin tracking, bounded undo and redo, bypass, favorites and typed affine and generator adapters
- `2a0a8d657ef97636396cfc2f6c698e83eb7ea9c5` 31G.3 add structured jobs, script transactions, VT probes and synchronized frame analysis
