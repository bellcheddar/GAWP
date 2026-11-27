#!/bin/bash
# **THE FORGE PAGE FOR marcdeller.com, BUILT THE SAME WAY EVERY TIME.**
#
# `readme_forge.py` turns README.md into the HTML fragment Elementor takes.
# It rewrites `README.html` from scratch on every run, which means the one
# edit the page needs — an absolute image source — is lost every time and
# has to be remembered. It was remembered once and would not have been
# twice: the site cannot resolve `docs/architecture.svg`, so the diagram
# would be a broken image on the published page while looking correct here.
#
# This script is that memory. Run it instead of the generator.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

FORGE="${README_FORGE-/Users/dellboy/Documents/Vibe_Coding/BINMAN/tools/readme_forge.py}"
[ -f "$FORGE" ] || { echo "no readme_forge.py at $FORGE" >&2; exit 1; }

python3 -I "$FORGE" README.md

# The diagram, from the public repository rather than from a path that only
# exists on this Mac.
RAW="https://raw.githubusercontent.com/bellcheddar/GAWP/main/docs/architecture.svg"
/usr/bin/sed -i '' "s#src=\"docs/architecture.svg\"#src=\"$RAW\"#g" \
    README.html README.preview.html

# A guard, because a silent no-op here is the whole failure mode: if the
# generator ever renames the attribute, the substitution above stops firing
# and nothing says so.
if grep -q 'src="docs/architecture.svg"' README.html; then
    echo "forge: the diagram is still a relative path" >&2
    exit 1
fi
grep -q "$RAW" README.html || {
    echo "forge: the absolute diagram URL is not in README.html" >&2
    exit 1
}
echo "forge  README.html and README.preview.html, diagram absolute"
