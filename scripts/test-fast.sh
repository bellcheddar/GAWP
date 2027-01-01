#!/usr/bin/env bash

# **A STALE TOTAL IS WORSE THAN NO TOTAL.**
#
# The count is written at the end of a SUCCESSFUL run, so a failed run used
# to leave the previous run's number sitting in the file. Measured: ten new
# tests were added, the suite failed, and the recorded figure did not move --
# the release table was updated from a number produced before the tests
# existed. Removing it here means a failed run leaves NOTHING, and every
# reader of it already treats missing as an error.
rm -f "${GAWP_TEST_TOTAL:-/tmp/gawp-test-total}"
# test-fast.sh — the whole suite, with the targets overlapped.
#
# WHY THIS EXISTS. `swift test` runs the package's EIGHT test targets one
# after another: 52.5 + 38.2 + 20.1 + 18.8 + 13.8 s and three trivial ones,
# which is the 149 s it takes. The bundles are already built, share nothing
# but the committed fixtures, and each writes to its own $TMPDIR path, so
# they can run at the same time. Measured: 149 s → 118 s, 1,114 tests green.
#
# WHY ONLY 21% AND NOT 2.8×. The theoretical floor is the longest bundle,
# 52.5 s. It does not get close, because swift-testing ALREADY parallelises
# within each bundle — the 24 cores were never idle, so overlapping the
# targets wins only the tail of each one. The suite is CPU-bound, and past
# this point the only lever is sampling less, which is a trade against
# assurance rather than a speed-up.
#
# NOT A REPLACEMENT FOR `swift test`. This runs what is already BUILT, so it
# cannot tell you the package still compiles, and `xcrun xctest` is a macOS
# path. `ci.sh` keeps using `swift test`.
set -u
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

# `GAWP_TESTS_BUILT=1` is the gate saying it has just built them: a
# debug build here would throw away the release build it has running
# (`ci.sh`, "every debug build before the release one"). Nobody else
# should set it; a stale bundle is a test run of yesterday's code.
if [ -n "${GAWP_TESTS_BUILT:-}" ]; then
  echo "── build (already done by the caller) ──"
else
  echo "── build ──"
  swift build --build-tests || exit 1
fi

T="${TMPDIR:-/tmp}/gawp-test-fast"
rm -rf "$T"; mkdir -p "$T"

# **THE BUNDLES ARE NAMED BEFORE THEY RUN, so a bundle that dies can be
# missed.**
#
# The aggregation below walks `$T/*.rc`, which only exists for a bundle that
# finished. A bundle whose process is KILLED writes no rc file, the loop
# never sees it, and the total is summed over the survivors -- while the
# message said "across 8 bundles" from a hard-coded 8. Measured on
# 2026-12-06: GAWPRenderTests was killed mid-test under the memory pressure
# of eight parallel bundles, left a 42 KB log with no failure in it and no
# rc, and the run hung in `wait`. Had it not hung it would have reported
# green over seven bundles and written a total missing 516 tests to the file
# the release table reads.
#
# That is a guard that cannot fail: nothing compared the number of results
# to the number of bundles. Now the names are captured first and every one
# of them must come back.
expected=""
for b in .build/debug/*.xctest; do
  expected="$expected $(basename "$b" .xctest)"
done
set -- $expected
echo "── $# bundles, together ──"
# **GIVING THE GPU BUNDLE THE MACHINE TO ITSELF WAS TRIED AND IS WORSE.**
#
# The reasoning was that GAWPRenderTests cost 620 s beside the other seven
# against 293 s alone, so the other seven were stealing the GPU. Run alone
# it cost **611 s**, and the split schedule made the whole stage 811 s
# instead of 620 s. There was no contention to recover: the 293 s was a bad
# number of mine, and the right reading of 620 s is simply that this bundle
# IS the stage while the other seven finish inside its shadow.
#
# Which is also why cutting GAWPCorpusTests and GAWPGrammarTests from 744 s
# to 66 s between them moved the stage by 8 s. The per-bundle line below is
# what makes that visible, and it is the reason this comment can be written.
# **ONE SUITE PER PROCESS, FROM ONE QUEUE** (2027-01-01). This was a loop
# starting `xcrun xctest` once per bundle, and the stage took as long as
# the slowest bundle: 1,226 s. `test-pool.py` says why a bundle is too big
# a unit and checks that every test a bundle lists was run. It writes the
# same three files per bundle the loop wrote, so what follows is unchanged.
GAWP_SKIP_PERF=1 python3 -I scripts/test-pool.py "$T" .build/debug/*.xctest

total=0; bad=0; missing=""
for n in $expected; do
  [ -f "$T/$n.rc" ] || missing="$missing $n"
done
if [ -n "$missing" ]; then
  echo "  ✘ no result from:$missing"
  echo "    (killed or crashed -- its tests are NOT in any total below)"
  echo "  logs in $T"
  exit 1
fi
for r in "$T"/*.rc; do
  n=$(basename "$r" .rc)
  rc=$(cat "$r")
  c=$(sed 's/\x1b\[[0-9;]*m//g' "$T/$n.log" \
      | grep -oE "Test run with [0-9]+ tests?" | awk '{s+=$4} END {print s+0}')
  total=$((total + c))
  if [ "$rc" -ne 0 ]; then
    bad=$((bad + 1))
    echo "  ✘ $n"
    sed 's/\x1b\[[0-9;]*m//g' "$T/$n.log" | grep -E "✘|error:" | head -4
  fi
done

echo
if [ "$bad" -eq 0 ]; then
  echo "  $total tests passed across $# bundles"
  # **THE COUNT, WHERE NOTHING CAN GARBLE IT.**
  #
  # CI used to recover this by grepping its own captured log. That log
  # carries the runner's progress display -- carriage returns and cursor
  # codes, 1,044 non-printable bytes in the run that exposed this -- so
  # `grep` decided the file was BINARY and matched nothing, and the count
  # came out 0 one line below CI printing "1404 tests passed across 8
  # bundles". Forcing text with `-a` then produced TWO totals, 1404 and a
  # stale 1336, because a redraw can leave an older one in the stream.
  #
  # A number a reader will act on should not be recovered by parsing a
  # terminal transcript. It is written here, once, as plain text.
  printf '%s\n' "$total" > "${GAWP_TEST_TOTAL:-/tmp/gawp-test-total}"
  # **WHICH BUNDLE IS THE LONG POLE, every run.**
  #
  # These run in parallel, so the stage costs what the SLOWEST one costs
  # and nothing else matters to the wall clock. Without this line that was
  # invisible: GAWPCorpusTests and GAWPGrammarTests were cut from 744 s to
  # 66 s between them and the stage moved by 8 s, because neither was ever
  # the pole. Work aimed at a number nobody printed.
  for f in "$T"/*.secs; do
    [ -f "$f" ] || continue
    printf '%6ss  %s\n' "$(cat "$f")" "$(basename "$f" .secs)"
  done | sort -rn | head -8
else
  echo "  $bad bundle(s) failed — logs in $T"
  exit 1
fi
