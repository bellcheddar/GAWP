#!/usr/bin/env bash
# Generate the two certificate signing requests the Mac App Store needs.
#
# WHY A SCRIPT AND NOT KEYCHAIN ACCESS: both work, and this one is
# reproducible, leaves a record of exactly what was asked for, and puts the
# private keys somewhere chosen on purpose.
#
# WHERE THE KEYS GO, AND WHY NOT IN THE REPOSITORY:
#
#   ~/.gawp-signing/        outside ~/Documents, so NOT iCloud-synced
#
# This repository lives under ~/Documents, which syncs. A signing key in a
# synced folder is a signing key on Apple's servers and on every other machine
# signed into the account, which is not a decision to make by accident. The
# same reasoning already put `ml/.venv` outside the tree.
#
# A LOST KEY IS A REVOKED CERTIFICATE. The certificate Apple issues is useless
# without the private key that matches its request: there is no recovery, only
# revoking and starting again. Back `~/.gawp-signing` up somewhere that is not
# a sync folder, or export to a .p12 from Keychain Access once imported.
set -euo pipefail

DIR="${GAWP_SIGNING_DIR-$HOME/.gawp-signing}"
EMAIL="${GAWP_CSR_EMAIL-marc@marcdeller.com}"
COUNTRY="${GAWP_CSR_COUNTRY-US}"

mkdir -p "$DIR"
chmod 700 "$DIR"

# RSA 2048 and SHA-256: Apple rejects a smaller key, and the modern portal
# rejects SHA-1. Apple largely ignores the CSR's subject beyond the email, so
# the common name is for the reader rather than for Apple.
make_one() {
  name="$1"; cn="$2"
  key="$DIR/$name.key"
  csr="$DIR/$name.csr"
  if [ -f "$key" ]; then
    # NEVER SILENTLY REGENERATE. Overwriting the key orphans any certificate
    # already issued against it, and the failure appears later as a signing
    # error that does not mention keys at all.
    echo "csr       $name.key already exists, left alone"
  else
    openssl genrsa -out "$key" 2048 2>/dev/null
    chmod 600 "$key"
  fi
  openssl req -new -key "$key" -out "$csr" -sha256 \
    -subj "/emailAddress=$EMAIL/CN=$cn/C=$COUNTRY" 2>/dev/null
  chmod 600 "$csr"
  # Read back what was actually produced, rather than assuming the openssl
  # call did what the flags said.
  bits=$(openssl rsa -in "$key" -noout -text 2>/dev/null | sed -n 's/.*Private-Key: (\([0-9]*\) bit.*/\1/p')
  alg=$(openssl req -in "$csr" -noout -text 2>/dev/null | sed -n 's/.*Signature Algorithm: //p' | head -1)
  openssl req -in "$csr" -noout -verify >/dev/null 2>&1 || {
    echo "csr       $name.csr DOES NOT VERIFY" >&2; exit 1; }
  echo "csr       $name  ${bits}-bit RSA, $alg, verified"
}

make_one "apple-distribution"        "GAWP Apple Distribution"
make_one "mac-installer-distribution" "GAWP Mac Installer Distribution"

echo "csr       keys and requests in $DIR (700, files 600)"
echo "csr       upload the two .csr files; keep the two .key files"
