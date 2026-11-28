#!/bin/bash
# **DOES THE SCALE BAR TELL THE TRUTH ABOUT THE FIGURE BESIDE IT?**
#
# A scale bar is the one piece of chrome whose entire job is to state a
# distance, and §2 is explicit that a wrong one is worse than none: a
# reader measures off it and believes the answer.
#
# It cannot be judged by looking. It CAN be judged by arithmetic, because
# the molecule is framed to fit the canvas: at the scale the bar claims,
# the bounding sphere it was framed to must come out about the size of the
# canvas it visibly fits in. A bar three times too long makes the molecule
# three times too tall for a window it plainly fits inside.
#
# Measured on 2026-11-27, before the fix:
#   38.25 pt/Å, radius 23.3 Å  ->  1783 pt across, in a 900 pt canvas
# and after:
#   14.30 pt/Å, radius 23.3 Å  ->   666 pt across, in a 900 pt canvas
#
# Separated from ci.sh so BOTH BRANCHES CAN BE PROVED without the app:
# hand it the three numbers.
set -u
[ $# -eq 3 ] || {
  echo "usage: scale-check.sh <pointsPerAngstrom> <radiusA> <canvasPoints>" >&2
  exit 2
}
PPA="$1"; RADIUS="$2"; CANVAS="$3"

across=$(awk -v p="$PPA" -v r="$RADIUS" 'BEGIN{printf "%.0f", 2 * r * p}')
frac=$(awk -v a="$across" -v c="$CANVAS" 'BEGIN{printf "%.3f", a / c}')

# The molecule is framed to fit, so it should fill a good part of the
# canvas and must not exceed it by more than a rounding margin. The band is
# wide on purpose: the question is "is this bar off by a FACTOR", not "is
# the framing margin exactly right".
ok=$(awk -v f="$frac" 'BEGIN{print (f > 0.25 && f < 1.1) ? 1 : 0}')
if [ "$ok" != "1" ]; then
  echo "scale     the bar claims $PPA pt/Å, which makes a $RADIUS Å radius" >&2
  echo "          $across pt across in a $CANVAS pt canvas — $frac of it." >&2
  echo "          The molecule is framed to FIT that canvas, so the bar is" >&2
  echo "          wrong by about that factor. A wrong scale bar is worse" >&2
  echo "          than none: a reader measures off it." >&2
  exit 1
fi
echo "scale     bar $PPA pt/Å puts the framed radius at $across pt in a $CANVAS pt canvas ($frac)"
