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
swift build -c "$CONFIG" --product GAWPApp
BIN=".build/$CONFIG/GAWPApp"
APP="build/GAWP.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/GAWP"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>GAWP</string>
  <key>CFBundleDisplayName</key><string>GAWP</string>
  <key>CFBundleIdentifier</key><string>app.gawp.viewer</string>
  <key>CFBundleExecutable</key><string>GAWP</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <!-- A regular app: it owns a window and appears in the Dock. Without this
       the executable runs as a background process and never shows a window. -->
  <key>LSUIElement</key><false/>
  <key>NSHighResolutionCapable</key><true/>
  <!-- §7.2: two palettes, designed independently, so the app follows the
       system appearance rather than forcing one. -->
  <key>NSRequiresAquaSystemAppearance</key><false/>
</dict>
</plist>
PLIST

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
cp -R fixtures/cif "$APP/Contents/Resources/fixtures/" 2>/dev/null || true

xattr -cr "$APP" 2>/dev/null || true

# Ad-hoc signature. Enough for the window server and for running locally; a
# distribution build needs a real identity, which is the user's decision.
if codesign --force --sign - "$APP" 2>/dev/null; then
  codesign --verify --strict "$APP" 2>/dev/null \
    && echo "signed (ad-hoc) and verified"
else
  echo "note: ad-hoc signing failed; the app will still run locally" >&2
fi

echo "built $APP"
