#!/usr/bin/env bash
# Package GAWP.app as a .pkg for App Store Connect.
#
# This is NOT `bundle.sh` with different flags, and the difference is not
# cosmetic. A Developer ID build and an App Store build are mutually exclusive:
#
#   Developer ID          notarized, stapled, distributed by download,
#                         entitlements MUST NOT carry an application-identifier
#   App Store             sandboxed, provisioned, packaged as a .pkg,
#                         entitlements MUST carry an application-identifier
#
# Signing one with the other's entitlements fails, and it fails late. A
# Developer ID certificate used for a store upload is rejected by App Store
# Connect after signing, packaging, uploading and processing: the first
# feedback is an email. So each half of the pair is checked here, by name,
# before anything is built.
#
# DRY RUN IS THE DEFAULT, and it is loud about being one. With no identities in
# the environment the script signs ad-hoc, builds an unsigned package and names
# the output `-DRYRUN.pkg`, because a file called `GAWP.pkg` sitting in a
# directory is indistinguishable from a submittable one three days later.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

APP="build/GAWP.app"
# Overridable so the "wrong entitlements file" guard below can be TESTED by
# pointing it at the Developer ID file. A guard whose failure path cannot be
# reached from outside is a guard nobody has run.
ENT="${GAWP_APPSTORE_ENTITLEMENTS-resources/GAWP-appstore.entitlements}"
# See `version.sh`: the build number is the minor version, and the two are
# validated there rather than in each script that stamps a build.
. "$(dirname "$0")/version.sh"

# The app identity signs the bundle; the installer identity signs the package.
# They are different certificates and neither substitutes for the other.
APP_IDENTITY="${GAWP_SIGN_IDENTITY-}"
INSTALLER_IDENTITY="${GAWP_INSTALLER_IDENTITY-}"
PROFILE="${GAWP_PROFILE-}"

DRY=0
if [ -z "$APP_IDENTITY" ] || [ -z "$INSTALLER_IDENTITY" ]; then
  DRY=1
fi

# A DEVELOPER ID CERTIFICATE IS THE WRONG ONE, and it is the one most likely to
# be sitting in the keychain, because it is what notarization uses. Caught here
# rather than by an email from App Store Connect.
case "$APP_IDENTITY" in
  *"Developer ID"*)
    echo "appstore  REFUSED: '$APP_IDENTITY' is a Developer ID certificate." >&2
    echo "appstore  An App Store upload needs 'Apple Distribution'. See GATE_OPEN.md." >&2
    exit 1 ;;
esac
case "$INSTALLER_IDENTITY" in
  *"Developer ID"*)
    echo "appstore  REFUSED: '$INSTALLER_IDENTITY' is a Developer ID certificate." >&2
    echo "appstore  A .pkg needs 'Mac Installer Distribution'. See GATE_OPEN.md." >&2
    exit 1 ;;
esac

# The entitlements must be the App Store pair, not the Developer ID pair. The
# two files differ by two keys and are otherwise identical, so picking the
# wrong one is easy and the resulting error names the provisioning profile
# instead of the file that is actually wrong.
test -f "$ENT" || { echo "appstore  missing $ENT" >&2; exit 1; }
grep -q "com.apple.application-identifier" "$ENT" || {
  echo "appstore  $ENT has no application-identifier: that is the Developer ID file" >&2
  exit 1
}

# A real submission needs a profile, and this is settled BEFORE the build
# rather than after it. Checking it later made it unreachable: `bundle.sh`
# fails first on an unknown identity, so this branch could never be shown to
# fire, and a branch that cannot be reached in a test is one nobody has run.
# It is also simply cheaper to refuse before a release build than after one.
if [ -z "$PROFILE" ] && [ "$DRY" -eq 0 ]; then
  echo "appstore  REFUSED: a real submission needs GAWP_PROFILE. See GATE_OPEN.md." >&2
  exit 1
