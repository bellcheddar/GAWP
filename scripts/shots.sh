#!/bin/bash
# A real screenshot of the running application, at a size the App Store takes.
#
# `--screenshot` cannot do this: `ImageRenderer` will not draw the Metal
# canvas and paints a prohibition sign where the structure should be. So this
# drives the actual app and photographs its actual window.
#
# Three things make it reproducible rather than a lucky capture:
#   * `--window 1440x900` sets the frame exactly, and the frame is READ BACK
#     before anything is captured, because a window that came up some other
#     size would otherwise be resampled into a store size and the screenshot
#     would be of a shape no user ever sees.
#   * `screencapture -o -l <id>` crops to that window, so no desktop, no
#     other application, and `-o` drops the drop-shadow that would otherwise
#     pad the image past 2880x1800.
#   * the state comes from a `.gawp` script, so each shot is a file that can
#     be read, re-run and corrected rather than a sequence of clicks.
set -eu
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
APP="${GAWP_SHOTS_APP-$ROOT/build/GAWP.app}"
OUT="${GAWP_SHOTS_DIR-$ROOT/screenshots}"
SIZE="${GAWP_SHOTS_SIZE-1440x900}"
PIXELS="${GAWP_SHOTS_PIXELS-2880x1800}"
SETTLE="${GAWP_SHOTS_SETTLE-5}"

# The window must be reachable for the whole capture, and a screen saver
# starting between the launch and the `screencapture` is how a run that was
# working ends as "no GAWP window at all". See `stay-awake.sh`.
. "$(dirname "$0")/stay-awake.sh"
stay_awake_begin 900
say_if_locked || true

