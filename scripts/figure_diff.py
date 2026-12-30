#!/usr/bin/env python3
"""How much of one figure differs from another — the camera's check.

`language_coverage.py` asks of every understood sentence whether GAWP did
it. For a selection that is a count of atoms; for a measurement it is a
number in the report. For `turn the view 90 degrees about y` the report
line is `camera    turn 90.0° about y`, which is GAWP repeating the
sentence back — evidence that it was dispatched, not that anything moved.
The 1.90 lesson, in the memory file as *a sentence written is not done*,
was exactly that: the gate proved ⌥⌘F wrote the sentence and never asked
whether the camera followed.

So the camera verbs are checked on the PICTURE: the figure with the
sentence against the figure without it.

**NOT BYTE EQUALITY.** The figure is path traced, and two renders of one
script are not the same bytes — measured before this was written, see
`noise_floor`. A pixel counts as changed when any channel moves by more
than `LEVEL`, and a figure counts as changed when the fraction of such
pixels clears the floor measured on THIS machine in THIS run by a wide
margin. Both axes are bounded, per `byte-exact-gpu-render` in the memory
file: a per-pixel threshold alone passes on one hot pixel, and a count
alone passes on sampling noise.

No PIL: the anaconda build here cannot import it, and `trim-bottom.py`
already reads a PNG with the standard library.
"""
import importlib.util
import os
import struct
import sys
import zlib

LEVEL = 24          # a channel must move this far to count
_HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "trim_bottom", os.path.join(_HERE, "trim-bottom.py"))
_png = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_png)


def pixels(path: str):
    """(width, height, channels, rows) of an 8-bit PNG."""
    raw = open(path, "rb").read()
    idat, w, h, ct = b"", 0, 0, 0
    for kind, body in _png.chunks(raw):
        if kind == b"IHDR":
            w, h, depth, ct = struct.unpack(">IIBB", body[:10])
            if depth != 8:
                raise ValueError("%s: %d-bit PNG, expected 8" % (path, depth))
        elif kind == b"IDAT":
            idat += body
    ch = {0: 1, 2: 3, 4: 2, 6: 4}[ct]
    return w, h, ch, _png.unfilter(zlib.decompress(idat), w, h, ch)


def changed_fraction(a: str, b: str, level: int = LEVEL) -> float:
    """The fraction of pixels that differ by more than `level` in any channel.

    Two figures of different sizes are wholly different: 1.0. That is the
    right answer for an export preset, which changes the page, and it
    cannot be reached by a camera verb.
    """
    wa, ha, ca, ra = pixels(a)
    wb, hb, cb, rb = pixels(b)
    if (wa, ha, ca) != (wb, hb, cb):
        return 1.0
    moved = 0
    for row_a, row_b in zip(ra, rb):
        if row_a == row_b:
            continue
        for x in range(0, wa * ca, ca):
            for k in range(min(ca, 3)):
                if abs(row_a[x + k] - row_b[x + k]) > level:
                    moved += 1
                    break
    return moved / float(wa * ha)


def marker_fraction(path: str) -> float:
    """The fraction of pixels that are YELLOW — the harness's marker.

    `hide the ligand` cannot be checked by asking whether the figure
    changed: the camera is fitted to what the script says is in the
    figure, so hiding anything turns the view, and a fifth of the picture
    moves whether or not the atoms went (20.25% on 1ATP, with all 31 atoms
    of the ligand still drawn). What can be asked is whether the atoms are
    IN the picture, and that needs them to be findable: painted a colour
    nothing else in an opening figure wears.

    Yellow, because the chains open in salmon and teal, the elements on
    show are grey, blue, red, orange and violet, and sulphur — the one
    yellow element — sits under a cartoon. Shaded and shadowed yellow is
    still more red and green than blue by a wide margin, which is all
    this asks of a pixel.
    """
    w, h, ch, rows = pixels(path)
    if ch < 3:
        return 0.0
    found = 0
    for row in rows:
        for x in range(0, w * ch, ch):
            r, g, b = row[x], row[x + 1], row[x + 2]
            if r > 110 and g > 95 and abs(r - g) < 70 and b * 2 < min(r, g):
                found += 1
    return found / float(w * h)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print("usage: figure_diff.py <a.png> <b.png>", file=sys.stderr)
        sys.exit(2)
    print("%.5f" % changed_fraction(sys.argv[1], sys.argv[2]))
