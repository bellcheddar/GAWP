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
