#!/usr/bin/env bash
# listing.sh — push the App Store text from the repo to App Store Connect.
#
# **THE REPO IS THE SOURCE OF TRUTH.** The listing used to live only on
# Apple's servers, where nothing could diff it against the code, and it
# accumulated two false claims: a ChimeraX reader that was never built, and a
# refusal of cartoon shadows that stopped being true at build 7. Both were
# found by reading, months and hours late respectively.
#
# Now the text lives in resources/appstore/, CI checks its claims against the
# code, and this pushes it on every build. A drifting listing becomes a diff
# rather than a discovery.
#
# SAFETY: it refuses any version that is not an editable draft. A live
# listing is not something a build script may rewrite.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_ID="${GAWP_APP_ID:-6837992059}"
DIR="resources/appstore"
# shellcheck disable=SC1091
. ./scripts/credentials.sh

# **THE BUILD NUMBER IS NOW REQUIRED HERE**, and that is a consequence of
# the versioning rather than a new demand: since 2026-11-25 the version IS
# the build number, so "push the listing for version X" has no meaning
# without knowing which build X is. It used to default to empty and push a
# listing for `1.4`, which named four builds at once.
BUILD="${GAWP_BUILD_NUMBER:?set GAWP_BUILD_NUMBER — the version is derived from it}"
. "$(dirname "$0")/version.sh"

# `--check` COMPARES AND WRITES NOTHING, which is a different question from
# the one this script was built to answer and the one that went unasked. On
# 2026-12-11 GitHub was found five releases behind because no step asked "is
# it current?" — only steps that made it current, when run. Reading is cheap;
# the reason it was never read is that there was no way to read it.
LISTING_CHECK=0
[ "${1-}" = "--check" ] && LISTING_CHECK=1

GAWP_APP_ID="$APP_ID" GAWP_LISTING_DIR="$DIR" LISTING_CHECK="$LISTING_CHECK" \
GAWP_BUILD_NUMBER="$BUILD" GAWP_VERSION="$VERSION" python3 - <<'PY'
import os, sys, pathlib, subprocess
sys.path.insert(0, "scripts")
import asc

APP = os.environ["GAWP_APP_ID"]
DIR = pathlib.Path(os.environ["GAWP_LISTING_DIR"])
build = os.environ.get("GAWP_BUILD_NUMBER") or ""
version = os.environ.get("GAWP_VERSION") or ""
CHECK = os.environ.get("LISTING_CHECK") == "1"

t = asc.token()
versions = asc.call("GET", f"/apps/{APP}/appStoreVersions", auth=t)["data"]
if not versions:
    print("listing   no app store version to update"); sys.exit(0)

# **HAS THIS APP EVER BEEN RELEASED?** It decides whether `whatsNew` is a
# field at all: Apple refuses it until there is a previous release for the
# text to be new since. The write path handles that refusal when it
# arrives; the compare path has to know it in advance or it reports the
# refusal as drift.
RELEASED = {"READY_FOR_SALE", "PENDING_DEVELOPER_RELEASE",
            "REPLACED_WITH_NEW_VERSION"}
ever_released = any(x["attributes"].get("appStoreState") in RELEASED
                    for x in versions)
v = versions[0]
state = v["attributes"].get("appStoreState")

# **EDITABLE DRAFTS ONLY.** Rewriting a listing that is live, in review, or
# already submitted is not a thing a build script may do without a person
# deciding to.
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED",
            "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
# **THE STATE GUARD BLOCKS WRITING, NOT LOOKING.** It used to return before
# the comparison, so while a version sat in review — which is most of the
# time, and 1.72 sat for eighteen days — this script could not say whether
# the listing matched the repo. The guard is about what may be sent, and
# under `--check` nothing is sent.
if state not in EDITABLE and not CHECK:
    print(f"listing   NOT updated — version {v['attributes'].get('versionString')} "
          f"is {state}, which a build script must not rewrite")
    sys.exit(0)
if state not in EDITABLE:
    print(f"listing   version {v['attributes'].get('versionString')} is {state} — "
          f"comparing only, nothing could be written anyway")

locs = asc.call("GET", f"/appStoreVersions/{v['id']}/appStoreVersionLocalizations",
                auth=t)["data"]
LIMITS = {"description": 4000, "keywords": 100,
          "promotionalText": 170, "whatsNew": 4000}
FILES = {"description": "description.txt", "keywords": "keywords.txt",
         "promotionalText": "promotional.txt", "whatsNew": "whats-new.txt"}

