# Local Cut development continuity

Read HANDOFF.md, docs/ARCHITECTURE-BASELINE-1.2.md, docs/BUILD-31.md and the relevant tests first. Compare HEAD with the current remote development/v0.3.0 and preserve newer work. Keep PR #6 draft on its existing base. No release, signing, entitlement, merge or history changes.

Local Cut is the owner's private sideloaded working tool and experimentation platform. Favor usable breadth, runtime configuration, discoverability and interchange over polish. Qualification records evidence and informs defaults. It must not hide working experiments in Release. Do not restore an engine-first workflow or duplicate planner rules in interfaces.

Keep one EditingProject, versioned ProcessingRecipe, validated OperationGraph and ExecutionPlan. All new processing uses Apple frameworks. Freeze FFmpeg features and dependencies. Expose validated runtime parameters through the registry before building dedicated controls. Preserve unknown operations, raw metadata, manual overrides, the original media, prior exports and exclusive publication. Keep assistant and imported changes reviewable. No shell, network command service, remote model or arbitrary API dispatch.

Use the iOS 27 workflow with Xcode 27.2. Keep the full suite, real rendered-pixel checks and Release UI exercises. Report simulator and hardware findings separately. Keep Build 28 as accepted reference, Build 18 as previous rollback and v0.2.1 Build 4 as release rollback. LCUT-011 licensing and corresponding source remain open. Keep HANDOFF and the build record current with exact implementation, CI and artifact references.
