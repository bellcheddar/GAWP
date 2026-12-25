# APPSTORE.md — how the listing is kept true

**The text itself lives in `resources/appstore/`, not here.** This file used
to hold its own copy, and that copy drifted: it read 2,389 characters while
the live description was 3,820, and the live one had accumulated two false
claims — a ChimeraX reader promised since Phase 3 and never built, and a
refusal of cartoon shadows that stopped being true at build 7. Two copies
with no mechanism is how both survived.

| What | Where |
|---|---|
| Description, keywords, promotional text | `resources/appstore/*.txt` |
| TestFlight "What to Test" | `resources/appstore/build-notes.txt`, written per build |
| Pushed to App Store Connect | `scripts/listing.sh`, run by `upload.sh` on every build |
| Claims checked against the code | `ListingClaimsTests` |

`listing.sh` refuses any version that is not an editable draft, reads back
every write, and never fails an upload that has already succeeded.

Every field App Store Connect asks for, drafted and length-checked. The gate
that stops any of it being entered is in `GATE_OPEN.md`.

Character counts are asserted by the script that generated this file rather
than estimated, because App Store Connect truncates silently in some fields and
refuses in others. The first draft of the keywords was 112 characters and was
refused here instead of there.

| Field | Characters | Limit | |
|---|---:|---:|---|
| App name (option A) | 21 | 30 | ok |
| App name (option B) | 4 | 30 | ok |
| Subtitle | 26 | 30 | ok |
| Promotional text | 147 | 170 | ok |
| Keywords | 97 | 100 | ok |
| Description | 2389 | 4000 | ok |

---

## App information

| Field | Value |
|---|---|
| **Name** | `GAWP: Protein Figures` (recommended) or `GAWP` if it is free |
| **Subtitle** | `Figures you can regenerate` |
| **Primary language** | English (UK) |
| **Bundle ID** | `com.mdeller.gawp` |
| **SKU** | `GAWP-MACOS-001` |
| **Primary category** | Graphics & Design |
| **Secondary category** | Education |
| **Copyright** | `2026 Marc Deller` |
| **Platform** | macOS only |
| **Minimum macOS** | 14.0 |
| **Version** | **Derived from the build number** since 2026-11-25: build 34 is `1.34`, build 35 is `1.35`. `scripts/version.sh` computes it and every script that stamps a build sources that, so the two cannot disagree |
| **Build** | set with `GAWP_BUILD_NUMBER`, never reused and **never reset** — a reset would move the marketing version backwards and the upload would be refused |
| **Major release** | `GAWP_MAJOR=2` gives `2.<build>`, which is still increasing because 2 > 1 whatever the builds are. There is no `1.5` once `1.34` has shipped: App Store Connect compares components as integers, so 1.5 < 1.34 |

### Why the build number is the version, from 2026-11-25

Marc: *"let's incorporate the build number into the version number, for
example this one will be 1.34. Does that work and make sense?"*

It works. App Store Connect compares `CFBundleShortVersionString` component
by component as INTEGERS, so `1.34 > 1.4` (34 > 4) and the scheme starts
from the current `1.4` with no regression and no gap.

It makes sense because the number that actually identifies a build was the
one nobody could read. `1.4` named builds 31, 32 and 33 at once, so the
question a tester asks — "which build is this?" — needed a second number
that only appeared in TestFlight's own listing. One number now answers it.

**Three consequences, because this is a one-way door:**

1. **The build counter may never reset.** A reset moves the marketing
   version backwards and the upload is refused.
2. **There is no `1.5`.** A fifth feature release cannot be numbered 1.5
   once 1.34 has shipped. A major release is `GAWP_MAJOR=2`.
3. **Release notes are per BUILD.** Apple's "What's New" is per version, and
   every build is now its own version. `resources/appstore/release-notes.txt`
   is hand-written; `build-notes.txt` — the TestFlight "What to Test" — is
   generated from the commit log and already per build, which is the half
   that automates.

`scripts/version.sh` is the one place that decides, and it REFUSES a
`GAWP_VERSION` that disagrees with the build number rather than letting the
two drift. `scripts/ci.sh`'s versions stage runs that refusal, so the guard
is one that has fired.

On the name: `GAWP` is four characters and quite likely taken. The longer form
also says what the app is, which matters because nobody searches for a
backronym they have not met. The app's own display name stays `GAWP` either
way: the store name and `CFBundleDisplayName` are separate fields.

---

## Subtitle

```
Figures you can regenerate
```

## Promotional text

Editable without submitting a new build, so this is the field to change when
something is worth announcing.

```
Type what you want to see. Every figure is a short text file you can edit, diff and re-run, so the picture in your paper is reproducible by anyone.
```

## Keywords

Comma separated, no spaces.

```
structure,mmCIF,PDB,crystallography,cryo-EM,AlphaFold,molecular,cartoon,ribbon,vector,publication
```

---

## Description

