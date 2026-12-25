#!/usr/bin/env python3
"""
App Store Connect API client for GAWP: the four steps Apple allows.

Modelled on HAWKER/Tools/asc_api.py, which is the same account and the same
team (SYNV8TWB5Z), and extended because that one only reads /v1/apps.

WHAT APPLE ALLOWS AND WHAT IT DOES NOT

    POST /v1/bundleIds      yes
    POST /v1/certificates   yes
    POST /v1/profiles       yes
    POST /v1/apps           NO — 403, "The resource 'apps' does not allow 'CREATE'"

The app record is web-UI only, for any key at any role, so a more privileged
key does not help. It also carries a decision that is genuinely the author's:
the App Store name is globally unique and may already be taken. HAWKER's
upload.sh records both facts, and they were re-confirmed independently before
this file was written.

CREDENTIALS come from the environment and are never inlined or logged:

    set -a; source ~/.claude/skills/marcs-vibe-coding/credentials.env; set +a

    APPLE_TEAM_ID  ASC_KEY_ID  ASC_ISSUER_ID  ASC_KEY_PATH

--dry-run needs none of them and prints the exact requests that would be sent,
which is how this file was tested before a key existed.
"""

from __future__ import annotations

import base64
import hashlib
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

BASE = "https://api.appstoreconnect.apple.com/v1"

BUNDLE_ID = os.environ.get("GAWP_BUNDLE_ID", "com.mdeller.gawp")
BUNDLE_NAME = "GAWP"

# macOS only. `Package.swift` declares `.macOS(.v14)` and the renderer is Metal
# against a Mac window server, so there is no iOS target to share an identifier
# with. HAWKER deliberately shares one identifier across iOS, macOS and
# visionOS to get a single universal listing; GAWP has nothing to share with.
PLATFORM = "MAC_OS"

SIGNING_DIR = Path(os.environ.get("GAWP_SIGNING_DIR", Path.home() / ".gawp-signing"))

# THESE ENUM VALUES ARE THE ONE PART NOT YET CONFIRMED AGAINST THE LIVE API,
# because no credential existed when this was written. They are Apple's
# documented spellings for a Mac App Store submission:
#
#   DISTRIBUTION               "Apple Distribution", signs the .app
#   MAC_INSTALLER_DISTRIBUTION "3rd Party Mac Developer Installer", signs the .pkg
#   MAC_APP_STORE              the provisioning profile type
#
# HAWKER's ExportOptions.plist names exactly those two certificates in their
# human-readable form, which is corroboration rather than proof. If Apple
# refuses one, the error body lists the accepted values and `call` prints it in
# full for that reason.
CERTIFICATES = [
    ("DISTRIBUTION", "apple-distribution", "Apple Distribution"),
    ("MAC_INSTALLER_DISTRIBUTION", "mac-installer-distribution",
     "3rd Party Mac Developer Installer"),
]
PROFILE_TYPE = "MAC_APP_STORE"
PROFILE_NAME = "GAWP macOS App Store"

DRY = "--dry-run" in sys.argv
# **READ LIVE, REFUSE TO WRITE.** `--dry-run` sends nothing at all, which is
# the right guarantee for the portal commands and useless for `submit`: a
# rehearsal that reads nothing cannot get past its first lookup, so the
# requests it would aim at a real record are never shown. `--rehearse` does
# every GET for real and prints each write instead of sending it, which is
# the only way to read the plan for a change to a public listing before
# making it. It is a SEPARATE flag because `--dry-run`'s promise -- no
# credential is read -- is one the gate asserts and this one cannot keep.
REHEARSE = "--rehearse" in sys.argv


def token() -> str:
    key_id = os.environ.get("ASC_KEY_ID")
    issuer = os.environ.get("ASC_ISSUER_ID")
    key_path = os.environ.get("ASC_KEY_PATH")
    team = os.environ.get("APPLE_TEAM_ID")
    missing = [n for n, v in (
        ("APPLE_TEAM_ID", team), ("ASC_KEY_ID", key_id),
        ("ASC_ISSUER_ID", issuer), ("ASC_KEY_PATH", key_path)) if not v]
    if missing:
        sys.exit(
            "asc  not set: " + ", ".join(missing) + "\n"
            "asc  run: set -a; source "
            "~/.claude/skills/marcs-vibe-coding/credentials.env; set +a\n"
            "asc  or re-run with --dry-run, which needs no credentials")
    if not Path(key_path).is_file():
        sys.exit(f"asc  ASC_KEY_PATH does not exist: {key_path}")
    import jwt  # imported here so --dry-run works without PyJWT installed
    now = int(time.time())
    return jwt.encode(
        {"iss": issuer, "iat": now, "exp": now + 19 * 60,
         "aud": "appstoreconnect-v1"},
        Path(key_path).read_text(),
        algorithm="ES256",
        headers={"kid": key_id, "typ": "JWT"})