[ $# -eq 2 ] || { echo "usage: shots.sh <name> <script.gawp>" >&2; exit 2; }
NAME="$1"; SRC="$2"
[ -f "$SRC" ] || { echo "shots     no script at $SRC" >&2; exit 1; }
[ -d "$APP" ] || { echo "shots     no bundle at $APP" >&2; exit 1; }

# THE HELPER IS BUILT HERE rather than committed as a binary, and its absence
# is an error rather than a skip: without a window id this captures the whole
# desktop and nobody notices until the upload is rejected.
HELPER="${TMPDIR:-/tmp}/gawp-window-frame"
if [ ! -x "$HELPER" ] || [ scripts/window-frame.swift -nt "$HELPER" ]; then
    swiftc -O -o "$HELPER" scripts/window-frame.swift \
        || { echo "shots     cannot build the window-frame helper" >&2; exit 1; }
fi

# THE SCRIPT GOES INTO THE CONTAINER, because the app is sandboxed: a path
# handed to it on the command line is not a user-selected file and it may not
# read one anywhere else.
ID=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' \
     "$APP/Contents/Info.plist")
DATA="$HOME/Library/Containers/$ID/Data"
[ -d "$DATA" ] || { echo "shots     no container at $DATA; run the app once" >&2
                    exit 1; }
cp "$SRC" "$DATA/shots-current.gawp"

pkill -9 -f "$APP/Contents/MacOS/GAWP" 2>/dev/null || true
mkdir -p "$OUT"

# **A RECOVERY NOTICE IS NOT PART OF THE PICTURE.**
#
# The app offers back any session that ended without a save, in a banner
# across the bottom of the window — correct behaviour, and in a screenshot it
# is a notice about a session nobody looking at the picture has ever seen. It
# also makes the shot depend on how the LAST run of this script ended, which
# is the opposite of reproducible.
#
# Moved aside rather than deleted, and put back afterwards, because the file
# may hold work that was never saved: this is a screenshot tool and it has no
# business losing a session to take a prettier picture.
RECOVERY="$DATA/Library/Application Support/GAWP/recovered.gawp"
HELD="${TMPDIR:-/tmp}/gawp-recovered-held.gawp"
if [ -f "$RECOVERY" ]; then
    mv "$RECOVERY" "$HELD"
    trap 'kill -9 $app 2>/dev/null || true
          [ -f "$HELD" ] && mv "$HELD" "$RECOVERY"' EXIT
fi
log="${TMPDIR:-/tmp}/gawp-shots-$NAME.log"
# **`-ApplePersistenceIgnoreState YES`, OR THERE IS NO WINDOW AT ALL.**
#
# Without it the app restores its saved state on launch and never shows a
# window, so this script failed with "no GAWP window at $SIZE points after
# 10 s" and, below that, "(no GAWP window at all)" — which reads like a
# crash or a locked screen and is neither. Every interaction stage in
# `ci.sh` already passes it; this one did not, and so the last real
# screenshot of the application was taken on 2026-11-21.
# **EXTRA ARGUMENTS, so a screenshot can open a tab.** `GAWP_SHOTS_ARGS`
# is appended verbatim. It exists because the six-feature panel's other
# five tabs cannot otherwise be LOOKED AT, and every defect found in that
# panel so far has been one only looking found. The flag sets the same
# `@State` the tab button writes, through the same binding, so what it
# photographs is what a click reaches -- unlike `--storeshot --script`,
# which took a path that never called submit and measured nothing.
# **A SCRIPT THAT NEEDS A FLAG SAYS SO IN ITSELF.**
#
# The store's eighth picture is the help page, which no sentence opens: it
# is a menu item and two links. Its script was EMPTY, so the picture on the
# store had been taken by hand while the file that claims to reproduce it
# said nothing at all -- the one failure this directory exists to prevent.
# `#` is a comment in the grammar (GRAMMAR.md 94), so the file can carry
# what it needs and still parse:
#
#     # shots: --helppage
#
# Read from the script rather than passed in the environment, because an
# environment variable lives in whoever's shell history and the file is
# what gets committed.
FROM_SCRIPT="$(sed -n 's/^#[[:space:]]*shots:[[:space:]]*//p' \
                   "$DATA/shots-current.gawp" | tr '\n' ' ')"
[ -n "$FROM_SCRIPT" ] && echo "shot      the script asks for $FROM_SCRIPT" >&2
# shellcheck disable=SC2086
"$APP/Contents/MacOS/GAWP" -ApplePersistenceIgnoreState YES \
    --window "$SIZE" --open "$DATA/shots-current.gawp" \
    $FROM_SCRIPT ${GAWP_SHOTS_ARGS-} > "$log" 2>&1 &
app=$!
# Keeps whatever the recovery trap above installed, and adds the app to it.
trap 'kill -9 $app 2>/dev/null || true
      [ -n "${HELD:-}" ] && [ -f "$HELD" ] && mv "$HELD" "$RECOVERY"
      stay_awake_end' EXIT

want_w="${SIZE%x*}"; want_h="${SIZE#*x}"
# **THE WINDOW THIS SCRIPT LAUNCHED, not the first one named GAWP.**
#
# `$app` is the pid of the instance started four lines above. Matching on
# the name alone took whichever GAWP window was frontmost, so a run made
# while Marc had the app open captured HIS window: the "before" and "after"
# shots of a defect came back identical because neither was the build being
# tested. The helper prints the owning pid as its last field now.
win=""
for _ in $(seq 1 40); do
    line=$("$HELPER" GAWP 2>/dev/null | awk -v p="$app" '$NF == p' \
           | head -1) || true
    case "$line" in
        *" $want_w $want_h "*) win="${line%% *}"; break ;;
    esac
    sleep 0.25
done
[ -n "$win" ] || {
    echo "shots     no GAWP window at $SIZE points after 10 s." >&2
    echo "          what is on screen:" >&2
    "$HELPER" GAWP >&2 2>/dev/null || echo "          (no GAWP window at all)" >&2
    echo "          the app said:" >&2; sed 's/^/          /' "$log" >&2
    exit 1; }

