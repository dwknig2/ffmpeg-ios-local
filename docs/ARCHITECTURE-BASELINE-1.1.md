# Local Cut — Architecture Baseline 1.1

Approved by the project owner on 2026-12-12 via the instruction to implement the recommendations following LCUT-AR-002. Iteration: v0.3.0 — Media Engine Foundation.

## Configuration authority

- Repository: dwknig2/ffmpeg-ios-local
- Accepted implementation: 4fe8a4d8c2741eed9c11eb4c16fc6044aa8cab35
- Release tag v0.2.1: 98bcd7496efa7ec37338ab34ad157079ed9f00b1 (annotated tag a582c7ed0f5faabec438c0e8c517bfa0b44005b8)
- Accepted unsigned IPA SHA-256: e83c1dd8324a72cc9f07d610418e54307995a33e580bf117b1b092789a87c814
- Iteration parent: work at 08a1463a986676dcdb4804cac47009e152f5f2b5 (one documentation commit ahead of tag).
- main at 18f432582c23d75dd676522e668ce21a028dedb0 is divergent; do not use as application baseline or automatically reconcile.
- Development branch: development/v0.3.0. No tag movement, release replacement, signing, force push or main/work merge is authorized by implementation alone.

## Adopted decisions

Preserve existing native AVKit playback, shared AVPlayer, AirPlay, PiP, independent canvas, focused SwiftUI stores, captions, existing recipe persistence and both Apple/FFmpeg backends. Keep iOS 17 floor with capability gates. Originals immutable. Use an incremental backend-independent operation model, not a rewrite. Selection is generation-bearing, latest-wins; commit dependent state synchronously only for current selection. Proxy identity and metadata are independent of originals. FFmpeg job ownership is explicit with app-wide serialization until concurrency is qualified. RenderJob v1 wraps existing immutable recipe and source identity before introducing descriptors and processing graph. Media descriptors represent unknown/inferred/observed values; timing uses rational rates, explicit cadence and separate repair/CFR/interpolation operations. Color policy explicit, no silent HDR conversion. Validate output before publication. Foundation Models remains a constrained intent plane; Metal/MPS/Core ML production integration requires device benchmarks and correctness qualification. Independent non-production prototypes allowed after baseline measurements. SBOM and corresponding-source/license obligations are immediate parallel work, not assumed complete.

Lifecycle governance: ISO/IEC/IEEE 12207, Agile/DevSecOps, Scrumban, risk-driven Spiral principles, NIST SSDF, V-model traceability proportionate to project size.

## Iteration backlog and gates

| ID | Work | Gate / state at this commit |
| --- | --- | --- |
| LCUT-012 | Repository authority | Remote lineage verified; isolated development branch active; default-branch reconciliation remains separate |
| LCUT-001 | Media session | Generation-bearing selection, synchronous begin/commit, stale completion rejection; initial tests passed at 4710e1f, three-clip integration coverage added |
| LCUT-002 | Source/proxy lifecycle | Separate proxy descriptor, stale/failed file cleanup, no new proxy catalog overwrite; startup cleanup, legacy verification on native probe and original duration diagnostics added. Exact timeline mapping remains open |
| LCUT-003 | Execution ownership | App-wide single-flight FFmpeg queue and job-scoped cancellation/callback filtering implemented; controlled cancellation and retry tests added. [Build 14](BUILD-14-REMEDIATION.md) adds bounded log delivery, cancellable native probes and termination-based slot release. Device stress tests remain open |
| LCUT-004 | RenderJob v1 | Both engines use a frozen source, selection, file revision, recipe, backend and destination. Typed color and timing policies follow descriptor work |
| LCUT-005 | Media descriptors | Original FFprobe stream descriptors, bounded PTS sampling and per-field evidence implemented. Full timeline mapping and frame-level metadata remain open |
| LCUT-013 | Artifact validation | Implemented; automated gate passed at 7d32591 in run 49518023592 (86 unit + 1 UI); [evidence and limits](LCUT-013-VERIFICATION.md). HDR/color preservation remains LCUT-007 |
| LCUT-007 | HDR/rational timing | A/B/C automated gates passed, Builds 8–10. Final suite 110 unit + 1 UI. [Evidence](LCUT-007-VERIFICATION.md) |
| LCUT-006 | Typed operations/planner | Builds 11–13 passed sequential automated gates. [Evidence and limits](LCUT-006-VERIFICATION.md) |
| LCUT-008 | Performance and interpolation | [008A and 008B](LCUT-008.md) automated studies complete. 008C withheld pending camera and device qualification |
| LCUT-009 | Metal qualification | Unqualified and inactive |
| LCUT-010 | MPS/Core ML restoration | Unqualified and inactive |
| LCUT-011 | Dependency/security/license governance | [Source capture and isolated CI permissions](LCUT-011.md) implemented. Distribution approval and historical source correspondence remain open |

## Verification

The [Build 18 device retest](DEVICE-VALIDATION.md) passed all 13 owner checks at the e74ccec documentation checkpoint. The remediation gate is closed. Build 18 remains the development rollback candidate. Existing 49/49 device acceptance applies only to v0.2.1 build 4. Verify new source against simulator suite, unsigned build and package checks before device testing; preserve exact commit and IPA digest. Test A→B→A, stale proxy success/failure and original metadata, caption generation invalidation, FFmpeg queued/running cancellation, callback ownership, retry and no leaks. A proxy duration remains a playback approximation until source timing mapping is implemented. Reconcile release documentation without changing the release tag. No release until the applicable gates pass and licensing obligations are resolved.

