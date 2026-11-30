# GAWP Interface Design — Specification v0.1

**GAWP** · Graphical Atomic Workbench for Proteins
Status: design draft · 2026-11-17 · Marc C. Deller
Companion to `GRAMMAR.md` v0.1
Interactive prototype: https://claude.ai/artifact/7UhDZSg5WQ15TeEt4rP5dj

---

## 0. Thesis

**One shell, four workspaces, one command layer.** Not five apps.

Five organising philosophies were drawn and evaluated (Canvas, Script, Timeline,
Ambient, Contact sheet). Shipping any one alone produces a tool that is excellent
at one job and obstructive at the others. The structure that ships is Lightroom's:
a single shell with named workspaces, and a command surface present in all of them.

The fail state is **looking like it was built in Python**. That is a visual claim,
so it is settled with drawings rather than prose (see §7).

---

## 1. Architecture

| Layer | Decision |
|-------|----------|
| **Shell** | **Canvas.** Full-bleed viewport, one context-sensitive line, no permanent panel furniture. The other three workspaces are drawn inside it. Title bar, tool rail and command layer never move between workspaces. |
| **Workspaces** | **Script (⌘2), Timeline (⌘3), Sheet (⌘4)** — each a mode within the Canvas shell, not a separate window or document type. |
| **Command layer** | **Always present, docked bottom-centre.** A layer, not a mode. ⌘K in any workspace. |
| **Invariant** | Nothing may change state without writing a line into the canonical English script. |

### 1.1 Progressive workspaces

**A workspace tab only appears when its data exists.**

| Loaded | Tabs shown |
|--------|-----------|
| one crystal structure | Canvas · Script |
| + a trajectory or NMR ensemble | + Timeline |
| + a group (Boltz run, co-crystal series) | + Sheet |

This resolves the risk flagged against three of the five concepts — a timeline is
dead weight for a static structure, a contact sheet is dead weight for one model —
without a preferences pane. **The tab bar becomes an honest readout of what the
data actually is.**

### 1.2 Why each workspace exists

| # | Workspace | Steals from | Optimised for |
|---|-----------|-------------|---------------|
| 1 | **Canvas** | Figma, Sketch | figure-making, exploration |
| 2 | **Script** | Observable, Linear | reproducibility, teaching |
| 3 | **Timeline** | Final Cut Pro, Ableton | MD, ensembles, movies, EM classes |
| 4 | **Sheet** | Lightroom, Capture One | Boltz/AF campaigns, co-crystal series |
| — | **Command layer** | Raycast, Spotlight | the model, speed, dictation |

---

## 2. Canvas — the shell

- Full-bleed viewport. No menu bar furniture, no docked panel stack, no object list,
  no modal dialogs.
- ~~**Tool rail**, in the top toolbar beside the workspace tabs: the seven
  things reached for constantly (select · lasso · measure — cartoon ·
  sticks · surface — map).~~ *Was "left, 47px" until 2026-11-24, a toolbar
  until 2026-11-26, and is **out of the window** since: Marc's ruling that
  GAWP is driven by sentences. The menu bar carries what it held — a
  Workspace menu on ⌘1–⌘4 and a Tool menu for the three pointer modes. Both
  views were deleted from the source on 2026-11-29; see the decision log.*
- **One context-sensitive line**, immediately above the command field: names the
  structure at rest, the selection and its verbs when something is selected, what
  the pointer is over, a measurement's answer, an armed tool's next click, or a
  problem — in that order of priority, one at a time. *Was "transient glass
  inspector, top right" until 2026-11-25; see the decision log.*
- Scale bar bottom right. ~~Structure badge top left.~~ *(Removed 2026-11-22.)*

**Risk managed:** discoverability. ~~The rail carries the constant actions and
the workspace tabs advertise the rest,~~ **the menu bar carries both**, so
**⌘K is never the only route** to a feature. The rule is unchanged and it is
the rule that matters; only what satisfies it moved.

---

## 3. Script workspace

- Left panel: the canonical English script as a stack of cards, one statement each.
- Every line can be **disabled, edited in place, or dragged to reorder**; the view
  re-renders. Self-contained statements (`GRAMMAR.md` §7.3) make reordering safe.
- **Frozen bindings are visible**, indented under their own line, in amber, with
  version stamps. Provenance is never hidden.
- Header shows the count of lines and how many are frozen.
- A `.gawp` script panel is also the required **"everything frozen in this script"**
  surface from `GRAMMAR.md` §6.

**Why it is not PyMOL:** PyMOL's log is write-only history of what you already did.
Here the script *is* the live state, and it is the artifact handed to a reviewer.

**Risk managed:** reads as an IDE. It is a workspace, not the default, so nobody
who just wants to spin a structure ever sees a code panel.

---

## 4. Timeline workspace

- Viewport above, transport and tracks below.
- Tracks: **FRAMES · SELECTIONS · CAMERA · LABELS**. Clips are draggable.
- Scrub at 120 Hz on the trackpad. Camera moves, selections and labels are
  **keyframed clips**, so a movie is edited rather than programmed.
- Transport shows frame index, total, and simulation time.
- Export presets to ProRes / H.265 at 4K.

**Why it is not PyMOL:** movie-making is a first-class timeline instead of `mset`
and `mview` incantations, and a trajectory stops being an awkward guest.

Uses the member vocabulary from `GRAMMAR.md` §8.1 — the track label reads FRAMES,
MODELS, SEEDS or CLASSES according to what was loaded.

---

## 5. Sheet workspace

- Filter chips across the top, expressing the same English used on residues
  (`ipTM above 0.7`, `aligned to 1abc`, `clashing`).
- Contact-sheet grid of the survivors, each with an ID and a confidence score,
  colour-coded by band.
- **Loupe panel** right: the selected member plus its metrics (ipTM, pTM, mean
  pLDDT, interface PAE, clashes, RMSD to reference, seed spread).
- Filmstrip along the bottom.
- Keep / reject / shortlist are single keystrokes.

**Why it is not PyMOL:** 512 predictions in PyMOL are an object list and a Python
loop. Here **the set is the unit of work** and the metrics sit beside the picture.

This is the prediction-triage workflow nothing currently does well.

---

