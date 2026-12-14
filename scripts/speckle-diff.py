#!/usr/bin/env python3
"""How much scattered darkness one render lost or gained against another.

    scripts/speckle-diff.py before.png after.png

**THIS IS A COMPARISON, NOT A SCORE.** Two attempts were made at an
absolute speckle metric and both were wrong in a way that took a day to
see. The first counted small dark regions over the whole page and scored
three different renders at 113, 108 and 121 — most of what it found was
the SCALE BAR and the legend's type, which are identical in every render,
so it reported that a real fix had changed nothing. The second measured
only marks sitting on lit surface, and saw 5 of the 1,180 regions a
pixel-by-pixel diff found; made relative instead, its area moved the
opposite way to the pixel count. A number that changes sign when you
restate its definition is not a measurement.

What is stable is the difference between two renders OF THE SAME SCRIPT:
every pixel that was dark and is not, grouped into connected regions. Acne
is a thousand tiny regions with a median of one pixel. A shadow that has
been wrongly lifted is one or two large ones. The shape of that
distribution is the answer, not its total.
"""
import sys, zlib, struct
from collections import deque


def pixels(path):
    d = open(path, 'rb').read()
    i, idat, w, h, ct = 8, b'', 0, 0, 0
    while i < len(d):
        ln = struct.unpack('>I', d[i:i + 4])[0]
        typ = d[i + 4:i + 8]
        if typ == b'IHDR':
            w, h, _bd, ct = struct.unpack('>IIBB', d[i + 8:i + 18])
        if typ == b'IDAT':
            idat += d[i + 8:i + 8 + ln]
        i += 12 + ln
    raw = zlib.decompress(idat)
    ch = 4 if ct == 6 else 3
    stride = w * ch
    out, prev, pos = bytearray(), bytearray(stride), 0
    for _y in range(h):
        f = raw[pos]; pos += 1
        line = bytearray(raw[pos:pos + stride]); pos += stride
        for x in range(stride):
            a = line[x - ch] if x >= ch else 0
            b = prev[x]
            c = prev[x - ch] if x >= ch else 0
            if f == 1: line[x] = (line[x] + a) & 255
            elif f == 2: line[x] = (line[x] + b) & 255
            elif f == 3: line[x] = (line[x] + (a + b) // 2) & 255
            elif f == 4:
                pp = a + b - c
                pa, pb, pc = abs(pp - a), abs(pp - b), abs(pp - c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[x] = (line[x] + pr) & 255
        out += line
        prev = line
    return w, h, ch, bytes(out)


def grey(path):
    w, h, ch, d = pixels(path)
    g = bytearray(w * h)
    for k in range(w * h):
        o = k * ch
        g[k] = (d[o] * 299 + d[o + 1] * 587 + d[o + 2] * 114) // 1000
    return w, h, g


def regions(w, h, mask):
    seen = bytearray(w * h)
    sizes = []
    for s in range(w * h):
        if seen[s] or not mask[s]:
            continue
        q = deque([s]); seen[s] = 1; n = 0
        while q:
            k = q.popleft(); n += 1
            x, y = k % w, k // w
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if 0 <= nx < w and 0 <= ny < h:
                    j = ny * w + nx
                    if mask[j] and not seen[j]:
                        seen[j] = 1
                        q.append(j)
        sizes.append(n)
    return sorted(sizes)


def main():
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    w, h, a = grey(sys.argv[1])
    w2, h2, b = grey(sys.argv[2])
    if (w, h) != (w2, h2):
        print(f"error: {w}x{h} and {w2}x{h2} are not the same figure")
        return 1
    lost = bytearray(w * h)
    gained = bytearray(w * h)
    for k in range(w * h):
        if a[k] < 110 <= b[k]:
            lost[k] = 1
        elif b[k] < 110 <= a[k]:
            gained[k] = 1
    for name, mask in (("lost darkness", lost), ("gained darkness", gained)):
        sizes = regions(w, h, mask)
        if not sizes:
            print(f"{name}: nothing")
            continue
        small = sum(1 for n in sizes if n < 50)
        print(f"{name}: {len(sizes)} regions, {sum(sizes)} px — "
              f"{small} under 50 px, median {sizes[len(sizes) // 2]}, "
              f"largest {sizes[-1]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
