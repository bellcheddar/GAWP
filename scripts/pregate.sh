#!/usr/bin/env bash
# pregate.sh — the two minutes before the twenty.
#
# WHY THIS EXISTS, with the numbers that bought it. On 2026-12-08 four
# consecutive `ci.sh` runs were spent on one change. Every one of the four
# failures was an ordinary unit-test failure:
#
#   a band edge quantised onto the wrong side of 50     LoadDefaultsTests
#   a palette width sum copied into three files         three bundles
#   a `@State` the reset path did not clear             SessionResetTests
#   four tests reading source text, not behaviour       ColourSchemeTests
#
# Each would have been found by a filtered run in under a minute. They cost
# about eighty minutes, because the gate is all-or-nothing and nothing may
# run beside it. THE GATE IS NOT THE PROBLEM — it found them. Having no
# cheaper way to ask the same question was.
#
# WHAT THIS IS NOT. It is not the gate and it does not replace it. It builds,
# and it runs the test bundles for what you have touched, with the four
# GPU-bound suites skipped by name. It never runs the app, posts a click,
# packages anything, or checks a version. A green pre-gate means "worth
# running the gate", never "ready".
#
# It names what it skipped, every run. A subset that does not say so is a
# green light for work it never looked at.
set -u
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

# **ONE RUN AT A TIME, for the same reason `ci.sh` refuses.** Two runs share
# every path they write, and a build started beside a gate wedged the
# SwiftPM lock on the day this script was written.
#
# A FIRST VERSION OF THIS GUARD REFUSED TO RUN AT ALL. It asked `pgrep` for
# other copies of itself and excluded `$$` — but pgrep also matches the
# subshell the script runs in, so every invocation found a second pid and
# refused. The guard was written, run once, and seen to be wrong: it said
# "another pregate.sh is running (pid 81135 81137)" about itself.
#
# `mkdir` is atomic, so the directory IS the lock. The pid inside it says
# who holds it, and a lock whose holder is gone is taken over rather than
# obeyed — otherwise one crash blocks every run after it.
LOCK="${TMPDIR:-/tmp}/gawp-pregate.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
  held=$(cat "$LOCK/pid" 2>/dev/null || echo "")
  if [ -n "$held" ] && kill -0 "$held" 2>/dev/null; then
    echo "pregate   another pregate.sh is running (pid $held)." >&2
    echo "          Two runs share every path they write. Wait for it." >&2
    exit 1
  fi
  echo "pregate   taking over a lock whose holder ($held) is gone."
fi
echo "$$" > "$LOCK/pid"
trap 'rm -rf "$LOCK"' EXIT

# **AND NEVER BESIDE THE GATE, which builds the same tree.**
#
# This asked `pgrep -f "scripts/ci.sh"` and refused on any match — which
# matched THE SHELL THAT INVOKED IT, because the command line that happened
# to start this script contained the string. It refused with "ci.sh is
# running (pid 81366 81368)" while no gate was running at all. Asking the
# process table what a command line contains is asking the wrong question.
#
# `ci.sh` already holds a lock directory with its pid in it. Reading that is
# the same mechanism rather than a second guess at it, and it cannot be
# fooled by what anyone typed.
CI_LOCK="${TMPDIR:-/tmp}/gawp-ci.lock"
if [ -f "$CI_LOCK/pid" ]; then
  gate=$(cat "$CI_LOCK/pid" 2>/dev/null || echo "")
  if [ -n "$gate" ] && kill -0 "$gate" 2>/dev/null; then
    echo "pregate   ci.sh holds its lock (pid $gate)." >&2
    echo "          Nothing else builds while the gate reads the sources." >&2
    exit 1
  fi
fi

t0=$(date +%s)
echo "── build ──"
swift build --build-tests || { echo "pregate   the package does not compile." >&2; exit 1; }
t_build=$(( $(date +%s) - t0 ))
echo "          $t_build s"

# WHICH BUNDLES. From the working tree, because that is what you changed.
# A test bundle's own directory maps to itself; a source target maps to its
# bundle AND to GAWPStyleTests, which holds the rules that read the sources.
changed=$(git status --porcelain | awk '{print $NF}')
bundles=""
add() { case " $bundles " in *" $1 "*) ;; *) bundles="$bundles $1" ;; esac; }
for f in $changed; do
  case "$f" in
    Tests/*)   add "$(echo "$f" | cut -d/ -f2)" ;;
    Sources/*) tgt=$(echo "$f" | cut -d/ -f2)
               add "${tgt}Tests"
               # The source-reading rules live here and break on edits
               # anywhere, which is how four of them failed today.
               add "GAWPStyleTests" ;;
    *.md)      add "GAWPStyleTests" ;;   # the docs the rules read
  esac
done
# Nothing recognised: everything cheap, rather than nothing.
[ -n "$(echo $bundles)" ] || bundles="GAWPStyleTests GAWPDataTests GAWPRenderTests"

# Only bundles that exist.
have=""
for b in $bundles; do
  [ -d ".build/debug/$b.xctest" ] && have="$have $b"
done
[ -n "$(echo $have)" ] || { echo "pregate   no test bundle matches what changed."; exit 0; }

T="${TMPDIR:-/tmp}/gawp-pregate"
rm -rf "$T"; mkdir -p "$T"
set -- $have
echo "── $# bundle(s), together ──"
echo "          $(echo $have)"

pids=""
for b in $have; do
  ( start=$(date +%s)
    GAWP_SKIP_PERF=1 GAWP_FAST=1 xcrun xctest ".build/debug/$b.xctest" \
      > "$T/$b.log" 2>&1
    echo "$?" > "$T/$b.rc"
    echo "$(( $(date +%s) - start ))" > "$T/$b.secs" ) &
  pids="$pids $!"
done
for p in $pids; do wait "$p"; done

bad=0; total=0
for b in $have; do
  rc=$(cat "$T/$b.rc" 2>/dev/null || echo 1)
  secs=$(cat "$T/$b.secs" 2>/dev/null || echo "?")
  n=$(sed 's/\x1b\[[0-9;]*m//g' "$T/$b.log" \
      | grep -oE "Test run with [0-9]+ tests?" | awk '{s+=$4} END {print s+0}')
  total=$((total + n))
  if [ "$rc" -ne 0 ]; then
    bad=$((bad + 1))
    echo "  ✘ $b — ${secs}s"
    sed 's/\x1b\[[0-9;]*m//g' "$T/$b.log" | grep -E "✘ Test|error:" | head -5
  else
    printf "  ok %-20s %4ss  %5s tests\n" "$b" "$secs" "$n"
  fi
done

echo
echo "pregate   SKIPPED, and the gate is the only thing that runs them:"
echo "            · the four GPU-bound suites (1,008 s of the suite's wall"
echo "              clock on 24 cores, 613 s on one — they thrash)"
echo "            · every bundle not listed above"
echo "            · the app, every click, the package, the versions"
echo "pregate   $total tests in $(( $(date +%s) - t0 )) s. Green here means"
echo "          WORTH GATING, not ready."
[ "$bad" -eq 0 ] || exit 1
