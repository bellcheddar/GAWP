#!/bin/bash
# Put a notarized build where gawp.mdeller.com can serve it, and write the
# manifest the page reads.
#
# **THIS EXISTS BECAUSE 1.72's MANIFEST WAS WRITTEN BY HAND.** Every field
# in it — the size, the SHA-256, the filename, the word "notarized" — was
# typed from a terminal's output, and every one of them is a claim about a
# file that a reader will check. A hand-copied digest that is one character
# wrong tells a careful person they have been served a tampered build.
#
# Nothing here is typed. The size and digest are read off the file, the
# version is read out of the APP INSIDE the zip rather than off the command
# line, and `notarized` is the result of asking Gatekeeper rather than a
# literal `true` that nobody re-checks.
#
#     ./scripts/publish-download.sh [path-to-notarized.zip]
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"

. ./scripts/version.sh

ZIP="${1-$ROOT/build/dist/GAWP-$VERSION-notarized.zip}"
[ -f "$ZIP" ] || {
  echo "download  REFUSED: no notarized zip at $ZIP." >&2
  echo "          Run: GAWP_BUILD_NUMBER=$BUILD_NUMBER ./scripts/notarize.sh" >&2
  exit 1; }

WEB="$ROOT/resources/site/web/download"
MANIFEST="$ROOT/resources/site/download.json"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# **THE VERSION COMES OUT OF THE BUNDLE, NOT OFF THE COMMAND LINE.** A zip
# named for one version holding another is the whole class of defect
# version.sh was written to prevent, and the name is the part a human
# chose.
ditto -x -k "$ZIP" "$WORK"
APP="$(find "$WORK" -maxdepth 2 -name 'GAWP.app' -print -quit)"
[ -n "$APP" ] || { echo "download  REFUSED: no GAWP.app inside $ZIP" >&2
                   exit 1; }
SHORT="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' \
         "$APP/Contents/Info.plist")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' \
         "$APP/Contents/Info.plist")"
if [ "$SHORT" != "$VERSION" ] || [ "$BUILD" != "$BUILD_NUMBER" ]; then
  echo "download  REFUSED: the app inside says $SHORT ($BUILD) and this" >&2
  echo "          release is $VERSION ($BUILD_NUMBER)." >&2
  exit 1
fi

# **ASKED, NOT ASSERTED.** `notarized: true` in the manifest is this check.
if spctl --assess --type execute "$APP" >/dev/null 2>&1; then
  NOTARIZED=true
else
  echo "download  REFUSED: Gatekeeper rejects the app in this zip, so the" >&2
  echo "          page must not call it notarized." >&2
  exit 1
fi

mkdir -p "$WEB"
# Only this release's own files are replaced: an older version stays
# downloadable at the URL a README or an email already points at.
cp "$ZIP" "$WEB/GAWP-$VERSION.zip"
cp "$ZIP" "$WEB/GAWP-latest.zip"

BYTES="$(stat -f%z "$WEB/GAWP-$VERSION.zip")"
SHA="$(shasum -a 256 "$WEB/GAWP-$VERSION.zip" | cut -d' ' -f1)"
REQUIRES="${GAWP_REQUIRES-macOS 26 or later, Apple silicon}"

cat > "$MANIFEST" <<JSON
{
  "version": "$VERSION",
  "build": $BUILD_NUMBER,
  "file": "GAWP-$VERSION.zip",
  "latest": "GAWP-latest.zip",
  "bytes": $BYTES,
  "sha256": "$SHA",
  "notarized": $NOTARIZED,
  "requires": "$REQUIRES"
}
JSON

# The README states the version, the file and the digest too, and all
# three were hand-typed for 1.72. Written from the manifest that was just
# written from the file, so the three cannot disagree.
python3 -I "$ROOT/scripts/readme-download.py"

echo "download  $VERSION ($BUILD_NUMBER), $BYTES bytes"
echo "download  sha256 $SHA"
echo "download  wrote $MANIFEST and two copies in resources/site/web/download"
# **THE RELEASE TAG, because Apple no longer writes it.**
#
# `publish-github.sh` refuses to push a release whose `build-*` tag is
# missing, and that refusal is right: an untagged release leaves the notes
# for the NEXT build with no range to describe. Its message said upload.sh
# writes the tag, and until 2026-12-11 that was true, because every release
# went to Apple.
#
# Marc paused Apple that day. Since then a release ships on two surfaces
# and never passes through upload.sh, so nothing wrote the tag and the
# GitHub publish refused 1.101 outright — the pause broke a path that had
# no reason to care about it.
#
# This script is the right writer: it is the one that writes the manifest
# the tag is derived FROM, so the two cannot disagree. upload.sh still
# writes it on the Apple path and still leaves an existing tag alone, so
# whichever runs first wins and the other is a no-op.
RELEASE_TAG="build-$VERSION"
if git -C "$ROOT" rev-parse -q --verify "refs/tags/$RELEASE_TAG" >/dev/null 2>&1; then
  echo "download  tag $RELEASE_TAG exists already, left alone"
elif git -C "$ROOT" tag "$RELEASE_TAG" 2>/dev/null; then
  echo "download  tagged $RELEASE_TAG — publish-github.sh pushes it"
else
  echo "download  COULD NOT write tag $RELEASE_TAG; publish-github.sh" >&2
  echo "download  will refuse this release until it exists" >&2
fi

echo "download  next: python3 scripts/make-site.py && ./scripts/deploy-site.sh"
