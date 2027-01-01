"""Two PNGs hold the SAME figure, to within GPU rounding.

**WHY THIS IS NOT `a != b`, WHICH IS WHAT IT REPLACED.**

`ci.sh`'s `regenerate` stage asserted that a figure regenerated from its
own provenance was BYTE-IDENTICAL to the original. On 2026-12-15 that
failed the release gate, and the cause was measured rather than guessed:
eight exports of one unchanged script, from one unchanged binary, gave
seven identical pixel payloads and one that differed by **2 bytes out of
3,313,540, each by 1**. Two more pairs of runs reproduced it.

That is a Metal renderer rounding one or two pixels one value apart
between runs. It is not a regeneration failure, it is not visible, and no
amount of correct code removes it — so a byte-exact check on a GPU render
is a check that fails roughly one run in two for a reason the check is not
about. It had been passing by luck.

**AND THE ANSWER IS NOT `png-diff.py`.** That tool exists for comparing
figures and allows 2% of sampled pixels to differ at a tolerance of 12,
which is right for "did this change look different" and far too loose
here: a regeneration that redrew 1.9% of the figure would pass, and a
regeneration that redraws anything at all is broken.

So the bound is on BOTH axes, and both are tight:

    at most 64 of several million bytes may differ   (measured: 2)
    and none of them by more than 2                  (measured: 1)

A real regeneration failure moves thousands of bytes by tens or hundreds
and is refused on either axis. `ci.sh` runs the control that proves it.

    python3 -I scripts/png-exact.py a.png b.png [--max-bytes N] [--max-delta D]
"""
import struct
import sys
import zlib


def payload(path: str) -> bytes:
    """The figure's pixels, row after row, and nothing else.

    NOT the file: a figure carries its provenance in text chunks, so two
    correct regenerations of the same figure differ in the file and must
    not differ here.

    **AND NOT THE DECOMPRESSED IDAT, which is what this returned until
    2027-01-01 under a docstring saying it was the pixels.** That stream
    is each row's filter type and then the row as DIFFERENCES from its
    neighbours, modulo 256. A channel that is 1 higher in one render than
    its neighbour and 1 lower in the next is a stored 0x01 against a
    stored 0xFF: the gate refused a regeneration as "9 bytes differ,
    worst by 247", three renders in five, on figures whose pixels differ
    by 1. It had passed for a fortnight because the figure it happened to
    be run on had no such pixel; the opening view changed, and 1UBQ then
    did. The bound in this file was always meant for pixels. The rows
    are unfiltered here and the bound is unchanged.
    """
    data = open(path, "rb").read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise SystemExit(f"figures   {path} is not a PNG")
    i, idat, header = 8, b"", None
    while i < len(data):
        length = struct.unpack(">I", data[i:i + 4])[0]
        kind = data[i + 4:i + 8]
        if kind == b"IHDR":
            header = data[i + 8:i + 8 + length]
        elif kind == b"IDAT":
            idat += data[i + 8:i + 8 + length]
        i += 12 + length
        if kind == b"IEND":
            break
    if not idat or header is None:
        raise SystemExit(f"figures   {path} carries no pixels")
    width, height, depth, colour, _, _, interlace = struct.unpack(
        ">IIBBBBB", header[:13])
    if depth != 8 or interlace != 0 or colour not in (0, 2, 4, 6):
        raise SystemExit(f"figures   {path}: only 8-bit, non-interlaced, "
                         f"unpalettised PNGs are compared")
    return unfilter(zlib.decompress(idat), width, height,
                    {0: 1, 2: 3, 4: 2, 6: 4}[colour])


def unfilter(raw: bytes, width: int, height: int, bpp: int) -> bytes:
    """PNG's five row filters undone (the specification's section 9)."""
    stride = width * bpp
    if len(raw) != height * (stride + 1):
        raise SystemExit("figures   the pixel stream is not the size its "
                         "header says")
    out = bytearray(height * stride)
    prior = bytearray(stride)
    for y in range(height):
        kind = raw[y * (stride + 1)]
        line = raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)]
        row = bytearray(line)
        if kind == 1:
            for x in range(bpp, stride):
                row[x] = (row[x] + row[x - bpp]) & 255
        elif kind == 2:
            for x in range(stride):
                row[x] = (row[x] + prior[x]) & 255
        elif kind == 3:
            for x in range(stride):
                left = row[x - bpp] if x >= bpp else 0
                row[x] = (row[x] + ((left + prior[x]) >> 1)) & 255
        elif kind == 4:
            for x in range(stride):
                a = row[x - bpp] if x >= bpp else 0
                b = prior[x]
                c = prior[x - bpp] if x >= bpp else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pred = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                row[x] = (row[x] + pred) & 255
        elif kind != 0:
            raise SystemExit(f"figures   row {y} has filter type {kind}")
        out[y * stride:(y + 1) * stride] = row
        prior = row
    return bytes(out)


def main(argv: list[str]) -> int:
    paths = [a for a in argv if not a.startswith("--")]
    if len(paths) != 2:
        raise SystemExit("usage: png-exact.py a.png b.png "
                         "[--max-bytes N] [--max-delta D]")
    opts = {}
    for flag in (a for a in argv if a.startswith("--")):
        if "=" not in flag:
            raise SystemExit(f"figures   {flag} needs a value, as --flag=N")
        key, _, val = flag.partition("=")
        if key not in ("--max-bytes", "--max-delta"):
            raise SystemExit(f"figures   unknown flag {key}")
        opts[key] = int(val)
    max_bytes = opts.get("--max-bytes", 64)
    max_delta = opts.get("--max-delta", 2)

    a, b = payload(paths[0]), payload(paths[1])
    if len(a) != len(b):
        print(f"figures   REFUSED: {len(a)} bytes against {len(b)} — the two "
              f"figures are not even the same size", file=sys.stderr)
        return 1
    differ = 0
    worst = 0
    for x, y in zip(a, b):
        if x != y:
            differ += 1
            d = abs(x - y)
            if d > worst:
                worst = d
    print(f"figures   {differ} byte(s) of {len(a)} differ, worst by {worst} "
          f"(allowed {max_bytes} and {max_delta})")
    if differ > max_bytes or worst > max_delta:
        print(f"figures   REFUSED: {paths[0]} and {paths[1]} are not the "
              f"same figure", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
