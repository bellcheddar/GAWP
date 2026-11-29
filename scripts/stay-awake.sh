#!/usr/bin/env bash
# Keep the session awake for the length of a long run. SOURCED, not run:
#
#     . "$(dirname "$0")/stay-awake.sh"
#     stay_awake_begin 14400
#     trap stay_awake_end EXIT
#
# **`caffeinate -dimsu <command>` DOES NOT DO THIS, AND THAT IS WHY EVERY
# LONG RUN ENDED BEHIND THE LOGIN WINDOW.**
#
# From `man caffeinate`, both halves of the trap:
#
#     -u  Create an assertion to declare that user is active. ... If a
#         timeout is not specified with '-t' option, then this assertion is
#         taken with a default of 5 second timeout.
#
#     -t  Specifies the timeout value in seconds ... Timeout value is not
#         used when an utility is invoked with this command.
#
# So `caffeinate -dimsu ./scripts/ci.sh` holds "the display must not sleep"
# for the whole gate and holds "the user is active" for FIVE SECONDS. The
# screen stays lit and the session looks idle, so the screen saver starts on
# its own timer, and with a password required that is a locked session. The
# gate then reaches its interaction stage, finds `loginwindow` frontmost, and
# reports COULD NOT MEASURE — on every unattended run, which is most of them.
#
# Adding `-t` to that command line would change nothing: the man page says
# the timeout is ignored when a utility is given. The assertion has to be
# taken SEPARATELY, with no utility, so `-t` is honoured.
#
# What this does NOT do is unlock a session that is already locked. That
# needs the password, which is Marc's and stays Marc's. It stops the lock
# happening in the first place, which is the whole of the problem.

# Hold "the user is active" for `seconds` (default four hours), and dismiss a
# screen saver that is merely running. Sets `STAY_AWAKE_PID`.
stay_awake_begin() {
    local seconds="${1:-14400}"
    # A saver that has started but not locked is simply dismissed. If it HAS
    # locked, this changes nothing and nothing pretends otherwise.
    pkill -x ScreenSaverEngine 2>/dev/null || true
    caffeinate -u -t "$seconds" >/dev/null 2>&1 &
    STAY_AWAKE_PID=$!
    export STAY_AWAKE_PID
}

stay_awake_end() {
    if [ -n "${STAY_AWAKE_PID:-}" ]; then
        kill "$STAY_AWAKE_PID" 2>/dev/null || true
        STAY_AWAKE_PID=
    fi
}

# True when the window server says the session is locked. Read from the IO
# registry because it needs no compiler and no Python module: PyObjC is not
# installed here, and a Swift one-liner would mean building a tool to answer
# a question before the tool that answers it can be built.
screen_is_locked() {
    ioreg -l 2>/dev/null | grep -q '"CGSSessionScreenIsLocked"=Yes'
}

# One line about why a run that needs the window will not get it, naming the
# cause rather than the symptom.
say_if_locked() {
    if screen_is_locked; then
        echo "screen    the session is LOCKED, so no application can take" >&2
        echo "          focus and anything needing the window will decline" >&2
        echo "          to measure. Unlock it and re-run that stage." >&2
        return 0
    fi
    return 1
}
