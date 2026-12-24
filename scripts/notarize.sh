#!/usr/bin/env bash
# Notarize, staple and verify a Developer ID build, then write the artefact
# that goes to a tester.
#
# This exists because the whole procedure was typed by hand once, on
# 2026-11-21, and "it worked when I did it" is not a release process. Each step
# below has already been got wrong at least once in this project, and the
# comments say which.
#
# WHAT THIS IS NOT: the App Store path. That is `appstore.sh`, needs different
# certificates, and is gated on things only the account holder can do. This is
# direct distribution: a notarized, stapled app that passes Gatekeeper when
# anyone downloads it. For getting a build in front of testers it is the
# shorter road, and for a long time it was mistakenly thought to be blocked.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

IDENTITY="${GAWP_SIGN_IDENTITY-Developer ID Application: Marc Deller (SYNV8TWB5Z)}"
PROFILE="${GAWP_NOTARY_PROFILE-tagplex}"
DIST="${GAWP_DIST_DIR-build/dist}"

# AN APP STORE CERTIFICATE CANNOT NOTARIZE, which is the mirror of the check in
# `appstore.sh`. Apple Distribution is for the store and is not accepted by the
# notary service; a Developer ID is for notarization and is rejected by the
# store. Each script refuses the other's certificate by name.
case "$IDENTITY" in
  *"Apple Distribution"*|*"Mac Installer"*|*"3rd Party Mac Developer"*)
    echo "notarize  REFUSED: '$IDENTITY' is an App Store certificate." >&2
    echo "notarize  Notarization needs a Developer ID. See GATE_OPEN.md." >&2
    exit 1 ;;
  "-")
    echo "notarize  REFUSED: ad-hoc signing cannot be notarized." >&2
    exit 1 ;;
esac

# The credential is checked BEFORE a release build, because `store-credentials`
# is interactive and discovering it is missing after a build is a waste of a
# build. `history` is the cheapest authenticated call that proves the
# credential works, and it is also the call that proved the "unsigned
# agreement" theory wrong: it succeeded while the theory said it could not.
#
# **TWO WAYS TO AUTHENTICATE, AND THE SECOND IS A FILE ON DISK.** Until
# 2026-12-11 there was only the keychain profile, and on that day it was
# simply GONE — `notarytool history` answered "No Keychain password item
# found for profile: tagplex" on a machine that had notarized four builds
# the day before, with the signing certificates still in the same keychain.
# Nothing in this project put it there or took it away: a notary profile is
# invisible local state created once, by hand, by a command that prompts.
# A release step that depends on it is a release step that works until the
# day it does not, and the explanation is "run this interactive command",
# which is no use to anything running unattended.
#
# The App Store Connect API key authenticates the notary service just as
# well, is already on disk, and `credentials.sh` already finds it for
# `asc.py` and `upload.sh`. So the keychain profile is tried first — it is
# what has always been used and costs nothing to keep — and the key is the
# fallback. The key's path, id and issuer are read from the environment and
# never echoed.
NOTARY_AUTH=()
if xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then
  NOTARY_AUTH=(--keychain-profile "$PROFILE")
  echo "notarize  authenticating with keychain profile '$PROFILE'"
elif [ -n "${ASC_KEY_PATH-}" ] && [ -n "${ASC_KEY_ID-}" ] \
     && [ -n "${ASC_ISSUER_ID-}" ] && [ -f "${ASC_KEY_PATH}" ] \
     && xcrun notarytool history --key "$ASC_KEY_PATH" \
          --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" \
          >/dev/null 2>&1; then
  NOTARY_AUTH=(--key "$ASC_KEY_PATH" --key-id "$ASC_KEY_ID"
               --issuer "$ASC_ISSUER_ID")
  echo "notarize  keychain profile '$PROFILE' is not there;" \
       "authenticating with the App Store Connect key"
else
  echo "notarize  no working credential." >&2
  echo "notarize  either: . ./scripts/credentials.sh   (the API key)" >&2
  echo "notarize  or:     xcrun notarytool store-credentials $PROFILE" >&2
  exit 1
fi

