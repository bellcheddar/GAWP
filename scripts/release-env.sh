#!/usr/bin/env bash
# Finds the certificates a release needs and exports them, per CHANNEL.
#
# SOURCED, NOT RUN, the way `version.sh` and `credentials.sh` are:
#
#     . ./scripts/release-env.sh notarize    # the download channel
#     . ./scripts/release-env.sh appstore    # the store  (the default)
#
# **THE TWO CHANNELS NEED DIFFERENT CERTIFICATES AND THE SAME VARIABLE
# NAME**, which is the whole reason this takes an argument. `notarize.sh`
# signs with a Developer ID, which the store rejects; `appstore.sh` signs
# with Apple Distribution, which the notary service rejects. Both read
# `GAWP_SIGN_IDENTITY`, and each already refuses the other's certificate by
# name — so one exported value cannot serve both, and a file that exported
# "the signing identity" without saying which channel would stop whichever
# half of a release ran second. The first draft of this did exactly that.
#
# It sets GAWP_SIGN_IDENTITY for either channel, and GAWP_INSTALLER_IDENTITY
# and GAWP_PROFILE for `appstore` as well. Nothing else.
#
# **WHY IT EXISTS, dated so the reasoning survives.**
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
# printed an error, and nothing was submitted. It happened on 1.75 and came
# within one `ls` of happening on 1.76.
#
# A release step that depends on someone remembering to type three `export`
# lines fails on the day that someone is tired. Every certificate is in the
# keychain and the profile is at a known path, so none of it needs typing.
#
# **IT REFUSES RATHER THAN FALLING BACK.** A missing or ambiguous
# certificate exits non-zero with the reason instead of leaving the variable
# empty, because an empty variable here IS the silent dry run it exists to
# prevent. Sourced, so `return` and not `exit`: an `exit` in a sourced file
# kills the caller's shell.

# One identity by the prefix that names it, or a refusal. Echoes the name.
_gawp_one_identity() {
    local prefix="$1" found count
    # `-v` is valid identities only. The name is the quoted field and is
    # taken whole: the team id is part of it, so a prefix match alone would
    # also accept another team's certificate.
    found="$(security find-identity -v 2>/dev/null \
        | sed -n 's/^ *[0-9]*) [0-9A-F]* "\(.*\)"$/\1/p' \
        | grep -F "$prefix" || true)"
    count="$(printf '%s' "$found" | grep -c . || true)"
    if [ "$count" -eq 0 ]; then
        echo "release   NO '$prefix...' certificate in the keychain." >&2
        echo "release   Without it a release can look entirely successful" >&2
        echo "release   and submit nothing. See GATE_OPEN.md and" >&2
        echo "release   scripts/install-cert.sh." >&2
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
    printf '%s' "$found"
}

_gawp_release_env() {
    local channel="${1-appstore}"

    case "$channel" in
      notarize)
        GAWP_SIGN_IDENTITY="$(_gawp_one_identity "Developer ID Application: ")" \
            || return 1
        # THE MIRROR OF `notarize.sh`'S OWN CHECK, so the refusal comes
        # before a release build rather than after one.
        case "$GAWP_SIGN_IDENTITY" in
          *"Apple Distribution"*|*"3rd Party Mac Developer"*)
            echo "release   that is an App Store certificate and the notary" >&2
            echo "release   service rejects it: $GAWP_SIGN_IDENTITY" >&2
            return 1 ;;
        esac
        export GAWP_SIGN_IDENTITY
        echo "release   notarize channel"
        echo "release   signing as $GAWP_SIGN_IDENTITY"
        return 0 ;;

      appstore)
        GAWP_SIGN_IDENTITY="$(_gawp_one_identity "Apple Distribution: ")" \
            || return 1
        GAWP_INSTALLER_IDENTITY="$(
            _gawp_one_identity "3rd Party Mac Developer Installer: ")" \
            || return 1
        # A DEVELOPER ID CERTIFICATE IS THE WRONG ONE HERE and is the
        # likeliest to be in a keychain, because notarization uses it.
        # `appstore.sh` catches it too.
        case "$GAWP_SIGN_IDENTITY" in
          *"Developer ID"*)
            echo "release   that is a Developer ID certificate, which the" >&2
            echo "release   App Store rejects: $GAWP_SIGN_IDENTITY" >&2
            return 1 ;;
        esac
        GAWP_PROFILE="${GAWP_PROFILE:-$HOME/.gawp-signing/GAWP-macOS-App-Store.provisionprofile}"
        if [ ! -f "$GAWP_PROFILE" ]; then
            echo "release   no provisioning profile at $GAWP_PROFILE" >&2
            echo "release   make one with: ./scripts/asc-env.sh profile" >&2
            return 1
        fi
        export GAWP_SIGN_IDENTITY GAWP_INSTALLER_IDENTITY GAWP_PROFILE
        echo "release   appstore channel"
        echo "release   signing as $GAWP_SIGN_IDENTITY"
        echo "release   packaging as $GAWP_INSTALLER_IDENTITY"
        echo "release   profile $GAWP_PROFILE"
        return 0 ;;

      *)
        echo "release   unknown channel '$channel'" >&2
        echo "release   . ./scripts/release-env.sh [notarize|appstore]" >&2
        return 1 ;;
    esac
}

_gawp_release_env "${1-appstore}"
