# GATE: G4 (publish) — the demo runs; App Store still open

> ## RESOLVED, 2026-11-21 14:05: the app starts
>
> For about forty-five minutes the notarized app hung in
> `_libsecinit_appsandbox` and never reached `main`, reproducibly, a dozen
> times over. It then stopped doing so, with no logout, no reboot, no change
> to the artefact, and with `secinitd` keeping the same pid throughout. The
> stuck request drained on its own.
>
> **The remedy recorded here while it was open was wrong, and is corrected
> rather than quietly dropped:** `launchctl kickstart -k
> user/$UID/com.apple.secinitd` answers *"150: Operation not permitted while
> System Integrity Protection is engaged"*, and SIP is on by default. Logging
> out is what would have ended that daemon. Two wrong remedies were put in
> front of Marc in one session, this and the Program License Agreement, and
> both were published without being run.
>
> The diagnosis itself held: three bundles identical apart from
> `CFBundleIdentifier` showed the fault was host state and not the app, so
> nothing was changed about the app to chase it. Had that experiment not been
> run, the obvious move would have been to alter the identifier or the
> entitlements, and whatever was altered last would have appeared to fix it.
>
> `scripts/launch-check.sh` passes on the shipped zip, and the `── launch ──`
> CI stage asks the question on every run.

## 2026-11-21, later: the key exists and the portal is half done

Marc generated the App Store Connect key and filled the file in. Verified
without printing any of it:

```
APPLE_TEAM_ID    10 chars   AAAA#AAA#A
ASC_KEY_ID       10 chars   ###AAAAA##
ASC_ISSUER_ID    36 chars   ##a##a##-####-##a#-a###-aa####a#aa##
ASC_KEY_PATH     $HOME/.config/marcdeller/keys/AuthKey_<id>.p8   mode 600, 257 bytes
openssl pkey -noout                                 parses, P-256
~/.config/marcdeller            700
~/.config/marcdeller/keys       700
credentials.env                 600
```

**The API answers.** `./scripts/asc-env.sh status` reaches Apple, signs its
own JWT and gets a real reply (no app record yet, which is the true answer).
That settles the earlier question of whether a key could be bootstrapped: it
could not, and now that one exists everything Apple allows over the API works
on the first attempt.

### What is now registered

Read back from the live API, not from what the script claimed:

| | |
|---|---|
| App ID | `com.mdeller.gawp`, name GAWP, id `32378H2B4G` |
| Profile | `GAWP macOS App Store`, MAC_APP_STORE, ACTIVE, exactly one |
| Certificates | see the defect below: the two that exist are not usable here |

### Two defects, both found by running the thing

**1. `asc.py --help` performed a live run.** Flags were stripped from `argv`
and the first remaining word taken as the command, so a line with nothing but
flags left no words and fell through to the default, which is `all`. A request
for the usage text registered an App ID and created a provisioning profile.
Nothing was lost (both were wanted, and the operations are idempotent) but the
mechanism would have been just as happy to do something unwanted. Unknown
flags now stop the program before a credential is read, and the `── asc ──`
stage asserts that `--help` prints usage and sends nothing.

**2. "Apple Distribution already exists" was true and useless.** The check
asked the portal whether a certificate of the right type was listed. Two are:
a DISTRIBUTION and a MAC_INSTALLER_DISTRIBUTION issued on 26 and 27 August.
**Their private keys are not on this machine.** `security find-identity -v`
lists exactly one identity, the Developer ID Application certificate that
notarized the demo. So the portal read as complete, the profile was bound to a
certificate with no key, and the first thing to notice would have been
`codesign` failing with an error that never mentions certificates.

The check now compares public keys: a certificate counts only when it was
issued against a key in `~/.gawp-signing`. Anything else belongs to another
machine, and the right move is to ask Apple for one more, not to report
success. `scripts/install-cert.sh` pairs an issued certificate with its key in
the login keychain and refuses a mismatched pair before importing anything,
because importing one succeeds and silently creates no identity.

Both guards were proved in both directions: with the subject broken each one
fails, and the CI stage now points the install test at a keychain path that
does not exist, so a future regression cannot reach the login keychain.

