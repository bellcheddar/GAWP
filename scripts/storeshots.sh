#!/bin/bash
# **THE STORE SCREENSHOTS, WITH NO SCREEN — 2026-12-29.**
#
# Marc, travelling, the Mac locked: *"i am travelling in the UK and the
# screen is off, do the screenshots using another method"*, then *"i want
# full independency from the screen going forward"*.
#
# `shots.sh` captures a real window. That needs a session that is unlocked
# and a display at scale 2, and it had neither: `resources/appstore/
# screenshots/HOW.md` records; `STALE.md` had `04-gpcr-helices.png` blocked on
# exactly this since 2026-12-10, and the panel here is 1920x1080 at scale 1,
# so a window capture could not reach 2880x1800 even unlocked.
#
# This needs no window at all. Two offscreen passes:
#
#   1. `gawp-cli run <shot>.gawp --export … --annotate --out fig.png`
#      renders the FIGURE through the real executor, so `look at …` and
#      `select …` are honoured — `--storeshot`'s own mini-pipeline knows
#      neither and would frame the whole kinase where 02 wants the pocket.
#   2. `GAWP --storeshot … --figure fig.png --script <shot>.gawp` draws the
#      CHROME with `ImageRenderer`, which works at scale 2 whatever the
#      display is, and composites the figure where the Metal canvas goes.
#
# Both read the same .gawp file, so the margin cannot describe a different
# script from the one in the picture.
#
# **`--annotate` BECAUSE THE NETWORK IS ON.** Marc, same day: *"the network
# is on, so the screenshots should reflect network on"*. A kinase's motifs
# are KLIFS's; without the flag 01 renders a grey cartoon and the margin
# says `colour the protein by motif · not drawn`, which is honest and is
# not the app people buy. Off by default everywhere else so the gate stays
# offline — `BUILD.md` R7.
set -uo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

APP=build/GAWP.app/Contents/MacOS/GAWP
CLI=.build/release/gawp-cli

# **BOTH BINARIES, BUILT HERE.**
#
# Every shot is two programs: `gawp-cli` draws the figure and the app draws
# the chrome around it. `bundle.sh` builds the app and NOT the tool, so a
# fix that touched both — `motifSource`, 2026-12-29 — reached the chrome
# and not the figure, and the website's 7LCJ came out lying on its side
# under a legend that had already picked up the fix. One picture, two
# binaries, one of them stale, and nothing said so.
#
# GAWP_SHOTS_NO_BUILD=1 skips this, for a run that has just built.
if [ -z "${GAWP_SHOTS_NO_BUILD:-}" ]; then
  export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
  swift build -c release --product gawp-cli >/dev/null 2>&1 \
    || { echo "FAILED  gawp-cli did not build" >&2; exit 1; }
  ./scripts/bundle.sh >/dev/null 2>&1 \
    || { echo "FAILED  the app did not bundle" >&2; exit 1; }