fi
if [ -n "$PROFILE" ] && [ ! -f "$PROFILE" ]; then
  echo "appstore  no profile at $PROFILE" >&2
  exit 1
fi

GAWP_VERSION="$VERSION" GAWP_BUILD_NUMBER="$BUILD_NUMBER" ./scripts/bundle.sh release >/dev/null
test -d "$APP" || { echo "appstore  bundle.sh produced no $APP" >&2; exit 1; }

# `bundle.sh` documents why signing happens in a staging copy: iCloud puts
# extended attributes on files inside Documents, and codesign refuses them.
# The same applies here, and productbuild is just as fussy.
STAGE="${TMPDIR:-/tmp}/gawp-appstore.$$"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/" || exit 1
STAGED="$STAGE/$(basename "$APP")"
xattr -cr "$STAGED" 2>/dev/null || true

# THE PROFILE GOES IN BEFORE SIGNING. It lives inside the bundle, so the
# signature seals it; adding it afterwards invalidates the signature, and the
# upload then reports a profile problem that is really an ordering problem.
if [ -n "$PROFILE" ]; then
  cp "$PROFILE" "$STAGED/Contents/embedded.provisionprofile"
  echo "appstore  embedded $(basename "$PROFILE")"
else
  echo "appstore  no profile (dry run); a real upload requires one"
fi

