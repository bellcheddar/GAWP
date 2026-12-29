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

# **THE WHOLE COLUMN, TOP TO BOTTOM.**
#
# This was anchored to the foot, because `--expand` opens the panel
# downward and how far down it starts depends on how many lines "in force"
# needs, which is a property of the script being photographed. That held
# while every panel was shorter than the crop. It stopped holding the
# moment the contacts tab started drawing its real table: 29 hydrogen
# bonds overflow the column, so a crop measured from the foot showed the
# middle of the list with no heading and no tab bar above it.
#
# The column itself has fixed bounds — `Chrome.tight` in from the trailing
# edge, the same gap top and bottom — so cropping to the column cannot
# miss the panel whatever the panel does inside it. A tab whose content
# overflows is then visibly clipped, which is what the app does too.
CROP_Y=$(( TIGHT * SCALE ))
CROP_H=$(( (H_PT - TIGHT) * SCALE - CROP_Y ))

# **THE APP MUST SAY WHICH VERSION IT IS — 2026-12-29.**
#
# `version.sh` defaults `GAWP_BUILD_NUMBER` to 1, so an app bundled without
# it calls itself "GAWP 1.1" in the splash footer, and that is the string
# the README image published. The number comes from the newest `build-*`
# tag, which is what the four release surfaces agree on.
#
# REFUSED rather than defaulted: a picture captioned with the wrong version
# is a claim about the app, and 1.1 is a claim nobody would check.
BUILD_NO=$(git tag --list 'build-*' --sort=-v:refname | head -1 | sed 's/.*\.//')
case "$BUILD_NO" in
  ''|*[!0-9]*) echo "readme    REFUSED: no build-* tag to take a version" >&2
               echo "          from, and the footer would read GAWP 1.1." >&2
               exit 1 ;;
esac
export GAWP_BUILD_NUMBER="$BUILD_NO"
echo "readme    version 1.$BUILD_NO, from the newest build-* tag"

DATA="$HOME/Library/Containers/com.mdeller.gawp/Data"
CLI="$ROOT/.build/release/gawp-cli"
APP="$ROOT/build/GAWP.app/Contents/MacOS/GAWP"

# **BOTH BINARIES, because the shot is made by both.**
#
# The tool draws the figure and the app draws the chrome around it, so an
# app rebuilt without the tool publishes a picture half of which is from
# the previous build. `storeshots.sh` shipped a receptor lying on its side
# for exactly this reason, because `bundle.sh` builds the app and not
# `gawp-cli`.
#
# Exporting GAWP_BUILD_NUMBER above only reaches the footer if the app is
# built HERE, after it is set.
if [ "${GAWP_SHOTS_NO_BUILD:-0}" != "1" ]; then
  echo "readme    building gawp-cli and GAWP.app"
  export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
  swift build -c release --product gawp-cli >/dev/null || {
    echo "readme    REFUSED: gawp-cli did not build" >&2; exit 1; }
  "$ROOT/scripts/bundle.sh" >/dev/null || {
    echo "readme    REFUSED: GAWP.app did not build" >&2; exit 1; }
fi

# **OFFSCREEN, BECAUSE A LOCKED MAC IS THE NORMAL CASE — 2026-12-29.**
#
# This called `shots.sh`, which drives a real window and reports `the
# session is LOCKED` when it cannot take focus. Marc: *"i want full
# independency from the screen going forward"*. `ImageRenderer` draws at
# scale 2 regardless of the display, so 1440x900 points is 2880x1800
# pixels with no window, no focus and no unlock — the same route
# `scripts/storeshots.sh` takes for the App Store captures, and the same
# two passes: the tool draws the figure, the app draws the chrome round it.
shoot() {   # shoot <name> <script> [extra app args]
  local name="$1" script="$2"; shift 2
  local extra="${*:-}"
  cp "$script" "$DATA/readme-current.gawp"
  # **THE OUTPUT MUST BE NEW, and that is checked rather than hoped.** A
  # store shot once exited 0, wrote nothing, and the generator published
  # the previous image at the right size. See screenshots/HOW.md.
  rm -f "${DATA:?}/readme-out.png"
  local figarg=""
  if grep -q '^load ' "$script"; then
    if ! "$CLI" run "$script" --export nature-single --annotate --bare \
         --out "$DATA/readme-figure.png" > "$DATA/readme-fig.log" 2>&1; then
      echo "readme    $name: the figure did not render" >&2
      tail -3 "$DATA/readme-fig.log" >&2
      return 1
    fi
    figarg="--figure $DATA/readme-figure.png"
  fi
  # shellcheck disable=SC2086
  if ! timeout 420 "$APP" -ApplePersistenceIgnoreState YES \
       --storeshot "$DATA/readme-out.png" dark "${W_PT}x${H_PT}" \
       --annotate $figarg --script "$DATA/readme-current.gawp" \
       $extra > "$DATA/readme-$name.log" 2>&1; then
    echo "readme    $name: the chrome did not render" >&2
    tail -3 "$DATA/readme-$name.log" >&2
    return 1
  fi
  [ -s "$DATA/readme-out.png" ] || {
    echo "readme    $name wrote no file, so nothing is published" >&2
    return 1; }
  cp "$DATA/readme-out.png" "$TMP/$name.png"
}

