#!/bin/bash
# Regenerate every picture of the app in README.md.
#
# **THESE WERE CUT BY HAND AND THAT IS WHY THEY ROTTED.** All eight were
# dated 2026-12-04 and every one of them showed a column that had since
# changed — the same way the site's copies rotted before them. A picture
# nothing can regenerate is a claim about the app that nobody re-checks.
#
# It needed no new flag. `--tab <name>` and `--expand` were already there,
# and `shots.sh` already passes `GAWP_SHOTS_ARGS` through to the app, so
# this is a composition of three things that existed rather than a fourth
# way to photograph the window.
#
# **WHAT EACH IMAGE IS OF** comes from README.md's own alt text, which is
# the contract: the matrix panel is AlphaFold's P69905 and not 1ATP,
# because the alt text says "a 142 by 142 predicted aligned error heatmap"
# and 1ATP is a crystal structure with no PAE at all.
#
#     ./scripts/readme-shots.sh            # all of them
#     ./scripts/readme-shots.sh rama chat  # just those panels
set -eu
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
OUT="$ROOT/docs/images"
PANELS="$OUT/panels"
SCRIPTS="$OUT/scripts"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$PANELS"

# The window `shots.sh` opens, in POINTS, and the backing pixels.
W_PT=1440; H_PT=900
SCALE=2

# **THE COLUMN'S GEOMETRY, FROM THE SOURCE RATHER THAN FROM A RULER.**
# `MarginView.width` is 304 and the panel floats `Chrome.tight` (8) in from
# the window's trailing edge and 8 down from the top. Read here so a change
# to either number is a changed crop rather than a silently wrong one.
COL_W=$(grep -m1 'static let width: CGFloat = ' Sources/GAWPApp/MarginView.swift \
        | sed 's/[^0-9]*//')
TIGHT=$(grep -m1 'public static let tight: CGFloat = ' Sources/GAWPStyle/Chrome.swift \
        | sed 's/[^0-9]*//')
[ -n "$COL_W" ] && [ -n "$TIGHT" ] || {
  echo "readme    REFUSED: could not read the column width or the gap from" >&2
  echo "          the source. The crop would be a guess." >&2; exit 1; }

CROP_X=$(( (W_PT - TIGHT - COL_W) * SCALE ))
CROP_W=$(( COL_W * SCALE ))
CROP_H=1200

# **ANCHORED TO THE FOOT OF THE COLUMN, NOT TO ITS TOP.**
#
# `--expand` opens the multifunction panel downward: it runs from under the
# state box to the bottom of the column, and how far down it starts depends
# on how many lines "in force" happens to need, which is a property of the
# script being photographed. A crop measured from the top therefore cut the
# Ramachandran plot in half and lost its caption — the §9 line about
# published broad regions, which is the one the README's alt text promises
# a reader.
#
# Measured from the bottom, the panel's content and caption are in frame
# whatever the script above it did.
CROP_Y=$(( (H_PT - TIGHT) * SCALE - CROP_H ))

shoot() {   # shoot <name> <script> [extra app args]
  local name="$1" script="$2"; shift 2
  GAWP_SHOTS_DIR="$TMP" GAWP_SHOTS_ARGS="${*:-}" \
    "$ROOT/scripts/shots.sh" "$name" "$script" >/dev/null
  [ -s "$TMP/$name.png" ] || { echo "readme    $name did not capture" >&2
                               return 1; }
}

panel() {   # panel <tab> <script>
  local tab="$1" script="$2"
  echo "readme    panel $tab"
  # `--expand` opens the multifunction panel over the column, so the shot
  # is OF the panel rather than of a third of it beside two others.
  shoot "panel-$tab" "$script" --tab "$tab" --expand
  sips -c "$CROP_H" "$CROP_W" --cropOffset "$CROP_Y" "$CROP_X" \
       "$TMP/panel-$tab.png" --out "$PANELS/$tab.png" >/dev/null
  # Each image ends where its own content ends — see trim-bottom.py for why
  # a single crop height cannot suit a scrolling list and a square plot.
  python3 -I "$ROOT/scripts/trim-bottom.py" "$PANELS/$tab.png"
}

full() {    # full <name> <script> — the whole window, at 1x
  local name="$1" script="$2"
  echo "readme    window $name"
  shoot "$name" "$script"
  sips -z "$H_PT" "$W_PT" "$TMP/$name.png" --out "$OUT/$name.png" >/dev/null
}

want() { [ "$#" -eq 0 ] && return 0; for a in "$@"; do [ "$a" = "$PICK" ] && return 0; done; return 1; }

ALL="$*"
for tab in chat rama header ligand plip; do
  PICK="$tab"; want $ALL || continue
  panel "$tab" "$SCRIPTS/1atp.gawp"
done
PICK=matrix; want $ALL && panel matrix "$SCRIPTS/p69905.gawp"
PICK=gawp-1atp;   want $ALL && full gawp-1atp   "$SCRIPTS/1atp.gawp"
PICK=gawp-splash; want $ALL && full gawp-splash "$SCRIPTS/splash.gawp"

echo "readme    done — docs/images"