changed, unchanged, skipped = [], [], []
# Fields Apple would not take, as opposed to fields this repo left empty.
# Two different reasons, and reporting them as one would have a reader
# looking for a file that is already written.
refused = []
for loc in locs:
    attrs, patch = loc["attributes"], {}
    for field, name in FILES.items():
        path = DIR / name
        if not path.exists():
            continue
        text = path.read_text().rstrip("\n")
        if not text:
            skipped.append(field); continue
        if len(text) > LIMITS[field]:
            # REFUSED HERE RATHER THAN THERE. App Store Connect truncates
            # some fields silently and refuses others; neither tells you
            # which sentence was lost.
            print(f"listing   {field} is {len(text)} characters, over the "
                  f"{LIMITS[field]} limit — nothing was sent")
            sys.exit(1)
        if (attrs.get(field) or "") != text:
            # **WRITTEN HERE, EMPTY AT APPLE, AND APPLE WILL NOT TAKE IT
            # YET.** That is the documented 409 below, not a listing out of
            # step, and `--check` said `whatsNew (984 chars)` on its very
            # first run because it did not know the difference. A check that
            # reports a permanent condition as a difference is a check that
            # gets ignored, which is the argument written into upload.sh on
            # the same day.
            if (field == "whatsNew" and not attrs.get(field)
                    and not ever_released):
                refused.append(field)
                continue
            patch[field] = text
            changed.append(f"{field} ({len(text)} chars)")
        else:
            unchanged.append(field)
    if patch and CHECK:
        continue
    if patch:
        try:
            asc.call("PATCH", f"/appStoreVersionLocalizations/{loc['id']}",
                     {"data": {"type": "appStoreVersionLocalizations",
                               "id": loc["id"], "attributes": patch}}, auth=t)
        except RuntimeError as e:
            # **APPLE REFUSES `whatsNew` BEFORE THE FIRST RELEASE**, with a
            # 409 naming the field: there is no previous version for "what
            # is new in this version" to be new since. It is a rule about
            # the app's state, not a problem with the text.
            #
            # This came back as a Python traceback with the JSON printed
            # underneath it, which says what Apple said and nothing about
            # what it means or what to do. A build script that cannot
            # write one field must still say so in a sentence and still
            # write the others.
            if "whatsNew" not in str(e) or "409" not in str(e):
                raise
            if "whatsNew" in patch:
                del patch["whatsNew"]
                refused.append("whatsNew")
                changed = [c for c in changed if not c.startswith("whatsNew")]
            if not patch:
                continue
            asc.call("PATCH", f"/appStoreVersionLocalizations/{loc['id']}",
                     {"data": {"type": "appStoreVersionLocalizations",
                               "id": loc["id"], "attributes": patch}}, auth=t)
        # READ IT BACK. A PATCH that returns 200 and stores something else is
        # the failure this project checks for everywhere else.
        back = asc.call("GET", f"/appStoreVersionLocalizations/{loc['id']}",
                        auth=t)["data"]["attributes"]
        for field in patch:
            if (back.get(field) or "").rstrip("\n") != patch[field]:
                print(f"listing   {field} did not store what was sent")
                sys.exit(1)

if changed and CHECK:
    print(f"listing   DIFFERS from Apple on {version} ({state}): "
          f"{', '.join(changed)}")
elif changed:
    print(f"listing   updated {', '.join(changed)} on {version} ({state})")
else:
    print(f"listing   already current ({len(unchanged)} field(s) checked)")
if skipped:
    print(f"listing   empty in the repo, left alone: {', '.join(sorted(set(skipped)))}")
if refused:
    print(f"listing   written here and REFUSED by Apple: "
          f"{', '.join(sorted(set(refused)))} — 'what's new' needs a "
          f"previous release to be new since, so it goes up with the "
          f"first update and not before")

# A difference found under `--check` is the answer to a question, so it is
# reported through the exit code too and not only on stdout.
if CHECK and changed:
    sys.exit(1)
PY

# ── App Review notes, from the repo ────────────────────────────────────────
#
# **THESE LIVED ONLY AT APPLE**, which is why on 2026-12-04 they told a
# reviewer "Eleven structures are bundled" while the app shipped fourteen
# and the README said fourteen. Nothing could diff a number that existed in
# one place. They are a file now, like the description, and
# `ListingClaimsTests` checks the count against `fixtures/cif`.
if [ -f resources/appstore/review-notes.txt ]; then
  GAWP_APP_ID="$APP_ID" LISTING_CHECK="$LISTING_CHECK" python3 - <<'REVIEWPY'
import os, pathlib, sys
sys.path.insert(0, "scripts")
import asc
APP = os.environ["GAWP_APP_ID"]
notes = pathlib.Path("resources/appstore/review-notes.txt").read_text().rstrip("\n")
if not notes:
    sys.exit(0)
t = asc.token()
versions = asc.call("GET", f"/apps/{APP}/appStoreVersions", auth=t)["data"]
if not versions:
    print("review    no app store version"); sys.exit(0)
v = versions[0]
state = v["attributes"].get("appStoreState")
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED",
            "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
if state not in EDITABLE:
    print(f"review    NOT updated — version is {state}"); sys.exit(0)
