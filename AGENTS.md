# Local Cut development continuity

Read HANDOFF.md, docs/ARCHITECTURE-BASELINE-1.2.1.md, docs/CURRENT-STATE.md, docs/BUILD-32.md and the relevant source before changing code. Compare HEAD with the current remote development/v0.3.0 and preserve newer work. Keep PR #6 draft on its existing base. No release, signing, entitlement, merge or history changes.

Local Cut is the owner's private sideloaded working tool and experimentation platform. Favor usable breadth, runtime configuration, discoverability and interchange over polish. Qualification records evidence and informs defaults. It must not hide working experiments in Release. Do not restore an engine-first workflow or duplicate planner rules in interfaces.

Keep one EditingProject, versioned ProcessingRecipe, validated OperationGraph and ExecutionPlan. All new processing uses Apple frameworks. Freeze FFmpeg features and dependencies. Expose validated runtime parameters through the registry before building dedicated controls. Preserve unknown operations, raw metadata, manual overrides, the original media, prior exports and exclusive publication. Keep assistant and imported changes reviewable. No shell, network command service, remote model or arbitrary API dispatch.

Use the iOS 27 workflow with Xcode 27.2. Keep the full suite, real rendered-pixel checks and Release UI exercises. Report simulator and hardware findings separately. Keep Build 28 as accepted reference, Build 18 as previous rollback and v0.2.1 Build 4 as release rollback. LCUT-011 licensing and corresponding source remain open. Keep HANDOFF and the build record current with exact implementation, CI and artifact references.

## Permanent governing principle: direct native framework execution

Apple frameworks are the capability authority. Keep application adapters thin: they manage resources, translate the owner's configuration, preserve buffers and timing, handle lifecycle/cancellation, and report diagnostics. Do not create a parallel application-owned model of what AVFoundation, AVAssetReader, AVAssetWriter, VideoToolbox, Core Image, Vision, Metal or MPS can do when the framework can answer at execution time.

At the requested execution point, call the framework's native capability APIs, including `canApply`, `canAdd`, supported-property dictionaries, revision/device queries and session creation where applicable. Let structurally valid experimental settings reach the framework. Do not preemptively reject them because a path is historically untested, unqualified, outside a preferred range, absent from a hand-maintained capability matrix or unlike a known fixture. A cached native query may inform a default; it is advisory and must be repeated for the actual job.

Keep documented API preconditions and protections needed for valid memory, representable dimensions/clocks, bounded resources, valid typed input, cancellation, source preservation and atomic publication. These are application safety or adapter requirements, not claims that the operating system lacks a capability. If an adapter is missing, say so as an application limitation. Do not describe that as a framework rejection. If a native Boolean/optional capability query returns false/nil without NSError, report the exact result and that no NSError was supplied; do not invent a reason.

When a native operation fails, preserve the framework component, operation, stage, exact result, NSError domain/code/localized description/underlying chain and relevant non-sensitive `userInfo`, plus requested settings, resolved settings when the framework actually supplies them, and source/destination format evidence. Never label requested settings as framework-resolved when the API returned only a Boolean. Keep the failed configuration available for correction and retry. Redact credentials and private paths from persisted diagnostics.

Qualification and test coverage describe evidence. They are not a second capability authority. `ExecutionPlan` may identify an application adapter that is absent, but must not use that registry to predict native framework support. Output validation can withhold publication when required evidence is unavailable; it must identify a validation-coverage gap after the attempt, not prevent the owner from configuring or reaching the framework. Apple jobs without a native validator must not silently invoke FFprobe/FFmpeg.

## Build 32 editor-remediation rules

Read `docs/ARCHITECTURE-BASELINE-1.2.1.md` and `docs/BUILD-32.md` for the current owner-approved baseline. Keep editing and execution separate. A draft may be incomplete, incompatible, imported or experimental. Do not run the execution planner from `allows`, parameter bindings, menus, view refresh, reset or draft persistence. Keep only inexpensive type, numeric, identifier and structural checks during editing. Run cached-source preview checks for preview requests and rebuild the execution plan at explicit execution.

A loaded source keeps sample-render and export actions available even when the requested plan needs repair. The action explains a hard blocker. Keep editing and non-conflicting operations available. Keep source timing, unknown color evidence and explicit user origins intact. Engine-specific settings stay parked with their engine, and switches retain compatible common edits. Review consequential resolution changes together.

Use the selected Quick, Standard or Exhaustive depth as the request. Provenance reports performed depth and skipped work. Supported Apple-native H.264 and HEVC exports select NativeArtifactValidator. Do not add routine FFprobe or FFmpeg validation after native publication. Preserve LCUT-013 integrity, cancellation, staging, source ownership and exclusive publication.

Show a useful report and the complete session ZIP from the result view and console. Diagnostic archives exclude media unless the owner explicitly selects it. Never include raw workspace recursively. Keep route selection visible through mirror and display lifecycle changes. Keep Core Image and other numeric fields editable outside recommended slider ranges when values remain structurally valid. Report framework-advertised ranges as metadata, not enforcement unless they are genuine API or resource boundaries.

Test and update documentation against the exact checked-in commit. Distinguish simulator, Release simulator, device and physical results. Keep PR #6 draft and its existing base, preserve all rollback references, and keep LCUT-011 source/license obligations open.