# **THE NESTED LIBRARIES ARE SIGNED FIRST, AND WITH THIS BUILD'S IDENTITY.**
#
# `bundle.sh` signs the RDKit dylibs with ITS identity, which for a local
# build is ad-hoc. This script then copied that bundle and re-signed only
# the outer app, so the libraries would have reached Apple still ad-hoc —
# and that fails twice:
#
#   * validation refuses nested code that is not signed with the
#     submission certificate, and
#   * `GAWP-appstore.entitlements` deliberately does NOT carry
#     `disable-library-validation`, so at runtime dyld would refuse a
#     library whose Team ID is not the process's. The local entitlements
#     carry that key precisely because an ad-hoc build cannot satisfy it;
#     a store build can, and so it must instead.
#
# Inside-out, before the bundle: signing the app first and a library after
# breaks the app's seal, and the upload then reports a signature problem
# that is really an ordering one.
if [ -d "$STAGED/Contents/Frameworks" ]; then
  if [ "$DRY" -eq 1 ]; then LIB_IDENTITY="-"; else LIB_IDENTITY="$APP_IDENTITY"; fi
  signed_libs=0
  for lib in "$STAGED/Contents/Frameworks"/*.dylib; do
    # `-f` follows a symlink, so the unversioned names would match too and
    # every library would be signed twice. `-L` is the question being asked.
    { [ -f "$lib" ] && [ ! -L "$lib" ]; } || continue
    # No `--options runtime`: the hardened runtime is a property of the
    # PROCESS, set on the executable below. See `bundle.sh`, which learned
    # this from dyld refusing a library for having a different Team ID.
    if [ "$DRY" -eq 1 ]; then TS="--timestamp=none"; else TS="--timestamp"; fi
    if ! codesign --force $TS --sign "$LIB_IDENTITY" "$lib" >/dev/null 2>&1; then
      echo "error: could not sign $(basename "$lib")" >&2
      exit 1
    fi
    signed_libs=$((signed_libs + 1))
  done
  echo "appstore  $signed_libs nested dylib(s) signed with ${LIB_IDENTITY}"
fi

if [ "$DRY" -eq 1 ]; then
  codesign --force --options runtime --entitlements "$ENT" --sign - "$STAGED"
  # **THE DRY RUN VERIFIES TOO, or it cannot catch the thing it is for.**
  #
  # Only the real branch checked the seal, so a dry run would have passed
  # a bundle whose nested libraries were signed in the wrong order, or not
  # signed at all — the defect this script grew a library-signing loop to
  # prevent. A rehearsal that skips the check being rehearsed tells you
  # nothing except that the files exist.
  codesign --verify --strict "$STAGED"
  # **THE BUILD NUMBER IS ALREADY IN THE VERSION.** `version.sh` REFUSES
  # any version that is not `$MAJOR.$BUILD_NUMBER` — its own comment names
  # `GAWP-1.4-34.pkg` as the thing that refusal exists to prevent — so a
  # name carrying both said 72 twice and could never say anything else.
  # Marc, 2026-12-10: deduplicated going forward, nothing already written
  # gets renamed. `upload.sh` still parses the old shape for that reason.
  OUT="${GAWP_DIST_DIR:-${TMPDIR:-/tmp}}/GAWP-$VERSION-DRYRUN.pkg"
  productbuild --component "$STAGED" /Applications "$OUT" >/dev/null
else
  codesign --force --options runtime --entitlements "$ENT" \
           --sign "$APP_IDENTITY" "$STAGED"
  codesign --verify --strict "$STAGED"
  OUT="${GAWP_DIST_DIR:-${TMPDIR:-/tmp}}/GAWP-$VERSION.pkg"
  productbuild --component "$STAGED" /Applications \
               --sign "$INSTALLER_IDENTITY" "$OUT" >/dev/null
fi

# WHAT WAS ACTUALLY SIGNED, read back from the artefact rather than assumed.
# The entitlements are printed because the one failure this script exists to
# prevent is a bundle signed with the wrong pair, and that is invisible in a
# success message that only says "signed".
echo "appstore  version $VERSION build $BUILD_NUMBER"
if codesign -d --entitlements - --xml "$STAGED" 2>/dev/null \
   | plutil -convert xml1 -o - - 2>/dev/null \
   | grep -q "com.apple.application-identifier"; then
  echo "appstore  entitlements carry the application-identifier"
else
  echo "appstore  ENTITLEMENTS DID NOT STICK: the upload would be refused" >&2
  exit 1
fi
if [ "$DRY" -eq 1 ]; then
  echo "appstore  DRY RUN — ad-hoc signed, unsigned package, NOT submittable"
  echo "appstore  wrote $OUT"
  echo "appstore  for a real build: GAWP_SIGN_IDENTITY, GAWP_INSTALLER_IDENTITY, GAWP_PROFILE"
else
  echo "appstore  signed with: $APP_IDENTITY"
  echo "appstore  package signed with: $INSTALLER_IDENTITY"
  echo "appstore  wrote $OUT — upload with Transporter or xcrun altool"
fi

# **THE LISTING IS BROUGHT UP TO DATE WITH EVERY BUILD.**
#
# Marc, 2026-11-23: "Going forward bring descriptions up to date
# automatically on each build." The listing had drifted twice — a ChimeraX
# reader claimed since Phase 3 and never built, and a refusal of cartoon
# shadows that stopped being true at build 7 — and both were found by
# reading, not by any check. Remembering to update it is exactly what
# failed.
#
# The notes are written FIRST so the build number is in them, and pushed
# AFTER the upload by the caller, because a build must exist before TestFlight
# notes can attach to it. `listing.sh` refuses any version that is not an
# editable draft.
if [ -n "${GAWP_BUILD_NUMBER:-}" ]; then
  ./scripts/build-notes.sh || echo "appstore  notes not written"
fi

# **LEAVE A BUNDLE THAT CAN ACTUALLY RUN HERE.**
#
# `bundle.sh release` above signs build/GAWP.app with the real Apple
# Distribution identity, and THAT BUNDLE CANNOT LAUNCH ON THIS MACHINE. The
# container at ~/Library/Containers/com.mdeller.gawp carries an ACL naming
# the identity that created it -- the ad-hoc dev signature -- so a
# store-signed binary under the same bundle id does not match it and
# secinitd stops to prompt for consent. Headless, no prompt ever appears, so
# the app hangs in `_libsecinit_appsandbox` with NO OUTPUT, NO WINDOW and no
# error: `--frametest` and `--screenshot` both just time out.
#
# That symptom is indistinguishable from a wedged secinitd daemon, and I
# misdiagnosed it as one twice in one afternoon, killing the daemon and
# wondering why it did not help. The log is where the two separate:
#
#   /usr/bin/log show --last 5m --predicate 'process == "secinitd"' --style compact
#   … binary identity <<SYNV8TWB5Z/com.mdeller.gawp; signer:enterprise>>
#     not in ACL for container … ; prompting
#
# The .pkg is built from a staged COPY, so re-signing the local bundle
# ad-hoc costs nothing and cannot affect what was shipped. One rebuild
# against an afternoon of confusion.
#
# **AND IT MUST BE CALLED WITH THE IDENTITY CLEARED, which is the whole
# defect this comment now exists for.**
#
# `bundle.sh` line 292 is `IDENTITY="${GAWP_SIGN_IDENTITY:--}"`. A release is
# run with `GAWP_SIGN_IDENTITY="Apple Distribution: …"` in the environment, so
# the step above inherited it and re-signed the local bundle FOR THE STORE,
# then printed that it had signed ad-hoc. It exited 0 doing it, so nothing
# complained.
#
# Every release since this step was added therefore left `build/GAWP.app`
# unlaunchable, and the failure mode is the silent one described above: no
# window, no output, no error, every argv instrument timing out. On
# 2026-11-26 that cost a subagent most of an end-to-end interaction review and
# me a false finding -- I reported `--translate` as hanging when what was
# hanging was `_libsecinit_initializer` before `main`.
#
# `env -u` rather than a subshell assignment, because `bundle.sh` also reads
# the installer identity and the profile, and one of three cleared is the same
# bug again.
#
# **AND THE RESULT IS READ, NOT ASSUMED.** A step that reports its intention
# rather than its effect is what hid this for four releases. `codesign` says
# `Signature=adhoc` for an ad-hoc signature and prints `Authority=` lines for
# a real one, so the two are distinguishable from outside.
if [ -z "${GAWP_KEEP_RELEASE_BUNDLE:-}" ]; then
  if env -u GAWP_SIGN_IDENTITY -u GAWP_INSTALLER_IDENTITY -u GAWP_PROFILE \
         ./scripts/bundle.sh >/dev/null 2>&1; then
    # **CAPTURED, THEN MATCHED, because `grep -q` under `pipefail` refuses
    # the thing it was checking.** `grep -q` exits the moment it matches,
    # which closes the pipe; `codesign` then dies of SIGPIPE; `set -o
    # pipefail` reports the pipeline as failed. So this guard refused every
    # correctly ad-hoc bundle on its first CI run, with the signature it was
    # complaining about sitting right there and reading `Signature=adhoc`.
    # One string, read once, matched twice.
    sig=$(codesign -dv --verbose=2 build/GAWP.app 2>&1 || true)
    case "$sig" in
      *"Signature=adhoc"*)
      echo "appstore  build/GAWP.app re-signed ad-hoc so it runs here"
      echo "appstore  (GAWP_KEEP_RELEASE_BUNDLE=1 keeps the store signature)"
      ;;
      *)
      who=$(printf '%s\n' "$sig" | sed -n 's/^Authority=//p' | head -1)
      echo "appstore  REFUSED: build/GAWP.app is signed '$who', not ad-hoc." >&2
      echo "appstore  It will hang in _libsecinit_initializer before main:" >&2
      echo "appstore  no window, no output, and every instrument timing out." >&2
      echo "appstore  The .pkg above is fine; this is the local copy." >&2
      exit 4
      ;;
    esac
  else
    echo "appstore  WARNING: could not restore a runnable build/GAWP.app;" >&2
    echo "appstore  run ./scripts/bundle.sh before launching it." >&2
  fi
fi