d = asc.call("GET", f"/appStoreVersions/{v['id']}/appStoreReviewDetail",
             auth=t).get("data")
if d is None:
    print("review    no review detail; set the contact in the web UI first")
    sys.exit(0)
if (d["attributes"].get("notes") or "").rstrip("\n") == notes:
    print("review    notes already current"); sys.exit(0)
# **THIS SCRIPT HAS THREE WRITERS AND `--check` HAS TO REACH ALL OF THEM.**
# The flag was added for the first one only, and this block and the build
# notes below would still have written — a read-only mode that writes is
# worse than none, because it is used in place of care.
if os.environ.get("LISTING_CHECK") == "1":
    print(f"review    DIFFERS from Apple ({len(notes)} chars here)")
    sys.exit(1)
asc.call("PATCH", f"/appStoreReviewDetails/{d['id']}",
         {"data": {"type": "appStoreReviewDetails", "id": d["id"],
                   "attributes": {"notes": notes}}}, auth=t)
back = asc.call("GET", f"/appStoreVersions/{v['id']}/appStoreReviewDetail",
                auth=t)["data"]["attributes"].get("notes") or ""
if back.rstrip("\n") != notes:
    print("review    notes did not store what was sent"); sys.exit(1)
print(f"review    notes updated ({len(notes)} chars) on "
      f"{v['attributes']['versionString']}")
REVIEWPY
fi

# ── TestFlight "What to Test", attached to THIS build ───────────────────────
#
# A per-build note, which is the part that is genuinely automatable: the
# store description is prose about the app, and this is a list of what is
# different since the last build — which a commit log already is.
if [ -n "${GAWP_BUILD_NUMBER:-}" ] && [ -f resources/appstore/build-notes.txt ]; then
  GAWP_APP_ID="$APP_ID" GAWP_BUILD_NUMBER="$GAWP_BUILD_NUMBER" \
  LISTING_CHECK="$LISTING_CHECK" python3 - <<'PY'
import os, sys, pathlib
sys.path.insert(0, "scripts")
import asc
APP = os.environ["GAWP_APP_ID"]
want = os.environ["GAWP_BUILD_NUMBER"]
notes = pathlib.Path("resources/appstore/build-notes.txt").read_text().rstrip("\n")
if not notes:
    sys.exit(0)
t = asc.token()
# **WAIT FOR THE BUILD TO APPEAR.** A build is not visible in App Store
# Connect for a minute or two after the upload finishes, so attaching notes
# immediately finds nothing — which is what happened on the first run of
# this script, and would have made the automation silently useless for every
# build. Bounded, because waiting forever for a build that failed processing
# is not better than saying so.
import time
b = None
for attempt in range(10):
    builds = asc.call("GET", f"/builds?filter[app]={APP}&limit=20",
                      auth=t)["data"]
    b = next((x for x in builds if x["attributes"].get("version") == want), None)
    if b is not None:
        break
    if attempt == 0:
        print(f"notes     waiting for build {want} to appear at Apple")
    time.sleep(30)
if b is None:
    print(f"notes     build {want} did not appear within five minutes; "
          f"notes not attached. Re-run: GAWP_BUILD_NUMBER={want} "
          f"./scripts/listing.sh")
    sys.exit(0)
locs = asc.call("GET", f"/builds/{b['id']}/betaBuildLocalizations",
                auth=t).get("data", [])
# `--check` compares and writes nothing here either. See the review block.
if os.environ.get("LISTING_CHECK") == "1":
    here = notes.strip()
    current = [(x["attributes"].get("whatsNew") or "").strip() for x in locs]
    if current and all(c == here for c in current):
        print(f"notes     build {want} already current")
        sys.exit(0)
    print(f"notes     DIFFERS from Apple on build {want} "
          f"({len(notes)} chars here)")
    sys.exit(1)
if locs:
    loc = locs[0]
    asc.call("PATCH", f"/betaBuildLocalizations/{loc['id']}",
             {"data": {"type": "betaBuildLocalizations", "id": loc["id"],
                       "attributes": {"whatsNew": notes}}}, auth=t)
else:
    asc.call("POST", "/betaBuildLocalizations",
             {"data": {"type": "betaBuildLocalizations",
                       "attributes": {"locale": "en-GB", "whatsNew": notes},
                       "relationships": {"build": {"data": {"type": "builds",
                                                            "id": b["id"]}}}}},
             auth=t)
# READ BACK, like every other write in this project.
back = asc.call("GET", f"/builds/{b['id']}/betaBuildLocalizations",
                auth=t).get("data", [])
ok = any((x["attributes"].get("whatsNew") or "").strip() == notes.strip()
         for x in back)
print(f"notes     {'attached to' if ok else 'DID NOT REACH'} build {want}")
sys.exit(0 if ok else 1)
PY
fi
