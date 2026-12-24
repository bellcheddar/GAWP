#!/bin/bash
# **DO THESE TWO RENDERS USE DIFFERENT PALETTES?**
#
# Not "are the files different" — they always are. `--screenshot <path>
# light` sets the SwiftUI `\.colorScheme`, and some native parts of the
# chrome follow that environment whatever GAWP's own theme does, so `cmp`
# reports a difference even when every GAWP-drawn surface is identical.
# Measured on 2026-11-27: with the palette wired to the wrong source, the
# two files still differed byte for byte while looking the same.
#
# So this measures the thing that is supposed to change: the brightness of
# the chrome GAWP paints itself. The sample is a strip of the BOTTOM
# COMMAND BAR, which is `theme.chromeGround` across its whole width.
#
# **IT WAS THE RIGHT-HAND MARGIN COLUMN UNTIL 1.87.** Marc asked on
# 2026-12-23 for that column to be hidden when no structure is open --
# "hide the right margin glass panel and ensure nothing shows through" --
# and the renders this is given are chrome snapshots. The patch then
# sampled bare background, which `ImageRenderer` fills with its
# systemYellow placeholder in BOTH appearances: 0.7848 against 0.7848, a
# difference of zero, reported as a broken palette by a check that had
# nothing left to measure.
#
# The bar is as strong a signal as the column was and is present whether
# or not a structure is open. Measured on the pair `ci.sh` passes:
# 0.0824 dark against 0.8196 light, a difference of 0.737, against the
# 0.73 the margin gave. **The 0.3 threshold below is unchanged**, which is
# the point -- the sample moved to chrome that exists, the bar it has to
# clear did not move.
#
# **IT MUST BE GIVEN A PAIR OF RENDERS THAT HAVE THAT COLUMN IN THEM.**
# Since 1.87 the margin is hidden when no structure is open, so the splash
# renders `--screenshot` produces no longer contain it and `ImageRenderer`
# fills that area with its systemYellow placeholder in both appearances —
# identical, and this check then reports a difference of zero from a frame
# it cannot measure. `ci.sh` passes the `--storeshot` pair for that reason.
#
# Separated from ci.sh so BOTH BRANCHES CAN BE PROVED without the app: hand
# it any two PNGs.
set -u
[ $# -eq 2 ] || { echo "usage: palette-check.sh <dark.png> <light.png>" >&2; exit 2; }
DARK="$1"; LIGHT="$2"
for f in "$DARK" "$LIGHT"; do
  [ -f "$f" ] || { echo "palette   no file at $f" >&2; exit 1; }
done

# Mean luminance of a patch of the right-hand chrome, as a 0..1 number.
# `sips` crops and then reports no statistics, so the average comes from
# resampling the crop to a single pixel and reading that pixel back.
patch_luma() {
  local src="$1" tmp
  tmp=$(mktemp -t gawp-palette).png
  local w h
  w=$(/usr/bin/sips -g pixelWidth "$src" | awk '/pixelWidth/{print $2}')
  h=$(/usr/bin/sips -g pixelHeight "$src" | awk '/pixelHeight/{print $2}')
  # A band in the right-hand eighth, clear of the figure and of the
  # appearance switch in the top corner.
  # Half the width of the bar, clear of its rounded ends, and inset from
  # the very bottom so the window's own edge is not in the sample.
  /usr/bin/sips --cropToHeightWidth $((h / 20)) $((w / 2)) \
      --cropOffset $((h - h / 14)) $((w / 4)) "$src" --out "$tmp" >/dev/null 2>&1
  /usr/bin/sips -z 1 1 "$tmp" --out "$tmp" >/dev/null 2>&1
  # **BMP AND THE STANDARD LIBRARY, NOT PIL.** `python3 -I` ignores the
  # user site directory, so Pillow is not importable here and a check that
  # needs it is a check that does not run. A 1x1 BMP puts its pixel at a
  # fixed offset given in its own header, so this needs nothing installed.
  /usr/bin/sips -s format bmp "$tmp" --out "$tmp.bmp" >/dev/null 2>&1
  python3 -I -c "
import struct, sys
try:
    d = open('$tmp.bmp', 'rb').read()
    off = struct.unpack_from('<I', d, 10)[0]   # pixel array offset
    b, g, r = d[off], d[off + 1], d[off + 2]   # BMP is BGR
except Exception:
    sys.exit(3)
print(f'{(0.2126*r + 0.7152*g + 0.0722*b) / 255:.4f}')
"
  local rc=$?
  rm -f "$tmp" "$tmp.bmp"
  return $rc
}

d=$(patch_luma "$DARK")  || { echo "palette   could not read $DARK" >&2; exit 1; }
l=$(patch_luma "$LIGHT") || { echo "palette   could not read $LIGHT" >&2; exit 1; }

# 0.3 of the full range. The two chrome grounds are near the ends of it by
# design (§7.2 builds the palettes independently rather than by inverting),
# so anything close is the same palette twice.
ok=$(awk -v a="$l" -v b="$d" 'BEGIN{print (a - b > 0.3) ? 1 : 0}')
if [ "$ok" != "1" ]; then
  diff=$(awk -v a="$l" -v b="$d" 'BEGIN{printf "%.3f", a - b}')
  echo "palette   the chrome is $d dark and $l light, a difference of $diff" >&2
  echo "          The light render is not lighter, so one palette is" >&2
  echo "          unreachable: the appearance preference is overriding" >&2
  echo "          the flag. See GAWPApp's screenshot setup." >&2
  exit 1
fi
echo "palette   light chrome $l against dark $d, both palettes reachable"