### DONE: both certificates are issued, installed and valid

Marc ran the two commands. What happened is worth keeping, because the first
answer was wrong in a way that looked like success:

```
asc       Apple Distribution: 1 already issued, NONE against a key in ~/.gawp-signing.
asc       those belong to another machine and cannot sign here. Asking Apple for one that can.
asc       created Apple Distribution
asc       wrote ~/.gawp-signing/apple-distribution.cer
```

The new guard did its job on its first live run: it refused to accept the
August certificate and asked for one against this machine's key. Apple issued
both without complaint, so there was no certificate limit to argue about and
nothing to revoke.

**Then the import produced no identity**, and two further defects came out of
that one message.

**`security import -f openssl` cannot read these keys.** That format means
OpenSSL *DER*; `make-csr.sh` writes PEM-armoured PKCS#8. The import failed on
every run. It was also written `|| true`, so the failure was swallowed and the
script blamed Keychain Access for something it had done itself. The certificate
and key are now bundled into a PKCS#12, which is the only form that makes the
keychain pair them into an identity, and the import's own error is printed.

**The missing piece was the issuing intermediate.** Both certificates are
signed by *Apple Worldwide Developer Relations Certification Authority, G3*.
The only WWDR intermediate on this Mac was the **G1, which expired on 7
February 2023** and carries the *same common name*. So the certificate
imported, paired with its key, and was still not a valid identity, because
nothing could chain it to the Apple Root CA.

That same-name detail killed the obvious fix. A pre-flight check for "is the
issuer's common name in a keychain" **passed** while the identity was invalid,
which is a guard an expired certificate satisfies. It was written, caught in
the act and deleted; the question is now asked the one way that cannot be
fooled, which is the keychain's own verdict, and the failure message prints
every installed intermediate of that name with its dates.

`AppleWWDRCAG3.cer` (1,109 bytes, from www.apple.com/certificateauthority/,
subject *WWDR CA G3*, issuer *Apple Root CA*, valid to February 2030) was
verified against the Apple Root CA already in the system roots, then imported
into the **login** keychain only. No trust settings changed, no `sudo`, and
nothing written to the System keychain. The leaf certificates themselves
cannot be checked with `openssl verify`, which reports *unhandled critical
extension* on Apple's own code-signing extension; the intermediate verifies
`OK` against that root, and macOS's verdict is the one that matters:

```
1) Developer ID Application: Marc Deller (SYNV8TWB5Z)
2) Apple Distribution: Marc Deller (SYNV8TWB5Z)
3) 3rd Party Mac Developer Installer: Marc Deller (SYNV8TWB5Z)
   3 valid identities found
```

### The profile was wrong too, and said so itself

With a usable certificate in hand, `./scripts/asc-env.sh all` printed:

```
asc       profile 'GAWP macOS App Store' exists but lists 1 certificate(s),
          none of them the one this machine can sign with.
asc       a profile cannot be edited, so it is replaced:
asc       deleted the old 'GAWP macOS App Store'
asc       created profile 'GAWP macOS App Store'
```

Read back from the API: MAC_APP_STORE, ACTIVE, bound to `com.mdeller.gawp`,
listing the DISTRIBUTION certificate whose key is in `~/.gawp-signing`,
expiring 22 November 2027. The profile is also saved to
`~/.gawp-signing/GAWP-macOS-App-Store.provisionprofile` (12 KB, team
SYNV8TWB5Z, platform OSX, `application-identifier
SYNV8TWB5Z.com.mdeller.gawp`), because a store build embeds it at
`Contents/embedded.provisionprofile` and a profile in the portal is no more
use there than a certificate in the portal.

**Everything Apple permits over the API is now done.** What is left is the app
record, which only the web UI can create, and the listing decisions below.

### A real signed package exists, and it is verified

Not a dry run. `appstore.sh` with the real identities produced
`build/dist/GAWP-0.1-1.pkg`, 3.0 MB, and every part of it was read back
rather than assumed:

