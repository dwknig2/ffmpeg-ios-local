# Local Cut console and file API

Open a recording or the VFR example. Wait for its inspection. Open Console. Try these as individual commands, or paste the first four lines together.

```text
ci search noise
ci info CINoiseReduction
ci add CINoiseReduction inputNoiseLevel=0.035
ci add CIExposureAdjust inputEV=0.8
ci add CISharpenLuminance inputSharpness=0.6
stack list
preview
compare
preset save lowlight-01
pipeline validate
export
```

Preview returns to the source with adjustments. Compare selects the original. To inspect both on a still use `preview frame`. To keep changes reversible as a unit, import [lowlight.txt](examples/31/lowlight.txt) into an empty stack, inspect it, then press Run. An imported command file only populates the editor. Review it as untrusted text.

## Commands

Use lowercase verbs, whitespace between arguments, case-sensitive parameter keys, decimal points and no shell quoting. Enter at most 64 lines or 16 KiB. A reference is a one-based index, UUID or `$last`. Typed values use commas without spaces. Use `true`, `false` or 1/0 for switches.

| Commands | Behavior |
|---|---|
| help, help TERM | All help or matching lines. Suggestions depend on current input. |
| capabilities, capabilities export, frameworks | Current inventory, JSON document, framework names. |
| hardware, hardware try h264 AverageBitRate 4000000 | Inspect isolated VT sessions, optionally set a discovered writable numeric or Boolean property on h264 or hevc. Inspect OSStatus. Does not modify AVAssetWriter. |
| diagnostics, media info, media inspect, media timing, media color, media analyze | Processor and memory status, current source evidence or new local measurements. |
| ci list, ci categories, ci search TERM, ci info NAME, ci parameters NAME | Names, categories, matches and parameter metadata. |
| ci add NAME KEY=VALUE …, stack add NAME, ci set REF KEY=VALUE … | Append or edit. Try CITemperatureAndTint inputNeutral=6100,12. |
| get REF KEY, set REF KEY VALUE, reset REF | Read explicit value or runtime default, edit, reset the instance. |
| stack list, stack show, stack move REF DEST, stack duplicate REF, stack reset REF | Inspect, reorder, duplicate with a new identity or reset. |
| stack enable REF, stack disable REF, stack remove REF, stack clear, stack bypass | Mutate the runtime stack or toggle global runtime bypass. Fixed project adjustments remain independent. |
| undo, redo | Per-selection history of up to 40 edits. |
| preset list, preset save NAME, preset load NAME, preset delete NAME | Up to 32 distinct names, 1–64 characters. Review a load before applying. |
| recipe show, recipe import, recipe export, recipe validate | Current JSON, Files open/save or preflight. |
| pipeline inspect, pipeline validate, pipeline resolve | Same planner, returning a plan or conflict. No changes applied. |
| preview, compare, preview frame, preview roi, preview range | Select live view or open the shared frame inspector. Pan and zoom for ROI. Tap loop to play the trim. |
| render sample, export, cancel, cancel UUID | Start test or full export, request cancellation, optionally bound to one active job. |
| job list, job status, job report | Retained summaries, live coordinator state and most recent checkpoint. Use Share last report for full evidence. |

Separate commands run sequentially. Errors stop remaining lines. Keep file dialogs, review, measurements, inspector and export last because these transfer control. Validation conflicts are query results. For atomic stack edits use `begin` and `commit` on separate first and last lines. Only stack mutation commands are accepted inside. No arbitrary substitution, script engine, network endpoint or automatic command execution. Save command sequences by name, copy selected output or export commands and session history.

## External automation v1

Use JSON via Files. See [examples](examples/31) and [recipe schema](RECIPE-31.schema.json) and [request schema](JOB-31.schema.json). A request contains integer version 1, a fresh UUID id, a case-sensitive method, and the following fields as appropriate. It always uses the recording selected inside Local Cut. No file path, URL or credential grants access.

| Method | Input and result |
|---|---|
| capabilities.list, operation.describe | Current catalog or one definition using operation, e.g. CIExposureAdjust |
| media.inspect, media.analyze | Current evidence or local analysis |
| recipe.create, recipe.export, recipe.import | Snapshot current project, or review an embedded recipe for import |
| pipeline.validate, pipeline.resolve | Optional recipe. Resolve against the current recording without applying. |
| pipeline.preview, pipeline.compare, pipeline.execute | Optional recipe. Review and explicitly apply to preview, compare or render. |
| job.status, job.result | Optional target job or request UUID, otherwise latest stored record |
| job.cancel | Required target active job UUID. Review cancellation and press Run. |

Use Save job request for a new execute request. Save result JSON wraps a JSON value or plain response in version 1 with result and optional request id. Save the response before another command. Running and terminal checkpoints include job identity, selection, stage, progress, requested document, time and message with available performance and published SHA-256. The last 12 are retained. A running checkpoint left by interruption is historical, with no automatic resume. Live progress is available through job status. Repeat requests receive new job identities. No unattended batch runner or idempotency guarantee.

Use Save workspace to choose a writable folder. A unique directory receives current recipe, command text and filter definitions plus empty folders for presets, requests, results, diagnostics, reports, images, LUTs, models and exports. The latter are organizational placeholders. No library database or video is copied. Individual files are staged and the finished directory is renamed. External provider synchronization is provider-dependent. Use a-Shell or Python to edit copies, then import explicitly. A workspace can contain private command text and legacy settings. Review before sharing.
