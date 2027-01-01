#!/usr/bin/env python3
"""Which colour fills each quarter of a figure: `red teal / magenta green`.

For one question: is a tiled figure laid out in the order it is read?
`split atoms by chain` then `tile` on a structure of four chains gives
four objects in the chain palette's first four colours, and the first
belongs top left. The report line says "a grid of 2 by 2" whichever way
round they are drawn — the first tiled picture of 1BL8 had them in
columns, read from the bottom, and every check was green.

Prints the four quarters in reading order. A quarter with nothing drawn
in it is `empty`.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import figure_diff  # noqa: E402


def name(r, g, b):
    if r > g and b > g and min(r, b) - g > 30:
        return "magenta"
    if g > r and b > r:
        return "teal"
    if g > b and r > b and g >= r:
        return "green"
    if r > g and r > b:
        return "red"
    return "other"


def main(path):
    w, h, ch, rows = figure_diff.pixels(path)
    out = []
    for top in (True, False):
        for left in (True, False):
            tally = {}
            ys = range(0, h // 2) if top else range(h // 2, h)
            xs = range(0, w // 2) if left else range(w // 2, w)
            for y in ys:
                row = rows[y]
                for x in xs:
                    r, g, b = row[x * ch], row[x * ch + 1], row[x * ch + 2]
                    # The ground, and the greys of shading and outline.
                    if max(r, g, b) - min(r, g, b) < 40:
                        continue
                    k = name(r, g, b)
                    tally[k] = tally.get(k, 0) + 1
            best = max(tally, key=tally.get) if tally else "empty"
            out.append(best)
    print("%s %s / %s %s" % tuple(out))


if __name__ == "__main__":
    main(sys.argv[1])