```
package   3rd Party Mac Developer Installer: Marc Deller (SYNV8TWB5Z)
            → Apple Worldwide Developer Relations CA → Apple Root CA
app       Authority=Apple Distribution: Marc Deller (SYNV8TWB5Z)
            → Apple Worldwide Developer Relations CA → Apple Root CA
          flags=0x10000(runtime), TeamIdentifier=SYNV8TWB5Z
entitlements  com.apple.application-identifier = SYNV8TWB5Z.com.mdeller.gawp
profile   Contents/embedded.provisionprofile, 12,202 bytes
payload   ./GAWP.app
```

**macOS asked for the key, and that is the correct route.** `security import
-T /usr/bin/codesign` sets the key's access-control list, which is half of
it: macOS also keeps a *partition list* per key, and the only tool that
writes it, `security set-key-partition-list`, takes the login keychain
password on its command line. That is a password this project does not
handle, so the first signing raised the system's own dialog, Marc answered
it, and the grant is permanent per key. A one-time prompt in Apple's UI is
the right trade for never passing a login password through a script.

### `scripts/upload.sh`, ready for the app record

`xcrun altool --validate-app` then `--upload-app`, with every check that can
be made locally made locally, because an upload takes minutes and answers by
email. It refuses: an unknown flag, a missing package, the DRYRUN package
(the default would otherwise pick whichever `.pkg` was newest), a package not
signed by the installer certificate, an app inside not signed with Apple
Distribution, and a bundle with no embedded profile. Four of those are
asserted by the `── upload ──` CI stage against a package built by `pkgbuild`
on the spot, and both directions are proved.

`altool` will not take a key path: it looks for `AuthKey_<id>.p8` by name in
four fixed directories or in `$API_PRIVATE_KEYS_DIR`. The script sets that
variable to wherever `ASC_KEY_PATH` already is, so no copy of the key is made
into a directory another tool owns, which is the mistake that lost the last
set. The search for the credentials themselves moved into
`scripts/credentials.sh`, sourced by both `asc-env.sh` and `upload.sh`, in
preference to a second copy of the order that would drift.

**The dry run says what it did not do.** The first version printed
"validated" and "delivered" after `--dry-run`, because the dry branch returns
0 and the success lines followed the call. Both claims now sit behind the same
condition as the request.

### One piece of litter

Proving the mismatch guard (by removing it and checking CI complained)
imported a throwaway CI key into the login keychain before the safeguard above
existed. The self-signed test certificate was deleted; an orphan RSA private
key with no certificate may remain. It is inert: no certificate, no identity,
no trust, and it cannot sign anything. To clear it, Keychain Access, `login`
keychain, Keys, anything created on 21 November with no certificate beside it.

---

## Why the credentials went missing, and where they go now

Dated, because the mechanism matters more than the file.

- **2026-09-13** — `~/.claude/skills/marcs-vibe-coding/credentials.env` was
  alive and in use. The PUNT session of that day *wrote* a new
  `FREESOUND_TOKEN` into it.
- **2026-09-27** — `~/.claude/skills/` contained nothing but `synced/`.
- **2026-09-28** — `marcs-vibe-coding` reappeared under `synced/`, holding
  `SKILL.md` and `references/` and nothing else.

The skill moved from a local folder to a synced one and the local folder went
with it. `credentials.env` was never part of what the skill publishes, so
there was nothing to restore. Seven projects name that path: jumpjet, HAWKER,
BOFFIN, PfamIE, BoltzMaker, TopPDBLX and PUNT. None of them noticed, because
the next time anyone needs those credentials is a release.

**The rule: a secret must not live in a directory another tool owns.**
`~/.claude/skills/synced/` has an mtime that moves every session. Putting the
file back there schedules the same loss again.

**Where it goes instead:** `~/.config/marcdeller/credentials.env`, mode 600,
in a directory nothing but you writes to, with the `.p8` under
`~/.config/marcdeller/keys/`. `scripts/asc-env.sh` looks there first, still
looks at the legacy path second so nothing else has to be migrated first, and
when it finds neither it prints both paths, this timeline and the fix.

**And a copy in a password manager**, because Apple serves a `.p8` exactly
once. Losing the machine copy means generating a new key, which is survivable;
the point is to know that before a release rather than during one.

