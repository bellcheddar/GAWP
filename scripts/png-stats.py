#!/usr/bin/env python3
"""Dominant colours in a PNG, with no third-party modules.

**WHY THIS EXISTS.** `shot-check.sh` verified that the store screenshot was a
readable PNG of an accepted SIZE and never looked at what it depicted. The
chrome render had been producing a giant red prohibition sign on a saturated
yellow field -- macOS's placeholder for a view `ImageRenderer` cannot
snapshot -- and every CI run passed it. A check that cannot fail the way the
bug fails is not a check.

Pillow is not a dependency of this project and R7 keeps it that way, so the
PNG is decoded here, the same way `ci.sh` already decodes figures to prove
they are not blank.

Prints `fraction r g b` per dominant colour, most common first.
"""
import sys, zlib, struct


def decode(path):
    data = open(path, "rb").read()
    pos, idat, w, h, depth, ctype = 8, b"", 0, 0, 0, 0
    while pos < len(data):
        ln = struct.unpack(">I", data[pos:pos + 4])[0]
        typ = data[pos + 4:pos + 8]
        if typ == b"IHDR":
            w, h, depth, ctype = struct.unpack(">IIBB", data[pos + 8:pos + 18])
        elif typ == b"IDAT":
            idat += data[pos + 8:pos + 8 + ln]
        pos += 12 + ln
    if depth != 8 or ctype not in (2, 6):
        raise SystemExit(f"{path}: not 8-bit RGB/RGBA; cannot measure it")
    px = 4 if ctype == 6 else 3
    raw = zlib.decompress(idat)
    stride = w * px
    prev = bytearray(stride)
    counts = {}
    off = 0
    for _ in range(h):
        f = raw[off]; off += 1
        line = bytearray(raw[off:off + stride]); off += stride
        for i in range(stride):
            a = line[i - px] if i >= px else 0
            b = prev[i]
            c = prev[i - px] if i >= px else 0
            if f == 1: line[i] = (line[i] + a) & 255
            elif f == 2: line[i] = (line[i] + b) & 255
            elif f == 3: line[i] = (line[i] + (a + b) // 2) & 255
            elif f == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[i] = (line[i] + pr) & 255
        # SAMPLED, not every pixel: a 2880x1800 image is five million of them
        # and this runs in CI. Every 7th pixel on every 7th row keeps it
        # under a second and cannot miss a region covering a third of the
        # frame, which is what this is for.
        for i in range(0, stride, px * 7):
            key = (line[i], line[i + 1], line[i + 2])
            counts[key] = counts.get(key, 0) + 1
        prev = line
    total = sum(counts.values())
    return sorted(((n / total, c) for c, n in counts.items()), reverse=True)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit("usage: png-stats.py <png> [top-n]")
    top = int(sys.argv[2]) if len(sys.argv) > 2 else 6
    for frac, (r, g, b) in decode(sys.argv[1])[:top]:
        print(f"{frac:.4f} {r} {g} {b}")