```
GAWP is a macOS protein structure viewer driven by English that parses like code.

You type "show the protein as cartoon in light grey, 60% transparent" and that line is both the instruction and the saved figure. There is no second script syntax to learn, because the language is the interface.

NOTHING CHANGES WITHOUT A SCRIPT LINE

Every gesture, panel and menu writes a statement you can read, edit and re-run. A figure is therefore a short text file that diffs in git, and the picture in your paper is reproducible by anyone holding the script. Open the script a year later and you get the same figure, not an approximation of it.

WHAT IT DRAWS

Fourteen representations: lines, sticks, ball and stick, spheres, dots, cartoon, ribbon, tube, worm, trace, surface, mesh, volume and slice.

Eight materials, from matte through glossy, metallic, glass, waxy, clay, toon and frosted.

Nucleic acid bases joined to the backbone the way the established packages do it, as filled rings, as blocks, or as a ladder spanning Watson-Crick pairs.

Colour by chain, element, secondary structure or rainbow, or by any value the structure carries: B-factor, occupancy, charge, hydrophobicity, conservation, depth, RMSF, RMSD, RSCC and local resolution.

PREDICTIONS ARE FIRST CLASS

Colour by pLDDT, PAE, ipTM or pTM. A predicted structure is read and coloured on its own confidence, rather than being treated as though it were measured.

EXPORT

PNG at 300 dpi, with the legend drawn into the figure and the script embedded in the file itself, so a reviewer can regenerate the figure from the figure.

READS WHAT YOU ALREADY HAVE

mmCIF and BinaryCIF, and the PyMOL and ChimeraX command files you have already written.

PRIVATE BY CONSTRUCTION

GAWP has no network entitlement. It cannot open a connection, so nothing about your structures or your sequences leaves your Mac. There is no account, no sign-in and no telemetry.

Twelve structures ship inside the app, so it draws something the moment it opens.

Requires macOS 26 or later.
```

### Corrected 2026-11-22: the export section described the CLI, not the app

The paragraph above used to claim **"Vector PDF and SVG with a real cartoon
layer … PNG and TIFF where a raster is wanted"** and **"Twelve presets with
the column width and resolution already right"**. Read against the code before
publishing it:

| claim | what the app does |
|---|---|
| Vector PDF | `VectorExport.writePDF` exists and is called from `gawp-cli` (`ExecuteScript.swift:1740`). The app never calls it |
| SVG | not implemented anywhere. `gawp-cli` refuses `as svg` rather than writing a PNG under an `.svg` name |
| TIFF | `PNGExport` writes it; the app does not offer it |
| Twelve presets | twelve exist in `GrammarVocabulary.journalPresets`; the app's export hard-codes `JournalPreset.natureSingle.minimumDPI` |

`GAWPApp.swift:1988` takes the dpi from one preset and calls
`RasterExport.writePNG` with no branch on format. So the store app exports PNG
at 300 dpi, full stop, and the published description now says that.

**This is the `built-but-not-wired` defect wearing marketing copy.** The
features are real and the file they live in was checked, but they were checked
in `gawp-cli` and claimed for the app. A store listing is the one place where
that distinction is a false statement rather than a roadmap. Wiring the app's
export to the formats and presets it already links is a v1.3 task; until then
the listing describes the app.

### What is deliberately absent

No claim of natural language, freeform English or an AI assistant. The model
that normalises freeform English is a `gawp-cli` feature: it drives
`ml/eval/planner_server.py` against a 17 GB `ml/` tree, and neither that tree
nor a Python runtime is in the bundle, nor could a sandboxed store build spawn
one. The app ships the half that needs no model, which is canonical English
parsed deterministically. That is the honest claim and also the better one.

Every other claim above was checked against the code as this was written:
fourteen styles in `Style.swift`, eight materials, the colour properties in
`Vocabulary.properties`, twelve presets in `Vocabulary.journalPresets`, four
formats in `Vocabulary.formats`, and twelve structures in the built bundle's
`Resources/fixtures/cif`.

---

## What's New in This Version

Not asked for a first submission. For the next one:

```
Nucleic acid bases now join the backbone, with the four shapes the established
packages offer: filled rings, blocks, a Watson-Crick ladder, or none.

`hide` now reaches a cartoon, including `hide everything`.

`measure hydrogen bonds` finds them in a duplex, which it previously did not.
```

---

## URLs

Three fields, two required. All three need a page that exists before the
listing can be submitted.

| Field | Required | Suggested |
|---|---|---|
| Support URL | yes | `https://marcdeller.com/gawp/support` |
| Privacy policy URL | yes | `https://marcdeller.com/gawp/privacy` |
| Marketing URL | no | `https://marcdeller.com/gawp` |

A draft privacy policy, short because the honest version is short:

> GAWP collects nothing. The application has no network entitlement, which
> means macOS will not permit it to open a network connection at all. It has no
> account, no sign-in and no analytics. Structures you open and figures you
> export stay on your own Mac. Nothing is transmitted, so there is nothing to
> store, share, sell or disclose, and no third party receives anything.

---

## App privacy

Every answer is the same, for a verifiable reason: the app cannot transmit.

| Question | Answer |
|---|---|
| Do you or your third-party partners collect data from this app? | **No** |
| Contact info, health, financial, location, identifiers, usage, diagnostics | none of them |
| Third-party analytics or advertising SDKs | none |
| Tracking | no |

The evidence, if a reviewer asks: `resources/GAWP-appstore.entitlements` holds
two capability keys, the sandbox and user-selected file access. There is no
`com.apple.security.network.client`.

---

## Age rating

4+. Every question answers "None": no violence, no profanity, no sexual
content, no gambling, no contests, no unrestricted web access, no user
generated content, no medical or treatment information.

It draws molecules.

---

## Export compliance

Already answered in the bundle, so it is not asked on every upload:

```
ITSAppUsesNonExemptEncryption = false
```

Truthful for a specific reason rather than by default. GAWP uses no
cryptography of its own, and having no network entitlement it has no
connection to encrypt.

---

## Screenshots

**Blocked twice over, and the second one is new.** See `GATE_OPEN.md`.

1. ~~`screencapture` is denied by Screen Recording (TCC).~~ **Granted, and
   the shots are being taken.** `scripts/shots.sh <name> <script.gawp>` drives
   the real application, sets its window to 1440x900 points, reads the frame
   back to be sure it got it, captures that window alone with
   `screencapture -o -l <id>` and asserts the result is 2880x1800. Each shot's
   state is a `.gawp` script in `screenshots/scripts/`, so it can be re-run
   and corrected rather than reproduced by hand.
