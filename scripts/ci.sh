#!/usr/bin/env bash
# GAWP CI — must stay green at every commit (BUILD.md R5).
# swift-testing macros require the full Xcode toolchain; xcode-select points at
# CommandLineTools on this host, so DEVELOPER_DIR is set here rather than changing
# system state with `xcode-select -s`. Decision logged in BUILD.md.
set -euo pipefail

# **THE EGRESS LEDGER GOES SOMEWHERE TEMPORARY FOR THE WHOLE RUN.**
#
# `gawp-cli fetch` writes to `fixtures/pdb/egress.jsonl` by default, which is
# COMMITTED, and reads `GAWP_EGRESS_LEDGER` to go elsewhere — `main.swift`
# says so in as many words: "so a CI run can point it at a temporary path and
# leave the record alone". Nothing set it. `phase123-audit.sh` fetches four
# times with `--air-gap`, so every CI run appended to a tracked file and left
# the tree dirty; the fixture-reproducibility stage added today is what
# finally noticed, by failing on a file no generator had touched.
#
# Exported once, here, rather than per stage: a stage added later inherits it
# without anyone remembering, which is the failure this is.
export GAWP_EGRESS_LEDGER="${TMPDIR:-/tmp}/gawp-ci-egress.$$.jsonl"
trap 'rm -f "$GAWP_EGRESS_LEDGER"' EXIT

# RE-EXEC UNDER `caffeinate` SO THE FRAME CHECKS CAN ACTUALLY RUN.
#
# Four stages below need a window server that is drawing. A sleeping display
# has no vsync, so CADisplayLink never fires, and they skip aloud with
# "DISPLAY ASLEEP". Skipping aloud is right, and it was working as designed.
#
# What was wrong was leaving it to chance. Those four stages skipped on every
# run for a whole session, the app went visually unverified, and the skip was
# reported as an environmental limit rather than as something the script could
# fix. It can: `-u` asserts user activity, which WAKES the display; `-dims`
# keeps it and the system awake for the rest of the run. With them, the same
# four stages pass at 60 fps, including the 500,000-atom budget stage.
#
# The guard is `GAWP_CAFFEINATED` rather than a check on caffeinate itself, so
# this re-execs exactly once and `exec` keeps the exit status honest.
if [ -z "${GAWP_CAFFEINATED-}" ] && command -v caffeinate >/dev/null 2>&1; then
  export GAWP_CAFFEINATED=1
  # Through the interpreter, NOT `exec caffeinate … "$0"`: that form runs the
  # script as a program and needs the execute bit, so `bash scripts/ci.sh`
  # on a copy without it dies with 126 before a single test runs.
  exec caffeinate -dimsu "${BASH:-bash}" "$0" "$@"
fi

cd "$(dirname "$0")/.."
PWD_SAVE="$PWD"

# ONE RUN AT A TIME, AND THE REASON IS A FALSE FAILURE, NOT TIDINESS.
#
# Every stage writes to a fixed path under /tmp: the test log, the release log
# and its return code, the bundle log, the screenshots. Two runs at once share
# all of them. One such overlap printed `1252 tests passed across 8 bundles`
# and then `0 tests ran`, because the count is read back from a log the other
# run had just truncated, and the run failed on a claim about the README that
# was never in question.
#
# The direction of that failure was luck. The same race can hand one run
# ANOTHER run's log, so a suite that crashed reads back a full count and the
# run passes. A check that reads a well-known temp path can read someone
# else's answer.
#
# Renaming 190 paths would also fix it; refusing to overlap fixes it in six
# lines and takes the SwiftPM lock contention with it.
# **NOTHING HERE WAS TIMED, WHICH IS WHY NOBODY KNEW WHERE THE TIME WENT.**
#
# Marc asked on 2026-12-08 why a gate takes twenty minutes. The test stage
# was then measured and fixed — GAWPRenderTests 1,008 s -> 293 s — and the
# gate still took 1,014 s, so about 700 s is in these thirty-odd stages and
# not one of them reported its cost. A number nobody has is a number nobody
# can argue with.
#
# `stage` prints the header it replaces and records what the PREVIOUS stage
# cost. The slowest are listed at the end, so the next change of this kind
# starts from a measurement rather than a guess.
_stage_at=$(date +%s)
_stage_now=""
_stage_file="${TMPDIR:-/tmp}/gawp-ci-stages.$$"
: > "$_stage_file"
stage() {
  if [ -n "$_stage_now" ]; then
    printf '%s|%s\n' "$(( $(date +%s) - _stage_at ))" "$_stage_now" \
      >> "$_stage_file"
  fi
  _stage_now="$1"
  _stage_at=$(date +%s)
  # **PRINTED WITH `printf`, NOT `echo "── ... ──"`.**
  #
  # It was written as that echo, and the same pass that rewrote every stage
  # header into a `stage` call rewrote THIS LINE TOO — so `stage` called
  # itself, bash ran out of stack, and the gate died with signal 11 after
  # 84 s having written not one line of output. A script that edits a file
  # it is part of edits itself.
  printf '\xe2\x94\x80\xe2\x94\x80 %s \xe2\x94\x80\xe2\x94\x80\n' "$1"
}

lockdir="${TMPDIR:-/tmp}/gawp-ci.lock"
if ! mkdir "$lockdir" 2>/dev/null; then
  other=$(cat "$lockdir/pid" 2>/dev/null || echo "")
  if [ -n "$other" ] && kill -0 "$other" 2>/dev/null; then
    echo "ci        another ci.sh is already running (pid $other)." >&2
    echo "ci        Two runs share every /tmp path they write, so this one" >&2
    echo "ci        would read the other's logs. Wait for it, or stop it." >&2
    exit 1
  fi
  # A lock left behind by a run that was killed. Say so rather than hanging.
  echo "ci        taking over a stale lock from pid ${other:-unknown}"
  rm -rf "$lockdir"
  mkdir "$lockdir"
fi
echo $$ > "$lockdir/pid"

# **THE SESSION STAYS AWAKE FOR THE WHOLE RUN, WHICH `caffeinate -dimsu
# ./scripts/ci.sh` DOES NOT DO.** `-u` holds "the user is active" for five
# seconds by default and `-t` is ignored when a utility is given, so every
# unattended gate looked idle for nineteen of its twenty minutes, the screen
# saver started, and its password setting turned that into a locked session —
# which is why the interaction stage has reported COULD NOT MEASURE on nearly
# every overnight run. The assertion has to be taken separately. See
# `stay-awake.sh`.
. "$(dirname "$0")/stay-awake.sh"
stay_awake_begin 14400

# **ONE TRAP, BECAUSE A SECOND `trap ... EXIT` REPLACES THE FIRST.** The
# ledger's own `trap` above was silently discarded by this one, so every run
# since has left its temporary ledger in /tmp.
trap 'rm -rf "$lockdir"; rm -f "$GAWP_EGRESS_LEDGER"; stay_awake_end' EXIT
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
# **THE GATE REFUSES TO RUN AS THE PRE-GATE, BY NAME.**
#
# `scripts/pregate.sh` sets GAWP_FAST=1, which disables the four GPU-bound
# suites in GAWPRenderTests — 1,008 s of the suite's wall clock. That is the
# right trade for a two-minute check before the twenty-minute one, and it
# would be a silent hole here: the gate would print a green it had not
# earned, over 500 tests it never ran.
#
# The count check below would catch it too, since RELEASE_REVIEW states an
# exact figure. This refuses first, and says which variable and why, because
# a failure that names its cause costs one run and a count mismatch costs
# three.
if [ -n "${GAWP_FAST-}" ]; then
  echo "ci        REFUSED: GAWP_FAST is set, and that is the pre-gate's flag." >&2
  echo "          It disables the four GPU-bound suites in GAWPRenderTests," >&2
  echo "          so this run would report a green over tests it never ran." >&2
  echo "          Run ./scripts/pregate.sh for the fast check, or unset it." >&2
  exit 1
fi

stage "build"
# **A VALUE COMPUTED AND NEVER READ IS A FEATURE THAT IS NOT WIRED**, and the
# compiler already says so.
#
# On 2026-11-25 the `--script` harness held THREE of them in one function:
# `saidPart` and `refusedPart`, which assembled a refusal's reason that was
# never printed, so a refused line reported the word `refused` and no cause;
# and `changed`, the scene-fingerprint comparison, which a comment forty lines
# below asserted "still decides between `said` and `silent`" and which nothing
# read, so statements that demonstrably changed the scene were tallied under
# "changed nothing and said nothing".
#
# All three had been reported on every build since they were written. They
# survived because `swift build` prints the four unused-dependency warnings
# first and nobody reads past them. So this stage reads past them: an unused
# binding in OUR OWN sources stops the build, and the package-level noise is
# left alone because it is not ours to fix here.
#
# THE WHOLE CLASS, not the three instances. "Built but not wired" is this
# project's signature defect -- a view composed by nothing, a model with no
# caller, a function tested five ways and never invoked -- and a dead local is
# the one variety the compiler can see by itself.
#
# **WHAT IT DOES NOT CATCH, stated so nobody trusts it further than it goes:**
# an INCREMENTAL build re-emits warnings only for modules it recompiled, so a
# dead binding in an untouched module passes here. It is a gate on what
# changed, which is what a CI run is for, and the clean release build later in
# this script is what sees the rest. Verified on 2026-11-25 by building the
# whole tree from a fresh scratch path: 374 steps, no dead bindings anywhere
# in Sources or Tests.
swift build 2>&1 | tee /tmp/gawp-ci-build.log
# **THE COLOUR CODES, which made the first version of this gate silent.**
# `swift build` writes SGR escapes even into a pipe, so the line reads
# `warning: <ESC>[1;39minitialization of immutable value ...` and a pattern
# expecting those two words adjacent matches nothing. Caught by planting a
# dead binding on purpose and watching the gate pass. Stripped first, then
# matched.
dead=$(sed $'s/\x1b\\[[0-9;]*m//g' /tmp/gawp-ci-build.log \
       | grep -E "^/Users/.*/(Sources|Tests)/.*warning: (initialization of immutable value|variable) .*(was never used|was written to, but never read)" \
       | sort -u || true)
if [ -n "$dead" ]; then
  echo "error: values computed and never read, in our own sources:" >&2
  echo "$dead" >&2
  echo "       Each is either a feature that is not wired or a line to delete." >&2
  echo "       Three of these hid a harness that could not report a refusal." >&2
  exit 1
fi
# THE DOCUMENTED COUNTS ARE CHECKED AGAINST THE REAL ONE.
#
# `DocumentedCountTests` guards the README from inside the suite, but it can
# only check that the claimed figure has four digits — not that it is TRUE. If
# the suite shrank to 1,050, the README's "Over 1,100" would be false and that
# guard would still pass, because a test cannot count the suite it is part of.
#
# Here it can: the run has just happened and printed its totals. So the floors
# the README and RELEASE_REVIEW state are compared against the number the
# runner actually reported.
# THE EIGHT TEST TARGETS, OVERLAPPED.
#
# `swift test` runs them one after another: 149 s, measured. They are already
# built by then, share nothing but the committed fixtures, and each writes to
# its own $TMPDIR, so they can run at the same time — 114 s for the SAME 1,133
# tests, verified by comparing both counts.
#
# It is not a weaker run. `test-fast.sh` starts with `swift build
# --build-tests`, so compilation is still checked, and the bundles it executes
# are the ones `swift test` would have executed.
#
# The floor is now one bundle: GAWPCorpusTests at 108 s, which is 326 s of
# test work at about 3× parallelism. Overlapping the other seven around it is
# most of what there is to win without doing less work.
# THE RELEASE BUILD, STARTED NOW AND COLLECTED LATER.
#
# Two things here were wrong until 2026-11-20.
#
# FIRST, CI NEVER BUILT WHAT IT DEPENDS ON. Both audits run
# `./.build/release/gawp-cli`, and no script in this repo built it — `ci.sh`
# builds debug, `bundle.sh` builds `--product GAWPApp`. It passed here only
# because a release build happened to be lying around from manual runs.
# Measured on a clean one: **9 passed, 59 failed**, and the 9 are the checks
# that grep source rather than run the binary.
#
# SECOND, IT COST 44 SECONDS OF WALL CLOCK FOR NOTHING. `bundle.sh` triggered
# the release compile as a side effect, after the tests had finished. But the
# eight test bundles run through `xcrun xctest` and hold no SwiftPM lock, so a
# release build can proceed throughout. It is started here and collected before
# the first thing that needs it.
# **EVERY DEBUG BUILD BEFORE THE RELEASE ONE** (2027-01-01).
#
# A debug build invalidates the release build in the same `.build`.
# Measured, with no source changed between them: `swift build
# --build-tests`, then `swift build -c release --product GAWPApp` —
# 182 s, a full recompile; the same release line run twice in a row —
# 3 s. This gate built release here, in the background; `test-fast.sh`
# then built the tests in debug, having waited three minutes on the
# build lock to do it; and `bundle.sh` built release again from nothing.
# That was six minutes of every run: the release compile twice, and the
# tests idle behind the first one.
#
# So the tests are built here, before release starts, and `test-fast.sh`
# is told they are (`GAWP_TESTS_BUILT`). Nothing after this line may
# build debug until `bundle.sh` has run.
stage "build the tests"
swift build --build-tests > /tmp/gawp-ci-build-tests.log 2>&1 || {
  sed $'s/\x1b\\[[0-9;]*m//g' /tmp/gawp-ci-build-tests.log \
    | grep -E "error" | head -20 >&2
  echo "error: the test bundles did not build" >&2
  exit 1
}

stage "release (background)"
( swift build -c release > /tmp/gawp-ci-release.log 2>&1; echo $? > /tmp/gawp-ci-release.rc ) &
releasepid=$!

stage "test "
GAWP_TESTS_BUILT=1 ./scripts/test-fast.sh 2>&1 | tee /tmp/gawp-ci-test.log
testrc=${PIPESTATUS[0]}
[ "$testrc" -eq 0 ] || exit "$testrc"

# **`grep` TREATED THE LOG AS BINARY AND MATCHED NOTHING.**
#
# The runner's progress display writes carriage returns and cursor codes, so
# the log carries non-printable bytes — 1,044 of them in the run that found
# this. Without `-a`, grep decides the file is binary and prints nothing at
# all, so `actual` came out 0 while the very next line of CI's own output
# read "1404 tests passed across 8 bundles". The guard then failed, which is
# exactly what it was rewritten to do rather than die silently; the count it
# was given was simply wrong.
#
# AND THE SUM WAS WRONG TOO. A redraw can leave an earlier total in the
# stream, so the same log held 1404 and 1336 and `awk '{s+=$1}'` would have
# reported 2740 — a number larger than the suite, which no check would have
# questioned because every check here asks whether the count is big enough.
# `test-fast.sh` prints ONE total line, so the LAST one is the answer.
actual=$(cat /tmp/gawp-test-total 2>/dev/null || true)
case "$actual" in
  ''|*[!0-9]*)
    echo "error: the test run did not state a total in /tmp/gawp-test-total" >&2
    echo "       got: '$actual'. Every check below reads this number, and a" >&2
    echo "       check fed a wrong count is worse than no check at all." >&2
    exit 1 ;;
esac
echo "      $actual tests ran"

# README: "Over 1,100 tests green" — a floor, so the real count must clear it.
# **A GREP THAT FINDS NOTHING KILLS THIS SCRIPT, SILENTLY.**
#
# `set -euo pipefail` plus a command substitution containing a pipeline is the
# combination BENCHMARKS.md already records twice: when `grep` matches nothing
# it exits 1, `pipefail` propagates that, and `set -e` aborts — with no
# message, in the middle of a check whose whole job is to shout.
#
# Measured on 2026-11-22: the release table read "**0 tests**", the pattern
# below could not match it, and CI exited 1 after printing the test count and
# nothing else. Three runs were spent looking for a failing test.
#
# `|| true` makes the variable empty instead, and the emptiness is then
# CHECKED rather than skipped over.
# **AND THE PATTERN HAD STOPPED MATCHING THE README, so this check had
# been doing nothing.** It looked for "Over N tests green", a FLOOR. The
# README states an exact figure now — "**3,021 tests green**" — and has for
# long enough that nobody noticed, because an empty `claimed` was treated as
# nothing to check. That is the same hole the RELEASE_REVIEW check below had
# on 2026-11-22, in the same stage, fixed there and not here: a guard that
# cannot fail for the value a broken extraction produces is not a guard.
#
# Both wordings are accepted, and an absent count is now a failure. The
# count itself is guarded for magnitude by `DocumentedCountTests` and for
# correctness by `cite-counts.sh` at the moment it is written; what this adds
# is that the README may not claim MORE than the run reported.
# **EVERY CLAIM, AND THEY MUST AGREE WITH EACH OTHER.**
#
# This matched "N tests green" and took `head -1`, so the README's SECOND
# statement of the count -- the one in the coverage paragraph, written
# `**3,512 tests**` with no "green" after it -- was invisible both to
# this check and to the rewriter below. On 2026-12-24 the gate rewrote
# line 75 to 3,518, passed, and left line 315 saying 3,512: one number
# written from the run, one drifting, in the file a reader meets first.
#
# A floor alone cannot catch that, because an UNDER-claim clears a floor.
# So the claims are required to agree before the floor is applied, which
# is the property that actually failed. Same shape as the two script
# sources and the caller counted by grep.
# **THE BADGE SPELLS ITS COMMA %2C AND ITS SPACE %20.**
#
# This scan exists to stop a reader meeting two numbers for one suite,
# and for as long as it has existed the README's FIRST test figure — the
# shields.io badge on line 5 — has been invisible to it: "tests-3%2C446
# %20green" matches no pattern looking for "3,446 tests". The badge sat
# 160 tests behind the prose, which is exactly the thing the error below
# refuses, and the check reported one claim and passed.
#
# So decode the percent-escapes first and scan the decoded text. The
# badge is a claim like any other, and it is the one a reader sees
# before anything else.
decoded=$(sed 's/%2C/,/g; s/%20/ /g' README.md)
# Two spellings, because the badge puts its number AFTER the word:
# the prose says "3,606 tests" and the badge says "tests-3,446 green".
# Decoding alone left the badge unmatched and the check still green.
all_claims=$(printf '%s\n' "$decoded" \
             | grep -oE "[0-9][0-9,]{2,} tests|tests-[0-9][0-9,]{2,} green" \
             | grep -oE "[0-9][0-9,]{2,}" | tr -d ',' | sort -un || true)
if [ "$(printf '%s\n' "$all_claims" | grep -c .)" -gt 1 ]; then
  echo "error: README states more than one test count: $(printf '%s ' $all_claims)" >&2
  echo "       a reader meeting two numbers for one suite cannot tell" >&2
  echo "       which is the measurement and which is the leftover." >&2
  exit 1
fi
claimed=$(printf '%s\n' "$all_claims" | head -1)
if [ -z "$claimed" ]; then
  echo "error: README states no test count at all; the run reported $actual" >&2
  echo "       the number a reader sees first is absent, and nothing" >&2
  echo "       contradicts an absent claim." >&2
  exit 1
fi
if [ "$actual" -lt "$claimed" ]; then
  echo "error: README claims $claimed tests; the run reported $actual" >&2
  echo "       a count the suite no longer reaches is a false claim, not a stale one." >&2
  exit 1
fi

# RELEASE_REVIEW §1's benchmark table states an exact figure, not a floor.
# **THE PATTERN USED TO REQUIRE FOUR DIGITS, SO "0 tests" SLIPPED THROUGH.**
#
# `[0-9],?[0-9]{3}` cannot match `0`, so a table reading "**0 tests, 0
# failures**" left `stated` empty and this check skipped itself — silently,
# while the document claimed the suite was empty. That happened on
# 2026-11-22 from a shell substitution that produced no number, and the
# release table then said zero through a full CI pass that reported green.
#
# A guard that cannot fail for the value a broken substitution produces is
# not a guard. The pattern now matches any count, and a table with NO count
# at all is itself a failure rather than a skip.
stated=$(grep -oE "\*\*[0-9][0-9,]* tests, 0 failures" RELEASE_REVIEW.md \
         | grep -oE "[0-9][0-9,]*" | tr -d ',' | head -1 || true)
if [ -z "$stated" ]; then
  echo "error: RELEASE_REVIEW §1 states no test count at all" >&2
  echo "       the run reported $actual. That table is what a release" >&2
  echo "       signer reads first, and an absent number is worse than a" >&2
  echo "       stale one: nothing contradicts it." >&2
  exit 1
fi
# **A DROP IS A DEFECT; A RISE IS BOOKKEEPING.**
#
# The dangerous case is a count that FALLS, because the way it falls by
# accident is a whole bundle silently not running — hundreds of tests at a
# time. Deleting a handful of tests on purpose is routine and happens in
# the same commit as the code they covered.
#
# 2% of the suite is about fifty tests, which no deliberate deletion
# reaches and no lost bundle misses. Same shape as `cite-counts.sh`'s drop
# guard on the citation counts, and for the same reason.
if [ "$actual" -lt "$stated" ]; then
  floor=$(( stated - stated / 50 ))
  if [ "$actual" -lt "$floor" ]; then
    echo "error: the suite reported $actual tests, down from the $stated" >&2
    echo "       RELEASE_REVIEW states — more than 2% fewer. A count that" >&2
    echo "       falls this far is a bundle that stopped running, not a" >&2
    echo "       test somebody deleted on purpose." >&2
    exit 1
  fi
fi
if [ "$stated" -ne "$actual" ]; then
  # **THE GATE WRITES THE NUMBER IT JUST MEASURED, rather than aborting
  # ten minutes of checks because a human typed the old one.**
  #
  # This used to `exit 1` here. Its own comment, four lines down, records
  # what that cost: "the count was guessed and corrected by this check
  # seven times in one day, 1,140 through 1,183, each costing a full CI
  # pass". The fix applied then was to PRINT the command that computes the
  # number — a hint, not a cure, and on 2026-12-02 it cost two more runs
  # at 2,395 → 2,403.
  #
  # What the guard is for is that §1's table never states a FALSE figure,
  # because that table is what a release signer reads first. Writing the
  # measured number satisfies that completely and cannot go stale. What
  # genuinely deserves a hard stop is a table with no number at all, and a
  # count that has fallen — both are above, both still fail.
  #
  # The README's own figure is updated here too. It is cited and it was
  # NOT checked: the floor pattern above matches "Over N tests green" and
  # the README says "**2,403 tests green**", so that grep found nothing,
  # `claimed` came out empty and the check skipped itself. Two cited
  # numbers, one of them unguarded, both now written from the run.
  perl -i -pe "s/\*\*[0-9][0-9,]* tests, 0 failures/**$(printf "%'d" "$actual" | tr -d '\n') tests, 0 failures/" RELEASE_REVIEW.md
  perl -i -pe "s/\*\*[0-9][0-9,]* tests green\*\*/**$(printf "%'d" "$actual" | tr -d '\n') tests green**/" README.md
  # **AND THE SECOND ONE, which went unwritten for as long as it went
  # unchecked.** `**N tests**` with no "green" is the coverage
  # paragraph's own citation of the same suite.
  perl -i -pe "s/\*\*[0-9][0-9,]* tests\*\*/**$(printf "%'d" "$actual" | tr -d '\n') tests**/" README.md
  # **AND THE THIRD: THE BADGE, which is the first number a reader meets.**
  #
  # It was never rewritten because it does not look like the others --
  # shields.io spells the comma %2C and the space %20, so the badge reads
  # `tests-3%2C446%20green`. It drifted 160 tests behind the prose, and the
  # duplicate-count scan above could not see it either.
  #
  # Rewriting the prose and not the badge is worse than rewriting neither:
  # every green run would re-open the gap this run has just closed.
  badge_count=$(printf "%'d" "$actual" | tr -d '\n' | sed 's/,/%2C/g')
  perl -i -pe "s/tests-[0-9][0-9%C]*%20green/tests-${badge_count}%20green/" README.md
  echo "      cited test count updated: $stated → $actual (README and RELEASE_REVIEW)"
fi
# The BUNDLE is a separate artifact from the executable: `swift build` compiles
# GAWPApp, but only `bundle.sh` produces something macOS will give a window to,
# and only it exercises the xattr-strip-then-sign path that iCloud breaks. A
# green CI that never built the thing a user launches is not green.
wait "$releasepid"
if [ "$(cat /tmp/gawp-ci-release.rc 2>/dev/null)" != "0" ]; then
  echo "error: the release build failed:" >&2
  tail -20 /tmp/gawp-ci-release.log >&2
  exit 1
fi
echo "      release build collected"

stage "bundle"; ./scripts/bundle.sh "$@"

# SIGNING SURVIVES THE iCloud STAMPS, AND SAYS WHY WHEN IT DOES NOT.
#
# 2026-11-22: CI failed here with "error: ad-hoc signing failed" and no cause,
# because the line ended in `2>/dev/null`. The cause was
# `com.apple.FinderInfo` and `com.apple.fileprovider.fpfs#P`, which iCloud
# puts on anything inside Documents and which codesign refuses as "resource
# fork, Finder information, or similar detritus". The real-identity path signs
# a staging copy outside the tree; the ad-hoc path signs in place.
#
# It is a RACE, which is why it survived a session: the same command succeeded
# by hand an hour before CI tripped on it. A race that is reproduced only by
# waiting is a race nobody tests, so the stamp is applied deliberately here.
# An all-zero FinderInfo is DROPPED rather than stored, so the value below is
# non-zero: the first version of this test stamped zeros, proved nothing, and
# passed.
stamp="54455854 74747874 00000000 00000000 00000000 00000000 00000000 00000000"
xattr -wx com.apple.FinderInfo "$stamp" build/GAWP.app
# Positive control: the stamp must really break signing, or the test below
# passes for no reason.
if codesign --force --options runtime --entitlements resources/GAWP.entitlements \
            --sign - build/GAWP.app >/dev/null 2>&1; then
  echo "bundle    THE STAMP NO LONGER BREAKS SIGNING, so the test below" >&2
  echo "          proves nothing. Re-derive it before trusting this stage." >&2
  exit 1
fi
xattr -wx com.apple.FinderInfo "$stamp" build/GAWP.app
if ! ./scripts/bundle.sh "$@" > "${TMPDIR:-/tmp}/gawp-ci-stamp.log" 2>&1; then
  echo "bundle    A STAMPED BUNDLE BROKE THE BUILD:" >&2
  tail -10 "${TMPDIR:-/tmp}/gawp-ci-stamp.log" >&2; exit 1
fi
# And the failure path names codesign's own reason rather than four words.
ent_bad="${TMPDIR:-/tmp}/gawp-ci-bad.entitlements"
printf 'not a plist at all\n' > "$ent_bad"
if GAWP_ENTITLEMENTS="$ent_bad" ./scripts/bundle.sh "$@" \
     > "${TMPDIR:-/tmp}/gawp-ci-ent.log" 2>&1; then
  echo "bundle    A MALFORMED ENTITLEMENTS FILE WAS ACCEPTED" >&2
  rm -f "$ent_bad"; exit 1
fi
if ! grep -q "entitlement blob" "${TMPDIR:-/tmp}/gawp-ci-ent.log"; then
  echo "bundle    the signing failure did not report codesign's reason:" >&2
  tail -5 "${TMPDIR:-/tmp}/gawp-ci-ent.log" >&2
  rm -f "$ent_bad"; exit 1
fi
rm -f "$ent_bad"
# Leave a correctly signed default bundle for every stage after this one.
./scripts/bundle.sh "$@" > "${TMPDIR:-/tmp}/gawp-ci-stamp.log" 2>&1 || {
  echo "bundle    the restore build failed, so later stages would run" >&2
  echo "          against the malformed-entitlements bundle:" >&2
  tail -10 "${TMPDIR:-/tmp}/gawp-ci-stamp.log" >&2; exit 1; }
