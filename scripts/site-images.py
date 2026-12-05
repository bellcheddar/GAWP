#!/usr/bin/env python3
"""
Build gawp.mdeller.com's images from the full-size captures.

**THE WEB COPIES ARE NOT THE STORE COPIES.** The App Store wants 2880x1800
and shows them one at a time; a web page wants seven of them on one scroll,
over somebody's hotel wifi. These are the same photographs at 1280 wide,
which is twice the width the page lays them out at on a large display and a
fifth of the bytes.

**STILL PNG, AND STILL LOSSLESS.** A screenshot of this application is a
page of small type over a 3-D render: JPEG rings around the type and bands
across the render, and the people this page is for are the people who will
zoom into a figure to see whether the legend is real. The page pays for
that by loading only the two images on the first tab and deferring the
rest.

**`sips`, NOT PILLOW.** Pillow is installed on this machine and its
`_imaging` extension does not load (a missing `libopenjp2`), so a build
script that imports it fails on the one machine it has to run on. `sips`
ships with macOS.

Sources are of two kinds, and both are committed:

  * the eight store screenshots in `resources/appstore/screenshots`
  * the site's own captures in `resources/site/full`, taken by
    `scripts/shots.sh` from the scripts beside them in
    `resources/site/scripts`

Run it when either changes. `make-site.py` checks the results are present
and refuses to write a page that would 404 on an image.
"""

from __future__ import annotations

import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
STORE = ROOT / "resources/appstore/screenshots"
FULL = ROOT / "resources/site/full"
OUT = ROOT / "resources/site/web/img"

WIDTH = 1280

# published name -> source file
FIGURES = {
    "kinase": STORE / "01-kinase-motifs.png",
    "contacts": STORE / "03-contacts.png",
    "surface": STORE / "05-surface.png",
    "predicted": STORE / "06-predicted.png",
    "help": STORE / "08-help.png",
    "gpcr": FULL / "glp1r.png",
    "drug": FULL / "glp1r-drug.png",
}


def sips(*args: str) -> None:
    subprocess.run(["sips", *args], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)

    for name, src in FIGURES.items():
        if not src.exists():
            print(f"site      no source for {name} at {src}", file=sys.stderr)
            return 1
        dest = OUT / f"{name}.png"
        sips("--resampleWidth", str(WIDTH), str(src), "--out", str(dest))
        print(f"site      img/{name + '.png':<16} {dest.stat().st_size:>7} bytes"
              f"  <- {src.relative_to(ROOT)}")

    # **THE MASTHEAD MARK IS THE APP'S OWN ICON**, not this repository's
    # blog mark: Marc, 2026-12-04, *"use the apple store app icons, not the
    # the GAWP icon"*. Taken out of the shipping `.icns`, so the site cannot
    # show a mark the App Store does not.
    icns = ROOT / "resources/AppIcon.icns"
    with tempfile.TemporaryDirectory() as tmp:
        iconset = pathlib.Path(tmp) / "AppIcon.iconset"
        subprocess.run(["iconutil", "-c", "iconset", str(icns),
                        "-o", str(iconset)], check=True)
        for out_name, source, size in [("icon.png", "icon_256x256.png", 180),
                                       ("icon-512.png", "icon_512x512.png", 512),
                                       ("favicon.png", "icon_32x32@2x.png", 32)]:
            sips("--resampleHeightWidth", str(size), str(size),
                 str(iconset / source), "--out", str(OUT / out_name))
    print("site      img/icon.png, icon-512.png, favicon.png "
          "from resources/AppIcon.icns")
    return 0


if __name__ == "__main__":
    sys.exit(main())
