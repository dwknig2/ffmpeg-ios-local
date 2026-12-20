"""List Mach-O load commands and retained licenses for both native slices."""
import hashlib
import json
import re
import struct
import sys
import tarfile
from pathlib import Path


def linked(data):
    if data[:4] == bytes.fromhex("cafebabe"):
        count, cpu, _, offset, length = struct.unpack_from(">5I", data, 4)
        if count != 1 or cpu != 0x100000c or offset + length > len(data):
            raise ValueError("Unexpected architecture table")
        data = data[offset:offset+length]
    magic, cpu, _, _, count, size = struct.unpack_from("<6I", data)
    if magic != 0xfeedfacf or cpu != 0x100000c or 32 + size > len(data):
        raise ValueError("Expected a thin ARM64 framework")
    pos = 32
    names = []
    for _ in range(count):
        cmd, length = struct.unpack_from("<II", data, pos)
        if length < 8 or pos + length > 32 + size:
            raise ValueError("Invalid Mach-O command")
        if cmd & 0x7fffffff in (0xc, 0x18, 0x1f, 0x20, 0x23):
            start = pos + struct.unpack_from("<I", data, pos + 8)[0]
            names.append(data[start:data.index(b"\0", start, pos+length)].decode())
        pos += length
    return sorted(names)


def inventory(path):
    binaries, licenses, options = {}, {}, {}
    with tarfile.open(path, "r:gz") as archive:
        for item in archive:
            if not item.isfile():
                continue
            parts = Path(item.name).parts
            if len(parts) != 5 or not parts[-2].endswith(".framework"):
                continue
            name, platform = parts[-2][:-10], parts[-3]
            data = archive.extractfile(item).read()
            sha = hashlib.sha256(data).hexdigest()
            if parts[-1] == name:
                binaries[platform + "/" + name] = dict(sha256=sha, linked=linked(data))
                if name == "libavcodec":
                    config = re.search(rb"--cross-prefix=[^\x00]+", data)[0].decode()
                    options[platform] = sorted(re.findall(r"--enable-[^ ]+", config))
            elif parts[-1].startswith("LICENSE"):
                licenses["/".join(parts[-3:])] = sha
    if len(binaries) != 16 or len(options) != 2:
        raise ValueError("Incomplete package")
    for platform, flags in options.items():
        for flag in ("--enable-libx264", "--enable-libx265", "--enable-gpl"):
            if flag not in flags:
                raise ValueError((platform, flag))
    return dict(binaries=binaries, licenses=licenses, enabled=options)


if __name__ == "__main__":
    print(json.dumps(inventory(sys.argv[1]), sort_keys=True, indent=2))