echo "bundle    signs through the iCloud stamps, names codesign's reason on failure"

# THE APP STORE BUILD NUMBER IS SETTABLE, AND A BAD ONE IS REFUSED.
#
# `CFBundleVersion` was hard-coded to 1. That uploads exactly once: App Store
# Connect requires a unique, increasing build number per marketing version and
# will not take 1 twice, not even after the first is deleted. The failure
# surfaces at upload, after signing, packaging and a wait in processing.
#
# So the version pair is env-settable and every rejection App Store Connect
# would make is made here instead. This stage asserts BOTH halves: that an
# override reaches the plist, and that each malformed value is refused. The
# second half is the one that matters, because a guard that cannot fail is not
# a guard, and the first version of this one could not see an empty string.
stage "versions"
# SAYS SO WHEN IT CANNOT BUILD. This was `>/dev/null 2>&1` with no error
# path, so under `set -e` a failed build aborted the whole run after printing
# the stage header and nothing else: ci=1 with no reason anywhere. The two
# builds below and the restore at the end had the same hole. A stage that can
# exit without saying why is the defect this file keeps finding elsewhere.
# **THE BUILD NUMBER IS THE MINOR VERSION** since 2026-11-25, so the
# override this stage exercises is `GAWP_MAJOR` plus a build, and the
# version it must produce is derived rather than given. `9.42` and not
# `9.9`: if `version.sh` ever stopped deriving, this would be the stage
# that said so.
GAWP_MAJOR=9 GAWP_BUILD_NUMBER=42 ./scripts/bundle.sh "$@" \
  > /tmp/gawp-ci-versions.log 2>&1 || {
    echo "versions  the 9.42 build failed:" >&2
    tail -20 /tmp/gawp-ci-versions.log >&2; exit 1; }
got_v=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" build/GAWP.app/Contents/Info.plist)
got_b=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" build/GAWP.app/Contents/Info.plist)
if [ "$got_v" != "9.42" ] || [ "$got_b" != "42" ]; then
  echo "versions  NOT DERIVED: plist says $got_v/$got_b, expected 9.42/42" >&2
  exit 1
fi
refused=0
# `GAWP_VERSION=1.4 GAWP_BUILD_NUMBER=34` is in this list because it is the
# mistake the scheme exists to prevent: two numbers that each look right and
# describe different builds. Without it the consistency guard in
# `version.sh` would be a guard nothing has ever run.
for bad in GAWP_BUILD_NUMBER= GAWP_BUILD_NUMBER=1.0 GAWP_BUILD_NUMBER=01 GAWP_BUILD_NUMBER=x            GAWP_VERSION= GAWP_VERSION=1.0.0.0 GAWP_VERSION=1..0 GAWP_VERSION=abc            GAWP_MAJOR= GAWP_MAJOR=01 GAWP_MAJOR=1.2; do
  if env "$bad" ./scripts/bundle.sh "$@" >/dev/null 2>&1; then
    echo "versions  ACCEPTED A VALUE THE APP STORE REFUSES: $bad" >&2
    exit 1
  fi
  refused=$((refused + 1))
done
# The mismatch case needs two variables, so it does not fit the loop above.
if env GAWP_VERSION=1.4 GAWP_BUILD_NUMBER=34 ./scripts/bundle.sh "$@" \
     >/dev/null 2>&1; then
  echo "versions  ACCEPTED 1.4 FOR BUILD 34: the version and the build number" >&2
  echo "versions  may disagree again, which is what the scheme forbids" >&2
  exit 1
fi
refused=$((refused + 1))
# Leaves the default bundle in place for every stage after this one, so a
# failure here is not cosmetic: everything downstream would test the 9.9/42
# bundle or the last refused one.
./scripts/bundle.sh "$@" > /tmp/gawp-ci-versions.log 2>&1 || {
    echo "versions  the restore build failed, so every later stage would" >&2
    echo "          have run against the wrong bundle:" >&2
    tail -20 /tmp/gawp-ci-versions.log >&2; exit 1; }
echo "versions  override reaches the plist, $refused malformed values refused"

# THE APP STORE PACKAGE BUILDS, AND THE WRONG CERTIFICATE IS REFUSED HERE.
#
# An App Store build and a Developer ID build are mutually exclusive, and the
# only certificate on this machine is the Developer ID one. Used for a store
# upload it is rejected after signing, packaging, uploading and processing: the
# first feedback is an email, hours later.
#
# So `appstore.sh` refuses it by name, and this stage proves the refusal works
# rather than trusting that it is written. The dry run also proves the
# entitlements STICK to the signed bundle, read back from the artefact, because
# a bundle signed with the Developer ID entitlements looks fine until upload.
# ── the privacy policy and the support page are generated ──────────────────
#
# They used to be a separate pair of pages at mdeller.com/gawp, checked by
# their own `make-web.py`. On 2026-12-05 they moved to gawp.mdeller.com as
# /privacy and /support, the old URLs became 301s, and `make-web.py` went
# with them: a generator whose output nobody serves is worse than no
# generator, because a stage here kept saying it was current.
#
# **THE CHECK DID NOT GO ANYWHERE.** Both documents are still generated
# from `resources/appstore/*.md`, by `make-site.py` now, and the stage
# below covers them along with the rest of the site. The failure that
# wrote the original stage — `klifs.net` and `gpcrdb.org` in the markdown
# and not in the served HTML, which claimed in its own first sentence to
# list every host — is caught in exactly the same place.

# ── the marketing site is generated too ────────────────────────────────────
#
# gawp.mdeller.com's grammar page is printed from `HelpContent` by
# `gawp-cli grammar`, its sources row from `Connectors.all` by `gawp-cli
# connectors --json`, and its Privacy and Support tabs are the same two
# markdown documents as the pages above. A verb added to the grammar or a
# connector added to the manifests changes that page, and the change has
# to be committed with it or the site quietly describes the previous
# release — which the sources row did for three connectors until
# 2026-12-05, while it was eight hand-written `<div>`s.
stage "marketing site"
if ! python3 ./scripts/make-site.py --check >/dev/null 2>&1; then
  echo "site      resources/site/web is not current. It is GENERATED from" >&2
  echo "          the shipping grammar: run ./scripts/make-site.py and" >&2
  echo "          commit the result." >&2
  python3 ./scripts/make-site.py --check >&2 || true
  exit 1
fi
echo "site      gawp.mdeller.com is generated from the grammar and the connectors, and current"
# **AND THE README, which nothing checked.** The page above is generated,
# so `--check` catches it going stale. The README's download block is
# WRITTEN by `readme-download.py` during a release and read by no test, so
# its size, version and SHA-256 could sit a release behind while this stage
# stayed green -- and the size was wrong by rounding in both surfaces at
# once until 2026-12-29.
if ! python3 ./scripts/readme-download.py --check; then
  echo "readme    README.md or privacy-policy.md disagrees with" >&2
  echo "          resources/site/download.json. Run" >&2
  echo "          python3 scripts/readme-download.py and commit it." >&2
  exit 1
fi

stage "appstore"
# `set -o pipefail` IS ON, SO AN ASSIGNMENT FROM A PIPELINE CAN END THE RUN
# WITH NOTHING PRINTED. This line used to be
#
#     pkg=$(./scripts/appstore.sh 2>/dev/null | sed -n 's/^appstore  wrote //p')
#
# and when `appstore.sh` failed, pipefail made the pipeline fail, `set -e`
# killed the script inside the command substitution, and the stage's own
# error message below was never reached: CI printed `── appstore ──` and
# exited 1. That is the same defect as the silent `── versions ──` stage,
# in the same file, three stages later, and `2>/dev/null` threw away the one
# thing that would have explained it.
appstore_log="${TMPDIR:-/tmp}/gawp-ci-appstore.$$.log"
if ! ./scripts/appstore.sh > "$appstore_log" 2>&1; then
  echo "appstore  THE DRY RUN FAILED:" >&2
  tail -20 "$appstore_log" >&2
  rm -f "$appstore_log"
  exit 1
fi
pkg=$(sed -n 's/^appstore  wrote //p' "$appstore_log")
rm -f "$appstore_log"
if [ -z "$pkg" ] || [ ! -f "$pkg" ]; then
  echo "appstore  DRY RUN PRODUCED NO PACKAGE" >&2
  exit 1
fi
case "$pkg" in
  *DRYRUN.pkg) : ;;
  *) echo "appstore  a dry run must be named DRYRUN, got $pkg" >&2; exit 1 ;;
esac
if ! pkgutil --payload-files "$pkg" 2>/dev/null | grep -q "^./GAWP.app$"; then
  echo "appstore  $pkg does not contain GAWP.app" >&2
  exit 1
fi
refused=0
try_refuse() {   # a description, then the environment that must be refused
  desc="$1"; shift
  if env "$@" ./scripts/appstore.sh >/dev/null 2>&1; then
    echo "appstore  ACCEPTED WHAT THE STORE REFUSES: $desc" >&2
    exit 1
  fi
  refused=$((refused + 1))
}
try_refuse "Developer ID as the app identity" \
  GAWP_SIGN_IDENTITY="Developer ID Application: x" GAWP_INSTALLER_IDENTITY=y
try_refuse "Developer ID as the installer identity" \
  GAWP_SIGN_IDENTITY="Apple Distribution: x" GAWP_INSTALLER_IDENTITY="Developer ID Installer: y"
try_refuse "a real submission with no profile" \
  GAWP_SIGN_IDENTITY="Apple Distribution: x" GAWP_INSTALLER_IDENTITY="Mac Installer Distribution: y"
try_refuse "a profile path that does not exist" \
  GAWP_SIGN_IDENTITY="Apple Distribution: x" GAWP_INSTALLER_IDENTITY="Mac Installer Distribution: y" \
  GAWP_PROFILE=/nope.provisionprofile
try_refuse "the Developer ID entitlements file" \
  GAWP_APPSTORE_ENTITLEMENTS=resources/GAWP.entitlements
try_refuse "an entitlements file that is not there" \
  GAWP_APPSTORE_ENTITLEMENTS=resources/nope.entitlements
rm -f "$pkg"
echo "appstore  dry-run pkg built and verified, $refused wrong configurations refused"

# ── the three variables a real submission needs ─────────────────────────────
#
# **`appstore.sh` EXITS 0 ON A DRY RUN, AND SO IT SHOULD.** Dry run is its
# default and it is loud about it: ad-hoc signature, unsigned package, the
# output named `-DRYRUN.pkg`. `upload.sh` then correctly skips a file with
# that name.
#
# One level up, that is a release which succeeded at every step and
# submitted nothing. It happened on 1.75 and came within one `ls` of
# happening on 1.76, both times because three `export` lines were not
# typed. `release-env.sh` finds all three instead of asking anyone to
# remember them, and REFUSES rather than leaving one empty, because an
# empty variable is the silent dry run it exists to prevent.
#
# It is a release-only file, so without this stage it would be exercised
# only by releases — which is how it would come to be broken at one. The
# keychain is not used here: a shimmed `security` on PATH drives both
# refusals, so the stage needs no certificate and no credential and runs
# on any machine.
stage "release-env"
shimdir="${TMPDIR:-/tmp}/gawp-ci-shim.$$"
mkdir -p "$shimdir"
# **A SUPERSET OF THE RUN'S TRAP, NOT A SECOND ONE.** A second `trap ...
# EXIT` REPLACES the first, which is written at the top of this file in as
# many words because it already cost every run its temporary ledger once.
# This stage exits on four separate failure paths, so it needs the shim
# directory in the trap, and therefore everything else that was in it.
trap 'rm -rf "$shimdir" "$lockdir"; rm -f "$GAWP_EGRESS_LEDGER"; stay_awake_end' EXIT
relenv=0

# NO CERTIFICATE AT ALL, on either channel.
printf '#!/bin/sh\nexit 0\n' > "$shimdir/security"
chmod +x "$shimdir/security"
for ch in appstore notarize; do
  out=$(PATH="$shimdir:$PATH" bash -c ". ./scripts/release-env.sh $ch" 2>&1) && {
    echo "release   $ch accepted an empty keychain: that IS the silent dry run" >&2
    exit 1; }
  case "$out" in
    *"certificate in the keychain"*) : ;;
    *) echo "release   $ch refused an empty keychain without saying what is missing:" >&2
       printf '%s\n' "$out" >&2; exit 1 ;;
  esac
  relenv=$((relenv + 1))
done

# AN UNKNOWN CHANNEL IS NOT THE DEFAULT. A typo must not quietly set up the
# store channel for a download release, or the other way about.
out=$(PATH="$shimdir:$PATH" bash -c '. ./scripts/release-env.sh frobnicate' 2>&1) && {
  echo "release   accepted an unknown channel" >&2; exit 1; }
case "$out" in
  *"unknown channel"*) : ;;
  *) echo "release   refused an unknown channel without naming it:" >&2
     printf '%s\n' "$out" >&2; exit 1 ;;
esac
relenv=$((relenv + 1))

# TWO THAT MATCH: which one is meant is not a script's decision.
cat > "$shimdir/security" <<'SHIM'
#!/bin/sh
cat <<'EOF'
  1) AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA "Apple Distribution: Marc Deller (SYNV8TWB5Z)"
  2) BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB "Apple Distribution: Marc Deller (OTHERTEAM)"
EOF
SHIM
chmod +x "$shimdir/security"
out=$(PATH="$shimdir:$PATH" bash -c '. ./scripts/release-env.sh' 2>&1) && {
  echo "release   picked one of two Apple Distribution certificates" >&2
  exit 1; }
case "$out" in
  *"OTHERTEAM"*) : ;;
  *) echo "release   refused two certificates without listing them:" >&2
     printf '%s\n' "$out" >&2; exit 1 ;;
esac
relenv=$((relenv + 1))

# A DEVELOPER ID CERTIFICATE IS THE WRONG ONE, and the likeliest to be in a
# keychain, because notarization uses it.
cat > "$shimdir/security" <<'SHIM'
#!/bin/sh
cat <<'EOF'
  1) AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA "Apple Distribution: Developer ID bogus (SYNV8TWB5Z)"
  2) BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB "3rd Party Mac Developer Installer: Marc Deller (SYNV8TWB5Z)"
EOF
SHIM
chmod +x "$shimdir/security"
out=$(PATH="$shimdir:$PATH" bash -c '. ./scripts/release-env.sh' 2>&1) && {
  echo "release   accepted a Developer ID certificate for the App Store" >&2
  exit 1; }
case "$out" in
  *"Developer ID"*) : ;;
  *) echo "release   refused a Developer ID certificate without saying so:" >&2
     printf '%s\n' "$out" >&2; exit 1 ;;
esac
relenv=$((relenv + 1))

# A PROFILE THAT IS NOT THERE. Both certificates present, so this is the
# only thing left to refuse.
cat > "$shimdir/security" <<'SHIM'
#!/bin/sh
cat <<'EOF'
  1) AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA "Apple Distribution: Marc Deller (SYNV8TWB5Z)"
  2) BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB "3rd Party Mac Developer Installer: Marc Deller (SYNV8TWB5Z)"
EOF
SHIM
chmod +x "$shimdir/security"
out=$(PATH="$shimdir:$PATH" GAWP_PROFILE="$shimdir/absent.provisionprofile" \
      bash -c '. ./scripts/release-env.sh' 2>&1) && {
  echo "release   accepted a profile path with no file at it" >&2
  exit 1; }
case "$out" in
  *"no provisioning profile at"*) : ;;
  *) echo "release   refused a missing profile without naming the path:" >&2
     printf '%s\n' "$out" >&2; exit 1 ;;
esac
relenv=$((relenv + 1))

# THE POSITIVE CONTROL, or the four refusals above prove only that the
# script always fails. Both certificates and a profile that exists.
touch "$shimdir/present.provisionprofile"
out=$(PATH="$shimdir:$PATH" GAWP_PROFILE="$shimdir/present.provisionprofile" \
      bash -c '. ./scripts/release-env.sh >/dev/null 2>&1
               echo "sign=[$GAWP_SIGN_IDENTITY]"
               echo "inst=[$GAWP_INSTALLER_IDENTITY]"') || {
  echo "release   refused a complete set:" >&2; printf '%s\n' "$out" >&2; exit 1; }
case "$out" in
  *"sign=[Apple Distribution: Marc Deller (SYNV8TWB5Z)]"*) : ;;
  *) echo "release   did not export the app identity: $out" >&2; exit 1 ;;
esac
case "$out" in
  *"inst=[3rd Party Mac Developer Installer: Marc Deller (SYNV8TWB5Z)]"*) : ;;
  *) echo "release   did not export the installer identity: $out" >&2; exit 1 ;;
esac
relenv=$((relenv + 1))

# **AND THE NOTARIZE CHANNEL MUST HAND OUT THE OTHER CERTIFICATE.** Both
# channels set `GAWP_SIGN_IDENTITY` and each of `notarize.sh` and
# `appstore.sh` refuses the other's certificate by name, so one value
# cannot serve both. The first draft of this file exported the store's for
# everything, which would have stopped `notarize.sh` dead on the next
# release. This is the check that would have caught it.
cat > "$shimdir/security" <<'SHIM'
#!/bin/sh
cat <<'EOF'
  1) AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA "Apple Distribution: Marc Deller (SYNV8TWB5Z)"
  2) BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB "3rd Party Mac Developer Installer: Marc Deller (SYNV8TWB5Z)"
  3) CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC "Developer ID Application: Marc Deller (SYNV8TWB5Z)"
EOF
SHIM
chmod +x "$shimdir/security"
out=$(PATH="$shimdir:$PATH" bash -c '. ./scripts/release-env.sh notarize >/dev/null 2>&1
                                     echo "sign=[$GAWP_SIGN_IDENTITY]"') || {
  echo "release   notarize refused a keychain holding a Developer ID:" >&2
  printf '%s\n' "$out" >&2; exit 1; }
case "$out" in
  *"sign=[Developer ID Application: Marc Deller (SYNV8TWB5Z)]"*) : ;;
  *) echo "release   notarize did not choose the Developer ID: $out" >&2; exit 1 ;;
esac
case "$out" in
  *"Apple Distribution"*)
    echo "release   notarize handed out the store certificate: $out" >&2
    exit 1 ;;
esac
relenv=$((relenv + 1))
rm -rf "$shimdir"
# Back to the run's own trap, NOT `trap - EXIT`, which would leave the rest
# of the gate with no cleanup at all.
trap 'rm -rf "$lockdir"; rm -f "$GAWP_EGRESS_LEDGER"; stay_awake_end' EXIT
echo "release   $relenv wrong or missing setups refused, both channels exported"

# ── how notarization authenticates ──────────────────────────────────────────
#
# **THE NOTARY KEYCHAIN PROFILE VANISHED ON 2026-12-11**, on a machine that
# had notarized four builds the day before, with the signing certificates
# still in the same keychain: `notarytool` answered "No Keychain password
# item found for profile: tagplex". Nothing here created it or removed it.
# It is invisible local state, made once by an interactive command, and a
# release step that depends on it works until the day it does not.
#
# `notarize.sh` now falls back to the App Store Connect API key, which is a
# file on disk that `credentials.sh` already finds. That fallback is
# release-only code and would otherwise be first exercised by the release
# that needs it — which is exactly how the profile came to be missed. A
# shimmed `xcrun` drives the choice here, so the stage needs no credential,
# no keychain and no network.
stage "notary-auth"
nshim="${TMPDIR:-/tmp}/gawp-ci-nshim.$$"
mkdir -p "$nshim"
trap 'rm -rf "$nshim" "$lockdir"; rm -f "$GAWP_EGRESS_LEDGER"; stay_awake_end' EXIT
notary=0

# `notarize.sh` runs a release build before it submits, which costs minutes
# and is not what is being tested, so it is asked to stop after the choice
# (`GAWP_NOTARY_CHECK_ONLY`). The shim answers `history` as asked.
mk_xcrun() {   # $1: does --keychain-profile work, $2: does --key work
  cat > "$nshim/xcrun" <<SHIM
#!/bin/sh
[ "\$1" = notarytool ] || exit 0
shift
case " \$* " in
  *" --keychain-profile "*) [ "$1" = yes ] && exit 0 || exit 1 ;;
  *" --key "*)              [ "$2" = yes ] && exit 0 || exit 1 ;;
esac
exit 1
SHIM
  chmod +x "$nshim/xcrun"
}

# Both available: the keychain profile is what has always been used and is
# chosen, so a working machine does not change behaviour.
mk_xcrun yes yes
out=$(cd . && PATH="$nshim:$PATH" ASC_KEY_PATH="$nshim/k.p8" ASC_KEY_ID=x \
      ASC_ISSUER_ID=y GAWP_NOTARY_CHECK_ONLY=1 \
      sh -c 'touch "$ASC_KEY_PATH"; ./scripts/notarize.sh' 2>&1 || true)
case "$out" in
  *"authenticating with keychain profile"*) : ;;
  *) echo "notary    did not prefer the keychain profile when it works:" >&2
     printf '%s\n' "$out" | head -5 >&2; exit 1 ;;
esac
notary=$((notary + 1))

# The profile gone, the key present: the case of 2026-12-11.
mk_xcrun no yes
out=$(PATH="$nshim:$PATH" ASC_KEY_PATH="$nshim/k.p8" ASC_KEY_ID=x \
      ASC_ISSUER_ID=y GAWP_NOTARY_CHECK_ONLY=1 \
      sh -c 'touch "$ASC_KEY_PATH"; ./scripts/notarize.sh' 2>&1 || true)
case "$out" in
  *"authenticating with the App Store Connect key"*) : ;;
  *) echo "notary    did not fall back to the API key:" >&2
     printf '%s\n' "$out" | head -5 >&2; exit 1 ;;
esac
notary=$((notary + 1))

# NEITHER: it must refuse, and name both ways of fixing it. Falling through
# to an unauthenticated submit is the failure this guards.
mk_xcrun no no
out=$(PATH="$nshim:$PATH" ASC_KEY_PATH="$nshim/k.p8" ASC_KEY_ID=x \
      ASC_ISSUER_ID=y GAWP_NOTARY_CHECK_ONLY=1 \
      sh -c 'touch "$ASC_KEY_PATH"; ./scripts/notarize.sh' 2>&1) && {
  echo "notary    notarized with no working credential at all" >&2; exit 1; }
case "$out" in
  *"no working credential"*) : ;;
  *) echo "notary    refused without saying why:" >&2
     printf '%s\n' "$out" | head -5 >&2; exit 1 ;;
esac
case "$out" in
  *"credentials.sh"*) : ;;
  *) echo "notary    refused without naming the API key as a way out" >&2
     exit 1 ;;
esac
notary=$((notary + 1))
rm -rf "$nshim"
trap 'rm -rf "$lockdir"; rm -f "$GAWP_EGRESS_LEDGER"; stay_awake_end' EXIT
echo "notary    $notary ways of authenticating chosen or refused as they should be"

# THE PORTAL CLIENT IS EXERCISED WITHOUT CREDENTIALS OR NETWORK.
#
# `asc.py` registers the bundle id, creates both certificates from the signing
# requests and creates the provisioning profile. The one thing Apple forbids is
# creating the app record: POST /v1/apps answers 403 for any key at any role.
#
# It cannot be tested against the live API here (R7: no network in tests, and
# no credential should ever be needed to run CI), so `--dry-run` prints the
# exact requests and this stage checks them. It generates THROWAWAY signing
# requests into a temp directory rather than reading `~/.gawp-signing`, so the
# stage always runs: a stage that skips when a file is absent is a stage that
# skips, and four of those went unnoticed for a session.
stage "asc"
ascdir="${TMPDIR:-/tmp}/gawp-ci-signing.$$"
rm -rf "$ascdir"
GAWP_SIGNING_DIR="$ascdir" ./scripts/make-csr.sh >/dev/null
test -f "$ascdir/apple-distribution.csr" || {
  echo "asc       make-csr.sh produced no request" >&2; exit 1; }
dry=$(GAWP_SIGNING_DIR="$ascdir" python3 ./scripts/asc.py all --dry-run 2>&1)
rm -rf "$ascdir"
# The four requests that must be there, and the one that must NOT.
for want in "POST /bundleIds" "POST /certificates" "POST /profiles" \
            "MAC_OS" "MAC_APP_STORE" "MAC_INSTALLER_DISTRIBUTION"; do
  case "$dry" in
    *"$want"*) : ;;
    *) echo "asc       dry run never asked for: $want" >&2; exit 1 ;;
  esac
done
case "$dry" in
  *"POST /apps"*)
    echo "asc       IT TRIED TO CREATE THE APP RECORD: Apple answers 403" >&2
    exit 1 ;;
esac
case "$dry" in
  *"BEGIN CERTIFICATE REQUEST"*)
    echo "asc       a dry run must not dump a signing request in full" >&2
    exit 1 ;;
esac
refused=0
# THE MESSAGE IS ASSERTED, NOT ONLY THE EXIT CODE.
#
# The first version of this checked that the command merely failed. With the
# credential checks deleted the script still "failed", by raising inside
# `jwt.encode` on an empty key, so the stage passed over a regression that
# replaced a clear refusal with a stack trace. A non-zero exit from the wrong
# branch proves nothing, and a traceback where a one-line explanation belongs
# is exactly the kind of thing CI should catch.
try_asc() {   # a description, the text stderr must contain, then the env
  desc="$1"; want="$2"; shift 2
  out=$(env "$@" python3 ./scripts/asc.py 2>&1) && {
    echo "asc       RAN WITHOUT WHAT IT NEEDS: $desc" >&2; exit 1; }
  case "$out" in
    *"$want"*) : ;;
    *) echo "asc       refused '$desc' without saying why." >&2
       echo "asc       wanted: $want" >&2
       echo "asc       got:    $(printf '%s' "$out" | tail -1)" >&2
       exit 1 ;;
  esac
  case "$out" in
    *Traceback*) echo "asc       '$desc' raised instead of explaining" >&2; exit 1 ;;
  esac
  refused=$((refused + 1))
}
try_asc "no credentials at all" "not set: APPLE_TEAM_ID" \
  APPLE_TEAM_ID= ASC_KEY_ID= ASC_ISSUER_ID= ASC_KEY_PATH=
try_asc "only some credentials" "not set: ASC_ISSUER_ID" \
  APPLE_TEAM_ID=x ASC_KEY_ID=x ASC_ISSUER_ID= ASC_KEY_PATH=
try_asc "a key path that does not exist" "ASC_KEY_PATH does not exist" \
  APPLE_TEAM_ID=x ASC_KEY_ID=x ASC_ISSUER_ID=x ASC_KEY_PATH=/nope.p8
if GAWP_SIGNING_DIR="${TMPDIR:-/tmp}/gawp-ci-absent.$$" \
   python3 ./scripts/asc.py certificates --dry-run >/dev/null 2>&1; then
  echo "asc       made a certificate with no signing request" >&2
  exit 1
fi
refused=$((refused + 1))
if python3 ./scripts/asc.py frobnicate --dry-run >/dev/null 2>&1; then
  echo "asc       accepted an unknown command" >&2
  exit 1
fi
refused=$((refused + 1))
# **`versions` IS READ-ONLY AND MUST STAY SO.** It is the command that
# answers "is this release going anywhere" — the question nine VALID builds
# behind one queued version record went unanswered on (`APPSTORE.md`). It is
# only ever run by hand at a release, so without this it would be exercised
# for the first time by the release it exists to check. A dry run exits 1
# because a GET returns nothing without credentials; that is not the
# question here.
vers=$(python3 ./scripts/asc.py versions --dry-run 2>&1 || true)
case "$vers" in
  *"POST "*|*"PATCH "*|*"DELETE "*)
    echo "asc       'versions' is not read-only any more:" >&2
    printf '%s\n' "$vers" >&2; exit 1 ;;
esac
case "$vers" in
  *Traceback*) echo "asc       'versions' raised on a dry run" >&2
               printf '%s\n' "$vers" >&2; exit 1 ;;
