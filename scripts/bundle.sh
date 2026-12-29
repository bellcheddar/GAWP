#!/usr/bin/env bash
# Package GAWPApp as a real .app bundle.
#
# A bare SwiftUI executable runs but does not register with the window server:
# it has no Info.plist, so macOS treats it as a background process and never
# gives it a window. `INTERFACE.md`'s v1 is an application someone double-clicks,
# and an executable that cannot show a window is not that — which only became
# visible when G4 asked for the Python-tells checklist to be re-run "against the
# real app" and there was no window to look at.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

CONFIG="${1:-release}"

# VERSION and BUILD_NUMBER are env-settable because the App Store demands it.
# CFBundleVersion must be UNIQUE AND INCREASING across every upload for a given
# CFBundleShortVersionString: App Store Connect rejects a second build numbered
# 1 with "The bundle version must be higher than the previously uploaded
# version", and the build is gone — you cannot re-upload the same number even
# after deleting it. Hard-coding 1 therefore works exactly once, and the second
# TestFlight build of the same marketing version is a dead end discovered at
# upload time rather than build time.
#
# Defaults are the previous literals, so a plain `./scripts/bundle.sh` is
# unchanged and CI keeps its reproducible bundle.
#
# `${VAR-default}` and NOT `${VAR:-default}`: the colon form substitutes the
# default for an EMPTY value as well as an unset one, so `GAWP_BUILD_NUMBER=`
# from a CI variable that failed to interpolate would silently build build 1
# and the guard below could never see it. Unset means "the default"; empty
# means "something upstream went wrong", and those are different answers.
# **ONE PLACE DECIDES BOTH NUMBERS.** `version.sh` derives the marketing
# version from the build number — Marc's decision of 2026-11-25, "let's
# incorporate the build number into the version number, for example this one
# will be 1.34" — and carries the validation that used to be duplicated here
# and in `appstore.sh`. Two copies of a guard is one copy that gets fixed.
. "$(dirname "$0")/version.sh"
swift build -c "$CONFIG" --product GAWPApp
BIN=".build/$CONFIG/GAWPApp"
APP="build/GAWP.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/GAWP"

