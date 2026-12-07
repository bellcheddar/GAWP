#!/usr/bin/env bash
# screenshots.sh — push resources/appstore/screenshots/*.png to App Store Connect.
#
# **THE REPO IS THE SOURCE OF TRUTH**, the same rule `listing.sh` follows for
# the text. Before this existed the store carried ONE screenshot, uploaded by
# hand on 2026-11-24 from build 29, and it stayed there through builds 30 to
# 61 — thirty-two builds, including the one that added the multifunction
# panel, the help page and motif colouring, none of which a buyer could see.
# Nothing could notice, because nothing compared the store to the repo.
#
# Each PNG is shot by `shots.sh` from a `.gawp` script in `screenshots/scripts/`,
# so every picture on the store page is reproducible from a file you can read.
#
# ORDER IS THE FILENAME ORDER. Apple shows them in the order of the set's
# relationship, which this sets explicitly from the sorted filenames rather
# than leaving it to upload order.
#
# SAFETY: like `listing.sh`, it refuses any version that is not an editable
# draft.
set -euo pipefail
cd "$(dirname "$0")/.."

# SAY IT BEFORE UPLOADING IT. A deferred refresh is a decision, not a secret:
# when `screenshots/STALE.md` exists, the set in this repository is known to be
# older than the app, and this is the one command that puts it in front of
# buyers. The note carries the date, the decision and what re-shooting needs.
if [ -f resources/appstore/screenshots/STALE.md ]; then
  echo "shots     NOTE: $(head -1 resources/appstore/screenshots/STALE.md \
                          | sed 's/^# //')" >&2
  echo "shots           see resources/appstore/screenshots/STALE.md" >&2
fi

# shellcheck disable=SC1091
. ./scripts/credentials.sh

GAWP_APP_ID="${GAWP_APP_ID:-6837992059}" python3 - "$@" <<'PY'
import hashlib, os, pathlib, sys, urllib.request
sys.path.insert(0, "scripts")
import asc

APP = os.environ["GAWP_APP_ID"]
DIR = pathlib.Path("resources/appstore/screenshots")
# NOT `--dry-run`: `asc.py` owns that flag globally and makes every
# `call` a no-op, so a dry run here read no version at all and died on
# an empty list. A flag name that another module already means
# something by is not a flag of this script's.
DRY = "--check" in sys.argv

# Apple's accepted Mac sizes. `shot-check.sh` already refuses anything else
# at capture time; this is the second gate, because a file can also arrive
# here by being copied in by hand.
ACCEPTED = {(1280, 800), (1440, 900), (2560, 1600), (2880, 1800)}
DISPLAY = "APP_DESKTOP"

def png_size(p: pathlib.Path):
    b = p.read_bytes()[16:24]
    return int.from_bytes(b[:4], "big"), int.from_bytes(b[4:], "big")

shots = sorted(DIR.glob("*.png"))
if not shots:
    print("shots     no PNGs in resources/appstore/screenshots"); sys.exit(1)
if len(shots) > 10:
    print(f"shots     {len(shots)} files; the store takes at most 10"); sys.exit(1)
for p in shots:
    w, h = png_size(p)
    if (w, h) not in ACCEPTED:
        print(f"shots     {p.name} is {w}x{h}, which the store does not take")
        sys.exit(1)

t = asc.token()
versions = asc.call("GET", f"/apps/{APP}/appStoreVersions", auth=t)["data"]
v = versions[0]
state = v["attributes"].get("appStoreState")
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED",
            "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
if state not in EDITABLE:
    print(f"shots     NOT updated — version {v['attributes'].get('versionString')} "
          f"is {state}, which a script must not rewrite")
    sys.exit(0)

loc = asc.call("GET", f"/appStoreVersions/{v['id']}/appStoreVersionLocalizations",
               auth=t)["data"][0]
sets = asc.call("GET", f"/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets",
                auth=t)["data"]
sset = next((s for s in sets
             if s["attributes"].get("screenshotDisplayType") == DISPLAY), None)