2. ~~The app does not start on this machine at all.~~ **Cleared, 14:05.** It
   hung in the sandbox initialiser under `com.mdeller.gawp` for about
   forty-five minutes and then stopped doing so, with no logout, no reboot,
   no daemon restart (`secinitd` kept the same pid throughout) and no change
   to the artefact. `scripts/launch-check.sh` passes on the shipped zip.

There is a third route that needs no Screen Recording permission, and it is
**unproven**: `GAWPApp --screenshot <path> [light|dark]` draws `ShellView`
through SwiftUI's `ImageRenderer` with no window server involved. Two things
have to be checked before the store plan leans on it, and neither can be
checked while the app will not start:

- **Does the canvas appear? ANSWERED, 2026-11-21: no.** `ImageRenderer`
  rasterises SwiftUI, and the molecular canvas is a Metal layer behind an
  `NSViewRepresentable`, which it cannot draw. It substitutes a bright yellow
  field with a red prohibition sign across it, and does the same to the
  bottom bar. **So route 3 cannot produce store screenshots**, and the
  listing needs route 1 after all.

  The failure mode feared here did not happen, and that is worth keeping: the
  worry was chrome around a blank rectangle, an image that looks like a
  screenshot and is not one. What comes back cannot be mistaken for anything.
  The flag remains fit for its documented purpose, `INTERFACE.md` §7.3's
  chrome tells, which are about gradients, bevels and modal dialogs rather
  than the canvas.
- **The size was wrong for the store, and is fixed.** `renderChrome` hard-coded
  1100x720 points at scale 2, which is 2200x1440 pixels and not one of the
  four sizes macOS accepts. The flag now takes an optional `WxH` in points and
  refuses anything it cannot parse, so the store shot is

  ```
  GAWP --screenshot ~/Library/Containers/com.mdeller.gawp/Data/shot.png dark 1440x900
  ```

  which is 2880x1800 pixels. The default stays 1100x720 so `INTERFACE.md`
  §7.3's existing use is unchanged. `scripts/shot-check.sh` asserts the pixel
  size against the four the store takes, and all four of its branches are
  proved; the `── shot ──` CI stage renders one and checks it. **That stage
  has never run**, because it sits behind `── launch ──` and the app does not
  currently start.

macOS wants at least one and allows ten, at 1280x800, 1440x900, 2560x1600 or
2880x1800. 2880x1800 is the one to shoot: it downsamples cleanly to the others.

Planned set, in order, each a real screenshot of the application rather than a
render:

1. A cartoon of 1ubq coloured by rainbow with the script beside it, so the
   first screenshot carries the whole idea: the picture on one side, the four
   lines that made it on the other.
2. The 1bna duplex with filled bases, down the helical axis.
3. The same duplex as a Watson-Crick ladder, showing the base options.
4. A surface coloured by hydrophobicity.
5. A predicted structure coloured by pLDDT, with its legend.
6. The export panel with Nature single column selected, showing the resolved
   width and dpi.
7. A vector PDF in Preview, zoomed far enough to show the cartoon is vector
   and not a bitmap.

The figures in `figures/` cannot stand in: they are renders from `gawp-cli`,
and the store asks for the application.

### Progress

| # | shot | state |
|---|------|-------|
| 1 | 1ubq cartoon, rainbow, with the lines that made it | **taken** |
| 2 | 1bna duplex, filled bases | **taken** |
| 3 | 1bna duplex, base ladder | **taken** |
| 4 | surface by hydrophobicity | **taken**, with a caveat below |
| 5 | predicted structure by pLDDT | **taken**, but a weak picture |
| 6 | the export panel | **does not exist** — see below |
| 7 | a vector PDF in Preview | **not achievable here** — see below |

**Submittable today: 1, 2, 3 and 5.** Apple wants at least one and allows
ten, so four is enough to submit; 4 carries the surface caveat below, 6
describes a panel that is not there, and 7 cannot be sized.

**Shot 6 describes a panel the app does not have.** The plan said "the export
panel with Nature single column selected, showing the resolved width and dpi".
There is no such panel: ⌘E renders immediately at a hard-coded preset and puts
up a system save sheet. The sentence was written from the CLI's output line,
`export    Nature single column · 89 mm · 300 dpi · 1051 px`, which is a
different program.

Underneath it is something worth a decision before submission.
`JournalPreset` has **five** cases and is `CaseIterable`; the app names
`natureSingle` at three call sites and offers no choice at all. A user who
wants Cell double column can get it from `gawp-cli` and not from the
application, and nothing in the app says so. That is this repository's
commonest defect again: the thing is built, and one path reaches it.

It is a feature rather than a fix, so it is Marc's call: add a preset chooser
to the app before submitting, or ship one preset and say so in the listing.
Either way shot 6 needs replacing, and the save sheet is not worth a
screenshot.

**Shot 7 cannot be sized.** `shots.sh` captures any application's window, and
Preview opens the PDF perfectly well — `gawp-cli` reports *"9599 cartoon
facets, legend text · raster: none — this figure is entirely vector"*, which
is exactly the claim the shot was meant to make. What cannot be done is
setting Preview's window to 1440x900: it comes up at 708x404 points, and
`tell application "Preview" to set bounds of front window` returns success
and changes nothing, which is Automation being declined without saying so.
Resampling 1416x808 up to 2880x1800 would distort, and the store takes four
sizes and nothing else.

Routes, if the shot is wanted: grant Automation (or Accessibility) to the
terminal and the AppleScript will work, or take this one by hand.

