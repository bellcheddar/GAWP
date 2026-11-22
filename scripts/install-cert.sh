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
problems=0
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

  # THE ISSUER HAS TO BE HERE TOO, and on this Mac it was not. Both
  # certificates are issued by WWDR G3; the only WWDR intermediate installed
  # was the G1, which expired on 7 February 2023. A certificate whose issuer
  # is missing imports perfectly, pairs with its key, and is still not a valid
  # identity, so `codesign` will not use it. Checked before the import rather
  # than diagnosed after it.
  issuer_cn=$(openssl x509 -inform DER -in "$cer" -noout -issuer 2>/dev/null \
              | sed -n 's/.*CN *= *\([^,]*\).*/\1/p')
  if [ -n "$issuer_cn" ] && ! security find-certificate -a -c "$issuer_cn" \
       -p "$KEYCHAIN" /Library/Keychains/System.keychain 2>/dev/null \
       | openssl_ok=1 grep -q "BEGIN CERTIFICATE"; then
    echo "cert      the issuer of $stem.cer is not installed:" >&2
    echo "cert        $issuer_cn" >&2
    echo "cert      Get it from https://www.apple.com/certificateauthority/" >&2
    echo "cert      and import it, then run this again." >&2
    problems=$((problems + 1))
    continue
  fi

  # WHY A PKCS#12 AND NOT TWO IMPORTS: the first version imported the key and
  # the certificate separately, the key with `-f openssl`. That format means
  # OpenSSL *DER*, and these keys are PEM-armoured PKCS#8, so the import
  # failed every time. It was also written `|| true`, so the failure was
  # swallowed: the certificate landed, the key did not, no identity appeared,
  # and the script blamed Keychain Access. Two mistakes, and the second is the
  # worse one. Errors are printed here, always.
  #
  # A PKCS#12 carries the certificate and the key together, which is also the
  # only form that guarantees the keychain pairs them into an identity rather
  # than storing two unrelated items.
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/gawp-p12.XXXXXX")
  chmod 700 "$tmp"
  # The passphrase exists for the lifetime of one command. `-P` is documented
  # as insecure because it is visible in `ps`; anyone who can read that can
  # already read $DIR, and the alternative is a GUI prompt that no script can
  # answer.
  p12pass=$(openssl rand -hex 24)
  if ! openssl x509 -inform DER -in "$cer" -out "$tmp/cert.pem" 2>"$tmp/err"; then
    echo "cert      could not convert $stem.cer to PEM:" >&2
    sed 's/^/cert      /' "$tmp/err" >&2; rm -rf "$tmp"; exit 1
  fi
  # 3DES rather than this OpenSSL's default AES-256: the Security framework
  # reads the older PBE without the legacy provider on either side.
  if ! P12PASS="$p12pass" openssl pkcs12 -export \
        -inkey "$key" -in "$tmp/cert.pem" -name "$human" \
        -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 \
        -out "$tmp/bundle.p12" -passout env:P12PASS 2>"$tmp/err"; then
    echo "cert      could not bundle $stem into a PKCS#12:" >&2
    sed 's/^/cert      /' "$tmp/err" >&2; rm -rf "$tmp"; exit 1
  fi
  chmod 600 "$tmp/bundle.p12"
  # -T names the tools allowed to use the key without a prompt each time.
  # Nothing else is granted, and no other keychain is touched.
  import_out=$(security import "$tmp/bundle.p12" -k "$KEYCHAIN" -f pkcs12 \
      -P "$p12pass" \
      -T /usr/bin/codesign -T /usr/bin/productbuild -T /usr/bin/productsign \
      2>&1 </dev/null) || import_failed=1
  rm -rf "$tmp"

  if security find-identity -v "$KEYCHAIN" 2>/dev/null | grep -q "$human"; then
    echo "cert      imported $human"
    installed=$((installed + 1))
  elif security find-identity "$KEYCHAIN" 2>/dev/null | grep -q "$human"; then
    issuer_cn=$(openssl x509 -inform DER -in "$cer" -noout -issuer 2>/dev/null \
                | sed -n 's/.*CN *= *\([^,]*\).*/\1/p')
    # The pairing worked and the chain did not. An identity that exists but is
    # not valid means the issuing intermediate is missing, which is a
    # different problem with a different fix, so it gets its own message.
    # WHY THIS IS NOT CHECKED BEFORE THE IMPORT: it was, by looking for the
    # issuer's common name in the keychains, and that check passed on this
    # Mac while the identity was invalid. The only WWDR intermediate
    # installed here is the G1, which expired on 7 February 2023 and carries
    # the SAME common name as the G3 that signed these certificates. A test
    # that an expired certificate satisfies is worse than no test, so the
    # question is asked the only way that cannot be fooled: the keychain's
    # own verdict on whether the identity is valid.
    echo "cert      $human IS PRESENT BUT NOT VALID." >&2
    echo "cert      The key and certificate paired, so what is missing is a" >&2
    echo "cert      chain to the issuer:" >&2
    openssl x509 -inform DER -in "$cer" -noout -issuer 2>/dev/null \
      | sed 's/^/cert        /' >&2
    echo "cert      Installed intermediates with that name, and their dates:" >&2
    security find-certificate -a -c "$issuer_cn" -p "$KEYCHAIN" \
        /Library/Keychains/System.keychain 2>/dev/null \
      | awk '/BEGIN/{f="'"$DIR"'/.wwdr-cand-" ++n ".pem"} f{print > f}' || true
    for cand in "$DIR"/.wwdr-cand-*.pem; do
      [ -f "$cand" ] || { echo "cert        none at all" >&2; break; }
      openssl x509 -in "$cand" -noout -subject -dates 2>/dev/null \
        | tr '\n' ' ' | sed 's/^/cert        /' >&2; echo >&2
    done
    rm -f "$DIR"/.wwdr-cand-*.pem
    echo "cert      Download the matching intermediate from" >&2
    echo "cert        https://www.apple.com/certificateauthority/" >&2
    echo "cert      and import it into this keychain, then run this again:" >&2
    echo "cert        security import <file> -k \"$KEYCHAIN\"" >&2
    problems=$((problems + 1))
  else
    echo "cert      IMPORT DID NOT PRODUCE AN IDENTITY for $human." >&2
    [ -n "${import_failed-}" ] && echo "cert      security import failed:" >&2
    printf '%s\n' "${import_out:-(no output)}" | sed 's/^/cert      /' >&2
    echo "cert      The certificate and key are at:" >&2
    echo "cert        $cer" >&2
    echo "cert        $key" >&2
    problems=$((problems + 1))
  fi
  unset import_failed import_out
done

# THE WHOLE PICTURE IN ONE RUN. The first version exited at the first
# problem, so a run that hit the missing issuer on the first certificate never
# looked at the second, although both needed exactly the same fix. One run
# should say everything that is wrong.
echo "cert      $installed newly installed; identities now available:"
security find-identity -v "$KEYCHAIN" 2>/dev/null | sed 's/^/cert      /'
if [ "$problems" -gt 0 ]; then
  echo "cert      $problems certificate(s) still unusable, see above" >&2
  exit 1
fi