### What is recoverable from the repos, and what is not

| | |
|---|---|
| `APPLE_TEAM_ID` | certain: `SYNV8TWB5Z`, matches the Developer ID certificate |
| `ASC_ISSUER_ID` | **nothing. A placeholder only** (corrected below) |
| `ASC_KEY_ID` | only a placeholder anywhere |
| the `.p8` | absent from this machine entirely |

> **CORRECTION, 2026-11-21.** This table first said the issuer id was "a real
> UUID, in a BOFFIN session transcript". It is not: the recorded value is
> `xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx`, a lowercase placeholder. The check
> that produced the claim tested for uppercase `XXXX` and the words
> `your`/`YOUR`/`example`, and lowercase `x` went straight through it. A
> proper search for the hex shape `[0-9a-f]{8}-…` finds nothing anywhere under
> either Vibe_Coding root. **One value is recoverable, not two.**

Searched: both skill paths, all four directories `altool` looks in,
`~/.private/appstore/` which the logs name, and every `.p8` or `AuthKey_*`
under the home directory outside caches and Trash.

---

**Opened:** 2026-11-21
**Asked for:** "add the app at app store connect for me and provide full
instructions of what you need from me"

I cannot add the app. Two gates are in the way, and one of them is the same
agreement that has been holding up notarization since before this session. The
rest of this file is the ask list, in dependency order, and then what is
already done so none of it is repeated.

---

## RESOLVED, 2026-11-21: there was never an agreement to sign

The gate is closed on notarization. **GAWP is notarized, stapled and accepted
by Gatekeeper.**

```
status: Accepted                      (submission a98f0dde-b163-4898-aaa9-235eea675eef)
The staple and validate action worked!
spctl: accepted
       source=Notarized Developer ID
       origin=Developer ID Application: Marc Deller (SYNV8TWB5Z)
codesign --verify --strict --deep: verified
frames 182 in 3.0s  (59.4 fps), 660 atoms
```

`build/dist/GAWP-0.1-1-notarized.zip`, 2.8 MB, is the file to send a tester. No
Apple account, no download warning, and the stapled ticket means it passes with
no network.

> **Re-notarized at the new identifier, 2026-11-21.** The first notarized
> artefact was signed `app.gawp.viewer` and was deleted when the identifier
> changed: a ticket is bound to the identifier, so that zip began reading
> `rejected / source=Unnotarized Developer ID` and leaving it on disk beside a
> new build invited shipping the wrong file. The current artefact is
> submission `333dd313-f2a5-488a-b0b7-88c264482556`, `com.mdeller.gawp`,
> version 0.1 build 1, produced by `scripts/notarize.sh` in one pass and
> verified again after unpacking the shipped zip somewhere else.

### What the 403 actually was

This file originally led with the Program License Agreement being unsigned,
taken from the 403 recorded on the 20th: *"a required agreement is missing or
has expired"*. That conclusion was drawn from one error on one request and then
repeated as settled fact.

It was wrong. `notarytool history` worked first time, listing nineteen accepted
TagPlex notarizations from October, and the same submission that failed on the
20th was **Accepted** today with nothing signed in between. Whatever the 403
was, a transient service condition or an agreement that resolved itself, it was
not a document waiting for a signature. The question "where do I sign this?"
had no answer because there was nothing to sign.

The lesson is cheap and worth keeping: a 403 naming an agreement is evidence
about one request, not proof of which agreement, whose, or that it is still
true. One read-only call would have tested it, and it cost one command when it
was finally run.

### What this changes

**Testers do not need the App Store.** A notarized, stapled build reaches
anyone today, which is the goal that mattered. `spctl` had been rejecting the
build for *"Unnotarized Developer ID"* and nothing else, so that was the last
objection and it is gone. `scripts/notarize.sh` now does the whole procedure,
with Gatekeeper's own verdict as the pass condition rather than the submission
status.

**What is still genuinely needed for the App Store**, none of it implied by
notarization working, and all of it still yours:

1. Register `com.mdeller.gawp` as an explicit App ID with App Sandbox.
2. Two new certificates: Apple Distribution and Mac Installer Distribution.
   The Developer ID certificate that just notarized this build is **rejected**
   for store submission.
