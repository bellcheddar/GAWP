#!/usr/bin/env bash
# Find the App Store Connect credentials and put them in the environment.
#
# SOURCED, NOT RUN: `. ./scripts/credentials.sh`. It exports the four
# variables and nothing else, so every script that talks to Apple resolves
# them the same way and there is one place to fix when that changes. It was
# split out of `asc-env.sh` when `upload.sh` needed the same four values, in
# preference to a second copy of the search order that would drift.
#
# The secret itself is never written anywhere by this file: it reads the
# file Marc owns and exports the values, which is Gate G2.

# `GAWP_CREDENTIALS_ONLY=1` searches `$GAWP_CREDENTIALS` AND NOTHING ELSE.
#
# Without it the "no credentials anywhere" branch can only be tested on a
# machine that happens to have no credentials — so the moment the real file
# exists the test stops testing and starts passing for the wrong reason. A
# check whose result depends on whether the user has done something is not a
# check. CI sets this.
if [ -n "${GAWP_CREDENTIALS_ONLY-}" ]; then
    CANDIDATES=("${GAWP_CREDENTIALS-}")
else
    CANDIDATES=(
        "${GAWP_CREDENTIALS-}"
        "$HOME/.config/marcdeller/credentials.env"
        "$HOME/.claude/skills/marcs-vibe-coding/credentials.env"
    )
fi

found=""
for c in "${CANDIDATES[@]}"; do
    [ -n "$c" ] && [ -f "$c" ] && { found="$c"; break; }
done

if [ -z "$found" ]; then
    cat >&2 <<'WHY'
asc       NO CREDENTIALS FOUND. Looked in, in order:
            $GAWP_CREDENTIALS (unset or absent)
            ~/.config/marcdeller/credentials.env
            ~/.claude/skills/marcs-vibe-coding/credentials.env

          The last of those is where they used to be. It was still in use on
          2026-09-13 and the directory was rebuilt on 2026-09-27 as a synced
          skill, which carries SKILL.md and references/ and nothing else. The
          file was not published by the skill, so it was not restored.

          To fix it properly rather than again:

            mkdir -p ~/.config/marcdeller && chmod 700 ~/.config/marcdeller
            # write the four variables into credentials.env, chmod 600:
            #   APPLE_TEAM_ID, ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH
            # and keep the .p8 under ~/.config/marcdeller/keys/

          ~/.config is yours. ~/.claude is Claude Code's, and it is rewritten.

          The .p8 downloads from App Store Connect ONCE and cannot be
          downloaded again, so put a copy in a password manager now rather
          than relying on this machine.
WHY
    exit 1
fi

# Permissions are checked rather than assumed: a world-readable credentials
# file is worth one line of complaint before it is used, not after.
perms=$(stat -f "%OLp" "$found" 2>/dev/null || echo "???")
case "$perms" in
    600|400) : ;;
    *) echo "asc       $found is mode $perms; chmod 600 it" >&2 ;;
esac

echo "asc       credentials from $found" >&2
set -a
# shellcheck disable=SC1090
. "$found"
set +a

: "${APPLE_TEAM_ID:?asc: credentials.env has no APPLE_TEAM_ID}"
: "${ASC_KEY_ID:?asc: credentials.env has no ASC_KEY_ID}"
: "${ASC_ISSUER_ID:?asc: credentials.env has no ASC_ISSUER_ID}"
: "${ASC_KEY_PATH:?asc: credentials.env has no ASC_KEY_PATH}"

# THE PATH IS CHECKED, because `ASC_KEY_PATH` pointing at a file that is not
# there is exactly the failure this whole script is about, and the error from
# a JWT library opening a missing file says nothing useful.
[ -f "$ASC_KEY_PATH" ] || {
    echo "asc       ASC_KEY_PATH names a file that does not exist:" >&2
    echo "          $ASC_KEY_PATH" >&2
    echo "          The .p8 is the one part that cannot be re-derived." >&2
    exit 1; }

