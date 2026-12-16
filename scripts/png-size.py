#!/usr/bin/env python3
"""Print a PNG's pixel size, as `<width>x<height>`.

SEPARATE FROM THE GATE because the gate's own shape assertions used to be
inline python heredocs, and a heredoc cannot be run against a known file
to see whether it is right. This can:

    python3 -I scripts/png-size.py build/fig.png   ->  2161x1620

WHY A SIZE CHECK EXISTS AT ALL. `gawp-cli regenerate` passed
`nature-single` as a literal whatever figure it was handed, so a figure
exported at `nature-double` — 2161x1620 — regenerated as 1051x788, a
different journal's column width. The gate could not see it: its
`regenerate` stage exported with the very preset the literal named, so the
stage and the defect agreed with each other. Measured 2026-12-16.

The IHDR is the FILE's own statement of its size, which is the point: it
is what a journal's submission system reads, and it does not depend on
GAWP agreeing with itself.
"""
import struct
import sys


def size(path: str) -> tuple[int, int]:
    with open(path, "rb") as f:
        head = f.read(26)
    if head[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"{path} is not a PNG")
    if head[12:16] != b"IHDR":
        raise ValueError(f"{path} has no IHDR where one must be")
    return struct.unpack(">II", head[16:24])


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print("usage: png-size.py <figure.png>", file=sys.stderr)
        return 2
    try:
        w, h = size(argv[1])
    except (OSError, ValueError) as e:
        print(f"png-size  {e}", file=sys.stderr)
        return 1
    print(f"{w}x{h}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
