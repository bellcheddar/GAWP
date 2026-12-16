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
    """The decompressed IDAT, which is the pixels and nothing else.

    NOT the file: a figure carries its provenance in text chunks, so two
    correct regenerations of the same figure differ in the file and must
    not differ here.
    """
    data = open(path, "rb").read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise SystemExit(f"figures   {path} is not a PNG")
    i, idat = 8, b""
    while i < len(data):
        length = struct.unpack(">I", data[i:i + 4])[0]
        kind = data[i + 4:i + 8]
        if kind == b"IDAT":
            idat += data[i + 8:i + 8 + length]
        i += 12 + length
        if kind == b"IEND":
            break
    if not idat:
        raise SystemExit(f"figures   {path} carries no pixels")
    return zlib.decompress(idat)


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
