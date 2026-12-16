#!/usr/bin/env bash
# Upload a signed Mac App Store package to App Store Connect.
#
# WHAT THIS IS NOT: notarization. `notarize.sh` signs with Developer ID and
# asks Apple to notarize a zip anyone can download. This sends a .pkg signed
# with Apple Distribution to App Store Connect, where it becomes a build you
# can put in TestFlight or submit for review. Different certificate,
# different destination, and a build that passes one can fail the other.
#
# THE APP RECORD MUST EXIST FIRST. Apple refuses POST /v1/apps for every key
# at every role, so it is created once in the web UI; APPSTORE.md has every
# field. A delivery with no record behind it fails after the upload, not
# before, which is slow and reads like a signing problem.
#
# WHY EVERY CHECK BELOW IS LOCAL: an upload takes minutes and reports back by
# email. Each refusal here is a mistake that otherwise costs a round trip and
# arrives described as something else.
set -euo pipefail
cd "$(dirname "$0")/.."

DRY=0
VALIDATE_ONLY=0
PKG=""
for arg in "$@"; do
    case "$arg" in
        --dry-run)       DRY=1 ;;
        --validate-only) VALIDATE_ONLY=1 ;;
        -h|--help)
            echo "usage: upload.sh [package.pkg] [--validate-only] [--dry-run]"
            exit 0 ;;
        --*)
            echo "upload    unknown flag '$arg'" >&2
            echo "upload    flags: --validate-only, --dry-run" >&2
            exit 1 ;;
        *)  PKG="$arg" ;;
    esac
done

# THE DEFAULT MUST NOT PICK THE DRY-RUN PACKAGE. `appstore.sh` writes
# GAWP-<v>-<b>-DRYRUN.pkg for its unsigned rehearsal and GAWP-<v>-<b>.pkg for
# the real thing, into the same directory. Globbing for the newest .pkg would
# find whichever ran last, and the unsigned one uploads far enough to fail.
#
# **AND IT MUST LOOK WHERE `appstore.sh` ACTUALLY WRITES.** This searched
# `build/dist/` while the producer has written to
# `${GAWP_DIST_DIR:-$TMPDIR}` for some time, so the default found the
# newest package in a directory nothing writes to any more — on
# 2026-12-04, cutting 1.62, that was `GAWP-1.40-40.pkg`, twenty-two
# builds old. It was sent to Apple and only bounced because the version
# had already been used. **Had 40 been a free number, a stale binary
# would have gone up under the new release's name and every check after
# it would have passed.** A default that points at a directory the
# producer no longer writes to is worse than no default.
DIST="${GAWP_DIST_DIR:-${TMPDIR:-/tmp}}"
if [ -z "$PKG" ]; then
    PKG=$(ls -t "$DIST"/GAWP-*.pkg build/dist/GAWP-*.pkg 2>/dev/null \
          | grep -v DRYRUN | head -1 || true)
    if [ -z "$PKG" ]; then
        echo "upload    no signed package in $DIST or build/dist/." >&2
        echo "upload    build one with:" >&2
        echo "            GAWP_SIGN_IDENTITY=\"Apple Distribution: …\" \\" >&2
        echo "            GAWP_INSTALLER_IDENTITY=\"3rd Party Mac Developer Installer: …\" \\" >&2
        echo "            GAWP_PROFILE=~/.gawp-signing/GAWP-macOS-App-Store.provisionprofile \\" >&2
        echo "            ./scripts/appstore.sh" >&2
        exit 1
    fi
fi

[ -f "$PKG" ] || { echo "upload    no package at $PKG" >&2; exit 1; }

# **THE REFUSALS RUN MOST SPECIFIC FIRST**, which they did not.
#
# The build-number guard used to come before both the existence check and
# this one, so with `GAWP_BUILD_NUMBER` set — which is how a release is
# actually cut — a path to nothing was refused as "not build 72" and the
# DRY-RUN package was too. Both true, neither the thing wrong with the
# file, and the gate's own negative tests caught each in turn the first
# time it ran with a build number in the environment. A refusal that names
# the wrong reason sends the reader to fix the wrong thing.
case "$PKG" in
  *DRYRUN*)
    echo "upload    REFUSED: $PKG is the dry-run package." >&2
    echo "upload    It is ad-hoc signed and the store will reject it, after" >&2
    echo "upload    the upload rather than before. Build the real one." >&2
    exit 1 ;;
esac