## 6. Command layer

- **Docked bottom-centre**, collapsed to a thin pill reading the workspace-appropriate
  prompt ("Ask or command…", "Filter the set…").
- **Decision: docked, not centred.** A centred Spotlight-style panel photographs
  better but covers the structure while working, and this is a tool people sit in
  for hours.
- Expands **upward** on ⌘K into: the utterance, the **compiled canonical script
  echoed before anything runs**, and a result card. *Built 2026-11-25 as the
  tray: the echo and the completions sit directly above the field, and the
  answer is the line above them rather than a card.*
- Results are **inspectable cards** — a PAE matrix, residue chips, metrics — never
  chat prose. Every factual claim carries a provenance chip (`GRAMMAR.md` §2).
  *Deviation, 2026-11-25 to 2026-11-26: the CARD is gone and the rule it carried
  is not. An answer is the one line's `result` level — the value, its criteria
  beside it rather than in a tooltip, and the `frozen` mark only on a claim that
  is a dated record. `ResultCard` and the stack it lived in were deleted with the
  other floating surfaces; the authored-with chip is drawn on the echo. What was
  lost for one build was the SURFACE, not the rule: a card with no reader took
  forty-odd messages with it, which is the 2026-11-26 row in the decision log.
  Still not prose, and still not a panel.*
- Placeholder prompt changes per workspace; the layer itself never moves.

**Risk managed:** hostage to model latency and accuracy. Because it is a layer over
four working workspaces rather than the whole interface, a slow or wrong answer
still leaves a usable app.

---

## 7. Looking native

### 7.1 Decided

| Item | Decision |
|------|----------|
| **Icon language** | One monoline set, 17px, **stroke-width 1.6 throughout** — rail, workspace tabs, transport. Drawn for this app. No borrowed toolkit glyphs. |
| **Typography** | A real type scale with weight contrast. `font-variant-numeric: tabular-nums` on every number. |
| **Spacing** | 8pt grid, obeyed without exception. |
| **Colour** | One accent hue. Semantic colour (confidence bands, warnings) kept separate from the accent. |
| **Materials** | Translucent inspectors that sample what sits behind them. |
| **Motion** | 120 Hz interaction. Nothing ever shows a spinner. |

### 7.2 Two palettes, designed separately

Light and dark are built independently, **not inverted**. What changes:

- viewport ground, glass materials, chips, borders
- **the ribbon depth ramp inverts**: dark goes 26% → 68% lightness as geometry comes
  toward the viewer; light goes 74% → 32% and gains saturation instead

An inverted dark theme produces grey mush on a light viewport. This is the single
most visible instance of the general rule.

### 7.3 Review checklist — the Python tells

Re-run this list against the real app periodically. They creep back one control
at a time.

| Tell | Replacement |
|------|-------------|
| Toolbars of 16px icons stacked three rows deep | one monoline set, single stroke weight |
| Grey gradient panel headers with 1px bevels | translucent materials sampling the backdrop |
| Tabbed property panels, tree widgets with disclosure triangles | one context-sensitive line, progressive workspaces |
| A modal dialog for every parameter | inline editing |
| 11px system font, no hierarchy | real type scale, weight contrast, tabular figures |
| Controls flush against panel edges, inconsistent padding | 8pt grid without exception |
| No animation, or animation that stutters | 120 Hz, no spinners |
| A dark theme that is a numerically inverted light theme | two palettes designed independently |

---

## 8. Build order

1. **Canvas** — proves the Metal renderer.
2. **Script** — proves the grammar.
   Together these two are v1. They are also the only two that every user needs.
3. **Timeline** — additive, v1.1.
4. **Sheet** — additive, v1.1.

The command layer is built alongside Canvas, because the echo-before-run contract
has to exist from the first statement the app ever executes.

---

## 9. Open items

