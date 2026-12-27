# Runtime capability inventory · Build 32

Build 31's runtime Core Image registry remains the discovery source. The previously observed iOS 27 simulator listed 252 Core Image filter definitions, of which the existing adapter descriptors marked 187 export-capable and 65 as needing further support. Those numbers describe that simulator registry snapshot. They are not a new Build 32 hardware probe or proof that each filter works on every device.

| State | Meaning | User access |
|---|---|---|
| Discovered | Framework returned a filter and metadata | Search and inspect parameters |
| Adapter required | Existing adapter identifies a restriction such as extra inputs, generator behavior or extent needs | Inspect the requirement; retained imported draft can be reviewed and repaired |
| Implemented | Typed frame adapter exists | Add to the shared effect stack |
| Executable | Current plan and device can attempt the requested input and export path | Run preview or export and read actual diagnostics |
| Simulator verified | Named test ran in the simulator | Automated evidence only |
| Device verified | Named operation ran on specific device and OS | Historical or future device evidence only |
| Physically qualified | Owner accepted a stated scope | Current scope, device and build must be listed |

Build 32 changes which editor configurations are accessible. It does not certify additional Core Image adapters, HDR display, optical-flow quality, GPU performance or unsupported filter combinations. Filter browser, parameters, operation stack, console, recipes and current diagnostics share one `EditingProject`.

Quick filter operations, native adjustments and existing native writers continue to use the Build 31 runtime adapter. Core Image filters that need a separate image input, a different geometry contract or a generator-specific pipeline remain visible with their exact adapter requirement. The owner can store and inspect an incompatible draft. The execution planner and renderer remain the authority for attempts.

Native validation chooses `NativeArtifactValidator` when source and output meet its contract, including supported Apple H.264 and HEVC Main Rec.709. Unsupported combinations remain reportable. HEVC Main10, dynamic HDR, full-range re-encode limitations and experimental motion cases retain their operation-specific status. No new FFmpeg dependencies or execution features are part of Build 32.
