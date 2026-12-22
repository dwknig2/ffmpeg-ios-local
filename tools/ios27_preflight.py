"""Select a matching iPhone simulator and require the iOS 27 build toolchain."""
import json
import os
import re
import subprocess
from pathlib import Path


def run(*args):
    return subprocess.check_output(args, text=True).strip()


def select(devices, sdk):
    options = []
    for runtime, group in devices.items():
        match = re.fullmatch(r"com.apple.CoreSimulator.SimRuntime.iOS-27-(\d+)(?:-\d+)?", runtime)
        if match and int(match[1]) <= int(sdk.split('.')[1]):
            for d in group:
                if d.get("isAvailable", False) and d["name"].startswith("iPhone"):
                    options.append((int(match[1]), "Duo" not in d["name"], d["name"], d["udid"]))
    if not options:
        raise SystemExit("No compatible iOS 27 iPhone simulator installed")
    return max(options)


if __name__ == "__main__":
    version = run("xcodebuild", "-version")
    print(version)
    if not version.startswith("Xcode 27."):
        raise SystemExit("Select Xcode 27")
    for platform in ("iphoneos", "iphonesimulator"):
        sdk = run("xcrun", "--sdk", platform, "--show-sdk-version")
        print(platform, sdk)
        if not sdk.startswith("27.") or int(sdk.split('.')[1]) < 2:
            raise SystemExit("Build with SDK 27.2+ and deploy to 27.0")
    devices = json.loads(run("xcrun", "simctl", "list", "devices", "available", "-j"))["devices"]
    minor, _, name, udid = select(devices, sdk)
    print(f"{name} · iOS 27.{minor} · {udid}")
    with open(os.environ["GITHUB_ENV"], "a") as env:
        print(f"SIMULATOR_ID={udid}", file=env)
        print(f"IOS_SIMULATOR_DESTINATION=platform=iOS Simulator,id={udid}", file=env)
    root = Path(run("xcrun", "--sdk", "iphoneos", "--show-sdk-path")) / "System/Library/Frameworks"
    for framework in ("AVFoundation","CoreMedia","CoreVideo","VideoToolbox","Vision","Metal","MetalPerformanceShaders","FoundationModels"):
        if not (root / (framework + ".framework")).is_dir():
            raise SystemExit(f"Missing {framework}")
        print("SDK framework:", framework)

    for platform in ("iphoneos", "iphonesimulator"):
        frameworks = Path(run("xcrun", "--sdk", platform, "--show-sdk-path")) / "System/Library/Frameworks"
        headers = frameworks / "VideoToolbox.framework/Headers"
        for path in sorted(headers.glob("*FrameRateConversion*.h")):
            print(platform, path.name)
            for line in path.read_text().splitlines():
                if line.startswith(("#if", "@interface", "API_AVAILABLE", "API_UNAVAILABLE")):
                    print(line)
