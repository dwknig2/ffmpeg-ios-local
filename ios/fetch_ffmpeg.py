"""Fetch the qualified, pinned FFmpegKitNext iOS XCFramework package."""
from hashlib import sha256
from pathlib import Path, PurePosixPath
import plistlib
import shutil
import tarfile
import tempfile


ROOT = Path(__file__).resolve().parent
FRAMEWORKS = ROOT / 'Vendor' / 'Frameworks'
PACKAGE = ROOT / 'Dependencies' / 'FFmpegKitNext-FFmpeg-9.1-iOS.tar.gz'
ASSET_SHA256 = 'c565835d5291ea660a70fc9cade55cf56bbdc0954df4ee06af93a698eaf12a98'
FRAMEWORK_NAMES = (
    'ffmpegkit', 'libavcodec', 'libavdevice', 'libavfilter', 'libavformat',
    'libavutil', 'libswresample', 'libswscale',
)


def safe_extract(archive: tarfile.TarFile, destination: Path) -> None:
    members = archive.getmembers()
    for member in members:
        path = PurePosixPath(member.name)
        if path.is_absolute() or '..' in path.parts:
            raise SystemExit(f'Unsafe path in FFmpeg package: {member.name}')
    archive.extractall(destination, members=members, filter='data')


if not PACKAGE.is_file():
    raise SystemExit(f'Qualified FFmpeg framework package is missing: {PACKAGE}')
digest = sha256(PACKAGE.read_bytes()).hexdigest()
if digest != ASSET_SHA256:
    raise SystemExit(f'FFmpeg package checksum mismatch: {digest}')

with tempfile.TemporaryDirectory(prefix='localcut-ffmpeg-') as temporary:
    temporary = Path(temporary)
    extracted = temporary / 'extracted'
    extracted.mkdir()
    with tarfile.open(PACKAGE, 'r:gz') as archive:
        safe_extract(archive, extracted)

    candidate_roots = list(extracted.glob('ffmpeg-9.1-candidate'))
    if len(candidate_roots) != 1:
        raise SystemExit('Expected one FFmpeg 9.1 candidate directory in the release package.')
    candidate = candidate_roots[0]
    FRAMEWORKS.mkdir(parents=True, exist_ok=True)
    for name in FRAMEWORK_NAMES:
        source = candidate / f'{name}.xcframework'
        if not source.is_dir():
            raise SystemExit(f'Missing qualified framework: {source.name}')
        metadata = plistlib.loads((source / 'Info.plist').read_bytes())
        libraries = metadata['AvailableLibraries']
        if not any(x['SupportedPlatform'] == 'ios' and x.get('SupportedPlatformVariant') is None and 'arm64' in x['SupportedArchitectures'] for x in libraries):
            raise SystemExit(f'{source.name} has no arm64 iOS device slice.')
        if not any(x['SupportedPlatform'] == 'ios' and x.get('SupportedPlatformVariant') == 'simulator' and 'arm64' in x['SupportedArchitectures'] for x in libraries):
            raise SystemExit(f'{source.name} has no arm64 iOS simulator slice.')
        destination = FRAMEWORKS / source.name
        if destination.exists():
            shutil.rmtree(destination)
        shutil.copytree(source, destination, symlinks=True)
        print('Prepared', source.name)

print('Prepared qualified FFmpegKitNext with upstream FFmpeg 9.1; SHA-256', digest)
