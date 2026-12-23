#!/usr/bin/env python3
"""Verify the unsigned device package; does not establish device runtime acceptance."""
import hashlib
import json
import pathlib
import plistlib
import re
import struct
import sys
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]


def digest(stream):
    value = hashlib.sha256()
    for block in iter(lambda: stream.read(1024 * 1024), b''):
        value.update(block)
    return value.hexdigest()


def verify_deployment(executable):
    commands, total = struct.unpack_from('<II', executable, 16)
    offset = 32
    versions = []
    for _ in range(commands):
        cmd, size = struct.unpack_from('<II', executable, offset)
        assert size >= 8 and offset + size <= 32 + total <= len(executable)
        if cmd == 0x32:  # LC_BUILD_VERSION in the app, independent of vendor frameworks
            assert size >= 24
            versions.append(struct.unpack_from('<III', executable, offset + 8))
        offset += size
    assert offset == 32 + total and len(versions) == 1
    platform, minimum, sdk = versions[0]
    assert platform == 2 and minimum == 27 << 16 and sdk >> 16 == 27, versions
    return f'{sdk >> 16}.{sdk >> 8 & 255}'


def verify(path):
    project = (ROOT / 'ios/project.yml').read_text()
    expected = {key: re.search(key + r": '([^']+)'", project)[1]
                for key in ['MARKETING_VERSION', 'CURRENT_PROJECT_VERSION']}
    inventory = json.loads((ROOT / 'docs/FFMPEG-SOURCES.cdx.json').read_text())
    with zipfile.ZipFile(path) as ipa:
        assert ipa.testzip() is None, 'ZIP CRC failure'
        prefix = 'Payload/LocalCut.app/'
        info = plistlib.loads(ipa.read(prefix + 'Info.plist'))
        assert info['CFBundleShortVersionString'] == expected['MARKETING_VERSION']
        assert info['CFBundleVersion'] == expected['CURRENT_PROJECT_VERSION']
        assert info['MinimumOSVersion'] == '27.0', 'Expected iOS 27.0 minimum'
        assert info['CFBundleSupportedPlatforms'] == ['iPhoneOS']
        executable = ipa.read(prefix + info['CFBundleExecutable'])
        magic, cpu = struct.unpack_from('<II', executable)
        assert (magic, cpu) == (0xFEEDFACF, 0x0100000C), 'Expected thin ARM64 Mach-O'
        sdk = verify_deployment(executable)
        if int(info['CFBundleVersion'].split('.')[0]) >= 29:
            sample = 'variable22.mp4'
            assert ipa.read(prefix + sample) == (ROOT / 'ios/LocalCutTests/Fixtures' / sample).read_bytes()
            for marker in [b'developmentControls', b'enableNativeWriter', b'Ready for native validation',
                           b'AVC \xc2\xb7 known range failure', b'Processing Reports']:
                assert marker in executable, f'Missing development component {marker}'
        if int(info['CFBundleVersion'].split('.')[0]) >= 30:
            for marker in [b'localRestoration', b'Vision flow + Metal', b'Adaptive block motion',
                           b'VideoToolbox interpolation', b'kernel void warp', b'VTFrameRateConversionConfiguration',
                           b'Evaluate four fixed requests', b'Share frame origins']:
                assert marker in executable, f'Missing Build 30 capability {marker}'
        scenes = info['UIApplicationSceneManifest']['UISceneConfigurations']
        for role, delegate in [('UIWindowSceneSessionRoleApplication', '.StudioSceneDelegate'),
                               ('UIWindowSceneSessionRoleExternalDisplayNonInteractive', '.ExternalSceneDelegate')]:
            assert scenes[role][0]['UISceneDelegateClassName'].endswith(delegate)
        checked = {}
        for component in inventory['components']:
            name = component['name']
            if not name.endswith('.framework'):
                continue
            binary = name.removesuffix('.framework')
            with ipa.open(prefix + 'Frameworks/' + name + '/' + binary) as stream:
                actual = digest(stream)
            expected_hash = next(h['content'] for h in component['hashes'] if h['alg'] == 'SHA-256')
            assert actual == expected_hash, f'{name} differs from dependency inventory'
            checked[name] = actual
        assert len(checked) == 8
        for notice in ['FFmpeg-PROVENANCE.txt', 'FFmpegKitNext-GPL-3.0.txt', 'LICENSE.X264', 'LICENSE.X265']:
            assert any(n.endswith('/' + notice) for n in ipa.namelist()), notice
    with open(path, 'rb') as stream:
        sha256 = digest(stream)
    return {'version': info['CFBundleShortVersionString'], 'build': info['CFBundleVersion'],
            'minimum': info['MinimumOSVersion'], 'sdk': sdk, 'architecture': 'arm64', 'scenes': 'primary and external', 'ipa_sha256': sha256,
            'frameworks': checked}


if __name__ == '__main__':
    print(json.dumps(verify(sys.argv[1]), indent=2))