3. A Mac App Store Connect provisioning profile for that App ID.
4. The app record itself, plus the six decisions below.

Screen Recording permission is still needed for the store screenshots. That
one is unchanged and is in its own section below.

---

## The agreement, if it was ever the blocker

**The Apple Developer Program License Agreement is unsigned.** Nothing below
can happen until it is. It gates notarization (already known), the
distribution certificates, the provisioning profile and the App Store Connect
app record, so it is not one of several blockers: it is the blocker, and the
other items are only visible behind it.

Only the Account Holder can sign it, which is you, and it cannot be delegated
to an App Manager or to an API key.

> developer.apple.com → Account → Membership → Agreements
> or App Store Connect → Business → Agreements

Tell me when it shows as signed and I will carry on.

**If the app will ever be paid or carry a purchase**, the Paid Applications
Agreement is separate and needs banking and tax details, which are yours to
enter and which I will not handle. A free app needs only the agreement above.

---

## 2026-11-21: the API access is real, and I looked in the wrong places

Marc: *"Pfamie, BOFFIN, PhoneFold, HAWKER all had API access."* Correct, and I
had just told him no key existed. What I searched was
`~/Documents/Vibe_Coding` and altool's conventional key directories
(`~/.appstoreconnect/private_keys` and friends). What I did not search was the
skill folder, which is exactly where he said to look.

### What those projects actually have

`HAWKER/Tools/upload.sh` and `HAWKER/Tools/asc_api.py` are built around an App
Store Connect API key, read from the environment and never inlined:

```
set -a; source ~/.claude/skills/marcs-vibe-coding/credentials.env; set +a
→ APPLE_TEAM_ID, ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH
```

HAWKER is a **macOS App Store app on the same team as GAWP** (SYNV8TWB5Z),
signed with Apple Distribution and 3rd Party Mac Developer Installer against a
`HAWKER macOS App Store` profile. So this exact route has been walked before on
this machine, which is the most useful fact in this file.

### The one thing still missing is that credentials file

Neither `~/.claude/skills/marcs-vibe-coding/credentials.env` nor the synced copy
exists here, and there is no `.p8` anywhere under the home directory at depth 3
or under either `Vibe_Coding` root. The tooling and the convention are both
present; the secret is not.

**That is the whole ask now.** Either restore the file, or give me the values
as environment variables in the session:

```
export APPLE_TEAM_ID=SYNV8TWB5Z
export ASC_KEY_ID=…
export ASC_ISSUER_ID=…
export ASC_KEY_PATH=/path/to/AuthKey_….p8
```

### Two things his own code already settled

**The app record cannot be automated, and `upload.sh` says so in a comment:**

> Requires the App Store Connect app record to exist. That is the one step
> Apple's API forbids (POST /v1/apps returns 403 FORBIDDEN_ERROR), so it is
> created by hand once.

and, on why:

> The App Store name is globally unique and may be taken, which is why this
> step cannot be automated.

I reached the same conclusion independently from Apple's forums and a GitHub
issue, which is reassuring but means I spent a search establishing something
already written down in his own repository.

**`asc_api.py` only touches `v1/apps`**, read-only status. Bundle IDs,
certificates and profiles are not in it, so that part is still to write.

### The two App Store certificates are gone from this keychain

```
security find-identity -v  →  1 valid identity
                              Developer ID Application: Marc Deller (SYNV8TWB5Z)
Apple Distribution certificates:        0
3rd Party Mac Developer certificates:   0
```

HAWKER's export options reference both, so they existed once. They expire after
a year. They need recreating, and `scripts/make-csr.sh` has already produced
the two requests they need.

### What I can do the moment the credentials are back

1. Register `com.mdeller.gawp` (`POST /v1/bundleIds`).
2. Create both certificates from the CSRs already generated.
3. Create the Mac App Store provisioning profile.
4. Export, package and upload the build.

Only the app record stays manual, and `APPSTORE.md` has every field drafted so
it is paste-and-go.

### One thing worth deciding first

