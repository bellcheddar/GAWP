#!/usr/bin/env bash
# build-notes.sh — TestFlight "What to Test", written from the commits in
# this build.
#
# Marc installs every build and has to work out what changed from the commit
# log or from me telling him in chat. Neither travels with the build. These
# notes do, and TestFlight shows them beside the install button.
#
# PER BUILD, which is what makes this automatable at all. The App Store
# description is prose about the app and lives in resources/appstore/; this
# is a list of what is different since the last build, and a list is exactly
# what a commit log already is.
#
# The previous build is found by its git tag, written here after a successful
# upload. Tags are LOCAL — BUILD.md gate G4 forbids pushing anything.
set -euo pipefail
cd "$(dirname "$0")/.."

. "$(dirname "$0")/version.sh"
BUILD="${GAWP_BUILD_NUMBER:?set GAWP_BUILD_NUMBER}"
TAG="build-${VERSION}-${BUILD}"

# The most recent build tag that is not this one.
PREV="$(git tag --list 'build-*' --sort=-creatordate | grep -v "^${TAG}$" | head -1 || true)"

if [ -n "$PREV" ]; then
  RANGE="${PREV}..HEAD"
  SINCE="since ${PREV#build-}"
else
  # FIRST RUN: no tag yet, so take only this session's work rather than the
  # whole history. A first set of notes listing every commit ever made is
  # worse than none.
  RANGE="HEAD~8..HEAD"
  SINCE="recent changes"
fi

# Subjects only, and only the ones a tester can act on. `chore:` and `docs:`
# changes are real work and are not things to test.
# FORMATTED IN PYTHON, not sed. `sed -E 's/^(.)/\u\1/'` is GNU syntax and
# BSD sed does not implement it: on macOS it inserts a literal "u", so every
# note came out reading "• ua ChimeraX reader…". Caught by reading the output
# rather than by the script failing, because it did not fail.
OUT="resources/appstore/build-notes.txt"

# **A HAND-WRITTEN SET WINS, because commit subjects are not release notes.**
#
# These notes go to TestFlight TESTERS. Derived from subjects, build 30's
# read "The margin's lines are not lazy when nothing can scroll them" — true,
# useful in a changelog, and meaningless to someone being asked what to try.
# Worse, the three things that build actually added (the script margin,
# Liquid Glass, hover-to-highlight) were not in the list at all, because
# their commits had scrolled past `HEAD~8`.
#
# So: if `resources/appstore/release-notes.txt` exists, it IS the notes,
# with the version and build line added. Delete it and the commit-derived
# list comes back, which is the right default for an ordinary build.
HAND="resources/appstore/release-notes.txt"
if [ -f "$HAND" ]; then
  { echo "GAWP $VERSION ($BUILD) — recent changes"; echo; cat "$HAND"; } > "$OUT"
  echo "notes     $(wc -l < "$OUT" | tr -d ' ') lines, hand-written ($HAND)"
  # **THE 4,000-CHARACTER CAP APPLIES TO THIS PATH TOO, and it did not.**
  #
  # The hand-written branch exited here, jumping over the truncation below —
  # so the guard could only ever fire for notes nobody had written by hand,
  # which is the path that does not need it. A hand-written set one character
  # over the cap went to TestFlight and was refused there, with twenty
  # minutes of build behind it.
  #
  # It REFUSES rather than truncating: a commit-derived list loses its last
  # bullet and reads fine, while prose cut at a line boundary ends
  # mid-thought. The remedy is to shorten the file, and saying so costs
  # seconds where finding out from Apple costs the upload.
  chars=$(wc -c < "$OUT" | tr -d ' ')
  if [ "$chars" -gt 4000 ]; then
    echo "notes     TOO LONG: $chars characters of 4000." >&2
    echo "          TestFlight refuses this, and the header this script adds" >&2
    echo "          ($(( chars - $(wc -c < "$HAND" | tr -d ' ') )) characters)" \
         "counts toward it." >&2
    echo "          Shorten $HAND by at least $(( chars - 4000 )) characters." >&2
    exit 1
  fi
  echo "notes     $chars characters of 4000"
  exit 0
fi

git log "$RANGE" --format='%s' 2>/dev/null > /tmp/gawp-notes-raw.txt || true
GAWP_VERSION="$VERSION" GAWP_BUILD_NUMBER="$BUILD" GAWP_SINCE="$SINCE" \
GAWP_NOTES_OUT="$OUT" python3 - <<'PYFMT'
import os, pathlib, re
raw = pathlib.Path("/tmp/gawp-notes-raw.txt")
subjects = raw.read_text().splitlines() if raw.exists() else []
notes = []
for s in subjects:
    m = re.match(r'^(feat|fix|perf)(\([^)]*\))?: (.+)$', s)
    if not m:
        continue                      # chore/docs/test: real work, not a thing to test
    text = m.group(3).strip()
    notes.append("• " + text[0].upper() + text[1:])
if not notes:
    notes = ["• Internal changes only — nothing new to test in this build."]
head = (f"GAWP {os.environ['GAWP_VERSION']} ({os.environ['GAWP_BUILD_NUMBER']}) "
        f"— {os.environ['GAWP_SINCE']}")
pathlib.Path(os.environ["GAWP_NOTES_OUT"]).write_text(
    head + "\n\n" + "\n".join(notes) + "\n")
PYFMT

# TestFlight's limit is 4000 characters; truncate at a line boundary rather
# than mid-sentence so the last note read is a whole one.
python3 - "$OUT" <<'PY'
import sys, pathlib
p = pathlib.Path(sys.argv[1]); text = p.read_text()
if len(text) > 4000:
    kept, total = [], 0
    for line in text.split("\n"):
        if total + len(line) + 1 > 3900: break
        kept.append(line); total += len(line) + 1
    kept.append("• …and more; see the commit log.")
    p.write_text("\n".join(kept) + "\n")
print(f"notes     {p.read_text().count(chr(10))} lines, "
      f"{len(p.read_text())} characters")
PY
echo "notes     written to $OUT"
