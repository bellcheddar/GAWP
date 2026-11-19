#!/usr/bin/env bash
# GAWP CI — must stay green at every commit (BUILD.md R5).
# swift-testing macros require the full Xcode toolchain; xcode-select points at
# CommandLineTools on this host, so DEVELOPER_DIR is set here rather than changing
# system state with `xcode-select -s`. Decision logged in BUILD.md.
set -euo pipefail
cd "$(dirname "$0")/.."
PWD_SAVE="$PWD"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
echo "── build ──"; swift build
echo "── test  ──"; swift test
# The BUNDLE is a separate artifact from the executable: `swift build` compiles
# GAWPApp, but only `bundle.sh` produces something macOS will give a window to,
# and only it exercises the xattr-strip-then-sign path that iCloud breaks. A
# green CI that never built the thing a user launches is not green.
echo "── bundle ──"; ./scripts/bundle.sh "$@"

# THE VIEWPORT ACTUALLY DRAWS. Not a source-level assertion that the wiring
# exists — a measurement of frames and atoms from the launched application.
#
# This exists because `MetalCanvas` declared a per-frame draw callback that
# nothing ever called, and the whole test suite stayed green: every test
# asserted the WIRING, which was real, and none asserted that a frame is
# produced. A frame count can tell those apart and a source scan cannot.
#
# It needs a window server, so it is skipped rather than failed in a headless
# session — a check that cannot run must say so instead of passing quietly.
if [ "$(launchctl managername 2>/dev/null)" = "Aqua" ]; then
  echo "── frames ──"
  ./build/GAWP.app/Contents/MacOS/GAWP --open 1ubq --frametest 3
  # FROM A DIFFERENT DIRECTORY, because the app resolved fixtures against the
  # working directory and so loaded nothing unless launched from the project
  # root — while passing every test, all of which ran from the project root.
  # A check that only ever runs in the one condition that works is not a check.
  # THE BUDGET, IN THE APP. §2's 8.3 ms was measured offscreen; this measures
  # the shipped application's own command buffers at a scale no committed
  # fixture reaches. 500k rather than 2M so CI stays quick — the 2M figure is
  # in BENCHMARKS.md and is reproduced with --stress 2000000.
  echo "── budget ──"
  ./build/GAWP.app/Contents/MacOS/GAWP --stress 500000 --frametest 3
  # TASK 4.1's acceptance: "surface visible during drag". A raymarched surface
  # must hold the frame budget where a meshed one cannot — rebuilding the mesh
  # for ubiquitin takes 0.44 s, which is two frames per second.
  echo "── surface ──"
  ./build/GAWP.app/Contents/MacOS/GAWP --open 1ubq --surface --frametest 3
  echo "── frames (outside the checkout) ──"
  ( cd / && "$PWD_SAVE/build/GAWP.app/Contents/MacOS/GAWP" \
      --open 1ubq --frametest 2 )
else
  echo "── frames ── skipped: no window server (needs an Aqua session)"
fi
# THE WHOLE WORKFLOW, end to end: a .gawp script in, a figure out. This is what
# the tool is FOR, and until today it did not exist — `run` validated and wrote
# nothing, `render` took one statement. A CI that never runs a script has never
# checked the thing the user actually does.
echo "── script ──"
cat > /tmp/gawp-ci.gawp <<'SCRIPT'
load 1ubq
hide water
show the protein as cartoon
colour the protein by chain
export at 1200x900 as png
SCRIPT
./.build/release/gawp-cli run /tmp/gawp-ci.gawp \
  --export nature-single --out /tmp/gawp-ci.png
test -s /tmp/gawp-ci.png || { echo "no figure written"; exit 1; }
# TIER B MUST CHANGE THE PIXELS. Twenty samples that produced the same image as
# one would be twenty times the work for nothing, and the only evidence either
# way is a comparison.
./.build/release/gawp-cli run /tmp/gawp-ci.gawp --export nature-single \
  --out /tmp/gawp-ci-1.png --samples 1 >/dev/null
cmp -s /tmp/gawp-ci.png /tmp/gawp-ci-1.png \
  && { echo "tier B changed nothing"; exit 1; } || true
# TIER C. §2 budgets a publication render under one second; this traces one and
# says how long it took, so the claim is measured on every build rather than
# computed by a cost model about a renderer that may not exist.
echo "── tier C ──"
./.build/release/gawp-cli pathtrace fixtures/cif/1ubq.cif /tmp/gawp-ci-pt.png \
  --samples 64 --bounces 3
test -s /tmp/gawp-ci-pt.png || { echo "no traced figure"; exit 1; }
# And denoised, which is the configuration a figure would actually use.
./.build/release/gawp-cli pathtrace fixtures/cif/1ubq.cif \
  /tmp/gawp-ci-pt-dn.png --samples 8 --bounces 3 --denoise
test -s /tmp/gawp-ci-pt-dn.png || { echo "no denoised figure"; exit 1; }
# TASK 4.3 — a raymarched density isosurface, contour as a uniform.
# A REAL MULTIMERIC ASSEMBLY. Every other fixture is a monomer whose assembly
# is the identity, so until 1HHO was committed nothing could catch a pass that
# ignored the assembly transforms — and the cartoon pass did.
echo "── assembly ──"
cat > /tmp/gawp-ci-hb.gawp <<'SCRIPT'
load 1hho
hide water
show the protein as cartoon
colour the protein by chain
export at 1200x900 as png
SCRIPT
# Captured to a file rather than piped into `grep -q`: with `set -o pipefail`,
# grep exits on its first match, the producer dies of SIGPIPE, and the pipeline
# reports failure having matched perfectly well.
./.build/release/gawp-cli run /tmp/gawp-ci-hb.gawp --export nature-single \
  --out /tmp/gawp-ci-hb.png > /tmp/gawp-ci-hb.log 2>&1
grep -q "assembly  2 copies" /tmp/gawp-ci-hb.log \
  || { echo "the biological assembly was not built"; exit 1; }
# NUCLEIC ACID. Every other fixture is a protein, which is why `the protein`
# matched any polymer and the ribbon's break threshold was wrong for a
# backbone it had never seen.
echo "── nucleic ──"
./.build/release/gawp-cli render fixtures/cif/1bna.cif /tmp/gawp-ci-dna.png \
  "show the nucleic acid as cartoon in deep blue" > /tmp/gawp-ci-dna.log 2>&1
grep -q "2 segments" /tmp/gawp-ci-dna.log \
  || { echo "the DNA duplex did not build two backbone ribbons"; exit 1; }
echo "── density ──"
./.build/release/gawp-cli density fixtures/cif/1ubq.cif /tmp/gawp-ci-map.png \
  --sigma 1.5
test -s /tmp/gawp-ci-map.png || { echo "no density figure"; exit 1; }
echo "── done  ──"