**Shot 5 is correct and dull.** The pLDDT bands and the honesty chip are
right, and the only predicted structure in `fixtures/` is `synth-pred.cif`:
40 residues of synthetic helix, which reads as a squiggle in an empty canvas.
It shows the feature and sells nothing. Either a real predicted model goes
into the fixtures, or the shot comes out of the set. **R7 forbids network
access in tests, so a fixture is committed or it does not exist** — fetching
one at screenshot time is not an option.

**Shot 4 should not be submitted as it stands.** The app raymarches its
surface and the raymarched path carries one colour, so the picture is a grey
surface under a three-category hydrophobicity legend. The exported figure is
correct — the mesh is coloured per vertex as of today — and the app is not.
Either the app's meshed-surface path is fixed first, or shot 4 is replaced
with something whose on-screen figure is true. A store screenshot is a claim
about what the application shows.

**Shot 1 already changed the product.** The first capture showed three
content-free cards filling the lower third of the window, which is how the
`ResultCard` body defect was found. That is an argument for taking
screenshots early rather than at submission.

---

## Review notes

Worth more care than usual. The interface is a language, and a reviewer who
does not know what to type will conclude the app does nothing.

```
No account, no sign-in and no network connection are needed. The app has no
network entitlement at all, so there is nothing to configure.

The interface is a controlled English language, so here is exactly what to type.
Twelve structures ship inside the app and are listed in the open panel.

Type these four lines into the command field, pressing Return after each:

    load 1ubq
    hide water
    show the protein as cartoon
    colour by rainbow

A ribbon figure of ubiquitin appears, coloured blue to red along the chain.

For the nucleic acid case:

    load 1bna
    hide water
    show the nucleic acid as cartoon
    colour by chain

To see export: File > Export, then choose the "Nature single column" preset.

The same lines are in the bundled script fixtures/demo.gawp, which opens with
Command-O if you would rather not type.

The app never writes a coordinate file. It reads structures and writes figures
and scripts, which is why structures are declared as Viewer rather than Editor
in the document types.
```

---

## Portal state, 2026-11-21

Read back from the live API rather than assumed.

| | |
|---|---|
| App ID | `com.mdeller.gawp`, id `32378H2B4G`, registered |
| Profile | `GAWP macOS App Store`, MAC_APP_STORE, ACTIVE |
| Apple Distribution | issued against this machine's key, valid identity |
| 3rd Party Mac Developer Installer | the same |
| Profile on disk | `~/.gawp-signing/GAWP-macOS-App-Store.provisionprofile` |
| App record | **does not exist, and the API cannot create it** |

`security find-identity -v` lists three valid identities: the Developer ID
certificate that notarizes the direct-download build, and the two the store
needs. Getting there needed Apple's WWDR G3 intermediate, which was not
installed: the only one here was the G1, expired February 2023, with the same
common name. `GATE_OPEN.md` has that story.

The profile is bound to this machine's certificate, read back from the API
rather than assumed, and saved to disk because a store build embeds it at
`Contents/embedded.provisionprofile`.

**The app record is the only Apple-side thing left**, and it is web-UI only
for any key at any role.

---

## Upload route, once the certificates exist

There is no Xcode project, so the build is `scripts/bundle.sh` and the upload
is by Transporter or by API key.

1. `GAWP_BUILD_NUMBER=1 GAWP_SIGN_IDENTITY="Apple Distribution: …" ./scripts/bundle.sh` (1.2 is the default now)
2. Embed the downloaded profile as `GAWP.app/Contents/embedded.provisionprofile`
3. Sign with `resources/GAWP-appstore.entitlements`, not `GAWP.entitlements`
4. `productbuild --component … --sign "3rd Party Mac Developer Installer: …"`
5. Upload the `.pkg` with Transporter, or `xcrun altool --upload-app` with the
   App Store Connect API key in `~/.config/marcdeller/credentials.env`

Steps 1 to 4 are mine and are **not** blocked by the gate: they can be written
and dry-run against the ad-hoc identity before a real certificate exists.

Step 5 needed two things. Both are now one. The key exists and the
certificates are issued against keys this machine holds, so authentication and
signing are settled. **The app record is all that is left**, and only the web
UI can create it. `scripts/upload.sh` does steps 1 to 5 and refuses, by name,
six ways of being wrong before a byte leaves.

---

## The app record, field by field, 2026-11-22

Creation order, as App Store Connect asks. Everything here is already decided
above; this is the same data arranged by screen so it can be typed once.

**Apps → + → New App**

| Field | Value |
|---|---|
| Platforms | macOS only |
| Name | `GAWP: Protein Figures` |
| Primary Language | English (U.K.) |
| Bundle ID | `com.mdeller.gawp` (App ID `32378H2B4G`) |
| SKU | `GAWP-MACOS-001` |
| User Access | Full Access |

The bundle ID cannot be changed after this screen.

**App Information**

| Field | Value |
|---|---|
| Subtitle | `Figures you can regenerate` |
| Primary / Secondary Category | Graphics & Design / Education |
| Content Rights | does not contain third-party content |
| Age Rating | None to every question, giving 4+ |
| Licence Agreement | Apple's standard EULA |

Apple's standard EULA, not a custom one, because this repository has no
`LICENSE` file and inventing licence terms is not a decision a build script
gets to make.

**Pricing and Availability**: Free, all countries, Mac App Store ticked.

**The `1.2` version page**: version `1.2`, copyright `2026 Marc Deller`.

App Store Connect creates the first version as `1.0`; edit the Version field
to `1.2` on that page. `1.2` is not a first-version requirement anywhere, and
it keeps the store listing in step with the Claude build numbering rather than
starting a second, competing version history.