## LCUT-013 build 7 implementation (automated gate passed)

`RenderArtifact`, `ArtifactValidating`/`ArtifactValidator`, `ArtifactValidationReport` and `ArtifactValidationError` define shared output validation. Exports are directories containing the original intended MP4 filename and a JSON provenance record; staging and publication use the same parent filesystem. `renamex_np(RENAME_EXCL)` is the publication commit point. The final filesystem revision checks and rename remain synchronous on the main actor to prevent selection/cancellation interleaving; inspection, decode, hashing and provenance serialization run asynchronously or on a utility executor.

Required metadata must pass; unavailable optional fields remain indeterminate. Standard trim tolerance is two reported frame periods or 150 ms, capped at 500 ms, allowing frame rounding/AAC padding. Custom output does not inherit standard codec, trim, layout or audio assumptions; nonempty readable video and positive duration remain universal editor requirements. Complete decode establishes absence of reported decode errors, not visual fidelity. Container A/V bounds do not establish perceptual synchronization. Profile is recorded but not requested by current recipes; depth/color remain descriptive, not HDR preservation guarantees. Rational timing/color policy stays in LCUT-007.

Artifact staging also rejects extra custom output operands and file-writing options/scripts. Custom arguments now support an explicit single-output option list and linear filter subset; unsupported options fail before FFmpeg execution. This is destination confinement for LCUT-013, not complete LCUT-011 dependency/security qualification.

Qualified implementation/verification commit: `7d32591b995be2b71b452861c8f998ef2552d26f`. Run `49518023592` and independent IPA inspection passed; see [verification record](LCUT-013-VERIFICATION.md) for artifact IDs, hashes and the LCUT-007 checkpoint. Historical device acceptance remains attributed only to v0.2.1 build 4.

## LCUT-007 staged contracts (automated gates passed)

`MediaRatio` now canonicalizes exact rates and provides overflow-checked arithmetic and signed clock-bearing timestamps. `CadenceEvidence` separates packet samples from complete decoded-frame observations; it retains counters/extrema in bounded memory. Immutable recipes capture trim times once at microsecond precision, while UI presentation remains seconds. Proxy time is explicitly approximate/unmapped. Repair, CFR conversion, speed change and interpolation remain distinct policies; A exposes preserve/CFR and does not claim the other operations are implemented.

Typed MediaColor, OutputColorPolicy and ColorExecution separate observed, inferred and unknown fields. The qualified multilib encoder supports 8-bit and 10-bit operation. Matching static HDR output requires a compatible software Main10 path. Explicit PQ mapping transforms pixels before applying SDR tags. Native composition is limited to supported SDR. VideoToolbox requires local sample evidence for each codec.

The coordinator freezes the request before suspension and resolves RenderPolicy on the same job identity before encoding. Original and output scans compare decoded positions using bounded memory and job-owned disk evidence. Required timing, offset, color and depth criteria join the existing LCUT-013 validation report before full decode, digest, provenance and atomic publication. See [the verification matrix](LCUT-007-VERIFICATION.md) for limits, exact identities and measured costs.

## LCUT-006 implementation

The per-media recipe remains the editable source of truth. OperationGraph v1 derives immutable effective operations with ordered video and audio dependencies. ExecutionPlan checks graph identity, capability evidence and resource constraints before encoding. The resolved RenderJob records the plan through RenderPolicy. Preview projects image controls from the graph. The existing Apple composition and confined FFmpeg executors retain the LCUT-013 publication boundary and LCUT-007 timing and color criteria. A failed resolution cannot silently choose another engine. Future accelerated targets remain disabled.

## LCUT-006D — editor preflight in Build 18

The primary workspace owns engine selection. EditingProject saves an active profile and an optional inactive one per recording. Trim and crop remain shared. A RenderJob captures only the active recipe. Switching to different settings and resetting require review. The editor preserves timing and color by default and requires explicit input for conversion.

EditorCapabilities retains one source descriptor and bounded decoded summaries for the current selection generation and file revision. Source replacement or mutation invalidates evidence. Only relevant paths wait for codec-specific VideoToolbox evidence. EditorChoices evaluates candidate changes through OperationGraph and ExecutionPlan.build using those summaries. Apple also requires a playable original and an available MP4 preset. Editor projections never authorize writing.

RenderCoordinator checks the captured recipe and revision again. RenderPolicy independently inspects the original and resolves the immutable plan with job-owned URLs. Full artifact validation, streaming digest, cancellation and exclusive publication remain required. See [Build 18 verification](LCUT-006D-VERIFICATION.md).

## LCUT-008 · Measurement and synthesis boundary

Build 18 closed the engine compatibility, routing and cancellation remediation gate on the 13 reported checks. Subsequent device coverage remains build-specific. Both Photos and Files imports enter the same owned library and selection lifecycle. Photos requests a video file in the current representation. Only the temporary app copy moves to library storage.

Render traces retain bounded performance summaries without paths or frame data. The measurements do not relax validation, source ownership or publication. Input reinterpretation, drop/duplicate CFR conversion and frame synthesis are distinct policies. Only the test harness exercises synthesis. Any production proposal must bind output ticks to original source PTS, identify repeated and synthesized samples, enforce cut and tail handling and qualify resource limits before enabling a graph node, planner adapter or editor option.
