"""Package existing offline fixture bytes for Files import without transcoding."""
from hashlib import sha256
from pathlib import Path
from zipfile import ZipFile, ZipInfo

root = Path(__file__).resolve().parents[1]
fixtures = root / "ios/LocalCutTests/Fixtures"
target = root / "docs/fixtures/LocalCut-29.zip"
names = ("main24.mp4", "delayed22.mov", "fractional22.mp4", "variable22.mp4",
         "main1027.mp4", "pq27.mp4", "hlg27.mp4", "full27.mp4", "rotated22.mp4", "untagged22.mp4")
target.parent.mkdir(exist_ok=True)
with ZipFile(target, "w") as bundle:
    manifest = []
    for name in names:
        data = (fixtures / name).read_bytes()
        bundle.writestr(ZipInfo(name), data)
        manifest.append(f"{sha256(data).hexdigest()}  {name}\n")
    bundle.writestr(ZipInfo("SHA256SUMS.txt"), "".join(manifest))
with ZipFile(target) as bundle:
    assert bundle.testzip() is None
    for name in names:
        assert bundle.read(name) == (fixtures / name).read_bytes()
print(sha256(target.read_bytes()).hexdigest(), target.name)
