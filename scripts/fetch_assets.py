"""Fetch pinned legacy FFmpeg assets. No media files or credentials involved."""
from pathlib import Path
from urllib.request import urlopen

root = Path(__file__).resolve().parents[1] / 'web' / 'vendor'
root.mkdir(parents=True, exist_ok=True)
assets = {
    'ffmpeg.min.js': 'https://unpkg.com/@ffmpeg/ffmpeg@0.11.6/dist/ffmpeg.min.js',
    **{name: 'https://unpkg.com/@ffmpeg/core@0.11.0/dist/' + name for name in (
        'ffmpeg-core.js', 'ffmpeg-core.wasm', 'ffmpeg-core.worker.js')},
}
for name, url in assets.items():
    target = root / name
    if target.is_file() and target.stat().st_size:
        print('Already present:', name)
        continue
    temporary = target.with_suffix(target.suffix + '.part')
    try:
        with urlopen(url, timeout=120) as response, temporary.open('wb') as output:
            while chunk := response.read(1024 * 1024):
                output.write(chunk)
        temporary.replace(target)
        print('Downloaded:', name)
    finally:
        temporary.unlink(missing_ok=True)
