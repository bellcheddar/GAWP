#!/bin/bash
# Count completed GAWP downloads and publish the number the page reads.
#
# Runs ON THE DROPLET, from cron. Installed by `deploy-site.sh --provision`
# to /usr/local/bin/gawp-downloads.sh.
#
# **WHAT COUNTS.** One line per finished response in
# /var/log/nginx/gawp-download.log (see deploy/nginx-gawp.conf for why that
# log exists). A download is counted when nginx says status 200 AND
# `$request_completion` is OK — the line is written after the response, and
# OK means the whole body went out. That is a copy of GAWP that arrived,
# not a click on a link.
#
# **WHAT DOES NOT COUNT, and is reported anyway rather than hidden:**
#   * 206 — a range request. A resumed or segmented download is several of
#     these and there is no honest way to call them one completed copy, so
#     they are counted separately and not added to the total.
#   * a 200 that did not complete — the transfer died partway.
#   * anything that is plainly tooling rather than a person. The deploy
#     script fetched the whole zip on every release to compare its size —
#     that is fixed, it asks for headers now — but curl, wget and the
#     scripted checks are going to keep appearing in this log and none of
#     them is somebody downloading GAWP. The user agent is recorded so the
#     exclusion can be audited instead of trusted.
#   * a HEAD request. It is a 200, it completes, and it sends no body:
#     the very first line in this log was one, from the deploy script's own
#     content-type check. Monitors and link previews do it too. Only GET
#     moves a file, so only GET is counted.
#   * a 200 GET that completed carrying implausibly few bytes. If this is
#     ever non-zero the reasoning above is wrong somewhere and the number
#     should not be trusted until someone looks.
#
# Rotations are included, .gz and all, so the total is the life of the log
# rather than the life of the current file.
set -euo pipefail

LOG=/var/log/nginx/gawp-download.log
OUT=/var/www/gawp/downloads.json
MIN_BYTES=1000000          # a real transfer; the zip is ~26 MB

read_all() {
  # Oldest first does not matter for a count, but keep it deterministic.
  for f in "$LOG" "$LOG".1 "$LOG".*.gz; do
    [ -e "$f" ] || continue
    case "$f" in
      *.gz) zcat -- "$f" ;;
      *)    cat -- "$f" ;;
    esac
  done
}

# $1 time, $2 method, $3 status, $4 bytes, $5 completion, $6.. the request
#
# Lines written before 2026-12-10 have no method field and are skipped by
# the NF guard rather than miscounted: there were two of them, both HEADs.
counts=$(read_all | awk -v min="$MIN_BYTES" '
  NF < 5 || $2 != "GET" { next }
  tolower($0) ~ /curl|wget|python-requests|httpie|libwww|go-http-client/ { tool++; next }
  $3 == 200 && $5 == "OK" && $4 >= min { done++;    next }
  $3 == 200 && $5 == "OK"              { small++;   next }
  $3 == 206                            { partial++; next }
  $3 == 200                            { aborted++; next }
  END { printf "%d %d %d %d %d", done+0, partial+0, aborted+0, small+0, tool+0 }')

set -- $counts
completed=$1; partial=$2; aborted=$3; small=$4; tool=$5

tmp=$(mktemp)
cat > "$tmp" <<JSON
{
  "completed": $completed,
  "resumed_or_partial": $partial,
  "did_not_finish": $aborted,
  "finished_but_tiny": $small,
  "tooling_not_counted": $tool,
  "updated": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "counts": "responses nginx finished sending in full, not link clicks"
}
JSON
# Written atomically: the page fetches this and a half-written file is a
# parse error in somebody's browser rather than an error here.
chmod 644 "$tmp"
mv "$tmp" "$OUT"
