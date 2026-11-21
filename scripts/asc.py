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

import json
import os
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


def ensure_certificates(auth):
    have = {}
    for item in call("GET", "/certificates?limit=200", auth=auth).get("data", []):
        have.setdefault(item["attributes"]["certificateType"], item["id"])
    ids = {}
    for cert_type, csr_stem, human in CERTIFICATES:
        if cert_type in have:
            print(f"asc       {human} already exists")
            ids[cert_type] = have[cert_type]
            continue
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
    return ids


def ensure_profile(auth, bundle_ref, cert_ids):
    for item in call("GET", "/profiles?limit=200", auth=auth).get("data", []):
        if item["attributes"]["name"] == PROFILE_NAME:
            print(f"asc       profile '{PROFILE_NAME}' already exists")
            return item["id"]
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
                         {"type": "certificates", "id": cert_ids["DISTRIBUTION"]}]}}}},
        auth=auth)
    print(f"asc       created profile '{PROFILE_NAME}'")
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


def main() -> int:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    command = args[0] if args else "all"
    if DRY:
        print("dry       NO CREDENTIALS USED, NOTHING SENT")
    auth = None if DRY else token()
    if command == "status":
        return status(auth)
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
    sys.exit(f"asc       unknown command '{command}'\n"
             "asc       commands: all, status, bundle-id, certificates, profile\n"
             "asc       flags: --dry-run")


if __name__ == "__main__":
    sys.exit(main())