| # | Item | Note |
|---|------|------|
| 1 | Keyboard map | full shortcut table; ⌘1–4 for workspaces is fixed, the rest is not |
| 2 | Multi-window / multi-display | one shell per structure set, or tabs within one window |
| 3 | Vision Pro | shared density map via SharePlay — deferred past v1 |
| 4 | iPad sidecar | Pencil lasso selection directly on the structure |
| 5 | Live collaboration | Figma-style shared cursors for pointing at residues in a meeting |
| 6 | Figure compositor | multi-panel layout, insets, leader-line labels, journal presets — large, high-value, needs its own study |
| 7 | Haptics | Magic Trackpad feedback on steric clashes during rebuilding |
| 9 | ~~Hovering a margin line does not light the atoms it affects~~ **— done 2026-11-24, by a route around the blocker.** `CanvasWorkspace` still cannot take a property or a modifier (its eighteen-modifier chain is one expression; thirteen blocks were lifted out and it still failed), so the hover does not go through it at all: `Engine` owns `previewing`, `previewHover(_:)` and a `nonisolated(unsafe) static weak var current`, and the margin calls it directly. That static is global mutable state and is stated as such beside it — bounded by GAWP being single-window (open item 2), and the day a second window exists it must become the parameter it should have been. The chain split remains undone and is the real fix. |
| 11 | ~~`--storeshot` renders the margin empty~~ **— found and fixed 2026-11-24.** `.glassEffect` loses EVERYTHING inside it when `ImageRenderer` rasterises a store shot, not just the material. The margin carried `.glassEffect(snapshot ? .clear : .regular, …)`, which looked careful and was not: `.clear` is not enough, the modifier must not be applied at all. Ruled out in order — a hardcoded three-line script vanished the same way (not the data), `Text` rendered elsewhere in the same image (not `Text`), a plain `VStack` changed nothing (not `LazyVStack`), and a red fill outside the chain filled the column (the view was in the tree). Guarded, because nothing fails when it regresses: the screenshots just quietly lose the feature. The second half is fixed too — a store shot's margin now shows `storeShotScript`, the script its own figure was built from, instead of whatever `--script` the invocation carried. |
| 10 | **A long script is readable** — DECIDED and BUILT 2026-11-25 | Marc was shown the four options with the margin rendered under each, and chose **E (a derived state header) with D (a subject filter)**. The header answers the question the history cannot — *what is colouring chain B right now?* — from `SceneState`'s own dictionaries, **derived on every draw and never stored**, because a stored summary is a second copy of the truth and disagrees the first time something changes without going through it. It hides nothing: the full history is directly underneath. **D WAS THE RISKY ONE AND WAS CHOSEN KNOWINGLY** — a filtered history reads exactly like a complete one, which is how somebody concludes a figure was built differently from how it was. Two things stop that: the filtered lines keep their OWN numbers, so three lines numbered 47, 112 and 260 cannot be mistaken for a three-statement script, and a note in the warning colour states `showing 3 of 301 — filtered to chain B`. Neither is optional. C (folding) was rejected as the text editor the concept warned about. |
| 12 | **A saved script put `load` last** — FIXED 2026-11-25 | The app's saved script read `show the protein as cartoon` / `colour the protein by chain` / `load "…1atp.cif"`: the load behind the two lines that depend on it. `loadStructure` adopts the structure, which applies the load defaults, which append `show` and `colour`; the load line itself was appended at the end of `run()`. It is appended where the load is DISPATCHED now, before `loadStructure` is called. **This is not a replay fix.** The CLI exports a byte-identical image from either ordering — measured, both 335,700 bytes — and the app's `--script` path could not be made to demonstrate a difference either way. What it fixes is the script telling the truth about what happened and when, which is what §1 makes it for, and what a reader opening the file expects. An earlier attempt put the append just before `CommandLayer.run` and changed nothing, because the load has already happened by then. |
| 8 | **Measurements are drawn** — FIXED 2026-11-25, with one part still open | `measure the distance between residue 10 of chain A and residue 30 of chain A` draws a dashed line between the two points with `8.31 Å` typeset at its midpoint, and a hydrogen-bond measurement draws one line per bond. **THE COMMONEST MEASUREMENT CARRIED NO ATOM PAIR**: `distance` works between CENTROIDS whenever either side is more than one atom, which is what "the distance between the ligand and the site" has to mean — so `MeasureResult.pairs` was empty and the first version of the overlay, which took pairs, drew nothing for it. Measured in the app (`measurements: 1, pairs: 0`) rather than reasoned about. The two centroids were computed and thrown away; `MeasureResult` carries them now. **STILL OPEN: the lines are not depth-tested.** They are placed the way the residue labels are placed, projected to the viewport and drawn over it, so a line whose midpoint is behind the molecule is still visible. PyMOL draws its distance lines in the scene. Matching the labels' existing behaviour was chosen over inventing a second rule; a depth-tested primitive is a renderer change. |

---

## 10. Decision log

