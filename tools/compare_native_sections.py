"""Compare file-backed Mach-O sections in two trusted LCUT-011 archives, without extraction."""
import hashlib
import json
import struct
import sys
import tarfile
from pathlib import Path

from native_inventory import linked


def sha(data):
    return hashlib.sha256(data).hexdigest()


def inspect(data):
    linked(data)  # Require the same validated single ARM64 slice as the inventory.
    if data[:4] == bytes.fromhex("cafebabe"):
        offset, length = struct.unpack_from(">II", data, 16)
        data = data[offset:offset + length]
    sections = {}
    commands, size = struct.unpack_from("<II", data, 16)
    pos = 32
    for _ in range(commands):
        cmd, length = struct.unpack_from("<II", data, pos)
        if cmd == 0x19:  # LC_SEGMENT_64
            count, = struct.unpack_from("<I", data, pos + 64)
            if 72 + 80 * count > length:
                raise ValueError("Truncated section table")
            for i in range(count):
                start = pos + 72 + 80 * i
                sect, seg, _, extent, offset = struct.unpack_from("<16s16sQQI", data, start)
                flags, = struct.unpack_from("<I", data, start + 64)
                if flags & 255 in (1, 12, 18):  # Zero-fill, no file contents.
                    continue
                name = ",".join(x.rstrip(b"\0").decode("ascii") for x in (seg, sect))
                if name in sections or offset + extent > len(data):
                    raise ValueError("Ambiguous or incomplete section")
                sections[name] = data[offset:offset + extent]
        pos += length
    if pos != 32 + size or "__TEXT,__text" not in sections:
        raise ValueError("Missing code or invalid commands")
    return sections


def read(path):
    result = {}
    with tarfile.open(path) as tar:
        for member in tar:
            parts = Path(member.name).parts
            if (len(parts) != 5 or not member.isfile()
                    or parts[-2] != parts[-1] + ".framework"):
                continue
            key = parts[-3] + "/" + parts[-1]
            if key in result:
                raise ValueError("Duplicate platform executable")
            result[key] = inspect(tar.extractfile(member).read())
    if len(result) != 16:
        raise ValueError("Expected both sets of eight frameworks")
    return result


def byte_differences(a, b):
    if len(a) != len(b):
        return None
    return 0 if a == b else sum(x != y for x, y in zip(a, b))


def compare(installed, rebuild):
    a, b = read(installed), read(rebuild)
    if a.keys() != b.keys():
        raise ValueError("Platform sets differ")
    differences = {}
    for key in a:
        names = a[key].keys() | b[key].keys()
        differences[key] = {
            "sections": len(names),
            "different": sorted(n for n in names if a[key].get(n) != b[key].get(n)),
            "installed_text": sha(a[key]["__TEXT,__text"]),
            "rebuilt_text": sha(b[key]["__TEXT,__text"]),
            "text_byte_differences": byte_differences(a[key]["__TEXT,__text"], b[key]["__TEXT,__text"]),
            "cstring_matches_after_date_substitution": (
                a[key]["__TEXT,__cstring"].replace(b"20261219", b"20261220") == b[key]["__TEXT,__cstring"]
            ),
        }
    return {"installed_archive": sha(Path(installed).read_bytes()),
            "rebuilt_archive": sha(Path(rebuild).read_bytes()), "frameworks": differences}


if __name__ == "__main__":
    print(json.dumps(compare(*sys.argv[1:]), indent=2, sort_keys=True))