# THE PACKAGE SIGNATURE, read rather than assumed.
sig=$(pkgutil --check-signature "$PKG" 2>&1 || true)
case "$sig" in
  *"3rd Party Mac Developer Installer"*) : ;;
  *) echo "upload    REFUSED: $PKG is not signed for the store." >&2
     echo "upload    It needs '3rd Party Mac Developer Installer'. pkgutil says:" >&2
     printf '%s\n' "$sig" | head -4 | sed 's/^/upload      /' >&2
     exit 1 ;;
esac

# **AND THE PACKAGE HAS TO BE THE BUILD THIS RUN IS FOR.**
#
# The filename carries the build number, so when the caller has said which
# build it is cutting the two can simply be compared. This is the check
# that would have caught the 1.40 package above, whatever directory it
# came from — the point is not where the file was but that it was not the
# build being released.
if [ -n "${GAWP_BUILD_NUMBER:-}" ]; then
    # The version ends in the build number, so the new name pins the build
    # in its last component and the old one pinned it after a dash. Both are
    # accepted: Marc's 2026-12-10 ruling was that the deduplicated names
    # apply going forward and nothing already on disk gets renamed, and a
    # package built last week is exactly what this guard is for.
    case "$(basename "$PKG")" in
        "GAWP-"*".$GAWP_BUILD_NUMBER.pkg") ;;
        "GAWP-"*"-$GAWP_BUILD_NUMBER.pkg") ;;
        *) echo "upload    REFUSED: $(basename "$PKG") is not build $GAWP_BUILD_NUMBER." >&2
           echo "          Pass the package explicitly, or re-run appstore.sh." >&2
           exit 1 ;;
    esac
fi

# AND THE APP INSIDE IT, which is a different certificate and a different
# mistake: a store package can be correctly signed around an app signed with
# Developer ID, and that combination fails review, not upload.
work=$(mktemp -d "${TMPDIR:-/tmp}/gawp-upload.XXXXXX")
trap 'rm -rf "$work"' EXIT
pkgutil --expand-full "$PKG" "$work/x" >/dev/null 2>&1 || {
    echo "upload    could not expand $PKG" >&2; exit 1; }
app=$(find "$work/x" -maxdepth 4 -name "*.app" -type d | head -1)
[ -n "$app" ] || { echo "upload    $PKG contains no .app" >&2; exit 1; }
appsig=$(codesign -dv --verbose=2 "$app" 2>&1 || true)
case "$appsig" in
  *"Authority=Apple Distribution"*) : ;;
  *) echo "upload    REFUSED: the app inside is not signed with Apple" >&2
     echo "upload    Distribution. codesign says:" >&2
     printf '%s\n' "$appsig" | grep -E "^Authority" | sed 's/^/upload      /' >&2
     exit 1 ;;
esac
test -f "$app/Contents/embedded.provisionprofile" || {
    echo "upload    REFUSED: no embedded.provisionprofile in the app." >&2
    echo "upload    A store build carries the profile inside the bundle." >&2
    exit 1; }
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" \
          "$app/Contents/Info.plist" 2>/dev/null || echo "?")
build=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" \
        "$app/Contents/Info.plist" 2>/dev/null || echo "?")
ident=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" \
        "$app/Contents/Info.plist" 2>/dev/null || echo "?")

# **AND THE BUILD INSIDE THE APP, which a rename cannot fool.**
#
# The guard above reads the FILENAME, which is fast and catches a stale
# package before this expand. This reads what the binary actually says it
# is. They were the same fact for as long as the name carried the build
# twice; now that the name carries it once, in the version, the only thing
# making the filename true is `appstore.sh` having written it — and a file
# anyone can rename is not evidence about a binary.
if [ -n "${GAWP_BUILD_NUMBER:-}" ] && [ "$build" != "$GAWP_BUILD_NUMBER" ]; then
    echo "upload    REFUSED: the app inside says build $build, not" >&2
    echo "          $GAWP_BUILD_NUMBER. The package is named for one build" >&2
    echo "          and contains another, so one of them is a stale file." >&2
    exit 1
fi
echo "upload    $PKG"
echo "upload    $ident  version $version  build $build"
echo "upload    app: Apple Distribution, package: 3rd Party Mac Developer Installer"

# CREDENTIALS. `altool` will not take a key path: it looks for
# AuthKey_<id>.p8 in ./private_keys, ~/private_keys, ~/.private_keys and
# ~/.appstoreconnect/private_keys, or in $API_PRIVATE_KEYS_DIR. The key stays
# where Marc put it and that variable points at it, so no copy is made into a
# directory some other tool owns, which is the mistake that lost the last set.
. ./scripts/credentials.sh
API_PRIVATE_KEYS_DIR=$(dirname "$ASC_KEY_PATH")
export API_PRIVATE_KEYS_DIR
expected="$API_PRIVATE_KEYS_DIR/AuthKey_$ASC_KEY_ID.p8"
[ -f "$expected" ] || {
    echo "upload    altool looks for the key by name and will not find it:" >&2
    echo "            $expected" >&2
    echo "          ASC_KEY_PATH is $ASC_KEY_PATH" >&2
    echo "          Rename the file to AuthKey_<key id>.p8, or point" >&2
    echo "          ASC_KEY_PATH at one that is named that way." >&2
    exit 1; }

