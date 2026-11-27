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

total=$(./scripts/test-fast.sh 2>&1 \
        | grep -oE '[0-9]+ tests passed across' \
        | awk '{s+=$1} END {print s}')
if [ -z "$total" ] || [ "$total" -lt 1 ]; then
  echo "cite      the suite reported no count; not touching anything" >&2
  exit 1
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
