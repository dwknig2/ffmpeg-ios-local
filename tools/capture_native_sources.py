"""Capture native sources from the actual qualification checkouts, never credentials or build logs."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tarfile
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
PINS = {"ffmpeg-kit-next": "9f04bf1e3c97def70b98e198cb80a57b43ef5b45",
        "ffmpeg": "74e4393595cf2b5857f0da925c4e0dd74ea306e5",
        "x264": "b35605ace3ddf7c1a5d67a2eb553f034aef41d55",
        "x265": "e444744c03978c1fb4e037168967020cf2648427"}


def git(repo, *args):
    return subprocess.check_output(["git", "-C", str(repo), *args])


def digest(path):
    with path.open("rb") as f:
        value = hashlib.sha256()
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            value.update(chunk)
        return value.hexdigest()


def capture(wrapper, output):
    with TemporaryDirectory() as temp:
        folder = Path(temp)
        for name, pin in PINS.items():
            tree = wrapper if name == "ffmpeg-kit-next" else wrapper / "src" / name
            if git(tree, "rev-parse", "HEAD").decode().strip() != pin:
                raise ValueError(f"{name} source drift")
            archive = folder / (name + ".tar")
            git(tree, "archive", "--prefix=" + name + "/", "-o", str(archive), pin)
            with tarfile.open(archive) as tf:
                if not tf.getmembers() or any(".git" in Path(m.name).parts for m in tf):
                    raise ValueError(f"Invalid source archive for {name}")
            # Includes the wrapper compatibility patches and edits the build scripts made.
            diff = git(tree, "diff", "--binary", "HEAD", "--")
            if diff:
                (folder / (name + ".patch")).write_bytes(diff)
        for item in ["ios/enable_probe_cancellation.py", "ios/enable_x265_multilib.py",
                     ".github/workflows/ios-ipa.yml", "docs/LCUT-011.md", "ios/project.yml",
                     "ios/fetch_ffmpeg.py", "tools/capture_native_sources.py"]:
            (folder / Path(item).name).write_bytes((ROOT / item).read_bytes())
        # Include application code and license notices at the same checkout.
        git(ROOT, "archive", "-o", str(folder / "LocalCut.tar"), "HEAD",
            "ios/LocalCut", "ios/LocalCutTests", "ios/LocalCutUITests", "ios/project.yml",
            "ios/fetch_ffmpeg.py", "ios/README.md", "fastlane")
        manifest = {"commits": PINS, "app": git(ROOT, "rev-parse", "HEAD").decode().strip(),
                    "sha256": {p.name: digest(p) for p in sorted(folder.iterdir())}}
        (folder / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
        with tarfile.open(output, "w:gz") as tf:
            for path in sorted(folder.iterdir()):
                tf.add(path, arcname=path.name)
        print(json.dumps(manifest, indent=2))
        print(digest(output), output)


if __name__ == "__main__":
    capture(Path(sys.argv[1]).resolve(), Path(sys.argv[2]))