if sset is None:
    sset = asc.call("POST", "/appScreenshotSets",
                    {"data": {"type": "appScreenshotSets",
                              "attributes": {"screenshotDisplayType": DISPLAY},
                              "relationships": {"appStoreVersionLocalization":
                                  {"data": {"type": "appStoreVersionLocalizations",
                                            "id": loc["id"]}}}}}, auth=t)["data"]
    print(f"shots     created the {DISPLAY} set")

existing = asc.call("GET", f"/appScreenshotSets/{sset['id']}/appScreenshots",
                    auth=t)["data"]

# WHAT IS ALREADY THERE, BY CHECKSUM. Re-uploading an identical picture
# every run would churn the listing and lose the ordering for no reason.
have = {s["attributes"].get("sourceFileChecksum"): s for s in existing}
want = {}
for p in shots:
    want[hashlib.md5(p.read_bytes()).hexdigest()] = p

if DRY:
    for p in shots:
        w, h = png_size(p)
        mark = "keep" if hashlib.md5(p.read_bytes()).hexdigest() in have else "UPLOAD"
        print(f"shots     {mark}  {p.name}  {w}x{h}")
    for cs, s in have.items():
        if cs not in want:
            print(f"shots     REMOVE  {s['attributes'].get('fileName')}")
    sys.exit(0)

# Remove what the repo no longer has, BEFORE uploading, so the set never
# exceeds ten mid-run.
for cs, s in have.items():
    if cs not in want:
        asc.call("DELETE", f"/appScreenshots/{s['id']}", auth=t)
        print(f"shots     removed {s['attributes'].get('fileName')}")

final = []
for p in shots:
    data = p.read_bytes()
    cs = hashlib.md5(data).hexdigest()
    if cs in have:
        final.append(have[cs]["id"])
        print(f"shots     {p.name} already there")
        continue
    created = asc.call("POST", "/appScreenshots",
                       {"data": {"type": "appScreenshots",
                                 "attributes": {"fileSize": len(data),
                                                "fileName": p.name},
                                 "relationships": {"appScreenshotSet":
                                     {"data": {"type": "appScreenshotSets",
                                               "id": sset["id"]}}}}}, auth=t)["data"]
    for op in created["attributes"]["uploadOperations"]:
        chunk = data[op["offset"]:op["offset"] + op["length"]]
        req = urllib.request.Request(op["url"], data=chunk, method=op["method"])
        for hdr in op.get("requestHeaders", []):
            req.add_header(hdr["name"], hdr["value"])
        urllib.request.urlopen(req).read()
    done = asc.call("PATCH", f"/appScreenshots/{created['id']}",
                    {"data": {"type": "appScreenshots", "id": created["id"],
                              "attributes": {"uploaded": True,
                                             "sourceFileChecksum": cs}}},
                    auth=t)["data"]
    st = (done["attributes"].get("assetDeliveryState") or {}).get("state")
    print(f"shots     uploaded {p.name} ({len(data):,} bytes) — {st}")
    final.append(created["id"])

# ORDER, set explicitly. Apple shows the set in this order on the product
# page, and upload order is not it.
asc.call("PATCH", f"/appScreenshotSets/{sset['id']}/relationships/appScreenshots",
         {"data": [{"type": "appScreenshots", "id": i} for i in final]}, auth=t)

# READ IT BACK, like every other write in this project.
back = asc.call("GET", f"/appScreenshotSets/{sset['id']}/appScreenshots",
                auth=t)["data"]
names = [s["attributes"].get("fileName") for s in back]
if names != [p.name for p in shots]:
    print(f"shots     ORDER DID NOT STORE: {names}")
    sys.exit(1)
bad = [s["attributes"].get("fileName") for s in back
       if (s["attributes"].get("assetDeliveryState") or {}).get("errors")]
if bad:
    print(f"shots     Apple reported errors on: {', '.join(bad)}")
    sys.exit(1)
print(f"shots     {len(back)} screenshot(s) on {v['attributes']['versionString']}, "
      f"in order: {', '.join(names)}")
PY
