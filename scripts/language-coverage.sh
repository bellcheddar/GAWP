#!/usr/bin/env bash
# What share of plausible sentences does GAWP actually do what was meant with?
#
# **WHY THIS IS IN THE REPO.** On 2026-11-26 fable wrote 323 sentences by
# reading PyMOL's `keywords.py`, ChimeraX's command index and Mol*'s query
# language, ran them through the parser, and found 36.5% did what was meant —
# 42% refused and **21.4% parsed and then resolved to nothing**, which is the
# band a user cannot tell from success. Its measurement lived in a scratchpad
# and would have evaporated with the session; fable's own plan asks for the
# harness to be committed (E.5 #19), and the reason is in its summary: every
# estimate after a change is worth distrusting until the harness is re-run.
#
# Three outcomes, which is the whole point of measuring rather than counting
# parses:
#
#   WORKS    parses, and its object resolves to at least one atom
#   DEAD     parses, and resolves to NOTHING — the dangerous band
#   REFUSED  does not parse, which is honest and reaches the model
#
# A sentence with no object (`spin`, `export the figure`) counts as WORKS when
# it parses: there is nothing to resolve.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

CORPUS="${1:-ml/eval/fable-323.txt}"
STRUCTURE="${2:-fixtures/cif/1atp.cif}"
CLI=./.build/release/gawp-cli
[ -x "$CLI" ] || CLI=./.build/debug/gawp-cli
[ -x "$CLI" ] || { echo "no gawp-cli built" >&2; exit 1; }

exec python3 scripts/language_coverage.py "$CORPUS" "$STRUCTURE" "$CLI"
