# Architecture Baseline 1.2.1 — editor freedom and bounded processing

This baseline supersedes conflicting editing, validation and workflow decisions in [1.2](ARCHITECTURE-BASELINE-1.2.md). It retains the 1.2 application architecture, runtime discovery, native Apple direction, iOS 27 deployment, Build 31 processing model, frozen FFmpeg compatibility path, LCUT-011 obligations and data-integrity guarantees.

## Owner and product priorities

Local Cut is a private sideloaded working application for its technical owner. Everyday use and practical experimentation lead development. Expose an implemented operation when its API can attempt it. Qualification records evidence and helps choose defaults. It does not decide whether an executable experiment is visible. Imperfect results, slow runs and failed attempts are useful engineering evidence.

Preserve originals, project state, prior successful outputs, exclusive publication and cancellation cleanup. Keep actual API, hardware, memory, filesystem and resource limits. Never silently change requested timing, color, bit depth, audio, codec, effects or backend.

## One processing state

Keep one editing project, portable versioned recipe, ordered operation graph, dependency planner, execution job and export path. SwiftUI, the runtime operation browser, console, Files recipes, assistant proposals and automation are clients of the same model. Apple-native processing is the default. FFmpeg remains available through advanced compatibility controls under its feature freeze.

Discover framework metadata at runtime. Use typed adapters where the framework does not provide safe generic invocation. Keep discovered, implemented, executable, experimentally tried, simulator tested, device checked and physically accepted states distinct. Maturity is descriptive and does not prevent an executable experiment. A discovered filter name alone does not make its adapter available.

## Direct native framework execution — permanent principle

Apple frameworks are the capability authority. Application code provides thin adapters for resource ownership, configuration translation, buffer handling, timing, lifecycle, cancellation and diagnostics. Do not maintain a parallel application-defined model of presumed AVFoundation, AVAssetReader, AVAssetWriter, VideoToolbox, Core Image, Vision, Metal or MPS capability when the framework can answer at execution time.

Ask the framework at the execution point through its actual APIs, including `canApply`, `canAdd`, supported-property and revision queries, and session creation. Let structurally valid experimental settings reach those APIs. Historical tests, qualification labels, preferred settings and hand-maintained source/codec lists cannot independently reject an operation. Cached results may suggest defaults, but they do not authorize or prohibit a later job.

Keep actual API preconditions, valid parameter types, representable clocks and dimensions, resource safety, cancellation, source integrity and transactional publication. Identify a missing application adapter as such; do not describe it as a native framework limitation. When a native query returns false or nil without NSError, retain that exact result and state that the API supplied no NSError. Do not invent an explanation.

Native failures carry component, operation, stage, result, NSError domain/code/localized description/underlying chain, relevant non-sensitive `userInfo`, requested settings, actual resolved settings only when available, and source/destination format evidence. Keep the failed request intact for adjustment and retry. Avoid generic messages that discard framework evidence.

Output validation remains a data-integrity boundary, not a capability oracle. A validation-coverage gap may prevent staging from publication after an experiment, but it must not silently select another engine or invoke FFprobe/FFmpeg for an Apple job. The report must name the missing native validation adapter and the evidence not established.

Store requested and resolved settings separately. Keep value origins. Park backend-specific settings when switching engines and restore them when switching back. Preserve compatible explicit choices. Resolve routine inferred values automatically. Group consequential changes into one review. Do not make users visit unrelated panels to repair a dependency.

## Editing is a draft

Editing state can be incomplete, incompatible, experimental, imported or temporarily unsupported. A conflict cannot stop unrelated settings, filter discovery, recipes, presets, the console, undo, repair or reset. Qualification status is descriptive.

Editing checks remain inexpensive and local. They check representable values, finite numbers, types and graph shape. They do not scan the source, probe an encoder or run a complete execution plan on a slider update, panel render, menu visit or recipe save.

Preview checks only the selected region and operation adapters. Results identify approximation and remain cancellable. Execution rebuilds the graph and resolves adapter dependencies against current source revision and selection generation. It asks native frameworks about capabilities at the operation point instead of treating an application capability table as the framework's answer. Hard API failures are actionable at the requested action. A loaded but conflicting draft remains editable, and an explicit export attempt returns either the exact native result or a named application adapter precondition.

## Source intent and color

Use source presentation timestamps by default. Keep rational rates and distinguish preservation, malformed timestamp repair, CFR conversion, playback-rate reinterpretation and frame interpolation. No engine, codec, effects, reset or import is by itself permission to choose a new CFR. A motion method that needs a grid reports its proposed grid and requires review when it changes a retained choice.

Keep missing color metadata unknown. Do not label unknown as Rec.709 or SDR. A source color policy that cannot be established remains an execution issue or an explicit owner-selected interpretation. Full-range passthrough and conversion have distinct requests and validation. Output provenance reports both requested and observed tags.

Cache source evidence by source identity, revision and selection generation. Invalidate it on source replacement or change. Never let old-source, proxy or asynchronous evidence decide current settings.

## Validation depth and publication

