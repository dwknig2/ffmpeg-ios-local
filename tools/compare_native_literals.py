"""Classify differing ARM64 __text words in the pinned LCUT-011 archive pair.

This is a structural comparison. No control-flow analysis, normalization of
binaries, claims of source correspondence or execution equivalence.
"""
import json
import struct
import sys
from collections import Counter
from pathlib import Path
from compare_native_sections import read, sha

PINS = json.loads((Path(__file__).resolve().parents[1] / "docs/LCUT-011-SECTIONS.json").read_text())


def word(data, offset):
    if not 0 <= offset <= len(data) - 4:
        raise ValueError("Word outside section")
    return struct.unpack_from("<I", data, offset)[0]


def date_at(data, offset):
    lo, hi = word(data, offset), word(data, offset + 4)
    if lo & 0xffe0001f != 0x52800008 or hi & 0xffe0001f != 0x72a00008:
        raise ValueError("Expected MOVZ / MOVK W8 pair")
    return (lo >> 5 & 65535) | ((hi >> 5 & 65535) << 16)


def inspect(name, a, b):
    if len(a) != len(b) or len(a) % 4:
        raise ValueError("Expected matching ARM64 word counts")
    changed = {i for i in range(0, len(a), 4) if a[i:i+4] != b[i:i+4]}
    if name.endswith("/ffmpegkit"):
        if len(changed) != 1:
            raise ValueError("Unexpected wrapper changes")
        offset = changed.pop()
        return dict(offset=offset, immediates=[date_at(d, offset) for d in (a, b)])
    loads = set()
    targets = [set(), set()]
    for off in changed:
        x, y = word(a, off), word(b, off)
        if x >> 24 != 0x18 or x & 0xff00001f != y & 0xff00001f:
            continue
        # LDR Wt, label. Sign-extend imm19 before scaling by four bytes.
        pair = [off + 4 * (((w >> 5 & 0x7ffff) ^ 0x40000) - 0x40000) for w in (x, y)]
        if word(a, pair[0]) != word(b, pair[1]):
            raise ValueError("Referenced 32-bit values differ")
        loads.add(off)
        for seen, target in zip(targets, pair):
            seen.add(target)
    remaining = changed - loads
    if not remaining <= targets[0] & targets[1]:
        raise ValueError("Unclassified word")
    if Counter(word(a, i) for i in remaining) != Counter(word(b, i) for i in remaining):
        raise ValueError("Literal multisets differ")
    return dict(changed_ldr_targets_with_equal_values=len(loads), permuted_literal_words=len(remaining))


def audit(installed, rebuild):
    for path, key in [(installed, "installed_archive"), (rebuild, "rebuilt_archive")]:
        if sha(Path(path).read_bytes()) != PINS[key]:
            raise ValueError("Wrong archive for this comparison")
    a, b = read(installed), read(rebuild)
    if a.keys() != b.keys() or a.keys() != PINS["frameworks"].keys():
        raise ValueError("Framework sets differ")
    result = {}
    for k in sorted(a):
        x, y = a[k]["__TEXT,__text"], b[k]["__TEXT,__text"]
        if x != y:
            result[k] = inspect(k, x, y)
    return result


if __name__ == "__main__":
    print(json.dumps(audit(*sys.argv[1:]), indent=2))
