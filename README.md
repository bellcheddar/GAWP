# 🧬 GAWP

> **A molecular viewer you drive in plain English. No command language to learn.**

![swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white) ![platform](https://img.shields.io/badge/macOS-26%2B-000000?logo=apple&logoColor=white) ![metal](https://img.shields.io/badge/renderer-Metal-1C244B) ![language](https://img.shields.io/badge/27%20verbs-plain%20English-467FF7) ![model](https://img.shields.io/badge/on--device-Apple%20Foundation%20Models-9b51e0?logo=apple&logoColor=white) ![network](https://img.shields.io/badge/egress-classified%20%C2%B7%20ledgered-00897B) ![tests](https://img.shields.io/badge/tests-3%2C446%20green-00897B) ![mmcif](https://img.shields.io/badge/reads-mmCIF%20%C2%B7%20BinaryCIF%20%C2%B7%20PDB-2C6D60) ![maps](https://img.shields.io/badge/maps-CCP4%20%C2%B7%20MRC%20%C2%B7%20MTZ-2C6D60) ![sources](https://img.shields.io/badge/sources-RCSB%20%C2%B7%20AlphaFold%20DB-1C244B) ![gemmi](https://img.shields.io/badge/space%20groups-gemmi%20IUCr%20tables-8E44AD) ![symops](https://img.shields.io/badge/230%20space%20groups-1184%20settings-5B2C6F) ![export](https://img.shields.io/badge/export-journal%20presets%20at%20300%20dpi-467FF7) [![licence](https://img.shields.io/badge/licence-MIT-6A6F68)](LICENSE) ![author](https://img.shields.io/badge/author-Marc%20C.%20Deller%2C%20D.Phil.-1C244B)

<table>
<tr>
<td>🌐 <b>Website</b></td><td><a href="https://marcdeller.com" target="_blank" rel="noopener noreferrer">marcdeller.com</a></td>
<td>✉️ <b>Contact</b></td><td><a href="mailto:marc@marcdeller.com">marc@marcdeller.com</a></td>
<td>🐙 <b>GitHub</b></td><td><a href="https://github.com/bellcheddar/GAWP" target="_blank" rel="noopener noreferrer">bellcheddar/GAWP</a></td>
</tr>
</table>

---

**GAWP: Graphical Atomic Workbench for Proteins**

**This is not your granddad's PyMOL, and there is no PyMOL inside it.** GAWP
was vibe coded from scratch in Swift: real-time ray tracing on the GPU,
on-demand access to the Apple Neural Engine, Apple's built-in Foundation
Models so the commands are reached by language rather than by syntax, and
sequence, motif, family and structure annotation that no current protein
structure viewer puts in front of you. Nothing here is forked, linked or
copied from another viewer — where GAWP follows a published algorithm the
source file names it, and the tools it is measured against are listed under
[Compared against, not used](#-what-gawp-stands-on).

Why it matters: every molecular viewer in use today asks you to learn its own
command language, and the one you learn first is the one you stay with, because
nobody wants to relearn "hide everything, not polymer" in a second dialect.
GAWP's commands are English sentences: you type what you want to see, the
sentence is written into a script, and that script IS the figure, so the
picture in your paper can be regenerated from the file a year later by somebody
who has never used the program. It is useful for: making publication figures
you can reproduce and diff, pulling a ligand and its pocket out of a structure
to send to a chemist, asking a structure the twenty small questions a day that
usually mean a web search, and reading somebody else's figure by reading its
script.

```
show the protein as cartoon
colour the protein by chain
show the waters near the ligand as spheres
how many residues are in chain A
mutate residue 45 of chain A to alanine
export at 1200x900 as pdf
```

That is not a macro language wrapped around a viewer. It is the whole
interface: the menus type those sentences, clicking a residue types one, and
dragging the camera types one.

**A language model sits beside the grammar, not in front of it.** Canonical
English parses with no model at all — that is the fast path, and it is the one
almost every sentence takes. When a sentence is not one GAWP knows, it goes to
**Apple's on-device Foundation model**, built into macOS 26, which runs on the
**Apple Neural Engine**: the same silicon that does Face ID and live
transcription, reached through the `FoundationModels` framework rather than any
service. The model proposes a sentence in GAWP's grammar, the real parser
checks it, and you are *offered* the result — it is never applied for you. A
meter in the margin shows when GAWP is asking it.

Nothing is sent anywhere. There is no API key, no account and no network call:
the weights are already on the Mac, and a structure you have not published
stays on the machine you opened it on.

**Why macOS 26.** Two things in GAWP need it and neither has a fallback worth
shipping. `FoundationModels` — the on-device model above — exists only from 26,
and **Liquid Glass**, the material the panels are made of, is the system's own
and is what lets the script sit over the structure without hiding it. The
pre-26 approximations for both were tried and removed: a blurred rectangle is
not Liquid Glass, and a cloud model is not an on-device one.

**How it is tested.** 27 verbs, **3,605 tests green**, and acceptance checks
that are not unit tests at all: they run the built binary, read what it prints,
and compare it against what the figure actually contains:
**85 on the language** and the data, **100 on the figures**. Sixteen of
them drive the real mouse pointer at the real window. Every figure claim in
this README is a number some check measured — the scale bar's length, the
percentage of pixels that change when a surface is hidden, the contrast between
the two palettes — because a viewer that cannot be checked is a viewer whose
figures cannot be either.

<img src="docs/images/gawp-splash.png" alt="GAWP's opening window: four doors — a PDB accession, an AlphaFold DB accession, a file on this Mac, or a SMILES string typed in — and four example sentences that open the built-in 1ATP and run on it." width="100%">

<sup>What GAWP opens to. Three ways in — a deposited structure by accession, a
predicted model by UniProt accession, or a file on this Mac — and four
sentences you can click to see what one does. Fourteen structures ship inside
the app, so it works with the network off.</sup>
</p>

<p align="center">
<img src="docs/images/gawp-1atp.png" alt="GAWP showing protein kinase A (1ATP) as a cartoon, N-lobe at the top, coloured by its KLIFS motifs with the legend bottom left. The ATP is drawn as sticks and the residues within 4 angstroms of it carry a continuous selection outline. The right margin shows the multifunction panel on its chat tab, the annotations GAWP found, and the interaction counts; the sequence panel along the bottom shows the ruler, sites, sequence, secondary structure and B-factor tracks." width="100%">

<sup>Protein kinase A (1ATP), waters hidden, after four sentences. **It came
up like this.** GAWP asked KLIFS what this entry is, and a kinase loads with
its N-lobe at the top and its pocket motifs coloured — the legend bottom left
names them. The pink outline is the selection: every residue within 4 Å of the
ATP, drawn as a continuous line round the atoms *and* their bonds.

Top right is the on-device model, idle and ready; under it, what is in force.
The margin below them is the script — it *is* the figure's definition, not a
log of it. Read it top to bottom and you have the figure: it is the same text
you would send someone else to get the same picture. The panel along the
bottom is the sequence, with the ruler, the sites GAWP found by itself, the
secondary structure and the B-factors; the glass is doing its job, which is to
let the structure show through the things written over it.</sup>

---

## 🆕 What changed in 1.87

**Eleven reports from one morning's use, and three of them turned out to be
the same defect.**

A guanine in the bundled DNA duplex came with a rod across its bonds, gaps
where its rings joined, and a selection halo drawn as a dozen parallel
lines. All three were one cause: clicking a residue writes `show residue N
as sticks`, and nothing took that residue out of the cartoon, so a filled
ring, a sugar plate and a glycosidic rung were drawn in the figure colour
over the element-coloured bonds underneath. A residue is drawn one way at a
time now, and the halo became a single outline without the marking code
being touched. The rule is narrower than it sounds: a sidechain in sticks
keeps its ribbon, because only a residue claimed *entirely* by a bond style
leaves the cartoon.

**The duplex stands up, and opens with its base pairs.** The rule that
decides which way up a structure loads knew kinases, GPCRs and potassium
channels, and every one of those reads an annotation. A B-DNA duplex has
none, so the Drew–Dickerson dodecamer loaded diagonally. It is the one case
where the shape is the answer: the helix axis is the principal axis of the
phosphorus atoms, and 1BNA measures 37 Å along it against 20 across. The 45
hydrogen bonds between its strands are drawn on load, and listed in the
panel that used to say "no ligand" about a molecule made of base pairs.

**An antibody stands in a Y**, Fc down and both Fab arms up, and carries all
six CDRs. CDR2 had been refused by name since the Fv work began, on the
grounds that IMGT's framework 3 has no conserved residue to measure back
from — true, and beside the point, because CDR2's *length* is fixed by the
chain type where CDR1's and CDR3's are not. Six of six on trastuzumab now,
against the published IMGT assignments. Finding CDR2 then exposed a
tryptophan sitting inside CDR-L1 of the bundled IgG, which the anchor had
been taking for framework since the beginning.

**Arrows meet the loops that leave them.** PyMOL breaks the strip where a
cartoon changes type, and so does GAWP — but PyMOL's two surfaces share a
point and GAWP's did not, so a hole exactly one tube wide opened at every
sheet-to-loop junction. Eleven of them on a kinase.

**The ruler under the sequence grew ticks.** A labelled column drew its
number centred on a cell as narrow as 2.6 pt and nothing under it to say
which cell, so serine 139 read as 140 and a selection that was right looked
wrong.

Also: the splash offers six structures as buttons with labels under them —
kinase, channel, DNA, antibody, GPCR and KRAS — and the antibody, GPCR and
KRAS entries are new. KRAS highlights switch I as well as switch II, which
the annotation spec has asked for since it was written. A Hydrophobicity
button sits beside Chemistry. The Ramachandran plot fills its panel. A
loading indicator sits beside the light switch while a map or a structure
is on its way. The Window menu reopens a closed window onto the session it
had rather than a second empty one, Workspace and a new GAWP → Reset both
raise it, and nothing from the last structure — margin or legend — shows
through the splash any more.

## What changed in 1.86

**The navigation card starts folded, and its rows now drive the view.** Four
things were wrong with the card 1.85 shipped, three of them visible only by
opening the app.

It drew on top of the splash doors, because the overlay asked whether the
canvas was the active workspace and the splash is not a workspace — it is the
absence of a structure. It now draws on the same condition the splash itself
draws on, inverted.

It opened at full height on every launch and after every reset. It starts as
a pill now, and a reset returns it to the pill, because reset has to mean back
to the default and the default is folded.

Its drag handle drew nothing at all. The glyph it named is not one the system
has, and an unknown glyph is not an error: SwiftUI draws empty space, silently,
and no test can see the difference. The handle is six drawn dots now, and there
is a check that resolves every system glyph the app names, so the next one
cannot disappear quietly.

And the six rows under MOVE THE VIEW now open onto a slider. Turning, moving,
zooming, rolling and both slab controls each have one, with the figure's own
units on it — degrees for a turn, angstroms for a zoom or a slab — and the
sentence the slider is about to say is written under the track as it moves.
Dragging one emits that sentence, so it lands in the margin as a line you can
replay or edit, exactly as if you had typed it. Every value each slider can
reach was put through the grammar, not a sample of them, because a template
that works at its default and fails at its extreme breaks on first use.

## What changed in 1.85

**Every binding and shortcut is on the canvas now.** A glass card sits at the
top left of the viewport listing what the hand does and what the keyboard
does, in two columns, grouped and foldable. Two glyphs in its header choose
between a trackpad and a Magic Mouse, because the app cannot tell: a Magic
Mouse and a trackpad send the same precise scroll, which is also why two
bindings in the table are still marked as planned. A trackpad can be proven by
a pinch or a twist, which no mouse sends; a mouse cannot be proven at all. So
the panel asks rather than guesses, and the cell shape follows the answer — a
rounded pill for a trackpad, a dashed box for a mouse — so a cropped
screenshot still reads correctly.

The card draws no gesture and no key of its own. Every row is assembled from
the two tables that already existed, and the test that matters asserts the
panel shows exactly the shortcuts the menus hold: neither fewer nor more. It
also disappears entirely while a figure is being exported. A legend baked into
your PNG is a defect, and this card was rejected once for being one.

**Space steps to the next residue.** The first keyboard binding GAWP has ever
shipped. Every other one is marked planned for the same reason, and that
reason still holds: no view in the app is ever the first responder, because
the command field keeps the focus. Space gets around it rather than overturning
it, taking the key only while that field is empty — where it would have
inserted a leading space, and no sentence begins with one. Type a single
character and space belongs to the field again. The arrows cannot borrow the
argument, because arrows move the insertion point in text you are editing, so
they stay planned.

It writes `pan the view to 24.1 6.8 -11.2`, the same sentence a double-tap writes, so
stepping along a chain leaves a replayable script and not a special case. A
residue with no atoms — a disordered loop — is stepped over rather than
stopped on, and the walk stops at the last residue instead of flying back to
the first.

**Two gestures were being described two ways.** On a trackpad, turning was
listed as `click-drag` and moving as `⇧-drag`, which read as two different
gestures for one hand; moving is "⇧-click-drag" now, because a trackpad has no
dragging without a click. And re-centring said "two-finger double-tap" on a
trackpad against "double-click it" on a mouse — dropping the word that marks a
binding needing something under the pointer, and naming a finger count the
code never checks, since a one-finger double-tap always arrived on the same
event. It is "double-tap it". Putting the bindings in columns beside each
other is what made both visible.

**No new sentences.** The panel teaches the language and adds nothing to it:
the 27 verbs, the nouns and the qualifiers are unchanged, and the space key
writes a sentence that already existed.

## What changed in 1.84

**The water you did not ask for is gone.** Loading a structure now hides its
ordered water unless your script says otherwise — emitted as a declared
`hide the water` line, so it is visible in the margin, replayable, and
replaced by any sentence of yours that names the water. The bundled DNA
duplex ships with 80 of them and came up with more spheres than bases. The
evidence this was the wrong default was already in the repository: every
figure script here, including the two bundled examples, opens by hiding the
water by hand.

Three checks had something to say about it, and all three were worth more
than the fix. The acceptance audit caught the first version overriding an
author's own `show the water as spheres`, because the suppression keys on
verb *and* object and those two differ by verb. The surface check reported
13.58% of pixels changed with no surface among them — 58 water atoms, because
visibility resolves in statement order and `show atoms as surface` names
every atom. And a Phase 4 check had asserted 660 atoms traced for a script
that says `show the protein as spheres`; ubiquitin's protein is 602.

**A potassium channel loads with its filter up.** KcsA kept its deposited
frame because the orientation rule knew KLIFS and GPCRdb and nothing else,
while the channel is annotated by GAWP's own pore measurement. The
selectivity filter sits at the outer mouth, so that is the extracellular
direction. Structures with no family assignment are still not turned: a rule
guessing from shape alone would quietly rotate the ones it had misread.

**A reopened window keeps its session.** The window fix below restored the
canvas but built a fresh session behind it, so a reopened window showed the
splash over your figure. The close button now puts the window away instead of
tearing the scene down.

## What changed in 1.83

**A window you closed comes back.** Window › GAWP Window reopens the main
window, and the Dock icon does too. Before this, closing the window left GAWP
running with every menu still in the bar and no canvas to act on — found by
App Store review, not by any check here, for a reason worth reading:
`menu-check.sh` had three claims about the menu bar and all three were built
from a regex that only matches an item carrying a *keyboard shortcut*. The
item that was missing had none. There is now a fourth claim that asserts
presence instead, and it fails the gate when that item goes away.

**Three sentences the parser accepted and no executor read.** Each parsed,
canonicalised, and came back in the caption while changing nothing about the
figure — and each is an example from this repository's own grammar document:

| sentence | before | now |
|---|---|---|
| `align A to B by their CA atoms` | always superposed on Cα, whatever atom set you named — four spellings, one RMSD | `backbone atoms` gives 185, `all atoms` 267, `CA atoms` 46; an atom set with no answer is refused by name |
| `load file.pdb with run.dcd` | the clause parsed and attached nothing; the DCD reader was reachable only by dropping a file on the window | the trajectory is attached and read as models, and a file that is not there is named |
| `compute RMSF over the first 5 frames` | silently drew the whole ensemble while the sentence claimed a subset | says v1 uses every frame it has, and points at *at model 1*, which does narrow |

They were found by a sweep across all 27 verbs. The method that worked was not
the one I started with: comparing each sentence's canonical form against the
same sentence without its clause found nothing, because the canon echoes the
clause back whether or not anything reads it. What found all three was
grepping every `Modifier.Kind` across `Sources/` and looking for the ones
mentioned *only* where they are created.

**And a refusal that denied holding its own data.** `colour by RMSF` on a
three-model structure said it needed at least two models and that the file had
one. The computation had succeeded — every residue simply fluctuated by the
same amount, so there was no range to ramp. It now says the property came out
flat and that the data is there.

**Coverage.** 97.5% of the 323-sentence evaluation corpus is understood, 0.6%
(2 sentences) selects nothing in any fixture, 1.9% (6) is refused. The six
refusals were each reviewed and are correct, so 97.5% is the ceiling for this
corpus rather than a number still being chased. **3,605 tests**, **85**
language and data acceptance checks, **100** on the figures.

---

## 📦 Getting it

### Download it

**[Download GAWP 1.102 for macOS](https://gawp.mdeller.com/download/GAWP-latest.zip)** — 27.6 MB,
signed and **notarized by Apple**, no account of any kind needed. The same link
and a per-version one live on
**[gawp.mdeller.com](https://gawp.mdeller.com)**.

You need a Mac running macOS 26 or later, on Apple silicon — the on-device
model will not run on Intel. Unzip it and drag GAWP to Applications; because it is
notarized, macOS opens it without the "unidentified developer" refusal and
without any right-click trick.

| | |
|---|---|
| version | 1.102 (build 102) |
| file | `GAWP-1.102.zip` |
| SHA-256 | `36769364c1e924913092b02c7195ef557cb2482b787b65e5508dd8446e2680aa` |

Verify it before you open it if you like: `shasum -a 256 GAWP-1.102.zip`.

### Or from the App Store

The listing is submitted and waiting on Apple's review. When it is approved the
App Store copy updates itself, which the direct download does not — so that is
the one to prefer once it exists.

Building it from source instead needs neither, and is described further down.

---

## 🔧 How it fits together

<img src="docs/architecture.svg" alt="GAWP's architecture: what you type, the parser, the script that holds the state, what it reads, and what you see." width="100%">

| Stage | What happens | Where |
|---|---|---|
| **You type a sentence** | Or click, or drag: all three produce the same sentence | the app |
| **The parser reads it** | 27 verbs, a closed vocabulary, no model involved | `GAWPGrammar` |
| **The script holds the state** | One statement a line, nothing changes without one | `GAWPStyle` |
| **The data is read** | mmCIF, BinaryCIF, PDB, maps, trajectories | `GAWPData` |
| **The figure is drawn** | Metal: impostors, surfaces, path tracing on demand | `GAWPRender` |
| **If the sentence is not canonical** | Apple's on-device model proposes one that is, on the Neural Engine; the parser checks it and you accept or decline it | `GAWPApp` → `FoundationModels` |

**And when a sentence is not one GAWP knows**, it goes to Apple's on-device
Foundation model, which proposes a sentence in the grammar. The proposal is
checked by the real parser and **offered, never applied**: a model that guesses
a noun you did not say is the one failure this design exists to prevent.
Nothing is sent anywhere, because the model runs on your Mac.

---

## 🧠 The on-device model, and what it is allowed to do

GAWP uses a language model for exactly one job: **turning a sentence it does
not understand into one it does.** It never draws, never selects, never
decides what a word means, and never sees a structure.

### How a sentence actually travels

| | |
|---|---|
| **1. The parser tries first** | Canonical English parses with no model at all. 97% of a 323-sentence corpus takes this path, in microseconds |
| **2. If it does not parse** | The sentence goes to the on-device model with GAWP's own vocabulary in the prompt — the 27 verbs, the nouns, the styles |
| **3. The model proposes** | One line of canonical English. Nothing else; it is not asked to explain or to chat |
| **4. The real parser checks it** | The same parser from step 1. A proposal that does not parse is discarded, not shown |
| **5. You are offered it** | It appears as a suggestion you accept or ignore. **It is never applied for you** |

Step 5 is the whole design. A model that silently selects `chain B` when you
said something it misread would put a wrong figure in a paper with no trace of
why, and that is the one failure this arrangement exists to prevent.

### Which model, and where it runs

| Where | Model | Runs on |
|---|---|---|
| **The app** | Apple Foundation Models, the system model built into macOS 26 — about 3 billion parameters, quantised, shipped with the OS | The **Apple Neural Engine**, through `FoundationModels`. No download, no key, no account |
| **`gawp-cli translate`** | An optional locally fine-tuned `gawp_qwen3-1.7b_250k_r6_fused` — Qwen3 1.7B trained on 250k GAWP sentences | Your Mac, via MLX. Only if you have built it; the app never uses it |
| **`gawp-cli plan`** | An optional `planner_qwen3-30b-a3b_4bit` for multi-step figure plans | Your Mac, via MLX. Optional in the same way |

The app needs none of the optional ones. If the system model is unavailable —
an older Mac, or Apple Intelligence switched off — GAWP says so and every
canonical sentence still works, because the parser never needed it.

### The meter in the margin

A panel at the top of the margin, above the one that says what is in force. A
stepped bar runs cool to hot while GAWP is asking the model, with the last
answer's time beside it; between questions the bar sits banked at a quarter
strength and reads `ready`, so you can tell a model that is waiting from one
that is not there. A Mac with Apple Intelligence off says `unavailable` and
the bar stays grey, because a bar glowing `ready` in that case would be the
one claim a user cannot check for themselves.

**It reports GAWP's own demand, not system ANE utilisation, and the label says
so.** A sandboxed app cannot read the Neural Engine's load — there is no public
API for it — so a percentage there would be invented. What GAWP knows exactly
is when it called the model and how long the answer took, and that is what the
meter shows.

### What the model never touches

- **It never resolves a vague term.** `the cofactor` is matched against PDBe's
  published cofactor list and **frozen into the script** with the class, the
  component and a date stamp. Replaying that script a year later gives the same
  atoms even if the list has changed, because the answer is in the file rather
  than in any weights.
- **It never sees coordinates or sequence.** The prompt is your sentence and
  GAWP's vocabulary.
- **It cannot reach the network, because it is not on one.**

---

## ✨ What it does

| | |
|---|---|
| **Open a structure** | From the PDB, from AlphaFold DB, or a local file. Drop it on the window, press ⌘O, or type `load 1ubq` |
| **Type a molecule** | A SMILES string becomes a molecule you can draw, measure and export, read on this machine by the vendored RDKit: `load smiles CC(=O)Oc1ccccc1C(=O)O` |
| **Opens it the right way up** | A kinase loads with its N-lobe at the top and its KLIFS motifs coloured; a GPCR with its transmembrane helices vertical and the extracellular side up, coloured by GPCRdb segment. Both from the database's own assignment, so a structure neither knows about keeps the deposited frame rather than being turned on a guess |
| **Say what you want to see** | `show the ligand as sticks`, `colour the protein by B-factor`, `hide the water`, `show only the binding site` |
| **Select by meaning** | `the hydrophobic residues`, `residues in contact with the ATP`, `the cofactor`, `the disulfides`, `waters within 4 Å of chain B` |
| **Ask questions** | `how many waters are near the ligand`, `measure the distance between the ATP and Lys72` |
| **Click a residue** | Its atoms appear, element-coloured, and the view frames it; click again and they go. ⌘-click for several |
| **Move it with your hands** | See the table below. Every gesture writes its own line, so a figure you arrived at by hand is still a script you can replay |
| **Clip into a pocket** | `clip the view to 12 Å` — a slab through the molecule, centred on whatever you are looking at. ⌥-scroll thickens it, ⇧⌥-scroll walks it through the structure, and framing anything clears it |
| **Mutate** | `mutate residue 45 of chain A to alanine`, built at measured geometry |
| **Write coordinates out** | `export the ligand as pdb` (or `cif`), to send to somebody |
| **Export a figure** | At a journal's preset, with resolution, legend and scale bar on the panel: vector where it can be, with the script inside the file |
| **Save the session** | ⌘S writes the script. Opening it brings the session back |
| **Undo** | ⌘Z removes the last line and replays the rest, which is exactly what undo means here |
| **Tells you what it understands** | The blue `help` link opens one page: all 27 verbs with a worked example of each, the chat tab explained, and the six margin panels. The list is generated from the grammar — it enumerates the verbs and finds each example by parsing, so it cannot drift from what the parser accepts |

### Moving the figure

<!-- BINDINGS: these rows ARE `NavigationBindings.helpRows()`, checked by
     scripts/ci.sh against `gawp-cli grammar`. A gesture is listed here by
     being BUILT; edit the table in Sources/GAWPStyle/NavigationBindings.swift,
     not this list. -->

| | |
|---|---|
| **Turn the figure** | drag (Magic Mouse) · click-drag (trackpad) |
| **Move the figure** | ⇧-drag (Magic Mouse) · ⇧-click-drag (trackpad) |
| **Zoom** | scroll (Magic Mouse) · pinch (trackpad) · scroll (trackpad) |
| **Thicken the slab** | ⌥-scroll (Magic Mouse) · ⌥-scroll (trackpad) |
| **Move the slab** | ⇧⌥-scroll (Magic Mouse) · ⇧⌥-scroll (trackpad) |
| **Centre on a residue** | double-click it (Magic Mouse) · double-tap it (trackpad) |
| **Roll** | two-finger twist (trackpad) |
| **Next residue** | space (keyboard) |

The app's help page lists the same rows, generated from the same table — so
neither can claim a gesture that does not work. **And since 1.85 the app puts
them on the canvas**: a glass card at the top left of the viewport, two
columns, every gesture and every keyboard shortcut, folded into groups. Two
glyphs in its header choose between a trackpad and a Magic Mouse, because the
app genuinely cannot tell — both send the same precise scroll, which is why
two rows in the table above are still marked as planned rather than shipped.
The card is generated from this table and the menu catalogue, holds no
gesture of its own, and vanishes while a figure is exporting.

---

## 🔭 The multifunction panel

The top of the right-hand column is one panel with six functions behind a row
of tabs. It replaced the script list, which did not go anywhere: it is the
chat tab's content now.

**Everything in all six is clickable, and a click takes the sequence ruler's
own path** — sticks, selection, and `look at`, written as sentences into the
script. So a residue opened from a contact row *is* the same open residue as
one opened from the ruler: clicking it there closes it, undo reaches it, ⌘S
saves it.

### 💬 Chat — ask about the structure, in its own words

<p align="center">
<img src="docs/images/panels/chat.png" alt="The chat tab on 1ATP: the sentences that built the figure, then the question is the DFG in or out, its answer DFG-in, and the source it came from, KLIFS structure 5902." width="300">
</p>

Ask `how many chains are there`, `who deposited this`, `what is the molecular
weight`, `is the DFG in or out`. **Every answer names the source it came
from**, and a question nothing can answer says so rather than guessing. The
same box still takes statements, so it drives the figure as the command bar
does — a line beginning with one of the 27 verbs is a statement, anything
else is a question, and a trailing `?` settles the ambiguity.

*How it works.* An index of citable facts is built from the coordinates, the
deposited header, UniProt, Pfam and KLIFS; each fact carries its source as a
field, so "answer only what you can cite" is enforced by the type rather than
remembered. Questions phrased in words the index has no term for are routed
by **Apple's on-device Foundation Models**, which is shown the index's *keys*
and never its values: it chooses which stored fact answers, and never writes
an answer. Naming what each key means took paraphrase routing from one in
four to four in four.

### 📐 Ramachandran — φ/ψ for every residue, clickable

<p align="center">
<img src="docs/images/panels/rama.png" alt="The Ramachandran tab on 1ATP: 352 residues, 294 favoured, four outliers in red, with the caption naming the regions as published broad boundaries rather than MolProbity contours." width="300">
</p>

Clicking a point selects that residue and takes the view to it. Outliers are
marked by shape and luminance as well as hue, because about 8% of men have
red–green colour vision deficiency and an outlier nobody can see is the one
finding the plot exists for.

*How it works.* Dihedrals computed from the coordinates; the regions are the
**published broad φ/ψ boundaries, not MolProbity's smoothed contours**, and
the caption says so — a reader who took these for MolProbity would report an
outlier count nobody else could reproduce. An NMR ensemble puts a point per
residue *per model*, and the caption counts points rather than calling them
residues.

### 🔲 Matrix — predicted aligned error, or fit to density

<p align="center">
<img src="docs/images/panels/matrix.png" alt="The matrix tab on AlphaFold's P69905, haemoglobin alpha: a 142 by 142 predicted aligned error heatmap, dark along the diagonal where the model is most confident." width="300">
</p>

For a predicted model, AlphaFold's **PAE matrix**: for every ordered pair of
residues, how far one would sit from its true position if the structure were
aligned on the other. Dark is confident. For a deposited structure, **RSRZ
per residue** with the wwPDB's own outlier threshold drawn and the worst
residues listed and clickable.

*How it works.* The PAE comes from **AlphaFold DB**'s
`*_predicted_aligned_error_v6.json`; the RSRZ from the **wwPDB validation
report**, because PDBe's API gives RSRZ as an outlier *flag* and not a value.
Which is fetched is decided by the structure's own method. A cryo-EM or NMR
entry has neither, since an RSRZ measures fit to a density from diffraction,
and the tab says exactly that instead of drawing an empty plot.

### 📄 PDB header — what the depositors said

<p align="center">
<img src="docs/images/panels/header.png" alt="The header tab on 1ATP: title, entry, method, resolution, R-work with the missing R-free named, dates, classification, keywords, depositors and the primary citation." width="300">
</p>

Title, entry, method, resolution, R-factors, dates, classification, keywords,
depositors and the primary citation, laid out and selectable.

*How it works.* Read from the mmCIF header categories as the file states
them. R-work is reported even where there is no R-free — a pre-1995 entry has
none, and that absence dates the refinement and says the model was never
tested against held-out reflections, which is worth knowing rather than
hiding.

### ⚛️ Ligands — the bound molecule, drawn

<p align="center">
<img src="docs/images/panels/ligand.png" alt="The ligands tab on 1ATP: ATP drawn from its connection table with element-coloured heteroatoms on the panel's glass, and MW 507.2, cLogP -1.63 and TPSA 279.1 beneath it, each naming its published method." width="300">
</p>

The main ligand or cofactor, drawn flat from its connection table, with
molecular weight, cLogP and TPSA under it. Crystallisation additives are
ranked last rather than hidden, and copies of one component are one entry
with a count rather than sixty-three steps through the same sugar.

*How it works.* The connection table is the **Chemical Component
Dictionary**. The depiction is GAWP's own layout — rings placed as regular
polygons, everything hung off them — because a fetched picture is black on
white and has no atoms to click. TPSA is **Ertl 2000**, counting nitrogen and
oxygen, with the sulfur-and-phosphorus variant in brackets; cLogP is
**Wildman–Crippen 1999**, validated against 37 reference compounds. Each
figure names its method, and a molecule the layout cannot draw cleanly is
refused with the reason rather than drawn tangled.

### 🔗 Contacts — every interaction with the ligand

<p align="center">
<img src="docs/images/panels/plip.png" alt="The contacts tab on 1ATP: 29 hydrogen bonds between ATP and the kinase, each row naming both atoms, the distance, and whether the heavy-atom fallback was used." width="300">
</p>

Type, both atoms, the distance, and whether a real hydrogen was available or
the heavy-atom fallback was used. Clicking a row opens both residues.

*How it works.* Computed from the atoms in front of you, never posted to a
web service. Hydrogen bonds use the existing angle test; hydrophobic contacts
and salt bridges follow **PLIP's collapsing rules**, so a residue pair is one
contact rather than one per atom pair. The ligand is always the first column,
decided from the structure rather than from which side the geometry happened
to return.

---

## 🗂 The other margin panels

Below the multifunction panel are three more, each a quarter of the column's
height, each scrolling inside its own quarter.

**A click also frames what it opens.** Clicking a residue — on the molecule,
on the sequence ruler, or on an annotation chip — writes `look at` beside the
selection, so the view zooms and centres on it. That is a sentence in the
script like any other, which is why it survives a save and a reload.

**Annotations**, grouped by source with a live count on every row, so you can
see what each one found without expanding it:

| Source | Needs the network | What it adds |
|---|---|---|
| the structure's own | **no** | disulphides, metal sites, ligand sites, PROSITE motifs, modified residues, chain breaks — found in the coordinates |
| PDB | **no** | the entry's own `SITE` records, which are what the depositors said the site was |
| UniProt | yes | binding and active sites, glycosylation, modified residues, domains, variants |
| Pfam | yes | domain families, through InterPro |
| KLIFS | yes | the 85-position kinase pocket, and whether the structure is DFG-in or out |
| GPCRdb | yes | generic (Ballesteros–Weinstein) numbering and the transmembrane segments |

The first two are complete offline. The four database sources are keyed by an
**accession and never by uploading a sequence or a set of coordinates** — a
PDB id is enough to learn what the protein is, which is the whole reason the
lookup goes through SIFTS. Each says which state it is in: pending, offline,
*(not a kinase)*, *(no UniProt mapping)*. **A source that was never asked is
never reported as a finding.**

Each annotation is placed on *this model's residues*. A UniProt feature is at
a position in the canonical sequence; the residue you click is numbered by the
author of a crystal structure, in a construct that may start at 29 and carry a
fusion partner. Every source is mapped across — except KLIFS, which answers in
author numbering already and must not be mapped twice.

**Interactions**, computed from the atoms in front of you rather than posted to
a web service: hydrogen bonds, hydrophobic contacts, salt bridges, metal
coordination, halogen bonds, water bridges, π-stacking and π-cation. Every
count carries the rule that produced it, because a contact number without its
cutoff is not a measurement.

**The model**, folded on load: the identifier, the experiment, the cell and
space group, what each chain is, and the contents split into ligands,
co-factors, crystallisation chemistry and water — because *"is that a fragment
or a cryoprotectant?"* is a daily question and the file already knows.

---

## ✨ Ray tracing

**Every structure opens ray traced.** The loader writes `with shadows` into
the script, so it is a line you can see, change or delete rather than a
setting hidden in a panel.

It traces while you turn the figure, not only when you let go. A moving
camera cannot average frames together, so each frame of a drag is one
path-traced sample cleaned up by an edge-aware filter guided by the surface
normal and colour of whatever each ray hit first. When the camera stops the
figure keeps refining, to 256 samples, and is then held without being
re-traced: holding a finished picture costs nothing.

Measured on ubiquitin while dragging: **60 frames a second, every frame
traced**, at the full resolution of the window. On a kinase, 60.1.

| | |
|---|---|
| What it draws | atoms, cartoon ribbons, sticks, meshed surfaces |
| While you drag | one sample a frame, filtered, at full resolution |
| When you stop | refines to 256 samples, then holds |
| Exported figures | 64 samples |
| Resolution | all of it, from the first frame of a drag to the last |

**It never drops resolution.** A traced drag renders every pixel, because
stretching a traced image back up turns every edge into a staircase and no
denoiser can mend that: aliasing is missing resolution rather than noise.
Earlier builds fell back to seven tenths when a figure missed the display's
frame, and said so on a line in the corner. Both are gone. What a figure
costs is measured instead: a kinase of 3,070 atoms drawn as a cartoon with
sticks spends 15.5 ms of a 60 Hz display's 16.7 while you turn it, which is
most of the frame and inside it.

### What it will not trace, and says so

Some figures are defined by something the tracer cannot draw. GAWP names
them and draws the figure with the rasteriser instead, rather than quietly
tracing a different picture:

- a transparent selection;
- an assembly or symmetry mates, which are copies of one structure;
- a material other than matte, such as `in toon` or `use the Ink style`;
- a density map contour or slice;
- a raymarched surface, as opposed to a meshed one;
- in the viewport, a second composed structure or an aligned one.

If you asked for shadows and then for one of those in the same breath, the
command line stops and tells you. If the shadows came from the default and
you asked for the other thing afterwards, the later statement wins: the
figure rasters, and the notice line says what could not be traced.

A Mac without ray-tracing hardware rasters and says that too. The script
still reads `with shadows`, so the same file traces on a Mac that can.

## 🔬 What GAWP stands on

GAWP vendors **one** scientific library, RDKit, for the three things below and
nothing else. Everything else — the parsers, the selection engine, the
geometry and the renderer — is its own. The rest of what is listed here is
what GAWP **draws on**: data it fetches by accession, criteria it adopts
rather than invents, and one table it generates at build time. Every DOI below
was resolved and checked against the paper it names.

**RDKit, vendored, for three things.** Reading a SMILES string, laying a
molecular graph out flat, and embedding one in three dimensions. Version
2025.03.6, arm64; 22 dylibs and 8.6 MB, the transitive closure of what the
`CRDKitShim` C++ shim calls, signed and shipped inside the app. BSD 3-clause,
with Boost 1.0 for the Boost libraries it pulls in; both licence files are in
`Vendor/rdkit/`. Nothing is downloaded at build time and nothing is fetched at
run time — a SMILES string you type is read on this machine.

It is there because the parse is the easy half of that job: what a figure
needs is coordinates, and getting a ring system, a stereocentre and a
conformer right is years of other people's work. `Vendor/rdkit/README.md`
records the decision, the measurements behind it, and one thing RDKit did
**not** fix — the crowding on a polyphosphate's 2-D depiction, where its own
placer gives the same 0.73 bond lengths GAWP's does.

A molecule typed as SMILES becomes a `ChemComponent`, which is what GAWP
already draws: the ligand card lays it out, the viewport builds spheres and
sticks from its coordinates, and the selection grammar names its atoms. It is
not a second way of drawing a molecule.

**Databases GAWP fetches from.** All by accession; see *Network, privacy and
the ledger* below.

**The call is the whole request.** `{accession}` is a PDB id, a UniProt
accession or a ligand code, and it is all that is sent — these are `GET`s with
no body, and GAWP makes no `POST` anywhere. Every one is written down here
because a privacy claim you cannot check is a promise rather than a fact; the
egress ledger records each call as it happens.

| Source | What GAWP asks it | The call | Reference |
|---|---|---|---|
| RCSB PDB | coordinates | `files.rcsb.org/download/{accession}.cif` | [10.1093/nar/28.1.235](https://doi.org/10.1093/nar/28.1.235) |
| RCSB Model Server | the same, as BinaryCIF | `models.rcsb.org/{accession}.bcif` | same |
| RCSB CCD | what a ligand code means | `files.rcsb.org/ligands/view/{accession}.cif` | same |
| PDBe SIFTS | residue-level PDB ↔ UniProt mapping, the hop every annotation takes | `www.ebi.ac.uk/pdbe/api/mappings/uniprot/{accession}` | [10.1093/nar/gky1114](https://doi.org/10.1093/nar/gky1114) |
| UniProt | sequence features: sites, domains, modifications, variants | `rest.uniprot.org/uniprotkb/{accession}.json` | [10.1093/nar/gkae1010](https://doi.org/10.1093/nar/gkae1010) |
| Pfam, via InterPro | domain families and their ranges | `www.ebi.ac.uk/interpro/api/entry/pfam/protein/uniprot/{accession}/` | [10.1093/nar/gkaa913](https://doi.org/10.1093/nar/gkaa913) |
| KLIFS | the kinase, and whether it is DFG-in | `klifs.net/api/structures_pdb_list?pdb-codes={accession}` | [10.1093/nar/gkv1082](https://doi.org/10.1093/nar/gkv1082) |
| KLIFS | the 85 pocket positions of that structure | `klifs.net/api/interactions_match_residues?structure_ID={id}` | same |
| GPCRdb | generic numbering and transmembrane segments | `gpcrdb.org/services/residues/{name}/` | [10.1093/nar/gkaa1080](https://doi.org/10.1093/nar/gkaa1080) |
| AlphaFold DB | predicted models, with pLDDT | `alphafold.ebi.ac.uk/files/AF-{accession}-F1-model_v6.cif` | [10.1093/nar/gkab1061](https://doi.org/10.1093/nar/gkab1061) |
| EMDB | electron density maps | `ftp.ebi.ac.uk/pub/databases/emdb/structures/{accession}/map/{accession}.map.gz` | [10.1093/nar/gkad1019](https://doi.org/10.1093/nar/gkad1019) |
| RCSB search | `load` completions, as you type | `search.rcsb.org` | same as RCSB PDB |

Two of those are worth reading twice. **KLIFS costs two calls** — the first
returns a `structure_ID` and the second is keyed by it — and it is the only
source keyed by a **PDB id** rather than an accession. **GPCRdb is keyed by
its own protein name**, which is the UniProt entry name lowercased:
`ADRB2_HUMAN` becomes `adrb2_human`.

**One endpoint is declared and deliberately not called.** `rest.uniprot.org/blast`
would take a *sequence*, which is a different egress class entirely, so it is
in the manifest marked `sequence` and nothing in the app reaches it. A local
search is the intended answer there instead.


**Methods and criteria GAWP implements.** Reimplemented in Swift, with the
published rule stated in the figure rather than buried in the code.

| Method | Where it shows | Reference |
|---|---|---|
| PLIP's interaction criteria | the cutoffs in the interactions panel | [10.1093/nar/gkab294](https://doi.org/10.1093/nar/gkab294) |
| DSSP (Kabsch & Sander) | secondary structure along the sequence row | [10.1002/bip.360221211](https://doi.org/10.1002/bip.360221211) |
| Shrake–Rupley | solvent-accessible surface area | [10.1016/0022-2836(73)90011-9](https://doi.org/10.1016/0022-2836(73)90011-9) |
| Kabsch superposition | `align` and `compare` | [10.1107/S0567739476001873](https://doi.org/10.1107/S0567739476001873) |
| Ramachandran | the φ/ψ plot and its outlier counts | [10.1016/S0022-2836(63)80023-6](https://doi.org/10.1016/S0022-2836(63)80023-6) |
| Marching cubes | density isosurfaces | [10.1145/37401.37422](https://doi.org/10.1145/37401.37422) |
| PROSITE patterns | the sequence motifs in the annotations panel | [10.1093/nar/gks1067](https://doi.org/10.1093/nar/gks1067) |
| Bondi van der Waals radii | sphere and surface radii | [10.1021/j100785a001](https://doi.org/10.1021/j100785a001) |
| Cordero covalent radii | bond inference | [10.1039/b801115j](https://doi.org/10.1039/b801115j) |

**Used at build time, not shipped.**

| Tool | What it does | Reference |
|---|---|---|
| gemmi | generates `SpaceGroupTable.swift` from the IUCr tables — 530 space groups written out by a program rather than by hand | [10.21105/joss.04200](https://doi.org/10.21105/joss.04200) |

**Compared against, not used.** PyMOL, ChimeraX and Mol\* are the tools this
one is measured against: GAWP reads `.pml` and `.cxc` scripts, and the
acceptance checks compare its figures and counts with theirs. CCP4 is the
ecosystem its file formats come from
([10.1107/S2059798319011471](https://doi.org/10.1107/S2059798319011471)).

**Swift packages**, the only code dependencies: `swift-collections`,
`swift-async-algorithms`, and `swift-snapshot-testing` with `swift-custom-dump`
for tests.

---

## 📖 The grammar

Every sentence is **one verb, one thing to act on, and any number of
qualifiers**. The vocabulary is closed and small: if a word is in these tables
it works, and if it is not, the parser says so rather than guessing.

```
verb  [count] noun [filters…]  [modifiers…]
   │       │     │       │            │
   │       │     │       │            └─ as cartoon · in deep blue · by chain
   │       │     │       └────────────── in chain A · within 4 Å of the ligand
   │       │     └────────────────────── the protein · water · residues
   │       └──────────────────────────── the top 5 · the first
   └──────────────────────────────────── show · hide · colour · measure
```

Three rules make it predictable:

1. **Filters are flat.** `water within 4 Å of the ligand in chain A` is a list
   of conditions, never a nested expression, so there are no brackets and no
   precedence to remember.
2. **Every filter starts with its own keyword** — `in`, `of`, `named`,
   `within`, `touching`, `more than`, `with`, `not` — so the parser never has
   to look ahead and neither do you.
3. **The canonical spelling is what gets written.** Type `waters near the lig`
   and the script records `water within 4 Å of the ligand`. The script is the
   figure, so it is kept in one spelling.

### The 27 verbs

Every verb GAWP has. The list is **closed in the sense that matters**: new
abilities become new nouns or new qualifiers, not new verbs. It has grown six
times since Phase 1 — each on a ruling, each recorded in `GRAMMAR.md`'s
decision log — and `clip` on 2026-12-17 is the latest, because a clipping
plane is a property of the camera and no noun could carry it.

| Verb | What it does | Example |
|---|---|---|
| **`load`** | Opens a structure, by accession or path | `load 1ubq` |
| **`load smiles`** | Reads a molecule you type, through RDKit | `load smiles CC(=O)Oc1ccccc1C(=O)O` |
| **`show`** | Draws something, in a style | `show the ligand as sticks` |
| **`hide`** | Stops drawing it | `hide the water` |
| **`clip`** | A slab of depth, centred on what you are looking at | `clip the view to 12 Å` |
| **`colour`** | Colours a selection, flat or by a property | `colour the protein by B-factor` |
| **`select`** | Marks atoms without changing how they look | `select residues within 5 Å of the ATP` |
| **`call`** | Names a selection so you can reuse it | `call that the active site` |
| **`count`** | Answers a number | `count the waters near the ligand` |
| **`measure`** | Measures geometry, and freezes the criteria | `measure the distance between the ATP and Lys72` |
| **`compute`** | Derives something: a surface, hydrogens, a map | `compute a surface` |
| **`mutate`** | Replaces a residue at measured geometry | `mutate residue 45 of chain A to alanine` |
| **`align`** | Superposes one structure on another | `align the mutant to wild type` |
| **`unalign`** | Puts it back where it was deposited | `unalign the mutant` |
| **`compare`** | Reports what differs between two | `compare the mutant with wild type` |
| **`label`** | Writes text on the figure | `label the ligand with its name` |
| **`annotate`** | Attaches a note that travels with the script | `annotate chain A as the kinase domain` |
| **`use`** | Applies a saved style sheet | `use the Nature style` |
| **`look at`** | Frames something, or points down an axis | `look at the binding site` · `look along the z axis` |
| **`turn`** | Rotates the view by an angle | `turn the view 90 degrees about y` |
| **`pan`** | Slides the view. Typed as `pan left`; the script records where the camera ended, because a relative step cannot reproduce a figure | `pan the view to 10 0 0` |
| **`zoom`** | Moves in or out | `zoom in` |
| **`spin`** | Turns continuously, for a presentation | `spin the view` |
| **`slice`** | Cuts a plane through a map or a surface | `slice the map through ATP` |
| **`sharpen`** | Sharpens or blurs a map | `sharpen the map by 30 Å²` |
| **`export`** | Writes the figure or the coordinates out | `export at 1200x900 as pdf` |
| **`save`** | Writes the script | `save the session` |
| **`re-resolve`** | Updates a frozen term against the structure as it is now | `re-resolve the cofactor` |

### The nouns

| Group | Words | Example |
|---|---|---|
| **Polymer** | `the protein`, `the nucleic acid`, `the DNA`, `the RNA` | `colour the protein by chain` |
| **Parts** | `atoms`, `residues`, `chains`, `sidechains`, `the backbone` | `show sidechains as sticks` |
| **Structure** | `helices`, `sheets`, `strands`, `loops` | `colour helices in red` |
| **Not polymer** | `the ligand`, `the water`, `the solvent`, `metals`, `the ions`, `hydrogens`, `heteroatoms` | `hide heteroatoms` |
| **Chemistry of the parts** | `the bases`, `the sugars`, `the glycans`, `the lipids` | `show the bases as sticks` |
| **Resolved for you** | `the cofactor`, `the pocket`, `the active site`, `the binding site`, `the interface` | `show the binding site as sticks` |
| **Found by geometry** | `the disulfides`, `the N terminus`, `the C terminus` | `show the disulfides as sticks` |
| **Crystal** | `the symmetry mates`, `the crystal contacts` | `show the symmetry mates within 5 Å` |
| **Maps** | `the map`, `the difference map`, `the electron density` | `show the map at 1.5 sigma` |
| **Ensembles** | `models`, `frames`, `predictions`, `structures`, `seeds` | `show models 1 to 5` |
| **Chrome** | `the view`, `the background`, `the session`, `the Ramachandran` | `colour the background in white` |
| **Pronouns** | `it`, `that`, `them`, `these`, `those` | `colour it by element` |
| **A residue by name** | `Asp184`, `ASP184`, `D184` | `select D184` |

`D184` is Asp184, the way a paper writes it, not residue 184 of chain D —
a chain is `chain D` when it is meant. Where a letter can mean several
components the standard residue is tried first and the modified forms after,
so `K72` is LYS72 in a structure that has one and the methylated lysine in a
structure that has that instead.

### The qualifiers

| Kind | Words | Example |
|---|---|---|
| **Styles** | `cartoon`, `ribbon`, `tube`, `worm`, `trace`, `spheres`, `sticks`, `lines`, `ball and stick`, `dots`, `surface`, `mesh`, `volume`, `slice` | `show the protein as cartoon` |
| **Filters** | `in`, `of`, `named`, `within … of`, `within … Å`, `touching`, `more than … from`, `with`, `not`, `at frame`, `at model`, `present in`, `missing from`, `that moved` | `select residues within 4 Å of the ATP` |
| **Properties** | `B-factor`, `occupancy`, `pLDDT`, `PAE`, `conservation`, `charge`, `element`, `chain`, `secondary structure`, `depth`, `flexibility`, `hydrophobicity`, `RMSF`, `RMSD`, `local resolution`, `RSCC` | `colour the protein by pLDDT` |
| **Residue flags** | `hydrophobic`, `polar`, `charged`, `acidic`, `basic`, `aromatic`, `aliphatic`, `small`, `tiny`, `buried`, `exposed`, `flexible`, `rigid`, `conserved`, `variable`, `mutated`, `moved`, `clashing`, `observed`, `engineered`, `phosphorylated`, `glycosylated` | `colour the hydrophobic residues in orange` |
| **Colours** | 12 hues — `red` `orange` `yellow` `lime` `green` `teal` `cyan` `blue` `indigo` `violet` `magenta` `pink` — each with `pale`, `light`, `deep`, `dark`, plus `white`, `black`, `grey` | `colour chain A in deep blue` |
| **Decorations** | `with shadows`, `with outlines`, `with labels`, `with hydrogens`, `with sidechains`, `with ambient occlusion`, `with hatching`, `with arrows`, `with contacts`, `with clashes` | `show the protein as cartoon with shadows` |
| **Measurements** | `distance`, `angle`, `dihedral`, `phi`, `psi`, `omega`, `chi1`–`chi4`, `hydrogen bonds`, `contacts`, `clashes`, `buried area`, `radius of gyration`, `centre of mass`, `rmsd` | `measure chi1 of residue 45 of chain A` |
| **Ranking** | `the top`, `the best`, `the worst`, `the first`, `the last` | `colour the top 10 residues by B-factor in red` |

### How well does it understand you?

Against a 323-sentence corpus written by somebody who had not seen the
grammar — the sentences a structural biologist would actually type:

| | | |
|---|---|---|
| **understood** | **96.9%** | the parser accepts it |
| &nbsp;&nbsp;· of those, a selection resolved | 228 | it found atoms in a real structure |
| &nbsp;&nbsp;· of those, the figure changed | 65 | it was rendered, and printed something the same figure without it did not |
| &nbsp;&nbsp;· of those, **executed and did nothing** | **0** | six on the day the check was written; all six fixed |
| &nbsp;&nbsp;· of those, not checkable here | 20 | each with its reason in the harness output, and a control where the reason is "no-op" |
| **refused** | 1.9% | not understood, so it goes to the model and comes back as a suggestion |
| **dead** | **1.2%** | parses but selects nothing in any structure |
| **silently wrong** | **0** | — |

**`colour the helices red and the sheets yellow`** is two statements, so it
lives beside `show only` in the command layer: the command bar expands it
into two colourings, and a script file is told to write both. On 1UBQ the
helices line colours 118 atoms and the sheets line a further 217.

**`from N to C terminus` is the rainbow** — established from
`ColourScheme.byRainbow`, which ramps residue ordinal from a chain's first
residue to its last. The reverse, `from C to N`, keeps its refusal: GAWP has
no reversed ramp, and handing back the forward one would colour the figure
the opposite way from the sentence.

**`the ligand and nearby residues`** — the commonest figure in structural
biology — was refused with *Expected end of statement, found "and"*. `nearby`
takes its referent from the conjunct in front of it, so the word means
nothing on its own and the bare `show nearby residues` is still left to
refuse. 3.98% of pixels change against the ligand alone.

**PyMOL sets transparency per representation** — `cartoon_transparency`,
`sphere_transparency`, `stick_transparency` — and GAWP's target spelling for
every one of them already parsed, so only the setting's own phrasing was
missing. `set cartoon transparency to 0.5` is byte-identical to `show the
cartoon, 50% transparent`, and changes 19.27% of the pixels.

**`around` is a distance now**, which took a rule rather than a table line:
the word already names an axis (`spin the protein around x`) and a carve's
own operand. The rule excludes camera verbs, carves and maps — and with the
camera exclusion removed, `roll the protein around x` becomes `spin the
protein within 5 Å of x`, nonsense that parses, which is what the word was
held back from for a month.

**`close 1ubq` hides it**, because GAWP has no unload by design — a script
has to regenerate its figure from the file it names, so `remove` and `delete`
have meant `hide` since 2026-11-26 and `close` is the same request. `start
over` stays refused for the same reason read the other way: the statements
ARE the session, so starting over means emptying the script, which no
statement can say.

**A structure the user named was silently dropped.** `Canon` turned `load the
map` into `show the map` by re-parsing a literal string, discarding every
modifier — so `load the density for 1atp` lost the accession while `show the
density for 1atp` kept it. Two spellings of one request disagreed about
whether the structure mattered. Only the verb was ever wrong, so only the
verb changes now.

**"The selection" was not a noun in this language**, though it is how people
refer to what they just selected — GAWP knew only `that` and `those`. One
missing word blocked three corpus sentences, and `clear the selection` turned
out to be `select nothing`, which `deselect` has meant all along.

**You could save a view and never get it back.** `save the view as front`
has recorded a named camera since `ViewStatements` was written and `use the
front view` restores it — but `restore` was not a word GAWP knew, and it is
the one most people reach for. `restore`, `recall` and the reversed `restore
the view front` all resolve now. And `flip it over` is a half turn: `it` is
the only object `turn`, `rotate`, `pan` and `clip` take, so the pronoun can
mean nothing else.

**`with` takes a list.** `show the protein with outlines and labels` is the
English; only `with outlines with labels` — the repeated preposition nobody
types — had ever parsed. The canonical form is still that one, so the list
teaches nothing downstream a new shape.

**`add shadows` and `turn on outlines` work**, because the rule that handles
them had been written and never called — four corpus sentences were refused
by code that was reached from nowhere. Under Marc's default-not-refusal
ruling the object is everything, and the script records that a specific one
was not named.

**A comma joins noun phrases**, so `select residues named ASP, GLU and HIS`
works — it used to answer *"Expected a transparency percentage, found GLU"*,
naming a clause the user had not typed. Nothing distributes a head: a bare
residue code is itself a noun phrase, so the conjunction was only ever
joining phrases parsed on their own, and the comma needed to join them too.
Measured against its parts on 1ATP — ASP draws 85 non-carbon atoms, GLU 96,
HIS 36, and the list draws 217.

**A question is a measurement.** `what is the distance between A and B` is
`measure the distance between A and B`, the same shape `how many residues are
there` has had all along — and only in front of a real measurement kind, so
`what is the ligand` stays refused.

**Nineteen more spellings whose only missing word was the verb** went in on
2026-12-19, taking understood past 90%. `white background`, `bg_color white`
and seven other spellings are `colour the background in white`; `rainbow`,
`b-factor` and `hydrophobicity` alone are colourings; `make the surface 50%
transparent` and `set the transparency to 0.5` are the figure they describe.
Each rewrites to the form that already worked, so the script records one
spelling whichever was typed.

The background rule only REORDERS, and the real colour clause decides —
writing a second colour list beside `matchColour` is the defect twice fixed
that morning. It makes the refusals better too: `background shadows` comes
back *nothing in this structure is called 'shadows'* rather than
*"background" is not one of the 27 verbs*.

**`show hydrogen bonds` is the measurement**, and so is every other
two-sided kind. That rule held seven hand-written spellings covering three
kinds, so `show hydrogen bonds` was refused by name while `show salt
bridges` parsed as a show of a thing *called* "salt bridges". It reads
`Vocab.measureKinds` now, filtered by the same function the `measure`
default uses, so a kind added to the vocabulary reaches both at once.

Without named sides it takes the whole structure and says so, which retired
the refusal entirely — its message said GAWP "will not choose" the two
sides, and Marc's ruling chose them.

**`zoom in` works in a script file now**, which is the last of Marc's five
rulings and the one that needed a new sentence rather than a new spelling.
GAWP's camera statements are absolute on purpose — a figure's script has to
reproduce the figure — and that principle has one clause which is false of a
script: *"a relative step only means something if you know where the camera
already was"*. In a script you do know, because everything above the line
runs first. So `zoom in` canonicalises to `zoom the view by 0.8` — a
definite factor, recorded in the script, which replays exactly. `zoom in a
bit` is a tenth rather than a fifth, and `zoom out` is ×1.25, the exact
inverse, so in and out cancel rather than drifting to 0.96.

**`pan left` did not come with it.** A zoom has a defensible default and a
direction does not: "left" needs a number of ångströms nobody has chosen.

**Three verbs the parser already half-knew went in on 2026-12-19**, taking
understood to 88.2%: `render the ligand as sticks`, `view the ligand`, and
`find` — which is a measurement or a selection depending on what follows,
decided by the grammar's own list of measurement kinds rather than by a
second list.

**That list was missing the eight PLIP kinds.** `MeasureKind` has
implemented them since 2026-12-12 and `measure salt bridges between X and
Y` has drawn the whole time, but `Vocab.measureKinds` never listed them —
and it feeds the on-device translator's prompt, autocomplete and the
constrained-decoding mask. So `gawp-cli allowed measure` offered 440
continuations and not one of `interactions`, `salt bridges`, `water
bridges`, `halogen bonds` or `metal coordination`: the kinds existed and
nothing could lead anyone to them.

**Marc ruled on five more the same day**, taking understood to 86.4% and
refused to 13.0%: `bound to X` is `touching X` always, the bare `at the
interface` filter is the biological one, `turn the protein blue` colours
it, and `make it publication quality` names an export preset. The zoom step
size was the fifth and is deliberately not built yet — `by N` on `look at`
currently reaches the modifier meant for `sharpen by −50 Å²`, so a factor
would parse and draw nothing, which is the silent-statement shape this
whole band exists to stop.

**And the ruling's own third part was not being delivered.** A default, a
canonical form that records it, and the user being told — the third shipped
as a field read by nothing but its test file, so six defaults were supplied
on every path and no user could see one. Four consumers print it now, the
script path with line numbers.

**Three spellings came out of the refused band on 2026-12-18**, taking
understood from 84.2% to 85.1%: `surrounding X` and `interacting with X`,
and the relative clause `residues that contact X`. None is a new
capability — each reaches a filter GAWP has had since 2026-11-26, and the
canonical form is unchanged, so a figure's script still records one
spelling per meaning.

**`around` was NOT added, and the suite is the reason it stays out.** It
already names an axis in `spin the protein around x` and a decoration's
operand in `with 2 Å carve around the ligand`; a table line for it turns
the first into `spin the protein within 5 Å of x`, which parses and is
nonsense. That attempt and its revert are recorded in the parser, and a
test now asserts the refusal so the next person to reach for the word
finds the reason rather than repeating the experiment.

**THE SIX WERE REAL, AND THEY WERE FIXED THE DAY THEY WERE FOUND.**
`zoom` and `orient` (both `look at` with nothing to look at), `rotate 180
degrees` (no axis, while `turn y 90` worked), `save the session`, `save the
structure as a PDB file`, and `mutate residue 45 to alanine`. Each was
confirmed by hand, not inferred from the count. The last was the worst of
them: a figure records its own script so it can be regenerated, so a script
saying `mutate residue 45 to tryptophan` produced a **wild-type figure
carrying a provenance record that claimed a mutant**. Proved by rendering
wild type twice and the mutant once — the only difference was 29 bytes for
`alanine` and 32 for `tryptophan`, exactly the length of the statement text
stored in the file. **The same control is how the repair was proved:** wild
type still renders identically twice at 433,903 bytes, while alanine now
gives 432,735 — 1,168 smaller, because the atoms are gone — and tryptophan
542,690, because its ring is not.

**Five of the six now WORK rather than refusing, which is Marc's ruling of
2026-12-18** (`default-not-refusal`): a sentence that leaves out something
the field already agrees on should be obeyed and told what was assumed. So
`rotate 180 degrees` turns about y and says the axis was not named, `zoom`
and `orient` frame the whole structure, and the two saves take their
filename from the figure's own. What makes a default safe is that **the
canonical form records it** — the script a figure carries says `turn the
view 180 degrees about y`, so it replays exactly and a reader sees which
axis turned. Refusing would have taught the user nothing and cost the
coverage figure three tenths of a point; this kept it at 84.2% and fixed
all six.

The row above them is not a different reading of the same thing. **"Silently
wrong: 0" is true of what it measures** — a SELECTION that reports success
having matched no atoms — and these six are non-selection verbs that do
nothing at all. Two bands, two definitions, and the second one existed for
one day before it found six.

**THE CHECK IS DIFFERENTIAL, which is what stops it passing vacuously.**
Every render prints `wrote <file>`, so a list of hopeful prefixes to grep
for would have "verified" all seventy. Instead the same script is rendered
without the sentence and with it, and the sentence has to produce a line
the baseline did not. Run with the `count` repair of that morning backed
out, the band goes from six to eight and names both count sentences —
including one no hand-probe had tried.

**THE SECOND ROW IS THE HONEST ONE, and it used to be missing.** The
harness resolves a selection against a real structure and counts the atoms
— so it can tell `select the disulfides` from a line that quietly matches
nothing. That check only works on the five verbs whose object IS a
selection: `select`, `show`, `hide`, `colour` and `label`. A `measure`, a
camera move, a map load or a session command selects no atoms by its
nature, so for 70 of the 272 the harness asked whether the sentence PARSED
and nothing more. Those 70 are mostly camera (26), export (16), measure
(8), compute (5) and load (4).

This row says so because the alternative is a figure that reads as more
than it is. The table used to describe the understood band as "the parser
accepts it and it does what it says", and for a quarter of it that second
clause was not being tested. Closing the gap means a behavioural check per
verb — a measurement that returns a number, a camera that moves, a file
that arrives — which is real work; naming its size is the first step, and
it is the reason this project reports a band for "silently wrong" at all.

**One sentence moved out and back on 2026-12-18, which is worth a line.**
`color by heteroatom` used to parse and colour nothing — `heteroatom` was
not a colouring GAWP drew, and the open `by` slot wrote the line into the
script and moved on. It was being counted *understood* while the figure
ignored it, which is the one thing this table exists to rule out. Closing
that slot refused it honestly and the figure fell to 83.9%; making it a
real colouring brought it back. The number is the same as it was and now
means what it says.

**And two sentences moved the other way on 2026-12-24, which is the whole
point of measuring.** `invert the selection` and
`expand the selection by 4 Å` used to resolve here, because the words
`the selection` were read as
the pronoun `that` and so followed whatever had last been mentioned. They
name what you SELECTED now, and a sentence standing on its own in this
corpus has selected nothing — so both fell from *resolved* into the dead
band, which is why *understood* reads 96.9% where it read 97.5%. The
behaviour improved and the figure went down. That direction is the one to
trust: a metric that counts acceptances rewards accepting a sentence
without making it work, and this project would rather publish the smaller
true number.

The last row is the one that matters. **Nothing in the dead band is silent:**
in all four cases GAWP says what it did not do, in terms that are true of the
structure in front of you. A viewer that quietly selects nothing produces an
empty figure and no reason; this one tells you, every time.

**How it got there.** The 323 sentences were run through the real parser
against every committed structure, and each one was put in one of those four
bands by what it actually did — not by whether it looked plausible. Then every
sentence in the dead band was read, and the cause fixed: usually a noun the
grammar knew and the selector did not, or a refusal that was true but useless
("nothing in this structure is called 'the unit cell'" — about a crystal
structure that plainly has one). The cell was the third such case and it is
drawn now, as twelve edges from the six numbers its refusal used to print
back at the reader; the band fell from three sentences to two on
2026-12-13.

**The numbers above are re-measured by the gate, not remembered.** This
paragraph used to promise exactly that, and nothing kept the promise: the
harness existed, `scripts/ci.sh` never called it, and the figures sat here for
twelve days while the parser changed under them. `ci.sh` now runs
`scripts/language-coverage.sh` on every build, and refuses the build if the
four numbers, the corpus size, or the count of dead sentences spelled out
above disagree with what the harness has just measured. If you are reading
this, they agreed.

---

## 🚀 Building it

Requires macOS 26 or later, Swift 6 and the full Xcode toolchain (swift-testing
macros need it; `scripts/ci.sh` sets `DEVELOPER_DIR` rather than changing
system state).

```bash
scripts/bundle.sh                 # build/GAWP.app, signed, sandboxed
open build/GAWP.app
```

Four ways in: **drop** a structure on the viewport, **⌘O**, double-click a
`.cif`, `.mmcif` or `.bcif` in the Finder, or type `load 1ubq`. An accession
is resolved from the bundle, then the cache, then the PDB or AlphaFold DB in
that order, so the reference structures open with the network off.

Drag orbits, ⇧-drag pans, the wheel or a pinch zooms, and a control on the
right of the viewport zooms for anyone without a scrolling mouse: its two
buttons step, and dragging it scrubs. A click opens the residue under it. Every
one of those writes the sentence it means, so the script is still the whole of
the figure after an hour of mousing. ⌘E exports at the journal preset's pixel width rather than the
screen's, because a screen is about 110 dpi and a journal wants 300.

### Without a window

```bash
swift build -c release

.build/release/gawp-cli canon "h wat >5 of lig"
#   → hide the water more than 5 Å from the ligand

.build/release/gawp-cli count 1atp.cif "the waters near the ligand"
#   → 8 waters in 2 chains (8 atoms)

.build/release/gawp-cli write 1atp.cif "the ligand" ligand.pdb
#   → wrote ligand.pdb — 31 atom(s) of 3070, pdb

.build/release/gawp-cli mutate 1crn.cif 22 A tryptophan
#   → PRO22 of chain A → TRP · chi -65°, 94° (the commonest rotamer)

.build/release/gawp-cli run figure3.gawp --export nature-single
#   → 89 mm · 300 dpi · 1051 px, white figure ground, hybrid vector/raster,
#     legible-type check, provenance regenerable

.build/release/gawp-cli fetch rcsb 1ubq            # through the audited path
.build/release/gawp-cli fetch rcsb 4hhb --air-gap  # refused, and logged
```

```bash
.build/release/gawp-cli run figure.gawp --export nature-single \
    --out check.png --simulate deuteranopia
#   → the figure as a red-green colour-blind reader sees it. About 8% of men
#     have red-green CVD. The file is a CHECK, not the figure, and says so.
```

### 🎨 Style sheets

A named, versioned look, so every panel in a paper matches:

```json
{ "id": "elora.house", "name": "Elora", "version": "1.0",
  "publisher": "Elora Therapeutics",
  "statements": ["show the protein as cartoon",
                 "colour the protein by chain"] }
```

Put it in `styles/`, then write `use the Elora style`. The sheet's statements
are printed as they are applied, and its name and version go into the figure's
provenance: two panels made six months apart under one name are not necessarily
the same look.

Four sheets ship with GAWP, one per stylisation stage, because a stage with one
style on it is an effect and four is an idiom:

| | `use the … style` | the stage under it |
|---|---|---|
| **Ink** | the pen | lightness as line density (`with hatching`) |
| **Press** | the press | lightness as dot area (`with halftone`) |
| **Cut** | paper | lightness in bands (`with flat colour`) |
| **Wash** | water | lightness softened (`with a wash`) |

All four re-express one quantity and **none of them touches colour**, so a
figure coloured by chain is still coloured by chain under any of them and its
legend still means what it says. A sheet may use `show`, `colour` and `label`
only: it changes how a figure looks and never what it shows, because a house
style that quietly hid waters would remove content from every figure in a paper
while looking like a choice about appearance.

---

## 📐 The three ideas that shape everything else

**1. The language is English that parses like code.** Every terminal is an
English word, so `show the protein as cartoon in light grey, 60% transparent`
is both what a user types and what the parser consumes. There is no separate
script syntax to learn, and a figure is a text file that diffs in git.

**2. The model proposes and the grammar disposes.** Canonical English parses
with no model at all. Anything else goes to the on-device Foundation model,
whose answer is checked by the real parser and offered for you to accept, so
the model chooses *what* and the grammar guarantees *that it is valid*. A vague
term like "the cofactor" is resolved against a published list and **frozen**
into the script with a stamp, never recalled from model weights.

**3. Nothing changes without a script line.** Every gesture, every panel, every
menu item compiles to a statement you can read, edit and re-run. There is no
invisible state, which is what makes a figure reproducible a year later, and
what makes undo exactly "remove the last line and replay the rest".

---

## 📋 Layout

| Path | What is in it |
|------|---------------|
| `Sources/GAWPGrammar` | Lexer, parser, canonicaliser, freeze machinery, decoding automaton |
| `Sources/GAWPData` | mmCIF/BinaryCIF reader, selection engine, mutation, connectors, egress ledger |
| `Sources/GAWPRender` | Analytic impostors, sparse SDF, progressive accumulation, path tracer |
| `Sources/GAWPStyle` | Materials, export, annotation ribbon, provenance, planner |
| `Sources/GAWPApp` | The macOS app: viewport, command layer, sequence panel, script margin |
| `Sources/GAWPMigrate` | `.pml` script reader, for scripts brought from elsewhere |
| `Sources/gawp-cli` | Headless driver for all of the above |
| `fixtures/` | Committed structures and scripts: tests never touch the network |

The specs are the source of truth and each carries its own decision log:
`GRAMMAR.md`, `RENDERER.md`, `STYLE.md`, `ANNOTATION.md`, `DATASOURCES.md`,
`SYMMETRY_MAPS.md`, `INTERFACE.md`. `BUILD.md` governs the build;
`BENCHMARKS.md` records every measurement, including the ones that went wrong.

---

## ♿ Accessibility

About **one man in twelve** has red–green colour vision deficiency. The
red/green apo-holo figure is a convention of the field, and it is illegible
to them. The author cannot tell, because the colours look right to the
author.

GAWP treats that as a property of the figure rather than a footnote.

**You can look through the other eye, and say so in the script.**

| statement | what it simulates |
|---|---|
| `use protanopia vision` | protanopia (red-blind) |
| `use deuteranopia vision` | deuteranopia (green-blind) |
| `use tritanopia vision` | tritanopia (blue-blind) |
| `use normal vision` | normal vision — the lens off |

The viewport redraws as that reader sees it, and because it is a statement
it is part of the script — it saves, replays and exports like any other
line, so a figure can record that it was checked and a collaborator can
re-run the check by replaying it. From the command line, `--simulate
deuteranopia` does the same to an exported file.

The transform is Viénot–Brettel–Mollon — to LMS, collapse the missing cone's
response onto the plane the other two span, back again — which is what
Coblis, Sim Daltonism and Color Oracle use, so a figure checked here and a
figure checked by a reviewer's tool agree. It is applied in **linear light**,
the step most implementations skip; doing it on gamma-encoded values gives
colours that are too dark and too saturated, and would flatter a figure that
is worse than it looks.

**Meaning is never carried by hue alone where it can be avoided.** How far to
trust a model is drawn as texture — *one texture per flag, and no colours*:

| what it is | how it draws |
|---|---|
| not modelled, zero occupancy, sidechain not modelled | ghosted |
| alternate conformation | hatched |
| engineered mutation, fusion partner | outlined |
| crystallisation additive, expression tag | dotted |

A texture survives any colour vision, and it survives a greyscale print.

**Every colouring carries a key.** A figure coloured by a property prints its
legend and its scale, because a coloured figure without one cannot be read —
and a flat-coloured figure under a property legend is the same fault
inverted, so GAWP drops the legend rather than leave a false one standing.

Chain colours are chosen the same way: successive chains are placed far apart
on the hue wheel rather than walked around it, and they take the saturated
step of the palette rather than the palest. Both were bugs this project
shipped and fixed — pale pink beside pale mint on a white page is two chains
nobody can tell apart.

**And the validation figure does not use red against green.** Real-space
correlation — `colour the protein by RSCC`, the figure a reviewer asks for —
is conventionally drawn red through yellow to green, which is exactly the
pairing one man in twelve cannot separate, on the one figure whose entire
purpose is to show *where* the questionable residues are. GAWP draws it as a
sequential ramp that is monotonic in lightness, with a hard mark on the key
at the 0.8 line the field reads it against, so it survives colour-blind
vision and a greyscale print and still says where the line falls. The
threshold on the key and the one `select residues well supported by density`
uses are the same number, read from the same place.


**And every one of them has a key, which is checked against the menu bar macOS
actually built.**

A keyboard map is an accessibility feature before it is a convenience: it is
how the app is used without a trackpad. GAWP's full map is below, and it is not
a hand-written list — `scripts/menu-check.sh` runs the app with `--dumpmenus`,
walks `NSApp.mainMenu`, and fails the gate if this table and the real menu bar
disagree in either direction. A shortcut added without a row here fails, and a
row here that the app does not build fails.

That check exists because the opposite happened twice. ⌘0 was once bound to two
items, and the catalogue once declared ⌘A for Select All while AppKit built
that item with no key at all — the Edit menu's own Select All holds ⌘A, and
**SwiftUI drops the loser silently**, leaving the menu printing a key that does
nothing.

<!-- MENU-CHECK: the table below is verified against --dumpmenus. -->

| keys | menu | what it does |
|---|---|---|
| `⌘O` | File | Open Structure… |
| `⌘S` | File | Save Session… |
| `⌘E` | File | Export Figure… |
| `⌘Z` | Edit | Undo |
| `⇧⌘Z` | Edit | Redo |
| `⌘X` | Edit | Cut |
| `⌘C` | Edit | Copy |
| `⌘V` | Edit | Paste |
| `⌘A` | Edit | Select All |
| `⌘0` | View | Look at Everything |
| `⇧⌘0` | View | Look at the Ligand |
| `⌘J` | View | Look at Selection |
| `⌥⌘I` | View | Show or Hide Script |
| `⌥⌘B` | View | Show or Hide Sequence |
| `⇧⌘F` | View | Focus Mode |
| `⌥⌘F` | View | Find Residue or Motif… |
| `⌘]` | View | Zoom In |
| `⌘[` | View | Zoom Out |
| `⌥⌘0` | View | Fit Chain |
| `⇧⌘A` | Select | Select None |
| `⌥⌘1` | Show | Cartoon |
| `⌥⌘2` | Show | Ribbon |
| `⌥⌘3` | Show | Sticks |
| `⌥⌘4` | Show | Spheres |
| `⌥⌘5` | Show | Surface |
| `⌥⌘6` | Show | Lines |
| `⌘1` | Workspace | Canvas |
| `⌘2` | Workspace | Script |
| `⌘3` | Workspace | Timeline |
| `⌘4` | Workspace | Sheet |

macOS adds its own items to the application and Window menus — Hide, Quit,
Minimize, Dictation, Emoji & Symbols — and those are not listed here because
GAWP does not choose them.

**One GAWP item in the Window menu has no key, and it is here because App
Review found it missing.** Build 1.79 was rejected under Guideline 4 (Design)
on 21 December 2026: *"when the user closes the main application window there
is no menu item to re-open it."* It was true. GAWP had replaced SwiftUI's
File › New Window with Open Structure — correctly, since there is no empty
document to make — and nothing put a way back, so the red button left the app
running with every menu present and no canvas to act on. **Window › GAWP
Window** reopens it, the Dock icon does too, and `menu-check.sh` now asserts
that item is in the bar. None of the three checks above could have caught it:
all of them see only items that carry a shortcut, and the one that was missing
had none to miss.

## 🔒 Network, privacy and the ledger

**Tests never touch the network.** Fixtures are committed, and connector tests
run against recorded responses whose request-to-file mapping is derived from
the manifests, so a manifest that changed stops resolving instead of passing
against a stale table. The one live path, `gawp-cli fetch`, is a command, not a
test.

**Nothing leaves the machine without the ledger seeing it.** Egress is
classified (`local`, `accession`, `metadata`, `sequence`, `coordinates`),
standing consent for sequence or coordinates is dropped at construction rather
than trusted, and the User-Agent is fixed with no setter: your name, your
address and your file names never appear in an outbound request. A cache hit
logs `local` at 0 bytes; air-gap mode logs `blockedByAirGap` and exits
non-zero.

The app is sandboxed and carries `com.apple.security.network.client`, which is
a client entitlement and not a server one: GAWP can make requests and cannot
accept them. It reaches exactly four hosts, each named in `DATASOURCES.md`
with its licence, and it looks in the bundle and then the cache before it
reaches any of them, so a reference structure costs no request at all.

```bash
scripts/ci.sh                 # build, the whole suite, the acceptance checks
GAWP_SKIP_PERF=1 swift test   # skips the GPU timing tests, which need the GPU
```

---

## 📄 Licence

MIT. GAWP uses no proprietary code, so the source is open with no condition
beyond keeping the notice: see [LICENSE](LICENSE).

---

## 👤 Author

**Marc C. Deller, D.Phil.**  
Structural biologist & drug discovery scientist  

<table>
<tr>
<td>🌐</td><td><a href="https://marcdeller.com" target="_blank" rel="noopener noreferrer">marcdeller.com</a></td>
<td>✉️</td><td><a href="mailto:marc@marcdeller.com">marc@marcdeller.com</a></td>
<td>🐙</td><td><a href="https://github.com/bellcheddar/GAWP" target="_blank" rel="noopener noreferrer">github.com/bellcheddar/GAWP</a></td>
</tr>
</table>

<table>
<tr>
<td>🧪</td><td><a href="https://structural-biology.com" target="_blank" rel="noopener noreferrer">structural-biology.com</a></td>
<td>🚀</td><td><a href="https://mdeller.com" target="_blank" rel="noopener noreferrer">mdeller.com</a></td>
</tr>
</table>