# **AND THE MARGIN IS ON A DIFFERENT CLOCK.**
#
# `$SETTLE` is about the RENDER converging over about twenty samples. The
# margin's annotation panels are network fetches, and at two seconds the
# screenshots taken while building 71 caught the annotations panel fading
# in UNDER the contacts panel: "interactions" over "annotations", "no
# ligand" over "no structure". That read as "the shipped margin overlaps
# itself" until the same scene, photographed after fourteen seconds, came
# out laid out correctly. The picture was wrong, not the app -- and these
# are the pictures the App Store listing is made from.
#
# **A SLEEP, AND NOT A SIGNAL, after trying the signal.** The app was made
# to print a line when its annotation sources settled and this waited for
# it. The line never arrived within thirty seconds on 1ATP with the
# network up: UniProt neither answered nor hit its own twenty-second
# deadline in that window. Waiting on a signal that does not come is worse
# than sleeping -- it looks like a guarantee and is a hang with a warning
# in it -- so the signal was taken out again rather than left half-wired.
# What is left is honest: a longer wait, only when something was loaded,
# and no claim that the margin is finished when it ends.
if grep -qE '^[[:space:]]*load ' "$DATA/shots-current.gawp" 2>/dev/null; then
  margin_settle="${GAWP_SHOTS_MARGIN_SETTLE-12}"
  echo "shot      waiting ${margin_settle}s for the margin's sources" >&2
  sleep "$margin_settle"
fi

# The render settles over about twenty samples; captured too early it is
# photographed mid-convergence and looks noisy at full size.
#
# **FIVE SECONDS, BECAUSE TWO WAS MEASURED AND IS NOT ENOUGH.** It was two
# for months, from a guess about twenty samples. The settle instrument now
# says what convergence actually costs: 256 samples take 3.74 s on 6VXX and
# a little over a second on 1UBQ. At two seconds the App Store picture
# `02-ligand` came out with a dark band across its sequence panel, a
# transition caught half-finished; the same script at five is clean. The
# figure is also still accumulating at two, which is the noise this comment
# was already about.
sleep "$SETTLE"

png="$OUT/$NAME.png"
screencapture -o -x -l"$win" "$png"

# **A REJECTED CAPTURE IS DELETED, NOT LEFT WHERE A COMMIT WILL FIND IT.**
#
# `shot-check.sh` said *is 1440x900, not 2880x1800* and exited non-zero,
# which is right -- and the 1440x900 PNG stayed in `screenshots/`, which
# is a TRACKED directory holding the App Store images. `git add -A` after
# a failed shot commits a screenshot the script itself just declared
# invalid, at half the required resolution, under the name of a good one.
# Found when the session was locked, so no window could take focus and
# every capture was the wrong size.
#
# The loud failure was already there. What was missing is that the
# failure left no evidence behind that looks like a success.
if ! ./scripts/shot-check.sh "$png" "$PIXELS"; then
  rm -f "$png"
  echo "shot      removed $png: a rejected capture is not a screenshot" >&2
  exit 1
fi

# **A SECOND FRAME, SECONDS LATER, OF A SCENE NOBODY TOUCHED.**
#
# `GAWP_SHOTS_TWICE=<seconds>` captures again after that long and leaves
# the result beside the first. Two photographs of a still figure from ONE
# running app: if they differ, the image is still changing with the camera
# stationary, which is Marc's "shimmers/speckles after movement is
# stopped" expressed as a number rather than an impression.
#
# Relaunching the app twice cannot measure this -- a new process reseeds
# whatever is random, so two runs differ whether or not a single run is
# stable.
if [ -n "${GAWP_SHOTS_TWICE-}" ]; then
  sleep "$GAWP_SHOTS_TWICE"
  screencapture -o -x -l"$win" "$OUT/$NAME-again.png"
  echo "shot      $NAME-again.png taken ${GAWP_SHOTS_TWICE}s later, same window, untouched"
fi
