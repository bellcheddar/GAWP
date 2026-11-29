#!/bin/bash
# **DOES ⌘E WRITE THE FIGURE THE SCRIPT ASKS FOR?**
#
# `performExport` is the app's own export, and it is a DIFFERENT code path
# from `writeScriptFigure`, which is what `gawp-cli` and `--out` use. It ends
# in an `NSSavePanel`, so until `--exportto` existed no unattended run could
# reach it — and three defects lived in it at once, all three found by
# READING the code on 2026-11-29 rather than by running it:
#
#   * `show the protein as surface` exported an EMPTY PICTURE, because the
#     exporter was handed the viewport's scene and the viewport draws
#     surfaces as an SDF that hides the atoms beneath them;
#   * `colour the background in black` gave a black viewport and a WHITE
#     file, because the export read a `FigureAppearance` built once at launch
#     instead of the ground the script states;
#   * every failure the export had to report went to a card stack nothing has
#     rendered since November, while the app said "The figure was written".
#
# Fable counted the missing test as a finding of its own, and it was right:
# the first of those is invisible to every check GAWP had, because the file
# is a perfectly valid PNG of nothing.
#
# **IT NEEDS A DRAWN WINDOW, and that is not a weakness of the test.** The
# app's export shares the viewport's Metal device and drawable, so a run with
# no window exports a blank page with a scale bar on it — measured, and the
# reason this script passes `--window` like `shots.sh` does. `gawp-cli` is
# the path that needs no window, and `ci.sh` already proves that one.
#
# THE DESTINATION IS INSIDE THE APP'S CONTAINER. A sandboxed app writes where
# the user picked or inside its own container, and there is nobody here to
# pick: `--exportto` skips the panel and changes nothing else.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/scripts/stay-awake.sh"
APP="${GAWP_SHOTS_APP-$ROOT/build/GAWP.app}"
BIN="$APP/Contents/MacOS/GAWP"
[ -x "$BIN" ] || { echo "export    no bundle at $APP" >&2; exit 1; }

# A locked session has no window to draw into, and says so rather than
# reporting a failure that is not one. The same rule the pointer stage uses.
if say_if_locked; then
    echo "export    NOT MEASURED THIS RUN"
    exit 0
fi

ID=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" \
     "$APP/Contents/Info.plist" 2>/dev/null)
DIR="$HOME/Library/Containers/$ID/Data"
[ -d "$DIR" ] || { echo "export    no container at $DIR" >&2; exit 1; }

stay_awake_begin 900
trap stay_awake_end EXIT

fail=0

# $1 label · $2 the ground the script states, as "r g b" · $3… statements
run_case() {
    label="$1"; ground="$2"; shift 2
    out="$DIR/export-check-$label.png"
    scr="$DIR/export-check-$label.gawp"
    rm -f "$out"
    : > "$scr"
    for s in "$@"; do printf '%s\n' "$s" >> "$scr"; done
    log=$(timeout 180 "$BIN" -ApplePersistenceIgnoreState YES \
          --window 1440x900 --open "$scr" --exportto "$out" 2>&1)
    if [ ! -s "$out" ]; then
        echo "export    $label NOT WRITTEN — ⌘E produced no file" >&2
        printf '%s\n' "$log" | sed 's/^/          /' >&2
        fail=1; return
    fi
    stats=$(python3 "$ROOT/scripts/png-stats.py" "$out" 8 2>/dev/null) || {
        echo "export    $label could not be measured" >&2; fail=1; return; }
    top=$(printf '%s\n' "$stats" | head -1)
    frac=$(printf '%s\n' "$top" | awk '{print $1}')
    rgb=$(printf '%s\n' "$top" | awk '{print $2, $3, $4}')
    # **NO NESTED DOUBLE QUOTES IN AN AWK PROGRAM INSIDE A QUOTED STRING.**
    # `echo "… $(awk "BEGIN{…}") …"` loses its braces to the outer quoting,
    # leaving awk with no program and a wait on standard input — which hung
    # this script for four minutes without printing a line.
    pc=$(awk -v f="$frac" 'BEGIN{printf "%.0f", f*100}')
    fig=$(awk -v f="$frac" 'BEGIN{printf "%.0f", (1-f)*100}')
    # **A FLAT FIELD IS THE EMPTY FIGURE.** The surface defect wrote exactly
    # this: one colour wall to wall, with the app reporting success.
    if [ "$pc" -gt 95 ]; then
        echo "export    $label is ${pc}% one colour ($rgb): the figure is" \
             "empty, and the app said it was written" >&2
        fail=1; return
    fi
    if [ "$rgb" != "$ground" ]; then
        echo "export    $label has ground $rgb and the script states" \
             "$ground: the file ignores the background it declares" >&2
        fail=1; return
    fi
    echo "export    $label ok · ground $rgb · ${fig}% figure"
}

# The surface: an SDF the impostor renderer has no path for, which is why
# this exported nothing at all.
run_case surface "255 255 255" "load 1ubq" "show the protein as surface"
# The stated ground: black in the viewport, white in the file.
run_case ground "0 0 0" "load 1ubq" "show the protein as cartoon" \
                        "colour the background in black"

[ "$fail" -eq 0 ] || exit 1
echo "export    the app's own ⌘E writes what the script states"
