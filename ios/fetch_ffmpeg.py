"""Fetch pinned FFmpegKit full-GPL XCFrameworks; preserve all upstream licenses."""
from pathlib import Path
import subprocess, shutil, plistlib

ROOT = Path(__file__).resolve().parent
REVISION = '8006263515e85a382052fd6388ed57b6a019811c'
REPOSITORY = 'https://github.com/NooruddinLakhani/ffmpeg-kit-ios-full-gpl.git'
checkout = ROOT / 'Vendor' / 'ffmpeg-source'
frameworks = ROOT / 'Vendor' / 'Frameworks'
checkout.mkdir(parents=True, exist_ok=True)
if not (checkout / '.git').exists():
    subprocess.run(['git', 'init', str(checkout)], check=True)
    subprocess.run(['git', '-C', str(checkout), 'remote', 'add', 'origin', REPOSITORY], check=True)
subprocess.run(['git', '-C', str(checkout), 'fetch', '--depth', '1', 'origin', REVISION], check=True)
subprocess.run(['git', '-C', str(checkout), 'checkout', '--detach', REVISION], check=True)
source = checkout / 'ffmpeg-kit-ios-full-gpl' / '6.0-80adc'
frameworks.mkdir(parents=True, exist_ok=True)
for name in ['ffmpegkit','libavcodec','libavdevice','libavfilter','libavformat','libavutil','libswresample','libswscale']:
    original = source / (name + '.xcframework')
    info = plistlib.loads((original / 'Info.plist').read_bytes())
    assert any(lib['SupportedPlatform'] == 'ios' and lib.get('SupportedPlatformVariant') == 'simulator' for lib in info['AvailableLibraries'])
    target = frameworks / original.name
    if target.exists(): shutil.rmtree(target)
    shutil.copytree(original, target, symlinks=True)
    print('Prepared', name)
print('Pinned full-GPL framework revision:', REVISION)
