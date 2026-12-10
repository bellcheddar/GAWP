#!/usr/bin/env bash
# site-current.sh — does gawp.mdeller.com serve the site in this repository?
#
# **THE GATE CANNOT ASK THIS AND THAT IS WHY IT HAPPENED.** `ci.sh` fails if
# `resources/site/web` is not current, so the built page is always right; R7
# forbids network in tests, so nothing checks whether the built page was ever
# PUBLISHED. On 2026-12-10 the repository's site had carried the SMILES
# section since build 71 was prepared, green every run, and the live site had
# none of it — Marc's build-71 list had asked for "README, splash page, help,
# and gawp.mdeller.com" and three of the four shipped inside the app, which is
# the half a gate can see.
#
# So this is a RELEASE-TIME check rather than a test: it reads the live page
# and compares the version it names with the one in the built page.
#
#     ./scripts/site-current.sh      # 0 if the live site matches
#
# It is deliberately about the version rather than a checksum of the bytes.
# A checksum fails on anything — a date, a counter, a header the server adds —
# and a check that cries wolf gets skipped, which is how the site got stale
# while a green gate watched.
set -euo pipefail
cd "$(dirname "$0")/.."
HOST="${GAWP_SITE_HOST:-gawp.mdeller.com}"
BUILT=resources/site/web/index.html

[ -f "$BUILT" ] || { echo "site      $BUILT is not built; run make-site.py" >&2
                     exit 1; }

version_in() { sed -nE 's/.*version ([0-9]+\.[0-9]+)\..*/\1/p' | head -1; }

want="$(version_in < "$BUILT")"
[ -n "$want" ] || { echo "site      the built page names no version; the" \
                         "check cannot run rather than passing" >&2; exit 1; }

# A generic agent: the site counts human hits, and nothing of the user's
# belongs in a request to it.
live="$(curl -fsS --max-time 20 --compressed -A "gawp-site-current" \
             "https://$HOST/" 2>/dev/null | version_in || true)"

if [ -z "$live" ]; then
  echo "site      could not read a version from https://$HOST/ — unreachable," \
       "or the page changed shape" >&2
  exit 2
fi

if [ "$live" = "$want" ]; then
  echo "site      https://$HOST serves $live, which is what this repo builds"
  exit 0
fi

echo "site      STALE: https://$HOST serves $live and this repo builds $want" >&2
echo "site      run ./scripts/deploy-site.sh — generating a page is not" \
     "publishing it" >&2
exit 1