### What each field actually gates

This is the distinction worth keeping, because it is the difference between
testing this week and testing after a round of writing:

| | needs |
|---|---|
| Uploading a build | the app record, nothing else |
| Internal TestFlight (up to 100 of your own devices) | the record and a processed build, **no review** |
| External TestFlight | beta review, privacy policy URL, description |
| Public release | all of the above plus screenshots, support URL, App Privacy |

So Description, Keywords, Screenshots, Support URL, Privacy Policy URL and the
App Privacy questionnaire are deliberately left empty at this stage. Two of
them cannot be filled honestly yet: the privacy policy and support URLs do not
exist as URLs, only as draft text in this file.

**Contact Information** under App Review is Marc's to enter. A phone number and
an email address are personal data and do not go into an outbound form from
here.

---

## Live listing state, 2026-11-22

App id `6837992059`, read back from the API rather than from the success
messages of the calls that wrote it.

| Field | Value | How |
|---|---|---|
| Name | `GAWP: Protein Viewer` | Marc, at creation |
| Bundle ID / SKU | `com.mdeller.gawp` / `GAWP-MACOS-001` | Marc |
| Primary language | en-GB | Marc |
| Subtitle | `Figures you can regenerate` | API |
| Categories | Graphics & Design / Education | API |
| Content rights | `DOES_NOT_USE_THIRD_PARTY_CONTENT` | API |
| Age rating | every category `NONE`, every boolean `false`, giving 4+ | API |
| Version | `1.2`, `PREPARE_FOR_SUBMISSION` | API |
| Copyright | `2026 Marc Deller` | API |
| Keywords | 86 of 100 characters | API |
| Description | 2,032 of 4,000 characters, corrected as above | API |
| Price | Free, base territory GBR | API |
| Build | `1.2 (1)`, `VALID`, delivery `a7191864-7414-4030-b100-e61464cc2fea` | `upload.sh` |
| Build attached to the version | yes, by `PATCH /appStoreVersions/{id}/relationships/build` | API |

**Still empty, and deliberately.** Support URL and privacy policy URL, because
neither exists as a URL yet. Screenshots. App Review contact information,
which is Marc's to enter: a phone number and an email address do not go into an
outbound request from a build script. Territory availability, which Apple
creates when the version is configured for release.

**Not done, because it emails people.** No beta group exists. Creating one and
adding internal testers sends invitations, so that is Marc's to approve.

### Two API notes worth keeping

`GET /ageRatingDeclarations/{id}` is forbidden: the resource allows `UPDATE`
only. The field names and their types therefore have to be learned from the
409s, which name one problem at a time and distinguish
`ENTITY_ERROR.ATTRIBUTE.REQUIRED`, `.UNKNOWN` and `.TYPE` with the expected
type in the message. A loop that reads the error's `source.pointer` and `code`
converges in a couple of passes. `seventeenPlus` no longer exists;
`ageAssurance`, `messagingAndChat`, `socialMedia`, `advertising`,
`parentalControls`, `healthOrWellnessTopics` and `userGeneratedContent` are
booleans, not frequency enums.

`GET /apps/{id}/appInfos` returns relationship blocks with `data: null` for the
categories **even when they are set**. Add `?include=primaryCategory,
secondaryCategory`, or fetch `/appInfos/{id}/primaryCategory`. A read-back that
does not do this reports a successful write as a failure.

### The Apps page showed no icon, and the icon was fine

Uploading a build does not attach it to a version. The App Store Connect Apps
list draws its icon from the build **selected for the version**, so with
`GET /appStoreVersions/{id}/build` returning `None` the listing had no icon to
draw, while the build record itself already carried one:

```
iconAssetToken  https://is1-ssl.mzstatic.com/.../AppIcon.png  1024x1024
```

The bundle was never at fault: `CFBundleIconFile = AppIcon`, a 114 KB
`AppIcon.icns` carrying every representation from 16 through 1024, and real
artwork in it. The fix is one call:

```
PATCH /appStoreVersions/{version id}/relationships/build
  {"data": {"type": "builds", "id": "<build id>"}}
```

**Worth remembering as a shape:** "the icon is missing" was a statement about a
page, and the icon, the bundle, the plist and Apple's own extracted asset were
all correct. The missing thing was a relationship between two records that both
existed. Before rebuilding an artefact to fix what a web page displays, check
what that page is actually reading.

`upload.sh` delivers the build and stops there, which is right (a delivered
build is not automatically the one you want shipped), so attaching it stays a
deliberate step.

### TestFlight said "No Build Available", and the build was ready

Second instance of the same shape as the missing icon, an hour apart: every
object existed and one link between them did not.

```
build                    1.2 (1), VALID, internalBuildState READY_FOR_BETA_TESTING
individual testers       1, correctly linked to app 6837992059 AND to the build
that tester's state      NOT_INVITED        <- the whole problem
```

A tester record can be created, attached to the app and attached to the build
while never having been invited, and TestFlight lists only builds the tester
has an invitation for. Nothing in the App Store Connect UI reads as an error
in that state; the tester simply appears in the list.

```
POST /v1/betaTesterInvitations
  relationships: app -> {app id}, betaTester -> {tester id}
```

The tester then reads `state: INVITED`. Note the state field is **per app
context**: `GET /betaTesters/{id}` returns `state: null` even straight after a
successful invitation, while `GET /builds/{id}/individualTesters` shows it.
That is the second read-back on this listing that cannot see the value it is
checking, after the category relationships.

No beta group was ever created. Individual testers attached to a build are
enough for internal testing; a group is the alternative route, not a
requirement.

