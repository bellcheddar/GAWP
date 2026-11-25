#!/usr/bin/env bash
# Decide the version and the build number, in one place.
#
# SOURCED, NOT RUN: `. ./scripts/version.sh`. It sets VERSION, BUILD_NUMBER
# and MAJOR and nothing else, the way `credentials.sh` sets the four App
# Store variables — so every script that stamps a build resolves them the
# same way and there is one place to fix when that changes.
#
# **THE BUILD NUMBER IS THE MINOR VERSION.** Marc's decision of 2026-11-25:
# "let's incorporate the build number into the version number, for example
# this one will be 1.34". So build 34 is version 1.34 (34), build 35 is
# 1.35 (35), and the pair cannot disagree because one is computed from the
# other.
#
# **WHY THIS IS WORTH A FILE.** Before it, four scripts each carried
# `VERSION="${GAWP_VERSION-1.4}"` as a literal, and a release meant editing
# four defaults and remembering a separate build counter. The number that
# actually identifies a build — "which one is in TestFlight?" — was the one
# nobody could read off the version.
#
# **IT IS A ONE-WAY DOOR, which is the part to understand before using it.**
# App Store Connect compares versions component by component as INTEGERS, so
# 1.34 > 1.4 (34 > 4) and the scheme can start here without a regression.
# But it also means:
#
#   - The build counter may never reset. A reset would move the version
#     backwards and App Store Connect would refuse the upload.
#   - There is no 1.5 any more. Once 1.34 has shipped, a "fifth feature
#     release" cannot be numbered 1.5, because 1.5 < 1.34. A major release
#     is `GAWP_MAJOR=2`, which gives 2.<build> and is still increasing
#     because 2 > 1 whatever the builds are.
#   - Every build is its own marketing version, so TestFlight lists one
#     build per version, and the App Store "What's New" is per version —
#     release notes are now per BUILD, not per feature release.

# The major version. The only part a human chooses.
MAJOR="${GAWP_MAJOR-1}"
BUILD_NUMBER="${GAWP_BUILD_NUMBER-1}"

# A build number that is not a positive integer is rejected by App Store
# Connect, not by this script, so it is caught here instead: `1.0`, `01` and
# an empty string all pass a naive check and fail the upload.
case "$BUILD_NUMBER" in
  ''|*[!0-9]*) echo "GAWP_BUILD_NUMBER must be a positive integer, got '$BUILD_NUMBER'" >&2; exit 1 ;;
  0*)          echo "GAWP_BUILD_NUMBER must not have a leading zero, got '$BUILD_NUMBER'" >&2; exit 1 ;;
esac
case "$MAJOR" in
  ''|*[!0-9]*) echo "GAWP_MAJOR must be a positive integer, got '$MAJOR'" >&2; exit 1 ;;
  0*)          echo "GAWP_MAJOR must not have a leading zero, got '$MAJOR'" >&2; exit 1 ;;
esac

DERIVED="$MAJOR.$BUILD_NUMBER"
VERSION="${GAWP_VERSION-$DERIVED}"

# A marketing version must be one to three dot-separated integers. App Store
# Connect rejects anything else, including the four-component `1.0.0.0` that
# looks reasonable and the empty string that a mis-set variable produces.
case "$VERSION" in
  ''|*[!0-9.]*) echo "GAWP_VERSION must be digits and dots, got '$VERSION'" >&2; exit 1 ;;
  *.*.*.*)      echo "GAWP_VERSION takes at most three components, got '$VERSION'" >&2; exit 1 ;;
  .*|*.|*..*)   echo "GAWP_VERSION has an empty component, got '$VERSION'" >&2; exit 1 ;;
esac

# **AND IT MUST AGREE WITH THE BUILD NUMBER.**
#
# `GAWP_VERSION` is still accepted, because a one-off is occasionally the
# right answer, and it is refused when it disagrees — otherwise the whole
# point of the scheme is gone the first time someone sets one and not the
# other, and the artefact on disk would be `GAWP-1.4-34.pkg`, which says two
# different things about which build it is.
if [ "$VERSION" != "$DERIVED" ]; then
    cat >&2 <<WHY
version   REFUSED: GAWP_VERSION is '$VERSION' and build $BUILD_NUMBER makes
version   '$DERIVED'. Since 2026-11-25 the build number IS the minor version,
version   so a package cannot be called 1.4 and build 34 at once.
version   Set GAWP_BUILD_NUMBER, and GAWP_MAJOR for a major release.
WHY
    exit 1
fi
