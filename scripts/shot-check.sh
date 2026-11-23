#!/bin/bash
# Is this PNG exactly the size the App Store will take?
#
# macOS accepts four sizes and silently nothing else: 1280x800, 1440x900,
# 2560x1600, 2880x1800, in PIXELS. `--screenshot` renders at scale 2, so the
# points asked for are half the pixels delivered, and getting that factor
# wrong produces a file that looks right in Preview and is rejected on upload.
#
# Separated from ci.sh so that BOTH BRANCHES CAN BE PROVED without the app:
# hand it any PNG and the size you expect.
set -u
[ $# -eq 2 ] || { echo "usage: shot-check.sh <png> <WxH in pixels>" >&2; exit 2; }
PNG="$1"; WANT="$2"

[ -f "$PNG" ] || { echo "shot      no file at $PNG" >&2; exit 1; }

got=$(/usr/bin/sips -g pixelWidth -g pixelHeight "$PNG" 2>/dev/null \
      | awk '/pixelWidth/{w=$2} /pixelHeight/{h=$2} END{if (w && h) print w "x" h}')
[ -n "$got" ] || { echo "shot      $PNG is not an image sips can read" >&2; exit 1; }

case "$WANT" in
  1280x800|1440x900|2560x1600|2880x1800) : ;;
  *) echo "shot      $WANT is not a size the App Store accepts; it takes" \
          "1280x800, 1440x900, 2560x1600 or 2880x1800" >&2; exit 1 ;;
esac

[ "$got" = "$WANT" ] || {
  echo "shot      $PNG is $got, not $WANT." >&2
  echo "          --screenshot takes POINTS and renders at scale 2, so" >&2
  echo "          ${WANT%x*}x${WANT#*x} pixels needs $((${WANT%x*} / 2))x$((${WANT#*x} / 2))." >&2
  exit 1; }

echo "shot      $(basename "$PNG") is $got, a size the store accepts"

# ── AND WHAT IT DEPICTS, within what this flag can depict ─────────────────
#
# **THE PLACEHOLDER IS EXPECTED HERE, and I nearly broke CI by forgetting
# it.** `GAWPApp.swift` states the rule exactly: `ImageRenderer` cannot draw
# an `NSViewRepresentable` over a Metal layer, so the viewport and the
# command bar's text field come out as macOS's yellow field with a red
# prohibition sign. That is the honest failure, and it is why these images
# CANNOT be App Store screenshots -- those need `screencapture` and the
# Screen Recording permission. This flag is for LOOKING AT THE CHROME:
# `INTERFACE.md` §7.3's tells, the rail, the tabs, the overlays.
#
# Having measured a render and seen 66% rgb(255,204,0) and 16% rgb(255,56,60)
# I read it as a defect and wrote a check to reject it. The authoritative
# comment says the opposite, and a check built on a misreading would have
# failed every CI run for behaviour working as designed.
#
# SO THE CHECK ASSERTS WHAT THIS IMAGE IS ACTUALLY FOR: the chrome around the
# placeholder has to be drawn. A flat field means the whole render failed,
# which is the real failure this can catch and the size check could not.
stats=$(python3 "$(dirname "$0")/png-stats.py" "$PNG" 8 2>/dev/null) || {
  echo "shot      could not measure the pixels of $PNG" >&2; exit 1; }

top=$(printf '%s\n' "$stats" | head -1 | awk '{print $1}')
if awk "BEGIN{exit !($top > 0.92)}"; then
  echo "shot      $PNG is $(printf '%.0f%%' "$(awk "BEGIN{print $top*100}")") one colour: the render failed" >&2
  exit 1
fi

# THE CHROME ITSELF. The rail, the tab bar and the bottom strip are near-black
# (rgb 9,9,9 in dark). If none of the frame is chrome, ImageRenderer drew the
# placeholder and nothing else -- which is a real failure, and the one this
# check exists for.
chrome=$(printf '%s\n' "$stats" | awk '($2<=40 && $3<=40 && $4<=40){s+=$1} END{printf "%.4f", s+0}')
if awk "BEGIN{exit !($chrome < 0.02)}"; then
  echo "shot      $PNG has almost no chrome in it ($(printf '%.1f%%' "$(awk "BEGIN{print $chrome*100}")")):" >&2
  echo "          the rail, tabs and bottom strip did not draw, so this render" >&2
  echo "          shows nothing it is meant to show." >&2
  exit 1
fi
echo "shot      content checked: chrome drew, not a flat field"
