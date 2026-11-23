#!/bin/bash
# Does the app START?
#
# Every other check in this repository asks about the ARTEFACT: is it signed,
# is it notarized, is the ticket stapled, does Gatekeeper accept it, does it
# survive a zip round-trip. All six passed on a build that hangs in the
# sandbox initialiser and never reaches `main`. Gatekeeper's verdict is about
# whether macOS will ALLOW the program to run. It says nothing about whether
# it runs.
#
# So this stage launches the bundle and asserts the main thread reaches a
# CoreFoundation run loop, which is the first instant at which the app is
# actually alive.
#
# IT CARRIES ITS OWN POSITIVE CONTROL. A launch probe that says "did not
# start" is useless if it cannot distinguish a broken app from a broken probe,
# and this one has to work on a machine where `sample`, `open`, the sandbox
# daemon and the window server are all variables. So it tests TWO bundles: a
# copy under a throwaway identifier that must start, and the real one. If the
# control starts and the real bundle does not, the identifier is the only
# difference between them and the message says so.
set -u
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
APP="${GAWP_LAUNCH_APP-$ROOT/build/GAWP.app}"
ENT="${GAWP_LAUNCH_ENTITLEMENTS-$ROOT/resources/GAWP.entitlements}"
WAIT="${GAWP_LAUNCH_WAIT-12}"       # seconds to allow before calling it stuck

say() { echo "launch    $*"; }
die() { echo "launch    $*" >&2; exit 1; }

[ -d "$APP" ] || die "no bundle at $APP — run scripts/bundle.sh first"
[ -f "$ENT" ] || die "no entitlements at $ENT"
command -v sample >/dev/null 2>&1 || die "sample(1) is missing; the probe cannot read a stack"

# OUTSIDE THE CHECKOUT ON PURPOSE. ~/Documents is iCloud-synced and stamps
# File Provider xattrs on everything, which breaks a re-signature, and a
# sandboxed app launched from a synced tree is one more variable than this
# check needs.
STAGE="$(mktemp -d /tmp/gawp-launch.XXXXXX)"
# EVERY RUN REGISTERS TWO BUNDLES WITH LAUNCHSERVICES, because `open` is what
# starts them, and deleting the directory afterwards leaves the registration
# behind pointing at nothing. Nine such stale GAWP entries had already
# accumulated by hand on 2026-11-21, four of them claiming the same bundle
# identifier at paths that no longer existed. A check that runs on every CI
# pass must not add two more each time, so it unregisters what it registered.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
cleanup() {
    pkill -9 -f "$STAGE" 2>/dev/null
    for tag in control real; do
        [ -d "$STAGE/$tag/GAWP.app" ] || continue
        [ -x "$LSREGISTER" ] && "$LSREGISTER" -u "$STAGE/$tag/GAWP.app" 2>/dev/null
    done
    if [ -n "${GAWP_LAUNCH_KEEP-}" ]; then
        echo "launch    kept $STAGE"
    else
        rm -rf "$STAGE"
    fi
}
trap cleanup EXIT