### "Could not install" was a build that was ready but not in testing

Third link-not-object problem in a row, and the state machine names it exactly:

```
with individual testers only   internalBuildState = READY_FOR_BETA_TESTING
after an internal group        internalBuildState = IN_BETA_TESTING
```

An individual tester can be attached to a build, invited and accepted, and
TestFlight will still refuse the install, because `READY_FOR_BETA_TESTING`
means the build is eligible, not that it is being distributed. A build enters
`IN_BETA_TESTING` when a group carries it.

The group to create is internal, with access to all builds:

```
POST /betaGroups
  attributes: name "Internal Testing", isInternalGroup true,
              hasAccessToAllBuilds true
  relationships: app -> {app id}
POST /betaGroups/{group id}/relationships/betaTesters
```

Do **not** then post to `/betaGroups/{id}/relationships/builds`. With
`hasAccessToAllBuilds: true` Apple answers 422 *"Builds cannot be assigned to
this internal group"*, which is correct rather than an error: every build is
already included, so there is nothing to assign.

Earlier conclusion corrected: the note above saying a group is "the
alternative route, not a requirement" was wrong. Individual testers are
sufficient to *see* a build and not to install one.

---

## Release 1.2 (2), delivered 2026-11-22

The v1.2 build: everything in `V1_2.md`'s "closed" table. Delivery
`27338c34-3a0f-4b4b-a868-6d156dc7f6c6`, 3,090,386 bytes, validated by Apple
before upload.

**The listing was corrected BEFORE the build was sent**, not after. This build
carries `com.apple.security.network.client`, which makes the old privacy
paragraph false:

> "GAWP has no network entitlement. It cannot open a connection, so nothing
> about your structures or your sequences leaves your Mac."

The replacement is `DATASOURCES.md` §1.2's own position, and it is weaker
because the truth is weaker: GAWP opens and works fully offline, fetches one
named accession when it does not have it, sends nothing else, records every
request in a readable ledger, and refuses all of them under Air-Gap Mode. The
new text was read back from the API rather than trusted, checking both that
the old sentence is gone and that the air-gap switch is named.

The export paragraph was also restored to claim vector PDF, the twelve
presets and the script travelling inside the PNG — the claims that had to be
stripped that morning because they described `gawp-cli` rather than the app,
and that the app can now honestly make.

**Order matters here and is worth stating as a rule.** A listing describes the
build a reader can install. Correcting it after an upload leaves a window in
which the store is wrong about the product, and correcting it before leaves a
window in which the store undersells. The second is the honest direction to
be wrong in.


## The version record is not the build (read this before a release)

`upload.sh` puts a build at Apple. It does **not** create the version record
that a build ships inside, and nothing in these scripts does: `listing.sh`
and `screenshots.sh` both refuse to write a version that is not an editable
draft, which is the right behaviour and also means a missing draft is
silent.

Read on 2026-12-10, after build 71 was delivered:

    1.62   WAITING_FOR_REVIEW   build 62   created 2026-11-22

That was the only version record the app had. Builds 63 to 71 had all been
uploaded, were all VALID, and were attached to nothing. A record accepts
only a build whose `CFBundleShortVersionString` matches it, so build 71
cannot be moved into 1.62 — 1.71 needs a record of its own.

**So "the build is at Apple, VALID" does not mean it is going anywhere.**
Nine builds sat finished behind a queued version three weeks older than
them. Check the version list, not the build list, before saying a release
is on its way:

    . ./scripts/credentials.sh
    python3 -c 'import sys; sys.path.insert(0,"scripts"); import asc;
                a=asc.token(); ...'   # /apps/<id>/appStoreVersions

What to do about it on 2026-12-10 is Marc's decision, recorded in
`BUILD.md` §8.

### The version's state and the submission's state are two different clocks

Read on 2026-12-11, after build 76:

    VERSION 1.72  WAITING_FOR_REVIEW  build 72 VALID  created 2026-11-22
    reviewSubmissions
      8f6fa12b…  submitted 2026-12-10T15:59Z  WAITING_FOR_REVIEW  item READY_FOR_REVIEW
      2faaa31a…  submitted 2026-12-05T01:13Z  COMPLETE            item REMOVED

**A version record created on 2026-11-22 and still `WAITING_FOR_REVIEW`
reads like nineteen days in a queue, and it was one.** `createdDate` is
when the record was made, not when anything was submitted; the record was
renamed from 1.62 to 1.72 and a build attached, which does not reset it.
The submission is the clock that matters, and the live one is a day old.
The 2026-12-05 submission was withdrawn rather than rejected — its item
is `REMOVED`, and a rejection would say so on the submission.

So there are three questions, not one, and `appStoreVersions` alone answers
only the first:

    which version record exists, and in what state  /apps/<id>/appStoreVersions
    which build is inside it                        /appStoreVersions/<id>/build
    whether it is actually in a queue, and since    /apps/<id>/reviewSubmissions

`scripts/asc.py` had no command for any of them, which is why this was
read with a throwaway script twice. It is worth a command — and it got
one: **`asc.py versions`** answers all three, and the gate's `asc` stage
runs it on a dry run so it is not first exercised by the release it checks.

**AND THE SAME QUESTION ONE SURFACE OVER — `asc.py testflight`, added
2026-12-15.** `versions` answers "is this release going anywhere". It does
not answer "can a tester install this build", and on a TestFlight-only
release that is the only question. `processingState: VALID` does not
answer it either: three things hold a fully processed build out of
TestFlight and none of them shows there.

