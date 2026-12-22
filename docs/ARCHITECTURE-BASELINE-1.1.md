# Local Cut — Architecture Baseline 1.1

Approved by the project owner on 2026-12-12 via the instruction to implement the recommendations following LCUT-AR-002. Iteration: v0.3.0 — Media Engine Foundation.

## Configuration authority

The release references below identify historical lineage. The [Apple-native direction](#apple-native-direction) governs new development.

- Repository: dwknig2/ffmpeg-ios-local
- Accepted implementation: 4fe8a4d8c2741eed9c11eb4c16fc6044aa8cab35
- Release tag v0.2.1: 98bcd7496efa7ec37338ab34ad157079ed9f00b1 (annotated tag a582c7ed0f5faabec438c0e8c517bfa0b44005b8)
- Accepted unsigned IPA SHA-256: e83c1dd8324a72cc9f07d610418e54307995a33e580bf117b1b092789a87c814
- Iteration parent: work at 08a1463a986676dcdb4804cac47009e152f5f2b5 (one documentation commit ahead of tag).
- main at 18f432582c23d75dd676522e668ce21a028dedb0 is divergent; do not use as application baseline or automatically reconcile.
- Development branch: development/v0.3.0. No tag movement, release replacement, signing, force push or main/work merge is authorized by implementation alone.

## Development-first policy

The owner develops and tests Local Cut as a private sideloaded engineering app. There is no current App Store or TestFlight objective. This amendment supersedes earlier requirements to hide implementations until device acceptance. Qualification determines confidence, support and default selection. Implemented experiments belong in the development IPA and can be tested concurrently. New enhancements use Apple frameworks exclusively.

- **Qualified** records the precise accepted combinations. Keep compatibility-aware defaults and preserve prior selections. **Experimental** allows deliberate overrides without a device pass. **Known failing** keeps a diagnostic attempt available and records the observed outcome. **Unimplemented** identifies missing processing, without pretending another operation can do it.
- Make the effective engine, timing, color, precision, geometry and audio changes visible. Keep ordinary saved settings separate from experimental overrides. The shared planner may reject malformed or objectively incompatible inputs and unavailable implementations. A support label alone cannot prevent an attempt.
- Require the same ownership, source integrity, cancellation, bounded analysis, complete validation and atomic publication rules in every mode. Preserve failures as separate shareable engineering reports. Never publish failed media or retry using another engine automatically. Device testing informs support status and replacement decisions.
- The long-term engine uses AVFoundation, Core Media, Core Video, VideoToolbox and Core Image, with Vision, Metal, MPS and Core ML for future acceleration and restoration. An API name or successful simulator result is insufficient evidence of hardware acceleration.

## Build 30 amendment · iOS 27 and local intelligence

Deploy to iOS 27.0. The [Build 30 record](BUILD-30.md) describes the Xcode 27.2 build and device checks. Require matching device and simulator SDKs, an available iOS 27 iPhone runtime, and independent checks of MinimumOSVersion and the ARM64 executable's platform and minimum OS. Guard newer APIs at their actual introduction. Keep processor, language, locale, format, session and device checks independent of OS version.

**LCUT-009.** The Apple video-only writer owns interpolation. Freeze the selected method, rational output clock and maximum gap with the recipe and operation graph. Preserve, resample and synthesize are distinct decisions. No speed change or input reinterpretation follows from a grid selection. Derive interpolation phases from adjacent source presentations. Keep bounded processing, require explicit selection, record holds and synthesized frames, and validate against the requested clock. Published grid outputs include an origin manifest checked against its digest and decoded frame count. Existing native validation, source revision checks and exclusive directory publication remain mandatory.

**LCUT-010A.** Measure the original locally. Present the scope and limitations of each observation. The only model permitted here is the on-device system language model. No network inference, remote tools, external model, model-generated measurements, executable commands or autonomous edits. Dynamic profiles expose at most a read-only measurement tool. Map typed goals to bounded alternatives on disposable projects, check the same graph, plan and validator used by export, and require deliberate application to the matching revision and selection. A recommendation cannot approve its own render. A benchmark or evaluation score never changes defaults.

## Apple-native direction

Effective immediately by owner directive. This amendment to Baseline 1.1 supersedes earlier expansion plans. It applies to Local Cut for iOS, including prototypes intended for production. The existing browser and a-Shell records are historical context and provide no authority to expand FFmpeg.

**The target is an iOS app that builds, tests and runs independently using Apple frameworks, with no bundled FFmpeg, FFprobe, FFmpegKit or associated codec libraries.** Migrate one capability at a time through the existing application. The application still bundles compatibility libraries. Qualified native paths must work without invoking them.

- **Freeze FFmpeg feature expansion.** Add no FFmpeg dependencies, filters, arguments, codecs, processing paths or FFprobe requirements. Do not expand the expert allowlist, introduce a new fallback or promote the Build 21 interpolation experiment. Preserve existing compatibility, confinement, regression comparisons and necessary safety maintenance within the current scope.
- Implement enhancements with Apple frameworks. Distinguish experimental availability from device support. Native work must have independent fixtures and acceptance criteria. Existing legacy results can inform comparisons without becoming a prerequisite for native execution.
- Keep each working legacy capability until its replacement passes independent qualification. Preserve existing selections and defaults during this transition. Prefer Apple for newly created recipes only after qualification for that exact combination. Never silently translate expert text, drop effects, switch engines, retime video, reduce precision or convert color. If a capability has no equivalent, report the gap and retain its compatibility path. Any scope reduction needs a separate owner decision before retirement.

## Contracts that survive migration

1. Require iOS 27.0 or later. Keep runtime device and processor capability checks and guard APIs introduced after 27.0. Preserve focused SwiftUI observation, shared AVPlayer and AVKit, local transport, AirPlay, PiP, independent displays, Photos and Files import, captions, Core Image preview, library and saved recipes. Originals remain immutable. Proxy clocks stay explicitly approximate unless exact mapping is established.
2. Keep one capability authority. The primary editor and preview project the ordered `OperationGraph` through the same `ExecutionPlan` rules as export. Cache evidence by source revision and selection generation, and distinguish provider, OS, device and codec when reusing capability results. Disable unsupported or pending actions with an actionable explanation. Revalidate at execution.
3. Freeze intent in `RenderJob` before suspension. Bind evidence, resolved implementations, resource limits and required criteria to that job. Preserve `MediaRatio`, signed timestamps, time bases, presentation and decode order, trim, A/V offsets and the distinction between samples and whole-stream evidence. Preserve typed color, HDR and depth policies. Keep preservation, timestamp repair, input reinterpretation, explicit CFR conversion, speed change and synthesis distinct.
4. Keep expensive work bounded, cancellable and off the main actor. Acknowledge cancellation promptly, suppress stale callbacks and hold execution ownership until safe termination and cleanup. Retain one terminal outcome per job, retry and narrowly scoped recovery. Keep the existing serialized legacy worker while it is present.
5. Preserve same-filesystem job-owned staging, full A/V decode integrity, streaming SHA-256, provenance and exclusive atomic publication. Record actual inspection, processing and validation providers and versions. Required criteria must pass. Unknown evidence stays indeterminate. Recheck cancellation, job ownership, selection and revision at the commit point. Only a committed artifact may become a playback or sharing result. Prior exports survive every failure.

## Phase 3 development configuration

[Build 28 passed 8/8 device checks](DEVICE-VALIDATION.md) and remains the latest accepted development reference. Keep Build 18 as the previous development rollback. The silent HEVC Main 8-bit limited Rec.709 route no longer depends on build number. It requires uniform timing from zero, native evidence, identity orientation, preserved timing and color, and no effects. Preserve Build 23 AVC behavior.

[Build 29](BUILD-29.md) exposes the Phase 3B–3D writer through Export → Developer mode. The editor can choose Apple video-only output even if no matching AVAssetExportSession preset exists. Resolve and validate the actual writer contract through OperationGraph, ExecutionPlan and RenderJob. Native validation uses the job's output profile and timing evidence. A variable timeline requires evidence for each presentation. Rate control never authorizes passthrough. Full-range copy, explicit range conversion, diagnostic re-encoding and PQ tone mapping are separate operations. Reject a silent range change. Preserve failure evidence outside Exports.

## Build 23 native validation boundary

[Phase 2 verification](NATIVE-VALIDATION.md) establishes a narrow native validation gate for Apple H.264 from natively inspected, limited-range 8-bit Rec.709 AVC with zero video start and optional AAC. Reuse generation- and revision-bound whole-stream evidence. Bind the writer digest to the job and compare it after complete staged A/V inspection and decode. Keep the existing ownership, sealing and publication transaction. The selected validator must succeed on its own. A native failure stops publication. Use dual validation only in controlled comparisons. Other cases keep compatibility validation. Decoder concealment remains an explicit uncertainty. Require device evidence for device-support claims.

## Build 22 native inspection boundary

[Phase 1 evidence](NATIVE-INSPECTION.md) qualifies the tested AVC and HEVC tracks with one continuous media segment, optional leading empty edit and optional single audio track on simulator. AVAssetReader supplies separate compressed and decoded summaries for originals and staged files. Apple preflight and native preparation have no FFprobe or speculative FFmpeg capability probe. Compatibility inspection, proxy creation and the FFmpeg VideoToolbox check require explicit action. At the Phase 1 checkpoint, compatibility validation still applied to every engine. Phase 2 introduced the independent native validator. Long-clip throughput and physical-device behavior remain open.

## Build 21 dependency map

Audit reference [bff6df2](https://github.com/dwknig2/ffmpeg-ios-local/tree/bff6df2472081a23f4fa2c9b963374d7d3d50540/ios/LocalCut). The following dependencies describe Build 21. Proposed Apple replacements below remain subject to proof.

| Execution boundary | Existing dependency and reach | Retirement phase |
| --- | --- | --- |
| Import and source evidence | `MediaLibraryStore.inspectOriginal`, `EditorCapabilities.refresh` and `RenderPolicy.prepare` use `SourceInspection.read` and/or `analyzeFrames`. FFprobe supplies stream and packet data, frame timestamps, side data and decoded cadence for both engines. `SourceDescriptor` parses its representation. | 1 |
| Codec availability | `MediaColor.swift` implements `VideoToolboxEvidence.probe` using FFmpeg encode and decode and FFprobe inspection. Editor preflight runs these probes even when the selected plan does not require them. Apple preset compatibility is a separate AVFoundation check. | 1, 3 |
| Validation and provenance | `RenderArtifact.swift` reopens original and staged files through FFprobe. `RenderPolicy` checks the output timeline. `ArtifactValidator` invokes FFmpeg for complete A/V decode and reads its version even for Apple exports. CryptoKit hashing and exclusive rename are already independent. | 2 |
| Editor, recipes and planning | `EditingProject`, `EngineProfile`, `RenderJob.Recipe` and `LivePreview` carry `FFmpegOptions`. `OperationGraph` validates expert arguments. `ExecutionPlan` builds commands. Panels, `EditRecipeAssistant`, expert menus and diagnostics retain FFmpeg-specific intent. | 1–4 |
| Encoding and effects | `RenderCoordinator`, `FFmpegService` and `MediaColor` drive x264/x265, FFmpeg-wrapped VideoToolbox, timing, muxing, audio processing, scale, cleanup, restoration and LUT conversion. The Apple preset and Core Image route covers only a subset. | 3–4 |
| Compatibility helpers | `MediaLibraryStore.makePreviewProxy` creates H.264/AAC proxies. `CaptionStore.makeAudioFile` falls back to FFmpeg PCM extraction. A successful AVPlayer playback test does not exercise either fallback. | 4 |
| Runtime and packaging | `LibraryViews` reads the version on launch. `NativeFFmpegRunner` and `FFmpegBridge.h/.m` call FFmpegKit and FFprobeKit. `ios/project.yml`, fetch and promotion scripts, bridging header, eight XCFrameworks, CI and IPA verification require the package. Simulator fixtures in `App.swift`, test suites and benchmarks also invoke it. | 1–5 |

## Phased retirement

Each phase may qualify a narrow source and operation set first. Record acceptance only after its own gate passes. Keep other combinations available through their already supported paths.

1. **Native evidence and performance · LCUT-008.** First qualify inspection of an original and staged file with AVFoundation, Core Media, Core Video and AVAssetReader. Populate the existing descriptors from tracks, format descriptions, signed sample timing and decoded attachments. Use compressed samples for decode-order evidence where available. Stream decoded samples for cadence and frame-level color checks. Verify nonzero starts, B-frames, fractional CFR, VFR gaps, malformed timestamps, rotation, missing tags, HDR and offsets against known truth. Ensure the Apple preflight can run with legacy calls disabled, including background probes. Migrate persisted settings losslessly to typed operations, retaining inactive profiles and opaque expert data.
2. **Independent artifact validation · LCUT-008 with LCUT-013.** Replace staged inspection and integrity checks behind `ArtifactValidating`. Read and decode every applicable audio and video track to completion. Check reader status, error propagation, truncation, sample coverage, timing, decoded values and required metadata. Inject missing, corrupt, mismatched and cancelled outputs. A reader that conceals corruption or cannot establish required evidence blocks retirement for that case. Retain hash, sealing and publication checks. Demonstrate the existing supported Apple export path from selection to publication with zero legacy calls.
3. **Native encoding and conversion · LCUT-008.** Retain qualified AVAssetExportSession presets. Evaluate AVAssetReader/AVAssetWriter, direct VideoToolbox sessions and AVFAudio or AudioToolbox for explicit controls. Qualify each codec, profile, pixel format, bit depth, color transform, audio policy and timing mode independently with decoded output and device evidence. Test VFR preservation and explicit CFR separately. FFmpeg-wrapped VideoToolbox results cannot qualify a direct session.
4. **Remaining compatibility and enhancement work · LCUT-008/009/010.** Qualify native proxy generation, caption audio extraction, preview and export filter ordering, scaling, stabilization, deinterlacing, cleanup and restoration per operation. Use existing Core Image and AVFoundation facilities first. Account for unsupported source formats and expert-only recipes explicitly. Preserve the ability to reopen old projects. No automatic conversion of arbitrary commands into executable native operations.
5. **Dependency removal.** Once every retained feature has passed and all gaps are resolved, demonstrate a clean build, tests and physical operation without fetching, linking, loading, embedding or invoking legacy tools. Replace fixture generation, version displays, bridge references, package checks and CI assumptions before removing the bundle. Inspect the ARM64 IPA, executable load commands, frameworks, resources and both scene roles. Verify offline import through playback, preview, captions, export, validation, sharing, cancellation, retry and relaunch. Keep historical dependency evidence and notices required for previously distributed artifacts.

## Independent qualification and rollback

For each replacement, record supported and rejected combinations, fixture provenance, expected values and tolerances, native-only results, optional legacy comparisons, device and OS, resource measurements, failures, commit, CI run, artifact IDs and digests. Run the existing regression suite and add a native-only check that fails on any legacy invocation in the scope being qualified. A historical comparison may reveal a discrepancy. Resolve it against known sample, pixel and timing evidence before changing defaults.

Measure cold and warm short and long media, representative Android low-light VFR, sustained phone workloads, peak memory and temporary storage, preview latency, energy and thermal behavior, main-actor responsiveness and cancellation through cleanup. Validate stale selections, revision changes, collisions, corruption and preservation of prior output. Require physical checks for supported devices and routes before removing the old path. Publish the evidence and rollback point for each independently reviewable increment. If a gate fails, preserve the previous implementation and label the replacement experimental or known failing. Retain an explicit test path wherever the safety contracts can be enforced.

Build 18 remains the physically validated development rollback. v0.2.1 Build 4 remains the accepted release rollback. Preserve the [dependency ledger](DEPENDENCY-LEDGER.md), [source and license evidence](LCUT-011.md), [inventory](LCUT-011-INVENTORY.json), historical build records and outstanding LCUT-011 obligations. Removing code from a future binary cannot discharge past distribution obligations.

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
| LCUT-008 | Native performance and independence | [008A/B](LCUT-008.md) remain comparison evidence. Prioritize native inspection, validation, encoding and preview cost. The FFmpeg 008C proposal is closed. Any synthesis study must use Apple frameworks and independent native evidence. |
| LCUT-009 | Native interpolation | [Build 30](BUILD-30.md) exposes hold, blend, VTFrameProcessor, Vision/Metal/MPS and adaptive CPU reconstruction. Device-specific accuracy, thermal and throughput qualification remains open. |
| LCUT-010A | Intelligent restoration | [Build 30](BUILD-30.md) adds sampled measurements, structured local proposals and evaluations. Temporal denoising, facial reconstruction and learned restoration remain open. |
| LCUT-011 | Dependency/security/license governance | [Source capture and isolated CI permissions](LCUT-011.md) implemented. Distribution approval and historical source correspondence remain open |

## Verification

The [Build 18 device retest](DEVICE-VALIDATION.md) passed all 13 owner checks at the e74ccec documentation checkpoint. The remediation gate is closed. Build 18 remains the development rollback candidate. Existing 49/49 device acceptance applies only to v0.2.1 build 4. Verify new source against simulator suite, unsigned build and package checks before device testing; preserve exact commit and IPA digest. Test A→B→A, stale proxy success/failure and original metadata, caption generation invalidation, FFmpeg queued/running cancellation, callback ownership, retry and no leaks. A proxy duration remains a playback approximation until source timing mapping is implemented. Reconcile release documentation without changing the release tag. No release until the applicable gates pass and licensing obligations are resolved.

## Implementation history

The following sections record delivered behavior and previous gates. The strategy above governs future work.

### LCUT-013 build 7 implementation (automated gate passed)

`RenderArtifact`, `ArtifactValidating`/`ArtifactValidator`, `ArtifactValidationReport` and `ArtifactValidationError` define shared output validation. Exports are directories containing the original intended MP4 filename and a JSON provenance record; staging and publication use the same parent filesystem. `renamex_np(RENAME_EXCL)` is the publication commit point. The final filesystem revision checks and rename remain synchronous on the main actor to prevent selection/cancellation interleaving; inspection, decode, hashing and provenance serialization run asynchronously or on a utility executor.

Required metadata must pass; unavailable optional fields remain indeterminate. Standard trim tolerance is two reported frame periods or 150 ms, capped at 500 ms, allowing frame rounding/AAC padding. Custom output does not inherit standard codec, trim, layout or audio assumptions; nonempty readable video and positive duration remain universal editor requirements. Complete decode establishes absence of reported decode errors, not visual fidelity. Container A/V bounds do not establish perceptual synchronization. Profile is recorded but not requested by current recipes; depth/color remain descriptive, not HDR preservation guarantees. Rational timing/color policy stays in LCUT-007.

Artifact staging also rejects extra custom output operands and file-writing options/scripts. Custom arguments now support an explicit single-output option list and linear filter subset; unsupported options fail before FFmpeg execution. This is destination confinement for LCUT-013, not complete LCUT-011 dependency/security qualification.

Qualified implementation/verification commit: `7d32591b995be2b71b452861c8f998ef2552d26f`. Run `49518023592` and independent IPA inspection passed; see [verification record](LCUT-013-VERIFICATION.md) for artifact IDs, hashes and the LCUT-007 checkpoint. Historical device acceptance remains attributed only to v0.2.1 build 4.

### LCUT-007 staged contracts (automated gates passed)

`MediaRatio` now canonicalizes exact rates and provides overflow-checked arithmetic and signed clock-bearing timestamps. `CadenceEvidence` separates packet samples from complete decoded-frame observations; it retains counters/extrema in bounded memory. Immutable recipes capture trim times once at microsecond precision, while UI presentation remains seconds. Proxy time is explicitly approximate/unmapped. Repair, CFR conversion, speed change and interpolation remain distinct policies; A exposes preserve/CFR and does not claim the other operations are implemented.

Typed MediaColor, OutputColorPolicy and ColorExecution separate observed, inferred and unknown fields. The qualified multilib encoder supports 8-bit and 10-bit operation. Matching static HDR output requires a compatible software Main10 path. Explicit PQ mapping transforms pixels before applying SDR tags. Native composition is limited to supported SDR. VideoToolbox requires local sample evidence for each codec.

The coordinator freezes the request before suspension and resolves RenderPolicy on the same job identity before encoding. Original and output scans compare decoded positions using bounded memory and job-owned disk evidence. Required timing, offset, color and depth criteria join the existing LCUT-013 validation report before full decode, digest, provenance and atomic publication. See [the verification matrix](LCUT-007-VERIFICATION.md) for limits, exact identities and measured costs.

### LCUT-006 implementation

The per-media recipe remains the editable source of truth. OperationGraph v1 derives immutable effective operations with ordered video and audio dependencies. ExecutionPlan checks graph identity, capability evidence and resource constraints before encoding. The resolved RenderJob records the plan through RenderPolicy. Preview projects image controls from the graph. The existing Apple composition and confined FFmpeg executors retain the LCUT-013 publication boundary and LCUT-007 timing and color criteria. A failed resolution cannot silently choose another engine. Future accelerated targets remain disabled.

### LCUT-006D — editor preflight in Build 18

The primary workspace owns engine selection. EditingProject saves an active profile and an optional inactive one per recording. Trim and crop remain shared. A RenderJob captures only the active recipe. Switching to different settings and resetting require review. The editor preserves timing and color by default and requires explicit input for conversion.

EditorCapabilities retains one source descriptor and bounded decoded summaries for the current selection generation and file revision. Source replacement or mutation invalidates evidence. Only relevant paths wait for codec-specific VideoToolbox evidence. EditorChoices evaluates candidate changes through OperationGraph and ExecutionPlan.build using those summaries. Apple also requires a playable original and an available MP4 preset. Editor projections never authorize writing.

RenderCoordinator checks the captured recipe and revision again. RenderPolicy independently inspects the original and resolves the immutable plan with job-owned URLs. Full artifact validation, streaming digest, cancellation and exclusive publication remain required. See [Build 18 verification](LCUT-006D-VERIFICATION.md).

### LCUT-008 · Measurement and synthesis boundary

Build 18 closed the engine compatibility, routing and cancellation remediation gate on the 13 reported checks. Subsequent device coverage remains build-specific. Both Photos and Files imports enter the same owned library and selection lifecycle. Photos requests a video file in the current representation. Only the temporary app copy moves to library storage.

Render traces retain bounded performance summaries without paths or frame data. The measurements do not relax validation, source ownership or publication. Input reinterpretation, drop/duplicate CFR conversion and frame synthesis are distinct policies. Only the test harness exercises synthesis. Any production proposal must bind output ticks to original source PTS, identify repeated and synthesized samples, enforce cut and tail handling and qualify resource limits before enabling a graph node, planner adapter or editor option.