# STOP HERE WHEN ONLY THE CHOICE IS BEING TESTED. Everything below builds a
# release and submits it, which is minutes and a network call, and neither
# is what the choice above needs to be checked. `GAWP_APPSTORE_ENTITLEMENTS`
# exists in `appstore.sh` for the same reason: a branch that cannot be
# reached from outside is a branch nobody has run. The gate's `notary-auth`
# stage uses this with a shimmed `xcrun`.
if [ -n "${GAWP_NOTARY_CHECK_ONLY-}" ]; then
  # **AND IT REFUSES TO BE SET DURING A RELEASE.** This knob exits 0 having
  # done nothing, which is the shape of the exact bug the stage below it
  # exists to catch: a release where every script succeeded and nothing
  # shipped. A release always names the build it is making; the gate never
  # does. So the two cannot be confused, and if they ever are it stops here
  # loudly instead of leaving a stale zip to be published as the new one.
  if [ -n "${GAWP_BUILD_NUMBER-}" ]; then
    echo "notarize  REFUSED: GAWP_NOTARY_CHECK_ONLY is set and so is" >&2
    echo "notarize  GAWP_BUILD_NUMBER=$GAWP_BUILD_NUMBER. That would exit 0" >&2
    echo "notarize  having notarized nothing, and publish-download.sh would" >&2
    echo "notarize  then ship whatever zip was already lying in build/dist." >&2
    exit 1
  fi
  echo "notarize  credential only; nothing built and nothing submitted"
  exit 0
fi

# **AND A REAL RELEASE MUST NAME ITS BUILD.** The block above is the same
# argument one step short: it reasons about "a stale zip to be published
# as the new one" and then lets the release path run with no build number
# at all. `version.sh` defaults `GAWP_BUILD_NUMBER` to 1, so on
# 2026-12-24 a notarize run for build 90 that omitted the variable
# produced build/dist/GAWP-1.1-notarized.zip, holding CFBundleVersion 1 --
# accepted, stapled, strict, round-tripping, and exit 0. Every word of
# that was true and the artifact was the wrong build.
#
# It is not caught downstream. `publish-download.sh` reads the version
# from the manifest it is writing, not from the binary, so it would have
# shipped build 1 on the website beside build 90 on the App Store. The
# one script that already refused this is `listing.sh`, whose own line
# says the version is derived from it.
#
# A default of 1 is right for `version.sh` (a developer build needs
# something) and wrong here, where the number is the identity of the
# thing being shipped.
if [ -z "${GAWP_BUILD_NUMBER-}" ]; then
  echo "notarize  REFUSED: GAWP_BUILD_NUMBER is not set." >&2
  echo "notarize  version.sh would default it to 1 and this would write" >&2
  echo "notarize  build/dist/GAWP-1.1-notarized.zip -- notarized, stapled," >&2
  echo "notarize  exit 0, and the wrong build. Set it to the build you" >&2
  echo "notarize  are shipping." >&2
  exit 1
fi

# `bundle.sh` signs in a staging copy outside the iCloud-synced tree and writes
# the zip from there, because the signature does NOT survive the copy home:
# iCloud re-stamps com.apple.FinderInfo and the artefact then fails
# `--verify --strict`. It also prints the zip path, which is what is parsed
# here rather than reconstructed, so the two cannot drift apart.
ZIP=$(GAWP_SIGN_IDENTITY="$IDENTITY" ./scripts/bundle.sh release \
      | sed -n 's/^notarize  //p')
test -n "$ZIP" && test -f "$ZIP" || {
  echo "notarize  bundle.sh produced no artefact to submit" >&2; exit 1; }
echo "notarize  submitting $(du -h "$ZIP" | cut -f1) as $IDENTITY"

xcrun notarytool submit "$ZIP" "${NOTARY_AUTH[@]}" --wait

# STAPLE THE UNPACKED COPY, NOT THE ZIP. A ticket is stapled into a bundle, and
# the bundle has to come out of the archive to receive it. Staple outside the
# synced tree for the same reason signing happens there.
WORK="${TMPDIR:-/tmp}/gawp-staple.$$"
trap 'rm -rf "$WORK"' EXIT
rm -rf "$WORK"; mkdir -p "$WORK"
/usr/bin/ditto -x -k "$ZIP" "$WORK/"
APP="$WORK/GAWP.app"
test -d "$APP" || { echo "notarize  no GAWP.app inside $ZIP" >&2; exit 1; }
xcrun stapler staple "$APP" >/dev/null

