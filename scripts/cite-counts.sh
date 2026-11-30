#!/usr/bin/env bash
# Write the test count into the documents that cite it.
#
# **WHY THIS EXISTS.** `RELEASE_REVIEW.md` §1 quotes the number of tests, and
# `ci.sh` refuses a release when the quote and the run disagree — rightly, as
# that table is the first thing a release signer reads. But the number is
# retyped by hand, and on 2026-11-26 it stalled the gate FOUR TIMES in one
# day: every commit that adds a test invalidates it, and the gate only says
# so after twenty minutes of everything else passing.
#
# The check stays exactly as it is. This is the thing you run before it, so
# the retyping is done by something that cannot mistype.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

# **THE PIPELINE CANNOT BE ALLOWED TO KILL THE SCRIPT.**
#
# This was one pipeline — run, grep, awk — under `set -euo pipefail`. When the
# suite fails to build there is no "tests passed across" line, `grep` exits 1,
# and the whole script dies RIGHT THERE: the refusals below, added this
# morning to stop a bad count being published, could never run at all. The
# only visible symptom was `exit=1` and not one word of explanation.
#
# Same rock as `grep -c` returning 0 and `png-diff.py` exiting non-zero: a
# command whose non-zero exit is an ANSWER, inside a pipeline whose non-zero
# exit is a FAILURE.
run_output=$(./scripts/test-fast.sh 2>&1) || true
total=$(printf '%s\n' "$run_output" \
        | grep -oE '[0-9]+ tests passed across' \
        | awk '{s+=$1} END {print s}' || true)
if [ -z "$total" ] || [ "$total" -lt 1 ]; then
  echo "cite      the suite reported no count; not touching anything." >&2
  echo "          The last lines of the run were:" >&2
  printf '%s\n' "$run_output" | tail -5 | sed 's/^/          /' >&2
  exit 1
fi
# **AND IT REFUSES AN IMPLAUSIBLE COUNT, which `< 1` is not.**
#
# On 2026-11-28 this ran while the gate was running its own suite, parsed a
# PARTIAL log, and wrote `**55 tests green**` into the README — four figures
# down to two. `HelpAndErrorTests.readmeCountIsPlausible` caught it on the
# next gate, which is the right safety net and the wrong place for the only
# check: the script had already published the wrong number into the document
# a reader sees first.
#
# Two refusals. A count below a thousand cannot be this suite; and a count
# that has DROPPED by more than 5% means tests disappeared, which does not
# happen without somebody deleting them on purpose — in which case they can
# run this again with GAWP_CITE_FORCE=1 and say so in the commit.
# **AND ONLY THE FIRST NUMBER, because the pattern contains two.**
#
# `0 failures` is part of the match, so `grep -oE '[0-9,]+'` returned TWO
# lines — the count and that zero — and `current` was "2324\n0". Every use
# of it below then broke: `$(( current * 95 / 100 ))` printed
# `syntax error in expression (error token is "0")` and the 5% drop guard it
# computes never ran once. A release script that says "tests do not vanish on
# their own" while being unable to notice that they have.
#
# The `head -1` above picks the first LINE of the first grep; this one picks
# the first NUMBER out of it, which is the one meant all along.
current=$(grep -oE '\*\*[0-9,]+ tests, 0 failures' RELEASE_REVIEW.md 2>/dev/null \
          | head -1 | grep -oE '[0-9,]+' | head -1 | tr -d ',')
if [ "$total" -lt 1000 ] && [ "${GAWP_CITE_FORCE:-0}" != "1" ]; then
  echo "cite      REFUSED: the suite reported $total tests, which cannot be" >&2
  echo "          this suite. Nothing was written. A partial or concurrent" >&2
  echo "          test run is the usual cause — run it alone." >&2
  exit 1
fi
if [ -n "$current" ] && [ "${GAWP_CITE_FORCE:-0}" != "1" ]; then
  floor=$(( current * 95 / 100 ))
  if [ "$total" -lt "$floor" ]; then
    echo "cite      REFUSED: $total tests against $current in the documents," >&2
    echo "          a drop of more than 5%. Tests do not vanish on their own." >&2
    echo "          GAWP_CITE_FORCE=1 if they were deleted on purpose." >&2
    exit 1
  fi
fi
# The same spelling the document uses: a thousands separator.
pretty=$(printf "%'d" "$total" | tr -d ' ')
before=$(grep -oE '\*\*[0-9,]+ tests, 0 failures' RELEASE_REVIEW.md | head -1)
/usr/bin/sed -i '' -E \
  "s/\*\*[0-9,]+ tests, 0 failures/**${pretty} tests, 0 failures/" \
  RELEASE_REVIEW.md
after=$(grep -oE '\*\*[0-9,]+ tests, 0 failures' RELEASE_REVIEW.md | head -1)
if [ "$before" = "$after" ]; then
  echo "cite      RELEASE_REVIEW already says ${pretty} tests"
else
  echo "cite      RELEASE_REVIEW ${before#\*\*} -> ${pretty} tests"
fi

# **AND THE README, which says it twice.**
#
# The README went public on 2026-11-27 carrying the count in prose and in a
# shields.io badge, and `HelpAndErrorTests` checks the prose — because "a
# number in a document is a claim", and the README is the document most
# people will ever read. Retyping it by hand in two places is how it goes
# stale in two places.
#
# The badge's number is URL-encoded (`2%2C065`), which is why it is written
# separately rather than by one substitution over the file.
if [ -f README.md ]; then
  encoded=$(printf "%s" "$pretty" | sed 's/,/%2C/g')
  /usr/bin/sed -i '' -E \
    -e "s/\*\*[0-9,]+ tests green\*\*/**${pretty} tests green**/" \
    -e "s@badge/tests-[0-9%A-Za-z]+-green@badge/tests-${encoded}%20green-green@" \
    README.md
  echo "cite      README says ${pretty} tests, in the prose and the badge"
fi
