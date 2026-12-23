#!/usr/bin/env bash
# `hide the surface` must take the surface off and leave what was under it.
#
# **WHY THIS IS A PIXEL CHECK AND NOT A UNIT TEST.** `hide the surface` was
# built on 2026-11-28, the scene dropped the style correctly, every unit test
# passed — and the rendered figure came out NEARLY EMPTY. There are two
# implementations of hide: `SceneState.apply` keeps a model, and
# `SceneRenderer.build` re-walks the script and re-derives visibility from the
# text. The scene stopped drawing the surface; the renderer went on hiding all
# 660 atoms of ubiquitin, cartoon included.
#
# The unit test asserted the dictionary — `styles["the protein"] == "cartoon"`
# — which was true of a figure with nothing in it. A scene is not a figure,
# and the only check that can tell the difference renders one.
#
# Three figures, and the relation between them is the whole assertion:
#
#   A  cartoon
#   B  cartoon + surface              must differ from A (the surface drew)
#   C  cartoon + surface + hide it    must equal A      (the surface went)
#
# C == A is the claim. A != B is what stops the check passing because the
# surface was never drawn in the first place.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

CLI=./.build/release/gawp-cli
[ -x "$CLI" ] || CLI=./.build/debug/gawp-cli
[ -x "$CLI" ] || { echo "style     no gawp-cli built" >&2; exit 1; }

DIR=$(mktemp -d)
trap 'rm -rf "$DIR"' EXIT
FIX=fixtures/cif/1ubq.cif

# **EVERY SCRIPT NAMES THE WATER, so that the surface is the only thing
# that differs between them.** 2026-12-23.
#
# 1UBQ carries 58 waters and `hide the water` became a load-time default on
# that date. Visibility resolves in STATEMENT ORDER, so B and C's `show atoms
# as surface` — which names every atom, water included — legitimately
# un-hides them, while A has no such line and keeps them hidden. A then
# differed from C by 13.58% of pixels: 58 water atoms, and not one pixel of
# surface. The check was reading a real difference and calling it the wrong
# thing.
#
# Saying `hide the water` in all three is not a weakening. It removes a
# confound the check never meant to measure, and leaves both directions
# intact: C == A still fails if hiding the surface disturbs the cartoon, and
# A != B still fails if the surface was never drawn. Verified by inverting
# both on the day it was written.
# **LAST IN EACH SCRIPT, because visibility resolves in statement order.**
# Put at line two it changes nothing: `show atoms as surface` comes after it,
# names every atom, and un-hides the water again — which is the whole reason
# A and C differed. Last is the only position that means "and whatever else
# happened, no water".
printf 'load %s\nshow the protein as cartoon\nhide the water\n' \
       "$FIX" > "$DIR/a.gawp"
printf 'load %s\nshow the protein as cartoon\nshow atoms as surface\nhide the water\n' \
       "$FIX" > "$DIR/b.gawp"
printf 'load %s\nshow the protein as cartoon\nshow atoms as surface\nhide the surface\nhide the water\n' \
       "$FIX" > "$DIR/c.gawp"

for n in a b c; do
  "$CLI" run "$DIR/$n.gawp" --export nature-single --out "$DIR/$n.png" \
      > "$DIR/$n.log" 2>&1 || {
    echo "style     rendering $n failed:" >&2
    tail -3 "$DIR/$n.log" >&2
    exit 1
  }
done

# **`|| true`, AND IT IS NOT DECORATION.** `png-diff.py` is a diff tool: it
# EXITS NON-ZERO when two figures differ by more than its tolerance, which is
# the answer this check wants for A vs B. Under `set -euo pipefail` that
# status came out of the pipeline, the assignment below failed, and the script
# exited 1 having printed nothing at all — no message, no failure, just a
# silent non-zero after measuring both numbers correctly.
#
# The same shape as the `$?`-after-a-pipeline reading that produced a false
# "exit 0" in the 1.42 work. A number this check needs must not be carried by
# an exit status this check also reads.
differs() {
  python3 scripts/png-diff.py "$1" "$2" 2>/dev/null \
    | grep -oE '[0-9]+\.[0-9]+% of sampled' | grep -oE '^[0-9]+\.[0-9]+' \
    || true
}

ac=$(differs "$DIR/a.png" "$DIR/c.png")
ab=$(differs "$DIR/a.png" "$DIR/b.png")
[ -n "$ac" ] && [ -n "$ab" ] || { echo "style     png-diff said nothing" >&2; exit 1; }

# **BOTH DIRECTIONS.** Without the second, a build that never draws a surface
# at all passes this check with three identical figures.
fail=0
if ! awk "BEGIN{exit !($ac <= 0.5)}"; then
  echo "style     hiding the surface changed the figure by ${ac}% of pixels;" >&2
  echo "style     it should leave the cartoon exactly as it was." >&2
  fail=1
fi
if ! awk "BEGIN{exit !($ab >= 5.0)}"; then
  echo "style     adding a surface changed only ${ab}% of pixels, so this" >&2
  echo "style     check cannot tell whether hiding one works." >&2
  fail=1
fi
[ "$fail" = 0 ] || exit 1

echo "style     hide the surface leaves the cartoon (${ac}% differ) and the"
echo "style     surface was really there (${ab}% differ when drawn)"