HAWKER uses `com.mdeller.hawker`. GAWP now matches, as `com.mdeller.gawp` (decided 2026-11-21).
Both are fine, but a registered App ID cannot be deleted, so if you want the
portfolio consistent as `com.mdeller.gawp` that choice is cheaper now than
ever again.

---

## G2: the credential that avoids giving me your password

I will not take your Apple ID password and I cannot complete a two-factor
prompt. There is a mechanism built for exactly this, and it is strictly better
than a shared password because it is scoped and revocable:

**An App Store Connect API key**, created at
App Store Connect → Users and Access → Integrations → App Store Connect API,
with the **App Manager** role. It gives three things:

| Item | Looks like | Where it comes from |
|---|---|---|
| Issuer ID | a UUID | shown once at the top of the Keys page |
| Key ID | 10 characters | the row for the key |
| Private key | `AuthKey_<KeyID>.p8` | **downloadable exactly once** |

Save the `.p8` somewhere outside this repository, then give me the three
values as environment variables in the session, never pasted into a file:

```
export ASC_ISSUER_ID=…
export ASC_KEY_ID=…
export ASC_KEY_PATH=/path/to/AuthKey_….p8    # outside Vibe_Coding/
```

With those I can notarize, upload builds and read processing status without
ever seeing a password. `.p8` and `AuthKey_*` are in `.gitignore` as of this
commit so a stray copy inside the repo cannot be committed.

---

## The four things only you can click

These are account-level actions on your developer account. I am not doing them
on your behalf even with the browser connected, because each one commits your
account to something, and three of them are one-way.

### 1. Register the App ID

> developer.apple.com → Certificates, Identifiers & Profiles → Identifiers → +
> → App IDs → App → macOS

- **Bundle ID:** `com.mdeller.gawp`, as an **explicit** ID, not a wildcard. A
  wildcard ID cannot be used for an App Store submission.
- **Description:** GAWP
- **Capabilities:** App Sandbox. Nothing else. The app has no network
  entitlement, no iCloud, no push, no hardened-runtime exceptions.

A registered App ID cannot be deleted later, only left unused, so the bundle
ID is effectively permanent. `com.mdeller.gawp` is what the built bundle
already declares, so changing it now is cheaper than changing it ever again.

### 2. Create two certificates

**Your existing certificate is the wrong one.** You have
`Developer ID Application: Marc Deller (SYNV8TWB5Z)`, which signs apps for
direct download and is **rejected for App Store submission**. The store wants
a different pair:

| Certificate | Signs |
|---|---|
| Apple Distribution | the `.app` bundle |
| Mac Installer Distribution | the `.pkg` that is uploaded |

Both expire after one year, so this recurs.

Each needs a certificate signing request. **I can generate both CSRs here** so
the private keys are created on this Mac and never travel, which is the point
of a CSR. Say the word and I will produce them, or make them yourself in
Keychain Access → Certificate Assistant → Request a Certificate From a
Certificate Authority.

### 3. Create the provisioning profile

> Profiles → + → Mac App Store Connect → the `com.mdeller.gawp` App ID →
> the Apple Distribution certificate

Download it and tell me the path. It is embedded in the bundle as
`Contents/embedded.provisionprofile`, and a profile that does not match the
entitlements is the most common upload rejection. The entitlements it has to
match are already written (`resources/GAWP-appstore.entitlements`), so this
should line up first time.

If the profile will not import through Xcode's Settings pane, it goes in
`~/Library/Developer/Xcode/UserData/Provisioning Profiles` by hand. That is a
known quirk rather than a sign anything is wrong.

### 4. Create the app record

> App Store Connect → Apps → + → New App

- **Platform:** macOS only. There is no iOS target: `Package.swift` declares
  `.macOS(.v26)` (raised 2026-11-24 for Liquid Glass and Foundation Models) and the renderer is Metal against a Mac window server.
- **Bundle ID:** pick `com.mdeller.gawp` from the list. It appears only after
  step 1.
- **SKU:** an internal string, never shown to anyone, and not changeable.
  `GAWP-MACOS-001` unless you prefer something else.
- **Name, primary language, user access:** see the decisions below.

