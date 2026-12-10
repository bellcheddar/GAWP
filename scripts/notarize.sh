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
# build. `history` is the cheapest authenticated call that proves the profile
# works, and it is also the call that proved the "unsigned agreement" theory
# wrong: it succeeded while the theory said it could not.
if ! xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then
  echo "notarize  no working credential for profile '$PROFILE'." >&2
  echo "notarize  run: xcrun notarytool store-credentials $PROFILE" >&2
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

xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait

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
