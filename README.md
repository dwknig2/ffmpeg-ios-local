# Native iOS app

[Architecture Baseline 1.1](docs/ARCHITECTURE-BASELINE-1.1.md#apple-native-direction) directs new media processing toward Apple frameworks. FFmpeg feature expansion is frozen. The current iOS build still requires the bundled compatibility stack.

The Swift app and unsigned IPA workflow are now in [`ios/`](ios/README.md). Use **Actions → Build iOS IPA** for your personal signing/sideloading workflow. The web studio below remains available.

# Local Cut — FFmpeg on iPhone

Browser-local FFmpeg conversion with visual controls, denoising, editable output arguments, command preview, logs, cancellation, downloads, and iOS sharing. Media is processed in browser memory; the Python server only serves app files. No media uploads or cloud transcoding.

## Workspace / GitHub Codespaces

Open this repo with **Code → Codespaces → Create codespace on main**. The dev container downloads pinned FFmpeg assets and starts the header-enabled server. Open port **8000** in a full browser tab using its forwarded HTTPS URL. Keep port visibility **private**. A Codespace is not created automatically and GitHub compute usage may apply when you create one.

In Codex, select this repository when creating a repository-backed workspace/environment. A cloned repo in this running cloud workspace does not automatically change the workspace configuration in the product.

## Local / a-Shell

```sh
python3 scripts/fetch_assets.py
python3 serve.py
```

Open http://localhost:8000 on the same device. For a-Shell, keep the server available while Safari loads the engine; iOS can suspend background apps. Loading as file:// or in Quick Look cannot supply the isolation headers required by this threaded core. Plain LAN HTTP from another device is not a secure context; use trusted HTTPS. The server binds to loopback by default; Codespaces uses `--bind 0.0.0.0` inside the container.

## Studio dashboard

Responsive editing dashboard with source preview and playhead, drag/drop, trim markers, aspect/pixel crops and crop position sliders, rotation/flip, scaling methods, FPS, denoise algorithms/strength, temporal window, sharpening, deinterlacing, color controls/looks, audio gain/channels/sample rate/fades/normalization, x264/x265/VP8, bitrate or quality control, metadata stripping, custom arguments, command copying, named downloads, settings saved in browser storage, quick presets, cancellation, and source/result playback. Source preview is unfiltered; use the **10-second test** to inspect a real render. The entire input is still loaded for tests, so a short trim does not eliminate source memory costs.

Select **Run with → a-Shell hardware H.264 / HEVC** to generate a native VideoToolbox MP4 command. Source folder access can use a path or an a-Shell bookmark (`jump`). Direct a-Shell and Shortcuts launch links, plus copy-command, are included. Native encoding uses bitrate, not CRF. The generated command is executed in a-Shell; no native output/progress automatically appears in Safari. Existing bookmark permissions are reused.

See [a-Shell handoff](docs/ASHELL-HANDOFF.md) and [capability roadmap](docs/CAPABILITIES.md).

## Encoding and cleanup

MP4 uses software x264. WebM uses VP8/Vorbis; MP3 and WAV extract audio. Visual controls build the filter and encoding chain shown in the command preview. Cleanup choices include HQDN3D, NLMeans, adaptive temporal averaging, and combined NLMeans/temporal. Stream copy bypasses filters and encoding settings, requires compatible codecs/container, and trims can land on keyframes. Reset settings restores neutral color and default encoding options. Custom mode replaces visual output settings: enter options only, without `ffmpeg`, `-i`, or filenames. Start and duration remain active. One input and one output are managed. Filters unavailable in the core or incompatible codec/container combinations fail with details in the log. Custom arguments are passed directly to FFmpeg, never a shell.

Example output arguments:

```text
-vf "hqdn3d=2:1.5:3:2.25" -c:v libx264 -preset ultrafast -crf 23 -pix_fmt yuv420p -c:a aac -b:a 128k -movflags +faststart
```

For low-light footage, begin with a short sample. Denoising can soften faces; temporal filtering can introduce trails. Upscaling does not recover missing detail. Keep original recordings. Native a-Shell FFmpeg with VideoToolbox can be better for long HEVC jobs; this WASM core does not expose Apple's hardware encoders. Large media may exceed Safari memory. Progress is approximate, particularly for trims. No offline service worker is included.

## Engine versions and licensing

The setup script downloads `@ffmpeg/ffmpeg` **0.11.6** and threaded `@ffmpeg/core` **0.11.0** from unpkg. This legacy API matches the `createFFmpeg` workflow used in the original iPhone experiment. Engine files are ignored by Git, including the large WASM binary. The original attachments were not available in this new workspace; this is a reconstruction from the conversation, not an exact restoration of the earlier zip.

Upstream: https://github.com/ffmpegwasm/ffmpeg.wasm and https://github.com/ffmpegwasm/ffmpeg.wasm-core. These are older releases; assess updates before exposing the app to untrusted media. FFmpeg and its linked libraries carry their own licenses, including GPL components; downloading them does not change those terms. No project license is assigned here.

## Development checks

```sh
node --check web/app.js
python3 -m py_compile serve.py scripts/fetch_assets.py
python3 tests/check_commands.py
```

Browser execution and iPhone cross-app checks are still needed. Command generation, DOM references, quoting, URL encoding, bookmark handling, and native hardware targets are checked. System FFmpeg accepts the generated combined crop/noise/color/audio filter chains; that is not a bundled WASM codec execution test. The command checks require Node and a system ffmpeg executable. Server isolation headers and WASM MIME type were checked.