# `probe <tag> <identifier|keep>` prints: runloop | secinit | nostart | nopid
probe() {
    tag="$1"; want_id="$2"
    dst="$STAGE/$tag/GAWP.app"
    mkdir -p "$STAGE/$tag"
    ditto "$APP" "$dst" || { echo "copyfail"; return; }
    xattr -cr "$dst" 2>/dev/null
    if [ "$want_id" != keep ]; then
        /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $want_id" \
            "$dst/Contents/Info.plist" >/dev/null || { echo "plistfail"; return; }
        # Ad-hoc, because a control has to work with no certificate on the
        # host. A sandboxed ad-hoc app does launch; that is established by
        # this very check passing on the control.
        codesign --force --sign - --identifier "$want_id" --options runtime \
            --entitlements "$ENT" "$dst" >/dev/null 2>&1 \
            || { echo "signfail"; return; }
    fi

    # `pgrep` ON THE EXACT STAGING PATH, which is also what makes this honest.
    # Several bundles on this machine are registered under the real
    # identifier, so LaunchServices could in principle start a different copy
    # than the one named here. Matching the full path means that if it does,
    # no pid is found and the probe reports `nopid` rather than quietly
    # measuring the wrong bundle.
    open -g "$dst" >/dev/null 2>&1
    pid=""
    i=0
    while [ "$i" -lt 40 ]; do
        pid=$(pgrep -f "$STAGE/$tag/GAWP.app/Contents/MacOS/GAWP" | head -1)
        [ -n "$pid" ] && break
        i=$((i + 1)); sleep 0.2
    done
    [ -n "$pid" ] || { echo "nopid"; return; }

    # `sample` IS the wait. It blocks for its duration while sampling, so
    # there is no separate sleep to get wrong, and what comes back is the
    # whole main-thread stack rather than a guess about timing.
    out="$STAGE/$tag.sample"
    sample "$pid" "$WAIT" -file "$out" >/dev/null 2>&1
    kill -9 "$pid" 2>/dev/null

    [ -f "$out" ] || { echo "nosample"; return; }
    # TWO SPELLINGS, and the first version of this read only one.
    # `sample` labels the main thread "DispatchQueue_1: com.apple.main-thread"
    # when the main queue is the only one running on it and "Main Thread
    # DispatchQueue_<multiple>" once the app is properly up. Anchoring on the
    # first spelling alone meant a HEALTHY app matched nothing and was
    # reported as not having started, which is a false negative in the one
    # direction that matters. The control caught it on its first run.
    #
    # It also stops at the next thread header rather than at a blank line,
    # because the main thread's tree contains blank lines of its own.
    main=$(awk '
        /Thread_[0-9]+.*(Main Thread|com\.apple\.main-thread)/ { p = 1; next }
        p && /Thread_[0-9]+/                                     { exit }
        p                                                        { print }
    ' "$out")
    case "$main" in
        *__CFRunLoopRun*|*NSApplicationMain*) echo "runloop" ;;
        *_libsecinit_appsandbox*)             echo "secinit" ;;
        *)                                    echo "nostart" ;;
    esac
}

say "control: a throwaway identifier, same bytes, same entitlements"
control=$(probe control com.mdeller.gawp.launchprobe)
case "$control" in
  runloop) say "control reached the run loop" ;;
  secinit) die "THE PROBE ITSELF IS UNUSABLE: even a throwaway identifier hangs
          in the sandbox initialiser, so this machine cannot start any
          sandboxed app right now and nothing can be concluded about GAWP.
          Log out and back in, or reboot, and try again. `launchctl
          kickstart` cannot restart it: SIP refuses that while enabled." ;;
  *)       die "the control did not start ($control), so the probe cannot tell
          a broken app from a broken probe. Nothing is concluded." ;;
esac

real_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")
say "real: $real_id"
real=$(probe real keep)
case "$real" in
  runloop) say "the app starts: main thread reached a CoreFoundation run loop" ;;
  secinit) die "THE APP DOES NOT START. Its main thread is stuck in
          _libsecinit_appsandbox and never reaches main, so no window is ever
          created. The control with identifier com.mdeller.gawp.launchprobe
          started from the SAME BYTES, so the bundle is sound and the
          difference is the identifier '$real_id', whose sandbox
          initialisation this machine's secinitd is not answering.
          KILL THE DAEMON: \`pkill -9 -f secinitd\`. It runs as YOU, not as
          root, so no sudo is needed, and launchd restarts it immediately;
          the next launch succeeds. This message used to say to log out or
          reboot, which works and is far more disruptive than the problem
          deserves -- measured on 2026-11-23, a SIGKILL cleared it in under
          a second. SIGTERM is ignored, so -9 is not impatience.
          \`launchctl kickstart -k user/\$UID/com.apple.secinitd\` does NOT
          work: SIP refuses it with "Operation not permitted while System
          Integrity Protection is engaged". If killing it twice still fails,
          remove the container at ~/Library/Containers/$real_id and try once
          more. Until then every artefact built under this identifier will
          pass codesign, notarization and Gatekeeper and still not open." ;;
  *)       keep="$ROOT/build/launch-failure.sample"
           cp "$STAGE/real.sample" "$keep" 2>/dev/null
           die "THE APP DOES NOT START ($real), and the control did, so the
          bundle is at fault rather than the host. Its main-thread stack is
          copied to build/launch-failure.sample, because the staging
          directory this ran in is deleted on exit and a message pointing
          into it would name a file that no longer exists." ;;
esac