---

## Six decisions I should not make for you

I have drafted everything else. These six are either yours by law, yours by
taste, or irreversible, and I have put my recommendation against each so a
one-word answer is enough.

| # | Decision | Why it is yours | My recommendation |
|---|---|---|---|
| 1 | **Store name** | The name must be unique across the store, 30 characters maximum, and changing it after release is awkward | `GAWP: Protein Figures` (21 chars), keeping `GAWP` as the app's own display name. See the note below |
| 2 | **Free or paid** | Paid pulls in the Paid Applications Agreement, banking and tax | Free for the test phase |
| 3 | **Categories** | Taste, and it drives discovery | Primary **Graphics & Design**, secondary **Education**. The bundle currently claims Education alone, which undersells a figure tool |
| 4 | **Licence** | I will not invent a licence, and the repository has none at all | Your call: proprietary, or MIT if GAWP is going to be open |
| 5 | **Privacy policy URL** | A required field for every app, even one that collects nothing | A page on marcdeller.com. I can draft the text, and it is short, because the honest answer is "none" |
| 6 | **Copyright line** | A legal notice, and the bundle currently has a tagline where the notice goes | `2026 Marc Deller` |

On 1: I searched and found no Mac App Store listing for `GAWP`, which is
encouraging but **not authoritative**. A web search cannot see reserved names,
names held by an unpublished record, or an iOS app of the same name, any of
which blocks it. App Store Connect is the only authority and it tells you at
the moment you create the record, so the practical approach is to try `GAWP`
there first and fall back to the longer form if it is refused. The longer form
is still my recommendation on discoverability grounds rather than availability
ones: nobody searches for a backronym they have not met.

On 5: the privacy answers are the easy part. The app has **no network
entitlement at all**, so it cannot transmit anything, and every nutrition-label
question answers "no data collected". That is unusually clean and worth saying
plainly on the page.

---

## One permission I need, and one thing I got wrong

### Corrected: the display was never the problem

I reported four CI stages as skipped all session because the display was
asleep, and treated it as an environmental limit. It was not. Wrapping the run
in `caffeinate -dimsu`, which is the rule your own vibe-coding skill states for
long compute, woke the display and **all four stages ran and passed**:

```
── frames ──   frames 181 in 3.0s  (60.4 fps), 660 atoms
── budget ──   frames 183 in 3.0s  (60.2 fps), 500000 atoms
── surface ──  frames 178 in 3.0s  (60.4 fps), 660 atoms
── outside ──  frames 117 in 2.0s  (60.6 fps), 660 atoms
```

So the app is visually confirmed for the first time today, and it holds 60 fps
at half a million atoms. `ci.sh` should wrap itself in `caffeinate` so this
cannot be mistaken for an environmental limit again, which is the next thing I
am doing.

### Still needed: Screen Recording permission

The screenshots are blocked by something narrower and real. `screencapture`
returns:

```
could not create image from display
```

That is the macOS privacy denial, not a sleeping display: the window server
drew 181 frames in the same minute. Whatever terminal Claude Code is running
under has no Screen Recording permission.

> System Settings → Privacy & Security → Screen Recording → enable the terminal
> running Claude Code, then restart it

I am not changing that myself: it is a system security setting, and the whole
point of the prompt is that you grant it rather than a program granting itself.

Once granted I can capture the full set. Both your displays are 5120×2880, so
2880×1800 is comfortable, and that is the size that downsamples cleanly to
every other one the store accepts.

Note that `--screenshot` in the app cannot stand in. It renders the chrome
through `ImageRenderer` with no window server and therefore no Metal, so the
viewport in it is empty. It was built to inspect the interface, not to
photograph a figure.

## What is already done, so you need not chase it

