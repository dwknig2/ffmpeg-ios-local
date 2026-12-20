# What to add next

This is a historical web dashboard backlog. The [Apple-native direction](ARCHITECTURE-BASELINE-1.1.md#apple-native-direction) supersedes any suggestion here to expand FFmpeg. Existing web functionality is unchanged.

The dashboard is a command builder with two execution routes: browser-local FFmpeg WASM, and native a-Shell via a copied command, direct URL, or Shortcut. Bookmark permissions remain with a-Shell. It does not proxy native progress or output back to Safari.

| Feature | Implementation route | Current state |
| --- | --- | --- |
| Hardware H.264 / HEVC | Existing native a-Shell VideoToolbox | Native command generator and launch links included |
| Browser software H.264 / HEVC | Existing WASM x264/x265 | Included |
| Crop, resize, rotate, flip, color, noise, sharpen, audio filters | Existing FFmpeg filters | Controls included; engine inspection lists actual availability |
| Browser hardware encoding | Separate WebCodecs integration, where supported | Future work; not a WASM compiler flag |
| Stabilization | FFmpeg vidstab library and GPL build flags, or separate motion estimation engine | Needs build and dependency feasibility testing, plus two-pass UI |
| Subtitle burn-in | Existing libass-enabled core plus subtitle/font file input and filter wiring | UI/file management not yet implemented; may not need a new core |
| Subtitle editing / timeline overlays | Dashboard authoring + subtitle or drawtext filters | Future UI work; font handling required |
| Batch export / merge / picture-in-picture | Multiple virtual filesystem inputs + queue and filter graph UI | Future work; memory management important on iPhone |
| AI denoising / super-resolution | Separate models and inference engine using WASM SIMD or WebGPU | Requires model/license/runtime evaluation; a large change, not a normal FFmpeg filter toggle |
| AI face restoration | Separate model runtime | Can fabricate facial details; not a reliable way to recover identity |
| Native result round trip | Shortcut file transfer/share actions or explicit local broker protocol | Not implemented; launch links alone do not return files or progress |
| Offline installable app | Service worker and caching with isolation headers preserved | Not implemented |

Use **Inspect WASM filters & encoders** for the installed core. Native a-Shell has a different build; use `ffmpeg -filters` and `ffmpeg -encoders` there. No assumption that every native filter is present in WASM or vice versa.
