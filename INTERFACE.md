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
| 1 | Keyboard map | full shortcut table; ⌘1–4 for workspaces is fixed, the rest is not. **2026-12-20 — the table is now CHECKED against what AppKit built, which is the part that was wrong twice.** `scripts/menu-check.sh` runs `--dumpmenus` and holds two claims against the bar the user actually clicks: no shortcut is bound twice (38 distinct across 38 items), and every shortcut `MenuCatalogue` declares is carried by every item of that name. Wired into `ci.sh` as its own stage; nothing ran `--dumpmenus` before. **The first version of the second claim could not catch the defect it was written for**: it asked only whether the key existed anywhere in the bar, and the ⌘A control passed, because AppKit's own Edit > Select All already holds ⌘A. Matching the title was not enough either — the catalogue's item is titled "Select All" too. It now requires every item of that name to carry the declared key, since a dropped item stays in the bar keyless and that keyless twin is the evidence. Measured today: 17 shortcuts declared, 16 built as menu items, and the one absence is correct — ⌘K is a zero-opacity button in a `.background` that focuses the command bar, and a view shortcut is rightly not in `NSApp.mainMenu`. |
| 2 | Multi-window / multi-display | one shell per structure set, or tabs within one window **2026-12-20 — ANSWERED by Marc, and the question was the wrong one.** He chose neither: *"Second structure should be loaded on the same canvas, an attempt should be made to automatically superpose it on the current structure by default."* So there is no second window and no second tab. **Half of it already works** — `load 1ubq` then `load 1crn` puts both on one canvas and renders both (660 and 327 atoms, each coloured and traced), verified by run. **The superposing half does not**, and not because it is unwired: GAWP's `align` computes a frozen CORRESPONDENCE for cross-structure comparison per §9.1 and never transforms the displayed coordinates, so there is nothing to switch on by default. Marc marked the item **not for v1**, and the auto-superpose behaviour is recorded here as the intended design rather than built. Chasing it found a real defect and fixed it: `superpose X on Y` parsed and did nothing at all — see `BENCHMARKS.md` 2026-12-20. |
| 3 | Vision Pro | shared density map via SharePlay — deferred past v1 |
| 4 | iPad sidecar | Pencil lasso selection directly on the structure |
| 5 | Live collaboration | Figma-style shared cursors for pointing at residues in a meeting |
| 6 | Figure compositor | multi-panel layout, insets, leader-line labels, journal presets — large, high-value, needs its own study |
| 7 | Haptics | Magic Trackpad feedback on steric clashes during rebuilding |
| 9 | ~~Hovering a margin line does not light the atoms it affects~~ **— done 2026-11-24, by a route around the blocker.** `CanvasWorkspace` still cannot take a property or a modifier (its eighteen-modifier chain is one expression; thirteen blocks were lifted out and it still failed), so the hover does not go through it at all: `Engine` owns `previewing`, `previewHover(_:)` and a `nonisolated(unsafe) static weak var current`, and the margin calls it directly. That static is global mutable state and is stated as such beside it — bounded by GAWP being single-window (open item 2), and the day a second window exists it must become the parameter it should have been. The chain split remains undone and is the real fix. |
| 11 | ~~`--storeshot` renders the margin empty~~ **— found and fixed 2026-11-24.** `.glassEffect` loses EVERYTHING inside it when `ImageRenderer` rasterises a store shot, not just the material. The margin carried `.glassEffect(snapshot ? .clear : .regular, …)`, which looked careful and was not: `.clear` is not enough, the modifier must not be applied at all. Ruled out in order — a hardcoded three-line script vanished the same way (not the data), `Text` rendered elsewhere in the same image (not `Text`), a plain `VStack` changed nothing (not `LazyVStack`), and a red fill outside the chain filled the column (the view was in the tree). Guarded, because nothing fails when it regresses: the screenshots just quietly lose the feature. The second half is fixed too — a store shot's margin now shows `storeShotScript`, the script its own figure was built from, instead of whatever `--script` the invocation carried. |
| 10 | **A long script is readable** — DECIDED and BUILT 2026-11-25 | Marc was shown the four options with the margin rendered under each, and chose **E (a derived state header) with D (a subject filter)**. The header answers the question the history cannot — *what is colouring chain B right now?* — from `SceneState`'s own dictionaries, **derived on every draw and never stored**, because a stored summary is a second copy of the truth and disagrees the first time something changes without going through it. It hides nothing: the full history is directly underneath. **D WAS THE RISKY ONE AND WAS CHOSEN KNOWINGLY** — a filtered history reads exactly like a complete one, which is how somebody concludes a figure was built differently from how it was. Two things stop that: the filtered lines keep their OWN numbers, so three lines numbered 47, 112 and 260 cannot be mistaken for a three-statement script, and a note in the warning colour states `showing 3 of 301 — filtered to chain B`. Neither is optional. C (folding) was rejected as the text editor the concept warned about. |
| 12 | **A saved script put `load` last** — FIXED 2026-11-25 | The app's saved script read `show the protein as cartoon` / `colour the protein by chain` / `load "…1atp.cif"`: the load behind the two lines that depend on it. `loadStructure` adopts the structure, which applies the load defaults, which append `show` and `colour`; the load line itself was appended at the end of `run()`. It is appended where the load is DISPATCHED now, before `loadStructure` is called. **This is not a replay fix.** The CLI exports a byte-identical image from either ordering — measured, both 335,700 bytes — and the app's `--script` path could not be made to demonstrate a difference either way. What it fixes is the script telling the truth about what happened and when, which is what §1 makes it for, and what a reader opening the file expects. An earlier attempt put the append just before `CommandLayer.run` and changed nothing, because the load has already happened by then. |
| 8 | **Measurements are drawn** — FIXED 2026-11-25, with one part still open | `measure the distance between residue 10 of chain A and residue 30 of chain A` draws a dashed line between the two points with `8.31 Å` typeset at its midpoint, and a hydrogen-bond measurement draws one line per bond. **THE COMMONEST MEASUREMENT CARRIED NO ATOM PAIR**: `distance` works between CENTROIDS whenever either side is more than one atom, which is what "the distance between the ligand and the site" has to mean — so `MeasureResult.pairs` was empty and the first version of the overlay, which took pairs, drew nothing for it. Measured in the app (`measurements: 1, pairs: 0`) rather than reasoned about. The two centroids were computed and thrown away; `MeasureResult` carries them now. **STILL OPEN: the lines are not depth-tested.** They are placed the way the residue labels are placed, projected to the viewport and drawn over it, so a line whose midpoint is behind the molecule is still visible. PyMOL draws its distance lines in the scene. Matching the labels' existing behaviour was chosen over inventing a second rule; a depth-tested primitive is a renderer change. **2026-12-20 — WHICH NUMBER IS MISSING, measured.** A filter was written and deleted rather than left unused: it cannot work from outside the renderer. `ImpostorRenderer.Frame` carries `depth` as normalised device depth and NOT the projection that produced it, so no caller can place an external point in that space. On 1ATP with a surface (orthographic, near 37.51, far 242.06, distance 105.69) the frame's drawn depths span 0.513–0.733, which under the CAMERA's planes would put the molecule 142–187 Å from the eye — behind a camera focused at 105.69 and impossible for a structure whose far side sits near 140 Å. The placed lines read 0.379, i.e. 115 Å, correctly near the centre. Different frustums, so the buried ligand's hydrogen bonds read as NEARER than the surface burying them. `Frame.ids` is no way round it either: the surface path writes 0 there. Either `Frame` gains its projection or the lines become scene geometry — both renderer work, which is what this item always said. **What WAS fixed, because the diagnosis found it:** the overlay's own sort ran on `clip.w`, which an orthographic projection leaves at exactly 1, and `ExecuteScript` renders every figure with `Camera(isOrthographic: true)` — so the measurement lines composited in arbitrary order on every figure GAWP has exported. Now sorted on NDC depth; 256 pixels move on 1ATP's 22 hydrogen bonds where two renders of one binary move 1. `LabelDepthOrderTests`. |

---

## 10. Decision log

