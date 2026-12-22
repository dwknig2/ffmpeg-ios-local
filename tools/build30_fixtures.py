"""Recreate the native benchmark's luma oracle and package unchanged AVC attachments."""
from hashlib import sha256
from pathlib import Path
from struct import pack, unpack_from
from zipfile import ZipFile, ZipInfo
from zlib import compress, crc32

ROOT = Path(__file__).resolve().parents[1]
TARGET = ROOT / "docs/fixtures/LocalCut-30.zip"
ANCHORS = [0, 2, 5, 7, 10, 12, 15, 18, 24, 26, 29]
W, H = 320, 192


def pixel(x, y, n):
    u = x - 4*n
    noise = (31*x + 13*y + 7*n) % 11 - 5
    value = 38 + ((u+512)//12 + y//16) % 2 * 16
    if 20 <= u < 100 and 35 <= y < 144:
        value = 94 + ((u+y)//5) % 2 * 30
    if 119 <= x < 139:
        value = 23
    if n >= 16:
        value = 210 - value//3
    return value + noise


def chunk(tag, data):
    return pack(">I", len(data)) + tag + data + pack(">I", crc32(tag + data))


def png(n):
    pixels = b"".join(b"\0" + bytes(pixel(x, y, n) for x in range(W)) for y in range(H))
    header = pack(">IIBBBBB", W, H, 8, 0, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) +
            chunk(b"IDAT", compress(pixels, 9)) + chunk(b"IEND", b""))


def verify_movie(data, expected):
    """These two AVC fixtures have a single track, no reorder and v0 timing boxes."""
    assert b"ctts" not in data

    def read(tag, offset, fmt):
        pos = data.index(tag)
        assert data[pos+4] == 0
        return unpack_from(">" + fmt, data, pos+offset)

    movie_hz, length = read(b"mvhd", 16, "II")
    media_hz, media_end = read(b"mdhd", 16, "II")
    assert movie_hz == length > 0 and media_hz > 0
    assert read(b"elst", 8, "IIiI") == (1, length, 0, 65536)
    pts, cursor = [], 0
    for i in range(read(b"stts", 8, "I")[0]):
        count, delta = read(b"stts", 12+8*i, "II")
        assert 0 < count <= 30 and delta > 0
        for _ in range(count):
            pts.append(cursor)
            cursor += delta
    assert cursor == media_end >= media_hz > pts[-1]
    assert [30*t for t in pts] == [media_hz*n for n in expected]


def build():
    entries = {f"truth/{n:02}.png": png(n) for n in range(30)}
    entries["positions.csv"] = ("tick,timescale,observed\n" + "".join(
        f"{i},30,{int(i in ANCHORS)}\n" for i in range(30))).encode()
    entries["README.txt"] = b"""Use Files to import lowlight-vfr.mp4. Choose Apple video only, AVC quality,
CFR 30/1, gap 125 ms. Compare against lowlight-30.mp4. Both are lossy Apple
AVAssetWriter encodes. Raw truth PNGs store unscaled Y codes before encoding.
The benchmark button uses the raw frames. Chroma is neutral at 128.
Expect 11 captures and 19 holds for duplication. For synthesis expect
11 captures, 12 generated and 7 holds (two across the cut, five in the gap).
variable22.mp4 is the built-in example. At 24/1 expect 21 captures and
three generated frames with blending. rotated22.mp4 tests writer rejection.
"""
    for name in ("variable22.mp4", "rotated22.mp4"):
        entries[name] = (ROOT / "ios/LocalCutTests/Fixtures" / name).read_bytes()
    for name in ("lowlight-30.mp4", "lowlight-vfr.mp4"):
        entries[name] = (TARGET.parent / "build30" / name).read_bytes()
    verify_movie(entries["lowlight-30.mp4"], range(30))
    verify_movie(entries["lowlight-vfr.mp4"], ANCHORS)
    entries["SHA256SUMS.txt"] = "".join(
        f"{sha256(data).hexdigest()}  {name}\n" for name, data in entries.items()).encode()
    with ZipFile(TARGET, "w") as archive:
        for name, data in entries.items():
            archive.writestr(ZipInfo(name), data)
    with ZipFile(TARGET) as archive:
        assert archive.testzip() is None
        assert all(archive.read(k) == v for k, v in entries.items())
    print(sha256(TARGET.read_bytes()).hexdigest(), TARGET.name)


if __name__ == "__main__":
    build()
