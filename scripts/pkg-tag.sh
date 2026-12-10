#!/bin/bash
# The git tag for an uploaded package, derived from the package's own name.
#
#   ./scripts/pkg-tag.sh GAWP-1.72.pkg   ->  build-1.72
#   ./scripts/pkg-tag.sh something.pkg   ->  (nothing, exit 1)
#
# SEPARATED FROM `upload.sh` SO BOTH BRANCHES CAN BE PROVED, which is the
# same reason `shot-check.sh` is not inside `ci.sh`: this parse used to live
# inline in a script that talks to Apple, so the only way to exercise it was
# to upload something. `BENCHMARKS.md` recorded four cases "verified before
# it was trusted" — verified by hand, once, and never again.
#
# WHY A TAG COMES FROM THE FILENAME AT ALL: the package is what was actually
# uploaded, so a tag taken from it cannot disagree with the build Apple
# received, which an environment variable set for a different command can.
#
# **THE NAMES CHANGED ON 2026-12-10 AND THE OLD ONES STILL PARSE.** The
# version IS `$MAJOR.$BUILD` — `version.sh` refuses anything else — so
# `GAWP-1.72-72.pkg` said 72 twice. Marc: *"I want the deduplicated names on
# GitHub going forward, old ones can stay as is."* Nothing already written
# is renamed, so both shapes arrive here, and the tags in this repository
# are deliberately not uniform.
set -eu
[ $# -eq 1 ] || { echo "usage: pkg-tag.sh <package name>" >&2; exit 2; }

name=$(basename "$1")
case "$name" in
  GAWP-*.pkg) ;;
  *) exit 1 ;;
esac

v=${name%.pkg}
v=${v#GAWP-}

# An OLD name is `GAWP-<version>-<build>.pkg`. Strip that suffix ONLY when
# it is digits: `GAWP-1.64-beta.pkg` must not become `build-1.64`, because a
# beta of 1.64 is not 1.64 and a tag saying so is a claim nothing can check.
case "$v" in
  *-*)
    suffix=${v##*-}
    case "$suffix" in
      ''|*[!0-9]*) exit 1 ;;
      *)           v=${v%-*} ;;
    esac ;;
esac

# The build is the version's LAST COMPONENT — which is precisely what made
# the old name redundant. A string with no dot is not a version.
case "$v" in
  *.*) ;;
  *) exit 1 ;;
esac
build=${v##*.}
case "$build" in
  ''|*[!0-9]*) exit 1 ;;
esac
major=${v%.*}
case "$major" in
  ''|*[!0-9.]*) exit 1 ;;
esac

echo "build-$v"