esac
case "$vers" in
  *"GET /apps?filter[bundleId]"*) : ;;
  *) echo "asc       'versions' never asked which app it is" >&2
     printf '%s\n' "$vers" >&2; exit 1 ;;
esac
refused=$((refused + 1))

# **AND `testflight`, for exactly the reason above, one surface over.** It
# answers "can a tester install this", which `processingState: VALID` does
# not: a build with export compliance unanswered is VALID and uninstallable.
# Added 2026-12-15 for a TestFlight-only release, and it would otherwise be
# run for the first time by that release. Same three checks: read-only,
# does not raise, and asks which app it is.
tf=$(python3 ./scripts/asc.py testflight --dry-run 2>&1 || true)
case "$tf" in
  *"POST "*|*"PATCH "*|*"DELETE "*)
    echo "asc       'testflight' is not read-only any more:" >&2
    printf '%s\n' "$tf" >&2; exit 1 ;;
esac
case "$tf" in
  *Traceback*) echo "asc       'testflight' raised on a dry run" >&2
               printf '%s\n' "$tf" >&2; exit 1 ;;
esac
case "$tf" in
  *"GET /apps?filter[bundleId]"*) : ;;
  *) echo "asc       'testflight' never asked which app it is" >&2
     printf '%s\n' "$tf" >&2; exit 1 ;;
esac
refused=$((refused + 1))
# A FLAG THAT IS NOT UNDERSTOOD MUST NOT BECOME A LIVE RUN. `asc.py --help`
# once printed nothing and performed the default command, which is `all`: the
# flag was filtered out of argv, no words were left, and a request for the
# usage text wrote to the developer portal. The stage below is the reason that
# cannot happen again quietly.
if ! out=$(python3 ./scripts/asc.py --help 2>&1); then
  echo "asc       --help exited non-zero" >&2; exit 1
fi
case "$out" in
  *"GET /"*|*"POST /"*|*registered*|*created*)
    echo "asc       --help DID WORK INSTEAD OF PRINTING USAGE:" >&2
    printf '%s\n' "$out" >&2; exit 1 ;;
esac
case "$out" in
  *"commands:"*) : ;;
  *) echo "asc       --help printed no usage" >&2; exit 1 ;;
esac
refused=$((refused + 1))
if python3 ./scripts/asc.py --frobnicate >/dev/null 2>&1; then
  echo "asc       accepted an unknown flag" >&2; exit 1
fi
refused=$((refused + 1))
if python3 ./scripts/asc.py all status --dry-run >/dev/null 2>&1; then
  echo "asc       accepted two commands at once" >&2; exit 1
fi
refused=$((refused + 1))
# **`submit` CHANGES A PUBLIC LISTING, so its refusals are the check.** It
# withdraws a submission from Apple's review queue, renames a version record
# and submits it. Nothing in a gate can rehearse that against a live portal,
# and nothing should try. What a gate CAN hold is that the command refuses
# to run without being told which version it is aiming at — the argument
# that stops a write landing on the wrong record — and that its two modes
# stay distinct, because the whole point of `--rehearse` is that it is not
# `--dry-run` and the whole point of `--dry-run` is that it reads nothing.
# THE MESSAGE, NOT THE EXIT CODE. `submit` exits non-zero in a dry run
# whatever happens, because a GET returns nothing without credentials, so
# `if ! asc.py submit --dry-run` passes just as happily when the command
# accepted the missing argument and died later for an unrelated reason.
# Checked by deleting the refusal and watching this stay green, 2026-12-11.
noversion=$(python3 ./scripts/asc.py submit --dry-run 2>&1 || true)
case "$noversion" in
  *"submit needs the version string"*) : ;;
  *) echo "asc       'submit' did not refuse a missing version:" >&2
     printf '%s\n' "$noversion" >&2; exit 1 ;;
esac
refused=$((refused + 1))
both=$(python3 ./scripts/asc.py submit 1.77 --dry-run --rehearse 2>&1 || true)
case "$both" in
  *"pick one"*) : ;;
  *) echo "asc       'submit' did not refuse --dry-run with --rehearse:" >&2
     printf '%s\n' "$both" >&2; exit 1 ;;
esac
refused=$((refused + 1))
# The dry run must still send nothing, even on the command that writes.
sub=$(python3 ./scripts/asc.py submit 1.77 --dry-run 2>&1 || true)
case "$sub" in
  *"POST "*|*"PATCH "*|*"DELETE "*)
    echo "asc       'submit --dry-run' tried to WRITE:" >&2
    printf '%s\n' "$sub" >&2; exit 1 ;;
esac
case "$sub" in
  *"NO CREDENTIALS USED"*) : ;;
  *) echo "asc       'submit --dry-run' did not say it sent nothing" >&2
     printf '%s\n' "$sub" >&2; exit 1 ;;
esac
refused=$((refused + 1))
echo "asc       dry run asks for the three Apple allows, never /apps, $refused refusals"

# ── certificate key ownership ───────────────────────────────────────────────
#
# A CERTIFICATE IN THE PORTAL SIGNS NOTHING. `asc.py` reported 'already exists'
# for two certificates issued in August against private keys that are not on
# this machine, exited 0, and bound the provisioning profile to one of them.
# Everything looked complete and no byte could be signed. The test it was
# missing is whether a certificate was issued against a key we hold, which is
# a question about public keys, so these are the two directions of that
# comparison plus the unreadable case.
# upload.sh TALKS TO APPLE, SO EVERY CHECK IT CAN MAKE LOCALLY IS TESTED
# LOCALLY. An upload takes minutes and reports by email, so a package that
# was never going to be accepted should be refused here, by name, before the
# first byte leaves. The pass case needs a real Apple Distribution identity
# and cannot run in CI; these are the refusals, which are what protect a
# round trip.
stage "package names"
# **THE TABLE THAT WAS VERIFIED BY HAND, ONCE.** `upload.sh` derives the git
# tag from the package's own filename, and `BENCHMARKS.md` recorded four
# cases "verified before it was trusted" — which is to say checked on one
# afternoon and never since. The names changed on 2026-12-10 (the version
# IS `$MAJOR.$BUILD`, so `GAWP-1.72-72.pkg` said 72 twice) and nothing would
# have caught the parse going wrong, because exercising it meant uploading
# something to Apple.
#
# Both shapes are here on purpose: Marc's ruling was that the new names
# apply going forward and nothing already written gets renamed, so a
# package built last week still has to tag.
while read -r pkg want; do
  [ -n "$pkg" ] || continue
  got=$(./scripts/pkg-tag.sh "$pkg" 2>/dev/null || true)
  [ "$want" = "-" ] && want=""
  if [ "$got" != "$want" ]; then
    echo "names     $pkg gave '$got', expected '${want:-nothing}'" >&2
    exit 1
  fi
done <<'NAMES'
GAWP-1.72.pkg build-1.72
GAWP-2.5.pkg build-2.5
GAWP-1.64-64.pkg build-1.64
GAWP-2.5-5.pkg build-2.5
GAWP-1.64-beta.pkg -
GAWP-1.72-DRYRUN.pkg -
GAWP-172.pkg -
something.pkg -
NAMES
echo "      8 package names map to the tag they should"

stage "upload"
ud="${TMPDIR:-/tmp}/gawp-ci-upload.$$"
rm -rf "$ud"; mkdir -p "$ud"
up_refused=0
up_try() {   # a description, the text stderr must contain, then the arguments
  desc="$1"; want="$2"; shift 2
  if out=$(./scripts/upload.sh "$@" 2>&1); then
    echo "upload    ACCEPTED WHAT THE STORE REFUSES: $desc" >&2
    printf '%s\n' "$out" | tail -3 >&2
    exit 1
  fi
  case "$out" in
    *"$want"*) : ;;
    *) echo "upload    refused '$desc' without saying why." >&2
       echo "upload    wanted: $want" >&2
       printf '%s\n' "$out" | tail -3 | sed 's/^/upload      /' >&2
       exit 1 ;;
  esac
  up_refused=$((up_refused + 1))
}
up_try "an unknown flag" "unknown flag" --frobnicate
up_try "a package that is not there" "no package at" "$ud/absent.pkg"
: > "$ud/GAWP-9.9-1-DRYRUN.pkg"
up_try "the dry-run package" "is the dry-run package" "$ud/GAWP-9.9-1-DRYRUN.pkg"
# An unsigned package, built here rather than faked, so the refusal is reading
# a real pkgutil verdict.
mkdir -p "$ud/root"
: > "$ud/root/placeholder"
pkgbuild --quiet --root "$ud/root" --identifier com.mdeller.gawp.citest \
         --version 9.9 "$ud/unsigned.pkg" 2>/dev/null
test -f "$ud/unsigned.pkg" || {
  echo "upload    pkgbuild produced nothing, so the signature refusal is untested" >&2
  exit 1; }
up_try "a package signed by nobody" "is not signed for the store" "$ud/unsigned.pkg"
rm -rf "$ud"
echo "upload    refuses $up_refused packages the store would reject"

# THE LOCK, TESTED FROM INSIDE THE RUN THAT HOLDS IT. A second invocation
# while this one is live must refuse and must change nothing: the refusal path
# runs before the pid file is written and before the EXIT trap is armed, so a
# nested run cannot release its parent's lock. That ordering is the whole
# safety of it, which is why it is asserted rather than read.
stage "one run at a time"
if nested=$(./scripts/ci.sh 2>&1); then
  echo "ci        A SECOND RUN STARTED WHILE THIS ONE HOLDS THE LOCK" >&2
  exit 1
fi
case "$nested" in
  *"another ci.sh is already running (pid $$)"*) : ;;
  *) echo "ci        the second run stopped for the wrong reason:" >&2
     printf '%s\n' "$nested" | tail -3 >&2; exit 1 ;;
esac
test -f "$lockdir/pid" || { echo "ci        the nested run removed the lock" >&2; exit 1; }
test "$(cat "$lockdir/pid")" = "$$" || {
  echo "ci        the nested run overwrote the lock's pid" >&2; exit 1; }
echo "ci        a second run refuses while this one holds the lock"

stage "cert keys"
kd="${TMPDIR:-/tmp}/gawp-ci-certkeys.$$"
rm -rf "$kd"; mkdir -p "$kd"; chmod 700 "$kd"
openssl genrsa -out "$kd/mine.key" 2048 2>/dev/null
openssl genrsa -out "$kd/other.key" 2048 2>/dev/null
# self-signed certificates stand in for Apple's: the fingerprint compares the
# public key, and a self-signed certificate carries the same one.
for who in mine other; do
  openssl req -new -x509 -key "$kd/$who.key" -out "$kd/$who.der" -outform DER \
      -days 1 -subj "/CN=ci $who" 2>/dev/null
done
certkeys=$(GAWP_SIGNING_DIR="$kd" python3 - "$kd" <<'PY'
import base64, importlib.util, sys
spec = importlib.util.spec_from_file_location("asc", "scripts/asc.py")
asc = importlib.util.module_from_spec(spec); spec.loader.exec_module(asc)
kd = sys.argv[1]
b64 = lambda name: base64.b64encode(open(f"{kd}/{name}.der", "rb").read()).decode()
mine = asc.local_key_fingerprint("mine")
if not mine:
    sys.exit("cert      could not fingerprint a key this machine holds")
if asc.certificate_fingerprint(b64("mine")) != mine:
    sys.exit("cert      A CERTIFICATE ISSUED AGAINST OUR OWN KEY READ AS FOREIGN")
if asc.certificate_fingerprint(b64("other")) == mine:
    sys.exit("cert      A CERTIFICATE FOR ANOTHER KEY READ AS OURS")
if asc.certificate_fingerprint("not base64 at all") is not None:
    sys.exit("cert      unreadable certificate content did not read as 'no match'")
if asc.local_key_fingerprint("absent") is not None:
    sys.exit("cert      a missing key did not read as 'no key'")
print("cert      key ownership: ours matches, another machine's does not, "
      "unreadable counts as neither")
PY
) || { printf '%s\n' "$certkeys" >&2; exit 1; }
printf '%s\n' "$certkeys"

# install-cert.sh must refuse a certificate that was not issued against the key
# beside it, BEFORE it touches the keychain. An import of a mismatched pair
# succeeds and creates no identity, and the failure then appears at `codesign`.
cp "$kd/mine.key" "$kd/apple-distribution.key"
cp "$kd/other.der" "$kd/apple-distribution.cer"
# The keychain this test names does not exist, on purpose: if the pairing
# check above is ever removed, the import that follows it must not be able to
# reach the login keychain. A regression then fails here instead of leaving a
# stray key behind, which is how this safeguard came to be written.
ci_kc="$kd/not-a-real.keychain-db"
if GAWP_SIGNING_DIR="$kd" GAWP_KEYCHAIN="$ci_kc" ./scripts/install-cert.sh >/dev/null 2>&1; then
  echo "cert      INSTALLED A CERTIFICATE THAT DOES NOT MATCH ITS KEY" >&2
  exit 1
fi
mismatch=$(GAWP_SIGNING_DIR="$kd" GAWP_KEYCHAIN="$ci_kc" ./scripts/install-cert.sh 2>&1 || true)
case "$mismatch" in
  *"WAS NOT ISSUED AGAINST"*) : ;;
  *) echo "cert      refused the mismatch without saying why:" >&2
     printf '%s\n' "$mismatch" >&2; exit 1 ;;
esac
rm -f "$kd/apple-distribution.cer"
absent=$(GAWP_SIGNING_DIR="$kd" GAWP_KEYCHAIN="$ci_kc" ./scripts/install-cert.sh 2>&1 || true)
case "$absent" in
  *"no certificate at"*) : ;;
  *) echo "cert      a missing certificate was not reported:" >&2
     printf '%s\n' "$absent" >&2; exit 1 ;;
esac
rm -rf "$kd"
echo "cert      install refuses a mismatched pair and a missing certificate"

# A PROFILE THAT EXISTS BY NAME IS NOT A PROFILE THAT SIGNS. The check used to
# return the moment the name matched. The profile created on 21 November had
# the right name and was bound to a certificate whose key is on another
# machine, which `codesign` reports as a profile problem and never as a
# certificate one. Profiles cannot be edited, only replaced, so the three
# cases below are reuse, replace, and create. No network: `call` is swapped
# for a recorder, which is also the only way to see that the replace path
# sends DELETE before POST rather than instead of it.
profile=$(GAWP_SIGNING_DIR="$kd" python3 - <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("asc", "scripts/asc.py")
asc = importlib.util.module_from_spec(spec); spec.loader.exec_module(asc)

def recorder(listed):
    sent = []
    def call(method, path, body=None, auth=None):
        sent.append(f"{method} {path}")
        if path.startswith("/profiles?"):
            if listed is None:
                return {"data": []}
            return {"data": [{"id": "P1",
                              "attributes": {"name": asc.PROFILE_NAME}}]}
        if path.endswith("/certificates"):
            return {"data": [{"id": c} for c in listed]}
        if method == "POST":
            return {"data": {"id": "P2"}}
        return {}
    return call, sent

ours = {"DISTRIBUTION": "CERT-OURS"}

asc.call, sent = recorder(["CERT-OURS"])
got = asc.ensure_profile(None, "BID", ours)
if got != "P1" or any(m.startswith(("DELETE", "POST")) for m in sent):
    sys.exit(f"cert      REPLACED A PROFILE THAT WAS ALREADY CORRECT: {sent}")

asc.call, sent = recorder(["CERT-THEIRS"])
got = asc.ensure_profile(None, "BID", ours)
if got != "P2":
    sys.exit("cert      did not return the replacement profile")
if "DELETE /profiles/P1" not in sent:
    sys.exit(f"cert      KEPT A PROFILE BOUND TO A CERTIFICATE WE CANNOT "
             f"SIGN WITH: {sent}")
if sent.index("DELETE /profiles/P1") > sent.index("POST /profiles"):
    sys.exit(f"cert      created the new profile before deleting the old "
             f"one, so the name collides: {sent}")

asc.call, sent = recorder(None)
got = asc.ensure_profile(None, "BID", ours)
if got != "P2" or any(m.startswith("DELETE") for m in sent):
    sys.exit(f"cert      first-time creation went wrong: {sent}")

print("cert      profile: reused when it lists our certificate, replaced "
      "when it does not, created when absent")
PY
) || { printf '%s\n' "$profile" >&2; exit 1; }
printf '%s\n' "$profile" | tail -1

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
# A GUI check runs only where it CAN. `launchctl managername` says Aqua
# whenever a session exists, which is not the same question as "can a frame be
# drawn" — a sleeping display has no vsync, so CADisplayLink never fires and a
# perfectly correct renderer produces nothing.
#
# The app answers that question itself and exits 3 for "did not run", distinct
# from 1 for "ran and drew nothing". Skipping aloud is the point: a CI failure
# that is nothing to do with the code teaches everyone to ignore the next real
# one, and this one cost an hour of hunting a regression that did not exist.
# A HANG MUST BECOME A FAILURE, not a wait.
#
# `--frametest 3` exits after three seconds — unless the window never appears,
# in which case `onAppear` never fires, the timer is never scheduled, and the
# app sits in its run loop forever. This ran it bare, so CI stopped dead with
# no output and no verdict, which is the worst thing a check can do: it looks
# exactly like a slow machine.
#
# Measured: that is not hypothetical. Moving `runFrameTest` into the wrong
# closure by one brace did precisely this, and the run sat for minutes before
# anyone looked.
#
# 60 s against a 3 s test is twenty times the headroom, so a loaded machine is
# never failed for being slow — and a window that does not appear is named
# within the minute instead of never.
frame_check() {
  local label="$1"; shift

  # **TWO ADJACENT `--` ARGUMENTS STOP THE WINDOW APPEARING AT ALL.**
  #
  # At the macOS 26 deployment target, AppKit never creates the window when
  # argv holds one `--flag` immediately followed by another. GAWP's own code
  # never runs -- `onAppear` does not fire, nothing is printed, and the app
  # sits idle in the event loop until the timeout below kills it. Measured
  # on 2026-11-24, with everything else held constant:
  #
  #     --banana --frametest 2        hangs      (nothing to do with surfaces)
  #     --banana zzz --frametest 2    works      (no adjacency)
  #     --surface --frametest 2       hangs
  #     --surface=yes --frametest 2   hangs      (the equals form does not help)
  #     --frametest 2 --surface       works      (value-less flag last)
  #
  # The same argv works at the macOS 14 target, so it arrived with the raise.
  # GAWP cannot defend against it in code, because none of its code runs --
  # the only defence is not launching it that way, which is what this is.
  # Without it the symptom is "produced no frames in 60 s", which reads as a
  # renderer fault and cost an hour of looking at the surface renderer.
  # BOTH tested separately. A first attempt matched `"$prev$a"` against
  # `--*`, which concatenates the two words: `--open` + `1ubq` became
  # `--open1ubq`, matched, and the guard refused a perfectly good valued
  # flag. It was caught by running it against an argv known to be GOOD, not
  # only against the bad one -- a guard checked on its failing case alone
  # proves only that it fires, never that it fires on the right thing.
  local prev="" a
  for a in "$@"; do
    case "$prev" in
      --*)
        case "$a" in
          --*)
            echo "error: $label passes two adjacent -- arguments ($prev $a);" >&2
            echo "       at the macOS 26 target that stops the window ever" >&2
            echo "       appearing. Give the first a value, or put it last." >&2
            exit 1 ;;
        esac ;;
    esac
    prev="$a"
  done

  set +e
  timeout 60 "$@"
  local rc=$?
  set -e
  case "$rc" in
    0) : ;;
    3) echo "── $label ── skipped: the frame check could not run" ;;
    124) echo "error: $label produced no frames in 60 s — the window never" \
              "appeared, so the frame test never ran" >&2
         exit 1 ;;
    *) echo "$label failed"; exit "$rc" ;;
  esac
}

