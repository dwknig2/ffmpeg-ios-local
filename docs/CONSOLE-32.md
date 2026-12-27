# Processing console · Build 32

The console and graphical editor share `StudioCompositionRoot.editProject`. This is a structured interpreter inside the app, never an operating-system shell. Commands are limited to 64 lines and 16 KiB per submission. An invalid transaction leaves the current stack intact. Console history and response records are distinct from named command sequences and portable recipes.

## Inspection and processing

- `help` and `help <term>` search command reference.
- `capabilities`, `capabilities export`, `frameworks`, `hardware`, `diagnostics` inspect current registry, adapters and device probes.
- `media info`, `media inspect`, `media timing`, `media color`, `media analyze` inspect selected-source evidence.
- `ci list`, `ci search <term>`, `ci categories`, `ci info <filter>`, `ci parameters <filter>` discover Core Image operations.
- `ci add <filter> <key>=<value>` adds a configured filter. Stack changes include `stack list`, `stack move`, `stack duplicate`, `stack enable`, `stack disable`, `stack remove`, `stack bypass` and `stack clear`.
- `set <step> <parameter> <value>`, `get <step> <parameter>`, `reset <step>`, `undo` and `redo` use 1-based step numbers, UUIDs or `$last` where supported.
- `recipe show`, `recipe validate`, `recipe import`, `recipe export`, `preset save <name>`, `preset load <name>` and `preset list` move a versioned recipe through Files or presets.
- `pipeline inspect`, `pipeline resolve` and `pipeline validate` request planner work explicitly. `pipeline requested`, `pipeline resolved`, `pipeline diff`, `pipeline conflicts`, `pipeline dependencies` and `pipeline explain` inspect intent and plan decisions.
- `validation level sample|final quick|standard|exhaustive`, `validation report`, `performance report`, `cache status`, `cache clear`, `display status` and `display refresh` inspect the latest runtime evidence.
- `preview`, `preview frame`, `preview range`, `preview roi`, `compare`, `render sample`, `export`, `cancel`, `job list`, `job status`, `job report` perform named actions.

## Session evidence

`session history` shows retained command and response events. `session diagnostics` gives a concise status response. `session export` prompts the app to produce a diagnostic ZIP. The console has a prominent **Export complete diagnostic session** button; the result screen also exposes this action. Optional original inclusion defaults off. Review the archive and tap **Share diagnostic ZIP** to send it to Files or another share destination.

Events carry a timestamp and UUID, with the current job UUID when known. The session holds up to 300 responses, truncating a single response at 64 KiB. Job history retains up to 12 records across launches. Older evicted session events are counted in the summary. Saved command sequences contain commands only. They do not contain the diagnostic archive.

## Structured recipes

A JSON processing recipe is the portable processing graph. A workflow request is reviewed before changes are applied or a job starts. Applying an incompatible recipe keeps the operation stack available for repair. `export` is a direct action. Opening or editing a recipe does not render.