fi
# **TWO SETS OF SHOTS, ONE GENERATOR.** The App Store's eight by default;
# the website's own two (`resources/site/full`, GLP-1R, used by
# `site-images.py` for the `gpcr` and `drug` figures) when OUT and SCRIPTS
# name them. They were taken by hand with `shots.sh` and went stale on
# 2026-12-04 while the eight were re-shot, which is the whole argument for
# not having a second script.
OUT=${OUT:-resources/appstore/screenshots}
SCRIPTS=${SCRIPTS:-$OUT/scripts}
# **THE SANDBOX DECIDES WHERE THESE LIVE.** A path handed to the app on the
# command line is not a user-selected file, so a sandboxed GAWP may not read
# it anywhere outside its container — the same reason `shots.sh` stages the
# script. Both inputs and the output go in the container and are copied back.
DATA="$HOME/Library/Containers/com.mdeller.gawp/Data"
SIZE=${SIZE:-1440x900}
# Copied into the container so the sandboxed app can read it; empty when
# GAWP_EXTRA_CIF is unset, which is every run but the website's.
mkdir -p "$DATA/extra-cif"
rm -f "$DATA"/extra-cif/*.cif 2>/dev/null || true
if [ -n "${GAWP_EXTRA_CIF:-}" ] && [ -d "$GAWP_EXTRA_CIF" ]; then
  cp "$GAWP_EXTRA_CIF"/*.cif "$DATA/extra-cif/" 2>/dev/null || true
fi
SCHEME=${SCHEME:-dark}

[ -x "$APP" ] || { echo "no app: run scripts/bundle.sh first" >&2; exit 1; }
[ -x "$CLI" ] || { echo "no cli: swift build -c release --product gawp-cli" >&2; exit 1; }
[ -d "$DATA" ] || { echo "no container at $DATA" >&2; exit 1; }

only=${1:-}
rc=0
made=0
for s in "$SCRIPTS"/*.gawp; do
  base=$(basename "$s" .gawp)
  [ -z "$only" ] || [ "$base" = "$only" ] || continue
  png="$OUT/$base.png"
  # `# shots:` passes extra flags to the app — `--helppage` for 08,
  # `--panel interactions` for 03, whose picture IS the open panel.
  #
  # **THE FIGURE DEPENDS ON `load`, NOT ON THE FLAGS.** It used to be
  # "any shot with flags has no figure", which was true only while 08 was
  # the one shot with either; the moment 03 asked for a panel it lost its
  # figure and became a picture of 1UBQ.
  flags=$(grep -m1 '^# shots:' "$s" | sed 's/^# shots: *//')
  cp "$s" "$DATA/shot-current.gawp"
  # **A STRUCTURE THAT IS NOT A SAMPLE, staged where the sandbox can read
  # it.** `GAWP_EXTRA_CIF` names a directory of structures that are NOT in
  # `fixtures/cif` — the website's 7LCJ, which must not join the advertised
  # samples list to make two pictures. Searched last by both binaries, so
  # it can never shadow a shipped fixture; the app gets the copy inside its
  # container, because a sandboxed app cannot read the project tree.
  # **THE OUTPUT MUST BE NEW, and that is checked rather than hoped.**
  #
  # 05-surface exited 0 and wrote nothing, so the copy below picked up the
  # PREVIOUS shot still sitting in the container: `05-surface.png` was a
  # picture of 4AMJ with 04's script in the margin, the right size, not a
  # flat field, and `shot-check.sh` passed it. A stale file that survives
  # every check is worse than a missing one.
  rm -f "${DATA:?}/shot-out.png"
  figarg=()
  if grep -q '^load ' "$s"; then
    if ! "$CLI" run "$s" --export nature-single --annotate --bare \
         --out "$DATA/shot-figure.png" > "$DATA/fig-$base.log" 2>&1; then
      echo "FAILED  $base — the figure did not render:" >&2
      tail -3 "$DATA/fig-$base.log" >&2
      rc=1
      continue
    fi
    figarg=(--figure "$DATA/shot-figure.png")
  fi
  # shellcheck disable=SC2086
  if ! timeout 420 env GAWP_EXTRA_CIF="$DATA/extra-cif" \
       "$APP" -ApplePersistenceIgnoreState YES \
       --storeshot "$DATA/shot-out.png" "$SCHEME" "$SIZE" \
       --annotate ${figarg[@]+"${figarg[@]}"} \
       --script "$DATA/shot-current.gawp" \
       $flags > "$DATA/shot-$base.log" 2>&1; then
    echo "FAILED  $base — the chrome did not render:" >&2
    tail -3 "$DATA/shot-$base.log" >&2
    rc=1
    continue
  fi
  if [ ! -f "$DATA/shot-out.png" ]; then
    echo "FAILED  $base — the app exited 0 and wrote no image:" >&2
    tail -3 "$DATA/shot-$base.log" >&2
    rc=1
    continue
  fi
  cp "$DATA/shot-out.png" "$png"
  # **CHECKED, NOT ASSUMED.** `shot-check.sh` refuses a wrong size and a
  # flat field; a generator that writes a plausible file and reports success
  # is how `04-gpcr-helices.png` stayed stale for nineteen days.
  # **POINTS IN, PIXELS OUT.** `ImageRenderer` draws at scale 2 whatever
  # the display is -- which is the whole reason this works on a 1x panel --
  # so 1440x900 points is the 2880x1800 the store asks for.
  want="$(( ${SIZE%x*} * 2 ))x$(( ${SIZE#*x} * 2 ))"
  if ! ./scripts/shot-check.sh "$png" "$want" >/dev/null 2>&1; then
    px=$(sips -g pixelWidth -g pixelHeight "$png" 2>/dev/null | tr -d ' \n')
    echo "FAILED  $base — shot-check refused it ($px)" >&2
    rc=1
    continue
  fi
  echo "shot      $base"
  made=$((made + 1))
done

echo "storeshots $made written, rc=$rc"
exit $rc