| Date | Decision |
|------|----------|
| 2026-12-22 | **CLOSING THE WINDOW LEFT GAWP RUNNING WITH NOTHING TO ACT ON, AND APP REVIEW IS WHAT FOUND IT.** Build 1.79, rejected 21 December under Guideline 4 (Design), submission `caa9346a-d410-4b44-9996-9f2d7d772e90`, reviewed on a 15-inch M3 MacBook Air: *"when the user closes the main application window there is no menu item to re-open it."* True, and the cause is two lines of this repository. `CommandGroup(replacing: .newItem)` took SwiftUI's **New Window** out of the File menu — correctly, for the reason written beside it in 2026-11, that GAWP has no empty document to make and leaving "New" in a menu that cannot do it is its own small lie — and nobody asked what then reopens a window that is gone. `AppDelegate` implements neither `applicationShouldTerminateAfterLastWindowClosed` (default `false`, so the app stays alive) nor `applicationShouldHandleReopen`. The red button therefore left every menu in the bar, acting on a canvas that was not there. **Window › GAWP Window** reopens it, raising an existing window rather than opening a second, because the script, the structure and the canvas are one session — `openWindow(id:)` on a `WindowGroup` makes a new one each call and a second GAWP window is not what the item promises. The Dock icon reopens it too. **No shortcut, deliberately:** ⌘N means New, which is the thing this is not, and every other candidate is already in README.md's table. **AND THREE MENU CHECKS COULD NOT HAVE CAUGHT IT.** `menu-check.sh` has walked `NSApp.mainMenu` since the ⌘0 defect, and all three of its claims are built from a regex that only matches a line carrying a key — an item with no shortcut is read as a bare title and never enters `inbar`. The one item App Review missed was the one shape the file had no claim about. Claim 4 asserts presence by menu and title, the claim the reviewer actually made, and returns rc=1 on a dump with that line deleted. Second time in two days that a check proved blind to its own case, and both were built from the mechanism of the last defect rather than from the question a user would ask. |
| 2026-12-17 | **THE EXPORT PANEL CARRIES FOUR CONTROLS, WHICH §7.3 TELL 4 BANNED BY NAME.** Marc: *"On the export figure popup, let's build out the options: pulldown for resolutions, pulldown for common layouts, radio buttons to show legend, and scale bar (off by default)."* `AppSurfaceTests` asserted `!src.contains("accessoryView")` under a comment predicting this request almost word for word — *"a 'while you're here, set the DPI and the preset and the background' panel is precisely the modal parameter dialog §7.1 refuses"*. **The tell is "a modal dialog for EVERY parameter", and this is not that.** What §7.3 objects to is a parameter getting a window of its own: a route into the scene that opens a dialog to ask a question, which is the same objection that leaves `mutate` without a menu item (2026-11-27, below). These four are the parameters of the one operation that already raises a panel, on that panel, where the user is already standing. No new dialog exists and no parameter gained a route. The guard is narrowed rather than dropped: **one** accessory view, on the export panel only, deciding nothing — every rule is `FigureOptions`' in `GAWPStyle`, which a test bundle can import, and the view is checked for not doing its own millimetre arithmetic — and the layout and resolution choices are submitted as `export as a <preset> at <N> dpi`, so §1 still holds: the figure changed and there is a line behind it. **TWO OF THE FOUR WERE BUILT AND UNREACHABLE.** `JournalPreset.pixelWidth(dpi:)` has taken a resolution since Phase 4 and the app called it as `pixelWidth()`, so every figure ⌘E ever wrote came out at the preset's minimum whatever the script said; `export at 600 dpi` has parsed since the `at-resolution` clause was written and is read by `gawp-cli` alone. **THE OTHER TWO ARE A CHANGE OF DEFAULT:** the scale bar was drawn on every figure with a camera — `if pointsPerAngstrom > 0`, which is all of them — and is now off unless asked for. **AND THE FURNITURE HAS NO SENTENCE YET**, because `Vocab.decorations` has no word for a legend or a scale bar; the two radios are properties of that export and are recorded as a gap rather than hidden, with a test in `FigureOptionsTests` that goes red the day a word is added. Closing it needs `with a legend` to accept an article, which no decoration currently does. |
| 2026-12-07 | **AND THE WHEEL WRITES WHEN THE SCROLL STOPS. The ruling of 2026-12-02 above was about the SCRIPT, and only the drag had ever been given it.** Marc, on the 1.63 build: *"structure moves and shakes when moving the screen"*. `--dragtest` reported both figures clean, so it was the other route to the camera: `zoomBy` called `onCameraSentence` on every event, and a trackpad sends a continuous stream of precise deltas, several per displayed frame. **Nothing could have caught it.** The only check that had ever touched the wheel, `theWheelZooms`, posts four notches 80 ms apart and asserts that the distance changed — four events in a third of a second cost nothing, and four events cannot fail to move a camera. New `--zoomtest <s>` posts the real stream. On 1UBQ, the smallest structure there is, at 1440×900: **8.6 frames a second, a 116.7 ms frame interval, 43 rewrites of the sentence in five seconds**; after, 59.9 fps, 16.7 ms, 0 while moving and 1 at the end. The fix is the drag's own machinery — `beginInteraction()` while the gesture is live, the sentence deferred by `dragPause` and written once when the scroll rests, `settle()` after the write, in that order because the revision observer re-applies the script's camera and a settle before the write would hand it the previous line. Not memoised on the line as `writeDragSentence` is: `pan` and `turn` write to the same trailing camera, so zooming out, rotating and zooming back would find the remembered line equal and leave the script with the rotation and no zoom. **The gate's bar is NOT a frame rate, and that is not a softer bar.** A drag leaves the figure the same size on the glass and a zoom does not — 1ATP from 139.8 Å to 112.6 Å took the GPU from 11.7 to 23.0 ms a frame — so a rate here would fail on physics and pass a wasted 100 ms on any figure cheap enough to hide it. The bar is the part of the median frame the GPU did not spend: 4.1 ms on 1UBQ, −5.2 on 1ATP, −17.3 on a surface, against **104.8 ms with the defect put back**, which is how it was checked before being trusted. |
| 2026-12-07 | **THE CANVAS `help` LINK IS DRAWN IN THE HELP PAGE'S OWN OVERLAY, as its `else`.** Marc: *"move the 'help' link so it is in the same position as the 'close' link is on the help panel"*. Two wrong positions on the way, both found by photographing the real window and neither visible to any test. (1) In the splash's overlay the link **did not appear at all**: that container is full bleed to the WINDOW — the margin is a `safeAreaInset` and the Metal view under it ignores the safe area — so a link moved from the leading edge to the trailing one drew behind the script column, every frame, unseeable and unclickable. `SplashDoors` carries the same note about its three doors being equal thirds of the window. (2) Padded clear of the margin it appeared in the right column and **30 pt above** `close`, because that container also begins under the hidden title bar and the help page's does not. Both gaps close with a constant and both constants would be wrong at the next window chrome or type scale, so neither was used: one container is one fact instead of two numbers, the `else` is also what keeps `help` off the screen while the page is open, and the invisible display-size `GAWP` sets the baseline the way `HelpPage.topStrip` does rather than a number doing it. Measured on 1UBQ at 2880×1800: `close` ends at x 2192 and `help` at x 2195, on the same baseline. |
| 2026-12-02 | **A CHECK THAT READ ONE MOMENT OF A LAYOUT FAILED ONCE IN TWENTY.** `theTwoEntryBoxesAreDistinct` reported *"different heights, 28 and 30"* inside `ci.sh` and passed three times in a row on the same binary run alone — the signature `pointingNamesWhatIsUnderIt` already carries in its own comment: a threshold, not a defect. Two points is one frame of SwiftUI settling a well's height, and the gate runs that stage straight after a release build with the machine busy. It read two statics the instant it was called, while every other live-geometry check in that suite settles first. It now polls until the two heights AGREE, for up to 1.5 s, and asserts on the reading taken afterwards — so it cannot pass by having waited. Verified by forcing a real mismatch: *"different heights, 36 and 28, still unequal after 1.5 s of settling"*. A gate that fails intermittently catches nothing, because the first thing anybody does with one is re-run it. See `BENCHMARKS.md`, 2026-12-02, for where the gate's ten minutes actually go. |
| 2026-12-02 | **THE ENTRY'S HEADER IS READ, and the provenance line states the resolution it has always been about.** First piece of the six-tab margin panel Marc specified on 2026-12-02; his three decisions on it are recorded in the wizard, and this one depends on none of them. `Structure` carried the id, the title, the method and the cell and walked past **the depositors, the deposition date, the resolution, the keywords and the primary citation** — all of it in a file already in memory, in categories `MMCIFReader` stepped over. `PDBHeader` reads them for mmCIF and BinaryCIF alike (one `CIFDataBlock`, one reader), with **every field optional and nil meaning the file did not say**: R2, because a header that invented a resolution for an NMR ensemble or a deposition date for a prediction would be the plausible wrong answer in the one panel a reader goes to for provenance. The citation is the one with `id` of `primary` rather than row 0, which is right most of the time and wrong exactly on an entry that lists its software references first. Dates stay the file's own text. **Wiring it found a second thing:** `ContextBar.provenance` is the app's one statement of where a molecule came from and did not carry the resolution, because nothing in GAWP read `_refine.ls_d_res_high` — `X-ray · 2 chains · 370 residues` was the line for a 2.2 Å structure and a 3.8 Å one alike. It now reads `X-ray · 2.20 Å · 2 chains · …`, and says nothing at all where the file states nothing. |
| 2026-12-02 | **THE MARGIN REACHES THE TOP OF THE CANVAS, ITS SCRIM TAKES THE PANEL'S CORNER, THE TWO BOTTOM PANELS SIT 12 PT APART, AND THE GPU ROW STOPS VANISHING.** Four of Marc's eleven, all layout, all with visible consequences. (1) The window is `.hiddenTitleBar` and the CANVAS takes `.ignoresSafeArea(edges: .all)`; the column did not, so it began at the bottom of the title bar's safe area — 84 drawable pixels down against the 8 pt it keeps at the bottom, with its own `.padding(.top, Chrome.tight)` added to an inset nobody asked for. (2) `MarginSurface` painted its scrim with `.background(_:)` and no shape, so a square rectangle sat under a glass pane with four round corners and showed as a dark tab at each one; `GlassSurface` beside it has passed `in: .rect(cornerRadius:)` since it was written, which is why the bottom strip never showed it. (3) 8 pt between the sequence panel and the command bar reads as one sheet of glass with a seam. **The first fix, 12 pt, changed nothing on screen, and finding that out is the point of this row:** Liquid Glass BLENDS nearby glass shapes, so the system filled the space with the thing the space was meant to break up. Measured in screenshots of the real window, luma through the gap at three columns: 8, 12 and 16 pt all merge; 24 pt leaves 14 drawable pixels of canvas; 32 leaves 30. The gap is 24 pt — `Chrome.panel + Chrome.tight`, the smallest that separates them — and the layout had been right at 12 all along, which is why nothing but a picture could have told me. (4) The GPU meter DISAPPEARED when no frame had been timed, which is the other plausible wrong answer — an empty bar and no bar are the same picture — and made the column jump; `panelHead` states this project's rule against exactly that. It now reads "not timed yet" and keeps its place. Found in a screenshot of the real window, which is the only thing that finds any of these. |
| 2026-12-02 | **THE ONE LINE NAMES THE RESIDUE, not only the phrase that selects it.** Marc: *"residue name in bottom panel should report the residue name for example, 'Residue GLU 170 of chain E 9 atoms' for 1atp"*. The line showed `residue 170 of chain E`, which is what the GRAMMAR selects by and is silent about which residue it is — the fact a structural biologist reads first. `ResiduePhrase.reading` writes the reader's form and `OverlayLine.Selected.resolved` carries it, nil for anything that is not exactly one residue, so the script's own phrase is still what a multi-residue or named selection shows. Deliberately NOT a second spelling of `ResiduePhrase.of`: `GLU` is not in §5's noun for a residue, a sentence carrying it would not round-trip, and the two are kept apart so that cannot be got wrong by accident. The producer already computed the name and the view was throwing it away. |
| 2026-12-02 | **A CLICK ON A RESIDUE FRAMES IT, wherever the click lands.** Marc: *"clicking on a residue should zoom and center on that residue, same for when i click on the sequence in the ruler, use 'look at' specs"*, and *"clicking on an annotation in the annotation panel should zoom and center on that motif or site"*. Through `ResidueOpening.lookStatement`, beside `selectStatement`, so the canvas, the ruler and the panel chips write the same sentence for the same residues — `look at residues 45 and 46 of chain A`, §4's own framing verb, which lands in the script, the margin and the export exactly as typing it would. §1 allows no state change without a line, so a click that moved the camera silently would make the script a thing that no longer reproduces the figure. **Closing the last residue does not unframe**: `look at nothing` is not a sentence, and jumping back to the whole molecule because a reader deselected something would undo the framing they had just arrived at. `Camera.lookAtMinimumExtent` (8 Å) is what stops one residue filling the viewport at arm's length. **The consequence to watch:** a script with a `look at` line in it no longer reframes on the next `show`, so the view stays where the click put it until another camera sentence — which is correct, and is also what a user typing the same line would get. |
| 2026-12-02 | **A DRAG WRITES ITS SENTENCE WHEN THE HAND STOPS. This REVERSES half of the ruling of 2026-11-25.** That ruling had two parts: a drag leaves ONE turn-the-view sentence saying the net rotation from the baseline (chosen over a sentence per increment and over an unrecorded camera), and the sentence is "replaced as the drag continues". The first part stands. The second is reversed by Marc on 2026-12-02, relayed by the coordinating session: the sentence is written when the pointer rests for a quarter of a second with the button down, and when the button comes up. **Why.** Each rewrite is a new `SceneState.revision` and SwiftUI re-evaluates the shell for it. On 1ATP a three-second sample of the main thread during a drag had 865 of 1230 samples inside that graph update, and the drag ran at 51 to 52 frames a second with a 33.4 ms p95 while the tracer took 9.7 ms of a 16.7 ms frame; with the write held back the same drag was 59.9 frames a second. The argument Marc accepted: a number changing sixty times a second cannot be read, so the script need only be right whenever it could be read, and that is when the hand stops. **Measured after**, `--dragtest 6`: 1ATP 59.5 to 60.0 fps over eight runs, p95 18.1 to 18.3 ms where it was read; 1UBQ 59.8 to 60.1 fps over seven; no sentence written while the pointer moved, one on release, one at a 0.45 s rest; the view within 0.05° of where the hand left it once the sentence is applied. **What it costs, named.** While the pointer is actually MOVING the script's `turn` line is the one from before the drag. (1) A statement arriving then (a model's answer, a computed result) rebuilt the camera from that script and threw the figure back to where the drag began: 41.8° in the test. Fixed: while a gesture is in progress the revision observer takes the baseline from the script and leaves the eye with the hand. (2) ⌘S, the autosave and the crash copy made in that window save the old angle, and ⌘E made in that window writes a picture from the live camera with the old angle in its provenance. Not fixed: each needs a key pressed or a timer firing while the other hand is still moving the mouse, and a quarter of a second of rest closes it. (3) The margin shows the old angle until the hand stops, which is the ruling. Nothing else reads the camera out of the script mid-gesture: `figureLines` strips the trailing camera lines, `openResiduePhrases`, the chips and the selection read no camera line, and undo rebuilds without applying the camera while the tier is interactive. A pan and a pinch have written on release since 2026-11-26, so (1) was already true of them and is mended for them by the same lines. **Also found here:** `Camera.axisPhrase` named an axis `about x` for anything within 0.81° of x, after `rotation(from:to:)` had declined to; a 170° turn about an axis half a degree out replayed 1.0° away. It names an axis now only when the three-decimal form would print the same. **The gate holds it:** `--dragtest` runs on 1UBQ and 1ATP and fails on a sentence written while the pointer moves, on other than one per gesture, on no sentence at a rest, on a view that changes at a rest or when a statement arrives, on more than 0.2° of movement at release, on under 95% of the display's rate and on a p95 over one and a half display intervals. Each fails with its defect put back. |
| 2026-12-01 | **THE CENTRE MOVED EVERY TIME THE FIGURE WAS TURNED, because the shift that centres it was worked out from the drawable.** Marc, on 1.55: *"center point still changing on rotation, and structure moving"*. Third report; the two fixes below it in this log were each checked AT REST. `ChromeInsets.apply(to:)` took the viewport's width in points to be the drawable's width over the backing scale, and §2 renders a drag at 0.7×: for as long as the mouse was down on a figure that does not fit a frame at full size (1ATP on an M2 Ultra, always; 1UBQ, at 0.92 of the budget, only when the machine is busy, and the gate read its centre at rest in any case), the width came out 30% short and `Camera.viewportShift` 43% too large. Measured with the defect restored, at 1440×900 with the margin and the strip open: the pivot and the picture both moved 81 pt (67 left, 45 up) when the resolution dropped with the camera still, and back on release. The camera's target never moved, so every check of the camera agreed. Fixed by `MetalLayerHost.pointSize`, which a drag does not change; measured after, 0.00 pt for the pivot and under 0.1 pt for the picture on both fixtures. **The check that would have caught it:** `--dragtest` now ends by holding the button down, turning the figure in twelve steps, forcing the drop to 0.7× half-way with the camera still, and reading where the pivot lands and where the centroid of the traced frame's own figure pixels is (`liveTracedCentroid`, the tracer's first-hit guide, because the id buffer is not written while a drag traces). It fails on a pivot that moves more than 1 pt, a picture that jumps more than 2 pt at the drop, or a centroid further than 5% of the viewport from the middle of the visible canvas at any step. **Not changed:** the pivot is the centre of the visible atoms' bounding box, and the centroid of an asymmetric figure's pixels circles it: 16 to 33 pt of wander through the turn on 1UBQ, 38 pt on 1ATP, at most 55 pt from the middle. That is the molecule's shape and not a moving centre, and is recorded so that nobody reads the next report as this defect again. |
| 2026-12-01 | **THE INTERACTION SUITE RUNS ON TWO STRUCTURES, and its two failures on 1ATP were the suite's own.** 1.53 shipped at 17/17 on 1UBQ and measured 15/17 on 1ATP, and both failures read as a selection regression. Neither was. (1) `a selection reaches the renderer` typed `select residues 22 to 26 of chain A`; 1ATP's chains are E and I, so the statement selected nothing, correctly, and the check reported the renderer had dropped a selection. It now selects five residues the app names from the structure on screen. (2) `a click opens a residue` aimed at the first pixel with an atom under it, and on 1ATP that pixel is under the DFG motif's site marker, a button that selects its site: the click wrote `select residues 184 to 186 of chain E` and no `show … as sticks`. The id buffer says what is drawn at a pixel, not what is clicked there, and a hit test cannot tell either, because the markers are SwiftUI views inside the hosting view that holds the Metal view. `ViewportSiteOverlay` now publishes where it puts them and the harness aims clear. The same check then brought the figure back `as spheres`, where an opened residue's sticks have no pixel of their own among its neighbours' spheres, so the second click fell back to the old pixel, opened a different residue and was read as the first still open; it brings the figure back as a cartoon and asks about the line the first click wrote. A failure names what was clicked, what was written and where the markers were. `ci.sh` runs the stage over 1ubq and 1atp and every line says which. 17/17 on both. **What this does not show:** that nothing regressed in selection between 1.52 and 1.53. The 1.52 binary was not run on 1ATP; the claim is that these two checks could not have passed on 1ATP in any build. |
| 2026-12-01 | **THE SELECTION OUTLINE AND THE COLOUR-VISION CHECK ARE ON TRACED FRAMES, and a selection survives a scene rebuild.** Both passes ran at the end of the raster `draw` and nowhere else, so a traced frame had no pink outline (Marc: *"the pink selection halo is missing"*) and the colour-vision toggle changed nothing. `ImpostorRenderer.finishTraced` applies both to a traced frame. The outline reads ids only the rasteriser writes, refreshed on the first still frame of a view, so it is left off while the camera moves and returns when it stops. Second defect, same symptom: `applySelection` was called only from the script's `onChange`, and the three places that rebuild the scene replace the geometry the selection's bits live in, so a figure that ARRIVED with a `select` line had no outline in either tier. Measured by photographing the same figure with and without the selection and counting pixels that differ in the viewport: traced, selection made after launch, 0 before and 1309 after with mean colour (234, 86, 158); raster 1484 at (236, 101, 163); traced with the `select` line in the launch script, 0 before the second fix and 1309 after. **Not done:** the rasteriser also lifts and rims a selected cartoon residue in the ribbon shader, and the tracer does not, so a traced selection is the outline alone. `--say <statement>` is a new launch flag that submits one statement three seconds after launch; it is what made the outline photographable. |
| 2026-12-01 | **THE FIGURE WAS NOT CENTRED ON THE VISIBLE CANVAS AFTER ALL, and the gate's check passed with the defect present.** `ChromeInsets.apply()` (the 2026-11-26 centring) reads `Engine.current`, which the engine's first `apply` sets. The insets' observers and the viewport's `onAppear` all fire during the first layout, before that, find no engine and return, and nothing calls again unless the window is resized. So `Camera.viewportShift` stayed at zero and the figure sat in the middle of the window. The interaction check allowed 8% of the viewport, 115 pt at 1440, and the unshifted 1UBQ measured 111: a pass. It failed only when the trackball change (same date) turned the molecule a different way and the same unshifted figure measured 126. The shift is now applied from the draw closure every frame, and the tolerance is 5%: the shifted figure measures 30 pt, the unshifted one 111 and 126. Not bisected: which commit stopped the shift arriving is not known, only that it read (0, 0) in the harness at launch, before any drag had happened, and that with the drag change reverted the figure measured the same 111 pt off. |
| 2026-12-01 | **THE INTERACTION PANEL WAS RECOMPUTED ON EVERY DRAW OF THE SHELL, and that was the heavy figure's 30 fps.** `marginInteractions` called `Interactions.profile` from inside `body`, under a comment saying it was cheap because "the grids are built over the ligand's own atoms". The profile also infers bonds and walks rings over the environment, which is the whole protein and its water, and the shell's body is re-evaluated while a drag rewrites its sentence. Sampled during a held drag of 1ATP: 580 of the main thread's 2020 samples were in that getter, while the GPU had each frame ready in ten milliseconds. `BENCHMARKS.md` had recorded the symptom on 2026-11-30 as "the limit there is not the traced sample alone. Not investigated further." The profile depends on the atoms alone, so it is kept against `structureRevision`. `--dragtest 6`, 1ATP as a cartoon with shadows: 30.5 fps and a 33.3 ms median interval before, 55.5 fps and 16.7 ms after. **Not fixed:** the p95 interval is still 33 ms on 1ATP, about one frame in ten late; what is left on the main thread is SwiftUI re-evaluating the shell for each new drag sentence and `figureLines` re-parsing the script to learn only the camera spoke. Writing the sentence ten times a second instead was tried and made 1UBQ WORSE (59.1 fps to 54.8, p95 16.9 ms to 32.5, three runs alike) while leaving 1ATP where it was, so it was reverted; the reason is not understood. |
| 2026-12-01 | **THE 2026-11-30 ROW BELOW IS SUPERSEDED IN PART: the viewport traces a surface now.** That row made the viewport refuse a surface because it had been tracing the atoms underneath, which was right, and it gave as the reason that a surface is raymarched, which had not been true of the app since 1a29705. The rule is `TracedFigure.untraceable(_:state:)` and it asks whether the surface's triangles are in the buffer the tracer takes (`RENDERER.md`, same date). The viewport still says so when it rasters: a transparent surface, or one with no mesh. |
| 2026-12-01 | **A DRAG FOLLOWS THE HAND IN EVERY ORIENTATION: a virtual trackball, not a turntable.** Marc, on 1.52: *"in some orientations, it drags the correct way and in other directions it rotates the opposite way."* `Camera.orbit` yawed about WORLD +Y and pitched about the camera's own right. That is right only while world +Y is the screen's vertical, and it is not: `Camera.orient` puts the molecule's principal axes on the screen at load, and nothing stops a pitch going over the top. With the camera's up tipped past horizontal a drag to the right carried the front face LEFT; looking along world Y it rolled the picture and carried the face nowhere. `OrbitDirectionTests` asserted the convention from the identity orientation alone, the one place the two agree, so it was green throughout. Both axes are the camera's own now (a post-multiplication), which is what PyMOL and ChimeraX do. **`turn the view 90 degrees about y` is unchanged and still means world +Y**, because a statement must mean the same thing whatever the camera was doing; the drag's sentence is reduced from the two orientations by `Camera.rotation(from:to:)` and never depended on `orbit`'s axes, so the live view and the sentence applied at release still agree (`CameraSentenceTests`, unchanged and passing). `spin about y` goes through `orbit` and so now turns about the SCREEN's vertical, which is what `Spin.swift` has always said it means. The new test drives four drags from six orientations and fails on three of them with the old axes. |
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
| 2026-12-07 | **THE WINDOW'S OWN STRIP IS NOT THE CANVAS'S.** §28 keeps the figure full-bleed under the glass, so the window carries `fullSizeContentView` and the canvas reaches the top edge — under the 32-point strip AppKit drags the window by. Both took the gesture: measured on 2026-12-07, one title-bar drag of 96 points moved the window 90.2 pt **and turned the camera 4.39 Å**, leaving the figure 3.0 pt from where it was inside its own frame and discarding 130 traced samples. That is Marc's *"the structure jiggles when i move the app window"*, reported against three builds; nothing in the suite had ever moved a window, so three fixes went near it and none of them touched it. Full-bleed stays and is not in question: what changed is that a drag BEGINNING in the strip belongs to the window, tested on `startLocation` so that a drag starting on the molecule and wandering up into the strip is untouched. Afterwards: the figure moves 0.00 pt, the eye 0.0000 Å, the settled image survives, and the window still travels its 90.2 pt. `--movetest` is in the gate, in three phases — a move, a resize, and a real title-bar drag posted to the HID tap, because an event posted into the app's own queue is the app moving its own window, which disturbs nothing. |
| 2026-12-13 | **THE MENU BAR BECOMES THE GRAMMAR'S TABLE OF CONTENTS, AND THE CATALOGUE STOPS BEING FOUR LISTS.** Marc: the menus are *"messy and unorganized"*, and he chose proposal 1 plus the two mechanisms from proposal 5 — one menu per verb, nouns in submenus, *"the menu's name is always the first word of the line it writes"*. `MenuCatalogue` is a tree now (`MenuEntry`), and the four flat arrays the bar used to draw are deleted rather than kept beside it: 40 sentences became 71, with `select the helices`, the seven chemistry classes, buried/exposed, the eleven protein styles, hydrophobicity and charge, all three `count` units, and a Density submenu. **The two new mechanisms.** `.recipe` writes several lines, each through the same `submit` a keystroke uses, so a binding-site figure is four statements in the margin and not one opaque macro — §1's rule that the click is a way of typing, kept rather than excepted for the convenient case. `.fillIn` writes a line with a BLANK and leaves the cursor in it: `select residues with B-factor above ____` cannot be a menu item because the number is the whole question, and as a template it teaches the sentence shape and asks for the one word it needs. **EVERY SENTENCE WAS RUN, NOT JUST PARSED** — the `use the paper style` lesson from the same morning. Of the colourings proposal 1 lists, hydrophobicity and charge draw; conservation, electrostatics and local resolution refuse honestly for want of data a coordinate file does not carry; `depth` GAWP has never heard of; so only the two that draw are in the menu. **And the duplication that hid the rest.** The catalogue was typed out in four places — `all`, `Help.everySentence`, `Help.examples`, `HelpContent.catalogue` — so the sixty-odd new sentences reached the menu bar and NONE of Help, and nothing failed: every existing test asked whether a catalogued sentence parses, none asked whether Help had heard of it. One `MenuCatalogue.groups` now feeds all four, with a test that walks the trees against `Help.everySentence` and a control that help still refuses a word the language lacks. **`--dumpmenus` exists because the menu bar is the one surface a screenshot cannot reach** — it is not in the window, so `screencapture -l<window>` never sees it, and a submenu needs a click. It walks `NSApp.mainMenu`, not the catalogue, so it reports what macOS made of the `Commands` rather than what the data says it should have; those are different claims and only the first is what a user clicks. It earned itself on the first run: **two `Select All` items**, the Edit menu's holding ⌘A and GAWP's holding nothing at all, though the catalogue declared `key: "a"` — SwiftUI drops the loser silently, and a shortcut printed beside an item that does nothing is worse than no shortcut. Edit keeps ⌘A, correctly, because the command bar is a text field. |
| 2026-12-13 | **VIEW HELD TWENTY-FIVE ITEMS OF FOUR DIFFERENT KINDS, AND THE CAMERA WAS BURIED IN THE MIDDLE OF THEM.** Fable's defect 8, and the one proposal 1 cannot fix by itself: View is not a verb, so *"the menu's name is the first word of the line it writes"* says nothing about it. Flat, in this order: six sequence colourings, a marker toggle, the two camera commands, four panel toggles, three sequence zooms, three appearances, the air-gap switch, then — in a SECOND `CommandGroup(after: .toolbar)`, which is why they sat at the very bottom under a divider with no heading — four colour-vision settings whose relationship to each other, and to everything above them, the menu never stated. Grouped now by WHAT THE ITEM ACTS ON, which is the only thing the four kinds differ by: the figure's camera (first, because it is the only group that changes the figure, and ⌘0 is what a PyMOL or ChimeraX user reaches for without looking), the window's Panels, the Sequence row — with its own colourings under it, because that setting changes which question the row answers and not what the figure is — then Appearance and Colour Vision. Seven top-level entries, every shortcut unchanged and verified by `--dumpmenus`. **AND THE TEST THAT BROKE IS THE INTERESTING PART.** `AppSurfaceTests` asserted `src.contains("Appearance: System")` — the literal label — so renaming the item to "System" inside a `Menu("Appearance")` failed a test whose stated purpose is *"there is no way back to following macOS"*, when the way back was still there, one word shorter. Retargeted at the mechanism: an appearance menu exists, and one of its items sets `appearance = nil`. A label is how a thing is spelled this week; four tests in this repo have now broken on edits that changed nothing they were guarding. |
| 2026-12-13 | **BOTH NEW MECHANISMS RUN, AND THE DIAGNOSTIC THAT SAID SO WAS LYING ABOUT ITS OWN SILENCE.** The menu bar is the one surface a screenshot cannot reach — not in the window, and a submenu needs a click — so recipes and fill-ins were verified through the script instead: `--recipe 0` puts statements 5–8 of 1ATP's script as `show the protein as cartoon`, `show sidechains touching the ligand as sticks`, `look at residues within 5 Å of the ligand`, `measure the interactions between the protein and the ligand` — the four lines of "Ligand Binding Site", in order, each through `submit`. A fill-in writes NO statement by design, so `--fillin 0` and `--fillin 1` report `select residues with B-factor above ____` and `show the map at ____ sigma` landing in the command bar with the blank intact and nothing submitted. **The lesson is in how long that took.** The first three attempts reported nothing at all, and the obvious reading was "not wired" — the project's commonest defect. It was `print`: **stdout is block-buffered into a redirected file and the harness ends these runs with `kill -9`, which discards the buffer.** One run appeared to work and the next did not, from the same code, because the first had enough `notice` output to overflow 4 KB first. A diagnostic that reports whether the run was CHATTY rather than whether the thing happened is worse than none, and `ci.sh`'s long-standing `menu` line was the same `print` — it has only ever survived on the app's verbosity. Both now write to `FileHandle.standardError`, which is unbuffered. **Also: `--menu` looks items up by PATH now.** Leaf titles were unique while the catalogue was four flat arrays and stopped being so the moment nouns moved into submenus — "Sticks" is three items and "Cartoon" two. The gate asks for `--menu "Show Protein as Sticks"`, which is the path, reads as a sentence, and names exactly one item; it had been failing with "no item called Show Protein as Sticks" since the restructure. |

| 2026-12-14 | **THE MENU BAR CARRIED NO DECORATION AT ALL.** §2's rule — "the menu bar carries both, so **⌘K is never the only route** to a feature. The rule is unchanged and it is the rule that matters" — was failing for a whole category. Not one decoration was in any menu: not `with shadows`, not `with carbons`, not `with outlines`; nor were the five §6 lighting presets, four of which had no sentence at all until the same day. A feature you can find only by already knowing its words is the thing the rule forbids. `Show` gains `Lighting` and `Decoration` submenus — under `Show` because the sentence is a `show`, which is the one-menu-per-verb rule the `Protein as` and `Nucleic Acid as` submenus already follow. The sentences carry **no style**, so an item decorates whatever the figure is already drawn as instead of overwriting the author's cartoon or surface to say something about its light. **Materials are NOT in this change**: §6 makes the material a prefix of the colour (`in waxy deep blue`), so there is no sentence that sets a material without also setting a colour, and a menu item that silently repaints the figure is worse than no menu item. That needs a fill-in, and it is the next piece. |

| 2026-12-14 | **A GUARD NAMED IN TWO COMMENTS AND WRITTEN IN NEITHER.** `MenuCatalogue.treeTemplates` carries the comment "for the test that checks each becomes a sentence when its blank is filled", and `MenuEntry.commands` returns `[]` for `.fillIn` saying a template "is deliberately not offered for parsing — `fillInTemplates` covers them". There was no such test and no such symbol. Every `.fillIn` shipped unparsed: a template whose blank sat in the wrong place would reach a user as a menu item that refuses the moment they fill it in. Now each is filled with ordinary values and must parse on at least one, with a control asserting the list is not empty — the failure mode the missing test had, which is that a suite over nothing passes. The seven §6 materials arrive as the first fill-ins to use it, because §6 binds the material to the colour (`in waxy deep blue` parses, `in matte grey 50` does not) and a plain item would have had to pick a colour and silently repaint the figure. |

| 2026-12-14 | **THIRTEEN DECORATIONS HAD NO MENU ROUTE, AND THREE OF THEM SHOULD NOT HAVE ONE.** The §2 rule is about what a user can find, so the only way to tell the two groups apart was to run each decoration and read what it said. `with carve` prints "not applied in v1"; `with probe` states a constant (1.4 Å, water) rather than changing one; `with labels` redirects to the `label` verb, which has its own items. Those three stay out, with the reading recorded in the guard so the exclusion is a decision and not an oversight. The other ten are in: `Wash`, `Flat Colour`, `Strand Arrows` and `No Strand Arrows` under `Show ▸ Decoration`, and a `Bases` submenu beside `Nucleic Acid as` — a different subject, since an item that said `the protein` to a duplex is the load defaults' old mistake in a new place. **And `base slabs`, `ladder rungs` and `ring fill` turned out to be spellings, not features**: `canon` keeps all three distinct, the renderer does not, and each pair measured RMS 0.00 against its twin over 155,379 ink pixels of 1BNA. One item covers both spellings. |
| 2026-12-24 | **A GATE CHECK THAT READ THE SCRIPT'S LAST TWO STATEMENTS WENT RED WHEN A SEVENTH ARRIVED LATE.** The §299 ⌥⌘F probe asserts that Return SELECTED and then LOOKED, and it tested that by printing `script.suffix(2)` and matching *select … | look at the selection* anchored to the end of the line. A release run printed *look at the selection | colour the protein by motif* instead and exited 1. Nothing was broken: 1ATP carries 0 motif regions, 0 sites and no motif source offline (measured), so its motifs are KLIFS's and arrive over the network, and whether `adoptMotifs` appends its statement inside the probe's 0.4 s window is a matter of latency. Printing the whole script shows the pair sitting seventh and eighth of nine, exactly as intended. Three immediate re-runs were clean, which is what an intermittent check looks like from the inside — and a check that fails on load-order rather than on the property it names will be read as a defect in whatever was committed last. The probe prints the whole script now and the gate looks for the ADJACENCY, which is the actual claim. Inverted on both halves: a script with no select fails, and a select separated from the look by one statement fails. |
| 2026-12-24 | **THE PANEL'S XYZ WAS THE CRYSTALLOGRAPHER'S, AND TWO OF ITS THREE AXES DID NOT EXIST.** Marc: *"for the translation sliders y and z need adding, and some of the sliders produce diagonal movement which doesn't make sense, the xyz needs to be relative to the screen and canvas"*. Three reports, one defect: `Move the figure` wrote a *pan the view to* template with the x filled in — a WORLD x, with the other two components of the target SET TO ZERO. The zeroing is the diagonal. A camera frames the molecule, so its target sits at the molecule's centre, and a centre is at the world origin only by coincidence: measured over the six featured structures, 1ATP is 10.6 Å out, 7RPZ 12.7, 1IGT 19.3, 1BNA 27.1, 1BL8 79.5 and 6XOX **208.9**. The GPCR's slider threw the figure 209 Å out of frame at its RESTING value, before any drag, because rest emitted `pan the view to 0 0 0`. The row carries three sliders now — across the canvas, up the canvas, into the screen — taken from the camera's own basis, which is what the *pan left* key has always done and why that gesture never had the bug. `Move the slab` moves along the view instead of the file's z, and both rolls turn about the axis the eye looks along rather than the file's z, which is a roll only until you orbit. |
| 2026-12-24 | **THREE SLIDERS, ONE LINE: THE SECOND AND THIRD DEFECTS WERE MINE.** `CommandLayer.replaceTrailingCamera` REPLACES a trailing `pan` rather than appending, so a row's three sliders write into a single statement. Written one axis at a time, the sentence discarded the other two the moment it was written; computed from the camera's CURRENT target rather than from an anchor, each drag compounded the last — 10 then 20 moved 30 while the handle read 20, and dragging back to 0 moved nothing instead of returning. Neither shows in a screenshot and neither breaks a parse. `canvasPan` builds one sentence from all three values against the camera position captured when the row opened. Inverted by restoring the single-axis call: the sibling test fails and nothing else does. |
| 2026-12-24 | **AND THE SLIDERS COULD NOT BE PHOTOGRAPHED AT ALL.** They sit inside a disclosure a click opens, inside a card that starts as a pill, and `shots.sh` has no hand — which is how a translate row with one axis and no y or z survived being looked at. `--navrow <name>` opens both. The first capture taken with it photographed the pill, because the flag opened a row inside a card that was still shut. The test guarding *"the panel starts as its pill"* then went red on the fix: it matched the app's SOURCE TEXT for `var navigationMinimised = true`, so it failed for an edit that changed the spelling and would have passed one that changed the meaning. `NavigationPanel.startsMinimised` is a function now and the test runs it. |

## 2026-12-14 — the lasso wrote a sentence the grammar refuses

Marc: *"lasso not working, 'Not understood....Nested boolean logic is not
part of the grammar...'"*, and *"lasso should be active for one click and
then revert to standard select"*.

**The sentence.** `SelectionPhrase.residues` collapsed a residue set into
runs and joined them with `and`, hanging one `of chain A` off the end:

    residues 23 and 27 to 30 of chain A   → Expected end of statement, found "of"
    residues 23 to 30 and 40 of chain A   → Filters intersect by juxtaposition

Both are refusals the grammar is right to make. `GRAMMAR.md` §5 gives
`list` as flat ids — `id ("," id)* (("and"|"or") id)?` — with no nesting,
and §5.1 gives a range as `"from" int "to" int`, a **filter-term**. §5.2
keeps `and` off filters entirely. So a range cannot sit inside a list, and
a list cannot be joined to a range.

The lasso was the only thing writing that shape, which is why it survived
until someone drew a loop across a gap.

Now each run becomes a whole noun phrase carrying its own chain, joined at
the top level where `and` is legal:

    residues from 27 to 30 of chain A and residue 23 of chain A

Runs of three or more become ranges; anything shorter joins a flat list, so
two adjacent residues read as `residues 23 and 24` rather than a range of
two. Verified the union resolves: 47 atoms = 31 + 16, exactly.

`LassoPhraseTests` fills eight residue sets — single, pair, run, split run,
scattered — and requires every generated sentence to parse, that no residue
is dropped, and that every phrase names its chain. Positive control: the
old shape, restored by hand, fails seven of them.

**One click.** `toolMode` is the parent's `@State` and reaches the viewport
as a plain `let`, so the viewport could not put it back. It now calls
`onToolSpent()` when the loop closes, and the parent sets `.select`. A path
too short to be a loop spends the tool too: leaving it armed after a flick
is the same trap, since the next drag is meant as a rotation.

## 2026-12-14 — the Surface button

Marc: *"add a 'Surface' button to the left of the pocket button, which
shows the surface in the color currently displayed, a second click hides
the surface"*.

Two sentences, like every other chip in that row, so the script records
what the click did and §1 keeps its rule that no state changes without a
statement behind it:

    show the protein as surface      ← on
    hide the surface                 ← off

**The colours come free.** The surface is drawn over whatever colouring is
in force rather than replacing it, and the renderer says how many it
found: `colour the protein by chain` on 1BL8 reports *"106464 vertices,
205258 triangles, 4 colours"*. So "in the colour currently displayed"
needs no second sentence — and writing one would overwrite a colouring the
user had chosen.

**`hide the surface` rather than restating a style.** The off switch has
to put back whatever the figure was, and only the author knows what that
was. `hide` is the verb the grammar already has for taking a thing away
without claiming anything about what is left.

The chip reads `scene.styles.values.contains("surface")` for its own
state, so it reports what is in force rather than what the next click will
do — the same rule the Density chip's note argues for.

## 2026-12-14 — the two binaries filed the same statement under two names

`scripts/parity.sh` runs one script through the app and the CLI and
compares what each reported, keyed on the statement. On
`parity-multi.gawp` it found two divergences:

    `show the protein as cartoon` — the cli did not report it at all
    `show the protein as cartoon with shadows` — the app did not report it

One statement. Both binaries applied it, identically, to the same 602
atoms. They disagreed only about its NAME.

The CLI grafts a decoration the opening default was carrying onto the line
that replaced it — `OpeningLook.graft`, so that `show the protein as
surface` does not silently drop the tracing — and it reported the GRAFTED
statement. The app reports `Canon.parse(line).render()`, the line as
written, because at that point it has not grafted anything.

The written line is now the key on both sides. It is the one string both
binaries certainly share, since they read the same file, and what the graft
added was never hidden: the CLI prints it on its own `default` line
directly below. 226 statements across six corpora agree.

**It was not new.** Neither side's code had changed; the parity stage is
second from last and the framing stage before it had been failing, so no
gate run reached this in a long time. Two stages, two long-standing
failures, found in one run by fixing the one in front of them. The order
of a gate's stages is a filter on which of its checks you ever see.

## 2026-12-14 — the click checks had been running in lasso mode

Making the lasso put itself away after one loop — Marc, *"lasso should be
active for one click and then revert to standard select"* — failed the
⌘-click check on 1ATP, and the reason is worth more than the fix.

The lasso check runs immediately above it. While the tool stayed armed
after a loop, **every check below it ran with the app in lasso mode**, and
in lasso mode a click does not pick: no residue opens, no `look at` is
written, the camera never moves. The ⌘-click check was calibrated against
that: it clicked, read a pixel, clicked again, and the view stood still
between them because nothing it did was being handled as a click.

With select restored, each click picks a residue, writes `look at
<residue>` and the camera flies there. The next pixel is read from
`pickLive` — correct at the instant it is read — and the event arrives a
moment later, by which time the residue has moved. The click lands on
background, writes `select nothing`, and `select nothing` CLOSES whatever
was open. Three of them in a row, in the live script, behind a check that
reported only that ⌘ had "replaced" a selection:

    look at residue 227 of chain E, select nothing, select nothing,
    select nothing

The empty `script before []` in its own failure message was the symptom,
printed every time and never read as the cause.

**A missed click is worse than no click**, because it closes things, and it
is silent. The re-open now tries up to six candidates and checks the script
after each, instead of assuming the first arrived. The question the check
exists for is untouched: ⌘ must ADD to what is open, and a ⌘-click that
replaces still fails it. 18/18 on both 1ATP and 1UBQ.

**What this cost to see.** The check was green for weeks against a product
bug — not despite it, but THROUGH it. A harness that drives the app in a
state no user is in measures that state.

## 2026-12-14 — the mark for a metal was not on the metal

Marc, this morning: *"the metal label on K 403 on the built in example for
1BL8 is displaced and not on the metal"*. The commit that answered it found
that the metal was not being drawn at all and fixed that. A photograph of
the real window afterwards showed the complaint was still true, and for a
second, unrelated reason.

Two surfaces name a metal site, and they disagreed:

- `ViewportLabelOverlay` draws the ion's own label from `label the
  potassium`. It anchors on the residue's atom, and with the protein hidden
  the box sits exactly on the magenta sphere. **This was never wrong.**
- `ViewportSiteOverlay` draws the `M` disc. It anchors through
  `placeAnnotations`, whose rule is *the residue nearest the group's mean*.

That rule is right for a patch, which has no single thing in it. A metal
site's whole content is "a metal is here". 1BL8's K403 is held by eight
donors drawn from four symmetric chains, so their mean lies on the pore
axis and the residue nearest it is a protein residue most of a turn away.
The disc went there. With the protein hidden the disc was in the top-left
corner and the ion was in the middle of the frame.

`DerivedAnnotation.subject` already names exactly the kinds this applies
to — `.metalSite` and `.ligandContact`, *"the kinds whose residues are
defined by a distance to something"* — and for both the subject is
`residues[0]`. A site with a subject is now marked ON its subject, and
every other group keeps the centroid.

Three tests, two of them controls: the marks land within 0.002 of the
viewport of the metal's own label; the centroid rule is still reachable
and is shown to miss by more than 0.01, so the fix is measuring something;
and a twenty-residue run must still be marked at its middle, which is what
fails if the subject rule leaks into groups that have no subject.

**Found by photographing the window, not by a gate.** 81 stages were green
when the disc was in the corner.

## 2026-12-14 — the one-shot lasso had no check at all

Marc's third item this morning: *"lasso should be active for one click and
then revert to standard select"*. The app does it — `onToolSpent` sets
`toolMode = .select` when a loop closes — and **nothing anywhere checked
it**. Deleting the call left all 81 gate stages green.

That is the shape `BUILD.md` warns about: a guard that cannot fail. The
proof is the deletion. With `onToolSpent()` commented out the gate was
still green, and the way the defect actually shows up is that the NEXT
click is read as a one-point loop — which is precisely the defect found
this morning, where the ⌘-click checks had been running in lasso mode and
filling the script with `select nothing`.

So the revert writes `InteractionTest.toolAfterLoop`, and
`lassoRoundTheMoleculeSelectsIt` fails unless the tool it was left holding
is `select`. Written where the revert happens, so a revert that stops
happening stops writing it — not a substring in a source file, which is
the other way this project has fooled itself.

Confirmed both ways in the real app, not in a unit test: with the call,
`ok a lasso round the molecule selects it`; without it, `FAIL — the loop
left the tool as nothing`.

## 2026-12-14 — the Surface button nobody clicked

Marc's sixth item: *"add a \"Surface\" button to the left of the pocket
button, which shows the surface in the color currently displayed, a second
click hides the surface"*. It was built, it is in the right place, and a
photograph of the window shows it there. **Nothing clicked it.**

That is the pattern this file keeps recording, pointed at the button that
answers a request: drawn correctly and connected to a check that does not
exist. The chip could have been wired to nothing and every one of the 81
gate stages would still be green.

`theSurfaceChipShowsAndHides` clicks the chip's own reported frame — not a
computed guess, so a chip that stops being drawn stops reporting and the
check says INCONCLUSIVE rather than clicking empty chrome — and it clicks
it TWICE, because the second click is half the request and a chip that
only ever turns on passes any check that stops after one.

Proved both ways in the real app. With the toggle made to always write
`show the protein as surface`:

> FAIL the surface chip shows a surface and hides it again — the second
> click wrote ["show the protein as surface"] …

and restored:

> ok one click wrote `show the protein as surface`, a second wrote
> `hide the surface`

## 2026-12-15 — the plot that drew 74 points nobody could see

`show the ramachandran` drew nothing in the window. Five checks, all
headless, all said it should: the statement parses, `UnknownClause` does
not refuse it, `CommandLayer.run` does not throw and sets
`ramachandranShown`, the overlay is composed on that flag inside the
canvas workspace, and only `hide the ramachandran` clears it.

None of them could be wrong and the plot still absent — so one of them was
measuring the wrong thing, and the view itself said nothing at all. Giving
it a readout (`InteractionTest.ramaPointsDrawn`, as the lasso has) turned
the contradiction sharp instead of resolving it: **the overlay reported
drawing 74 points while the photograph showed none.**

What named the cause was a red box. An unconditional `Color.red` 200x200
in the overlay's place appeared NOWHERE in a 2880x1800 shot; moved to
`.topLeading` it appeared instantly, with the real plot drawn behind it —
title, φ/ψ axes, 74 points, "67 favoured, 0 outliers", all of it correct
and all of it behind the script column.

`FileRequests.marginWidth` already carries this exact note, written for
`help`: *"an overlay on the canvas is laid out across the full width and
the margin then covers its right third."* The fix for `help` was to pad it
clear by `marginWidth`. The Ramachandran overlay never got it. The
commonest defect in this repository is a fix that was applied on one path
and not its neighbour, and this is one more.

`safeAreaPadding(.trailing)` does not substitute: the inset is applied by
an ancestor in `ShellView` and the canvas's own safe area does not carry
it down. Photographed, not reasoned.

Made visible, the plot was then drawn under `reset` and `help` — a
collision that could not have been seen while it was behind the margin,
and that the top inset used to reserve a strip for before the appearance
switch moved to the margin. The strip is reserved again.

**The check that would have caught it is not the one that drew.** A check
on `ramaPointsDrawn` alone passes while all 74 points sit behind the
margin; it did pass. The harness now reads the panel's own frame and
fails unless it ends inside the canvas. With the padding removed it
reports *"the panel drew 74 points at 1208–1290 and the canvas ends at
1208"* and fails; restored, 20/20.

BUILD.md's open item said the plot "does not fill its panel", which
assumed it was on screen. It was not on screen at all.

### Reverted the same day, and what the history actually says

Marc, 2026-12-15: *"The plot should not be on the canvas, that was never
requested, revert it to its original position and investigate why it was
moved, and don't move anything again unless requested."*

Both paddings are reverted. The plot is back top-trailing with two units
all round, which is where it has been since it was built.

**It was never moved onto the canvas.** It was built there, to Marc's own
instruction of 2026-11-23: *"Add the ramachandran to grammar and as an
overlay on the workspace, make the data points interactive with the
protein selection in the viewer."* `eaf2a13` placed it top-trailing on
2026-11-23, when the only thing in that corner was the inspector.

What moved was the margin. `4fc830a`, four days later on 2026-11-27,
introduced the right-hand script column as a full-height trailing inset —
and introduced `marginWidth` in the same commit, to fix exactly this for
the three doors: *"an overlay on the canvas is laid out across the full
width and the margin then covers its right third."* `help` was given that
padding later. The Ramachandran overlay never was, so the column simply
closed over it and it has been invisible since 2026-11-27.

A second copy went into the margin panel on 2026-12-03 as the `rama` tab,
one of the six features of `f9ccec1` — Marc, 2026-12-02: *"a new
multi-feature glass panel to the right margin ... 6 main functions"*. So
there are two, and the panel one is the one anybody has actually seen.

**Nothing further is moved.** Which of the two should exist, and where, is
Marc's to say. The harness check no longer judges the position: it draws
the plot and reports the span it occupies against the canvas width, so
whichever way that is settled the measurement is on the record. It reads
*"74 points, spanning 1208–1290 with the canvas 1208 wide — behind the
margin"* as the code now stands.

## 2026-12-15 — the canvas overlay deleted, the tab kept

Marc: *"Delete canvas overlay, Rama tab remains."*

The canvas `RamachandranOverlay` is gone, along with `ramachandranOverlay`
and its `.overlay(alignment: .topTrailing)`. The margin panel's `rama` tab
is the only plot, and it fills its panel: 74 residues, 67 favoured, 0
outliers, with the seven allowed-not-favoured residues listed beneath.
Photographed on 1UBQ.

**A DELETION THAT WOULD HAVE BROKEN THE GRAMMAR.** `show the ramachandran`
drove the deleted overlay and nothing else. Removing it alone would have
left a statement that parses, sets `ramachandranShown`, and changes
nothing a reader can see — while `gawp-cli` goes on saying *"'show the
ramachandran' turns it on"*. `MarginView.ramachandranAsked` now opens the
tab, so the statement acts on the plot that exists.

**THE DELETION ORPHANED TWO PIECES OF STATE AND A FUNCTION.**
`ramaPoints`, `selectedResidueIndices` and `refreshRamachandranSelection`
existed only to feed the canvas copy; the panel takes `marginRamaPoints`
and `selectedSpan`, which resolve the same things. All three are gone.
`WiringTests` caught them, which is what it is for — but it failed with
`writeOnly.isEmpty` and no names, and finding them meant re-implementing
its own loop in a scratch script. It names them now.

**AND THE READOUT HAD THE SAME DEFECT IT WAS ADDED TO FIND.** It was
attached to the plot's chrome title, and the margin panel passes
`chrome: false` — so it measured the canvas copy only, and reported zero
points for a panel that was drawing 74. Moved onto `inner`, which both
branches draw. A check that reads one of two paths is the exact defect
this whole thread is about, and it had reappeared inside the check.

The harness check is the one with teeth: delete `openRama()`'s callers and
it fails with *"the rama tab never opened"*; restored, 20/20 on 1UBQ. The
source greps that pinned the old overlay now pin the real wiring, and say
in their own comment that they have little teeth.

## 2026-12-26 — the ticks went, and the row labels became the controls

Two changes to the sequence panel, from one sitting: Marc asked for four
concepts in a single artifact — *"The current panel is a little busy, I
want to make it more intuitive and less cluttered without losing any key
information. Also, I don't like the ticks, so see if we can align the
first digit to identify the residue as PyMOL does"*, and then *"Also
identify ways to make it more interactive with rest of app"*. He read the
four and chose **Labels Are Lenses**.

**THE NUMBERING RULE SHIPPED FIRST, ON ITS OWN**, because it is the same
rule under all four concepts. Both ticks are gone — the full-height one
under each label and the half-height one at every fifth column. They were
a patch on the defect Marc reported on 2026-12-23: *"SER 139 is residue
140 according to the ruler (aligned with the 1 of 140)."* A number drawn
CENTRED on its cell spans several cells at the widths this panel uses, so
its first digit lands on the residue before the one it names, and a tick
was added to say which cell was meant. PyMOL does not need one: the first
digit IS the pointer. `RulerLabels.leadingX` centres the first digit's own
advance box on the cell, which is not the same as aligning the string's
leading edge to the cell's — at a 3 pt cell and a 5.5 pt digit, that puts
the digit's centre 0.4 of a cell to the right and recreates the complaint
mirrored.

**THE RULE IS IN `GAWPStyle`, NOT IN THE `Canvas` CLOSURE IT REPLACED.**
The arithmetic it supersedes lived inside `drawRuler`, in an executable
target, where no test could call it — which is exactly where the
Ramachandran's square sat through three repairs and four reports.
`RulerLabelsTests` asks it directly: the anchor, the hanging minus, the
stride ladder at five widths, a chain starting at 237, a chain starting at
1 (labelled `1, 10, 20`, not PyMOL's `1, 11, 21`, because round numbers
are what a paper cites), a numbering break, an insertion code, overlaps at
five cell widths, and both edges. Inverted by restoring centred anchoring:
the anchor and minus tests fail, the rest hold.

What replaces the tick's precision is the live label — the ruler under the
pointer names the residue under the pointer, in the accent, by the same
rule, and a static label it would overlap fades while it is there.

**THEN THE PANEL.** The header row held the word `sequence` and ten chips
above six rows whose own left-hand captions named four of the same
things: `secondary`, `domains`, `motifs`, `B-factor`. The list was written
twice, once as a control and once as a caption, and the caption was the
one sitting beside the data it describes. So the captions became the
controls, the header row went with its 28 pt, and the four schemes with no
row of their own — Surface, Pocket, Density, Figure Colours — moved into a
strip that the ruler row's pill opens.

**THE CLICK DOES WHAT THE CHIP DID, EXACTLY.** The chips set
`requests.sequenceColouring`, which is chrome: the panel recolours and the
figure does not, and an exported figure is identical either way. Moving a
control is not the moment to change what it means.

**A ROW IS A LENS ONLY WHERE THE ROW EXISTS**, and that turns out to be
the right condition rather than a limitation: `tracks` filters to the
tracks with data, so a structure with no Pfam domains has no `domains` row
and no way to colour by domain — which would have coloured nothing.

**THE STRIP IS A ROW OF THE PANEL, AND THE FIRST BUILD HAD IT FLOATING.**
It opened upward over the viewport as an overlay, and the harness caught
what that costs: the first click reached the surface chip and the second,
two points away, reached nothing. A SwiftUI overlay drawn outside its
parent's bounds renders but does not reliably hit-test, so half a control
worked and a photograph would have shown nothing wrong.

**AND THE CHECK THAT CAUGHT IT HAD NEVER RUN.**
`InteractionTest.theSurfaceChipShowsAndHides` has been in the file with no
caller since it was written — a check nobody runs is not a weaker check
than one that fails, it is not a check. Wired into the suite, it failed
immediately, and for a third reason again: it required the sentence `hide
the surface` on the way off, and the way off is usually not a sentence at
all. `SurfaceToggle.next` WITHDRAWS the card that drew the surface when
the card is still in the script, and says `hide the surface` only when
there is none to withdraw. The check asserts the figure now — no surface,
by either route — and reports which route it took. Asserting the sentence
would have made a correct undo look like a dead button.

Two checks run in the gate's interaction suite, each inverted by building
the app without its fix: pressing the pill opens the strip and the chip in
it both shows and removes a surface; and clicking the word `secondary`
moves the rows from Motifs to Secondary Structure. The second asks the
view that DRAWS the rows what it is drawing them by, not the stored
request — the value that was already correct for weeks in 2026-11 while
`TrackRow` ignored it and drew chemistry regardless.

12/12 on 1ATP.

## 2026-12-27 — the chips are a pull-down, and the strip is gone

Marc, within a day of choosing "Labels Are Lenses": *"The ten chips come
back after clicking the label next to the sequence ruler, let[']s remove
them and make the label a pull down that exposes all ten chip
functions."*

He is right, and the fault is in yesterday's entry above. The header row
of ten chips was removed, and then the same ten chips were put behind a
pill in the ruler row's label cell — a strip that opened as a row of the
panel and took 32 pt of viewport while it was open. That is the header
row with one click in front of it. Less clutter at rest, the same clutter
in use, and a panel that changes height when you ask it a question.

**THE TEN CHIP VIEWS ARE DELETED, NOT HIDDEN.** `surfaceChip`,
`pocketChip`, `densityChip`, `sequenceColourChip` and `schemeStrip` are
gone from `GAWPApp.swift`, with `schemesOpen`, `RibbonView.schemeStrip`
and `RibbonView.stripHeight`. The panel's fixed height lost the term that
grew it. What replaces them is one list — `ShellView.schemeItems` — that
the `Menu` is built from: three verbs that put something in the figure
(Surface, Pocket, Density) and the seven colourings, mapped from
`SequenceColouring.allCases` so an eighth case is in the menu the day it
is written. Every action is the chip's own, unchanged: the verbs write
sentences through `submit`, the colourings set
`requests.sequenceColouring`, and the handler on it writes the `colour
the protein by …` line that makes the figure agree.

The row labels are still the controls for the five schemes that have a
row. The pull-down is the complete list, which is what makes the labels
an accelerator rather than the only way in.

**THE ARGUMENT THAT KEPT THIS FROM BEING A MENU YESTERDAY WAS ABOUT A
CHECK, AND THE CHECK HAS BEEN RE-AIMED.** The note in the source said the
strip could not be an `NSMenu` because the gate clicks the surface chip
at the frame the chip reports, and an `NSMenuItem` has no frame to click
— a check that has been exercising a real button would start returning
INCONCLUSIVE. That was a reason to keep an implementation, not a reason
to keep a claim, and the claim is *the surface control shows a surface
and hides it again*. `schemeItems` is published to
`InteractionTest.schemeMenuItems` with each item's title, its tick, its
greying and **the very closure the menu item runs**; the check runs that
closure, asserts the figure, re-reads the item and runs it again. Off
takes two routes — a withdrawal of the card that drew the surface, or
`hide the surface` when there is no card — and it reports which.

What no longer has a check is AppKit popping the menu open on a click.
That is AppKit's own job, it is the same bet the sequence row's lens menu
has made since yesterday, and it is the price of the pull-down. The
label's frame is still asserted, so a label nothing draws still fails.

**A SECOND CHECK HOLDS THE WORD "ALL".** A pull-down with nine items
looks exactly as finished as one with ten, and the missing one is a
function reachable yesterday and not today.
`theSchemeMenuCarriesEveryChip` names all ten rather than counting them,
because `count == 10` is a check that fights the eleventh.

**AND THE CHEVRON CAME OUT ON THE WRONG SIDE.** The first build drew its
own `chevron.down` after the word and hid the system indicator, which is
what the sequence row's lens menu does. Photographed at 1440×900 on 1ATP,
it read `⌄ Motifs` — the glyph before the word, not after it. The
hand-drawn chevron went and the system's indicator stayed: `Motifs ⌄`,
one chevron, trailing. Two minutes of looking, against an argument about
why that could not be happening.

Three checks in the gate's interaction suite, each inverted by building
the app without its fix: the pull-down carries all ten (inverted by
renaming one item: *"missing [\"Pocket\"]"*), the Surface item both draws
a surface and removes it (inverted by emptying its action: *"the first
choice wrote []"*), and the row label still colours by its row. 13/13 on
1ATP.

## 2026-12-28 — one key in the corner, with a tab for each legend

Marc asked for a density key — *"an interactive legend with colors to
denote map types, toggles them on/off and drop down sliders to change
sigma, radius and any other obvious settings"* — and, once it was drawn
beneath the structure key, for the two to become one: *"I want only a
single legend panel and not 2, add a toggle to switch between density
legend and current coloring mode legend"*.

`ViewportKeysOverlay` owns the box and the tab strip; the colour key and
the density key keep their own content and their own sentences. The tab
labels are the keys' own titles rather than invented words, and the
strip is drawn only when there is more than one tab — a figure with no
map shows the colour key with no chrome above it, exactly as before.

**Every control on the density key writes a sentence**, through the same
`onStatement` the command bar and the menus use: an eye writes `show the
map` or `hide the map`, choosing the other row writes `show the
difference map`, and each slider writes the σ, carve or sharpening
sentence at the value it was dragged to. The model and every one of
those sentences live in `GAWPStyle.MapLegend`, where `MapLegendTests`
can walk each slider's whole range and parse what it would say.

**Two rules the key made explicit.**

A σ control must name the map that is ON SCREEN. `show the map at 3
sigma` sets the kind from the noun, so a slider saying "the map" on a
difference map would replace it and say nothing. `MapLegend.noun(for:)`
is the one place that decides, and the `Contour ▾` menu on the overlay
line — which had exactly that defect since it was written — now reads it
too.

A row that is OFF shows its own convention. Both rows were built from
`scene.mapSigma`, so beside a 2mFo−DFc map at 1 σ the difference row
read `+1 σ · −1 σ` — advertising a screen of noise as the thing clicking
it would get. Each row now reads the level that kind would arrive at.

And `hide the map` now takes the density out of the figure. It never had:
`show` set `mapShown`, nothing cleared it, and the sentence fell through
to `hidden`, which the renderer's map branch does not read.

## 2026-12-28 — the two meters stand apart from the accordion

Marc: *"restore the 'on device model' and 'GPU' meters so they are
visible on load, remove the duplicate title but add a small arrow to
make it hideable"*.

They were members of the one-at-a-time group, so opening the "in force"
section or the annotations shut them — and a meter you have to go and open tells
you nothing while you work, which is the whole of what a meter is for.
`accordion(standing:)` gives those two an open state of their own:
visible on load, shut only by their own chevron, and shutting one opens
nothing else. Their bodies no longer draw a title row, because the
header above already carries the name and the same reading; a standing
section keeps its summary in the header when open, where the other
sections hide it.