# **RDKIT TRAVELS WITH THE APP.**
#
# `CRDKitShim` links the vendored dylibs, and the binary looks for them at
# `@executable_path/../Frameworks` first (see `Package.swift`). Without this
# copy the app builds, the tests pass, and the app will not launch outside
# this repository — the exact shape of defect BENCHMARKS records as "built
# but not wired", found by a reader rather than a gate.
#
# No `install_name_tool`: these dylibs already name themselves and each
# other `@rpath/...`. `Vendor/rdkit/README.md` says where they came from.
RDKIT_LIB="Vendor/rdkit/lib"
if [ -d "$RDKIT_LIB" ]; then
  mkdir -p "$APP/Contents/Frameworks"
  # -a to carry the symlinks as symlinks: the unversioned names are what
  # the linker resolved, the versioned ones are what the loader asks for,
  # and copying both as files would double eight megabytes for nothing.
  cp -a "$RDKIT_LIB"/*.dylib "$APP/Contents/Frameworks/"
  # **AND THE EXTENDED ATTRIBUTES COME OFF.** `cp -a` carries them, these
  # files arrived through another tool's package cache, and `codesign
  # --verify --strict` then refuses the whole bundle with "resource fork,
  # Finder information, or similar detritus not allowed" — naming the
  # bundle and not the file. BENCHMARKS records the same sentence from
  # iCloud on .build.
  xattr -cr "$APP/Contents/Frameworks" 2>/dev/null || true
  rdkit_count=$(find "$APP/Contents/Frameworks" -name '*.dylib' -type f \
                | wc -l | tr -d ' ')
  echo "bundle    $rdkit_count RDKit dylib(s) in Contents/Frameworks"
  mkdir -p "$APP/Contents/Resources/licences"
  cp Vendor/rdkit/LICENSE-RDKit.txt Vendor/rdkit/LICENSE-Boost.txt \
     "$APP/Contents/Resources/licences/" 2>/dev/null || true
else
  echo "bundle    REFUSED: $RDKIT_LIB is missing, so the app would build" >&2
  echo "bundle    and then fail to launch. See Vendor/rdkit/README.md." >&2
  exit 1
fi

# **THE DELIMITER IS QUOTED AND THE TWO VALUES ARE SUBSTITUTED BY `sed`.**
# It was `<<PLIST`, unquoted, which is command substitution as well as
# variable substitution — and the plist below is full of prose comments that
# quote identifiers in backticks. Every build therefore RAN them:
#
#     ./scripts/bundle.sh: line 60: GAWPMigrate: command not found
#     ./scripts/bundle.sh: line 60: DCDReader: command not found
#
# and, because command substitution replaces the text with the command's
# output, every backticked word was DELETED from the comment that explains
# it. `grep -c Package.swift build/GAWP.app/Contents/Info.plist` returned 0.
#
# Harmless while the words are not commands, and not harmless at all the
# first time one is: a comment mentioning `date` would inject a date into the
# XML, and one mentioning a command that prints `-->` would end the comment
# early and corrupt the plist. The quoted delimiter removes the whole class.
# Two placeholders cost one `sed`; a shell that evaluates documentation costs
# a build you cannot explain.
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>GAWP</string>
  <key>CFBundleDisplayName</key><string>GAWP</string>
  <key>CFBundleIdentifier</key><string>com.mdeller.gawp</string>
  <key>CFBundleExecutable</key><string>GAWP</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>__GAWP_VERSION__</string>
  <key>CFBundleVersion</key><string>__GAWP_BUILD_NUMBER__</string>
  <!-- **MUST MATCH `Package.swift`'s platform.** It said 14.0 while the
       binary was built for macOS 26 and strongly linked FoundationModels,
       which means the installer would have let a macOS 14 machine install
       an app that cannot launch. `MinimumSystemTests` now fails if the two
       drift again. -->
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <!-- A regular app: it owns a window and appears in the Dock. Without this
       the executable runs as a background process and never shows a window. -->
  <key>LSUIElement</key><false/>
  <key>NSHighResolutionCapable</key><true/>
  <!-- §7.2: two palettes, designed independently, so the app follows the
       system appearance rather than forcing one. -->
  <key>NSRequiresAquaSystemAppearance</key><false/>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.education</string>
  <!-- EVERY App Store UPLOAD ASKS THIS, AND IT IS ANSWERABLE IN ADVANCE.
       Without the key, App Store Connect blocks each build on an export
       compliance questionnaire that has to be answered by hand before the
       build can be submitted — a manual step on every upload, including every
       TestFlight build a tester is waiting for.

       `false` is the truthful answer, and it is truthful for a specific
       reason rather than by default: GAWP has NO network entitlement at all,
       so it cannot make a connection to encrypt. It uses no cryptography of
       its own. There is nothing here that is exempt — there is nothing
       here. -->
  <key>ITSAppUsesNonExemptEncryption</key><false/>
  <key>NSHumanReadableCopyright</key><string>GAWP. Figures you can regenerate.</string>
  <!-- DOCUMENT TYPES, so a structure or a script opens in GAWP.
       The structures are VIEWER role, not Editor: GAWP never writes a
       coordinate file, which is §1's "nothing changes state without a script
       line" at the filesystem level. The script is the editable artefact and
       the only thing GAWP claims to own. -->
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Macromolecular structure</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <!-- `pdb` and `ent` added when the PDB reader landed. The Info.plist
           is a PROMISE TO THE FINDER: an extension here makes GAWP offer to
           open those files, so it must match StructureFile.readableExtensions
           exactly. It claimed `.cif` before any handler existed once; the
           opposite mistake -- a reader the Finder does not know about -- is
           what this line is being changed to avoid. -->
      <key>CFBundleTypeExtensions</key>
      <array><string>cif</string><string>mmcif</string><string>bcif</string><string>pdb</string><string>ent</string></array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key><string>GAWP script</string>
      <key>CFBundleTypeRole</key><string>Editor</string>
      <key>LSHandlerRank</key><string>Owner</string>
      <key>CFBundleTypeExtensions</key><array><string>gawp</string></array>
    </dict>
    <!-- DENSITY MAPS. Declared only now that `MapFile` can read them:
         claiming a type the app cannot honour is a false statement made to
         the operating system, which is the defect the structure types
         already carried once. `Alternate` rather than `Owner` because
         CCP4 and the rest are shared formats and GAWP does not own them. -->
    <!-- PyMOL SCRIPTS. Declared only now that the app links `GAWPMigrate`
         and can translate one: the CLI has converted `.pml` since Phase 3
         and the app did not link the target at all, so the binary with the
         File menu could not open the format its users already have
         thousands of. `Alternate` because PyMOL owns the extension. -->
    <dict>
      <key>CFBundleTypeName</key><string>PyMOL or ChimeraX script</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>CFBundleTypeExtensions</key>
      <array><string>pml</string><string>cxc</string></array>
    </dict>
    <!-- TRAJECTORIES. Declared now that `DCDReader` can read one and the
         app knows to APPLY it to the loaded structure rather than open it.
         `Alternate` because CHARMM and NAMD own the extension. -->
    <dict>
      <key>CFBundleTypeName</key><string>Trajectory</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>CFBundleTypeExtensions</key><array><string>dcd</string></array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key><string>Density map</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>CFBundleTypeExtensions</key>
      <array><string>ccp4</string><string>map</string><string>mrc</string><string>mtz</string></array>
    </dict>
  </array>
</dict>
</plist>
PLIST

# The two values the plist genuinely needs, put in after the fact so the
# heredoc itself can stay literal. `|` as the delimiter because a version
# cannot contain one, and both are validated above as digits and dots.
sed -i '' -e "s|__GAWP_VERSION__|$VERSION|" \
          -e "s|__GAWP_BUILD_NUMBER__|$BUILD_NUMBER|" \
          "$APP/Contents/Info.plist"

# STRIP EXTENDED ATTRIBUTES BEFORE SIGNING.
#
# This repository lives under ~/Documents, which iCloud Drive syncs, so every
# file it touches acquires `com.apple.FinderInfo` and
# `com.apple.fileprovider.fpfs#P`. codesign refuses outright:
#
#   build/GAWP.app: resource fork, Finder information, or similar detritus
#                   not allowed
#
# BENCHMARKS.md already records iCloud breaking codesign on `.build`; the same
# cause reached the app bundle the moment there was one. Stripped rather than
# worked around, because an unsigned bundle is a different artifact from a
# signed one and the difference should not depend on whether a sync daemon got
# there first.
# THE APP MUST BE SELF-CONTAINED. It resolved fixtures against the working
# directory, so a double-clicked GAWP.app (cwd `/`) loaded nothing at all.
# Reference structures ship inside the bundle; the working directory is still
# searched afterwards so a checkout's uncommitted fixtures still work.
mkdir -p "$APP/Contents/Resources/fixtures"
# AND THIS COPY FAILS LOUDLY TOO. `|| true` here meant a bundle built with no
# reference structures at all would report success, and the app would then
# launch and find nothing — the "empty viewport" failure LocateTests was
# written for, reintroduced one layer further down where that test cannot see
# it: it reads the SCRIPT for this line, which proves the line exists, not
# that the copy worked.
if [ ! -d fixtures/cif ]; then
  echo "error: fixtures/cif is missing; the bundle ships reference structures" >&2
  exit 1
fi
cp -R fixtures/cif "$APP/Contents/Resources/fixtures/"
# **AND THE PDB FIXTURE**, loudly, for the same reason.
#
# The app gained a legacy-PDB reader and shipped no PDB file, so the one
# format a crystallographer is likeliest to have on disk had nothing in the
# bundle to demonstrate it -- and the parity corpus for PDB could not run at
# all, because the sandboxed app may read only its own container and the
# fixture lived in the checkout.
#
# **THE EXAMPLES, NOT THE DIRECTORY.** `cp -R fixtures/pdb` shipped all 111
# files in it, and only two are PDB files: `fixtures/pdb` holds 109 `.cif`
# files besides, a corpus the TESTS read out of the checkout and the product
# has never needed. That was 64.8 MB of a 104 MB install, ten structures
# shipped twice over (they are in `fixtures/cif` as well), and the reason
# TestFlight reported build 1.99 at 105.9 MB against a 27.6 MB download.
#
# Marc, 2026-12-29: *"why is build 1.99 105.9MB on testflight?"* and then
# *"trim the bundle as long as we dont need them for testing"*. Nothing
# needs them: every accession the parity corpora load (1atp, 1ubi, 1ubq,
# 1ubq.pdb) and every one the app-level checks open (1atp, 1bna, 1hho,
# 1ubq, 7rpz) is in `fixtures/cif` or is one of the two below, and the
# tests that name the other 109 resolve them from `#filePath` — the
# checkout — never from `Bundle.main`.
if [ ! -d fixtures/pdb ]; then
  echo "error: fixtures/pdb is missing; the app reads legacy PDB and ships an example" >&2
  exit 1
fi
mkdir -p "$APP/Contents/Resources/fixtures/pdb"
for f in fixtures/pdb/*.pdb; do
  [ -f "$f" ] || continue
  cp "$f" "$APP/Contents/Resources/fixtures/pdb/"
done
# LOUDLY, like every other copy here: an empty glob above would leave the
# legacy reader with nothing to demonstrate and the PDB parity corpus with
# nothing to run on, and `cp` in a loop cannot fail the script by itself.
pdbs=$(ls "$APP/Contents/Resources/fixtures/pdb"/*.pdb 2>/dev/null | wc -l | tr -d ' ')
if [ "$pdbs" -lt 1 ]; then
  echo "error: no .pdb example reached the bundle" >&2
  exit 1
fi
shipped=$(ls "$APP/Contents/Resources/fixtures/cif" | wc -l | tr -d ' ')
if [ "$shipped" -lt 1 ]; then
  echo "error: no reference structures reached the bundle" >&2
  exit 1
fi
# **THE DEPOSITED MAPS FOR THE BUILT-IN EXAMPLES.**
#
# Marc, 2026-12-29: *"Keep the built-in examples with the electron density
# data so they load faster."* 13.5 MB for the six 2mFo-DFc maps (the
# difference maps do not ship: with both of an entry local the 1ATP
# interaction stage ran 175 s against a 180 s hang detector, and 130 s
# with the main map alone), against a map
# that otherwise runs to seconds of download on first use -- and the app
# reads these before it builds a network policy at all, so Density on a
# built-in works air-gapped. Only `deposited/` ships: the rest of
# `fixtures/maps` is test apparatus (a synthetic MTZ and a calculated
# control map) that the product has no use for.
if [ ! -d fixtures/maps/deposited ]; then
  echo "error: fixtures/maps/deposited is missing; the bundle ships the" >&2
  echo "       built-in examples' electron density" >&2
  exit 1
fi
mkdir -p "$APP/Contents/Resources/fixtures/maps"
cp -R fixtures/maps/deposited "$APP/Contents/Resources/fixtures/maps/"
maps=$(ls "$APP/Contents/Resources/fixtures/maps/deposited"/*.ccp4 2>/dev/null \
       | wc -l | tr -d ' ')
if [ "$maps" -lt 1 ]; then
  echo "error: no deposited map reached the bundle" >&2
  exit 1
fi

# THE DEMO SCRIPT, for the same reason the structures ship.
#
# The app declares itself the OWNER of `.gawp` in Info.plist — the highest
# LaunchServices rank, which makes it the default handler for its own format
# — and a sandboxed app reaches only its container and what the user picked.
# So a script a tester can open without first writing one has to be inside
# the bundle, or the claim to own the format is one they cannot exercise.
if [ ! -f fixtures/demo.gawp ]; then
  echo "error: fixtures/demo.gawp is missing; the bundle ships a demo" >&2
  exit 1
fi
cp fixtures/demo.gawp "$APP/Contents/Resources/fixtures/"
test -f "$APP/Contents/Resources/fixtures/demo.gawp" || {
  echo "error: the demo script did not reach the bundle" >&2; exit 1; }

# THE PRIVACY MANIFEST IS REQUIRED FOR THE APP STORE, and in GAWP's case it is
# also just true: nothing collected, nothing tracked, no network entitlement.
# THESE COPIES MUST FAIL WHEN THE FILE IS MISSING.
#
# Both ended in `|| true`, and `resources/AppIcon.icns` did not exist — so
# GAWP shipped with the generic placeholder icon while `CFBundleIconFile`
# declared `AppIcon`, and the bundle step said nothing. A copy that cannot
# fail is a guard that cannot fail: it reports success for the one condition
# it was put there to catch.
#
# App Review rejects an app with no icon, and a tester sees an unfinished
# program, so the quiet version of this failure is the expensive one.
# STYLE SHEETS SHIP WITH THE APP, or `use the Elora style` cannot work from
# it: a shipped app's working directory is `/`, and `StyleSheetStore` searches
# the working directory first and the bundle second. LocateTests records the
# same failure for fixtures — "it loaded nothing unless launched from the
# project root".
if [ -d styles ]; then
  mkdir -p "$APP/Contents/Resources/styles"
  cp styles/*.json "$APP/Contents/Resources/styles/" 2>/dev/null || true
fi

for required in resources/PrivacyInfo.xcprivacy resources/AppIcon.icns; do
  if [ ! -f "$required" ]; then
    echo "error: $required is missing; Info.plist declares it" >&2
    echo "  run: swift scripts/make-icon.swift && \\" >&2
    echo "       iconutil -c icns build/AppIcon.iconset -o resources/AppIcon.icns" >&2
    exit 1
  fi
  cp "$required" "$APP/Contents/Resources/"
done

xattr -cr "$APP" 2>/dev/null || true

# SIGNED WITH THE SANDBOX ENTITLEMENTS AND THE HARDENED RUNTIME.
#
# The Mac App Store requires both, and requiring them locally too means the
# sandbox is exercised on every build rather than discovered at submission —
# an app that works unsandboxed and breaks sandboxed is the classic way to
# find out too late.
#
# The entitlements are deliberately short. App Sandbox, and read-write access
# to files THE USER PICKS, because GAWP opens structures and writes figures.
# No network entitlement at all: `DATASOURCES.md` requires the app to open and
# work fully with the network off, the app has no URLSession and no Fetcher,
# and anything remote belongs to the CLI's audited path with its egress
# ledger. Asking for an entitlement the code cannot use is both bad practice
# and something App Review notices.
#
# GAWP_SIGN_IDENTITY picks a real identity for a distribution build; without
# one this is ad-hoc, which the window server accepts and which is all a local
# build needs. A Developer ID or App Store identity requires an Apple
# Developer account, which is Marc's to set up — see BUILD.md §6 condition 5.
IDENTITY="${GAWP_SIGN_IDENTITY:--}"
# Overridable so the ad-hoc signing failure below can be TESTED by pointing it
# at a malformed file. `appstore.sh` does the same with the same reasoning: a
# guard whose failure path cannot be reached from outside is a guard nobody has
# run, and this one printed four words and threw away codesign's reason.
ENT="${GAWP_ENTITLEMENTS-resources/GAWP.entitlements}"

# A SIGNED SANDBOXED APP MUST BE LAUNCHED THROUGH LaunchServices.
#
# Measured: with a Developer ID, running the binary directly hangs forever in
# `_libsecinit_appsandbox` waiting on `secinitd` to create its container —
# sampled, and the stack ends in `_xpc_pipe_mach_msg`. `open build/GAWP.app`
# starts it fine. Ad-hoc signing does not enforce the container, which is why
# every local build has run from the command line until now.
#
# So the two builds are for two purposes and CI keeps the ad-hoc one:
#
#   ./scripts/bundle.sh                      ad-hoc; runs from a terminal;
#                                            what `--frametest` needs
#   GAWP_SIGN_IDENTITY=… ./scripts/bundle.sh Developer ID; for distribution;
#                                            launch with `open`
#
# A REAL IDENTITY CANNOT SIGN INSIDE iCloud DRIVE.
#
# This repository lives under ~/Documents, which is iCloud-synced, and iCloud
# stamps every item with `com.apple.fileprovider.fpfs#P` and
# `com.apple.FinderInfo`. `codesign` refuses them outright:
#
#     build/GAWP.app: resource fork, Finder information, or similar
#                     detritus not allowed
#
# `xattr -cr` does not help — measured: the attributes are back before the
# next command runs, because the File Provider re-applies them. Ad-hoc signing
# tolerates them, which is why every local build has worked and why this only
# appeared the first time a Developer ID was used.
#
# So a real identity signs in a staging copy outside the synced tree and the
# signed bundle is copied back. The signature survives the copy — verified
# strict afterwards, in place.
# **NESTED CODE IS SIGNED FIRST, AND FROM THE INSIDE OUT.**
#
# The RDKit dylibs arrive unsigned — they were built by somebody else's
# toolchain — and `codesign --verify --strict` on the app then says "code
# object is not signed at all" and names one of them. The outer signature
# cannot cover them retrospectively: a bundle is signed after its contents,
# or not validly at all.
#
# The same identity as the app, whatever that is: ad-hoc for a local build,
# Marc's distribution certificate for a store one. Entitlements belong to
# the executable and not to a library, so they are not passed here.
if [ -d "$APP/Contents/Frameworks" ]; then
  signed_libs=0
  for lib in "$APP/Contents/Frameworks"/*.dylib; do
    # `-f` follows a symlink, so the unversioned names matched too and
    # every library was signed twice. `-L` is the question being asked.
    { [ -f "$lib" ] && [ ! -L "$lib" ]; } || continue
    # **NO `--options runtime` HERE.** The hardened runtime is a property
    # of the PROCESS, set on the executable. Setting it on a library makes
    # the loader apply library validation to it, and an ad-hoc signature
    # has no Team ID to match the process's, so dyld refuses it:
    #
    #     mapping process and mapped file (non-platform) have different
    #     Team IDs
    #
    # — with the library sitting right there in Frameworks, found and
    # rejected. A store build signs both with Marc's certificate and would
    # never have shown this; the local build is the one that catches it.
    # **A TIMESTAMP FOR A REAL IDENTITY, AND NOT FOR AD-HOC.**
    #
    # This was `--timestamp=none` unconditionally, which is right for
    # ad-hoc — there is no certificate to timestamp against, and the flag
    # saves 22 round trips to Apple on every local build — and fatal for
    # Developer ID. The notary service refuses a nested binary without a
    # secure timestamp: *"The signature does not include a secure
    # timestamp"*, once per dylib, 22 errors and status Invalid.
    #
    # **IT WAS INVISIBLE FOR TWO BUILDS.** RDKit was vendored in build 70
    # and nothing had been notarized since 2026-11-21, so the only path
    # that cares about this had not run since before the dylibs existed.
    # The store path does not care — it signs the same libraries with
    # Apple Distribution and uploads fine — so a green gate, a validated
    # package and a successful store delivery all said nothing about it.
    # `BENCHMARKS.md` already had the shape of this written down: a
    # release-only dependency is untested between releases.
    if [ "$IDENTITY" = "-" ]; then ts=(--timestamp=none); else ts=(--timestamp); fi
    if codesign --force "${ts[@]}" \
                --sign "$IDENTITY" "$lib" >/dev/null 2>&1; then
      signed_libs=$((signed_libs + 1))
    else
      echo "error: could not sign $(basename "$lib")" >&2
      exit 1
    fi
  done
  echo "bundle    $signed_libs dylib(s) signed with ${IDENTITY}"
fi

if [ "$IDENTITY" != "-" ]; then
  STAGE="${TMPDIR:-/tmp}/gawp-codesign.$$"
  rm -rf "$STAGE"; mkdir -p "$STAGE"
  cp -R "$APP" "$STAGE/" || exit 1
  xattr -cr "$STAGE/$(basename "$APP")" 2>/dev/null || true
  if ! codesign --force --options runtime --entitlements "$ENT" \
                --sign "$IDENTITY" "$STAGE/$(basename "$APP")"; then
    echo "error: signing with '$IDENTITY' failed" >&2
    rm -rf "$STAGE"
    exit 1
  fi
  # VERIFIED WHERE IT WAS SIGNED, AND THE ARTIFACT LEAVES FROM THERE.
  #
  # The comment above said "the signature survives the copy — verified
  # strict afterwards, in place". Measured 2026-11-20: it does not. Copying
  # the signed bundle back into the iCloud-synced tree re-stamps
  # `com.apple.FinderInfo` and `com.apple.fileprovider.fpfs#P`, and
  # `codesign --verify --strict` then refuses it as "resource fork, Finder
  # information, or similar detritus". The staging dance avoided the problem
  # for signing and walked straight back into it for the copy home.
  #
  # So the thing that goes to Apple is zipped from the staging copy, which
  # has never been inside the synced tree. `build/GAWP.app` is still written
  # for local running and still carries the stamps; that is fine for `open`
  # and is NOT the artifact to ship.
  if ! codesign --verify --strict "$STAGE/$(basename "$APP")"; then
    echo "error: the signed bundle does not verify strict" >&2
    rm -rf "$STAGE"
    exit 1
  fi
  DIST="${GAWP_DIST_DIR:-${TMPDIR:-/tmp}}"
  mkdir -p "$DIST"
  ZIP="$DIST/GAWP-notarize.zip"
  rm -f "$ZIP"
  # ditto, not zip: `zip` does not preserve the symlinks and extended
  # attributes a signed bundle needs, and notarytool rejects the result.
  if ! /usr/bin/ditto -c -k --keepParent \
       "$STAGE/$(basename "$APP")" "$ZIP"; then
    echo "error: could not archive the signed bundle" >&2
    rm -rf "$STAGE"; exit 1
  fi
  echo "notarize  $ZIP"
  rm -rf "$APP"
  cp -R "$STAGE/$(basename "$APP")" "$APP" || exit 1
  rm -rf "$STAGE"
fi

# ERRORS ARE NOT SWALLOWED, AND THIS TIME THE CODE AGREES WITH THE COMMENT.
#
# The comment said errors are not swallowed. The line below it ended in
# `2>/dev/null`, so a failure printed "error: ad-hoc signing failed" and
# nothing else, which is four words and no cause. CI hit it on 2026-11-22 and
# the reason had to be recovered by running codesign by hand.
#
# TWO SEPARATE DEFECTS, both fixed here:
#
# 1. The cause. iCloud stamps `com.apple.FinderInfo` and
#    `com.apple.fileprovider.fpfs#P` on anything inside Documents, and
#    codesign refuses a bundle carrying them: "resource fork, Finder
#    information, or similar detritus not allowed". The real-identity path
#    above dodges this by signing a staging copy outside the synced tree.
#    This path signs in place, so it has to clear them first. It is a RACE:
#    the same command succeeded by hand an hour before CI failed on it, which
#    is why it went unnoticed.
# 2. The message. codesign's stderr is captured and printed, indented, rather
#    than discarded.
if [ "$IDENTITY" = "-" ]; then
  # SIGNED OUTSIDE THE SYNCED TREE, like the real-identity path above.
  #
  # Clearing the xattrs in place and signing in place was a NARROWER RACE,
  # not a fix: iCloud re-stamps `com.apple.fileprovider.fpfs#P` whenever it
  # likes, including between the `xattr -cr` and the `codesign` on the next
  # line. Measured twice on 2026-11-22, once in CI and once by hand, with the
  # same command succeeding on retry — which is what a race looks like and
  # why the first fix read as working.
  #
  # Signing a copy in TMPDIR cannot race, because nothing syncs TMPDIR. The
  # signed bundle is copied back for local running; the copy re-stamps, which
  # is why the verification below separates "the signature is bad" from "the
  # directory is stamped" and says which.
  stage="${TMPDIR:-/tmp}/gawp-adhoc.$$"
  rm -rf "$stage"; mkdir -p "$stage"
  cp -R "$APP" "$stage/" || exit 1
  staged="$stage/$(basename "$APP")"
  xattr -cr "$staged" 2>/dev/null || true
  sign_log="${TMPDIR:-/tmp}/gawp-adhoc-sign.$$.log"
  if ! codesign --force --options runtime --entitlements "$ENT" \
                --sign "$IDENTITY" "$staged" > "$sign_log" 2>&1; then
    echo "error: ad-hoc signing failed" >&2
    sed 's/^/       /' "$sign_log" >&2
    rm -rf "$stage"; rm -f "$sign_log"
    exit 1
  fi
  rm -f "$sign_log"
  rm -rf "$APP"
  cp -R "$staged" "$APP" || exit 1
  rm -rf "$stage"
fi
# A FAILED VERIFICATION IS AN ERROR, NOT A NOTE.
#
# This printed "note: signing failed; the app will still run locally" and
# then "built build/GAWP.app", and exited 0. A bundle that does not verify
# is not a bundle anyone can ship, and a script that reports success over one
# is the silent failure this project refuses — in the step whose whole job is
# to make the app trustworthy, under a comment two lines up claiming errors
# are not swallowed. They were, one branch over.
#
# The real-identity path has already verified its staging copy and exited
# non-zero if that failed, so this covers the ad-hoc path and the in-tree
# copy. Inside iCloud the copy carries File Provider xattrs that strict mode
# refuses; that is reported as what it is rather than as a signing failure,
# because the signature is fine and the directory is not.
# WHICH FAILED: THE SIGNATURE, OR THE DIRECTORY?
#
# The first version of this made any strict failure fatal and guarded the
# iCloud case only on the real-identity branch — so CI's ad-hoc bundle, which
# sits in the same synced directory, started failing the build on an
# environmental condition. Turning a swallowed error into a fatal one is only
# an improvement if it fails for the right reason.
#
# `--strict` refuses a bundle carrying File Provider xattrs whatever is wrong
# or right about its signature, so the two are separated by asking: does it
# verify WITHOUT --strict? If yes, the signature is sound and the directory is
# the problem — said plainly, because it is not something a build can fix and
# `open` does not care. If no, the signature is broken and the build stops.
WHO="$IDENTITY"
[ "$IDENTITY" = "-" ] && WHO="ad-hoc"
if codesign --verify --strict "$APP" 2>/dev/null; then
  echo "signed ($WHO, sandboxed, hardened runtime) and verified"
elif codesign --verify "$APP" 2>/dev/null; then
  echo "signed ($WHO, sandboxed, hardened runtime) and verified, not strict"
  echo "note: $APP is in an iCloud-synced directory, which stamps it with" >&2
  echo "      File Provider xattrs that --strict refuses. The signature" >&2
  echo "      itself verifies; the artifact to ship is the archive above," >&2
  echo "      which is cut before the copy and never enters the tree." >&2
else
  echo "error: the bundle does not verify; it is not signed and not shippable" >&2
  exit 1
fi

echo "built $APP"
