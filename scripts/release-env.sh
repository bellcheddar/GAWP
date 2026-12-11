#!/usr/bin/env bash
# Finds the three things a REAL App Store submission needs and exports them.
#
# SOURCED, NOT RUN: `. ./scripts/release-env.sh`, the way `version.sh` and
# `credentials.sh` are. It sets GAWP_SIGN_IDENTITY, GAWP_INSTALLER_IDENTITY
# and GAWP_PROFILE and nothing else.
#
# **WHY THIS EXISTS, dated so the reasoning survives.**
#
# `appstore.sh` makes dry run the DEFAULT and is loud about it: with no
# identities in the environment it signs ad-hoc, builds an unsigned package
# and names the output `-DRYRUN.pkg`. That is the right default and this
# file does not change it — a real submission should have to be asked for.
#
# The trap is one level up. `appstore.sh` exits 0 on a dry run, as it
# should, and `upload.sh` then correctly skips a package named `-DRYRUN`.
# So a release in which the three variables were never exported looks
# exactly like a release that worked: every script succeeded, nothing
# printed an error, and nothing was submitted. It happened on 1.75 and
# came within one `ls` of happening on 1.76.
#
# A release step that depends on a person remembering to type three
# `export` lines is a release step that fails silently on the day someone
# is tired. Both certificates are in the keychain and the profile is at a
# known path, so none of the three needs typing at all.
#
# **IT REFUSES RATHER THAN FALLING BACK.** If an identity is missing or
# matches twice, this exits non-zero with the reason instead of leaving the
# variable empty — because an empty variable here IS the silent dry run it
# exists to prevent. Sourced, so `return` and not `exit`: an `exit` in a
# sourced file kills the caller's shell.

_gawp_release_env() {
    local kind prefix found count
    for kind in app installer; do
        case "$kind" in
            app)       prefix="Apple Distribution: " ;;
            installer) prefix="3rd Party Mac Developer Installer: " ;;
        esac
        # `-v` is valid identities only. The name is the quoted field, and
        # it is taken whole: the team id is part of it and a prefix match
        # on its own would also accept another team's certificate.
        found="$(security find-identity -v 2>/dev/null \
            | sed -n 's/^ *[0-9]*) [0-9A-F]* "\(.*\)"$/\1/p' \
            | grep -F "$prefix" || true)"
        count="$(printf '%s' "$found" | grep -c . || true)"
        if [ "$count" -eq 0 ]; then
            echo "release   NO '$prefix...' certificate in the keychain." >&2
            echo "release   Without it appstore.sh builds a DRY RUN that" >&2
            echo "release   upload.sh skips, and the release looks fine." >&2
            echo "release   See GATE_OPEN.md and scripts/install-cert.sh." >&2
            return 1
        fi
        if [ "$count" -gt 1 ]; then
            echo "release   $count '$prefix...' certificates; which one is" >&2
            echo "release   meant is not this script's decision:" >&2
            printf '%s\n' "$found" | while IFS= read -r line; do
                echo "release     $line" >&2
            done
            return 1
        fi
        case "$kind" in
            app)       GAWP_SIGN_IDENTITY="$found" ;;
            installer) GAWP_INSTALLER_IDENTITY="$found" ;;
        esac
    done

    # A DEVELOPER ID CERTIFICATE IS THE WRONG ONE and is the likeliest to be
    # in the keychain, because notarization uses it. `appstore.sh` catches it
    # too; caught here as well so the refusal comes before a release build.
    case "$GAWP_SIGN_IDENTITY" in
        *"Developer ID"*)
            echo "release   that is a Developer ID certificate, which the" >&2
            echo "release   App Store refuses: $GAWP_SIGN_IDENTITY" >&2
            return 1 ;;
    esac

    GAWP_PROFILE="${GAWP_PROFILE:-$HOME/.gawp-signing/GAWP-macOS-App-Store.provisionprofile}"
    if [ ! -f "$GAWP_PROFILE" ]; then
        echo "release   no provisioning profile at $GAWP_PROFILE" >&2
        echo "release   make one with: ./scripts/asc-env.sh profile" >&2
        return 1
    fi

    export GAWP_SIGN_IDENTITY GAWP_INSTALLER_IDENTITY GAWP_PROFILE
    echo "release   signing as $GAWP_SIGN_IDENTITY"
    echo "release   packaging as $GAWP_INSTALLER_IDENTITY"
    echo "release   profile $GAWP_PROFILE"
    return 0
}

_gawp_release_env