# THE MEASUREMENT THAT MATTERS, and the one that failed on the 20th with
# "rejected — source=Unnotarized Developer ID". Gatekeeper's own verdict, on
# the artefact, not an inference from the submission status being Accepted.
# `stapler validate` is the second half: it proves the ticket is IN the bundle,
# so a tester with no network still passes.
assess=$(spctl -a -vvv -t exec "$APP" 2>&1)
case "$assess" in
  *"source=Notarized Developer ID"*) : ;;
  *) echo "notarize  GATEKEEPER REFUSED THE NOTARIZED BUILD:" >&2
     echo "$assess" >&2
     exit 1 ;;
esac
xcrun stapler validate "$APP" >/dev/null || {
  echo "notarize  the ticket is not stapled: a tester offline would be refused" >&2
  exit 1; }
codesign --verify --strict --deep "$APP" || {
  echo "notarize  the stapled bundle does not verify strict" >&2; exit 1; }

VER=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
BLD=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$APP/Contents/Info.plist")
mkdir -p "$DIST"
# **THE NAME DROPS THE BUILD, SO SOMETHING ELSE HAS TO CHECK IT.**
#
# The version IS `$MAJOR.$BLD` (see `version.sh`, which refuses anything
# else), so `GAWP-1.72-72-notarized.zip` said 72 twice. It is `GAWP-$VER-
# notarized.zip` now — but unlike `appstore.sh` this script reads BOTH
# numbers out of `Info.plist` rather than from `version.sh`, so nothing
# here had guaranteed they agree. The old name carried that information by
# accident: a mismatch would have shown up in it. This asserts it instead,
# which is the same check done on purpose.
case "$VER" in
  *".$BLD") ;;
  *) echo "notarize  REFUSED: the bundle says version $VER and build $BLD." >&2
     echo "          The version must end in the build number — version.sh" >&2
     echo "          makes it '\$MAJOR.\$BLD' — and the artefact is named" >&2
     echo "          from the version alone, so these disagreeing would" >&2
     echo "          produce a zip that names a build it does not contain." >&2
     exit 1 ;;
esac
OUT="$DIST/GAWP-$VER-notarized.zip"
rm -f "$OUT"
/usr/bin/ditto -c -k --keepParent "$APP" "$OUT"

# THE ROUND TRIP, because the artefact a tester receives is the one that has
# been through a zip, and that is not the one just verified. Unpack it
# somewhere else and ask Gatekeeper again. This caught nothing today, which is
# the point: it is cheap and it is the only check performed on the actual file
# that leaves the machine.
RT="${TMPDIR:-/tmp}/gawp-roundtrip.$$"
rm -rf "$RT"; mkdir -p "$RT"
/usr/bin/ditto -x -k "$OUT" "$RT/"
rt=$(spctl -a -vvv -t exec "$RT/GAWP.app" 2>&1)
case "$rt" in
  *"source=Notarized Developer ID"*) : ;;
  *) rm -rf "$RT"
     echo "notarize  THE SHIPPED ZIP DOES NOT PASS: $rt" >&2; exit 1 ;;
esac

# AND THEN: DOES IT START?
#
# Everything above this line is about whether macOS will ALLOW the program to
# run: the signature, the notarization ticket, the staple, Gatekeeper's
# verdict, and the same verdict again on the unpacked artefact. All six passed
# on 2026-11-21 on a build that hangs in the sandbox initialiser and never
# reaches `main`. A zip was sent to a tester that cannot open.
#
# So the last check before this script calls a file shippable is to start it
# and watch its main thread reach a run loop. It runs on the round-trip copy,
# which is the only unpacked copy of the bytes that actually leave here.
GAWP_LAUNCH_APP="$RT/GAWP.app" ./scripts/launch-check.sh || {
  rm -rf "$RT"
  echo "notarize  the artefact is notarized and does not start; see above." >&2
  echo "notarize  $OUT is left in place but MUST NOT be sent to anyone." >&2
  exit 1; }
rm -rf "$RT"

echo "notarize  version $VER build $BLD"
echo "notarize  accepted, stapled, strict, and the shipped zip round-trips"
echo "notarize  wrote $OUT"
echo "notarize  this is the file to send a tester; no Apple account needed"
