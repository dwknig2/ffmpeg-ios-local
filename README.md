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

## Encoding and cleanup

MP4 uses software x264. WebM uses VP8/Vorbis; MP3 and WAV extract audio. Visual controls include CRF, width, frame rate, thread count, encoding preset, audio settings, rotation, stream copy, brightness, contrast, gamma, saturation, and mild/medium hqdn3d. Stream copy bypasses filters and encoding settings, requires compatible codecs/container, and trims can land on keyframes. Reset settings restores neutral color and default encoding options. Custom mode replaces visual output settings: enter options only, without `ffmpeg`, `-i`, or filenames. Start and duration remain active. One input and one output are managed. Filters unavailable in the core or incompatible codec/container combinations fail with details in the log. Custom arguments are passed directly to FFmpeg, never a shell.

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
```

Browser execution and iPhone device checks are still needed for this reconstructed version. Server assets/headers and JavaScript/Python syntax were checked when creating the repo.