# altool is not in CommandLineTools, which is what xcode-select points at on
# this host, so DEVELOPER_DIR is set here as it is in ci.sh.
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
xcrun --find altool >/dev/null 2>&1 || {
    echo "upload    altool is not available under $DEVELOPER_DIR" >&2; exit 1; }

run_altool() {   # the action, for the message
    what="$1"; shift
    echo "upload    xcrun altool --$what -f $PKG -t macos --apiKey <key id> --apiIssuer <issuer>"
    if [ "$DRY" -eq 1 ]; then
        echo "upload    DRY RUN, nothing sent"
        return 0
    fi
    xcrun altool "--$what" -f "$PKG" -t macos \
        --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
}

run_altool validate-app || {
    echo "upload    VALIDATION FAILED. Nothing was uploaded." >&2
    echo "upload    'No suitable application records were found' means the" >&2
    echo "upload    app record does not exist yet: create it once in the web" >&2
    echo "upload    UI, fields in APPSTORE.md." >&2
    exit 1; }

# A DRY RUN MUST NOT REPORT WHAT IT DID NOT DO. The first version printed
# "validated" and then "delivered" after a dry run, because the dry branch
# returns 0 and the success lines follow the call. Every claim about Apple's
# answer now sits behind the same condition as the request itself, and the
# dry run says exactly what it checked: everything local, and nothing else.
if [ "$DRY" -eq 1 ]; then
    echo "upload    DRY RUN. The package passed every local check above."
    echo "upload    Apple was not contacted, so the package is NOT validated"
    echo "upload    and NOT delivered. Re-run without --dry-run to send it."
    exit 0
fi
echo "upload    validated by Apple"

if [ "$VALIDATE_ONLY" -eq 1 ]; then
    echo "upload    --validate-only, so it stops here"
    exit 0
fi

run_altool upload-app
echo "upload    delivered. The build appears in App Store Connect after"
echo "upload    processing, usually within the hour, and TestFlight takes"
echo "upload    internal testers with no review."

# **THE TAG `build-notes.sh` READS, WRITTEN WHERE ITS COMMENT SAYS IT IS.**
#
# `build-notes.sh` line 14: "The previous build is found by its git tag,
# written here after a successful upload." Nothing wrote it. `git tag --list
# 'build-*'` stopped at `build-1.42-42`, so every commit-derived note since
# build 43 would have taken its range from build 42 — twenty builds of
# subjects in one list — and the hand-written branch is the only reason that
# was never seen. The reader of a value and the writer of it, one wired and
# one not: this project's commonest defect, in the release path.
#
# After delivery, so a tag never claims a build Apple did not take. Local
# only; BUILD.md gate G4 forbids pushing anything.
#
# **AND IT IS READ OFF THE PACKAGE, NOT OFF THE ENVIRONMENT.**
#
# This block used to run only `if [ -n "${GAWP_BUILD_NUMBER:-}" ]`, which
# reintroduced the very defect the paragraph above describes fixing, one
# step further out: `appstore.sh` is what needs that variable, and an
# upload is a separate command. On 2026-12-07 build 64 was signed with
# `GAWP_BUILD_NUMBER=64 ./scripts/appstore.sh` and then delivered with a
# plain `./scripts/upload.sh …`, which is the obvious way to run the two —
# the delivery succeeded, and nothing tagged it. A writer that only fires
# when the caller happens to have exported something is not wired.
#
# `appstore.sh` names the package `GAWP-<version>.pkg`, and that name is
# derived from the same `version.sh` the tag wants. The package is
# the thing that was actually uploaded, so it is the honest source: a tag
# taken from it cannot disagree with the build Apple received, which an
# environment variable set for a different command can.
#
# **AND THE TAG LOSES THE DUPLICATE TOO**, from 1.72 on. `build-1.64-64`
# and everything before it stay exactly as they are — Marc, 2026-12-10:
# *"I want the deduplicated names on GitHub going forward, old ones can
# stay as is"* — so the tags in this repository are not uniform and must
# not be made so by rewriting published history.
#
# THE PARSE ITSELF IS `pkg-tag.sh`, for the reason `shot-check.sh` is not
# inside `ci.sh`: inline here, the only way to exercise it was to upload
# something to Apple. `BENCHMARKS.md` recorded four cases "verified before
# it was trusted" — by hand, once, and never again. The gate runs the table
# now.
up_tag=$(./scripts/pkg-tag.sh "$(basename "$PKG")" 2>/dev/null || true)
if [ -z "$up_tag" ] && [ -n "${GAWP_BUILD_NUMBER:-}" ]; then
  # shellcheck disable=SC1091
  . ./scripts/version.sh
  up_tag="build-${VERSION}"