| Item | State |
|---|---|
| Sandbox entitlement, required by the store | present, and the only entitlements are the sandbox and user-selected files |
| App Store entitlements with team and application identifiers | written this session: `resources/GAWP-appstore.entitlements`, lint clean, team ID verified against your installed identity |
| Export compliance | answered in the plist (`ITSAppUsesNonExemptEncryption` false), so it is not asked on every upload |
| App icon | `AppIcon.icns` carries all ten representations including 1024×1024 |
| Build number | **fixed this session.** It was hard-coded to `1`, which uploads exactly once. `GAWP_VERSION` and `GAWP_BUILD_NUMBER` now set it, eight malformed values are refused at build time rather than at upload, and a new CI stage proves both halves |
| Document types | `.gawp` owned, `.cif`/`.mmcif`/`.bcif` as viewer |
| Minimum system | macOS 26.0 (raised 2026-11-24) |
| Store text | drafted in `APPSTORE.md`, ready to paste |

---

## One correction to make before the listing goes anywhere

**The shipped app has no language model, and the store text must not imply
one.** The freeform-English planner is a `gawp-cli` feature: it shells out to
`ml/eval/planner_server.py` against a 17 GB `ml/` tree, and neither the tree
nor Python is in the bundle. A sandboxed store build could not spawn it anyway.

What the app does ship is the part that needs no model at all: canonical
English that parses deterministically. That is the honest and the better
claim, and `APPSTORE.md` is written to it. A description promising natural
language would be found missing by the first reviewer who typed a sentence at
it, and that is a rejection earned for nothing.

---

## What happens next

Unblocked by none of the above, so already in progress: the `.pkg` packaging
path in `scripts/bundle.sh`, which can be written and dry-run against the
ad-hoc identity before a real certificate exists.

Blocked and waiting: everything in the four numbered steps, the screenshots,
and the record itself.

---

## 2026-11-22: the package is `1.0 (1)`, and the fields are written down

The store package was rebuilt as `1.0 (1)` and verified by reading the
artefact, not the script's success message:

```
CFBundleShortVersionString  1.0
CFBundleVersion             1
CFBundleIdentifier          com.mdeller.gawp
ITSAppUsesNonExemptEncryption  false
app        Apple Distribution: Marc Deller (SYNV8TWB5Z) -> WWDR -> Apple Root CA
package    3rd Party Mac Developer Installer: Marc Deller (SYNV8TWB5Z)
entitle    com.apple.application-identifier = SYNV8TWB5Z.com.mdeller.gawp
profile    Contents/embedded.provisionprofile, 12202 bytes
```

**Why 1.0 rather than 0.1.** The version string in the App Store Connect
record and `CFBundleShortVersionString` in the build must be equal, or the
build does not appear under that version. The record is being created as `1.0`,
so the package had to be `1.0` too. Rebuilding costs a minute; discovering the
mismatch costs a processing cycle and a wasted build number, because build
numbers cannot be reused within a version.

`./scripts/upload.sh --dry-run build/dist/GAWP-1.0-1.pkg` passes every local
check against this package, which it had never seen.

The superseded `GAWP-0.1-1.pkg` was deleted. A submittable-looking package
with the wrong version in a directory is the exact failure `appstore.sh`'s
header warns about, and it was regenerable in one command.

One reading that looks alarming and is not: `pkgutil --check-signature` says
*"signed by a developer certificate issued by Apple (Development)"* for a Mac
App Store installer certificate, because its only two categories are Developer
ID and everything else. The certificate it then names is the right one.

`APPSTORE.md` now carries the record's fields arranged by the screen that asks
for them, with a table of what each field gates: uploading a build needs the
record and nothing else, internal TestFlight needs no review, and only
external testing or a public listing need the privacy policy URL, support URL
and screenshots that do not exist yet.

**Corrected the same day: the version is `1.2`, not `1.0`.** Marc's call, to
keep the store listing in step with the Claude build numbering rather than
starting a second version history beside it. `1.0` is not required for a first
submission; App Store Connect creates the version page as `1.0` and the field
is editable. The package is `build/dist/GAWP-1.2-1.pkg`, verified the same way
(`1.2`/`1`, both signing chains, the entitlement, the 12202-byte profile), and
`1.2` is now the default in `bundle.sh` and `appstore.sh` too, because a
default of `0.1` would have put the inconsistency straight back on the next
plain build. Nothing in CI asserted `0.1`; the `── versions ──` stage uses
`9.9/42`, so the change is only a default. The superseded `1.0` package was
deleted.