| Date | Decision |
|------|----------|
| 2026-11-30 | **PICKING READS A BUFFER ONLY THE RASTERISER WRITES, and holding a traced frame starved it.** `pickLive` answers from `liveIDTexture`, filled as colour attachment 1 of the raster pass; a traced frame writes no such buffer. While a traced figure was being painted over every twenty frames the ids were refreshed BY ACCIDENT, so clicking worked for the wrong reason. Keeping the traced image broke it, and the gate said so exactly: `no atom pixels at all`. Each settle now draws ONE raster frame first — the same image the drag was showing, so nothing flashes — and traces from the next. 361 of 362 frames traced, 59.5 fps. |
| 2026-11-30 | **AND THE FIRST REPAIR MISSED A FIGURE THAT LOADS INTO A SETTLED VIEW.** `settle()` marks the ids stale, and it fires only on the TRANSITION into `.settled`. A structure opening while the view was already settled never reached it: the one raster frame had been spent before that structure's geometry existed, and nothing refreshed the empty buffer — a click found no atom anywhere on a figure plainly covered in them. The figure changing is as invalidating as the camera moving, so it is marked where the tracer's own acceleration structure is already invalidated for the same reason. Interaction 17 of 17. |
| 2026-11-30 | **THE LIVE VIEW CLAIMED TO REFUSE A SURFACE AND DID NOT.** `prepareTracer`'s own doc comment said it returns false when the figure asks for something tier C will not draw, *a surface, say* — and no code implemented it. So `show the protein as surface with shadows` traced the ATOMS UNDERNEATH the surface and presented overlapping van der Waals spheres as a solvent-excluded surface: R2's plausible wrong answer, in the viewport, and the export has refused it by name since it was written. `TracedFigure.untraceable` is now the one owner of the rule, the viewport says which style it is rastering and why, and the surface case went from 16.4 fps to 60.0. |
| 2026-11-29 | **The tool rail and the workspace tabs are deleted, not merely unplaced.** `ToolRail` and `WorkspaceTabs` stayed in `GAWPApp.swift`, complete and uninstantiated, for the three days after Marc's 2026-11-26 ruling, with two tests asserting they are NOT placed in the window. Fable's end-to-end review read 85 lines of reachable-by-nothing chrome exactly as this project's named defect class — built and not wired — and filed it as a finding. Code nothing calls is not a feature held in reserve; it is a claim every later reader has to disprove. The ruling stands and the views are gone; `Shell.Tool` and `ToolIcon` stay, because the Tool menu uses the first and the icon set is §2's own. §2's prose is struck through rather than rewritten, so the rule it manages — ⌘K is never the only route — stays readable beside what now satisfies it. |
| 2026-11-29 | **The app's own ⌘E can be run, and now is.** `performExport` ends in an `NSSavePanel`, so no unattended stage had ever executed it — a function that held three defects at once on 2026-11-29, all three found by READING it rather than by running it. `--exportto <path>` skips the panel and changes nothing else; `scripts/export-check.sh` drives two cases through it and measures the pixels, because the failure it catches is a perfectly valid PNG of nothing. **It needs a drawn window**: the app's export shares the viewport's Metal device and drawable, so a run with no window exports a blank page with a scale bar on it — measured, not assumed — which is why this stage sits with the others that need the screen, and declines rather than fails when the session is locked. |
| 2026-11-29 | **The annotations panel is grouped by source, and the databases fold.** Wiring five sources into one quarter-panel made it unusable: 114 chips on 2RH1, of which about twelve are reachable without scrolling — a list nobody can reach is no improvement on a list that was never fetched, and it was my own work that did it. Grouped now, one foldable row per source, each showing its live count while folded (`UniProt 21 of 24`), with the structure's own annotations open because they need no network and are complete offline. Same fold gesture the model panel already uses. **And making it readable found a defect immediately:** π-cation read **7** on 1ATP, where the ligand is ATP and ATP has no cation. It was taking rings and cations from the UNION of the two sets, so it counted the kinase's own lysines against its own aromatic side chains — true interactions, and not the question the panel asks. The same shape as the salt-bridge artefact earlier the same day, where a ligand charge rule reached the backbone. Scoped to the two cross pairings and nothing within a set: **7 → 1**. The test asserts it by construction — two sets with no cations between them can yield no pairs, however many the protein holds internally. |
| 2026-11-29 | **Pfam, KLIFS and GPCRdb, and a refusal that was being reported as a finding.** All five of Marc's sources are wired. Each is keyed by an accession and each answers in a DIFFERENT frame, which is the whole difficulty: Pfam (via InterPro) and GPCRdb speak UniProt positions and take the SIFTS hop; **KLIFS answers in author numbering already** and must not be hopped, or an already-translated number is translated twice. GPCRdb is keyed by the UniProt entry name lowercased, not the accession. KLIFS costs two requests, the entry giving a `structure_ID` the pocket is keyed by. **THE DEFECT, and it is the worst shape there is.** The policy's `allowedHosts` listed SIFTS and UniProt while the function called five services, so KLIFS and GPCRdb were blocked — and the `catch` rendered the block as `(not a kinase)` and `(not a GPCR)`. About 1ATP, which IS a kinase. A refusal dressed as a finding is R2's plausible wrong answer at its worst, because a reader has no reason to doubt it. Three repairs: the host list matches what the code calls; only an EMPTY result means "not a kinase"; and `FetchError.httpStatus` exists so a 404 — which GPCRdb uses to mean "no record", a real finding — can be told from a failure without parsing English. Verified by reading the egress cache rather than the screen: five requests for 1ATP, four for 2RH1 with KLIFS correctly absent. |
| 2026-11-29 | **The UniProt panel fetches, and a guard that could not pass made it look as though it never would.** Two accession-keyed requests and nothing else leaves the machine: SIFTS says what the chain is, UniProt says what is known about it, and the sequence of THIS structure goes nowhere — that is the whole reason for going through SIFTS. **The bug was mine and it was invisible.** `adopt` increments `structureRevision` a few lines above where the task is started, and I captured `structureRevision + 1` as the staleness stamp: a number no load would ever carry, so the guard could never pass, every answer was discarded, and the chip read `UniProt …` for ever. A guard that cannot PASS fails exactly like one that cannot FIRE — silently, and indistinguishable from waiting. Two repairs: the stamp is right, and the wait is now bounded, so after twenty seconds the chip says `(no answer in 20 s)` instead. §7.1 bans the spinner for the same reason: a surface that can only say "working" can never say "failed". **And the panel checks itself.** On 1CRN it draws `disulphide 3–40`, found by geometry from these coordinates, directly above `Disulfide bond 3–40`, a curated record in a different numbering frame mapped across by SIFTS. Two independent sources naming the same residues; a hop out by one would show. Asserted offline on 2RH1, where the fusion construct's renumbering makes the agreement non-trivial. |
| 2026-11-29 | **The PDB source needs no network, because the answer is in the file.** Marc named five annotation sources — KLIFS, GPCRdb, UniProt, PDB, Pfam — and four of them are lookups. The fifth is not: `_struct_site` and `_struct_site_gen` are in every deposited entry with a ligand, and GAWP had never read either. `DerivedAnnotations` works a binding site out from the COORDINATES by distance; the entry says *"BINDING SITE FOR RESIDUE ATP E 355"* and was checked by the people who solved it. Those are different claims, so the panel draws both and keeps them in separate rows: a reader who cannot tell a computed contact from a deposited assertion cannot tell which one to argue with. The PDB chip is therefore live on load, offline, and `pendingAnnotations` no longer lists it — a chip that said "PDB …" would be waiting for a letter it had already opened. A structure with no SITE records reads `(no site records)`, which is an answer; 1CRN has none. **A member that cannot be matched is counted, not dropped:** a SITE record can name a residue in a symmetry copy or in a chain nobody modelled, and a chip showing three residues of a four-residue site without saying so would be quietly wrong about its size — `resolved + missing == declared` is asserted on three structures. |
| 2026-11-29 | **A panel chip opens residues; it never guesses a noun.** Marc: *"all annotations and chips should be interactive with the structure on the canvas like the sequence ruler is."* The first annotations panel wrote `select the metal sites` and `select the modified residues` — English that reads perfectly and that §5's vocabulary does not contain. Both chips drew LIVE on 1ATP and both would have answered *nothing in this structure is called "the metal sites"*: a panel built to make annotations clickable, whose chips mostly could not click. Nothing caught it, because the view asked only whether a `String?` was non-nil. A chip now carries RESIDUE PHRASES from the annotation's own residue indices, and clicking runs `ResidueOpening` — the ruler's rule — so the sticks, the halo, the script and the cards get one answer. `LivePanelTests` resolves what every live chip and row would submit against the real grammar on four structures; a chip that selects nothing fails the suite. |
| 2026-11-29 | **A chip toggles as a SET, with no modifier key.** `ResidueOpening.after(chip:open:)`: a chip whose residues are not all open adds the missing ones, so metal site 1 and metal site 2 compose by clicking both; a chip whose residues are all open closes exactly those and leaves the rest. ⌘ exists on the ruler because a plain click on one residue has to be able to mean "just this one"; a chip already names exactly what it means, and a modifier a panel needs but never shows is a rule nobody can discover. |
| 2026-11-29 | **`ResiduePhrase` is where GAWP names a residue, once.** `residue 45 of chain A` was written character for character in two modules — `CanvasWorkspace.residuePhrase` for the ruler and the viewport, `Interactions.label` for the interaction rows — and the panels were about to add a third. The phrases have to match exactly or two surfaces open the same atoms twice and neither closes the other, which makes this the kind of rule that must have one spelling. Both call sites now do. |
| 2026-11-29 | **A chip offers only residues that have atoms, and says so when a site has none.** 2RH1 found it, through the new `LivePanelTests`: β2AR's N-glycosylation sequons sit at residues 6 and 15, the N-terminus is disordered and unmodelled, and the motifs panel drew three live chips offering to show residues with no coordinates. They are real annotations — a sequon is a property of the SEQUENCE, and `isObserved` is false, and `ANNOTATION.md` already draws unobserved residues as a texture — so the answer is not to drop them. `ResiduePhrase.observed` filters what is OFFERED, and a site whose residues are all unmodelled is drawn inert with `(not modelled)` after its name. Dropping it instead would make the kind chip count four sites and the panel show three, which is the quiet kind of wrong. |
| 2026-11-29 | **A chip draws `display` and nothing else.** The panel read "2 metal sites 2": `Kind.counted(n)` already puts the count in the label and the view appended it again. The count now appears in one place, and a test asserts each chip's text states its count exactly once. |
| 2026-11-17 | Unified shell; Canvas is the skeleton, not one option among five |
| 2026-11-17 | Script, Timeline, Sheet are workspaces on ⌘1–⌘4 within the Canvas shell |
| 2026-11-17 | Workspace tabs are progressive — they appear only when their data exists |
| 2026-11-17 | Command layer is a layer present in all workspaces, not a mode |
| 2026-11-17 | Command layer docks bottom-centre, expanding upward; not centred |
| 2026-11-17 | One monoline icon set, 17px, stroke-width 1.6 |
| 2026-11-17 | Light and dark palettes designed independently; ribbon depth ramp inverts |
| 2026-11-17 | Build order: Canvas + Script = v1; Timeline + Sheet = v1.1 |
| 2026-11-17 | §2 said "the eight things reached for constantly" and then listed **seven** (select · lasso · measure — cartoon · sticks · surface — map). The list is the more specified of the two, so the rail is seven tools in three groups and the count is corrected. Found while implementing task 2.14, whose test asserts the rail's contents against §2's own names rather than against a number. |
| 2026-11-27 | **Four routes added, and one feature that cannot have one.** ⌘S is **Save Session…**, which the app had no route to at all: it was bound to Export Figure and nothing wrote the script anywhere, so closing GAWP lost the figure. ⌘Z and ⇧⌘Z are undo and redo, replacing SwiftUI's own items — which were in the Edit menu wired to a document undo manager GAWP does not have, present and greyed out. The Help menu types `help`, replacing SwiftUI's default item, which opens a help book GAWP does not ship. And the Measure menu gains three Count items, which are there for a reason beyond discoverability: `help`'s examples are GENERATED from `MenuCatalogue`, which is what stops help ever suggesting a sentence the grammar refuses, so a verb no menu item names is one help can list and not demonstrate. **Every one of them goes through `statementRequested`**, the same channel the menu bar has used since the tab row came out: the click is a way of TYPING, so it lands in the script and the margin like anything else and there is no second route into the scene. **`mutate` has no menu item and cannot**, which is a real exception to §2's "⌘K is never the only route": a menu item cannot name a residue number, and an item that opened a dialog to ask for one would be the modal parameter panel §7.1 refuses. The sentence is the route, and it is recorded here rather than left as an oversight. `export … as pdb` is reached the way every other export is, by ⌘E after the sentence has set the format — and the deflection message now says ⌘E writes the COORDINATES rather than the figure, which is the exact mistake that message was written to prevent, pointed at the wrong file. |
| 2026-11-26 | **The row of workspace tabs and tool icons is out of the window: GAWP is driven by sentences.** Marc: *"Remove the top menu and icons; let's do this to double down on making GAWP fully language-driven."* Four of the seven icons were sentences already — the cartoon icon wrote `show the protein as cartoon` through `Shell.Tool.statement` into the same command layer a typed line goes through — and all four are in the Show menu. §2's rule that *"⌘K is never the only route to a feature"* survives the removal because the MENU BAR becomes that other route: a Workspace menu on ⌘1–⌘4 and a Tool menu for the three pointer MODES, which are the one thing on that row the language genuinely cannot say. The workspaces stay progressive, but at the moment of asking rather than by hiding a tab: a `CommandMenu` is static and cannot read the view's state, so the menu always lists four and opening one with nothing in it says so on the line. The viewport now reaches the top of the window, which is what focus mode was hiding the row to achieve. |
| 2026-11-26 | **The figure and everything drawn over it live in ONE rectangle.** `.ignoresSafeArea` on the canvas alone expanded the Metal view to the window while every overlay stayed in the margin-inset width — 960 against 680, so measurement lines, the lasso's hit test and the selection popover were all 140 px left of the molecule, which is half the margin. The modifier moved to the end of the chain, so the canvas, the overlays and both gestures expand together. `InteractionTest.oneViewportRectangle` compares AppKit's frame for the layer the GPU draws into against SwiftUI's frame for the space the overlays occupy, which are two independent measurements of the same thing. |
| 2026-11-26 | **The viewport is full-bleed and the camera's centre line is not.** Marc's ruling, asked on the day: the figure keeps painting under the glass per §2's full-bleed canvas, and `Camera.viewportShift` moves the frustum by half of what the margin and the bottom strip hide, so the molecule sits and pivots in the middle of what you can SEE. `target` stays on the molecule, so an orbit still turns about the molecule; an export takes the same camera with the shift removed, because a PNG has no chrome over it. |
| 2026-11-26 | **The mouse is something this repository tests.** `InteractionTest` was written for builds 7 to 16, which shipped with every viewport interaction dead while every check stayed green — and `ci.sh` never invoked it, so it reported INCONCLUSIVE for ten builds. It runs in CI now, posts events through `NSApp` rather than the window, and awaits rather than spinning the run loop. Fable planted seven interaction defects at once and the 746-test suite passed; the twelve checks in the stage are each mutation-tested, and four of them could not fail when first written. |
| 2026-11-18 | **Parsing is not executability.** `colour the important bits` parses — `colour <name>` is valid grammar for a named selection and `consumeName` is greedy — so the command layer claimed it as Tier 1 and the translator never saw it, leaving an unresolvable name that becomes an empty selection at run time: §0's PyMOL tell 7 exactly. The layer now checks bare names against what resolves (user-named selections, loaded structures, accession/ligand codes, paths) and sends anything else to the translator to ask about. Found while implementing §6's command layer for task 3.10. |
| 2026-11-18 | **The scene has no mutating API except `apply(_ statement:)`.** §1's invariant ("nothing may change state without writing a line into the canonical English script") is enforced structurally rather than by convention, and `JournalledScene` counts mutations and script lines independently so the invariant is observable in a test. |