fi
if [ -n "$up_tag" ]; then
  if git rev-parse -q --verify "refs/tags/$up_tag" >/dev/null 2>&1; then
    echo "upload    tag $up_tag exists already, left alone"
  elif git tag "$up_tag" 2>/dev/null; then
    echo "upload    tagged $up_tag — publish-github.sh pushes it"
  else
    echo "upload    could not write tag $up_tag; notes will range from" >&2
    echo "upload    $(git tag --list 'build-*' --sort=-creatordate | head -1)" >&2
  fi
fi

# **AND THE LISTING, every build.** See the note in appstore.sh: the store
# text lives in resources/appstore/ and is pushed from there, so a drifting
# description is a diff rather than a discovery. Run after the upload because
# TestFlight notes attach to a build that has to exist first.
#
# A failure here does not fail the upload: the build is already at Apple, and
# an unsent description is a smaller problem than a release script that
# reports failure for a build that succeeded.
if [ -n "${GAWP_BUILD_NUMBER:-}" ]; then
  ./scripts/listing.sh || echo "listing   not updated; the build uploaded fine"
fi

# **AND WHETHER A TESTER CAN ACTUALLY INSTALL IT, which "delivered" is not.**
#
# Everything above this line proves the package left the machine and that
# Apple accepted it. None of it proves the build reached TestFlight, and
# three things keep a fully processed `VALID` build out of it, none of them
# visible in `processingState`: export compliance unanswered, no group that
# takes the build, or an expired build. The first is the common one and it
# is silent — TestFlight shows "Missing Compliance" and the tester sees no
# install button, while every line of this script says success.
#
# On 1.81, a TestFlight-only release, this was the only question that
# mattered and it was answered by a throwaway script. `asc.py testflight`
# is that script, kept.
#
# Loud and not fatal, like the listing and the website checks: the build is
# at Apple by now and reporting a successful upload as a failure helps
# nobody. The exit code is still read, so the line only appears when the
# answer is no.
if [ -n "${GAWP_BUILD_NUMBER:-}" ]; then
  python3 ./scripts/asc.py testflight \
    || echo "upload    the build is at Apple but NOT installable — see above"
fi

# **AND WHETHER THE WEBSITE IS THE ONE THIS BUILD BELONGS TO.**
#
# `ci.sh` fails if `resources/site/web` is stale, so the built page is always
# right; R7 forbids network in tests, so nothing ever asked whether the built
# page had been PUBLISHED. On 2026-12-10 the repository's site had carried
# build 71's SMILES section through every green gate while gawp.mdeller.com
# served a page without it — and the version that Apple was about to show
# buyers linked to that page.
#
# Loud and not fatal, for the same reason as the listing above: the build is
# at Apple by now, and a stale website is not a reason to report a successful
# upload as a failure.
./scripts/site-current.sh \
  || echo "site      the website is not this build's; ./scripts/deploy-site.sh"

# **AND WHETHER THE PAGE'S PICTURES ARE THIS BUILD'S.** `site-current.sh`
# compares the page's version string, which says nothing about the figures on
# it: `resources/site/web/img` is derived from the store captures by
# `site-images.py`, and on 2026-12-10 the captures were re-shot and that
# script was not run, so the live page showed a different app from the
# submission beside it. Same reason as above for being loud and not fatal.
python3 scripts/site-images.py --check \
  || echo "site      the page's pictures are older than the captures; \
python3 scripts/site-images.py && ./scripts/deploy-site.sh"

# **AND THE THIRD SURFACE, which had no script until 2026-12-11.** The site
# and TestFlight are both checked above now; GitHub is the one Marc's
# instruction of 2026-12-10 names alongside them and the one that was found
# 154 commits and five releases behind, because it lived in nobody's script.
#
# This is a NEXT-STEP LINE and not a `--check`, deliberately. At this point
# in the path the release commit does not exist yet — the tree is still dirty
# with the README and manifest this build just rewrote — so a currency check
# here would refuse on every single release and be right every single time.
# A warning that fires when nothing is wrong is how the real one gets
# ignored. `publish-github.sh` does the checking, once the commit is made.
echo "github    next: git commit, then ./scripts/publish-github.sh"