def call(method: str, path: str, body: dict | None = None, auth: str | None = None):
    if REHEARSE and method != "GET":
        print(f"would    {method} {path}")
        if body:
            print("          " + json.dumps(body, indent=2).replace("\n", "\n          "))
        return {"data": {"id": "<rehearsed>"}}
    if DRY:
        print(f"dry       {method} {path}")
        if body:
            # The CSR is thousands of characters and would bury the request, so
            # it is summarised. Nothing else is elided: a dry run that hides
            # the payload cannot be reviewed.
            shown = json.loads(json.dumps(body))
            attrs = shown.get("data", {}).get("attributes", {})
            if "csrContent" in attrs:
                attrs["csrContent"] = f"<PEM, {len(attrs['csrContent'])} chars>"
            print("          " + json.dumps(shown, indent=2).replace("\n", "\n          "))
        return {"data": []} if method == "GET" else {"data": {"id": "<dry-run>"}}
    request = urllib.request.Request(
        f"{BASE}{path}", method=method,
        data=json.dumps(body).encode() if body else None,
        headers={"Authorization": f"Bearer {auth}",
                 "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            raw = response.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as error:
        # THE FULL BODY, ALWAYS. Apple's 409s and 403s explain themselves in
        # the payload and say nothing useful in the status line, and the
        # accepted values for a rejected enum are listed there.
        detail = error.read().decode("utf-8", "replace")
        raise RuntimeError(f"{method} {path} -> {error.code}: {detail}") from None


def ensure_bundle_id(auth):
    found = {i["attributes"]["identifier"]: i["id"]
             for i in call("GET", "/bundleIds?limit=200", auth=auth).get("data", [])}
    if BUNDLE_ID in found:
        print(f"asc       bundle id {BUNDLE_ID} already registered")
        return found[BUNDLE_ID]
    created = call("POST", "/bundleIds", {
        "data": {"type": "bundleIds", "attributes": {
            "identifier": BUNDLE_ID, "name": BUNDLE_NAME,
            "platform": PLATFORM}}}, auth=auth)
    print(f"asc       registered {BUNDLE_ID}")
    return created["data"]["id"]


def _spki_fingerprint(argv: list[str], data: bytes | None = None) -> str | None:
    """SHA-256 of a public key, normalised through DER so two spellings of the
    same key compare equal. Returns None rather than raising: a fingerprint
    that cannot be taken must read as 'no match', never as a match."""
    try:
        pub = subprocess.run(argv, input=data, capture_output=True,
                             check=True).stdout
        der = subprocess.run(["openssl", "pkey", "-pubin", "-outform", "DER"],
                             input=pub, capture_output=True, check=True).stdout
    except (OSError, subprocess.CalledProcessError):
        return None
    return hashlib.sha256(der).hexdigest() if der else None


def local_key_fingerprint(csr_stem: str) -> str | None:
    key = SIGNING_DIR / f"{csr_stem}.key"
    if not key.is_file():
        return None
    return _spki_fingerprint(["openssl", "rsa", "-in", str(key), "-pubout"])


def certificate_fingerprint(content_b64: str) -> str | None:
    if not content_b64:
        return None
    try:
        der = base64.b64decode(content_b64)
    except (ValueError, TypeError):
        return None
    return _spki_fingerprint(
        ["openssl", "x509", "-inform", "DER", "-pubkey", "-noout"], der)


def keychain_identities() -> str:
    """Every identity this login keychain can sign with. Read-only."""
    try:
        return subprocess.run(["security", "find-identity", "-v"],
                              capture_output=True, text=True,
                              check=False).stdout
    except OSError:
        return ""


def save_certificate(cert: dict, csr_stem: str, human: str) -> None:
    """Write the issued certificate next to the private key that matches it.

    Apple serves the certificate as often as asked, so this is a convenience
    rather than the one chance; the private key beside it is the irreplaceable
    half. `scripts/install-cert.sh` pairs the two into the keychain.
    """
    content = cert.get("attributes", {}).get("certificateContent")
    if not content:
        print(f"asc       {human}: Apple returned no certificateContent, so "
              f"nothing was saved. Download it from the portal.")
        return
    out = SIGNING_DIR / f"{csr_stem}.cer"
    out.write_bytes(base64.b64decode(content))
    out.chmod(0o600)
    print(f"asc       wrote {out}")


def ensure_certificates(auth):
    """A certificate of each type exists AND THIS MACHINE HOLDS ITS KEY.

    THE QUESTION THAT MATTERS IS NOT 'DOES A CERTIFICATE EXIST'. The first
    version asked the portal whether a certificate of the right type was
    listed, found two issued in August, printed 'already exists' for both and
    exited 0. Their private keys are not on this machine. The portal was
    complete and nothing could be signed, and the profile was then bound to a
    certificate with no key, which fails much later at `codesign` with an
    error that never mentions certificates.

    So the test is the public key: a certificate counts only when it was
    issued against a key in SIGNING_DIR. Anything else is a certificate
    belonging to another machine, and the right answer is to ask for one more,
    not to report success.
    """
    existing: dict[str, list[tuple]] = {}
    for item in call("GET", "/certificates?limit=200", auth=auth).get("data", []):
        a = item["attributes"]
        existing.setdefault(a["certificateType"], []).append(
            (item["id"], a.get("displayName"),
             certificate_fingerprint(a.get("certificateContent", ""))))
    ids = {}
    for cert_type, csr_stem, human in CERTIFICATES:
        mine = local_key_fingerprint(csr_stem)
        match = None
        if mine:
            match = next((c for c in existing.get(cert_type, [])
                          if c[2] == mine), None)
        if match:
            print(f"asc       {human}: already issued against this machine's key")
            ids[cert_type] = match[0]
        else:
            others = existing.get(cert_type, [])
            if others:
                print(f"asc       {human}: {len(others)} already issued, NONE "
                      f"against a key in {SIGNING_DIR}.")
                print(f"asc       those belong to another machine and cannot "
                      f"sign here. Asking Apple for one that can.")
            csr = SIGNING_DIR / f"{csr_stem}.csr"
            if not csr.is_file():
                sys.exit(f"asc       no signing request at {csr}\n"
                         f"asc       run: ./scripts/make-csr.sh")
            created = call("POST", "/certificates", {
                "data": {"type": "certificates", "attributes": {
                    "certificateType": cert_type,
                    "csrContent": csr.read_text()}}}, auth=auth)
            ids[cert_type] = created["data"]["id"]
            print(f"asc       created {human}")
            if not DRY:
                save_certificate(created["data"], csr_stem, human)
        # ISSUED IS NOT INSTALLED. codesign reads the keychain, not the portal.
        if not DRY and human not in keychain_identities():
            print(f"asc       {human} IS NOT IN THE KEYCHAIN. Nothing can be "
                  f"signed with it until it is:")
            print(f"asc         ./scripts/install-cert.sh")
    return ids


def save_profile(profile: dict) -> None:
    """Write the profile where `bundle.sh` can embed it.

    A Mac App Store build carries the profile inside the bundle as
    `Contents/embedded.provisionprofile`, so having one in the portal is not
    enough either: it has to be on disk. It is not a secret (it holds the
    public certificates and the entitlements, no private key), but it is
    account-specific, so it goes beside the keys rather than into the
    repository.
    """
    content = profile.get("attributes", {}).get("profileContent")
    if not content:
        print("asc       the profile carried no content, so nothing was "
              "saved. Download it from the portal if a build needs it.")
        return
    out = SIGNING_DIR / "GAWP-macOS-App-Store.provisionprofile"
    try:
        out.write_bytes(base64.b64decode(content))
    except OSError as error:
        print(f"asc       could not write {out}: {error}")
        return
    print(f"asc       wrote {out}")


def ensure_profile(auth, bundle_ref, cert_ids):
    """A profile for this App ID that lists the certificate we can sign with.

    A PROFILE THAT EXISTS IS NOT A PROFILE THAT WORKS. The first version
    returned the moment it found one with the right name. The profile created
    today carried the right name and the wrong certificate: it was bound to a
    DISTRIBUTION certificate issued in August whose private key is on another
    machine. Xcode and `codesign` both refuse a profile that does not list the
    signing identity, and the message blames the profile rather than the
    certificate inside it.

    Profiles cannot be edited, only replaced, so a mismatch is deleted and
    recreated and both steps are printed.
    """
    want = cert_ids["DISTRIBUTION"]
    found = None
    for item in call("GET", "/profiles?limit=200", auth=auth).get("data", []):
        if item["attributes"]["name"] == PROFILE_NAME:
            found = item
            break
    if found:
        listed = [c["id"] for c in call(
            "GET", f"/profiles/{found['id']}/certificates", auth=auth
        ).get("data", [])]
        if want in listed:
            print(f"asc       profile '{PROFILE_NAME}' already lists this "
                  f"machine's certificate")
            if not DRY:
                save_profile(call("GET", f"/profiles/{found['id']}", auth=auth)
                             .get("data", {}))
            return found["id"]
        print(f"asc       profile '{PROFILE_NAME}' exists but lists "
              f"{len(listed)} certificate(s), none of them the one this "
              f"machine can sign with.")
        print("asc       a profile cannot be edited, so it is replaced:")
        call("DELETE", f"/profiles/{found['id']}", auth=auth)
        print(f"asc       deleted the old '{PROFILE_NAME}'")
    # The profile binds the App ID to the APP signing certificate only. The
    # installer certificate signs the .pkg and is not part of a profile; a
    # profile that lists it is rejected.
    created = call("POST", "/profiles", {
        "data": {"type": "profiles",
                 "attributes": {"name": PROFILE_NAME,
                                "profileType": PROFILE_TYPE},
                 "relationships": {
                     "bundleId": {"data": {"type": "bundleIds", "id": bundle_ref}},
                     "certificates": {"data": [
                         {"type": "certificates", "id": want}]}}}},
        auth=auth)
    print(f"asc       created profile '{PROFILE_NAME}'")
    if not DRY:
        save_profile(created.get("data", {}))
    return created["data"]["id"]


def status(auth):
    apps = call("GET", f"/apps?filter[bundleId]={BUNDLE_ID}", auth=auth)
    data = apps.get("data", [])
    if not data:
        print(f"asc       NO APP RECORD for {BUNDLE_ID}")
        print("asc       create it once at https://appstoreconnect.apple.com")
        print("asc       Apps -> + -> New App -> macOS. Fields: APPSTORE.md")
        return 1
    for app in data:
        a = app["attributes"]
        print(f"asc       record exists: {a.get('name')}  sku={a.get('sku')}")
    return 0



def versions(auth):
    """**WHETHER A RELEASE IS GOING ANYWHERE, which builds never answer.**

    `status` says the app record exists and `upload.sh` says the build is
    VALID, and on 2026-12-10 nine VALID builds sat behind one queued
    version record three weeks older than any of them (`APPSTORE.md`, "The
    version record is not the build"). A build at Apple is not a build
    shipping.

    The version's own `createdDate` does not answer it either: a record
    made on 2026-11-22, renamed and given a newer build, still reports
    2026-11-22, which reads as nineteen days in a queue when the live
    submission is a day old. So the submissions are printed beside it, and
    a withdrawn one is distinguished from a rejected one -- a withdrawal
    leaves the item `REMOVED` and the submission `COMPLETE`, which looks
    like a finished review until the item is read.

    Read-only: every request here is a GET.
    """
    apps = call("GET", f"/apps?filter[bundleId]={BUNDLE_ID}", auth=auth)
    data = apps.get("data", [])
    if not data:
        print(f"asc       NO APP RECORD for {BUNDLE_ID}")
        return 1
    app = data[0]
    aid = app["id"]
    print(f"asc       {app['attributes'].get('name')}  ({aid})")

    found = call("GET", f"/apps/{aid}/appStoreVersions?limit=10", auth=auth)
    records = found.get("data", [])
    if not records:
        print("asc       NO VERSION RECORD. A build with no record ships "
              "nowhere; make one at appstoreconnect.apple.com.")
    for rec in records:
        a = rec["attributes"]
        print(f"asc       version {a.get('versionString')}  "
              f"{a.get('appStoreState')}  "
              f"release={a.get('releaseType')}  "
              f"record created {(a.get('createdDate') or '')[:10]}")
        got = call("GET", f"/appStoreVersions/{rec['id']}/build", auth=auth)
        inside = got.get("data")
        if inside:
            b = inside["attributes"]
            print(f"asc         build {b.get('version')} "
                  f"{b.get('processingState')}")
        else:
            print("asc         no build attached — this record ships nothing")

    subs = call("GET", f"/apps/{aid}/reviewSubmissions?limit=10",
                auth=auth).get("data", [])
    if not subs:
        print("asc       no review submission, ever")
    for sub in subs:
        a = sub["attributes"]
        items = call("GET", f"/reviewSubmissions/{sub['id']}/items?limit=20",
                     auth=auth).get("data", [])
        states = ", ".join(i["attributes"].get("state", "?") for i in items)
        print(f"asc       submitted {(a.get('submittedDate') or '')[:19]}  "
              f"{a.get('state')}  items: {states or 'none'}")
        if a.get("state") == "COMPLETE" and "REMOVED" in states:
            print("asc         withdrawn, not reviewed")

    newest = call("GET", f"/apps/{aid}/builds?limit=200",
                  auth=auth).get("data", [])
    # **SORTED HERE, NOT BY APPLE.** `sort=-uploadedDate` is a 400 on this
    # endpoint and an unsorted request returns the OLDEST first, so asking
    # for five gives five builds from months ago that look like the latest.
    newest.sort(key=lambda r: r["attributes"].get("uploadedDate") or "",
                reverse=True)
    for r in newest[:5]:
        a = r["attributes"]
        print(f"asc       build {a.get('version')}  "
              f"{a.get('processingState')}  "
              f"uploaded {(a.get('uploadedDate') or '')[:19]}  "
              f"expired={a.get('expired')}")
    return 0


def testflight(auth):
    """**WHETHER THE BUILD IS INSTALLABLE, which VALID does not answer.**

    `versions` was written for the lesson that a VALID build is not a
    released version. This is the same lesson one surface over: a VALID
    build is not a build a TESTER can install, and on a release that is
    TestFlight-only — Marc's instruction for 1.81 — that is the only
    question worth asking.

    Three things can hold a processed build out of TestFlight, and none of
    them shows up in `processingState`:

      - **export compliance unanswered.** The build sits as "Missing
        Compliance" in TestFlight and cannot be installed. It reads as
        `usesNonExemptEncryption: null` here; `false` is answered-and-exempt.
      - **no group has it.** An internal group with `hasAccessToAllBuilds`
        receives every build automatically; without one, a build belongs to
        nobody until someone assigns it in the web UI.
      - **it is expired.** Ninety days after upload, silently.

    `buildBetaDetail.internalBuildState` is the field that actually says
    yes: `IN_BETA_TESTING` means installable now. `PROCESSING`,
    `MISSING_EXPORT_COMPLIANCE` and `READY_FOR_BETA_TESTING` all mean not
    yet, for three different reasons worth distinguishing.

    **WHY IT IS A COMMAND AND NOT A SCRIPT RUN TWICE.** `APPSTORE.md` says
    of the version questions: *"it was read with a throwaway script twice.
    It is worth a command."* This was read with a throwaway script for the
    third time on 2026-12-15, to answer "is 1.81 actually in TestFlight?"
    after `upload.sh` said "delivered" — which is true and is not an
    answer. The script is deleted and this is here instead.

    Read-only: every request is a GET, and `betaGroups` is read from the
    app rather than from the build, because `/builds/<id>/betaGroups` is a
    403 for this key — "the relationship does not allow this operation".
    """
    apps = call("GET", f"/apps?filter[bundleId]={BUNDLE_ID}", auth=auth)
    data = apps.get("data", [])
    if not data:
        print(f"asc       NO APP RECORD for {BUNDLE_ID}")
        return 1
    aid = data[0]["id"]
    print(f"asc       {data[0]['attributes'].get('name')}  ({aid})")

    groups = call("GET", f"/apps/{aid}/betaGroups?limit=50",
                  auth=auth).get("data", [])
    if not groups:
        print("asc       NO BETA GROUP. A build with no group reaches no "
              "tester, whatever its state.")
    auto_internal = False
    for g in groups:
        a = g["attributes"]
        kind = "internal" if a.get("isInternalGroup") else "external"
        every = a.get("hasAccessToAllBuilds")
        if a.get("isInternalGroup") and every:
            auto_internal = True
        print(f"asc       group {a.get('name')!r}  {kind}  "
              f"every build={every}")
    if groups and not auto_internal:
        print("asc       no internal group takes every build, so each one "
              "needs assigning by hand")

    builds = call("GET", f"/apps/{aid}/builds?limit=200",
                  auth=auth).get("data", [])
    # Same reason as in `versions`: sort=-uploadedDate is a 400 here and the
    # unsorted order is oldest first.
    builds.sort(key=lambda r: r["attributes"].get("uploadedDate") or "",
                reverse=True)
    ok = False
    for r in builds[:5]:
        a = r["attributes"]
        enc = a.get("usesNonExemptEncryption")
        compliance = ("UNANSWERED — this alone keeps it out of TestFlight"
                      if enc is None else
                      "answered, exempt" if enc is False else
                      "answered, non-exempt")
        detail = call("GET", f"/builds/{r['id']}/buildBetaDetail",
                      auth=auth).get("data")
        inner = (detail or {}).get("attributes", {})
        state = inner.get("internalBuildState") or "unknown"
        print(f"asc       build {a.get('version')}  {a.get('processingState')}"
              f"  internal={state}  expired={a.get('expired')}")
        print(f"asc         export compliance: {compliance}")
        if inner.get("autoNotifyEnabled") is False:
            print("asc         testers were NOT notified (autoNotify off)")
        if state == "IN_BETA_TESTING" and not a.get("expired"):
            if not ok:
                print(f"asc         installable now by internal testers")
            ok = True
    if not ok:
        print("asc       NO build is in beta testing. Uploaded is not "
              "installed; read the states above for which of the three "
              "holds applies.")
        return 1
    return 0


EDITABLE_STATES = ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED",
                   "REJECTED", "METADATA_REJECTED", "INVALID_BINARY")


def make_editable(auth, aid: str, rid: str) -> None:
    """**WITHDRAW WHAT IS HOLDING THE QUEUE, AND WAIT FOR THE RECORD.**

    A record in review cannot be renamed, given another build, or have
    its review notes rewritten, so this comes first and is the step that
    costs the queue position.

    **A CANCELLATION IS NOT INSTANT.** The record stays WAITING_FOR_REVIEW
    for a few seconds after the PATCH is accepted, and a rename sent into
    that window is a 409 that leaves the queue position given up and the
    record still carrying the old version -- the worst of both.

    **SHARED WITH THE `withdraw` COMMAND ON PURPOSE.** It was inline in
    `submit`, and `withdraw` exists because the review NOTES have to be
    written while the record is editable and `submit` leaves no gap: it
    withdraws and re-submits in one pass, so notes written after it are
    refused and notes written before it never had an editable record to
    land on. Two copies of this sequence would be two sequences; the
    queue position is too expensive to give up twice because one of them
    drifted.
    """
    holding = ("WAITING_FOR_REVIEW", "IN_REVIEW", "READY_FOR_REVIEW",
               "UNRESOLVED_ISSUES")
    subs = call("GET", f"/apps/{aid}/reviewSubmissions?limit=10",
                auth=auth).get("data", [])
    for sub in subs:
        if sub["attributes"].get("state") in holding:
            print(f"asc       withdrawing submission {sub['id']} "
                  f"({sub['attributes'].get('state')}) — this gives up its "
                  "place in the queue")
            call("PATCH", f"/reviewSubmissions/{sub['id']}",
                 {"data": {"type": "reviewSubmissions", "id": sub["id"],
                           "attributes": {"canceled": True}}}, auth=auth)
    if REHEARSE:
        return
    for attempt in range(30):
        now = call("GET", f"/appStoreVersions/{rid}",
                   auth=auth)["data"]["attributes"].get("appStoreState")
        if now in EDITABLE_STATES:
            print(f"asc       record is {now}; editable")
            return
        print(f"asc       record still {now}, waiting ({attempt + 1}/30)")
        time.sleep(4)
    sys.exit("asc       the record never became editable; the "
             "submission was withdrawn and NOTHING ELSE CHANGED. "
             "Re-run this command once it settles.")


def one_open_record(auth, aid: str):
    """The single version record not yet on the store, or a refusal."""
    records = call("GET", f"/apps/{aid}/appStoreVersions?limit=10",
                   auth=auth).get("data", [])
    live = [r for r in records
            if r["attributes"].get("appStoreState") == "READY_FOR_SALE"]
    open_ = [r for r in records
             if r["attributes"].get("appStoreState") != "READY_FOR_SALE"]
    if len(open_) != 1:
        sys.exit(f"asc       want exactly one record not yet on the store, "
                 f"found {len(open_)} (and {len(live)} live)")
    return open_[0]


def withdraw(auth) -> int:
    """**TAKE THE APP OUT OF THE REVIEW QUEUE AND STOP THERE.**

    So the listing and the review notes can be written before the next
    submission rather than after it, which is the order that works:
    `listing.sh` refuses to write while a record is in review, and that
    refusal exits 0, so nothing retries it and a stale note ships.

    It gives up the queue position, which is why it is its own command
    with its own invocation rather than a step inside something else.
    """
    apps = call("GET", f"/apps?filter[bundleId]={BUNDLE_ID}", auth=auth)
    data = apps.get("data", [])
    if not data:
        sys.exit(f"asc       no app for {BUNDLE_ID}")
    aid = data[0]["id"]
    print(f"asc       {data[0]['attributes'].get('name')}  ({aid})")
    rec = one_open_record(auth, aid)
    state = rec["attributes"].get("appStoreState")
    print(f"asc       record {rec['attributes'].get('versionString')}  {state}")
    if state in EDITABLE_STATES:
        print("asc       already editable; nothing withdrawn")
        return 0
    make_editable(auth, aid, rec["id"])
    return 0


def submit(auth, want: str):
    """**PUT A NAMED VERSION IN FRONT OF THE REVIEW QUEUE.**

    Marc's decision of 2026-12-11 (`decisions/appstore-queue` = `newest`):
    the first build the public sees should be the good one, and the queue
    position 1.72 had already waited for is the price. This performs that
    trade and nothing else.

    **It renames the record rather than making a new one.** A version
    record carries the screenshots, the description, the support URL and
    the age rating; a new record carries none of them and every one would
    have to be entered again by hand. The record already went 1.62 -> 1.72
    this way. So the sequence is: withdraw whatever is holding the queue,
    rename the record, attach the build, replace the release notes, submit.

    **The version string is an argument, never derived.** Every write below
    is aimed at the one record this app has, and a mistake in choosing it
    changes a public listing. Naming it on the command line means the
    caller and the log agree on what was meant, and `--dry-run` prints
    every request before any of them is sent.

    Refusals, each because the alternative is a half-finished listing:
    a build that is not VALID; a build whose own short version string is
    not `want` (the build number IS the minor version here, and this is
    where that scheme is checked rather than assumed); more than one
    record not yet on the store; a record already READY_FOR_SALE.
    """
    apps = call("GET", f"/apps?filter[bundleId]={BUNDLE_ID}", auth=auth)
    data = apps.get("data", [])
    if not data:
        sys.exit(f"asc       NO APP RECORD for {BUNDLE_ID}; nothing to submit")
    aid = data[0]["id"]
    print(f"asc       {data[0]['attributes'].get('name')}  ({aid})")

    # The build number is the minor version, by BUILD.md's scheme. Derived
    # for the lookup, then CHECKED against the build's own short version:
    # a scheme that is assumed is a scheme that silently stops holding.
    number = want.split(".")[-1]
    found = call("GET", f"/builds?filter[app]={aid}&filter[version]={number}",
                 auth=auth).get("data", [])
    if DRY and not found:
        print(f"dry       (no build read back; would use build {number})")
        build_id = "<dry-run>"
    else:
        if len(found) != 1:
            sys.exit(f"asc       want exactly one build numbered {number}, "
                     f"found {len(found)}")
        build = found[0]
        state = build["attributes"].get("processingState")
        if state != "VALID":
            sys.exit(f"asc       build {number} is {state}, not VALID; "
                     "a record cannot take it")
        short = call("GET", f"/builds/{build['id']}/preReleaseVersion",
                     auth=auth).get("data", {}).get("attributes", {}).get("version")
        if short != want:
            sys.exit(f"asc       build {number} carries version {short}, "
                     f"not {want}; refusing to mismatch the record")
        build_id = build["id"]
        print(f"asc       build {number} VALID, carries {short}")

    records = call("GET", f"/apps/{aid}/appStoreVersions?limit=10",
                   auth=auth).get("data", [])
    live = [r for r in records
            if r["attributes"].get("appStoreState") == "READY_FOR_SALE"]
    open_ = [r for r in records
             if r["attributes"].get("appStoreState") != "READY_FOR_SALE"]
    if DRY and not open_:
        print("dry       (no record read back; would rename it and attach "
              f"build {number})")
        return 0
    if len(open_) != 1:
        sys.exit(f"asc       want exactly one record not yet on the store, "
                 f"found {len(open_)} (and {len(live)} live)")
    rec = open_[0]
    rid = rec["id"]
    was = rec["attributes"].get("versionString")
    print(f"asc       record {was}  {rec['attributes'].get('appStoreState')}")

    make_editable(auth, aid, rid)

    if was != want:
        print(f"asc       renaming the record {was} -> {want}")
        call("PATCH", f"/appStoreVersions/{rid}",
             {"data": {"type": "appStoreVersions", "id": rid,
                       "attributes": {"versionString": want}}}, auth=auth)
    print(f"asc       attaching build {number}")
    call("PATCH", f"/appStoreVersions/{rid}/relationships/build",
         {"data": {"type": "builds", "id": build_id}}, auth=auth)

    # **"What's New" EXISTS ONLY FOR AN UPDATE.** On an app that has never
    # been released there is nothing to be new since, and Apple answers the
    # PATCH with 409 STATE_ERROR, "Attribute 'whatsNew' cannot be edited at
    # this time" -- which stopped this command half way through on
    # 2026-12-11, after the queue position had been given up. The release
    # notes still reach people through TestFlight, which has its own field;
    # it is the store listing's description that carries the first release.
    notes = Path("resources/appstore/release-notes.txt")
    if not live:
        print("asc       no released version yet, so this record is the "
              "FIRST release and has no 'What's New' — the notes stay in "
              "TestFlight and the listing keeps its description")
    elif notes.exists():
        text = notes.read_text().strip()
        locs = call("GET", f"/appStoreVersions/{rid}/appStoreVersionLocalizations",
                    auth=auth).get("data", [])
        for loc in locs:
            print(f"asc       release notes -> "
                  f"{loc['attributes'].get('locale')} ({len(text)} chars)")
            call("PATCH", f"/appStoreVersionLocalizations/{loc['id']}",
                 {"data": {"type": "appStoreVersionLocalizations",
                           "id": loc["id"],
                           "attributes": {"whatsNew": text}}}, auth=auth)
    else:
        print(f"asc       NO {notes}; the record keeps the notes it has")

    made = call("POST", "/reviewSubmissions",
                {"data": {"type": "reviewSubmissions",
                          "attributes": {"platform": "MAC_OS"},
                          "relationships": {
                              "app": {"data": {"type": "apps", "id": aid}}}}},
                auth=auth)
    sid = made.get("data", {}).get("id")
    call("POST", "/reviewSubmissionItems",
         {"data": {"type": "reviewSubmissionItems",
                   "relationships": {
                       "reviewSubmission": {"data": {"type": "reviewSubmissions",
                                                     "id": sid}},
                       "appStoreVersion": {"data": {"type": "appStoreVersions",
                                                    "id": rid}}}}},
         auth=auth)
    call("PATCH", f"/reviewSubmissions/{sid}",
         {"data": {"type": "reviewSubmissions", "id": sid,
                   "attributes": {"submitted": True}}}, auth=auth)
    print(f"asc       {want} submitted for review (submission {sid})")
    return 0


USAGE = ("asc       commands: all, status, versions, testflight,\nasc                 withdraw, submit <version>, bundle-id, certificates, profile\n"
         "asc       flags:    --dry-run (sends nothing), "
         "--rehearse (reads live, writes nothing)")


def main() -> int:
    # AN UNKNOWN FLAG IS NOT A NO-OP. The first version filtered every
    # `--something` out of argv and took the first remaining word as the
    # command, so `asc.py --help` left no words at all and ran the default,
    # which is `all`: a request for the usage text performed live portal
    # writes. Anything not understood now stops before a credential is read.
    flags = [a for a in sys.argv[1:] if a.startswith("-")]
    for flag in flags:
        if flag in ("-h", "--help"):
            print(USAGE)
            return 0
        if flag not in ("--dry-run", "--rehearse"):
            sys.exit(f"asc       unknown flag '{flag}'\n{USAGE}")
    args = [a for a in sys.argv[1:] if not a.startswith("-")]
    if args[:1] != ["submit"] and len(args) > 1:
        sys.exit(f"asc       one command at a time, got: {' '.join(args)}\n{USAGE}")
    command = args[0] if args else "all"
    if DRY and REHEARSE:
        sys.exit("asc       --dry-run and --rehearse mean different things; "
                 "pick one")
    if DRY:
        print("dry       NO CREDENTIALS USED, NOTHING SENT")
    if REHEARSE:
        print("rehearse  READS ARE REAL, NOTHING WILL BE WRITTEN")
    auth = None if DRY else token()
    # `submit` is the one command that takes an argument, and it is required:
    # it names the version every write below aims at. See `submit`.
    if command == "submit":
        if len(args) != 2:
            sys.exit("asc       submit needs the version string, "
                     "e.g. 'submit 1.77'\n" + USAGE)
        return submit(auth, args[1])
    if command == "withdraw":
        return withdraw(auth)
    if command == "status":
        return status(auth)
    if command == "versions":
        return versions(auth)
    if command == "testflight":
        return testflight(auth)
    if command in ("all", "bundle-id", "certificates", "profile"):
        bundle_ref = None
        cert_ids = {}
        if command in ("all", "bundle-id"):
            bundle_ref = ensure_bundle_id(auth)
        if command in ("all", "certificates"):
            cert_ids = ensure_certificates(auth)
        if command in ("all", "profile"):
            if bundle_ref is None or not cert_ids:
                sys.exit("asc       'profile' needs the bundle id and "
                         "certificates; run 'all'")
            ensure_profile(auth, bundle_ref, cert_ids)
        if command == "all":
            # EXIT 0 WHEN THE PORTAL WORK SUCCEEDED, even though the app record
            # does not exist. Those are different questions, and conflating
            # them made `all` exit 1 on a complete success, which under `set -e`
            # aborted the caller. `status` alone still exits 1 for a missing
            # record, because that IS the question it is asked.
            print("asc       portal work done; the app record stays manual")
            status(auth)
            return 0
        return 0
    sys.exit(f"asc       unknown command '{command}'\n{USAGE}")


if __name__ == "__main__":
    sys.exit(main())