| 2026-11-20 | **The app applies the load defaults, through the command layer.** Opening a file in the app gave uncoloured spheres while the same file through `gawp-cli run` gave a cartoon coloured by chain: `Defaults.scriptLines` had one caller, the script runner, and `loadStructure` set the badge, the ribbon and the viewport and stopped. The defaults are emitted as script lines — compiled, run and appended as cards — rather than applied to the scene directly, because §1 allows no state change without a script line and a default is not an exception to it. A default that writes itself into the script is one the author can read, edit, delete and regenerate from; a default applied behind the script is exactly the silent change §1 exists to forbid. |
| 2026-11-20 | **The viewport draws the legend, and the legend is content.** §4 rule ② — "a property-coloured figure without a scale is uninterpretable" — has been honoured by the exporter since Phase 2 and by the app never, so `colour by B-factor` on screen was a rainbow with nothing to read it by and the exported PNG carried a scale its author had never seen. Because it is content rather than chrome it takes the corner the exported figure puts it in, and the selection chip, which is chrome and never exported, moves up to make room. `SceneRenderer` remains the only producer: a viewport that built its own legend could disagree with the file sent to a journal. Above eight entries it says how many it is not showing rather than truncating in silence. |
| 2026-11-24 | **The sequence panel zooms, and has a minimap.** Fable step 4's last piece, and the one that makes the rest of the panel worth having: the panel fitted the whole chain across the window, so a 350-residue kinase got about five points per residue and the row labelled `sequence` showed no sequence — Marc asked for "actual sequences with numbering" and at five points there is none to read. A long chain now opens on a readable window centred on the selection, with the whole chain as a minimap above it; ⌘] ⌘[ zoom and ⌘0 fits. **A chain that already fits is never windowed and has no minimap**, because a map of the whole thing under a view of the whole thing is furniture claiming to be information. Crambin is unchanged. |
| 2026-11-24 | **The selection popover, and one fewer overlay in the top half.** Fable step 3's last piece: a glass capsule anchored beside the selection with Show as, Colour, Hide and Look at, which is what replaces the far-right dropdowns and puts the verb about 20 pt from its object. `Camera.screenFraction` projects the selection's centroid; it returns NIL behind the camera, because a perspective divide by a negative w flips the point to the opposite corner and would park the popover somewhere confident and wrong. **The styles and ramps moved into `MenuCatalogue`**: the context menu had typed its own list of six and this was about to type a second. **And the floating inspector's "N residues" folded into the context bar** — it was real information the bar did not carry, but it said it in the TOP HALF, which the overlay budget forbids. The bar now reads `2 residues · 12 atoms`: the same two facts, 1,900 pixels closer together, one overlay fewer. |
| 2026-11-26 | **The wiring guard covered the file the defect was found in, not the rule.** `WiringTests` reads the app's source for views that accept a closure and never call it — the project's signature defect in its purest form — and it read `GAWPApp.swift` alone, which was most of the app when it was written and is less of it every week. Widened to the whole target, it immediately found `MarginView.onStatement` and `MarginView.annotations`: the sites list was deleted from the margin on 2026-11-25 and both parameters stayed, accepted by a view that read neither, **with `AnnotationRibbonTests` asserting that the app still passed them** — a test standing at one end of a wire that ends in nothing, which is what its own comment warns about. It also gained a check for DATA a view never reads, not just callbacks, which found `CommandBar.pending` (the echo moved to the tray and the parameter stayed) on the run that added it. **Two smaller repairs in the same pass.** An EDIT is an act: `OverlayLine.clears(_:)` has listed `.statement`, `.edit`, `.escape` and `.click` since it was written and the app consulted it for `.statement` alone, so disabling a line and replaying the script left an answer about the script as it was. And a problem now says what KIND it is — `CommandLayer` labels every card it makes, the only reader of those labels was `ResultCard`, and the line said `Not run` to all four, including to a QUESTION, which is the app asking the user for a criterion rather than refusing what they asked for. |
| 2026-11-26 | **The app went quiet when the status overlay went, and the line it was replaced by became a banner.** Found by asking `--script` to print what the ONE LINE says beside what the app recorded, which is the difference the harness could not see: it read `cards`, the app's record of what it decided to say, and called that speech. **(1) FORTY-ODD MESSAGES HAD NO SURFACE.** `note(…)` appends a `.note` card; `ResultCard` drew `.note` cards; `ResultCard` lived inside `StatusOverlay`, deleted on 2026-11-25 and left composed by nothing. So the fetch receipt, every PyMOL/ChimeraX/trajectory import summary, `No style sheet called X`, ``spin` is not applied in the viewport`, the align and compare RMSDs, every `changed nothing: …` explanation and **the reason behind a line that did not parse** went into the record and onto no screen. Build 1.35 (35) shipped that way. **(2) A PROBLEM LASTED FOREVER.** `OverlayLine` documents a problem as lasting one act *"so it cannot become a banner"*; `liveProblem` scanned the whole of `cards`, which is append-only, so one refusal held the top of the ladder for the session and every selection and hover after it was outranked. The line that reads like the clearing is the re-arming — `if OverlayLine.clears(.statement) { problemDismissed = false }` makes a dismissed problem visible again. **(3) AND THE RESULT NEVER CLEARED EITHER**: it read `measurements.last`, permanent state, so one measurement pinned the line to its number and no selection made afterwards could reach it. **The repair.** An act records where it begins in the record (`actBegan`), and the line considers only what this act said; `liveAnswer` holds the newest answer and is cleared by the next act. A note is an ANSWER on the line, split at its first `: ` or `. ` so the claim is the subject and the reason sits beside it, the shape a measurement already had. Ten call sites moved from `note` to `problem` under a rule now written beside both helpers: **a statement that did not run is a problem; one that ran and did nothing is an answer.** `OverlayLine.Answered` gained `isFrozen`, because §3's frozen mark says a number is a dated claim and a fetch receipt is not one. The harness counts a problem as speech (ten statements would otherwise have begun reading as silent failures), and `problem(…)` refuses to repeat itself, since `use the Nonexistent style` is refused by two guards for one statement. `ResultCard` and `CommandBar`'s unread `cards` and `pending` are deleted, and `WiringTests` now catches a view that accepts DATA it never reads — it found `pending` on the run that added it. |
| 2026-11-26 | **The context bar's remains go, and the chrome render turns out to have been blind to the line that replaced them.** Build 1.35 (35) went to TestFlight and its RELEASE build printed a warning an incremental build had been hiding: `let target = selection ?? polymerSubject`, dead inside `ContextBar.model` since the Show and Colour verbs moved to the menu bar. Pulling that thread found `ContextBarView` (103 lines, composed by nothing), `ContextBar.model` (called only by its own tests), `Menu`, `Model`, `maximumMenus`, `offeredStyles` and `offeredColourings` (no reference anywhere in the tree) — kept on 2026-11-25 on the strength of a comment saying they stayed. **Two tests had been asserting that nothing constructed the view**, which the tree satisfied for four builds while the declaration sat there; both now require the declaration itself to be absent. Ten tests of the dead model were deleted rather than moved, each rule being already held on the live surface (`OverlayLineTests`, `OverlayLineViewTests`, `ContextMenuTests`); the two that read live wiring stayed. **The `ci.sh` dead-binding gate did not catch this and its own stated limit says why**: an incremental build re-emits warnings only for modules it recompiled, and `GAWPStyle` was not one of them. **AND THE PART THAT MATTERED MORE.** `StoreShotTests`' rule — a SwiftUI `Menu` is AppKit-backed and `ImageRenderer` paints it as a yellow placeholder, so a store screenshot must draw menu labels as text — was retargeted from the bar onto the line, and the line had four menus with no snapshot branch at all. Checking that by rendering showed something worse: the capsule with NO LINE ABOVE IT. A snapshot runs no load path, so `derivedSites` was empty and `scene.scene.selected` nil, and the line could only ever reach its structure level with no controls — the surface that replaced five others appeared in no chrome render with any of its controls, and the menu rule had nothing to be true or false about. `shownSites` and `shownScene` fix that the way `shownStructure` and `shownRibbon` already did. Only then could the defect be photographed: two yellow blocks where `Show as` and `Colour` belong, **0.0014 of the image — against a `ci.sh` placeholder threshold of 0.005**, which was set against a chrome render that is 83% placeholder when the canvas fails. A whole-viewport rule cannot see a two-menu defect in the part of the picture a buyer reads. The gate now renders WITH a selection in the script, so a menu exists to be drawn, and refuses anything above 0.0002; the clean render measures 0.00000 in both colour buckets. |
| 2026-11-25 | **The glass inspector is deleted, and §2 names the line instead.** The fifth and last of the floating surfaces to go, after the context bar, the selection popover, the status overlay and the margin's sites list. Three reasons, in order of weight. (1) **It said what the one line says.** `ContextBar.inspectorDetail` existed only to suppress whatever the context bar had already said; with the bar gone it was comparing against `scene.scene.selected` and `selectionDetail`, which are precisely the subject and detail `OverlayLine.resolve` prints at the selection level — so on an ordinary selection it suppressed itself entirely, and otherwise stated one fact in a second corner. A function whose job is to stop a duplicate is an argument for deleting one of the two surfaces. (2) **It was never composed after the consolidation.** `canvasFurniture` held the only `InspectorView(...)` and nothing referenced `canvasFurniture`, so the card had quietly returned to being drawn by nothing — the same state it was in from task 2.14 to 2026-11-20. (3) **Its dismiss tap was the dead viewport of builds 7 to 16**: `.onTapGesture` after `.frame(maxWidth: .infinity, maxHeight: .infinity)` claimed every mouse-down on the canvas, so rotation, selection, the lasso and both measurement picks died together for ten builds. **The hazard outlives the card**, so `HitTestingTests`' two inspector-shaped guards were retargeted at `ViewportSiteOverlay` (gestures belong on the positioned marker, never on the full-size reader) and `ViewportAnnotationOverlay` (decoration refuses hits outright) rather than deleted with their subject. The retargeted pair was then checked by breaking the source on purpose: the first version of the marker guard PASSED the broken build, because "a `.position(` appears somewhere earlier in the file" is satisfied by any tap below the marker function, so it is asserted by slice now. §7.3's objection to "tabbed property panels" is answered more completely by there being no panel than by a panel that closes itself. |
| 2026-11-24 | **Three rulings from Marc, and the vocabulary pass.** (1) **One term for residues without coordinates: "not modelled".** The interface called it four things — "unobserved" in most places, "honesty" as the margin's notice prefix, "ghosted" in a renderer line, "not modelled" in the new gap annotations. `HonestyFlag` gained a `label`, because interpolating a case name printed `unobserved → ghosted`, which is two pieces of jargon and neither is the word. The RAW VALUES are untouched: they key saved sessions and the CLI's `honesty` subcommand, and renaming them would quietly invalidate files already written. The grammar's `observed` is also untouched, being a word users type. (2) **The script column takes a stable background**, not glass, on Fable's argument that body text over a rotating scene has unpredictable contrast; glass stays on the command capsule, which is a control. This reverses the glass Marc asked for on 2026-11-24 and he ruled for it himself. (3) **The sequence row mirrors the figure's colours by default**, so it doubles as a legend for the picture above it; chemistry stays one menu item away. |
| 2026-11-24 | **⌥⌘F finds a residue, a name or a motif.** Fable step 4: "searches by number (`170`), name (`E170`) or motif (`DFG`, `GxGxxG`); matches are outlined and Return selects them". The three shapes are told apart by what they look like, because a structural biologist types whichever is shortest. **A SEARCH IS A QUESTION AND A SELECTION IS AN ANSWER**: typing outlines and writes nothing, Return submits the result's own `select` through the same path a typed line takes. **Several matches outline but select nothing** — two occurrences of DFG are two different answers to "where is the DFG", and picking one silently is the confident wrong answer R2 forbids. A query is not a regular expression: only `x` is special, everything else is escaped, so `[` is a bracket and not a broken search. Verified live on 1ATP: `GxGxxG` finds residues 50 to 55 (PKA's glycine-rich loop) and `DFG` finds 184 to 186. |
| 2026-11-24 | **Focus mode, the chrome toggles and the command capsule.** Fable steps 5 and 6. ⌥⌘I hides the script column, ⌥⌘B the sequence panel, ⇧⌘F both plus the toolbar and the context bar — the figure and nothing else. **All three are CHROME by rule 3**: the exported figure is identical either way, so none writes a sentence and none is restored from one, and a test reads the three handlers to confirm it. Focus mode OVERRIDES the other two rather than overwriting them, so leaving it puts the window back as the reader had it. In Focus mode what remains is exactly the overlay budget §... asks for: legend bottom-left, capsule bottom-centre, scale bar bottom-right, nothing in the top half. The command bar is now that capsule — bottom-centre, 480 to 720 pt, glass, which is the one surface Fable asks glass for. **Fable also recommends the script column lose its glass** for a stable background under body text; Marc asked for glass there, so it keeps it and this is his to rule on. |
| 2026-11-24 | **The tool rail is a toolbar, not a column.** §2 put it "left, 47px", so the window spent a full column on seven icons and a full row above on two words, and the figure began 60 pt from the left edge. Fable's third finding: the tools and the workspace tabs answer the same question — *which mode am I in* — so they share one row and the viewport reaches the window. **The §2 sentence the rail exists for is unchanged**: the tools still carry the constant actions, still write the line they mean through the command layer, and ⌘K is still never the only route. Only the geometry moved, so `Shell.toolRailWidth` is gone rather than restated at a new number — a fixed width is what a column needs and a row does not. |
| 2026-11-20 | **The tool rail acts, and a tool click writes the line it means.** §2 manages discoverability with one sentence — *"the rail carries the constant actions and the workspace tabs advertise the rest, so **⌘K is never the only route** to a feature"* — and the rail drew seven icons with tooltips and no actions, so ⌘K was the only route and the risk that sentence manages was unmanaged. Someone opening the app and clicking `cartoon` got silence, which is the first thing a tester does. `Shell.Tool.statement(subject:)` returns the statement a tool means and the app runs it through the same command layer a typed line goes through, because §1 allows no state change without a script line: **the click is a way of typing, not a way around typing**, and the line it writes is the line the user could have written. The subject comes from `LoadDefaults.polymerSubject`, so the rail cannot say `the protein` at a DNA duplex the way the load defaults once did. `select`, `lasso` and `measure` are modes and write no line, the same exemption the camera has; `lasso` and `measure` have no gesture behind them yet and say so when clicked rather than looking armed. |
| 2026-11-20 | **The scale bar reads the camera.** §2 places a scale bar bottom right, and it was six grid units wide labelled a hard-coded `10 Å` at every zoom — its own comment admitting *"fixed until the camera reports its scale"*. That is not a limitation; it is a measurement that is wrong at every zoom but one, in the single piece of chrome whose entire job is to state a distance, and a reader measures off it and believes the answer. **A wrong scale bar is worse than no scale bar.** The length now comes from the orthographic half-height — `distance · tan(fov/2)`, the same expression the projection matrix uses, so the ratio is exact rather than calibrated — and the label steps 1-2-5 because those are the numbers a reader can halve and quarter by eye. The bar moved from the shell into the canvas, which is the only view that holds a camera; a scale bar without one is the constant it used to be. An unframed camera draws no bar rather than one labelled `0 Å`. Exactness is available because the app's camera is orthographic: under perspective a bar is true at one depth only, and a bar true at one depth is one a reader will misuse at every other. |
| 2026-11-20 | **A selection reaches the glass inspector, and the chip that stood in for it is gone.** §2: *"Transient glass inspector, top right: appears on selection, follows what was picked, names the residues. Dismisses when the selection clears."* `InspectorState.selectionChanged` was modelled, tested five ways, and drawn when visible — and called from nothing, so it never became visible. The bottom-left chip was added while that was true; once the inspector works, two corners say the same thing, which is the furniture §2 refuses. The spec names one selection surface, so there is one. The inspector now carries the residue under the grammar's own numbering plus the atom count, because that is the number a user is about to put in a `measure` or a `colour`. |
| 2026-11-20 | **The empty canvas names the structures the app ships.** It said "Drop a structure here · or press ⌘O · .cif · .mmcif · .pdb", and the app bundles every committed fixture, reachable by typing `load 1ubq` — which nothing anywhere said. So the first screen was a dead end for a new user with no PDB file to hand, which is exactly the person most likely to be looking at it. The count and the example name are read from the bundle rather than written into the string, because a hard-coded number drifts the moment a fixture is added or dropped, and a build carrying none says nothing rather than offering something that is not there. |
| 2026-11-20 | **⌘E exports the figure's ground, and so does the viewport.** The export rendered with `theme.viewportGround` — grey 8% in dark mode, grey 97% in light — so a figure exported from the app carried the app's chrome colour, near-black in dark mode, while the same scene through `gawp-cli` comes out white. `FigureAppearance` exists for exactly this and its own documentation calls the chrome *"not part of the figure, never exported"*; §7 states the promise, *"what you compose is what exports"*, and `isWYSIWYG` is that promise as a checkable property — true of the model and false of the app. The viewport now shows the same ground once there is a figure in it; the chrome colour is what sits behind an empty canvas, which is the only time there is no figure to be true to. |
| 2026-11-20 | **The app's export carries its legend and its provenance.** ⌘E wrote the frame and nothing else: no legend, so a property-coloured figure left the app with no scale — §4 rule ② broken in the file rather than on screen, where it is harder to notice — and no provenance, so §7's *"a reviewer can regenerate Figure 3 from the figure itself"* held for `gawp-cli` output and not for the app's. The `Frame` overload of `writePNG` takes no `provenance:` argument at all, which is how the omission stayed invisible: there was no parameter to leave out. Both now come from the places the CLI takes them, so the two exports make the same claims about the same scene. A figure with no statements carries no provenance block rather than one asserting it came from nothing. |
