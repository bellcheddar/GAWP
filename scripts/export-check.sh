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

# **IS THE FILE THE SIZE THE SCRIPT NAMES?** — 2026-12-31.
#
# `export at 900x500` with no journal page is the author choosing the page
# (`PixelPage`), and ⌘E has to write 900 by 500. `export for Nature double
# column` has to write a double column: until the same day the app read a
# page only from `as a …`, so the sentence the command line recommends
# wrote a SINGLE column, 1051 pixels wide, and said nothing. And a page
# beside a size still wins.
#
# $1 label · $2 WIDTHxHEIGHT, or a width alone where the window's shape
# decides the height · $3… statements
run_size_case() {
    label="$1"; want="$2"; shift 2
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
    w=$(sips -g pixelWidth "$out" 2>/dev/null | awk 'NR>1{print $2}')
    h=$(sips -g pixelHeight "$out" 2>/dev/null | awk 'NR>1{print $2}')
    case "$want" in
        *x*) got="${w}x${h}" ;;
        *)   got="$w" ;;
    esac
    if [ "$got" != "$want" ]; then
        echo "export    $label is ${w}x${h} and the script asks for $want" >&2
        fail=1; return
    fi
    echo "export    $label ok · ${w}x${h}, as the script asks"
}
run_size_case pixels 900x500 "load 1ubq" "export at 900x500"
run_size_case forpage 2161 "load 1ubq" "export for Nature double column"
run_size_case pagewins 1051 "load 1ubq" \
              "export at 900x500 for Nature single column"

# **AND A FIGURE ASKED FOR WITH NO GROUND HAS NONE — 2026-12-31.**
#
# `export … with a transparent background`. The alpha is read out of the
# FILE, by the reader the corpus harness uses, because the clause parsed
# for months while the figure came out on white. `opaque` is the control
# and is not decoration: the same script without the clause must have no
# clear pixel at all, or "some of it is clear" would be true of every
# figure and this would be a check that cannot fail.
#
# $1 label · $2 `clear` or `opaque` · $3… statements
run_alpha_case() {
    label="$1"; want="$2"; shift 2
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
    share=$(python3 -c 'import sys
sys.path.insert(0, sys.argv[1])
import verb_checks
print("%.1f" % (verb_checks.png_clear(sys.argv[2]) * 100))' \
        "$(cd "$(dirname "$0")" && pwd)" "$out" 2>&1)
    case "$want:$share" in
        opaque:0.0)
            echo "export    $label ok · no clear pixel, as an ordinary figure has" ;;
        opaque:*)
            echo "export    $label is $share% clear and its script asks for no such thing" >&2
            fail=1 ;;
        clear:[1-9][0-9].[0-9])
            echo "export    $label ok · $share% of the frame is transparent" ;;
        *)
            echo "export    $label is $share% clear and its script asks for a transparent background" >&2
            fail=1 ;;
    esac
}
run_alpha_case noground clear "load 1ubq" \
               "export at 900x500 with a transparent background"
run_alpha_case withground opaque "load 1ubq" "export at 900x500"

# **DOES ⌘E WRITE THE MOVIE THE SCRIPT ASKS FOR?** 2027-01-02.
#
# The app said for a day that it does not write a movie. It does now: the
# figure above, once a frame, with the camera turned a little further. The
# file is read back by the tool, which did not write it: the frames the
# script's spin comes to, and a middle frame that differs from the first.
# A movie that did not turn would have every frame the figure, and a
# "wrote" line, and be a still that takes two seconds to watch.
#
# $1 label · $2 the frames the script comes to · $3… statements
run_movie_case() {
    label="$1"; want="$2"; shift 2
    out="$DIR/export-check-$label.mp4"
    scr="$DIR/export-check-$label.gawp"
    rm -f "$out"
    : > "$scr"
    for s in "$@"; do printf '%s\n' "$s" >> "$scr"; done
    log=$(timeout 280 "$BIN" -ApplePersistenceIgnoreState YES \
          --window 1440x900 --open "$scr" --exportto "$out" 2>&1)
    if [ ! -s "$out" ]; then
        echo "export    $label NOT WRITTEN — ⌘E produced no movie" >&2
        printf '%s\n' "$log" | sed 's/^/          /' >&2
        fail=1; return
    fi
    info=$("$ROOT/.build/release/gawp-cli" movie-info "$out" 2>&1)
    frames=$(printf '%s\n' "$info" | sed -n 's/^movie  *\([0-9][0-9]*\) frames.*/\1/p')
    moved=$(printf '%s\n' "$info" | sed -n 's/^moved  *\([0-9][0-9]*\)\..*/\1/p')
    if [ "$frames" != "$want" ]; then
        echo "export    $label is ${frames:-no} frames and its script comes to $want" >&2
        fail=1; return
    fi
    if [ -z "$moved" ] || [ "$moved" -lt 2 ]; then
        echo "export    $label does not turn: ${moved:-nothing} % of the picture differs between the first frame and the middle" >&2
        fail=1; return
    fi
    echo "export    $label ok · $frames frames, $moved% of the picture moves by the middle one"
}
run_movie_case movie "${GAWP_MOVIE_FRAMES-60}" "load 1ubq" \
               "spin about x for 2 seconds" "export a spin movie"