if [ "$(launchctl managername 2>/dev/null)" = "Aqua" ]; then
  # DOES THE APP START AT ALL, ASKED FIRST.
  #
  # Every stage below this one needs the app to start, so when it does not
  # they all fail with their own symptom: the frame stages time out and say
  # the window never appeared, which is true and names neither the cause nor
  # the remedy. This was originally placed AFTER them and therefore never ran
  # at all, which is the unreachable-guard defect `appstore.sh` already
  # carries a comment about.
  #
  # It carries a positive control: a copy under a throwaway identifier that
  # must reach a run loop, so "did not start" can never quietly mean "the
  # probe is broken". That control caught a false negative in the probe's own
  # first version.
  stage "launch"
  ./scripts/launch-check.sh || exit 1

  # **THE LEGEND IS A CONTROL, AND A CONTROL MUST BE PRESSED.**
  #
  # Added 2026-12-25, with the legend itself. Every sentence a legend row
  # can write is checked by `LegendStatementTests`, and that suite was
  # green on a build where clicking a row did nothing at all: the row had
  # an `onTapGesture`, the viewport it sits on carries
  # `.highPriorityGesture`, and a parent's high-priority gesture outranks
  # a child's — so the click was eaten before the row saw it. `0 taps
  # arriving` is what found that, and nothing else could have.
  #
  # `--open 7rpz` rather than a script file: the app is sandboxed and
  # cannot read a `.gawp` outside its own container, and a built-in
  # accession loads its motifs and their legend without one.
  stage "legend click"
  if ! ./build/GAWP.app/Contents/MacOS/GAWP -ApplePersistenceIgnoreState YES \
        --window 1440x900 --open 7rpz --legendtest \
        > /tmp/gawp-ci-legend.log 2>&1; then
    echo "ci        a click on a legend row did not select anything:"
    grep "^legend" /tmp/gawp-ci-legend.log || tail -5 /tmp/gawp-ci-legend.log
    exit 1
  fi
  grep "^legend    OK" /tmp/gawp-ci-legend.log

  # **AND A RAMP LEGEND, WHICH IS A DIFFERENT OBJECT.**
  #
  # 7rpz above draws a MOTIF key, built by `ColourScheme` and handed to the
  # overlay as it stands. A continuous key is built by `Ramp.legend()` on a
  # copy with the domain rebound to the structure, and that copy dropped
  # `selectProperty` for the whole of 1.96: every row of the B-factor key had
  # no phrase, so no row offered a gesture and hovering one showed nothing.
  #
  # The gate was green throughout, because this stage only ever clicked the
  # motif key and `EveryLegendRowTests` only ever asked the ramp CONSTANT,
  # which no figure contains. One stage per KIND of legend, not one stage.
  stage "legend click, ramp"
  if ! ./build/GAWP.app/Contents/MacOS/GAWP -ApplePersistenceIgnoreState YES \
        --window 1440x900 --open 1atp --run "colour the protein by B-factor" \
        --legendtest > /tmp/gawp-ci-legend-ramp.log 2>&1; then
    echo "ci        a click on a ramp legend row did not select anything:"
    grep "^legend" /tmp/gawp-ci-legend-ramp.log \
      || tail -5 /tmp/gawp-ci-legend-ramp.log
    exit 1
  fi
  grep "^legend    OK" /tmp/gawp-ci-legend-ramp.log

  # **AND THE EYE IS A TOGGLE, WHICH TAKES TWO PRESSES TO SHOW.**
  #
  # Marc, 2026-12-25: "click once to hide, click a second time to show."
  # The first press is easy to believe. The second cannot be faked: the
  # button chooses its sentence from the renderer's hidden-atom mask, so a
  # second press that writes `show` proves the first press reached the
  # renderer and the answer came back.
  #
  # It shipped in 1.96 writing `hide` twice, because the mask was taken
  # from the IMPOSTOR DRAW LIST -- which atoms are drawn as balls -- rather
  # than from `inFigure`. A cartooned protein draws no balls.
  stage "legend eye toggles"
  if ! ./build/GAWP.app/Contents/MacOS/GAWP -ApplePersistenceIgnoreState YES \
        --window 1440x900 --open 1atp --run "colour the protein by B-factor" \
        --eyetest > /tmp/gawp-ci-eye.log 2>&1; then
    echo "ci        the legend eye is not a toggle:"
    grep "^eye" /tmp/gawp-ci-eye.log || tail -5 /tmp/gawp-ci-eye.log
    exit 1
  fi
  grep "^eye       OK" /tmp/gawp-ci-eye.log

  # THE CHROME RENDER, which nothing exercised until now.
  #
  # **NOT THE STORE SCREENSHOT PATH**, whatever this comment used to say. It
  # read "THE STORE SCREENSHOT PATH" and contradicted `GAWPApp.swift`, which
  # states plainly that `ImageRenderer` cannot draw an `NSViewRepresentable`
  # over a Metal layer, so the viewport and the command bar come out as
  # macOS's yellow-and-prohibition-sign placeholder -- and that these images
  # therefore CANNOT be App Store screenshots. Those need `screencapture` and
  # the Screen Recording permission, which a headless run does not have.
  #
  # The contradiction cost an hour: a render measured at 66% rgb(255,204,0)
  # was read as a defect, and a check written to reject it would have failed
  # every CI run for behaviour working exactly as designed. Two comments
  # disagreeing is worse than one being wrong, because each looks
  # authoritative on its own.
  #
  # The store SIZES are still honoured so the chrome is inspected at the
  # proportions the store uses. `--screenshot` had no test of any kind.
  #
  # Writes INTO THE CONTAINER because the app is sandboxed and may not write
  # anywhere else. The container exists by now: the launch stage above ran the
  # real identifier, which is what creates it.
  stage "shot"
  shot_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' \
            build/GAWP.app/Contents/Info.plist)
  shot="$HOME/Library/Containers/$shot_id/Data/gawp-ci-shot.png"
  rm -f "$shot"
  timeout 90 ./build/GAWP.app/Contents/MacOS/GAWP -ApplePersistenceIgnoreState YES \
    --screenshot "$shot" dark 1440x900 > /tmp/gawp-ci-shot.log 2>&1 || true
  ./scripts/shot-check.sh "$shot" 2880x1800 || {
    echo "the chrome render did not produce a store-sized PNG. Its output:" >&2
    cat /tmp/gawp-ci-shot.log >&2
    exit 1; }
  # ── AND THE STORE SCREENSHOT, which the chrome render cannot be ──────
  #
  # `--storeshot` renders a real figure offscreen and shows it where the
  # canvas would be, so the image has no placeholder in it and CAN be
  # uploaded. The content check below is the point: this asset exists to be
  # looked at by strangers, and the chrome render taught us that a size check
  # passes a picture that is 83% "could not render".
  store="$HOME/Library/Containers/$shot_id/Data/gawp-ci-store.png"
  rm -f "$store"
  # **WITH A SELECTION IN IT, which is what makes the check below able to
  # fail.** Without one the line sits at its structure level and offers no
  # controls, so the image contains no menu and the placeholder rule has
  # nothing to be true or false about. A selection puts `Show as` and
  # `Colour` on the line -- the two AppKit menus that rasterise as yellow
  # blocks if they are not drawn as text.
  #
  # The script goes in the CONTAINER for the same reason the png does: the
  # app is sandboxed and cannot read the project directory. The structure is
  # the bundle's own fixture, which it can.
  store_script="$HOME/Library/Containers/$shot_id/Data/gawp-ci-store.gawp"
  printf 'load "%s"\nshow the protein as cartoon\nselect residues 3 to 7 of chain A\n' \
    "$PWD/build/GAWP.app/Contents/Resources/fixtures/cif/1crn.cif" > "$store_script"
  timeout 180 ./build/GAWP.app/Contents/MacOS/GAWP -ApplePersistenceIgnoreState YES \
    --storeshot "$store" dark 1440x900 --script "$store_script" \
    > /tmp/gawp-ci-store.log 2>&1 || true
  ./scripts/shot-check.sh "$store" 2880x1800 || {
    echo "the store screenshot did not render. Its output:" >&2
    cat /tmp/gawp-ci-store.log >&2
    exit 1; }
  # NO PLACEHOLDER AT ALL, which is the difference from the chrome render.
  # systemYellow and systemRed are macOS's "cannot draw this view" pair and
  # GAWP's palettes contain neither, so any of it is a regression.
  #
  # **THE THRESHOLD WAS 0.005 AND LET A REAL DEFECT THROUGH.** It was set
  # against the chrome render, which is 83% placeholder when the canvas does
  # not draw -- a whole-viewport failure. The failure this gate actually has
  # to catch now is a MENU rendered as AppKit: measured on 2026-11-26, the
  # one line's two verb menus drawn as real `Menu`s are 0.0014 of the image,
  # three and a half times UNDER the old limit, and they sit in the part of
  # the picture a buyer reads. The same render with them drawn as text is
  # 0.00000 in both buckets, so there is no judgement call here: the clean
  # value is zero and anything above a rounding error is a placeholder.
  ph=$(python3 scripts/png-stats.py "$store" 10 | awk '
    ($2>=250 && $3>=199 && $3<=209 && $4<=6) { s += $1 }
    ($2>=250 && $3>=51 && $3<=61 && $4>=55 && $4<=65) { s += $1 }
    END { printf "%.4f", s+0 }')
  if awk "BEGIN{exit !($ph > 0.0002)}"; then
    echo "store     the store screenshot is $(printf '%.1f%%' "$(awk "BEGIN{print $ph*100}")") render placeholder;" >&2
    echo "          the figure or the command line did not draw." >&2
    exit 1
  fi
  echo "store     screenshot has no render placeholder in it"

  # REFUSES A BAD SIZE rather than rendering something unusable.
  if timeout 90 ./build/GAWP.app/Contents/MacOS/GAWP -ApplePersistenceIgnoreState YES \
       --screenshot "$shot" dark 1440 >/dev/null 2>&1; then
    echo "--screenshot accepted '1440' as a size" >&2; exit 1
  fi
  # **AND DOES THE SCALE BAR TELL THE TRUTH?**
  #
  # The store screenshot carried a bar three times too long until
  # 2026-11-27: the chrome's bar described `engine.camera` while the figure
  # had been rendered with a camera `storeFigure` framed for itself, and
  # the snapshot's figure is then scaled to fit a canvas the script margin
  # has narrowed. Two sources for one fact, and a fit nobody accounted for.
  #
  # The app prints what its bar claimed; `scale-check.sh` judges it against
  # the radius the scene was framed to, and both of its branches are proved
  # without the app.
  scale_line=$(grep -E '^scale ' /tmp/gawp-ci-store.log 2>/dev/null | tail -1)
  if [ -z "$scale_line" ]; then
    echo "error: the store screenshot printed no scale line, so the bar" >&2
    echo "       cannot be checked. See GAWPApp's snapshot printing." >&2
    exit 1
  fi
  ppa=$(echo "$scale_line" | sed -E 's/^scale +([0-9.]+) pt.*/\1/')
  rad=$(echo "$scale_line" | sed -E 's/.*radius ([0-9.]+) .*/\1/')
  ./scripts/scale-check.sh "$ppa" "$rad" 900

  # **AND `hide the surface` MUST LEAVE WHAT WAS UNDER IT.**
  #
  # Built on 2026-11-28, with the scene dropping the style correctly and
  # every unit test passing — and the rendered figure came out nearly empty,
  # because there are two implementations of hide and the renderer's one went
  # on hiding all 660 atoms of ubiquitin. The unit test asserted the scene's
  # dictionary, which was true of a figure with nothing in it.
  #
  # Three figures and the relation between them. Both branches proved by
  # mutation: with the renderer's skip removed it fails, and it cannot pass
  # on a build that never draws a surface either.
  ./scripts/style-hide-check.sh

  # **EVERY BACKTICKED SPAN IN A SPEC, THROUGH GAWP'S OWN PARSER.**
  #
  # A clause written in backticks — `at model 1` — reads as a sentence GAWP
  # cannot parse, and that has got past me three times. The check that
  # catches it lived in a scratch directory until a cleanup deleted it on
  # 2026-12-23, which is why it is here now: against a recorded baseline, so
  # it reports what is NEW rather than the 1,259 spans the specs quote as
  # placeholders, elisions and deliberate refusals.
  ./scripts/spec-statements.sh

  echo "shot      a malformed size is refused"

  # **AND `light` MUST ACTUALLY RENDER LIGHT.**
  #
  # `--screenshot <path> light` sets the SwiftUI `\.colorScheme` the
  # snapshot draws under, and the chrome's palette is
  # `Theme.of(preference:system:)` — so on 2026-11-27, when dark became the
  # default appearance and the preference stopped being `nil`, the
  # preference began overriding the environment and this flag rendered
  # DARK. It did not fail. It did not warn. The two images were identical
  # pixel for pixel, which is how it was found: by passing `light` and
  # looking.
  #
  # §7.2 builds the two palettes INDEPENDENTLY and the whole point of that
  # work was that both are reachable. A flag that silently returns the
  # other one is the same defect as a guard that cannot fail, with the sign
  # reversed — so the check is that they DIFFER, which is the one thing
  # neither palette's own tests can tell you.
  # **INSIDE THE CONTAINER**, like `$shot` above. The app is sandboxed and
  # refuses to write anywhere else, naming the path it would accept — so a
  # `/tmp` destination here produced no file at all and the check reported
  # "no file at", which is the right message about the wrong thing.
  # **THE STORE PAIR, NOT THE CHROME PAIR, SINCE 1.87.**
  #
  # `palette-check.sh` samples the right-hand margin column because it is
  # the largest area of flat `theme.chromeGround` in the frame. Marc asked
  # on 2026-12-23 for that column to be HIDDEN when no structure is open --
  # "hide the right margin glass panel and ensure nothing shows through" --
  # and `--screenshot` renders the splash, which has none. The check then
  # sampled the splash's own background, which `ImageRenderer` draws as the
  # systemYellow placeholder in BOTH appearances: 0.7848 dark and 0.7848
  # light, a difference of zero, from a check measuring nothing rather than
  # one finding a regression.
  #
  # `--storeshot` renders the same chrome with a figure in it, so the
  # margin is there to sample and the check measures what its own comment
  # says. The splash render was scanned for an alternative first: the
  # widest light/dark gap anywhere in it is 0.13, against the 0.73 the
  # margin gave, because almost all of that frame is placeholder.
  lstore="$HOME/Library/Containers/$shot_id/Data/gawp-ci-store-light.png"
  rm -f "$lstore"
  timeout 180 ./build/GAWP.app/Contents/MacOS/GAWP -ApplePersistenceIgnoreState YES \
    --storeshot "$lstore" light 1440x900 --script "$store_script" \
    > /tmp/gawp-ci-store-light.log 2>&1 || true
  if [ ! -f "$lstore" ]; then
    echo "the light store screenshot did not render. Its output:" >&2
    cat /tmp/gawp-ci-store-light.log >&2
    exit 1
  fi
  # NOT `cmp`. The two files always differ: `scheme` also sets the SwiftUI
  # environment, and native parts of the chrome follow it whatever GAWP's
  # own theme does. Measured with the palette wired to the wrong source,
  # the files differed byte for byte while every GAWP-drawn surface was
  # identical — so a `cmp` here would have passed over exactly the defect
  # it was added for. `palette-check.sh` measures the chrome's brightness,
  # and both of its branches are proved without the app.
  ./scripts/palette-check.sh "$store" "$lstore"

  stage "frames"
  frame_check frames ./build/GAWP.app/Contents/MacOS/GAWP -ApplePersistenceIgnoreState YES \
    --open 1ubq --frametest 3

  # **THE RESTING TRACED FRAME, HELD TO ITS OWN BUDGET.**
  #
  # Marc ruled on 2026-12-16 that a resting traced frame gets a budget of
  # its own rather than being read against the interactive 11.7 ms. The
  # number is in `FrameBudget.resting`: one whole frame of the panel,
  # because at rest nothing competes for the interval, and not more than
  # one because a frame still running when the user moves again delays the
  # first interactive frame.
  #
  # **THE STAGE ABOVE CANNOT STAND IN FOR THIS ONE.** It opens 1UBQ, which
  # is 660 atoms, and reads a figure whose cost is dominated by the window
  # rather than the geometry. 1ATP is 3,070 atoms with two chains, a
  # ligand and two metals -- the structure Marc actually works on -- and
  # it is the one that showed a p95 over the interactive budget in five
  # runs out of five, which is how this budget came to be asked about.
  #
  # **TWO SECONDS, AND THE NUMBER IS LOAD-BEARING.** `traceBatch` sizes a
  # resting frame by how long the camera has been still: one sample below
  # 0.25 s, at most two below 2.0 s, and as wide as 66 ms buys after that.
  # The third case is deliberate -- after two seconds nobody is waiting on
  # a frame and a wide batch converges sooner -- so it is ALLOWED four
  # display intervals and measuring it against one is a category error.
  #
  # This stage first ran for three seconds and read a p95 of 19 ms as a
  # budget miss, which is the renderer doing exactly what Marc asked it
  # to. Two seconds is the window in which a resumed drag would actually
  # wait for the frame, which is the only window this budget is about.
  # Five runs there gave medians of 5.40 to 6.23 ms and p95s of 6.41 to
  # 7.54 ms, so BOTH are gated and both sit under half the budget.
  #
  # The traced count is the positive control. The app prints this line
  # only when every frame was traced, so a figure that quietly rasterised
  # produces no line at all and the empty check below fails rather than
  # passing on a measurement of the wrong path -- the `--storeshot
  # --script` lesson, which measured a journey the user does not take.
  stage "frames · the resting traced frame · 1atp"
  rest_log=/tmp/gawp-ci-resting.log
  set +e
  timeout 90 ./build/GAWP.app/Contents/MacOS/GAWP \
    -ApplePersistenceIgnoreState YES --open 1atp --frametest 2 \
    > "$rest_log" 2>&1
  rest_rc=$?
  set -e
  [ "$rest_rc" -eq 0 ] || {
    echo "the resting frame test did not run (exit $rest_rc). Its output:" >&2
    cat "$rest_log" >&2
    exit 1
  }
  rest_line=$(grep -E '^resting ' "$rest_log" || true)
  [ -n "$rest_line" ] || {
    echo "1atp drew no RESTING TRACED frame: the app prints the resting" >&2
    echo "line only when every frame was traced, so either the figure" >&2
    echo "rasterised or the frame path changed. Its output:" >&2
    cat "$rest_log" >&2
    exit 1
  }
  rest_traced=$(echo "$rest_line" | awk '{print $2}')
  rest_total=$(echo "$rest_line" | awk '{print $4}')
  rest_med=$(echo "$rest_line" | awk '{print $8}')
  rest_bud=$(echo "$rest_line" | awk '{print $11}')
  for rest_n in "$rest_traced" "$rest_total" "$rest_med" "$rest_bud"; do
    [ -n "$rest_n" ] || {
      echo "the resting line did not parse: $rest_line" >&2
      exit 1
    }
  done
  [ "$rest_traced" -eq "$rest_total" ] && [ "$rest_traced" -gt 0 ] || {
    echo "1atp traced $rest_traced of $rest_total frames at rest. The" >&2
    echo "resting budget is for a frame that traces; a mixed run is" >&2
    echo "measuring two paths at once." >&2
    exit 1
  }
  # **AND IT HAS TO HAVE MEASURED A FRAME THAT WAS DOING THE WORK.**
  #
  # A traced figure costs one path-traced sample a frame and then STOPS:
  # `hasSettled` is reached at a few hundred samples, after which the pass
  # presents the settled image and the GPU does nothing. Measured on 1ATP
  # the same afternoon this stage was written:
  #
  #     --frametest 2     87 frames, median 5.90 ms, p95  7.04 ms
  #     --frametest 5    ---         median 0.20 ms, p95  6.25 ms
  #     --frametest 10   568 frames, median 0.05 ms, p95  5.86 ms
  #
  # The long runs settle at about sample 261 and spend the rest of their
  # window idling, so their median is the cost of PRESENTING a finished
  # picture -- a hundredth of the budget, and a measurement of nothing.
  # Two seconds stays inside the accumulation the whole way.
  #
  # So the duration above is load-bearing, and this floor is what says so.
  # Without it, anyone who lengthened the window to get a steadier number
  # would get a stage that passes at 0.05 ms while measuring an idle
  # present -- the `--storeshot --script` shape again, a harness reporting
  # on a journey nobody takes.
  #
  # **THE TRACED COUNT IS NOT THAT GUARD.** It reads 568 of 568 on the run
  # whose median is 0.05 ms, because a frame that presents the traced
  # image counts as traced whether or not it added a sample to it. It
  # proves the figure is not rastering, which is a different claim and
  # also worth making; it does not prove any work was timed.
  awk -v m="$rest_med" 'BEGIN { exit !(m >= 1.0) }' || {
    echo "the resting median is $rest_med ms on 1atp, which is too fast to" >&2
    echo "be a frame that traced anything: a settled figure presents at" >&2
    echo "about 0.05 ms. The window has probably grown long enough for the" >&2
    echo "image to settle, so this measured idling rather than tracing." >&2
    echo "Shorten --frametest, do not raise the floor." >&2
    exit 1
  }
  awk -v m="$rest_med" -v b="$rest_bud" 'BEGIN { exit !(m <= b) }' || {
    echo "the resting traced frame is over its own budget: median" >&2
    echo "$rest_med ms against $rest_bud ms on 1atp. This is the budget" >&2
    echo "Marc asked for on 2026-12-16 and it is not to be raised to" >&2
    echo "make this pass -- see FrameBudget.resting." >&2
    exit 1
  }
  echo "resting   1atp traced $rest_traced of $rest_total frames," \
       "median $rest_med ms against $rest_bud ms"
  # **AND THE p95 IS GATED TOO, now that the window is the right one.**
  #
  # This said REPORTED, NOT GATED and explained the tail as occasional
  # dropped frames quantised to a vsync. That was wrong. The tail is
  # `traceBatch` widening the batch to 66 ms once the camera has been
  # still for two seconds, which is deliberate and which Marc asked for,
  # so a three-second window measured two regimes and read the second
  # one as a fault. Inside two seconds there is no wide batch and the p95
  # is a real latency number: five runs gave 6.41 to 7.54 ms.
  rest_p95=$(grep -E '^gpu ' "$rest_log" | awk '{print $5}')
  [ -n "$rest_p95" ] || {
    echo "the resting run printed no gpu line, so there is no p95 to" >&2
    echo "check. Its output:" >&2
    cat "$rest_log" >&2
    exit 1
  }
  awk -v m="$rest_p95" -v b="$rest_bud" 'BEGIN { exit !(m <= b) }' || {
    echo "the resting traced frame's p95 is $rest_p95 ms against a" >&2
    echo "$rest_bud ms budget on 1atp, inside the two seconds where a" >&2
    echo "resumed drag would wait for it. traceBatch holds the batch at" >&2
    echo "one or two samples in this window precisely so that cannot" >&2
    echo "happen, so this is either a batch sized wrong or a sample that" >&2
    echo "got dearer. Do not lengthen the window to dilute it." >&2
    exit 1
  }
  echo "resting   p95 $rest_p95 ms against $rest_bud ms, inside the" \
       "two seconds where a resumed drag waits for the frame"
  # **AND A FIGURE THAT CANNOT BE TRACED MUST SAY SO, which is a
  # different check from whether it traces.**
  #
  # Every structure opens with `with shadows` (Marc, 2026-11-29). 1HHO
  # opens as a two-copy assembly and tier C does not draw one, so it
  # rasters — correctly. What was wrong until 2026-12-16 is that it
  # rastered in SILENCE: `prepareTracer` owns every refusal message and
  # the draw loop's own copy of the same conditions gated the call, so the
  # one function that would have explained it was never reached. The
  # figure came out at 0.13 ms a frame against 1UBQ's 3.13, with nothing
  # anywhere saying why, while the script went on stating `with shadows`.
  #
  # This asserts the SENTENCE, not the tier: a rastered figure is a fine
  # outcome and an unexplained one is not. The two phrases it refuses are
  # the frame report's own "nothing recorded a reason" branches, which
  # exist to catch exactly this and would otherwise only ever be read by
  # someone already suspicious.
  # **THE SPEC'S OWN DEMO COMMANDS, RUN.**
  #
  # §7 requires "a runnable demo command written into this file under the
  # phase", and four are. Nothing had ever run them. One was measurably
  # wrong: the Phase 2 block quoted `tier B settled over 261 samples ·
  # gpu 8.39 ms median, 29.68 ms p95` and, two lines below, `all path
  # traced live` — a tier B heading over a tier C result, beside numbers
  # the app stopped producing. 1UBQ reads 3.13 ms median and traces 166
  # of 166 frames today.
  #
  # This asserts that each command RUNS and produces the shape it claims,
  # not the numbers it quotes. A frame time is a measurement and belongs
  # in BENCHMARKS.md where it can move; a demo that no longer parses, no
  # longer exports, or no longer traces is a broken promise in the
  # definition of done.
  stage "demo · §7's own commands"
  demo_log=/tmp/gawp-ci-demo.log
  set +e
  ./.build/release/gawp-cli run fixtures/figure3.gawp --dry-run \
    > "$demo_log" 2>&1
  d1=$?
  ./.build/release/gawp-cli translate \
    "show the ATP site as sticks with cyan carbons" >> "$demo_log" 2>&1
  d2=$?
  ./.build/release/gawp-cli run fixtures/figure3.gawp \
    --export nature-single --out /tmp/gawp-ci-demo.pdf >> "$demo_log" 2>&1
  d3=$?
  set -e
  [ "$d1" -eq 0 ] || { echo "§7's Phase 1 demo no longer runs:" >&2
                       tail -5 "$demo_log" >&2; exit 1; }
  [ "$d3" -eq 0 ] || { echo "§7's Phase 4 demo no longer runs:" >&2
                       tail -5 "$demo_log" >&2; exit 1; }
  # Phase 3 needs the authored model, which is not on every machine. Its
  # absence is reported, not failed — the gate must not demand a 1.7 B
  # model to be green, and must not pretend the line was checked either.
  if [ "$d2" -ne 0 ]; then
    echo "demo      Phase 3 NOT CHECKED — the authored model is not here"
  else
    echo "demo      Phase 3 translate ran"
  fi
  grep -q "vector:" "$demo_log" || {
    echo "§7's Phase 4 demo claims hybrid layers and the run did not" >&2
    grep -i "layers" "$demo_log" >&2; exit 1; }
  echo "demo      $(grep -c . "$demo_log") line(s), Phase 1 and 4 ran"

  stage "frames · an assembly says why it is not traced"
  as_log=/tmp/gawp-ci-assembly.log
  set +e
  timeout 90 ./build/GAWP.app/Contents/MacOS/GAWP \
    -ApplePersistenceIgnoreState YES --window 1440x900 \
    --open 1hho --frametest 3 > "$as_log" 2>&1
  as_rc=$?
  set -e
  if [ "$as_rc" -ne 0 ]; then
    echo "the assembly frame check failed to run:" >&2
    tail -5 "$as_log" >&2
    exit 1
  fi
  grep -E "^tier C" "$as_log" | sed 's/^/frames    /'
  if grep -q "nothing recorded a reason\|a refusal is going unsaid" \
       "$as_log"; then
    echo "1HHO traced no frames and nothing said why — the refusal is" >&2
    echo "going unsaid again. See Engine.whyNotTraced." >&2
    exit 1
  fi
  grep -q "tier C    NOT TRACED" "$as_log" || {
    echo "1HHO did not report a tier C refusal at all. Either it traces" >&2
    echo "now — in which case this stage should assert that instead — or" >&2
    echo "the report stopped naming the tier." >&2
    exit 1; }
  grep -q "copies of the structure" "$as_log" || {
    echo "1HHO was refused for a reason other than being an assembly:" >&2
    grep -E "^tier C" "$as_log" >&2
    exit 1; }
  # THE CONTROL: the same report on a structure that DOES trace must not
  # say any of the above, or the greps above pass on every figure.
  grep -q "path traced live" /tmp/gawp-ci-frames.log 2>/dev/null \
    || ./build/GAWP.app/Contents/MacOS/GAWP \
         -ApplePersistenceIgnoreState YES --window 1440x900 \
         --open 1ubq --frametest 3 > /tmp/gawp-ci-frames.log 2>&1
  grep -q "tier C    NOT TRACED" /tmp/gawp-ci-frames.log && {
    echo "the control refused too: 1UBQ is not traced either, so the" >&2
    echo "assertion above is about the whole app and not about 1HHO." >&2
    exit 1; }
  echo "frames    control: 1UBQ on the same report is traced, not refused"
  # FROM A DIFFERENT DIRECTORY, because the app resolved fixtures against the
  # working directory and so loaded nothing unless launched from the project
  # root — while passing every test, all of which ran from the project root.
  # A check that only ever runs in the one condition that works is not a check.
  # THE BUDGET, IN THE APP. §2's 8.3 ms was measured offscreen; this measures
  # the shipped application's own command buffers at a scale no committed
  # fixture reaches. 500k rather than 2M so CI stays quick — the 2M figure is
  # in BENCHMARKS.md and is reproduced with --stress 2000000.
  stage "budget"
  frame_check budget ./build/GAWP.app/Contents/MacOS/GAWP -ApplePersistenceIgnoreState YES \
    --stress 500000 --frametest 3
  # TASK 4.1's acceptance: "surface visible during drag". A raymarched surface
  # must hold the frame budget where a meshed one cannot — rebuilding the mesh
  # for ubiquitin takes 0.44 s, which is two frames per second.
  stage "surface"
  # `--surface` LAST, deliberately: see the adjacency note in `frame_check`.
  frame_check surface ./build/GAWP.app/Contents/MacOS/GAWP -ApplePersistenceIgnoreState YES \
    --open 1ubq --frametest 3 --surface
  # ── THE MOUSE, which nothing else in this file touches ─────────────
  #
  # **`InteractionTest` existed for ten builds and `ci.sh` never ran it.**
  # It was written because builds 7 to 16 shipped with every viewport
  # interaction dead while every check in this file stayed green, and then
  # it joined them: a harness nothing invokes is a harness that cannot fail,
  # which is this project's commonest defect wearing a lab coat.
  #
  # On 2026-11-26 Marc listed five interaction defects an hour after a green
  # release. Four were one number — the figure and the things drawn over it
  # were laid out in two different rectangles, 140 px apart — and nothing
  # here could see it, because every check in this file renders a PNG, counts
  # frames or runs a statement, and none of them touches the mouse.
  #
  # THE FLAG ORDER MATTERS: `--interactiontest --open 1ubq` launches with no
  # window and hangs; `--open 1ubq --interactiontest` works. And the app must
  # be ad-hoc signed to launch at all, which is why `appstore.sh` now reads
  # the signature back rather than reporting what it meant to do.
  # **TWICE, ON TWO STRUCTURES, since 2026-12-01.** This stage opened
  # ubiquitin and nothing else: one chain called A, no ligand, no site
  # markers over the figure. 1.53 shipped with the suite at 17/17 on 1ubq
  # and 15/17 on 1atp, and the two failures were both the HARNESS assuming
  # ubiquitin — a `select … of chain A` on a structure whose chains are E
  # and I, and a click aimed at a pixel that had an atom under it and the
  # DFG motif's marker over it. Neither was a defect in the app, and that
  # is the point: a suite that can only be read on one structure cannot
  # tell a regression from its own assumptions on any other, and Marc
  # works on kinases. 1atp has two chains, a ligand, two metals, waters
  # and markers over the middle of the figure.
  for it_structure in 1ubq 1atp; do
  stage "interaction · $it_structure"
  it_log=/tmp/gawp-ci-interaction-$it_structure.log
  set +e
  # **180 s, AND IT CAME BACK DOWN THE SAME DAY IT WENT UP.**
  #
  # This number is a HANG DETECTOR. It is not a promise about how fast
  # anything is: the checks below pass or fail on what the app does, and
  # moving this cannot turn a red one green.
  #
  # It was 300 for part of 2026-12-28, because one check then sat inside
  # a known 60 s stall — the density key moving the σ slider on a 2.2 Å
  # map, which `MarchingCubes.mesh` was walking with a `Set` insert per
  # voxel and a dictionary lookup per cell corner. That is fixed
  # (`RENDERER.md`, same day); the 1atp stage is back under 100 s and so
  # is this. A detector loose enough to sit over a stall that no longer
  # exists is a worse instrument than one that fits, and leaving it at
  # 300 would be exactly the quiet widening this file refuses.
  timeout 180 ./build/GAWP.app/Contents/MacOS/GAWP \
       -ApplePersistenceIgnoreState YES --open $it_structure --interactiontest \
       > "$it_log" 2>&1
  it_status=$?
  set -e
  # **THE LABEL IS `checks`, NOT `mouse`, BECAUSE NONE OF THEM TOUCH ONE.**
  #
  # It read `mouse` while printing nine checks that post no events at all,
  # which is the same stale-prose fault as the budget sentence that named
  # a superseded figure: a reader scanning the gate's output for what was
  # measured would be told the wrong thing by the only word in front of
  # it.
  #
  # **AND THE `exit 2` BRANCH IS GONE BECAUSE IT CANNOT FIRE.** It existed
  # for COULD NOT MEASURE -- the harness declining because the app could
  # not come to the front -- and carried a long note about 2026-11-27,
  # when a locked screen reported eight failures that a tagged release
  # reported too. That note is now in `BENCHMARKS.md` where a reader will
  # find it; the branch itself had no way of running once the focus gate
  # was removed, and a branch that cannot run is the thing this gate was
  # written to find in other people's code.
  if [ "$it_status" -eq 0 ]; then
    grep -E '^(ok|FAIL) ' "$it_log" | sed "s/^/checks    $it_structure · /"
  elif [ "$it_status" -eq 3 ]; then
    # The harness refuses when no structure was opened. The loop above
    # always passes `--open`, so this is a mistake in THIS file rather
    # than anything about the app, and it says so.
    echo "the interaction harness was invoked without --open, which it" >&2
    echo "refuses: every check it runs reads a drawn figure. The stage" >&2
    echo "in ci.sh is built wrong, not the app." >&2
    exit 1
  else
    echo "the interaction harness failed on $it_structure. Its output:" >&2
    grep -vE 'ApplePersistenceIgnoreState' "$it_log" >&2
    exit 1
  fi
  done

  # **THREE INSTRUMENTS BUILT FOR THIS PROJECT'S COMMONEST DEFECT, AND
  # NOTHING RAN ANY OF THEM.** `--picktest`, `--sitetest` and `--chrome`
  # were each written with the same reasoning in their own comments:
  # picking moved onto the live ID buffer "would simply never select
  # anything again" while the app compiled and held 60 fps; "a marker that
  # draws and does not select is this project's commonest defect, and a
  # screenshot cannot tell the two apart"; "a toggle that flips a flag no
  # view reads looks identical from outside". All three exit non-zero on
  # the failure they were written for -- `--chrome` compares the chrome
  # state before and after and fails on `before == after` -- and no script
  # in this repository invoked any of them, so all three could have been
  # dead for a release and every stage here would have stayed green.
  #
  # `--sitetest` runs on 1ATP: it needs a structure that HAS a marker, and
  # it exits 1 on "no marker on this structure", so a structure without one
  # would fail for the wrong reason.
  for inst_case in "picking:--open 1ubq --picktest" \
                   "a site marker:--open 1atp --sitetest" \
                   "the script toggle:--open 1ubq --chrome script" \
                   "the sequence toggle:--open 1ubq --chrome sequence" \
                   "focus mode:--open 1ubq --chrome focus"; do
  inst_label="${inst_case%%:*}"
  inst_args="${inst_case#*:}"
  stage "interaction · $inst_label"
  inst_log=/tmp/gawp-ci-inst.log
  set +e
  # shellcheck disable=SC2086
  timeout 90 ./build/GAWP.app/Contents/MacOS/GAWP \
       -ApplePersistenceIgnoreState YES $inst_args > "$inst_log" 2>&1
  inst_status=$?
  set -e
  if [ "$inst_status" -eq 0 ]; then
    grep -E '^(pick|site|chrome) ' "$inst_log" | sed "s/^/instrument /"
  elif [ "$inst_status" -eq 2 ] \
       && ! grep -q "unknown toggle" "$inst_log"; then
    # 2 is the instruments' word for "the viewport was not there to ask" --
    # no engine, drawable or ribbon -- which is the condition the frame
    # checks skip aloud on, so it is reported and passed over.
    #
    # EXCEPT for `--chrome`, where 2 ALSO means "unknown toggle", and the
    # toggle names come from the case list right above rather than from the
    # app. Skipping on that would have made a typo in my own list read as
    # an environmental limit: five stages that never ran, reported as five
    # that could not. Checked by passing `--chrome nonsense`, which exits
    # 2 and now fails.
    grep -E '^(pick|site|chrome) ' "$inst_log" >&2
    echo "instrument $inst_label NOT VERIFIED THIS RUN — no engine, drawable or ribbon" >&2
  else
    echo "$inst_label failed — the instrument reported:" >&2
    grep -E '^(pick|site|chrome) ' "$inst_log" >&2
    exit 1
  fi
  done

  # **THE MENU BAR, END TO END, AND THE SEQUENCE PANEL'S WINDOW.**
  #
  # `--menu "<title>"` fires a catalogue item "through the real channel, so
  # the menu bar can be exercised without a pointer. The alternative is
  # believing it works." `--printscript` prints the script the app holds,
  # "the only way to compare what the margin SAYS with what the renderer
  # DID without reading pixels". Together they are one check the pair could
  # not make alone: the item fires, and the sentence it names arrives in
  # the script and in the file that would be saved.
  #
  # BOTH EXIT 0 WHATEVER HAPPENS, so both cases assert on the OUTPUT. An
  # exit-code check here would pass with the menu disconnected, which is
  # the failure the instrument was written for.
  # ── AND THE SHORTCUTS BESIDE THOSE ITEMS ───────────────────────────
  #
  # The stage below proves a menu item FIRES. It says nothing about the key
  # printed beside it, and that is where both known menu defects lived: ⌘0
  # was once bound twice, and the catalogue declared `key: "a"` for Select All
  # while AppKit built that item with no key equivalent at all, because the
  # Edit menu's own Select All holds ⌘A and SwiftUI drops the loser silently.
  # Nothing ran `--dumpmenus` until `menu-check.sh`.
  stage "interaction · the keys printed beside the items"
  if ! ./scripts/menu-check.sh > /tmp/gawp-ci-menukeys.log 2>&1; then
    echo "a menu shortcut is not what the catalogue says it is:" >&2
    cat /tmp/gawp-ci-menukeys.log >&2
    exit 1
  fi
  grep -E '^  ✔ (no shortcut|the README table|the Window menu)' \
    /tmp/gawp-ci-menukeys.log

  stage "interaction · the menu bar, into the script"
  m_log=/tmp/gawp-ci-menu.log
  set +e
  timeout 90 ./build/GAWP.app/Contents/MacOS/GAWP \
       -ApplePersistenceIgnoreState YES --open 1ubq \
       --menu "Show Protein as Sticks" --printscript > "$m_log" 2>&1
  m_status=$?
  set -e
  if [ "$m_status" -eq 2 ]; then
    echo "menu      NOT VERIFIED THIS RUN — no item of that name" >&2
    grep -E '^menu ' "$m_log" >&2
    exit 1
  elif [ "$m_status" -ne 0 ]; then
    echo "the menu item failed to fire:" >&2
    grep -E '^(menu|script) ' "$m_log" >&2
    exit 1
  elif ! grep -qE '^script +[0-9]+\. show the protein as sticks$' "$m_log" \
    || ! grep -qxF 'file      show the protein as sticks' "$m_log"; then
    echo "the menu item fired and its sentence never reached the script:" >&2
    grep -E '^(menu|script|file) ' "$m_log" >&2
    exit 1
  else
    grep -E '^menu ' "$m_log" | sed 's/^/menu      /'
    echo "menu      and it arrived in the script and in the saved file"
  fi

  # **A STATEMENT AFTER THE FIGURE IS UP, AND THE PRONOUN.** `--run`
  # exists because "verifying anything that needs a STATEMENT -- a
  # measurement drawn, a selection styled -- had no route", and nothing
  # ran it either. Two lines, because the second is the interesting one:
  # `it` is the pronoun for the current selection (GRAMMAR.md §576 --
  # `invert the selection` and `expand the selection by 4 Å` are both
  # rewritten through it), so this asks whether a pronoun written one
  # statement earlier still resolves when the renderer gets it.
  #
  # The ATOM COUNT is asserted, not the script line. The line is written
  # whether or not it resolved -- `colour the selection cyan`, which is NOT
  # GAWP (there is no such noun), lands in the script exactly the same way
  # and reports "nothing in this structure is called 'the selection'". So a
  # check on the script would pass with the pronoun dead.
  # The backticks are ESCAPED: unescaped, bash runs `it` as a command
  # inside the double quotes, so the stage printed its own title with the
  # word missing and "it: command not found" to stderr. Harmless to the
  # run, and exactly the sort of noise that trains you to skim a log.
  stage "interaction · a statement after the figure, and \`it\`"
  r_log=/tmp/gawp-ci-run.log
  set +e
  timeout 90 ./build/GAWP.app/Contents/MacOS/GAWP \
       -ApplePersistenceIgnoreState YES --open 1ubq \
       --run "select the backbone" --run "colour it cyan" --printscript \
       > "$r_log" 2>&1
  r_status=$?
  set -e
  if [ "$r_status" -ne 0 ]; then
    echo "a statement submitted after launch failed:" >&2
    grep -E '^(script|notice) ' "$r_log" >&2
    exit 1
  elif ! grep -qE 'notice .*colour +the backbone cyan . palette index [0-9]+, [1-9][0-9]* atoms' "$r_log"; then
    echo "\`colour it cyan\` after \`select the backbone\` coloured nothing:" >&2
    grep -E '^(script|notice) ' "$r_log" >&2
    exit 1
  else
    grep -E 'notice .*colour +the backbone cyan' "$r_log" \
      | sed 's/^notice   */pronoun   /'
  fi

  # **THE SEQUENCE PANEL'S WINDOW, BOTH WAYS.** `--seqwindow` exists
  # because "windowed but still unreadable" and "not windowed" look
  # identical. One structure small enough to show whole and one too large
  # for it, so a panel that had stopped windowing and a panel that windowed
  # everything would each fail one case.
  #
  # **THE WINDOW SIZE IS PASSED, because "small enough" is a statement
  # about the PANEL'S WIDTH and this stage did not control it.** A readable
  # cell is 9 pt, so 1UBQ's 76 columns need about 772 pt of row: it shows
  # whole at 1440 x 900 and is correctly windowed at 960 x 672. Without
  # `--window` the expectation held or failed on whatever size the app
  # happened to open at — and at the default it failed, which is how the
  # stale-refit defect in `SequenceWindow` was found. 1ATP's 350 columns
  # fit at no size, so it answers false at every width and is the control.
  for w_case in "1ubq:true" "1atp:false"; do
  w_s="${w_case%%:*}"
  w_whole="${w_case#*:}"
  stage "interaction · the sequence window · $w_s"
  w_log=/tmp/gawp-ci-seqwindow.log
  set +e
  timeout 90 ./build/GAWP.app/Contents/MacOS/GAWP \
       -ApplePersistenceIgnoreState YES --window 1440x900 \
       --open $w_s --seqwindow \
       > "$w_log" 2>&1
  w_status=$?
  set -e
  if [ "$w_status" -ne 0 ]; then
    echo "the sequence window could not be read on $w_s:" >&2
    grep -E '^seq ' "$w_log" >&2
    exit 1
  elif ! grep -qE "^seq +.*whole $w_whole\$" "$w_log"; then
    echo "$w_s should report whole=$w_whole and did not:" >&2
    grep -E '^seq ' "$w_log" >&2
    exit 1
  else
    grep -E '^seq ' "$w_log" | sed 's/^/panel     /'
  fi
  done

  # **⌥⌘F, AND THE TWO SEARCHES `INTERFACE.md` SAYS IT VERIFIED LIVE.**
  #
  # `--find` exists "so the resolver can be exercised against a real
  # structure's real ribbon rather than a fixture", and no script ran it.
  # §299's entry of 2026-11-24 ends: "Verified live on 1ATP: `GxGxxG` finds
  # residues 50 to 55 (PKA's glycine-rich loop) and `DFG` finds 184 to
  # 186." Both still do, and now something asks every build.
  #
  # THE SENTENCE IS CHECKED, NOT THE EXIT CODE. `--find` exits 0 on one or
  # more columns, so a resolver that matched the WRONG residues would pass
  # on the code alone -- and matching the wrong residues is the whole
  # failure worth catching here. The control below is a query that must
  # find nothing, so this stage has been seen to fail as well as pass.
  # **AND THE SENTENCE IS NOT THE SAME THING AS PRESSING RETURN.** Until
  # 2026-12-15 `--find` set the query, read the result, printed the
  # statement and exited WITHOUT SUBMITTING IT: the select and the zoom
  # lived in an onSubmit closure the harness never entered. So this stage
  # proved the resolver and nothing else, while BUILD.md item 4 asks for
  # three things -- select it, zoom to it, highlight it in the ruler.
  # `--find` now calls the same `submitSearch()` the key calls and prints
  # the script afterwards, and the `script` assertion below is what makes
  # this stage cover the other two thirds. The four shapes BUILD.md names
  # are cases here for the same reason.
  for f_case in "GxGxxG:select residues 50 to 55 of chain E" \
                "DFG:select residues 184 to 186 of chain E" \
                "PHE-129:select residue 129 named PHE" \
                "PHENYLALANINE 129:select residue 129 named PHE" \
                "129PHE:select residue 129 named PHE" \
                "E170:select residue 170 of chain E"; do
  f_q="${f_case%%:*}"
  f_want="${f_case#*:}"
  stage "interaction · ⌥⌘F · $f_q"
  f_log=/tmp/gawp-ci-find.log
  set +e
  timeout 90 ./build/GAWP.app/Contents/MacOS/GAWP \
       -ApplePersistenceIgnoreState YES --open 1atp --find "$f_q" \
       > "$f_log" 2>&1
  f_status=$?
  set -e
  if [ "$f_status" -eq 2 ]; then
    echo "search    $f_q NOT VERIFIED THIS RUN — no ribbon" >&2
  elif [ "$f_status" -ne 0 ]; then
    echo "⌥⌘F found nothing for $f_q, which INTERFACE.md §299 says it finds:" >&2
    grep -E '^find ' "$f_log" >&2
    exit 1
  elif ! grep -qF "find      Return: $f_want" "$f_log"; then
    echo "⌥⌘F matched something other than INTERFACE.md §299's residues:" >&2
    echo "  wanted  Return: $f_want" >&2
    grep -E '^find ' "$f_log" >&2
    exit 1
  elif ! grep -qE "^find      script   .*select [^|]*\| look at the selection" \
         "$f_log"; then
    # Return SELECTED and then LOOKED. A hit on the far side of the
    # protein that is outlined in the ruler and invisible in the figure
    # is the defect this half catches.
    #
    # **THE PAIR ANYWHERE, NOT THE PAIR AT THE END.** This anchored on
    # `$` against a line that printed only the script's last two
    # statements, so any statement appended afterwards turned a passing
    # check into `look at the selection | colour the protein by motif`.
    # 1ATP's motifs come from KLIFS, so the appending statement arrives
    # over the network and whether it lands inside the probe's window is
    # timing; the check went red once and three immediate re-runs were
    # clean. The adjacency is the claim -- a select, then the look, next
    # to each other -- and it holds wherever in the script it sits.
    #
    # NOT the literal sentence from $f_want, because the journal
    # NORMALISES it: the resolver computes "select residues 50 to 55 of
    # chain E" and the script holds "select residues FROM 50 to 55 of
    # chain E". Spelling it out here would hard-code that normalisation
    # into the gate and go red the day it changed, for no defect. What
    # matters is the pair -- a select, then the look -- and the exact
    # sentence is already checked against $f_want above.
    echo "⌥⌘F computed the sentence but Return did not write it:" >&2
    echo "  wanted in the script  select … | look at the selection" >&2
    grep -E '^find ' "$f_log" >&2
    exit 1
  else
    grep -E '^find ' "$f_log" | sed "s/^/search    /"
  fi
  done
  # THE CONTROL. A query that matches nothing must exit 1, or the two cases
  # above are a check that cannot fail.
  stage "interaction · ⌥⌘F · a query that must miss"
  set +e
  timeout 90 ./build/GAWP.app/Contents/MacOS/GAWP \
       -ApplePersistenceIgnoreState YES --open 1ubq --find "zzzznotathing" \
       > /tmp/gawp-ci-find-control.log 2>&1
  f_control=$?
  set -e
  if [ "$f_control" -eq 1 ]; then
    echo "search    a query for nothing finds nothing, and says so"
  elif [ "$f_control" -eq 2 ]; then
    echo "search    the control NOT VERIFIED THIS RUN — no ribbon" >&2
  else
    echo "⌥⌘F reported a match for a query that cannot match (exit $f_control):" >&2
    grep -E '^find ' /tmp/gawp-ci-find-control.log >&2
    exit 1
  fi

  # **THE APP'S OWN ⌘E, WHICH NOTHING HAS EVER RUN.** `performExport` ends
  # in a save panel, so no unattended stage could reach it, and three
  # defects lived in it at once — including a surface that exported as a
  # blank page while the app reported the figure written. It needs a drawn
  # window, which is why it sits among the stages that do.
  stage "the app's export"
  ./scripts/export-check.sh || exit 1

  stage "frames (outside the checkout)"
  ( cd / && frame_check outside \
      "$PWD_SAVE/build/GAWP.app/Contents/MacOS/GAWP" \
      -ApplePersistenceIgnoreState YES --open 1ubq \
      --frametest 2 )
  # THE APP AND THE CLI MUST OPEN A FILE THE SAME WAY.
  #
  # `Defaults.scriptLines` decides cartoon-or-spheres and by-chain-or-rainbow,
  # and had ONE caller: `gawp-cli`'s script runner. So the same file opened two
  # ways gave two different figures, and the route a user actually takes —
  # double-clicking — gave the worse of them: uncoloured spheres, from a tool
  # whose argument is that a cartoon is what you want to see first.
  #
  # Checked on the DUPLEX, because `the protein` selects nothing in B-DNA and
  # a default naming the wrong polymer is the failure that hides best.
  stage "app defaults"
  timeout 60 ./build/GAWP.app/Contents/MacOS/GAWP -ApplePersistenceIgnoreState YES --open 1bna --frametest 2 \
    > /tmp/gawp-ci-appdef.log 2>&1 || true
  for want in "show the nucleic acid as cartoon" \
              "colour the nucleic acid by chain"; do
    grep -q "default   $want" /tmp/gawp-ci-appdef.log || {
      echo "the app opened 1bna without its defaults: missing '$want'"
      grep -E "^default" /tmp/gawp-ci-appdef.log || echo "  (no default lines)"
      exit 1; }
  done
  echo "defaults  the app opens a duplex as the CLI does"
  # THE APP OWNS `.gawp` AND COULD NOT OPEN ONE.
  #
  # Info.plist declares `.gawp` as Editor with rank Owner — the highest,
  # which makes GAWP the Finder's default handler for its own file format —
  # and every opened URL became `load "<path>"`, so a double-clicked script
  # went to the structure reader and came back "could not be read". Claiming
  # a file type is a promise to the operating system, made in the bundle and
  # broken in the handler.
  stage "app scripts"
  timeout 60 ./build/GAWP.app/Contents/MacOS/GAWP -ApplePersistenceIgnoreState YES --open demo --frametest 2 \
    > /tmp/gawp-ci-appscript.log 2>&1 || true
  grep -qE "^script    demo\.gawp · [0-9]+ statements" \
    /tmp/gawp-ci-appscript.log || {
      echo "the app did not run the demo script it ships"
      grep -E "^(script|NO STRUCTURE)" /tmp/gawp-ci-appscript.log \
        || echo "  (it said nothing at all)"
      exit 1; }
  # AND THE SCRIPT MUST HAVE DONE SOMETHING. A script that parses, runs and
  # loads nothing would pass the line above while drawing an empty viewport.
  grep -qE "frames [0-9]+ in .*, [1-9][0-9]* atoms" /tmp/gawp-ci-appscript.log \
    || { echo "the demo script ran and left the viewport empty"
         grep -E "frames|NO STRUCTURE" /tmp/gawp-ci-appscript.log; exit 1; }
  echo "scripts   the app runs the .gawp it claims to own"
else
  echo "── frames ── skipped: no window server (needs an Aqua session)"
fi
# THE WHOLE WORKFLOW, end to end: a .gawp script in, a figure out. This is what
# the tool is FOR, and until today it did not exist — `run` validated and wrote
# nothing, `render` took one statement. A CI that never runs a script has never
# checked the thing the user actually does.
stage "script"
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
stage "tier C"
./.build/release/gawp-cli pathtrace fixtures/cif/1ubq.cif /tmp/gawp-ci-pt.png \
  --samples 64 --bounces 3
test -s /tmp/gawp-ci-pt.png || { echo "no traced figure"; exit 1; }
# And denoised, which is the configuration a figure would actually use.
./.build/release/gawp-cli pathtrace fixtures/cif/1ubq.cif \
  /tmp/gawp-ci-pt-dn.png --samples 8 --bounces 3 --denoise
test -s /tmp/gawp-ci-pt-dn.png || { echo "no denoised figure"; exit 1; }
# `with shadows` IS THE SCRIPT'S REQUEST FOR TIER C.
#
# The path tracer was reachable only through a `--trace` flag, so a figure
# that needed it could not be regenerated from its own script — which is what
# §7's provenance stamp exists to promise. `STYLE.md` §11 lists `shadows`
# among the decorations, and GAWP's own error message used to answer it with
# "use --trace": the syntax was named a spec ago and only the wire was
# missing.
#
# AND IT MUST REFUSE WHAT IT CANNOT DRAW. Tier C traces spheres; tracing the
# atoms under a ribbon hands back a space-filling model under the name of one.
# That printed a warning and traced anyway until today, which is a wrong
# figure with a note above it — and the note is not what a reader keeps.
cat > /tmp/gawp-ci-shadows.gawp <<'SCRIPT'
load "fixtures/cif/1ubq.cif"
hide water
show the protein as spheres with shadows
colour the protein by element
SCRIPT
./.build/release/gawp-cli run /tmp/gawp-ci-shadows.gawp \
  --export nature-single-column --out /tmp/gawp-ci-shadows.png \
  > /tmp/gawp-ci-shadows.log 2>&1 \
  || { echo "\`with shadows\` failed on a sphere figure"; \
       tail -3 /tmp/gawp-ci-shadows.log; exit 1; }
grep -q "path traced" /tmp/gawp-ci-shadows.log || {
  echo "\`with shadows\` did not reach tier C — it rasterised instead"
  grep -E "^(tier C|wrote)" /tmp/gawp-ci-shadows.log; exit 1; }
# A CARTOON TRACES NOW. This stage asserted the opposite until the ribbon's
# own triangles went into the acceleration structure, and it was right to:
# tier C drew spheres, so a traced cartoon could only have been the atoms
# under the ribbon. The refusal was the honest answer to a limitation, never
# the goal, and it made `with shadows` inapplicable to the DEFAULT STYLE.
sed 's/as spheres with shadows/as cartoon with shadows/' \
  /tmp/gawp-ci-shadows.gawp > /tmp/gawp-ci-shadows-cartoon.gawp
./.build/release/gawp-cli run /tmp/gawp-ci-shadows-cartoon.gawp \
  --export nature-single-column --out /tmp/gawp-ci-shadows2.png \
  > /tmp/gawp-ci-shadows2.log 2>&1 \
  || { echo "a cartoon with shadows was refused"; \
       tail -3 /tmp/gawp-ci-shadows2.log; exit 1; }
grep -q "ribbon triangles traced" /tmp/gawp-ci-shadows2.log || {
  echo "a cartoon with shadows produced no traced triangles"
  grep -E "^tier C" /tmp/gawp-ci-shadows2.log; exit 1; }
# AND THE FIGURE IS NOT BLANK. Both failures found building this produced a
# finished file and a successful-looking run: a pure black image when the
# colour buffer came back nil, and a pure white one when Metal handed every
# triangle hit to a bounding-box intersection function. A byte count cannot
# tell either of those from a figure.
./.build/release/gawp-cli honesty fixtures/cif/1ubq.cif > /dev/null 2>&1 || true
python3 - <<'PYEOF' || exit 1
import sys, zlib, struct
path = "/tmp/gawp-ci-shadows2.png"
data = open(path, "rb").read()
# Decode just enough of the PNG to count distinct luminances.
pos, idat, w, h, depth, ctype = 8, b"", 0, 0, 0, 0
while pos < len(data):
    ln = struct.unpack(">I", data[pos:pos+4])[0]
    typ = data[pos+4:pos+8]
    if typ == b"IHDR":
        w, h, depth, ctype = struct.unpack(">IIBB", data[pos+8:pos+18])
    elif typ == b"IDAT":
        idat += data[pos+8:pos+8+ln]
    pos += 12 + ln
if ctype != 6 or depth != 8:
    print("tier C figure is not 8-bit RGBA; cannot check it is non-blank")
    sys.exit(0)
raw = zlib.decompress(idat)
stride = w * 4
prev = bytearray(stride)
seen = set()
off = 0
for _ in range(h):
    f = raw[off]; off += 1
    line = bytearray(raw[off:off+stride]); off += stride
    for i in range(stride):
        a = line[i-4] if i >= 4 else 0
        b = prev[i]
        c = prev[i-4] if i >= 4 else 0
        if f == 1: line[i] = (line[i] + a) & 255
        elif f == 2: line[i] = (line[i] + b) & 255
        elif f == 3: line[i] = (line[i] + (a + b) // 2) & 255
        elif f == 4:
            p = a + b - c
            pa, pb, pc = abs(p-a), abs(p-b), abs(p-c)
            pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
            line[i] = (line[i] + pr) & 255
    for i in range(0, stride, 4):
        seen.add((line[i], line[i+1], line[i+2]))
    prev = line
if len(seen) < 8:
    print("the traced cartoon is a blank field — %d distinct colours" % len(seen))
    sys.exit(1)
print("shadows   cartoon traced, %d distinct colours in the figure" % len(seen))
PYEOF
echo "shadows   traced from the script; a cartoon traces"
# A CARTOON AND SPHERES IN ONE FIGURE. This crashed both binaries outright
# -- exit 134, uncaught NSException -- because Metal will not hold triangle
# and bounding-box geometry in one primitive acceleration structure, and
# reports it by sending `boundingBoxBuffer` to the triangle descriptor. It
# shipped in 1.2 (6). One primitive structure per geometry type under an
# instance structure fixes it; this is the figure that found it.
cat > /tmp/gawp-ci-mixed.gawp <<'SCRIPT'
load "fixtures/cif/1ubq.cif"
hide water
show the protein as cartoon with shadows
show residue 48 of chain A as spheres
SCRIPT
./.build/release/gawp-cli run /tmp/gawp-ci-mixed.gawp \
  --export nature-single-column --out /tmp/gawp-ci-mixed.png \
  > /tmp/gawp-ci-mixed.log 2>&1 \
  || { echo "a cartoon with a sphere selection could not be traced"; \
       tail -3 /tmp/gawp-ci-mixed.log; exit 1; }
grep -q "atoms and .* ribbon triangles traced" /tmp/gawp-ci-mixed.log || {
  echo "the mixed figure did not trace BOTH geometries"
  grep -E "^tier C" /tmp/gawp-ci-mixed.log; exit 1; }
echo "shadows   a cartoon and spheres trace together"
# A MESHED SURFACE IS TRACED AS ITS OWN TRIANGLES, since 2026-12-01. This
# stage asserted the opposite -- "a surface with shadows traced anyway — tier
# C has no mesh for one" -- and that had been false since 1a29705 put the
# surface's triangles in the ribbon buffer the tracer takes. What must never
# happen is the thing the refusal was FOR: atoms traced under a surface. A
# surface over the whole protein hides every one, so the trace must report
# triangles and no atoms.
sed 's/as spheres with shadows/as surface with shadows/' \
  /tmp/gawp-ci-shadows.gawp > /tmp/gawp-ci-shadows-surf.gawp
./.build/release/gawp-cli run /tmp/gawp-ci-shadows-surf.gawp \
     --export nature-single-column --out /tmp/gawp-ci-shadows3.png \
     > /tmp/gawp-ci-shadows3.log 2>&1 \
  || { echo "a meshed surface with shadows could not be traced"; \
       tail -3 /tmp/gawp-ci-shadows3.log; exit 1; }
grep -qE "^tier C +[0-9]+ ribbon triangles traced" /tmp/gawp-ci-shadows3.log || {
  echo "a surface with shadows did not trace as triangles alone:"
  grep -E "^tier C" /tmp/gawp-ci-shadows3.log; exit 1; }
# AND A TRANSPARENT ONE IS STILL REFUSED, WITH THE REASON. Tier C's triangles
# are opaque; a solid surface under a script that says 50% is a different
# figure, and tracing the atoms instead would be the old substitution.
sed 's/as spheres with shadows/as surface, 50% transparent with shadows/' \
  /tmp/gawp-ci-shadows.gawp > /tmp/gawp-ci-shadows-clear.gawp
if ./.build/release/gawp-cli run /tmp/gawp-ci-shadows-clear.gawp \
     --export nature-single-column --out /tmp/gawp-ci-shadows4.png \
     > /tmp/gawp-ci-shadows4.log 2>&1; then
  echo "a transparent surface with shadows traced anyway — tier C is opaque"
  exit 1
fi
grep -q "space-filling model under the name of" /tmp/gawp-ci-shadows4.log || {
  echo "a transparent surface with shadows failed without saying why"
  tail -3 /tmp/gawp-ci-shadows4.log; exit 1; }
echo "shadows   a meshed surface traces as triangles; a transparent one is refused"
# THE FIRST REAL STYLISATION STAGE, and the two defects shipping one found.
#
# v1.1 scope item 5 estimated molart's painter styles as presets on existing
# machinery. There was no post-process stage at all — `posterise` is a boolean
# on the `toon` material and `hatch` is the honesty texture for alternate
# conformations. `with hatching` is the stage; the `Ink` sheet is the first
# style built on it, and it is a STYLE SHEET because §10's rule — a sheet may
# use only `show`, `colour` and `label` — is what makes an artist style unable
# to move atoms.
#
# Using it exposed two things a single-statement sheet never could:
#
#  1. A sheet must name both polymers to work across structures, and on a
#     protein `show the nucleic acid as cartoon` matched nothing AND WON,
#     because the last polymer style in the script took effect whether or not
#     it resolved. The ribbon drew no residues and 1UBQ fell back to spheres —
#     a space-filling model where the sheet says cartoon.
#  2. The load default's rainbow legend survived the sheet repainting every
#     atom flat, so the figure came out in one blue under a legend reading
#     "position in chain · N-terminus · C-terminus". §4 rule ② inverted, and
#     worse than the original, because a reader has no reason to doubt it.
stage "stylisation"
cat > /tmp/gawp-ci-ink.gawp <<'SCRIPT'
load 1ubq
hide water
use the Ink style
SCRIPT
./.build/release/gawp-cli run /tmp/gawp-ci-ink.gawp \
  --export nature-single-column --out /tmp/gawp-ci-ink.png \
  > /tmp/gawp-ci-ink.log 2>&1 || { echo "the Ink style sheet failed"
                                   tail -3 /tmp/gawp-ci-ink.log; exit 1; }
grep -q "^hatching  [1-9][0-9]* inked pixels" /tmp/gawp-ci-ink.log \
  || { echo "\`with hatching\` inked nothing"; exit 1; }
grep -q "^cartoon " /tmp/gawp-ci-ink.log || {
  echo "the sheet says cartoon and the figure is not one — a polymer style"
  echo "that matched nothing displaced the one that did"
  grep -E "^(cartoon|show|spheres)" /tmp/gawp-ci-ink.log; exit 1; }
grep -q "^legend    dropped" /tmp/gawp-ci-ink.log || {
  echo "a flat repaint left the ramp's legend standing over it"
  grep -E "^legend" /tmp/gawp-ci-ink.log; exit 1; }
# AND A RAMP APPLIED LAST KEEPS ITS LEGEND, or the rule above has simply
# turned §4 rule ② off.
cat > /tmp/gawp-ci-ramp.gawp <<'SCRIPT'
load 1ubq
hide water
show the protein as cartoon
colour the protein in deep blue
colour the protein by B-factor
SCRIPT
./.build/release/gawp-cli run /tmp/gawp-ci-ramp.gawp \
  --export nature-single-column --out /tmp/gawp-ci-ramp.png \
  > /tmp/gawp-ci-ramp.log 2>&1 || { echo "the ramp script failed"; exit 1; }
grep -qE "^legend    B-factor" /tmp/gawp-ci-ramp.log || {
  echo "a ramp applied last lost its legend — §4 rule 2 is now off"
  grep -E "^legend" /tmp/gawp-ci-ramp.log; exit 1; }
# **AND A KEYLESS SCHEME ON OTHER ATOMS LEAVES THE KEY ALONE.**
#
# `colour the ligand by element` has no legend and never could: element
# colours are a convention, not a scale. It was still clearing the one on
# screen, so a protein coloured by B-factor with its ligand coloured by
# element afterwards drew a ramped figure with nothing to read it by. Seen
# first on 1ATP, where a kinase in eight KLIFS motif colours lost the
# legend naming them.
#
# The rule above still holds: a flat repaint OVER THE LEGEND'S OWN ATOMS
# drops it. This is the other case — different atoms, so the key still
# describes what it always described.
cat > /tmp/gawp-ci-keyless.gawp <<'SCRIPT'
load 1atp
hide water
show the protein as cartoon
colour the protein by B-factor
show the ligand as sticks
colour the ligand by element
SCRIPT
./.build/release/gawp-cli run /tmp/gawp-ci-keyless.gawp \
  --export nature-single-column --out /tmp/gawp-ci-keyless.png \
  > /tmp/gawp-ci-keyless.log 2>&1 \
  || { echo "the keyless-colour script failed"; exit 1; }
grep -qE "^legend    B-factor" /tmp/gawp-ci-keyless.log || {
  echo "colouring the ligand by element took away the protein's B-factor key"
  grep -E "^legend" /tmp/gawp-ci-keyless.log; exit 1; }
echo "legend    a keyless scheme on other atoms leaves the key standing"

# THE SECOND STAGE AND THE SECOND SHEET. `Press` is `Ink`'s sibling: the
# press idiom rather than the pen, on the halftone pass rather than the hatch
# one. Checked the same way, and for the same reason the Ink check exists —
# a decoration that parses, round-trips and inks nothing is the shape of
# defect this whole stage was built under.
cat > /tmp/gawp-ci-press.gawp <<'SCRIPT'
load 1ubq
hide water
use the Press style
SCRIPT
./.build/release/gawp-cli run /tmp/gawp-ci-press.gawp \
  --export nature-single-column --out /tmp/gawp-ci-press.png \
  > /tmp/gawp-ci-press.log 2>&1 || { echo "the Press style sheet failed"
                                     tail -3 /tmp/gawp-ci-press.log; exit 1; }
grep -q "^halftone  [1-9][0-9]* inked pixels" /tmp/gawp-ci-press.log \
  || { echo "\`with halftone\` inked nothing"; exit 1; }
# AND THE PEN GOES ROUND THE SHAPE LAST. Both exporters claimed this order in
# a comment and one of them ran the other way until 2026-11-26, so it is
# asserted here on the figure's own report as well as in the sources.
python3 - /tmp/gawp-ci-press.log <<'ORDER'
import sys, pathlib
lines = [l.split()[0] for l in pathlib.Path(sys.argv[1]).read_text().splitlines()
         if l[:8].strip() in ("halftone", "outlines")]
if lines != ["halftone", "outlines"]:
    sys.exit(f"the pen passes ran in the order {lines}, not interior then edge")
ORDER
# **AND A PDF SAYS WHAT IT CANNOT CARRY.** The pen passes ink the raster
# buffer; a `.pdf` target throws that buffer away and rebuilds the figure out
# of vector facets. Until 2026-11-26 the same script announced 78,633
# screened and 9,820 outlined pixels and wrote a file with neither -- a
# report positively wrong about the file beside it.
./.build/release/gawp-cli run /tmp/gawp-ci-press.gawp \
  --export nature-single-column --out /tmp/gawp-ci-press.pdf \
  > /tmp/gawp-ci-press-pdf.log 2>&1 || { echo "the Press sheet failed as PDF"
                                         tail -3 /tmp/gawp-ci-press-pdf.log
                                         exit 1; }
grep -q "inked pixels" /tmp/gawp-ci-press-pdf.log && {
  echo "the PDF export reported ink it then discarded"
  grep -E "^(halftone|hatching|outlines)" /tmp/gawp-ci-press-pdf.log; exit 1; }
grep -q "^halftone  not applied" /tmp/gawp-ci-press-pdf.log || {
  echo "the PDF dropped the halftone pass without saying so"
  grep -E "^(halftone|outlines)" /tmp/gawp-ci-press-pdf.log; exit 1; }
echo "stylise   hatching inks, the sheet draws a cartoon, the legend follows"
echo "stylise   the press sheet screens, and the pen goes round the shape last"
# THE THIRD STAGE AND THE THIRD SHEET. `Cut` is the paper idiom: the figure
# reduced to flat areas of one colour, with the same outline. Checked for the
# same reason as the other two -- a decoration that parses, round-trips and
# changes nothing is the shape of defect this whole stage was built under.
cat > /tmp/gawp-ci-cut.gawp <<'SCRIPT'
load 1ubq
hide water
use the Cut style
SCRIPT
./.build/release/gawp-cli run /tmp/gawp-ci-cut.gawp \
  --export nature-single-column --out /tmp/gawp-ci-cut.png \
  > /tmp/gawp-ci-cut.log 2>&1 || { echo "the Cut style sheet failed"
                                   tail -3 /tmp/gawp-ci-cut.log; exit 1; }
grep -q "^flat      [1-9][0-9]* pixels moved" /tmp/gawp-ci-cut.log \
  || { echo "\`with flat colour\` flattened nothing"; exit 1; }
# AND THE FIGURE REALLY IS FLAT. The log line counts pixels it MOVED, which a
# pass that moved them all by one would satisfy. `png-stats.py` reports the
# dominant colours; a four-band figure on white has few of them, and the
# un-flattened render of the same script has many.
python3 - <<'BANDS'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("pngstats", "scripts/png-stats.py")
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
# MERGED TO A COARSE GRID FIRST. Anti-aliasing puts (165,84,2), (166,84,1)
# and (166,84,0) in the figure, which are one band ±1 and not three tones:
# counted raw, the flattened render has 17 "tones" and the check would be
# measuring the rasteriser. Merged, it has 6 against 18 for the same script
# without the pass.
merged = {}
for f, c in m.decode("/tmp/gawp-ci-cut.png"):
    key = tuple(v // 16 for v in c)
    merged[key] = merged.get(key, 0) + f
tones = [k for k, f in merged.items() if f > 0.002]
if len(tones) > 10:
    sys.exit(f"the flattened figure has {len(tones)} tones above 0.2%: "
             "it is still a gradient")
print(f"stylise   the cut sheet leaves {len(tones)} tones above 0.2%")
BANDS
# **AND THE FOURTH SHEET, WHOSE DECORATION CARRIES AN ARTICLE.** `with a
# wash` arrives at the exporter as `a wash`, so an equality test against
# `wash` is false: on its first run the statement parsed, round-tripped,
# printed "decoration with a wash: not applied in v1" and changed nothing.
# **AND THE COUNT MUST BE NONZERO, which is what `[0-9]*` did not say.**
#
# Each of the four checks below reads the pass's own report and asserted the
# LINE existed, with `[0-9]*` for the count — a pattern "0 pixels softened"
# satisfies. So the check written to prove the wash softened something passed
# while it softened nothing, and it did exactly that from the moment the
# traced frame became the default and carried no depth buffer: four passes
# reporting success over an empty subject, and a green gate above them.
#
# `[1-9][0-9]*` is the whole fix. A guard that cannot fail in the case it
# exists to catch is not a weaker guard than none, it is a more expensive
# one — it also costs the confidence of everything around it.
# That failure mode is invisible to a parser test, which is why it is checked
# here, on the figure's own report.
cat > /tmp/gawp-ci-wash.gawp <<'SCRIPT'
load 1ubq
hide water
use the Wash style
SCRIPT
./.build/release/gawp-cli run /tmp/gawp-ci-wash.gawp \
  --export nature-single-column --out /tmp/gawp-ci-wash.png \
  > /tmp/gawp-ci-wash.log 2>&1 || { echo "the Wash style sheet failed"
                                    tail -3 /tmp/gawp-ci-wash.log; exit 1; }
grep -q "^wash      [1-9][0-9]* pixels softened" /tmp/gawp-ci-wash.log \
  || { echo "\`with a wash\` softened nothing"; exit 1; }
grep -q "not applied in v1" /tmp/gawp-ci-wash.log && {
  echo "a decoration the exporter supports was reported as unsupported"
  grep "not applied" /tmp/gawp-ci-wash.log; exit 1; }
echo "stylise   the wash sheet softens, article and all"
echo "stylise   a PDF says which passes it cannot carry, instead of claiming them"
# **AND THE FIGURE'S OWN FURNITURE REACHES THE VECTOR FILE.** §8 promises
# that "labels and measurement lines export as true vectors" and the vector
# format was the one carrying neither them nor a scale bar: `FigureFurniture`
# was written into the raster exporter on 2026-11-25 and reached the PDF path
# through nobody.
stage "furniture"
cat > /tmp/gawp-ci-furniture.gawp <<'SCRIPT'
load 1ubq
hide water
show the protein as cartoon in deep blue
measure the distance between residue 10 and residue 40
SCRIPT
for ext in png pdf; do
  ./.build/release/gawp-cli run /tmp/gawp-ci-furniture.gawp \
    --export nature-single --out "/tmp/gawp-ci-furniture.$ext" \
    > "/tmp/gawp-ci-furniture-$ext.log" 2>&1 \
    || { echo "the measured figure failed as $ext"
         tail -3 "/tmp/gawp-ci-furniture-$ext.log"; exit 1; }
  grep -qE "^measure   1 line\(s\) drawn on the figure" \
    "/tmp/gawp-ci-furniture-$ext.log" || {
      echo "the $ext export drew no measurement line"
      grep -E "^measure" "/tmp/gawp-ci-furniture-$ext.log"; exit 1; }
done
# THE PDF'S OWN INK IS CHECKED IN THE SUITE, not here:
# `FigureFurnitureTests.vectorCarriesTheFurniture` renders the page back and
# counts dark pixels in the top half and bottom right, because a line nobody
# can see would satisfy the greps above. Measuring it here instead would need
# a regional decoder; `png-stats.py` aggregates and discards position, and the
# whole-figure ink moves from 0.0300 to 0.0305 when the furniture is added --
# a threshold no honest person would trust.
echo "furniture the measurement and the bar reach both formats"
# TASK 4.3 — a raymarched density isosurface, contour as a uniform.
# A REAL MULTIMERIC ASSEMBLY. Every other fixture is a monomer whose assembly
# is the identity, so until 1HHO was committed nothing could catch a pass that
# ignored the assembly transforms — and the cartoon pass did.
stage "assembly"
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
# **THE CAMERA, THROUGH `render`'s ONE-STATEMENT PATH.**
#
# `render` handed `turn the view 90 degrees about y` to the selection
# engine, which refused `the view` and then RECOMMENDED that same sentence
# in its refusal. It was right about the language — `gawp-cli run` has
# always executed it — and wrong about the path it was printed on.
#
# Checked by rendering twice and comparing the bytes, because "it was
# accepted" is what the broken version also reported: `look at the ligand`
# printed `view look at the ligand` while framing the whole protein,
# having been handed 3070 spheres for a 31-atom selection.
stage "camera, in render"
./.build/release/gawp-cli render fixtures/cif/1ubq.cif /tmp/gawp-ci-cam0.png \
  "show the protein as cartoon" > /tmp/gawp-ci-cam0.log 2>&1
./.build/release/gawp-cli render fixtures/cif/1ubq.cif /tmp/gawp-ci-cam1.png \
  "turn the view 90 degrees about y" > /tmp/gawp-ci-cam1.log 2>&1
grep -q "view      turn" /tmp/gawp-ci-cam1.log \
  || { echo "render did not apply the camera statement it recommends"; exit 1; }
if cmp -s /tmp/gawp-ci-cam0.png /tmp/gawp-ci-cam1.png; then
  echo "render reported turning the camera and drew the same figure"; exit 1
fi
echo "camera    render takes the sentence its own refusal recommended"
# AND `look at` FRAMES ON WHAT IT NAMES. The closure that feeds it spheres
# is the place the whole structure crept in once already.
./.build/release/gawp-cli render fixtures/cif/1atp.cif /tmp/gawp-ci-cam2.png \
  "look at the ligand" > /tmp/gawp-ci-cam2.log 2>&1
if cmp -s /tmp/gawp-ci-cam0.png /tmp/gawp-ci-cam2.png; then
  echo "look at the ligand framed the whole structure"; exit 1
fi
echo "camera    look at frames the atoms it names, not all of them"
# **AND THE EXPORTED FIGURE FOLLOWS IT, not just the scale bar.**
#
# `TracedFigure` copied the caller's camera and re-framed it on everything,
# so `look at the ligand` moved the camera the SCALE BAR is drawn from and
# not the camera the FIGURE is drawn from. Measured on 1ATP: the ink
# bounding box was identical with and without the sentence -- 956 by 624 px
# both times -- and 629 pixels differed, every one of them in the bar, which
# printed 5 Å across a 20 Å view. A wrong scale bar on an exported figure is
# worse than no scale bar.
#
# Checked on the TRACED path, because that is the one that was broken and
# the raster checks above pass either way.
cat > /tmp/gawp-ci-look.gawp <<'LOOK'
load "fixtures/cif/1atp.cif"
look at the ligand
LOOK
cat > /tmp/gawp-ci-nolook.gawp <<'NOLOOK'
load "fixtures/cif/1atp.cif"
NOLOOK
./.build/release/gawp-cli run /tmp/gawp-ci-look.gawp \
  --export nature-single-column --out /tmp/gawp-ci-look.png \
  > /tmp/gawp-ci-look.log 2>&1
./.build/release/gawp-cli run /tmp/gawp-ci-nolook.gawp \
  --export nature-single-column --out /tmp/gawp-ci-nolook.png \
  > /tmp/gawp-ci-nolook.log 2>&1
# NO BACKTICKS IN THE MESSAGE. Written as `look at` inside double quotes,
# the shell RAN it: command substitution, not a quotation. Under `set -e`
# the gate stopped there with nothing printed, which is the worst way for a
# check to fail -- it looked like the run simply ended.
grep -q "camera    look at the ligand" /tmp/gawp-ci-look.log \
  || { echo "the export path did not apply the look-at statement"; exit 1; }
if cmp -s /tmp/gawp-ci-look.png /tmp/gawp-ci-nolook.png; then
  echo "look at the ligand changed nothing in the exported figure"; exit 1
fi
# The figure, not only the furniture: a difference of a few hundred pixels
# is a redrawn scale bar and nothing else. Framing on one ligand instead of
# a 350-residue kinase changes most of the frame.
# `cmp -l` EXITS NON-ZERO WHEN THE FILES DIFFER, which is the case this
# check exists to measure. With `set -euo pipefail` at the top of this
# script that killed the run where it stood, printing nothing — the second
# time in one evening that a check of mine failed by vanishing rather than
# by saying anything.
differ=$( { cmp -l /tmp/gawp-ci-look.png /tmp/gawp-ci-nolook.png \
            2>/dev/null || true; } | wc -l | tr -d ' ')
if [ "$differ" -lt 20000 ]; then
  echo "look at changed only $differ bytes — the scale bar moved and the figure did not"
  exit 1
fi
echo "camera    the exported figure follows look at, not just its scale bar"

# NUCLEIC ACID. Every other fixture is a protein, which is why `the protein`
# matched any polymer and the ribbon's break threshold was wrong for a
# backbone it had never seen.
stage "nucleic"
./.build/release/gawp-cli render fixtures/cif/1bna.cif /tmp/gawp-ci-dna.png \
  "show the nucleic acid as cartoon in deep blue" > /tmp/gawp-ci-dna.log 2>&1
grep -q "2 segments" /tmp/gawp-ci-dna.log \
  || { echo "the DNA duplex did not build two backbone ribbons"; exit 1; }
# THE BASES, NOT JUST THE BACKBONE. "2 segments" passed all day while the
# duplex drew as two bare wires with nothing between them — a backbone trace
# is not a nucleic-acid cartoon, and the check that was here could not tell
# the difference. 1BNA is CGCGAATTCGCG twice: 12 purines, 12 pyrimidines.
cat > /tmp/gawp-ci-dna.gawp <<'DNA'
load "fixtures/cif/1bna.cif"
hide water
show the nucleic acid as cartoon
colour by chain
DNA
./.build/release/gawp-cli run /tmp/gawp-ci-dna.gawp \
  --export nature-single-column --out /tmp/gawp-ci-dna2.png \
  > /tmp/gawp-ci-dna2.log 2>&1
grep -q "ladder    24 bases as filled rings + 24 ribose (12 purine, 12 pyrimidine)" \
  /tmp/gawp-ci-dna2.log \
  || { echo "the duplex drew no base ladder:";
       grep -E "^(cartoon|ladder)" /tmp/gawp-ci-dna2.log; exit 1; }
# AND EVERY RUNG REACHES THE STRAND. Marc: "Nucleic acid bases should be
# connected to the strands." They were not — the only stick drawn was
# C1'->N9, whose two ends are both off the phosphate path the tube follows,
# so each base floated beside its strand. The renderer measures the widest
# distance from a rung's start to the drawn path and prints it; anything but
# zero means the attachment pass stopped working.
grep -q "joined to the strand, widest gap 0.000 Å" /tmp/gawp-ci-dna2.log \
  || { echo "a base ladder rung does not reach its backbone:";
       grep -E "^ladder" /tmp/gawp-ci-dna2.log; exit 1; }
# THE FOUR BASE OPTIONS ARE FOUR PICTURES, through the script path that the
# app and the CLI share. A decoration that parses, maps to a case and then
# draws the default is this repository's commonest defect.
for pair in "filled bases|as filled rings" "base blocks|as blocks" \
            "a base ladder|as rungs"; do
  opt="${pair%%|*}"; want="${pair##*|}"
  sed "s/as cartoon/as cartoon with $opt/" /tmp/gawp-ci-dna.gawp \
    > /tmp/gawp-ci-dna-opt.gawp
  ./.build/release/gawp-cli run /tmp/gawp-ci-dna-opt.gawp \
    --export nature-single-column --out /tmp/gawp-ci-dna-opt.png \
    > /tmp/gawp-ci-dna-opt.log 2>&1
  grep -q "ladder    24 bases $want" /tmp/gawp-ci-dna-opt.log || {
    echo "\`with $opt\` did not reach the figure:"
    grep -E "^(ladder|decoration)" /tmp/gawp-ci-dna-opt.log; exit 1; }
done
sed "s/as cartoon/as cartoon without bases/" /tmp/gawp-ci-dna.gawp \
  > /tmp/gawp-ci-dna-opt.gawp
./.build/release/gawp-cli run /tmp/gawp-ci-dna-opt.gawp \
  --export nature-single-column --out /tmp/gawp-ci-dna-opt.png \
  > /tmp/gawp-ci-dna-opt.log 2>&1
grep -q "^ladder" /tmp/gawp-ci-dna-opt.log && {
  echo "\`without bases\` still drew a ladder:"
  grep -E "^ladder" /tmp/gawp-ci-dna-opt.log; exit 1; }
echo "bases     four options, four figures — filled, blocks, rungs, none"
# AND THE LADDER SPANS ITS PAIRS. A ladder of stubs pointing at each other
# across a gap is the complaint about the bases, one rung further along — and
# it looks almost right, which is why it needs a count rather than an eye.
# Twelve Watson-Crick pairs, each drawn as two half-rungs that meet.
sed "s/as cartoon/as cartoon with a base ladder/" /tmp/gawp-ci-dna.gawp \
  > /tmp/gawp-ci-dna-lad.gawp
./.build/release/gawp-cli run /tmp/gawp-ci-dna-lad.gawp \
  --export nature-single-column --out /tmp/gawp-ci-dna-lad.pdf \
  > /tmp/gawp-ci-dna-lad.log 2>&1
grep -q "24 bases as rungs" /tmp/gawp-ci-dna-lad.log || {
  echo "the ladder option did not reach the figure:"
  grep -E "^(ladder|decoration)" /tmp/gawp-ci-dna-lad.log; exit 1; }
echo "ladder    rungs span Watson-Crick pairs, halves meeting in the middle"
# MULTI-MODEL. Every other fixture has one model, which is why modelNumber sat
# unused since Phase 1 and DSSP happily formed hydrogen bonds between models.
stage "ensemble"
./.build/release/gawp-cli render fixtures/cif/1d3z.cif /tmp/gawp-ci-nmr.png \
  "show the protein as cartoon in deep blue" > /tmp/gawp-ci-nmr.log 2>&1
grep -q "10 segments" /tmp/gawp-ci-nmr.log \
  || { echo "the ensemble did not build ten models"; exit 1; }
# ALTERNATE CONFORMATIONS. Seven fixtures and not one altloc between them,
# while any structure better than ~1.8 A has them. Crambin at 0.54 A has 381
# of 843 atoms disordered, including three-way.
stage "conformers"
./.build/release/gawp-cli render fixtures/cif/1ejg.cif /tmp/gawp-ci-alt.png \
  "show conformer A as sticks in deep blue" > /tmp/gawp-ci-alt.log 2>&1
grep -q "637 of 843" /tmp/gawp-ci-alt.log \
  || { echo "conformer A did not select the shared backbone plus A"; exit 1; }
# A GLYCOPROTEIN TRIMER. 51 asym chains for three protomers, 927 unobserved
# residues, and the one structure that needed `colour by chain` to actually
# produce more than one colour.
stage "trimer"
cat > /tmp/gawp-ci-spike.gawp <<'SCRIPT'
load 6vxx
hide water
show the protein as cartoon
colour the protein by chain
export at 1200x900 as png
SCRIPT
./.build/release/gawp-cli run /tmp/gawp-ci-spike.gawp --export nature-single \
  --out /tmp/gawp-ci-spike.png > /tmp/gawp-ci-spike.log 2>&1
grep -q "36 segments" /tmp/gawp-ci-spike.log \
  || { echo "the spike cartoon did not break at its disordered loops"; exit 1; }
# §4 RULE ③ — an explicit, frozen ramp range. This crashed the exporter with a
# Swift trap until the clamp was applied at both ends, and auto-scaling could
# never have revealed it.
stage "frozen scale"
cat > /tmp/gawp-ci-frozen.gawp <<'SCRIPT'
load 1ubq
hide water
show the protein as cartoon
colour the protein by b-factor from 10 to 40
export at 1200x900 as png
SCRIPT
./.build/release/gawp-cli run /tmp/gawp-ci-frozen.gawp \
  --export nature-single --out /tmp/gawp-ci-frozen.png \
  > /tmp/gawp-ci-frozen.log 2>&1
grep -q "10.0…40.0 \[frozen\]" /tmp/gawp-ci-frozen.log \
  || { echo "the frozen range was not honoured or not reported"; exit 1; }
# §4 RULE ② — the legend. Every property-coloured figure this project made
# before today went out with no scale, which is the PyMOL behaviour the rule
# names as the thing to fix.
stage "legend"
grep -q "legend    B-factor" /tmp/gawp-ci-frozen.log \
  || { echo "a property-coloured figure carried no legend"; exit 1; }
# TASK 4.5 — an omit difference map with automatic signed contours, and the
# script lines they write. §1 applies to automatic behaviour as much as to
# anything typed.
stage "omit map"
./.build/release/gawp-cli omit fixtures/cif/1atp.cif /tmp/gawp-ci-omit.png \
  > /tmp/gawp-ci-omit.log 2>&1
grep -q "+3 sigma in green" /tmp/gawp-ci-omit.log \
  || { echo "the difference contours were not recorded"; exit 1; }
# TASK 4.11 — a measurement in a script must actually measure, and its
# criteria must land in the frozen record. 'four hydrogen bonds' means nothing
# without the cut-offs that produced it.
stage "measure"
cat > /tmp/gawp-ci-meas.gawp <<'SCRIPT'
load 1atp
hide water
show the protein as cartoon
measure hydrogen bonds between the ligand and the protein
export at 1200x900 as png
SCRIPT
./.build/release/gawp-cli run /tmp/gawp-ci-meas.gawp --export nature-single \
  --out /tmp/gawp-ci-meas.png > /tmp/gawp-ci-meas.log 2>&1
grep -q "1 frozen binding(s) after execution" /tmp/gawp-ci-meas.log \
  || { echo "a scripted measurement froze nothing"; exit 1; }
# EVERY FIXTURE THROUGH ONE PATH. A sweep is how the nucleic-acid default was
# found: the defaults named 'the protein' unconditionally, which selects
# nothing in a DNA duplex, and each feature looked right on the file I had in
# mind while writing it.
# TASK 4.17 — "a reviewer can regenerate from the figure." Metadata being
# present is not the claim; the claim is that someone holding ONLY the PNG can
# reproduce it. So the round trip runs, and the pixels are compared.
# §8's HYBRID EXPORT — "cartoons are vectors". The plan reported a layer split
# on every export since Phase 2 and there was no PDF writer at all, so this
# checks the FILE: a real PDF, with vector paths and no image XObject.
# TASK 4.8 — layer ④. The acceptance is "survives save/load; shareable", so
# the annotation has to come back OUT of the figure, not merely go in.
# TASK 4.9 — §7's honesty texture must reach a FIGURE, not just a CLI count.
# ModelHonesty printed counts since Phase 1 and nothing in the renderer read
# them, so 1EJG's 19 alternate-conformation residues were invisible.
# TASK 4.4 — the detector was tested from Phase 4's start and every test built
# an MTZFile by hand. Nothing could read one, so the check that makes the
# wrong-column class of error impossible could not be pointed at a file.
stage "mtz"
./.build/release/gawp-cli mtz fixtures/maps/synthetic.mtz \
  > /tmp/gawp-ci-mtz.log 2>&1 || { echo "MTZ read failed"; exit 1; }
grep -q "FWT/PHWT" /tmp/gawp-ci-mtz.log \
  || { echo "FWT/PHWT was not detected from a real file"; exit 1; }
grep -q "DELFWT/PHDELWT" /tmp/gawp-ci-mtz.log \
  || { echo "the difference map columns were not kept distinct"; exit 1; }
grep -q "transform" /tmp/gawp-ci-mtz.log \
  || { echo "reflections were never transformed"; exit 1; }
stage "honesty"
cat > /tmp/gawp-ci-hon.gawp <<'SCRIPT'
load 1ejg
show the protein as spheres
colour the protein by B-factor
export at 1200x900 as png
SCRIPT
./.build/release/gawp-cli run /tmp/gawp-ci-hon.gawp --export nature-single \
  --out /tmp/gawp-ci-hon.png > /tmp/gawp-ci-hon.log 2>&1 \
  || { echo "honesty export failed"; exit 1; }
# The WORDS A READER SEES, not the case name. `HonestyFlag.label` was
# added on 2026-11-24 when Marc ruled on one term for one concept, and
# this line is what caught the CLI sharing the renderer's notice path.
grep -q "alternate conformations → hatched" /tmp/gawp-ci-hon.log \
  || { echo "altlocs were not flagged in a 0.54 A structure"; exit 1; }
# AND THE COLOUR CHANNEL IS STILL CARRYING DATA. §7's claim is 'texture, never
# colour', so a figure must show B-factor AND honesty at once.
grep -q "legend    B-factor" /tmp/gawp-ci-hon.log \
  || { echo "the colour channel stopped carrying its property"; exit 1; }
stage "annotate"
cat > /tmp/gawp-ci-anno.gawp <<'SCRIPT'
load 1atp
hide water
show the protein as cartoon
annotate the ligand as the nucleotide pocket
export at 1200x900 as png
SCRIPT
./.build/release/gawp-cli run /tmp/gawp-ci-anno.gawp --export nature-single \
  --out /tmp/gawp-ci-anno.png > /tmp/gawp-ci-anno.log 2>&1 \
  || { echo "annotating export failed"; exit 1; }
grep -q "ATP355/E" /tmp/gawp-ci-anno.log \
  || { echo "an assertion did not freeze to a residue"; exit 1; }
./.build/release/gawp-cli regenerate /tmp/gawp-ci-anno.png \
  /tmp/gawp-ci-anno2.png > /tmp/gawp-ci-anno2.log 2>&1 \
  || { echo "regeneration failed"; exit 1; }
grep -q "annotate the ligand as the nucleotide pocket" /tmp/gawp-ci-anno2.log \
  || { echo "the assertion did not survive the figure round trip"; exit 1; }
stage "vector"
cat > /tmp/gawp-ci-vec.gawp <<'SCRIPT'
load 1ubq
hide water
show the protein as cartoon
colour the protein by B-factor
export at 1200x900 as png
SCRIPT
./.build/release/gawp-cli run /tmp/gawp-ci-vec.gawp --export nature-single \
  --out /tmp/gawp-ci-vec.pdf > /tmp/gawp-ci-vec.log 2>&1 \
  || { echo "PDF export failed"; exit 1; }
grep -q "entirely vector" /tmp/gawp-ci-vec.log \
  || { echo "a cartoon-only figure still carried a raster layer"; exit 1; }
# THE PDF MUST DRAW THE STYLE THE SCRIPT ASKED FOR, and the bases with it.
#
# The exporter called `VectorExport.facets` without a `style:` argument and
# took the `.cartoon` default, so `as trace` rasterised as a 0.15 A thread and
# PRINTED as a full cartoon ribbon — 3364 facets either way, measured. A
# figure whose vector and raster forms disagree is worse than one that only
# rasterises, which is the exporter's own stated rule.
#
# The duplex is the sharpest version of the same question: cartoon carries the
# base ladder and trace must not, so the two counts have to differ.
vec_facets() {
  ./.build/release/gawp-cli run "$1" --export nature-single-column \
    --out "$2" 2>&1 | grep -oE 'vector: [0-9]+ cartoon facets' \
    | grep -oE '[0-9]+'
}
cat > /tmp/gawp-ci-vec-dna.gawp <<'SCRIPT'
load "fixtures/cif/1bna.cif"
hide water
show the nucleic acid as cartoon
colour by chain
SCRIPT
sed 's/as cartoon/as trace/' /tmp/gawp-ci-vec-dna.gawp \
  > /tmp/gawp-ci-vec-dna-trace.gawp
cart=$(vec_facets /tmp/gawp-ci-vec-dna.gawp /tmp/gawp-ci-vec-dna.pdf)
trac=$(vec_facets /tmp/gawp-ci-vec-dna-trace.gawp /tmp/gawp-ci-vec-dna-trace.pdf)
if [ -z "$cart" ] || [ -z "$trac" ]; then
  echo "the duplex produced no vector facet count"; exit 1
fi
if [ "$cart" -le "$trac" ]; then
  echo "the PDF ignores the polymer style: cartoon $cart facets, trace $trac"
  exit 1
fi
echo "vector    duplex cartoon $cart facets, trace $trac — the ladder is in the PDF"
# AND THE PDF FOLLOWS THE BASE OPTION, not only the style word. The exporter
# took a `.cartoon` default once and printed a trace as a full ribbon; a
# `with base blocks` figure that printed as filled rings would be that bug
# one field later, in the format a journal actually receives.
sed 's/as cartoon/as cartoon with base blocks/' /tmp/gawp-ci-vec-dna.gawp \
  > /tmp/gawp-ci-vec-dna-blocks.gawp
blok=$(vec_facets /tmp/gawp-ci-vec-dna-blocks.gawp /tmp/gawp-ci-vec-dna-blocks.pdf)
if [ -z "$blok" ] || [ "$blok" -ge "$cart" ] || [ "$blok" -le "$trac" ]; then
  echo "the PDF ignores the base option: filled $cart, blocks $blok, trace $trac"
  exit 1
fi
echo "vector    blocks $blok facets — between a trace and filled rings"
python3 - <<'PYEOF' || exit 1
import re, sys, zlib
d = open('/tmp/gawp-ci-vec.pdf','rb').read()
if not d.startswith(b'%PDF-'):
    print('not a PDF'); sys.exit(1)
if re.search(rb'/Subtype\s*/Image', d):
    print('a cartoon-only PDF embedded a raster image'); sys.exit(1)
fills = 0
for s in re.findall(rb'stream\r?\n(.*?)endstream', d, re.S):
    try: s = zlib.decompress(s)
    except Exception: pass
    fills += len(re.findall(rb'\bB\b', s))
if fills < 500:
    print(f'only {fills} vector fills — the cartoon is not vector'); sys.exit(1)
PYEOF
# TASK 4.2 — a SURFACE as vector geometry. The mesh was built on the export
# path already and the triangles were thrown away after upload, so a vector
# figure of a surface fell back to raster.
stage "surface vector"
cat > /tmp/gawp-ci-surf.gawp <<'SCRIPT'
load 1crn
hide water
show the protein as surface
colour the protein in pale blue
export at 1200x900 as png
SCRIPT
./.build/release/gawp-cli run /tmp/gawp-ci-surf.gawp --export nature-single \
  --out /tmp/gawp-ci-surf.pdf > /tmp/gawp-ci-surf.log 2>&1 \
  || { echo "surface PDF export failed"; exit 1; }
grep -q "surface facets" /tmp/gawp-ci-surf.log \
  || { echo "a surface produced no vector geometry"; exit 1; }
grep -q "entirely vector" /tmp/gawp-ci-surf.log \
  || { echo "a surface figure still fell back to raster"; exit 1; }
# A SURFACE MUST CARRY THE COLOURS ITS LEGEND CLAIMS.
#
# The stage above colours the protein `in pale blue`, one colour, and so
# could never have noticed that every surface was one colour: both callers
# passed `colourFor: { _ in surfaceColour }`, and `colour by hydrophobicity`
# drew a three-entry legend over a uniformly greasy haemoglobin. A test whose
# input is uniform cannot detect a mesh that makes everything uniform.
#
# 1HHO is two chains, so `by chain` must reach the mesh as two colours, and
# Kyte-Doolittle over a real protein surface is never one category.
# THE CREDENTIALS RESOLVER, whose whole job is to fail usefully.
#
# The credentials went missing for two months because the directory holding
# them was rebuilt by a sync and nobody looked until a release needed them.
# The resolver cannot stop that happening; what it can do is say which places
# it looked and what to do about it, which is the difference between five
# minutes and an afternoon.
#
# GAWP_CREDENTIALS_ONLY pins the search to one path, so these checks do not
# change meaning the day the real credentials exist on this machine.
stage "credentials"
cred_dir=$(mktemp -d /tmp/gawp-cred.XXXXXX)
# BOTH, because a second `trap ... EXIT` REPLACES the first: setting this one
# for $cred_dir alone would silently stop the lock being released, and the
# next run would report a stale lock on every invocation.
trap 'rm -rf "$cred_dir" "$lockdir"; rm -f "$GAWP_EGRESS_LEDGER"; stay_awake_end' EXIT
: > "$cred_dir/key.p8"
printf 'APPLE_TEAM_ID=T\nASC_KEY_ID=K\nASC_ISSUER_ID=I\nASC_KEY_PATH=%s/key.p8\n' \
  "$cred_dir" > "$cred_dir/full.env"
printf 'APPLE_TEAM_ID=T\n' > "$cred_dir/partial.env"
chmod 600 "$cred_dir/full.env" "$cred_dir/partial.env"

try_cred() {   # a description, the text stderr must contain, then the path
  desc="$1"; want="$2"; path="$3"
  out=$(GAWP_CREDENTIALS_ONLY=1 GAWP_CREDENTIALS="$path" \
        ./scripts/asc-env.sh all --dry-run 2>&1) && {
    echo "cred      RAN WITHOUT WHAT IT NEEDS: $desc" >&2; exit 1; }
  case "$out" in *"$want"*) : ;;
    *) echo "cred      refused '$desc' without saying why:" >&2
       echo "$out" | head -3 >&2; exit 1 ;; esac
}
try_cred "no file anywhere"  "NO CREDENTIALS FOUND"            "$cred_dir/absent.env"
try_cred "a missing variable" "no ASC_KEY_ID"                  "$cred_dir/partial.env"
sed -i '' 's|key.p8|gone.p8|' "$cred_dir/full.env"
try_cred "a missing .p8"      "names a file that does not exist" "$cred_dir/full.env"
sed -i '' 's|gone.p8|key.p8|' "$cred_dir/full.env"
# THE POSITIVE CONTROL: complete credentials must REACH asc.py, or the three
# refusals above could all be one script that never works.
GAWP_CREDENTIALS_ONLY=1 GAWP_CREDENTIALS="$cred_dir/full.env" \
  ./scripts/asc-env.sh all --dry-run > "$cred_dir/ok.log" 2>&1 || {
    echo "cred      complete credentials did not reach asc.py:" >&2
    head -5 "$cred_dir/ok.log" >&2; exit 1; }
grep -q "NO CREDENTIALS USED, NOTHING SENT" "$cred_dir/ok.log" || {
  echo "cred      the dry run did not announce itself as a dry run" >&2; exit 1; }
echo "credentials 3 refusals, each with a reason, and a complete set gets through"

stage "surface colour"
cat > /tmp/gawp-ci-surfcol.gawp <<'SCRIPT'
load "fixtures/cif/1hho.cif"
hide water
show the protein as surface
colour the protein by chain
SCRIPT
./.build/release/gawp-cli run /tmp/gawp-ci-surfcol.gawp \
  --export nature-single --out /tmp/gawp-ci-surfcol.png \
  > /tmp/gawp-ci-surfcol.log 2>&1 \
  || { echo "the by-chain surface failed to render"; exit 1; }
chainN=$(sed -n 's/^surface .*triangles, \([0-9]*\) colours.*/\1/p' \
         /tmp/gawp-ci-surfcol.log | head -1)
[ -n "$chainN" ] || { echo "the surface line no longer reports a colour count:"
                      grep -E "^surface" /tmp/gawp-ci-surfcol.log; exit 1; }
[ "$chainN" -ge 2 ] || {
  echo "a two-chain surface drew $chainN colour(s): the mesh is not taking"
  echo "its colour from the nearest atom, so the legend is claiming a"
  echo "mapping the figure does not draw."; exit 1; }
sed -i '' 's/by chain/by hydrophobicity/' /tmp/gawp-ci-surfcol.gawp
./.build/release/gawp-cli run /tmp/gawp-ci-surfcol.gawp \
  --export nature-single --out /tmp/gawp-ci-surfcol2.png \
  > /tmp/gawp-ci-surfcol2.log 2>&1 \
  || { echo "the hydrophobicity surface failed to render"; exit 1; }
hydroN=$(sed -n 's/^surface .*triangles, \([0-9]*\) colours.*/\1/p' \
         /tmp/gawp-ci-surfcol2.log | head -1)
[ "${hydroN:-0}" -ge 2 ] || {
  echo "a hydrophobicity surface drew ${hydroN:-0} colour(s). No real protein"
  echo "surface is one Kyte-Doolittle category."; exit 1; }
# AND THE POSITIVE CONTROL IN THE OTHER DIRECTION: one colour asked for is
# one colour drawn, so this cannot pass by making every surface multicoloured.
sed -i '' 's/by hydrophobicity/in pale blue/' /tmp/gawp-ci-surfcol.gawp
./.build/release/gawp-cli run /tmp/gawp-ci-surfcol.gawp \
  --export nature-single --out /tmp/gawp-ci-surfcol3.png \
  > /tmp/gawp-ci-surfcol3.log 2>&1
oneN=$(sed -n 's/^surface .*triangles, \([0-9]*\) colours.*/\1/p' \
       /tmp/gawp-ci-surfcol3.log | head -1)
[ "${oneN:-0}" -eq 1 ] || {
  echo "'in pale blue' drew ${oneN:-0} colours; a surface asked for one"
  echo "colour must be one colour."; exit 1; }
echo "surface   by chain $chainN, by hydrophobicity $hydroN, in pale blue $oneN"

stage "the egress ledger records what it refused"
#
# **THE PRIVACY POLICY'S CLAIM AN IRB WOULD RELY ON.**
#
# gawp.mdeller.com/privacy: "Every request GAWP considers — made,
# refused, or blocked by Air-Gap Mode — is written to a ledger on your Mac...
# The ledger exists so you can prove to yourself, or to a collaborator or an
# IRB, what did and did not leave the machine."
#
# `phase123-audit.sh` 1.13 checks that air-gap BLOCKS a fetch. Nothing
# checked that the block is RECORDED, which is the separate and more
# consequential half: a kill switch that works silently proves nothing
# afterwards.
led="${TMPDIR:-/tmp}/gawp-ci-egress.$$.jsonl"
rm -f "$led"
GAWP_EGRESS_LEDGER="$led" ./.build/release/gawp-cli fetch rcsb 2RH1   --air-gap --out "${TMPDIR:-/tmp}/gawp-ci-airgap.cif" > /dev/null 2>&1 || true
if [ ! -s "$led" ]; then
  echo "error: an air-gapped fetch wrote no ledger entry" >&2
  echo "       the published policy says a blocked request is recorded." >&2
  exit 1
fi
python3 - "$led" <<'PYEOF' || exit 1
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
blocked = [r for r in rows if r.get("decision") == "blockedByAirGap"]
if not blocked:
    print("error: the ledger has no blockedByAirGap entry; decisions were "
          + str([r.get("decision") for r in rows]), file=sys.stderr)
    raise SystemExit(1)
r = blocked[0]
# The HOST matters: a ledger that records a refusal without saying where it
# would have gone cannot answer the question it exists for.
if not r.get("host"):
    print("error: the blocked entry names no host:", r, file=sys.stderr)
    raise SystemExit(1)
if r.get("egressClass") != "accession":
    print("error: the blocked entry has class", r.get("egressClass"),
          "- an accession fetch should be recorded as one", file=sys.stderr)
    raise SystemExit(1)
print(f"      blocked and recorded: {r['host']} ({r['egressClass']})")
PYEOF
first=$(head -1 "$led")
GAWP_EGRESS_LEDGER="$led" ./.build/release/gawp-cli fetch rcsb 1ABC   --air-gap --out "${TMPDIR:-/tmp}/gawp-ci-airgap2.cif" > /dev/null 2>&1 || true
# APPEND-ONLY: "Entries are added and never modified or removed."
if [ "$(head -1 "$led")" != "$first" ]; then
  echo "error: the ledger's first entry changed; it is append-only" >&2
  exit 1
fi
if [ "$(wc -l < "$led")" -lt 2 ]; then
  echo "error: a second refusal did not append to the ledger" >&2
  exit 1
fi
echo "      append-only across two refusals"
rm -f "$led"

stage "fixtures reproduce from their generators"
#
# **A DERIVED FIXTURE IS ONLY AS GOOD AS THE CLAIM THAT IT IS DERIVED.**
#
# `fixtures/pdb/1ubq.pdb` exists to be checked against the mmCIF of the same
# entry -- that is the whole reason `PDBReaderTests` can assert coordinates,
# B-factors and elements rather than my expectations of them. If the
# generator and the committed file ever drift, those tests go on passing
# while testing a file nothing produced any more.
#
# Nothing checked this. Both generators happened to reproduce their output
# exactly when I tried it by hand, which is the moment to make it a stage
# rather than a coincidence.
# `make-assembly-fixture` joined this list on 2026-11-28 with the fixture it
# writes. A generator absent here is a fixture nobody re-derives, which is how
# a committed file and the script that claims to produce it drift apart.
#
# **`make-crippen-fixtures` WAS THAT GENERATOR, and this list is the only
# place it could have been noticed from.** It writes 37 components and
# `expected.json` to `fixtures/ccd/ref`, pinning the 68-row Wildman-Crippen
# table whose own header says "a wrong row still produces a number" --
# dasatinib summing to 3.584 against a published 3.314, and "nothing
# refused". So the one fixture set that exists BECAUSE a silent wrong answer
# was possible was the one nobody re-derived. It reproduces byte-identically
# today, which is the moment to make that a stage rather than a coincidence,
# in the words three paragraphs up. Found by listing scripts/ for generators
# and comparing against this line.
#
# The loop also computed a `before=` hash of `fixtures/` and never read it:
# the check is `git diff --quiet`, which is what the working tree says, and
# the hash made the stage LOOK like it compared something it did not.
#
# **AND IT IS THE ONE GENERATOR WITH A DEPENDENCY, so it skips aloud.** The
# other three import only `pathlib`, `sys`, `math` and `re`; this one needs
# RDKit, unguarded, at module scope. Added to the loop unconditionally it
# would turn a missing optional package into a red gate on any machine but
# this one -- the inverse of the defect being fixed, and the thing ci.sh
# already refuses to do for a sleeping display.
re_derive() {
  local gen="$1"
  python3 "scripts/$gen.py" > /dev/null || { echo "$gen.py failed"; exit 1; }
  if ! git diff --quiet -- fixtures/; then
    echo "error: scripts/$gen.py no longer reproduces its committed fixture" >&2
    git diff --stat -- fixtures/ >&2
    git checkout -- fixtures/ 2>/dev/null
    exit 1
  fi
  echo "  $gen.py reproduces its fixture exactly"
}
# **THIS STAGE DELETED TWELVE LINES OF SOMEBODY'S WORK — 2026-12-30.**
#
# `re_derive` asks `git diff --quiet -- fixtures/`, which is "does the working
# tree differ from the commit", and takes any yes to mean the generator
# drifted. An edit to a fixture that was simply not committed yet — twelve
# statements appended to `fixtures/scripts/parity-switches.gawp` — is a yes
# too. The stage named `make-pdb-fixture.py` as the culprit, which was
# wrong, and then ran the `git checkout -- fixtures/` above to tidy up after
# the generator, which threw the twelve lines away. The commit that followed
# went out without them, its message and BENCHMARKS both saying they were
# there, and the second gate was green on a parity script nine sentences
# shorter than the one the record described.
#
# So: a fixture edit that is not committed is said to be THAT, before any
# generator runs, and nothing is checked out over it. After this guard a
# difference can only be one a generator made, which is the only kind the
# checkout was ever meant to discard.
if ! git diff --quiet -- fixtures/; then
  echo "error: fixtures/ has changes that are not committed:" >&2
  git diff --stat -- fixtures/ >&2
  echo "       This stage tells a generator's drift from the commit by" >&2
  echo "       \`git diff\`, and cannot tell it from an edit. Commit the" >&2
  echo "       edit (or stash it) and run the gate again. Nothing was" >&2
  echo "       changed." >&2
  exit 1
fi
for gen in make-pdb-fixture make-predicted-fixture make-assembly-fixture; do
  re_derive "$gen"
done
if python3 -c "import rdkit" 2>/dev/null; then
  re_derive make-crippen-fixtures
else
  echo "  make-crippen-fixtures.py SKIPPED — no rdkit in this python3;" \
       "its 37 components and expected.json are NOT re-derived this run" >&2
fi

# **THE SPACE-GROUP TABLE IS GENERATED FROM GEMMI AND COMMITTED.**
#
# `Sources/GAWPData/SpaceGroupTable.swift` carries the IUCr operators for
# 1184 group spellings. Tests read the Swift file and never gemmi, so R7
# holds and the build keeps no Python dependency — but the generator and the
# committed file can still drift apart after a gemmi upgrade.
#
# **AND IT SAYS SO WHEN IT CANNOT CHECK.** A stage that passes quietly when
# its tool is missing is the release-only dependency that goes untested
# between releases, so this prints COULD NOT CHECK exactly as the mouse
# interaction stage does when the screen is locked.
if python3 -c "import gemmi" 2>/dev/null; then
  python3 scripts/make-spacegroup-table.py > /dev/null \
    || { echo "make-spacegroup-table.py failed" >&2; exit 1; }
  if ! git diff --quiet -- Sources/GAWPData/SpaceGroupTable.swift; then
    echo "error: make-spacegroup-table.py no longer reproduces the committed table" >&2
    git diff --stat -- Sources/GAWPData/SpaceGroupTable.swift >&2
    git checkout -- Sources/GAWPData/SpaceGroupTable.swift 2>/dev/null
    exit 1
  fi
  gemmi_v=$(python3 -c "import gemmi; print(gemmi.__version__)")
  echo "  make-spacegroup-table.py reproduces the committed table (gemmi $gemmi_v)"
else
  echo "  spacegroup COULD NOT CHECK — gemmi is not installed, so the"
  echo "             committed table was not re-derived this run."
  echo "             pip install gemmi --break-system-packages"
fi

stage "regenerate"
cat > /tmp/gawp-ci-prov.gawp <<'SCRIPT'
load 1ubq
hide water
show the protein as cartoon in deep blue
export at 1200x900 as png
SCRIPT
# **`nature-double`, AND THE PRESET IS THE POINT OF THE STAGE NOW.**
#
# This exported at `nature-single` and `regenerate` passed `nature-single`
# as a LITERAL, so the stage agreed with the defect: a figure exported at
# any other preset regenerated at this one. Measured 2026-12-16 —
# `nature-double` is 2161x1620 and came back 1051x788, a different
# journal's column and under half the linear size, with task 4.17 claiming
# "a reviewer can regenerate from the figure". The shape now travels in
# `gawp:canvas` and this stage exports at a preset the old literal would
# get wrong.
./.build/release/gawp-cli run /tmp/gawp-ci-prov.gawp --export nature-double \
  --out /tmp/gawp-ci-prov.png > /tmp/gawp-ci-prov.log 2>&1 \
  || { echo "export failed"; exit 1; }
./.build/release/gawp-cli regenerate /tmp/gawp-ci-prov.png \
  /tmp/gawp-ci-regen.png > /tmp/gawp-ci-regen.log 2>&1 \
  || { echo "regeneration from the figure failed"; exit 1; }
# THE SHAPE, FROM THE FILES' OWN HEADERS, before the pixels are compared.
# `png-exact.py` would fail on a size change too — as a payload-length
# mismatch, which names the symptom and not the cause.
prov_size=$(python3 -I scripts/png-size.py /tmp/gawp-ci-prov.png) || exit 1
regen_size=$(python3 -I scripts/png-size.py /tmp/gawp-ci-regen.png) || exit 1
echo "figures   regenerated at $regen_size, original $prov_size"
[ "$prov_size" = "$regen_size" ] || {
  echo "a figure regenerated from its own provenance came back a different \
shape: $regen_size, where the original is $prov_size. The canvas in \
gawp:canvas is not reaching the regeneration."
  exit 1; }
# AND THE CONTROL FOR IT: the two presets must actually differ, or the
# equality above is satisfied by every preset being the same size and the
# stage measures nothing.
./.build/release/gawp-cli run /tmp/gawp-ci-prov.gawp --export nature-single \
  --out /tmp/gawp-ci-prov-single.png > /tmp/gawp-ci-prov-single.log 2>&1 \
  || { echo "the regenerate shape control failed to export"; exit 1; }
single_size=$(python3 -I scripts/png-size.py /tmp/gawp-ci-prov-single.png) \
  || exit 1
[ "$single_size" != "$prov_size" ] || {
  echo "nature-single and nature-double both export $prov_size, so the \
shape check above cannot fail"
  exit 1; }
echo "figures   control: the same script at nature-single is $single_size"
# And the regeneration must not have silently become that one.
[ "$regen_size" != "$single_size" ] || {
  echo "the regeneration came back at nature-single's shape, which is the \
literal this stage was written to catch"
  exit 1; }
# **THE SAME FIGURE, NOT THE SAME BYTES.** This compared the two pixel
# payloads with `!=` until 2026-12-15, when it failed the 1.81 release gate
# and the cause was measured rather than guessed: eight exports of one
# unchanged script, from one unchanged binary, gave seven identical payloads
# and one differing by 2 bytes of 3,313,540, each by 1. A Metal renderer
# rounds a pixel or two one value apart between runs, so a byte-exact check
# here fails about one run in two for a reason the stage is not about. It had
# been passing by luck.
#
# `png-exact.py` bounds both axes instead — at most 64 bytes may differ and
# none by more than 2 — and the control two lines below proves it still
# refuses a figure that is actually different. The separation is four orders
# of magnitude: the same figure moves 2 bytes by 1, a recoloured one moves
# 175,500 by 255.
python3 -I scripts/png-exact.py /tmp/gawp-ci-prov.png /tmp/gawp-ci-regen.png \
  || { echo "a figure regenerated from its own provenance differs from the \
original"; exit 1; }
# THE CONTROL, because a comparison that cannot fail measures nothing. The
# same structure and the same style in a different colour is the smallest
# change a reader would call a different figure.
sed 's/in deep blue/in firebrick/' /tmp/gawp-ci-prov.gawp \
  > /tmp/gawp-ci-prov-other.gawp
grep -q firebrick /tmp/gawp-ci-prov-other.gawp \
  || { echo "the regenerate control did not recolour its script"; exit 1; }
./.build/release/gawp-cli run /tmp/gawp-ci-prov-other.gawp \
  --export nature-single --out /tmp/gawp-ci-prov-other.png \
  > /tmp/gawp-ci-prov-other.log 2>&1 \
  || { echo "the regenerate control failed to export"; exit 1; }
if python3 -I scripts/png-exact.py /tmp/gawp-ci-prov.png \
     /tmp/gawp-ci-prov-other.png > /dev/null 2>&1; then
  echo "the regenerate check passed two DIFFERENT figures; its bound is wrong"
  exit 1
fi
# FRAMING: THE FIGURE MUST NOT CUT OFF ITS OWN SUBJECT.
#
# Framing fitted a bounding SPHERE to the view's HEIGHT, so an oriented
# molecule — broadside by construction — sat at about half the frame width
# with wide empty margins. Fitting the screen extents instead gains that
# width, and immediately introduced the opposite fault: framed on atom
# CENTRES, 1ATP as spheres came out with atoms sliced off the left and bottom
# edges, and a surface reaches a further 1.4 A probe radius past the atoms
# under it.
#
# Both faults are visible and neither is subtle, so both are checked: nothing
# may touch the border, and the subject must SPAN enough of the frame that a
# margin has not quietly crept back.
# **WHAT THIS CHECKS, AND WHAT IT USED TO.**
#
# It used to require the figure's ink to cover a fraction of the frame:
# 45% for spheres and surface, 10% for cartoon. That is not a framing
# measurement. It is a measurement of how SOLID the style is — 1UBQ's
# sphere silhouette covers 37% of its own tight frame and no camera move
# can raise that, because the molecule is an irregular blob and the rest of
# the box is background between its lobes. Measured 2026-12-14: cartoon
# 10%, spheres 37%, surface 33%, against floors of 10%, 45%, 45%. Two of
# the three could never pass, and the third passed by rounding.
#
# Nobody noticed because this stage is the last one but two: every gate run
# that failed earlier — at the site check, say — stopped before reaching
# it. A check nobody reaches is a check nobody has.
#
# What framing actually controls is how much of the FRAME the figure
# SPANS, which is style-independent. Measured the same day: cartoon 70%,
# spheres 83%, surface 77% on the wider axis, against 28% for the same
# figure zoomed to 200 Å and 11% at 500 Å. The floor is 55%, between the
# two with about a factor of two either side.
#
# The span ignores the bottom 15% of the frame, where the scale bar lives.
# Without that it measures the scale bar: the 500 Å figure, a dot in a sea
# of white, still "spanned" 51% of the frame because the bar does.
stage "framing"

cat > /tmp/gawp-ci-frame.py <<'PYEOF'
import sys, zlib, struct

style = sys.argv[1]
d = open(f"/tmp/gawp-ci-frame-{style}.png", "rb").read()
i, idat, hdr = 8, b"", None
while i < len(d):
    ln = struct.unpack(">I", d[i:i + 4])[0]
    typ = d[i + 4:i + 8]
    if typ == b"IHDR":
        hdr = struct.unpack(">IIBBBBB", d[i + 8:i + 21])
    elif typ == b"IDAT":
        idat += d[i + 8:i + 8 + ln]
    i += 12 + ln
w, h, depth, colour = hdr[0], hdr[1], hdr[2], hdr[3]
if depth != 8 or colour not in (2, 6):
    print(f"{style}: unexpected PNG format {depth}/{colour}"); sys.exit(1)
ch = 3 if colour == 2 else 4
raw = zlib.decompress(idat)
stride = w * ch
rows, prev = [], bytearray(stride)
pos = 0
for _ in range(h):
    f = raw[pos]; pos += 1
    line = bytearray(raw[pos:pos + stride]); pos += stride
    for x in range(stride):
        a = line[x - ch] if x >= ch else 0
        b = prev[x]
        c = prev[x - ch] if x >= ch else 0
        if f == 1: line[x] = (line[x] + a) & 0xFF
        elif f == 2: line[x] = (line[x] + b) & 0xFF
        elif f == 3: line[x] = (line[x] + (a + b) // 2) & 0xFF
        elif f == 4:
            pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
            pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
            line[x] = (line[x] + pr) & 0xFF
    rows.append(line); prev = line

def ink(x, y):
    o = x * ch
    px = rows[y][o:o + 3]
    # The figure ground is white; anything appreciably darker is subject.
    return min(px) < 240

# The legend sits in the lower-left corner on a colour-by figure; these
# scripts name an explicit colour so there is none, and every edge is free.
touching = 0
for x in range(w):
    if ink(x, 0) or ink(x, h - 1): touching += 1
for y in range(h):
    if ink(0, y) or ink(w - 1, y): touching += 1
if touching:
    print(f"{style}: the figure is clipped — {touching} border pixels carry ink")
    sys.exit(1)

# The scale bar sits in the bottom strip and spans a good part of the
# width whatever the camera does, so it is excluded: with it in, a figure
# zoomed to 500 Angstroms -- one dot of ink -- still measured 51%.
top = int(h * 0.85)
xs = [x for x in range(0, w, 2) for y in range(0, top, 2) if ink(x, y)]
ys = [y for y in range(0, top, 2) for x in range(0, w, 2) if ink(x, y)]
if not xs:
    print(f"{style}: no ink at all above the scale bar")
    sys.exit(1)
wide, tall = (max(xs) - min(xs)) / w, (max(ys) - min(ys)) / h
span = max(wide, tall)
# The WIDER axis: an export's aspect is fixed and a molecule's is not, so a
# tightly framed figure fills one axis and leaves margin on the other.
FLOOR = 0.55
if span < FLOOR:
    print(f"{style}: spans only {wide:.0%} x {tall:.0%} of the frame, "
          f"floor {FLOOR:.0%} on the wider axis -- the camera is too far out")
    sys.exit(1)
print(f"framing   {style} spans {wide:.0%} x {tall:.0%}, "
      f"nothing touches the border")
PYEOF

frame_render() {   # style, extra statement, output
  cat > /tmp/gawp-ci-frame.gawp <<SCRIPT
load "fixtures/cif/1ubq.cif"
hide water
show the protein as $1
colour the protein in blue
$2
SCRIPT
  ./.build/release/gawp-cli run /tmp/gawp-ci-frame.gawp \
    --export nature-single-column --out "$3" > /dev/null 2>&1 \
    || { echo "framing render failed for $1"; exit 1; }
}

for style in cartoon spheres surface; do
  frame_render "$style" "" "/tmp/gawp-ci-frame-$style.png"
  python3 -I /tmp/gawp-ci-frame.py "$style" "/tmp/gawp-ci-frame-$style.png" \
    || exit 1
done

# **THE POSITIVE CONTROL.** The same figure, pushed to a 200 Å view, which
# is four times what 1UBQ needs. If the check passes THAT, it is measuring
# nothing — which is exactly the state the coverage floor was in.
frame_render spheres "zoom the view to 200 angstroms" /tmp/gawp-ci-frame-wide.png
if python3 -I /tmp/gawp-ci-frame.py wide /tmp/gawp-ci-frame-wide.png \
     > /dev/null 2>&1; then
  echo "framing   a figure zoomed to 200 Å PASSED — this check cannot fail"
  exit 1
fi
echo "framing   rejects the same figure zoomed to 200 Å"


stage "sweep"
for f in fixtures/cif/*.cif; do
  ./.build/release/gawp-cli render "$f" /tmp/gawp-ci-sweep.png \
    "show the protein as cartoon in deep blue" > /tmp/gawp-ci-sweep.log 2>&1 \
    || { echo "sweep failed on $f"; exit 1; }
done
stage "density"
./.build/release/gawp-cli density fixtures/cif/1ubq.cif /tmp/gawp-ci-map.png \
  --sigma 1.5
test -s /tmp/gawp-ci-map.png || { echo "no density figure"; exit 1; }
# EVERY PHASE 4 ACCEPTANCE, EXERCISED. Asserts against the OUTPUT of a command,
# never against the existence of a symbol — because the status that claimed
# "Phase 4 complete" was written from types, and nine of those tasks had no
# path from the language to them.
# BOTH AUDITS AT ONCE. They share nothing: each writes to its own $TMPDIR
# directory and its own log, and both only read the committed fixtures. Run
# sequentially they cost the sum of their times; run together they cost the
# longer of the two.
#
# Both still have to pass, and a failure in EITHER still prints its own ✘
# lines and fails the build — the `wait` collects both exit codes rather than
# stopping at the first.
# CI SAMPLES IN FULL. The audit defaults to 50 constrained-decoding samples
# so the local loop is quick; a release gate should not be the quick version
# of itself, so CI asks for the original 200.
export GAWP_CONSTRAIN_N=200

# ── THE TWO BINARIES, ON ONE SCRIPT ───────────────────────────────────────
#
# **THE MOST PRODUCTIVE INSTRUMENT IN THIS PROJECT, FINALLY AUTOMATED.**
# Running one script through both binaries and reading the outputs side by
# side found `with shadows` drawing nothing, the lasso drawing nothing,
# `align` never applying its transform, `compute` answered with "Not
# understood", a failed `measure` vanishing, and `load "x.cif" as the mutant`
# loading nothing. Six of those six are "the app dropped a statement the CLI
# acted on", and every one was found by a person noticing.
#
# Both binaries now emit `ScriptReport` lines from their OWN real pipelines --
# the app through `submit(_:)`, the CLI from inside `executeScript`'s loop --
# and this fails the build when they disagree about whether a statement was
# applied, or about how many atoms it touched.
stage "parity"
# ONE STRUCTURE, THEN TWO. The single-structure script compares every number
# the report carries; the two-structure ones compare what both binaries agree
# on by construction -- the atoms in the figure and the ribbon drawn -- for
# the reason given in `ScriptReport.divergences`.
#
# **EVERY CORPUS IN THE DIRECTORY, FOUND RATHER THAN LISTED.**
#
# This named three files while `fixtures/scripts/` held five.
# `parity-wide.gawp` -- the sweep of every statement the specs use, written
# precisely because the narrow corpus only holds what has already diverged --
# and `parity-pdb.gawp` were never run by anything. The wide one had FOUR
# real divergences waiting in it, and the PDB one could not run at all.
#
# A list in a different file from the files it lists is a list that goes
# stale silently. The loop cannot.
for corpus in fixtures/scripts/parity*.gawp; do
  echo "  corpus  $(basename "$corpus")"
  ./scripts/parity.sh "$corpus"
done

stage "phase 1-3 and phase 4, together"
./scripts/phase123-audit.sh > /tmp/gawp-ci-audit123.log 2>&1 &
pid123=$!
./scripts/phase4-audit.sh > /tmp/gawp-ci-audit.log 2>&1 &
pid4=$!
# **AND THE COVERAGE HARNESS, A THIRD** (2027-01-01). It reads the release
# tool and the fixtures and writes to its own temporary directory, as the
# two audits do, and none of the three holds a timing budget. It is
# collected HERE, with them, and not at its own stage below: every `exit`
# between this line and that stage would otherwise leave it running
# behind a gate that had already reported.
cov=/tmp/gawp-ci-coverage.log
rm -f /tmp/gawp-ci-coverage.rc
( ./scripts/language-coverage.sh > "$cov" 2>&1
  echo $? > /tmp/gawp-ci-coverage.rc ) &
covpid=$!
# **THE DIAGNOSTIC BELOW WAS UNREACHABLE.**
#
# `set -euo pipefail` is on, so `wait $pid4` returning non-zero exited the
# script at that line: `rc4=$?` never ran and neither did the `if` blocks that
# name which criterion broke. A failing acceptance run therefore printed the
# stage header and NOTHING ELSE, and the only signal was that the run ended at
# 44 stages instead of 45.
#
# I read that silence as SwiftPM lock contention twice in one afternoon before
# running the audits by hand. A guard whose explanation cannot execute is the
# same defect as a guard that cannot fail, pointed the other way.
rc123=0; wait $pid123 || rc123=$?
rc4=0;   wait $pid4   || rc4=$?
wait $covpid || true

if [ "$rc123" -ne 0 ]; then
  echo "a Phase 1-3 acceptance criterion no longer holds:"
  grep "✘" /tmp/gawp-ci-audit123.log
fi
if [ "$rc4" -ne 0 ]; then
  echo "a Phase 4 acceptance criterion no longer holds:"
  grep "✘" /tmp/gawp-ci-audit.log
fi
tail -2 /tmp/gawp-ci-audit123.log
tail -2 /tmp/gawp-ci-audit.log

# THE CITED CHECK COUNTS ARE CHECKED TOO.
#
# BUILD.md's Phase 4 status read "20 checks, 0 failures" while the script had
# grown to 82, in a sentence that went on to say the status "cannot drift from
# the code the way the last one did." It drifted by 62. `ci.sh` ran the script
# every build and verified it PASSED; nothing compared the number in the prose
# against the number the script reported.
#
# "CI runs it" guards the script, not the prose about the script.
a123=$(grep -oE "[0-9]+ passed, [0-9]+ failed" /tmp/gawp-ci-audit123.log \
       | tail -1 | awk '{print $1}')
a4=$(grep -oE "[0-9]+ passed, [0-9]+ failed" /tmp/gawp-ci-audit.log \
     | tail -1 | awk '{print $1}')

# **`|| true`, BECAUSE A MISSING CITATION KILLED THE SCRIPT SILENTLY.**
#
# `set -euo pipefail` is on, so a `grep` that finds nothing fails, the
# assignment fails, and the run ends right here — printing nothing at all.
# The `if` below was written to tolerate an absent citation (`[ -n "$rmP4" ]`)
# and could never run, because the assignment above it had already exited.
#
# Measured on 2026-11-27: the README was rewritten for the public repository
# and no longer carried the phrase, so `ci.sh` exited 1 after both acceptance
# suites reported `0 failed`, with no error line anywhere. That is the same
# defect as the unreachable diagnostic twenty lines above, in the same stage,
# found the same way: by reading the silence instead of believing it.
# **THE WORDING MOVED AND THIS CHECK WENT QUIET.** It matched "N Phase 4 and
# M Phase 1-3", which left the README on 2026-11-28: the phase numbering is
# how the build was organised and means nothing to a reader. The grep then
# found nothing, printed "nothing to compare", and the stage reported
# `README /` — a check that had stopped checking and said so only in a line
# nobody reads as a failure.
#
# Matched on what the README says now, which names the two audits by what
# they cover rather than by a build phase.
rmP13=$(grep -oE "[0-9]+ on the language" README.md \
        | grep -oE "[0-9]+" || true)
rmP4=$(grep -oE "[0-9]+ on the figures" README.md \
       | grep -oE "[0-9]+" || true)
# **AND "NOTHING TO COMPARE" IS A FAILURE, not a line on stderr.** The
# comment above describes a version of this check that printed exactly that
# and passed; the fix then was to the PATTERN, which left the shape intact.
if [ -z "$rmP4" ] || [ -z "$rmP13" ]; then
  echo "error: README cites no acceptance-check counts; the audits ran $a4 and $a123" >&2
  echo "       this stage exists to compare them, and it has nothing to" >&2
  echo "       compare against." >&2
  exit 1
fi
if { [ "$rmP4" -ne "$a4" ] || [ "$rmP13" -ne "$a123" ]; }; then
  echo "error: README cites $rmP4 Phase 4 and $rmP13 Phase 1-3 checks;" >&2
  echo "       the audits reported $a4 and $a123" >&2
  exit 1
fi

# ---- the README's gesture table and verb count, against the shipping app.
G=$(./.build/release/gawp-cli grammar)
nav_actual=$(printf '%s' "$G" | python3 -I -c '
import json, sys
for r in json.load(sys.stdin)["bindings"]:
    print(r["action"] + "\t" + r["gestures"])')
nav_readme=$(sed -n "/^| \*\*Turn the figure\*\*/,/^$/p" README.md \
  | sed -n "s/^| \*\*\(.*\)\*\* | \(.*\) |$/\1\t\2/p")
if [ -z "$nav_readme" ]; then
  echo "error: README has no gesture table; the app ships these:" >&2
  printf '%s\n' "$nav_actual" >&2
  echo "       this stage exists to compare them, and it has nothing to" >&2
  echo "       compare against." >&2
  exit 1
fi
if [ "$nav_readme" != "$nav_actual" ]; then
  echo "error: README's gesture table is not what the app ships." >&2
  echo "       README:" >&2; printf '%s\n' "$nav_readme" | sed "s/^/         /" >&2
  echo "       app:" >&2;    printf '%s\n' "$nav_actual" | sed "s/^/         /" >&2
  echo "       Edit NavigationBindings.swift, then this table." >&2
  exit 1
fi
nav_n=$(printf '%s\n' "$nav_actual" | wc -l | tr -d " ")
# **AND THE VERB COUNT, in every place the README cites it.** It said 26 in
# six places after the 27th verb shipped, and the gate was green.
vb=$(printf '%s' "$G" | python3 -I -c '
import json, sys
print(len(json.load(sys.stdin)["verbs"]))')
rm_vb=$(grep -oE "\b[0-9]+ verbs\b" README.md | grep -oE "[0-9]+" | sort -u)
if [ -z "$rm_vb" ]; then
  echo "error: README cites no verb count; the grammar ships $vb" >&2
  exit 1
fi
if [ "$(printf '%s' "$rm_vb" | wc -l | tr -d ' ')" -ne 0 ] \
   || [ "$rm_vb" -ne "$vb" ]; then
  echo "error: README cites verb counts [$(printf '%s' "$rm_vb" | tr '\n' ' ')];" >&2
  echo "       the grammar ships $vb, and every mention must agree." >&2
  exit 1
fi
# **AND THE LENSES, for the reason the gesture table is here.** The
# accessibility section names a statement per colour-vision lens. The lenses
# are `ColourVision.allCases`; a README that lists one the app does not have
# is a promise to a reader who needs it most, and "nothing to compare" is a
# failure rather than a pass.
vis_actual=$(printf '%s' "$G" | python3 -I -c '
import json, sys
for r in json.load(sys.stdin)["vision"]:
    print(r["statement"])' | sort)
vis_readme=$(grep -oE "use [a-z]+ vision" README.md | sort -u)
if [ -z "$vis_readme" ]; then
  echo "error: README names no colour-vision statement; the app ships:" >&2
  printf '%s\n' "$vis_actual" | sed "s/^/         /" >&2
  exit 1
fi
if [ "$vis_readme" != "$vis_actual" ]; then
  echo "error: README's colour-vision statements are not what the app ships." >&2
  echo "       README:" >&2; printf '%s\n' "$vis_readme" | sed "s/^/         /" >&2
  echo "       app:" >&2;    printf '%s\n' "$vis_actual" | sed "s/^/         /" >&2
  exit 1
fi
vis_n=$(printf '%s\n' "$vis_actual" | wc -l | tr -d " ")
echo "      README agrees with the app: $vb verbs, $nav_n live gestures, $vis_n lenses"

bd=$(grep -oE "\*\*[0-9]+ checks, 0 failures\*\*" BUILD.md \
     | grep -oE "[0-9]+" | head -1 || true)
if [ -z "$bd" ]; then
  echo "error: BUILD.md states no Phase 4 check count; the script ran $a4" >&2
  echo "       a status that says nothing cannot be contradicted." >&2
  exit 1
fi
if [ "$bd" -ne "$a4" ]; then
  echo "error: BUILD.md's Phase 4 status cites $bd checks; the script ran $a4" >&2
  echo "       a status is a claim like any other." >&2
  exit 1
fi
echo "      cited counts agree: README $rmP4/$rmP13, BUILD $bd, actual $a4/$a123"
[ "$rc123" -eq 0 ] && [ "$rc4" -eq 0 ] || exit 1

# THE README'S COVERAGE NUMBERS ARE MEASURED HERE, NOT REMEMBERED.
#
# The README has always said "the measurement is re-run on every change, so
# the number above is produced by `scripts/language-coverage.sh` rather than
# remembered." **The word "coverage" did not appear anywhere in this file.**
# The harness was committed on 2026-11-27 precisely so the number would stop
# living in a scratchpad, and then the number moved into a paragraph instead,
# which is the same place with better formatting.
#
# Written by ef5b70c on 2026-11-29 — "what the harness measured today" — and
# not re-read until 2026-12-11, twelve days of parser and selector work
# later. Re-running it then gave 82.7 / 0.9 / 16.4 against the published
# 81.4 / 1.2 / 17.3: the app had got BETTER than its own README, which is the
# benign direction and still means nobody knew.
#
# This is the third paragraph found the same afternoon whose trigger had
# expired — §4b's store description, the v1.1 gap list, and the one public
# quantitative claim GAWP makes about how well it understands people. The
# other two were corrected. This one is enforced, because it is the only one
# of the three with a harness already sitting next to it.
#
# **NO `|| true` HERE, AND THAT IS DELIBERATE.** Twenty lines below, the
# acceptance-count check tolerates an absent citation and warns — and the
# comment above it records that exact tolerance going quiet TWICE when the
# README's wording moved. A check that degrades to a warning when it cannot
# find what it checks is a check that deletes itself the first time someone
# edits a heading. If a claim this stage asserts is gone, the build fails and
# says which one.
stage "language coverage"
# Run beside the audits above; what it left is read here.
if [ "$(cat /tmp/gawp-ci-coverage.rc 2>/dev/null)" != "0" ]; then
  echo "error: scripts/language-coverage.sh failed" >&2
  tail -20 "$cov" >&2
  exit 1
fi
python3 -I - "$cov" README.md <<'COVPY' || exit 1
import re, sys

log = open(sys.argv[1]).read()
readme = open(sys.argv[2]).read()


def one(pattern, text, what, where):
    m = re.search(pattern, text, re.M)
    if not m:
        print(f"error: {where} has no {what}. The README claims this stage",
              file=sys.stderr)
        print("       re-measures it; a claim that cannot be found cannot be",
              file=sys.stderr)
        print("       checked, so this is a failure and not a warning.",
              file=sys.stderr)
        sys.exit(1)
    return m.group(1)


# What the harness just measured. Percentages are taken as the harness
# PRINTED them, so this file never rounds a second time.
corpus = one(r"^corpus\s+\S+\s+—\s+(\d+) sentences", log, "corpus size",
             "the harness output")
understood = one(r"^understood\s+\d+\s+([\d.]+)%", log, "understood row",
                 "the harness output")
dead = one(r"^dead\s+(\d+)\s+[\d.]+%", log, "dead count",
           "the harness output")
dead_pct = one(r"^dead\s+\d+\s+([\d.]+)%", log, "dead percentage",
               "the harness output")
silent = one(r"^\s+of those\s+(\d+)\s+silently", log, "silent count",
             "the harness output")
refused = one(r"^refused\s+\d+\s+([\d.]+)%", log, "refused row",
              "the harness output")
# **ONE CHECK PER VERB, 2026-12-29.** Until this date the understood band
# had a part counted "on the parser's word alone" and a part the README
# called "the figure changed" — measured by rendering twice and asking
# whether the report had gained a line. Seven of the lines it gained said
# NOT MEASURED or not applied, so a refusal to act was being scored as an
# act. `scripts/verb_checks.py` asks each verb its own question instead,
# and a sentence GAWP parsed and then declined is in the DEAD band now.
#
# So the three rows this block used to hold to the measurement — unchecked,
# did-something, did-nothing — no longer exist, and these four replace
# them. `resolved` is still derived rather than printed: it is whatever of
# the understood band the verb checks did not have to answer for.
understood_n = one(r"^understood\s+(\d+)\s", log, "understood count",
                   "the coverage log")
did = one(r"^\s+(\d+)\s+understood on the verb's own check", log,
          "verb-check count", "the coverage log")
not_checkable = one(r"^\s+(\d+)\s+understood on the parser's word", log,
                    "not-checkable count", "the coverage log")
resolved = str(int(understood_n) - int(did) - int(not_checkable))
said_so = str(int(dead) - int(silent))

# What the README publishes. `\*{0,2}` so re-bolding a cell does not silence
# the check — the lesson of the acceptance-count grep, which matched the
# wording rather than the number and went quiet twice.
claims = [
    ("corpus size", one(r"Against a (\d+)-sentence corpus", readme,
                        "corpus size", "the README"), corpus),
    ("understood", one(r"\|\s*\*{0,2}understood\*{0,2}\s*\|\s*\*{0,2}([\d.]+)%",
                       readme, "understood row", "the README"), understood),
    ("refused", one(r"\|\s*\*{0,2}refused\*{0,2}\s*\|\s*\*{0,2}([\d.]+)%",
                    readme, "refused row", "the README"), refused),
    ("dead", one(r"\|\s*\*{0,2}dead\*{0,2}\s*\|\s*\*{0,2}([\d.]+)%",
                 readme, "dead row", "the README"), dead_pct),
    ("the resolved half of the understood band",
     one(r"a selection resolved \|\s*(\d+)\s*\|", readme,
         "resolved row", "the README"), resolved),
    ("the sentences understood on the verb's own check",
     one(r"the verb's own check \|\s*(\d+)\s*\|", readme,
         "verb-check row", "the README"), did),
    ("the sentences this harness cannot check",
     one(r"not checkable here \|\s*(\d+)\s*\|", readme,
         "not-checkable row", "the README"), not_checkable),
    ("the dead sentences GAWP said it would not do",
     one(r"GAWP said so \|\s*(\d+)\s*\|", readme,
         "said-so row", "the README"), said_so),
    ("silently wrong",
     one(r"\|\s*\*{0,2}silently wrong\*{0,2}\s*\|\s*\*{0,2}(\d+)",
         readme, "silently-wrong row", "the README"), silent),
    # **AND THE PROSE FIGURE, which went stale for weeks under this very
    # check.** The README's three-stage description says "N% of a
    # 323-sentence corpus takes this path" — the SAME measurement as the
    # understood row, rounded. They were written together at 81.1% and
    # 81%, and the row was kept current by the lines above while the prose
    # was never compared to anything: by 2026-12-18 the row read 84.2% and
    # the sentence four screens above it still read 81%. One measurement
    # with two citations and one of them checked is the shape this whole
    # block exists to prevent, and it had the hole inside itself.
    #
    # Rounded to a whole number, because the prose is prose. `round()` and
    # not `int()`: 84.2 is 84 either way, but 83.6 is 84 and not 83.
    ("the understood figure in the three-stage description",
     one(r"(\d+)% of a \d+-sentence corpus takes this path", readme,
         "the three-stage prose figure", "the README"),
     str(round(float(understood)))),
]

# **AND A ROW FOR EACH ORIGIN** — 2026-12-30, when the two corpora became
# one file. A single headline over sentences GAWP was tuned on and sentences
# it was not would hide which of them moved, so the README prints a row per
# origin and each is held to the run, in all four of its figures.
for origin in ("F323", "EN", "PML", "CXC"):
    measured = re.search(
        r"^stratum\s+%s\s+(\d+)\s+\d+\s+([\d.]+)%%\s+(\d+)\s+(\d+)\s*$"
        % origin, log, re.M)
    if not measured:
        print(f"error: the harness printed no row for origin {origin}",
              file=sys.stderr)
        sys.exit(1)
    written = re.search(
        r"^\|\s*`%s`[^|]*\|\s*(\d+)\s*\|\s*\*{0,2}([\d.]+)%%\*{0,2}\s*"
        r"\|\s*(\d+)\s*\|\s*(\d+)\s*\|" % origin, readme, re.M)
    if not written:
        print(f"error: the README has no row for origin {origin}. A claim "
              "that cannot be found cannot be checked.", file=sys.stderr)
        sys.exit(1)
    for what, g, e in zip(("sentences", "understood %", "dead", "refused"),
                          written.groups(), measured.groups()):
        claims.append((f"{origin} row, {what}", g, e))

bad = [(w, g, e) for w, g, e in claims if g != e]
# **THE SENTENCE THAT IS ONLY TRUE AT ZERO.** The README says nothing in
# the dead band is silent. The row above is held to the count; the prose
# beside it is held to its own meaning, so it cannot survive the day one
# sentence starts reporting success for nothing.
if "Nothing in the dead band is silent" in readme and silent != "0":
    bad.append(("claim that nothing in the dead band is silent",
                "nothing is", f"{silent} are"))
for what, got, expected in bad:
    print(f"error: README's {what} says {got}; the harness just "
          f"measured {expected}", file=sys.stderr)
if bad:
    print("       scripts/language-coverage.sh is the authority and it ran "
          "just now.", file=sys.stderr)
    print("       Fix the README, not this check — and do not fix it by "
          "deleting the claim.", file=sys.stderr)
    sys.exit(1)

print(f"      coverage agrees with the README: understood {understood}%, "
      f"dead {dead_pct}% ({dead}), silent {silent}, "
      f"refused {refused}%, of {corpus}")
COVPY

stage "done "
# The previous stage's cost is only written when the next one starts, so a
# final call is what closes the last of them.
stage "timings"
sort -t'|' -k1 -rn "$_stage_file" | head -12 | while IFS='|' read -r secs name; do
  printf '          %5ss  %s\n' "$secs" "$name"
done
awk -F'|' '{s+=$1} END {printf "          %5ds  ALL STAGES\n", s}' "$_stage_file"
rm -f "$_stage_file"
