#!/usr/bin/env python3
"""How two figures differ, with no third-party modules.

**`ScriptReport` COMPARES WHAT EACH BINARY SAYS IT DID; THIS COMPARES WHAT
THEY DREW.** Two binaries can agree on every statement and still render
differently -- a style applied to the wrong selection, a colour ramp scaled
to a different range, a ribbon built from different samples -- and the
statement-level check would pass throughout.

NOT A BYTE COMPARISON. The two renderers reach the same pixels by different
code paths and anti-alias edges independently, so a handful of boundary
pixels differ in any honest run. What matters is whether the FIGURES differ:
a style that did not apply moves a large fraction of the frame, and an
edge-sampling difference moves a sliver of it.

Prints the fraction of pixels that differ by more than `--tolerance` per
channel, and exits 1 when that exceeds `--allow`.

**THIS IS A DIAGNOSTIC, NOT A GATE, AND IT IS DELIBERATELY WIRED TO
NOTHING.** Twice now I have found it unreferenced, assumed that was the
"built but not wired" defect this project is full of, and spent an hour
rediscovering why it is not:

  * **App against CLI.** They do not draw the same KIND of artifact. The
    CLI's export composes a figure -- legend, scale bar, journal column --
    and the app writes the viewport render. Same molecule, same colours,
    **18% of pixels differ**, and the number is reproducible: it is recorded
    at `Sources/gawp-cli/ExecuteScript.swift:884` from the first time, and I
    measured 18.13% the second. `ScriptReport`'s geometry line is the
    comparison that means something there, which is why parity uses it.
  * **A figure against its own regeneration.** `scripts/ci.sh` already
    compares those, by decompressing IDAT and requiring the bytes to be
    IDENTICAL. An exact match is strictly stronger than a tolerance, so a
    tolerance here would only weaken it.

What it is good for is the investigation itself: when two figures ought to
match and do not, this says HOW MUCH of the frame moved, which separates a
style that failed to apply (a large fraction) from anti-aliasing on a curved
edge (a sliver). Reach for it then. Do not wire it into CI expecting it to
earn its place; it already has one.
"""
import sys
import zlib
import struct
import argparse


def pixels(path):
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
        raise SystemExit(f"{path}: not 8-bit RGB/RGBA")
    px = 4 if ctype == 6 else 3
    raw = zlib.decompress(idat)
    stride = w * px
    prev = bytearray(stride)
    rows = []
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
        rows.append(bytes(line))
        prev = line
    return w, h, px, rows


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("a"); ap.add_argument("b")
    ap.add_argument("--tolerance", type=int, default=12,
                    help="per-channel difference treated as identical; "
                         "covers independent anti-aliasing")
    ap.add_argument("--allow", type=float, default=0.02,
                    help="fraction of pixels allowed to differ")
    args = ap.parse_args()

    wa, ha, pa, ra = pixels(args.a)
    wb, hb, pb, rb = pixels(args.b)
    if (wa, ha) != (wb, hb):
        print(f"figures differ in SIZE: {wa}x{ha} against {wb}x{hb}",
              file=sys.stderr)
        return 1

    differing = total = 0
    # Sampled every 3rd pixel and row: a figure-level difference covers
    # thousands of pixels, and this runs in CI.
    for y in range(0, ha, 3):
        la, lb = ra[y], rb[y]
        for x in range(0, wa, 3):
            ia, ib = x * pa, x * pb
            total += 1
            if any(abs(la[ia + c] - lb[ib + c]) > args.tolerance
                   for c in range(3)):
                differing += 1
    frac = differing / max(total, 1)
    print(f"figures   {frac:.2%} of sampled pixels differ "
          f"(tolerance {args.tolerance}, allowed {args.allow:.0%})")
    if frac > args.allow:
        print("the two binaries drew different figures from one script",
              file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