# **DOES THE EXPORTED FIGURE CARRY THE KEY TO ITS OWN COLOURS?**
#
# A motif coloured by name gets a legend entry naming it, so a reader can
# tell magenta from decoration. RENDERER.md's promise is about the EXPORT,
# not only the viewport, and `Legend.isSelfEvident` says in as many words
# that the two have different readers and do not agree. One value reaches
# both -- `engine.legend` -- but nothing measured that it reaches the file.
#
# **SVG, BECAUSE SVG IS TEXT.** The raster cases above can only ask about
# colour; a vector file can be asked whether the WORDS are in it.
#
# THE ASSERTION IS ON `<text>`, NOT ON THE PHRASE. The exporter is also
# handed the script, and writes it into the file: in the first run of this
# check `cross-brace zinc module` appeared TWICE, once on line 9 as the
# statement the user typed and once as a `<text>` element. A grep for the
# phrase alone would therefore have passed with no legend drawn at all --
# a check that cannot fail, measuring the script's echo of itself.
#
# `control` is what proves it can: the same structure coloured by chain
# names no motif, and the phrase must be absent from the file entirely.
run_svg_case() {
    label="$1"; want="$2"; shift 2
    out="$DIR/export-check-$label.svg"
    scr="$DIR/export-check-$label.gawp"
    rm -f "$out"
    : > "$scr"
    for s in "$@"; do printf '%s\n' "$s" >> "$scr"; done
    log=$(timeout 180 "$BIN" -ApplePersistenceIgnoreState YES \
          --window 1440x900 --open "$scr" --exportto "$out" 2>&1)
    if [ ! -s "$out" ]; then
        echo "export    $label NOT WRITTEN -- ⌘E produced no SVG" >&2
        printf '%s\n' "$log" | sed 's/^/          /' >&2
        fail=1; return
    fi
    drawn=$(grep -c "<text[^>]*>$PHRASE</text>" "$out" 2>/dev/null || true)
    [ -n "$drawn" ] || drawn=0
    if [ "$want" = yes ] && [ "$drawn" -eq 0 ]; then
        echo "export    $label has no legend entry reading '$PHRASE'." \
             "The figure is magenta with nothing to read it by." >&2
        fail=1; return
    fi
    if [ "$want" = no ] && [ "$drawn" -ne 0 ]; then
        echo "export    $label names '$PHRASE' though nothing coloured it" >&2
        fail=1; return
    fi
    if [ "$want" = yes ]; then
        noted=$(grep -c "<text[^>]*>$NOTE" "$out" 2>/dev/null || true)
        [ -n "$noted" ] || noted=0
        if [ "$noted" -eq 0 ]; then
            echo "export    $label drew the key and not the sentence" \
                 "under it: '$NOTE' is not in the file" >&2
            fail=1; return
        fi
    fi
    echo "export    $label ok · legend entries reading the motif: $drawn"
}

PHRASE="cross-brace zinc module"
# **THE SENTENCE UNDER THE KEY.** `paint` drew the title and the entries
# and stopped, so every exported figure carried a key with no note, while
# the viewport -- a different legend, written in SwiftUI -- showed one.
#
# The default colouring is a rainbow, so the note here is the rainbow
# legend's own, merged with the motif sentence: `restarts at each chain
# -- cross-brace zinc module is a motif, not a position in chain`. That
# is longer than the half-figure ceiling the box may not exceed, so the
# file holds it cut at an ellipsis. Matched on its opening, which is the
# part that proves the row was drawn at all; the ellipsis is the subject
# of its own note in BENCHMARKS.
NOTE="restarts at each chain"
# 1CHC is the isolated RING, 71 residues: the smallest structure any of the
# families answer on, so this costs the least window time of the twelve.
run_svg_case legend yes "load 1chc" "show the protein as cartoon" \
             "colour the $PHRASE in magenta" "export the figure as svg"
run_svg_case control no "load 1chc" "show the protein as cartoon" \
             "colour the protein by chain" "export the figure as svg"

[ "$fail" -eq 0 ] || exit 1
echo "export    the app's own ⌘E writes what the script states"