Validation is independent of editing. Quick checks prove a nonempty completed output, core stream information, expected geometry and duration, selected sample decodes and digest. Standard checks verify requested characteristics and applicable output decode and timing. Exhaustive adds full output decode, detailed timeline and requested comparisons or measurements. Record requested depth, actual depth, each check, duration, omissions and reason. Do not call a sample check exhaustive.

Apple-native inspection and validation own Apple exports. Do not invoke FFprobe or FFmpeg in that path. If native validation coverage is not implemented for a requested output, record the gap and withhold publication without a compatibility fallback. Existing legacy checks remain for FFmpeg compatibility jobs outside native scope. Report the chosen inspector, decoder, filter adapters, encoder and validator.

Keep staging job owned on the destination filesystem. Verify cancellation, ownership, source revision and selection generation immediately before an exclusive atomic publication. Keep earlier completed exports when a later attempt fails. Failed output does not appear as a completed result. Keep per-stage progress and measured cost. Let the owner recheck a published file without encoding it again.

## Playback and display

One shared AVPlayer remains authoritative for phone, AirPlay, PiP and independent external scenes. The destination control stays available when route state is surprising. Separate native AirPlay, system screen mirroring and an independent external canvas in state and diagnostics. Keep reconnection, selection and position restoration visible. Use public routing APIs and expose actual connection evidence.

## Interface and interaction

Use visible boundaries, labels and units for editable fields, distinct read-only presentation, named navigation and prominent verbs for work that starts, validates, publishes, cancels or deletes. Tapping an informational value or opening an editor control never exports a file. Preview, sample render, final export, plan check, audit and analysis are separately named actions.

Keep the dynamic Core Image registry and operation stack. Filter inspection is available before source analysis. Preserve operation instances, ordering, bypass, parameters, undo and portable JSON. If one adapter cannot execute an operation, show its framework, unmet input and limit while retaining the rest of the recipe.

## Diagnostics and portability

A single complete session archive gathers correlated, timestamped console events, requested and resolved recipes, origins, registry, source facts, jobs, reports, validation, performance, cache and display status. State missing evidence explicitly. Exclude media by default. Optional media inclusion is a direct choice. Redact credentials and sandbox paths. Provide a human summary, a machine manifest and streamed hashes, then share the archive through Files or the share sheet.

Keep the command console structured, bounded and synchronized with the editor. Machine requests contain a method and typed recipe rather than shell text or destination paths. Files is the initial external transport. Generated proposals use the same recipe and execution checks as manual edits.

## Delivery policy

Use independently recoverable commits and the existing Xcode 27.2 iOS 27 workflow. Verify simulator results, Release interface use, ARM64 package, scenes, embedded frameworks, deployment minimum and archive/IPA hashes. Simulator evidence does not establish physical routing, speed, thermal or HDR behavior. Keep PR #6 draft, its current base and historical rollback points. No signing, entitlement, merge, public release or history changes. Keep LCUT-011 licensing and corresponding-source evidence open.

## Build 32.12 direct-native execution remediation

The permanent execution principle is now in root [AGENTS.md](../AGENTS.md). Build 32.12's current source/test candidate is `ca74c935d2e0d18b728bfbefac0fc967e263bbac`, based on `7839e2f6bddf4ae83c9f757d54f6464270bb2f5b`. The implementation range removes several application-side Apple capability guesses, records native errors, and removes arbitrary Core Image numeric/radius and effect-stack caps. It permits source-preserve timing/color requests, adds explicit Rec.709 SDR conversion through the native composition path, and routes Apple H.264/HEVC output to native validation without a Build 28 maturity matrix. A documented AVAudioMix 0.0–1.0 precondition remains an application adapter boundary, not a qualification rule. See [the native execution audit](NATIVE-EXECUTION-32.md) for exact changes and remaining coverage gaps.

GitHub Actions Xcode 27.2 run `52300686676` is queued against the exact candidate. No new compile, test, IPA or physical qualification is claimed until it completes. The preceding Build 32.11 evidence below remains historical and is not evidence for 32.12.

## Build 32.11 automated checkpoint

Implementation checkpoint `bb2f18d1df3cae0a9e3beff776487a2533f64376` passed [workflow 52072359197](https://github.com/dwknig2/ffmpeg-ios-local/actions/runs/52072359197): 189 unit tests passed with one unavailable-model skip, all 9 UI tests passed, the unsigned ARM64 device build passed, 4/4 Release UI tests passed, and the package verifier passed. The unsigned IPA artifact is `17962766046`; the test-results artifact is `17962154673`. Independent extraction and package verification confirmed version 0.3.0/build 32.11, minimum iOS 27.0, ARM64, primary and external scene registration, and embedded framework hashes. The artifact ZIP SHA-256 is `9673f97ebda2d424d414a935a469df2cdb916ce8fa776ad947b3cf53defd053f`; the extracted IPA SHA-256 is `c29ce84f98826b57da4a4e719f4287b09a1ca5267ebcafbd42add754c52886f2`.

This is automated simulator/package evidence only. Build 28 remains the latest physically accepted reference and Build 18 the previous development rollback. Physical routing, long-media responsiveness, thermal behavior and owner acceptance remain open. The release and licensing policy is unchanged.