| hold | where it shows | how it reads |
|---|---|---|
| export compliance unanswered | `builds/<id>` attribute `usesNonExemptEncryption` | `null`; TestFlight shows "Missing Compliance" and there is no install button |
| no group takes the build | `apps/<id>/betaGroups` — `isInternalGroup` with `hasAccessToAllBuilds` | without one, every build waits to be assigned by hand in the web UI |
| expired | `builds/<id>` attribute `expired` | ninety days after upload, silently |

The field that actually says yes is
`builds/<id>/buildBetaDetail` → `internalBuildState`, where
`IN_BETA_TESTING` means installable now and `PROCESSING`,
`MISSING_EXPORT_COMPLIANCE` and `READY_FOR_BETA_TESTING` are three
different nos. `/builds/<id>/betaGroups` is a **403** for this key — *"the
relationship does not allow this operation"* — so the groups are read from
the app instead.

`upload.sh` runs it at the end of every release now, loud and not fatal
for the same reason as the listing and website checks.

**What this means for the build after it.** Builds 73 to 76 are VALID and
behind 1.72. Putting a newer build in front of them means removing 1.72
from review and submitting a new record, which costs the queue position
the app has already waited for. Leaving it means 1.72 is what reaches the
store next and everything after it queues normally. Leaving it is the
default here, and changing it is Marc's call, not a release step.

## The release path, as actually run (2026-12-11)

Written down because it had been carried in my head and in commit messages,
and the one step that is easy to forget is the one that fails silently.

    . ./scripts/credentials.sh                 # App Store Connect, four vars

    . ./scripts/release-env.sh notarize        # Developer ID
    GAWP_BUILD_NUMBER=<n> ./scripts/notarize.sh        # calls bundle.sh itself
    GAWP_BUILD_NUMBER=<n> ./scripts/publish-download.sh
    python3 scripts/make-site.py               # NOT ./scripts/make-site.py
    ./scripts/deploy-site.sh

    . ./scripts/release-env.sh appstore        # Apple Distribution + installer
    GAWP_BUILD_NUMBER=<n> ./scripts/appstore.sh
    GAWP_BUILD_NUMBER=<n> ./scripts/upload.sh

    git commit -am "<n>: shipped to gawp.mdeller.com and uploaded to TestFlight"
    ./scripts/publish-github.sh                # the third surface

**THERE ARE THREE SURFACES, AND THE THIRD HAD NO SCRIPT.** Marc's
instruction of 2026-12-10 was *"Always update the version on
gawp.mdeller.com, GitHub, and TestFlight each time a new version is
built"*, and two of the three were scripted. GitHub was a thing to
remember, so on 2026-12-11 it was found 154 commits and five releases
behind — 1.73 through 1.77 missing, and the README's entire download
section, written locally every release by `readme-download.py`, had never
left the machine. The repository offered no download link at all.

`publish-github.sh` is that step. It is last because it publishes commits,
so the release commit has to exist first, and it refuses rather than
pushing when the README's version or digest disagrees with
`download.json` — a push that advertises a digest the served zip does not
match is worse than no push, because a reader who checks it is told the
build was tampered with. `--check` answers "is GitHub current?" and
changes nothing.

**There is no `release.sh`.** Looking for one and not finding it has cost
time more than once; `notarize.sh` is the entry point for the download
channel and `appstore.sh` for the store.

**THE CHANNEL ARGUMENT IS NOT DECORATION.** Both halves read
`GAWP_SIGN_IDENTITY`, and they need different certificates: a Developer ID
for notarization, which the store rejects, and Apple Distribution for the
store, which the notary service rejects. Each script refuses the other's
certificate by name, so sourcing the store's values before `notarize.sh`
stops the download channel dead. Source the channel you are about to run,
in the order above.

**`release-env.sh` is the step that fails silently if it is skipped.**
`appstore.sh` makes dry run its default and is loud about it — ad-hoc
signature, unsigned package, output named `-DRYRUN.pkg` — and `upload.sh`
correctly skips a file named that. So a release with those three variables
unset succeeds at every step and submits nothing. It happened on 1.75 and
came within one `ls` of happening on 1.76. `release-env.sh` reads both
certificates out of the keychain and finds the profile, and refuses rather
than leaving a variable empty, because an empty variable IS that silent dry
run. The gate's `release-env` stage drives all four of its refusals through
a shimmed `security`, so it needs no certificate and runs anywhere.

`notarize.sh` calls `bundle.sh release` itself; calling both is building
twice. `make-site.py` is not executable, so it is run as an argument to
`python3`. And a green gate proves the site was *built*, never published:
check the live server returns the new zip, and that `privacy.html` names
the new version, before saying a release is out.

## 1.77 went in front of the queue, 2026-12-11

Marc's decision (`appstore-queue` = `newest`): **the first version the
public sees should be the good one.** 1.72 was a day into a normal review
with build 72 inside it -- none of the edge antialiasing, none of the
blotch fix, none of the colour boundaries. Builds 73 to 77 were all VALID
at Apple and attached to nothing, because a record only accepts a build
whose version string matches it.

The price was stated before he chose and is real: **the queue position is
gone.** 1.72 would likely have been approved while 1.77 waits.

Done with `asc.py submit 1.77`, which is in the repo precisely so this is
not a sequence of portal clicks nobody can audit. It renames the record
rather than making one -- a record carries the screenshots, description,
support URL and age rating, and 1.62 -> 1.72 went the same way.

**Two things only a live run could teach, both now in the command:**

*A cancellation is not instant.* The record stayed `WAITING_FOR_REVIEW`
for seconds after Apple accepted the cancel. A rename sent into that
window is a 409, which would leave the queue position given up and the
record still saying 1.72 -- the worst of both outcomes. It now waits for
the state to move, and if it never does it says so rather than carrying on.