panel() {   # panel <tab> <script> [extra app args]
  local tab="$1" script="$2"; shift 2
  echo "readme    panel $tab"
  # `--expand` opens the multifunction panel over the column, so the shot
  # is OF the panel rather than of a third of it beside two others.
  shoot "panel-$tab" "$script" --tab "$tab" --expand ${*:-}
  sips -c "$CROP_H" "$CROP_W" --cropOffset "$CROP_Y" "$CROP_X" \
       "$TMP/panel-$tab.png" --out "$PANELS/$tab.png" >/dev/null
  # Each image ends where its own content ends — see trim-bottom.py for why
  # a single crop height cannot suit a scrolling list and a square plot.
  python3 -I "$ROOT/scripts/trim-bottom.py" "$PANELS/$tab.png"
}

full() {    # full <name> <script> [extra app args] — whole window, 1x
  local name="$1" script="$2"; shift 2
  echo "readme    window $name"
  shoot "$name" "$script" ${*:-}
  sips -z "$H_PT" "$W_PT" "$TMP/$name.png" --out "$OUT/$name.png" >/dev/null
}

want() { [ "$#" -eq 0 ] && return 0; for a in "$@"; do [ "$a" = "$PICK" ] && return 0; done; return 1; }

ALL="$*"
# **THE LIGAND CARD'S DICTIONARY ENTRY, FETCHED HERE.** Same reason as the
# PAE below: the app fetches it asynchronously and an offscreen render
# cannot await one, so the tab froze its "reading the dictionary entry for
# ATP…" state into the published picture. The code is read from the
# script's own ligand rather than written twice.
LIG=ATP
CCD="$DATA/readme-component.cif"
curl -fsSL -A "GAWP-build-check" \
  "https://files.rcsb.org/ligands/view/$LIG.cif" -o "$CCD" || {
  echo "readme    REFUSED: no dictionary entry for $LIG, and the ligands" >&2
  echo "          tab would publish a half-loaded card." >&2; exit 1; }

for tab in chat rama header ligand plip; do
  PICK="$tab"; want $ALL || continue
  panel "$tab" "$SCRIPTS/1atp.gawp" --component "$CCD"
done
# **THE MATRIX TAB'S DATA IS FETCHED HERE, NOT BY THE APP.**
#
# A PAE matrix comes from AlphaFold over the network, inside a Task with a
# 20-second deadline, and `--storeshot` runs in `init()` where nothing can
# be awaited. So the panel drew "needs a PAE matrix from AlphaFold for a
# predicted model" and that was the published picture. `--pae` takes the
# file, exactly as `--figure` takes the rendered figure.
#
# The accession is read out of the script rather than written twice, so
# pointing `p69905.gawp` at another model fetches that model's PAE.
if PICK=matrix; want $ALL; then
  ACC=$(grep -m1 '^load ' "$SCRIPTS/p69905.gawp" | awk '{print toupper($2)}')
  PAE="$DATA/readme-pae.json"
  AF="https://alphafold.ebi.ac.uk/files/AF-$ACC-F1-predicted_aligned_error_v6.json"
  if curl -fsSL -A "GAWP-build-check" "$AF" -o "$PAE"; then
    panel matrix "$SCRIPTS/p69905.gawp" --pae "$PAE"
  else
    echo "readme    REFUSED: no PAE for $ACC, and a matrix tab drawn" >&2
    echo "          without one is a picture of an empty panel." >&2
    exit 1
  fi
fi
PICK=gawp-1atp;   want $ALL && full gawp-1atp   "$SCRIPTS/1atp.gawp"
# `splash.gawp` is EMPTY and has to be: the opening window is what the app
# shows before any sentence has been typed. `--splash` is what makes that
# renderable offscreen — every other shot composites a figure, and the four
# doors are gated on there being none.
PICK=gawp-splash; want $ALL && full gawp-splash "$SCRIPTS/splash.gawp" --splash
# **THE HELP PAGE, OVER A REAL SESSION.** It opens from the Help menu and
# the splash link and from nothing a sentence can say, so it needs the flag
# — and it runs on the kinase script rather than on nothing, because the
# page covers the canvas and not the column: a reader sees the page in the
# window they will actually have open behind it.
PICK=gawp-help; want $ALL && full gawp-help "$SCRIPTS/1atp.gawp" --helppage

echo "readme    done — docs/images"
