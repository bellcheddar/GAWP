#!/usr/bin/env bash
# Pair each issued certificate with the private key it was issued against, in
# the login keychain, so `codesign` and `productsign` can find an identity.
#
# WHY THIS IS A SEPARATE SCRIPT: `asc.py` talks to Apple and nothing else. The
# keychain is the one thing here that lives outside the project and outside
# Apple, and a step that changes it should be one you can read in full, run on
# its own, and re-run without consequence.
#
# ISSUED IS NOT INSTALLED. A certificate in the developer portal signs nothing.
# `codesign` reads the keychain, and an identity exists there only when the
# certificate and its matching private key are both present. That is why this
# script checks the pairing itself rather than trusting the file names: a
# certificate next to the wrong key imports without complaint and then fails at
# signing time with an error that never mentions keys.
set -euo pipefail

DIR="${GAWP_SIGNING_DIR-$HOME/.gawp-signing}"
KEYCHAIN="${GAWP_KEYCHAIN-$HOME/Library/Keychains/login.keychain-db}"

# stem:human-readable certificate name, as the keychain spells it
PAIRS=(
  "apple-distribution:Apple Distribution"
  "mac-installer-distribution:3rd Party Mac Developer Installer"
)

fingerprint_key() {   # a PEM private key -> sha256 of its public half
  openssl rsa -in "$1" -pubout 2>/dev/null \
    | openssl pkey -pubin -outform DER 2>/dev/null | shasum -a 256 | cut -d' ' -f1
}

fingerprint_cert() {  # a DER certificate -> sha256 of its public key
  openssl x509 -inform DER -in "$1" -pubkey -noout 2>/dev/null \
    | openssl pkey -pubin -outform DER 2>/dev/null | shasum -a 256 | cut -d' ' -f1
}

installed=0
for pair in "${PAIRS[@]}"; do
  stem="${pair%%:*}"; human="${pair#*:}"
  key="$DIR/$stem.key"
  cer="$DIR/$stem.cer"

  [ -f "$key" ] || { echo "cert      no private key at $key" >&2
                     echo "cert      run: ./scripts/make-csr.sh" >&2; exit 1; }
  [ -f "$cer" ] || { echo "cert      no certificate at $cer" >&2
                     echo "cert      run: ./scripts/asc-env.sh certificates" >&2; exit 1; }

  kf=$(fingerprint_key "$key")
  cf=$(fingerprint_cert "$cer")
  if [ -z "$kf" ] || [ -z "$cf" ]; then
    echo "cert      could not read the key or the certificate for $stem" >&2; exit 1
  fi
  if [ "$kf" != "$cf" ]; then
    echo "cert      $stem.cer WAS NOT ISSUED AGAINST $stem.key." >&2
    echo "cert      Importing them would create no identity. Ask Apple for a" >&2
    echo "cert      certificate against this key: ./scripts/asc-env.sh certificates" >&2
    exit 1
  fi

  if security find-identity -v "$KEYCHAIN" 2>/dev/null | grep -q "$human"; then
    echo "cert      $human already in the keychain"
    continue
  fi

  # -T names the tools allowed to use the key without a prompt each time.
  # Nothing else is granted, and no other keychain is touched.
  security import "$key" -k "$KEYCHAIN" -f openssl \
      -T /usr/bin/codesign -T /usr/bin/productbuild -T /usr/bin/productsign \
      >/dev/null 2>&1 </dev/null || true   # already present is not a failure
  security import "$cer" -k "$KEYCHAIN" -f x509 >/dev/null 2>&1 </dev/null || true

  if security find-identity -v "$KEYCHAIN" 2>/dev/null | grep -q "$human"; then
    echo "cert      imported $human"
    installed=$((installed + 1))
  else
    echo "cert      IMPORT DID NOT PRODUCE AN IDENTITY for $human." >&2
    echo "cert      The certificate and key are at:" >&2
    echo "cert        $cer" >&2
    echo "cert        $key" >&2
    echo "cert      Open the .cer in Keychain Access and check it lands in" >&2
    echo "cert      'login' beside its key." >&2
    exit 1
  fi
done

echo "cert      $installed newly installed; identities now available:"
security find-identity -v "$KEYCHAIN" 2>/dev/null | sed 's/^/cert      /'