*"What's New" exists only for an update.* GAWP has never been released, so
1.77 is its FIRST store version, there is nothing to be new since, and
Apple answers `409 STATE_ERROR`, "Attribute 'whatsNew' cannot be edited at
this time". That stopped the command half way through, after the
withdrawal. The release notes reach people through TestFlight, which has
its own field; the store listing carries its description instead.

Read back rather than inferred from an exit code:

    version 1.77  WAITING_FOR_REVIEW  build 77 VALID
      submitted 2026-12-11T11:35:37  WAITING_FOR_REVIEW
      submitted 2026-12-10T15:59:22  COMPLETE, item REMOVED  (the withdrawal)

## 1.79 was rejected on design, 2026-12-21

Apple's first substantive review of this app. **Guideline 4 — Design**,
submission `caa9346a-d410-4b44-9996-9f2d7d772e90`, reviewed on a 15-inch M3
MacBook Air:

> we noticed an issue with the app's user interface that contributes to a
> lower-quality user experience than App Store users expect. Specifically, we
> found that when the user closes the main application window there is no menu
> item to re-open it.

They were right, and the cause was two lines of this repository rather than
anything subtle. `CommandGroup(replacing: .newItem)` took SwiftUI's **New
Window** out of the File menu, correctly and for a reason written beside it in
November — GAWP has no empty document to create — and nothing put a way back.
`AppDelegate` implements neither `applicationShouldTerminateAfterLastWindowClosed`
(default `false`) nor `applicationShouldHandleReopen`, so the red button left
GAWP running with every menu in the bar and no canvas to act on.

**Fixed in 1.83:** Window › GAWP Window reopens the main window, raising an
existing one rather than opening a second; the Dock icon reopens it too; and
`menu-check.sh` claim 4 asserts that item against the menu bar macOS actually
builds, so the gate fails if it ever goes missing again. The three claims that
file already made could not have caught this — all of them are built from a
regex that only matches a menu line carrying a shortcut, and the missing item
had none.

### What this cost, and what it did not

Nothing in the listing was rejected: not the description, the screenshots, the
privacy answers or the age rating. A design rejection leaves the version record
`REJECTED`, which is **editable**, so the record is renamed and given the new
build by `asc.py submit` rather than being recreated — the record carries the
screenshots and every metadata field, and a new one would carry none of them.

The queue position is the price, as it was on 2026-12-11. Builds 80, 81 and 82
were all `VALID` at Apple and attached to nothing while 1.79 sat in review,
which is the state `asc.py versions` is for and the reason it prints builds and
records separately.

### What goes in the review notes now

`resources/appstore/review-notes.txt` opens with what changed since the
rejected submission, by submission ID, and tells the reviewer how to verify it
in two steps — close the window, then Window › GAWP Window. A reviewer who has
already rejected the app once should not have to find the fix.

## notarize.sh shipped build 1 and called it a success, 2026-12-24

Run for build 90 with `GAWP_BUILD_NUMBER` unset, `notarize.sh` wrote
`build/dist/GAWP-1.1-notarized.zip` holding `CFBundleVersion` 1, and
reported:

    notarize  version 1.1 build 1
    notarize  accepted, stapled, strict, and the shipped zip round-trips

Every word of that is true. The zip was notarized by Apple, stapled,
passes `--strict`, and survives the round trip. It was also the wrong
build, and the exit code was 0.

`version.sh` defaults `GAWP_BUILD_NUMBER` to 1, which is right there — a
developer build needs some number — and wrong in a release script, where
the number is the identity of the thing being shipped.

**NOTHING DOWNSTREAM CATCHES IT.** `publish-download.sh` reads the
version from the manifest it is writing, not from the binary inside the
zip, so the website would have carried build 1 while the App Store
carried build 90, both labelled 1.90. The version checks that exist
compare the site against the manifest; both would have agreed, on the
wrong number.

The script had already made this exact argument one step short. Its
`GAWP_NOTARY_CHECK_ONLY` guard refuses to run with a build number set,
reasoning about "a stale zip to be published as the new one" — and then
the release path ran with no build number at all. `listing.sh` is the one
script in the release that already required it, in a line that says the
version is derived from it.

It refuses now. Verified by unsetting the variable: exit 1, naming the
artifact it would otherwise have written.

## appstore.sh dry-ran and exited 0, 2026-12-25

Cutting build 92 I ran `appstore.sh` without sourcing
`. ./scripts/release-env.sh appstore` first. With no identities exported it
signs ad-hoc, builds an unsigned package, names it `GAWP-1.92-DRYRUN.pkg`,
prints that name, and **exits 0** — which is the right default, since a real
submission should have to be asked for.

I read `AS_RC=0` and the version line and moved on. Nothing between there and
the store would have noticed: `notarize.sh` builds its own zip from the app
and succeeded honestly, the binary really was build 92, and the download
manifest and site really were 1.92. The dry run only affects the one artefact
the store receives.

**`upload.sh` caught it**, with the whole message being the point:

    upload    REFUSED: GAWP-1.91.pkg is not build 92.
              Pass the package explicitly, or re-run appstore.sh.

It refuses a `-DRYRUN` package, finds the newest real one instead, and then
checks that one's build number against the one being released — so a stale
package from the previous release cannot pass as this one either. Two guards
in one line, and the second is what fired.

This is the `notarize.sh` defect of the day before in the other direction. That
one had no guard and shipped build 1 while reporting success; this one had a
guard and lost a cycle instead of a release. The lesson is the same both times:
**a release script that exits 0 has not told you what it made.** `release-env.sh`'s
own header already names this trap in full — I had read it and still skipped the
line it exists to make unskippable.
