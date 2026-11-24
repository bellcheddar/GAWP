#!/usr/bin/env bash
# Publish GAWP's support and privacy pages to mdeller.com.
#
# **THIS SCRIPT WAS DESCRIBED IN A COMMIT MESSAGE BEFORE IT EXISTED.** The
# commit that added the pages says deploy-web.sh "VERIFIES BY FETCHING both
# pages rather than trusting rsync's exit code" — and added three HTML files
# and nothing else. The deployment was done by hand, inline, and the record
# claimed a tool that was never written. Found by trying to run it.
#
# Apple requires a support URL and a privacy policy URL, so these pages are
# part of the shipping surface rather than a nicety.
set -euo pipefail
cd "$(dirname "$0")/.."

DROPLET="${DROPLET_SSH:-root@45.55.102.228}"
ROOT=/var/www/mdeller/gawp

for f in privacy support; do
  [ -f "resources/appstore/web/$f.html" ] || {
    echo "web       no resources/appstore/web/$f.html" >&2; exit 2; }
done

ssh -o ConnectTimeout=15 "$DROPLET" "mkdir -p $ROOT"
# --chmod is NOT decoration: every file in the iCloud-synced tree is mode
# 600, and plain `rsync -a` carried that across once before — mdeller.com
# served 403 until the modes were fixed by hand. The note is in the landing
# site's own deploy script and is repeated here because it cost an afternoon.
rsync -az --checksum --chmod=F644,D755 \
  resources/appstore/web/privacy.html resources/appstore/web/support.html \
  "$DROPLET:$ROOT/"

# VERIFIED BY FETCHING THEM, not by rsync exiting 0: a file on disk that
# nginx will not serve is the failure this guards. nginx's `location /` is
# `try_files $uri $uri/ =404`, so the pages need no nginx change.
fail=0
for page in privacy support; do
  url="https://mdeller.com/gawp/$page.html"
  code=$(curl -s -o /dev/null -w "%{http_code}" --max-time 20 "$url" || echo 000)
  if [ "$code" = "200" ]; then
    echo "web       $url is live"
  else
    echo "web       $url returned $code" >&2; fail=1
  fi
done
exit $fail
