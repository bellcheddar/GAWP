#!/bin/bash
# A real screenshot of the running application, at a size the App Store takes.
#
# `--screenshot` cannot do this: `ImageRenderer` will not draw the Metal
# canvas and paints a prohibition sign where the structure should be. So this
# drives the actual app and photographs its actual window.
#
# Three things make it reproducible rather than a lucky capture:
#   * `--window 1440x900` sets the frame exactly, and the frame is READ BACK
#     before anything is captured, because a window that came up some other
#     size would otherwise be resampled into a store size and the screenshot
#     would be of a shape no user ever sees.
#   * `screencapture -o -l <id>` crops to that window, so no desktop, no
#     other application, and `-o` drops the drop-shadow that would otherwise
#     pad the image past 2880x1800.
#   * the state comes from a `.gawp` script, so each shot is a file that can
#     be read, re-run and corrected rather than a sequence of clicks.
set -eu
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
APP="${GAWP_SHOTS_APP-$ROOT/build/GAWP.app}"
OUT="${GAWP_SHOTS_DIR-$ROOT/screenshots}"
SIZE="${GAWP_SHOTS_SIZE-1440x900}"
PIXELS="${GAWP_SHOTS_PIXELS-2880x1800}"
SETTLE="${GAWP_SHOTS_SETTLE-2}"

[ $# -eq 2 ] || { echo "usage: shots.sh <name> <script.gawp>" >&2; exit 2; }
NAME="$1"; SRC="$2"
[ -f "$SRC" ] || { echo "shots     no script at $SRC" >&2; exit 1; }
[ -d "$APP" ] || { echo "shots     no bundle at $APP" >&2; exit 1; }

# THE HELPER IS BUILT HERE rather than committed as a binary, and its absence
# is an error rather than a skip: without a window id this captures the whole
# desktop and nobody notices until the upload is rejected.
HELPER="${TMPDIR:-/tmp}/gawp-window-frame"
if [ ! -x "$HELPER" ] || [ scripts/window-frame.swift -nt "$HELPER" ]; then
    swiftc -O -o "$HELPER" scripts/window-frame.swift \
        || { echo "shots     cannot build the window-frame helper" >&2; exit 1; }
fi

# THE SCRIPT GOES INTO THE CONTAINER, because the app is sandboxed: a path
# handed to it on the command line is not a user-selected file and it may not
# read one anywhere else.
ID=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' \
     "$APP/Contents/Info.plist")
DATA="$HOME/Library/Containers/$ID/Data"
[ -d "$DATA" ] || { echo "shots     no container at $DATA; run the app once" >&2
                    exit 1; }
cp "$SRC" "$DATA/shots-current.gawp"

pkill -9 -f "$APP/Contents/MacOS/GAWP" 2>/dev/null || true
mkdir -p "$OUT"
log="${TMPDIR:-/tmp}/gawp-shots-$NAME.log"
"$APP/Contents/MacOS/GAWP" --window "$SIZE" \
    --open "$DATA/shots-current.gawp" > "$log" 2>&1 &
app=$!
trap 'kill -9 $app 2>/dev/null || true' EXIT

want_w="${SIZE%x*}"; want_h="${SIZE#*x}"
win=""
for _ in $(seq 1 40); do
    line=$("$HELPER" GAWP 2>/dev/null | head -1) || true
    case "$line" in
        *" $want_w $want_h "*) win="${line%% *}"; break ;;
    esac
    sleep 0.25
done
[ -n "$win" ] || {
    echo "shots     no GAWP window at $SIZE points after 10 s." >&2
    echo "          what is on screen:" >&2
    "$HELPER" GAWP >&2 2>/dev/null || echo "          (no GAWP window at all)" >&2
    echo "          the app said:" >&2; sed 's/^/          /' "$log" >&2
    exit 1; }

# The render settles over about twenty samples; captured too early it is
# photographed mid-convergence and looks noisy at full size.
sleep "$SETTLE"

png="$OUT/$NAME.png"
screencapture -o -x -l"$win" "$png"
./scripts/shot-check.sh "$png" "$PIXELS"
