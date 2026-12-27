# Architecture Baseline 1.2 — Runtime-configurable processing

This owner amendment supersedes conflicting editor and processing decisions in [1.1](ARCHITECTURE-BASELINE-1.1.md). The Apple-native strategy, development-first availability, iOS 27.0 minimum, FFmpeg freeze, LCUT-011 obligations and media integrity requirements continue. Build 30 passed automated tests. Its physical evaluation was interrupted by unacceptable usability, fragmented controls and manual dependencies. Build 28 remains the physically accepted reference.

## Product and trust boundaries

The owner is the developer and evaluator. Deliver working experiments in the sideloaded Release app with limitations visible. Use measurements and practical device results to decide where to refine. Do not use a qualification flag to hide executable operations. Keep automatic source-compatible defaults and explicit opt-in for material changes. No public distribution, new credentials, companion target or additional entitlement is part of this baseline.

## Discover, describe and configure

The modular app has one active EditingProject. ProcessingRecipe v2 describes requested state, including typed writer controls, operation UUIDs and raw parameter keys. The Core Image registry discovers installed filters on the running OS. Other frameworks use typed adapters and bounded probes. A discovered name is never authorization to invoke an arbitrary selector. Metadata describes API ranges separately from recommended controls. Each client edits the same state. No model or network is required.

Start with Apple processing. Keep legacy selection in advanced compatibility controls. Prefer source timing and color. Resolve related settings on a disposable copy, preserve compatible overrides and present consequential changes together. Retain the last usable state and allow inspection, bypass and repair. Treat model responses, media metadata, JSON and command text as untrusted. File requests identify a method, never a filesystem destination. Bind execution to the selected original, its generation and its revision.

## Validate, execute and measure

Rebuild the graph at each trust boundary. The recipe is intent, the execution plan is a resolution and only an owned immutable job can execute. A command file enters the editor as text. A generated proposal requires application. Graph validation rejects invalid parameters and unsupported combinations. Never silently reroute, truncate content, discard effects, change output timing, precision or color, or remove audio.

The single AVPlayer remains the playback authority including external routing. Inspect still frames separately. Original preview, native composition and writer share the same filter adapter. The writer samples or synthesizes using source PTS, then processes imagery and scales. Preserve LCUT-013 ownership, bounded reader and writer resources, cancellation and retry, streaming digest, full validation and exclusive same-volume publication. A failure report is distinct from a published movie. A/B images and visual measurements are preview evidence only.

## Persist and reproduce

Persist per-media edits, explicit portable documents, versioned job requests and bounded job summaries. Keep source URLs, sandbox credentials and arbitrary commands out of external job definitions. Use Files as the user-mediated transport. Maintain local processing without cloud inference or an unauthenticated listener. Stable operation, job and request identifiers let a later storage adapter replace this transport. A future companion must independently establish shared storage authorization, ownership transfer, cancellation acknowledgments, restart reconciliation and a single publisher. Never assume additional memory or continuous background execution.

See [Build 31](BUILD-31.md) for actual capability boundaries, examples and the verification ledger. The principles above are not a claim of universal compatibility.

## Build 32 superseding amendment

[Architecture Baseline 1.2.1](ARCHITECTURE-BASELINE-1.2.1.md) now defines editor freedom, validation depth, bounded performance work, external playback recovery, manual parameter entry and complete session evidence. It supersedes conflicting portions of this 1.2 text and leaves the 1.2 product direction and shared processing model intact.
