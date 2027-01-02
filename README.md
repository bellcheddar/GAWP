# 🧬 GAWP

> **A molecular viewer you drive in plain English. No command language to learn.**

![swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white) ![platform](https://img.shields.io/badge/macOS-26%2B-000000?logo=apple&logoColor=white) ![metal](https://img.shields.io/badge/renderer-Metal-1C244B) ![language](https://img.shields.io/badge/32%20verbs-plain%20English-467FF7) ![model](https://img.shields.io/badge/on--device-Apple%20Foundation%20Models-9b51e0?logo=apple&logoColor=white) ![network](https://img.shields.io/badge/egress-classified%20%C2%B7%20ledgered-00897B) ![tests](https://img.shields.io/badge/tests-4%2C241%20green-00897B) ![mmcif](https://img.shields.io/badge/reads-mmCIF%20%C2%B7%20BinaryCIF%20%C2%B7%20PDB-2C6D60) ![maps](https://img.shields.io/badge/maps-CCP4%20%C2%B7%20MRC%20%C2%B7%20MTZ-2C6D60) ![sources](https://img.shields.io/badge/sources-RCSB%20%C2%B7%20AlphaFold%20DB-1C244B) ![gemmi](https://img.shields.io/badge/space%20groups-gemmi%20IUCr%20tables-8E44AD) ![symops](https://img.shields.io/badge/230%20space%20groups-1184%20settings-5B2C6F) ![export](https://img.shields.io/badge/export-journal%20presets%20at%20300%20dpi-467FF7) [![licence](https://img.shields.io/badge/licence-MIT-6A6F68)](LICENSE) ![author](https://img.shields.io/badge/author-Marc%20C.%20Deller%2C%20D.Phil.-1C244B)

<table>
<tr>
<td>🌐 <b>Website</b></td><td><a href="https://gawp.mdeller.com" target="_blank" rel="noopener noreferrer">gawp.mdeller.com</a></td>
<!-- app-store-row: temporary, the listing is still in review -->
<td>🍎 <b>App Store</b></td><td><a href="https://apps.apple.com/app/id6837992059" target="_blank" rel="noopener noreferrer">Mac App Store</a></td>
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

**How it is tested.** 32 verbs, **4,241 tests green**, and acceptance checks
that are not unit tests at all: they run the built binary, read what it prints,
and compare it against what the figure actually contains:
**87 on the language** and the data, **139 on the figures**. Sixteen of
them drive the real mouse pointer at the real window. Every figure claim in
this README is a number some check measured — the scale bar's length, the
percentage of pixels that change when a surface is hidden, the contrast between
the two palettes — because a viewer that cannot be checked is a viewer whose
figures cannot be either.

<img src="docs/images/gawp-splash.png" alt="GAWP's opening window: four doors — a PDB accession, an AlphaFold DB accession, a file on this Mac, or a SMILES string typed in — and four example sentences that open the built-in 1ATP and run on it." width="100%">

<sup>What GAWP opens to. Four ways in — a deposited structure by accession,
a predicted model by UniProt accession, a file on this Mac, or a SMILES string
you type — six example structures as buttons, and four sentences you can click
to see what one does. Thirty-five structures ship inside the app, and the six
examples carry their own electron density, so it works with the network
off.</sup>
</p>

<p align="center">
<img src="docs/images/gawp-1atp.png" alt="GAWP showing protein kinase A (1ATP) as a cartoon, N-lobe at the top, coloured by its KLIFS motifs with the legend bottom left. The ATP is drawn as sticks. The right margin shows the multifunction panel on its chat tab with the seven sentences that built the figure, and the annotation and interaction counts beneath it; the sequence panel along the bottom shows the ruler, sites, sequence, secondary structure and B-factor tracks, with the selected span boxed on the whole-chain row." width="100%">

<sup>Protein kinase A (1ATP), waters hidden, after four sentences. **It came
up like this.** GAWP asked KLIFS what this entry is, and a kinase loads with
its N-lobe at the top and its pocket motifs coloured — the legend bottom left
names them. The selection is every residue within 4 Å of the ATP — 36 residues,
248 atoms, counted in the bar under the figure and boxed on the whole-chain
row at the bottom.

Top right is the on-device model, idle and ready; under it, what is in force.
The margin below them is the script — it *is* the figure's definition, not a
log of it. Read it top to bottom and you have the figure: it is the same text
you would send someone else to get the same picture. The panel along the
bottom is the sequence, with the ruler, the sites GAWP found by itself, the
secondary structure and the B-factors; the glass is doing its job, which is to
let the structure show through the things written over it.</sup>

<p align="center">
<img src="docs/images/gawp-help.png" alt="GAWP's help page open over a loaded structure: a START HERE panel explaining that the script is the figure, then THE GRAMMAR listing all 32 verbs down the left with a clickable example sentence beside each one. The right margin still shows the script that built the figure underneath." width="100%">

<sup>The help page, opened over a working session. **Every verb the language
has, on one page**, each with an example you can click to put straight into
the script — so the way to learn GAWP is to press a sentence and watch the
figure change. It replaces the figure rather than floating over it, and
`close` puts back exactly what it covered: the margin on the right is still
the script of the figure underneath.</sup>
</p>

<p align="center">
<img src="docs/images/gawp-sequence.png" alt="The sequence panel across the bottom of GAWP's window on 1ATP: a numbered ruler, a sites row marking ligand and metal contacts, the one-letter sequence coloured by KLIFS motif, a secondary-structure row of helices and strands, a B-factor row, and a whole-chain overview of all 350 residues with the visible span boxed." width="100%">

<sup>The sequence panel — the fastest way to get somewhere in a structure.
**It is a map and a control at once.** The top row is the residue ruler and
the row under it marks the sites GAWP found by itself. The sequence row is
coloured by whatever the figure is coloured by — here the kinase's KLIFS
motifs, and equally domains, chains, chemistry, secondary structure,
hydrophobicity, B-factor or pLDDT — so the colours in the 3D figure and the
colours along the chain are the same colours, and finding the pink hinge in
one finds it in the other. Click a residue to select it, drag to select a
range, and double-click to centre the camera on it. The bottom row is the
whole chain at a glance, all 350 residues, with the part you are looking at
boxed; drag the box to move along the chain. Every one of those gestures
writes an ordinary sentence into the script, so a figure you built by
clicking is still a figure you can read, replay and send to someone
else.</sup>
</p>

---

## 📦 Getting it

### Download it

**[Download GAWP 1.108 for macOS](https://gawp.mdeller.com/download/GAWP-latest.zip)** — 25.4 MB,
signed and **notarized by Apple**, no account of any kind needed. The same link
and a per-version one live on
**[gawp.mdeller.com](https://gawp.mdeller.com)**.

You need a Mac running macOS 26 or later, on Apple silicon — the on-device
model will not run on Intel. Unzip it and drag GAWP to Applications; because it is
notarized, macOS opens it without the "unidentified developer" refusal and
without any right-click trick.

| | |
|---|---|
| version | 1.108 (build 108) |
| file | `GAWP-1.108.zip` |
| SHA-256 | `1ffd18182255a1c7696ef01cae4389050af2ea99806774aec17f59d556ec3a74` |

Verify it before you open it if you like: `shasum -a 256 GAWP-1.108.zip`.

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
| **The parser reads it** | 32 verbs, a closed vocabulary, no model involved | `GAWPGrammar` |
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
| **1. The parser tries first** | Canonical English parses with no model at all. 96% of a 1098-sentence corpus takes this path, in microseconds |
| **2. If it does not parse** | The sentence goes to the on-device model with GAWP's own vocabulary in the prompt — the 32 verbs, the nouns, the styles |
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
| **Write coordinates out** | `export the ligand as pdb` (or `cif`), to send to somebody; `export chain A as fasta` for its sequence |
| **Export a figure** | At a journal's preset, with resolution, legend and scale bar on the panel: vector where it can be, with the script inside the file |
| **Save the session** | ⌘S writes the script. Opening it brings the session back |
| **Undo** | ⌘Z removes the last line and replays the rest, which is exactly what undo means here |
| **Tells you what it understands** | The blue `help` link opens one page: all 32 verbs with a worked example of each, the chat tab explained, and the six margin panels. The list is generated from the grammar — it enumerates the verbs and finds each example by parsing, so it cannot drift from what the parser accepts |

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
neither can claim a gesture that does not work.

---

## 🧭 Navigation

<p align="center">
<img src="docs/images/panels/navigation.png" alt="GAWP's navigation card at the top left of the canvas: a Navigate header reading 18 bindings with a trackpad and a mouse glyph to choose between, then KEY and TRACKPAD columns over the MOVE THE VIEW group — turn the figure, move the figure, zoom, thicken the slab, move the slab, centre on a residue, roll and next residue, each with its key and its gesture. Three further groups, FRAME IT, SELECT and SHOW, are collapsed below." width="340">
</p>

**Every gesture and every shortcut, on the canvas.** A glass card at the top
left of the viewport lists all 18 bindings in two columns — what the keyboard
does and what the hand does — grouped and foldable. It opens as a pill and
expands to this; a reset returns it to the pill.

Two glyphs in its header choose between a trackpad and a Magic Mouse, because
the app genuinely cannot tell: both send the same precise scroll. A trackpad
can be proven by a pinch or a twist, which no mouse sends; a mouse cannot be
proven at all. So the card asks rather than guesses, and the rows follow the
answer — greyed where a binding does not exist for the device you chose.

Each row in **MOVE THE VIEW** opens onto a slider carrying the figure's own
units — degrees for a turn, ångströms for a zoom or a slab — and the sentence
it is about to say is written under the track as it moves. Dragging one emits
that sentence, so it lands in the script as a line you can replay or edit,
exactly as if you had typed it.

The card is generated from the bindings table above and the menu catalogue,
holds no gesture of its own, and vanishes while a figure is exporting: a
legend baked into your PNG is a defect.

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
<img src="docs/images/panels/chat.png" alt="The chat tab on 1ATP: the seven numbered sentences that built the figure, the first of them carrying 11 notes, with the on-device model and GPU meters above the panel and an ask-or-type field below it." width="300">
</p>

Ask `how many chains are there`, `who deposited this`, `what is the molecular
weight`, `is the DFG in or out`. **Every answer names the source it came
from**, and a question nothing can answer says so rather than guessing. The
same box still takes statements, so it drives the figure as the command bar
does — a line beginning with one of the 32 verbs is a statement, anything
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
<img src="docs/images/panels/rama.png" alt="The Ramachandran tab on 1ATP: a square plot of phi against psi from minus 180 to 180, the alpha and beta regions dense with grey points and four outliers in red; under it the line 352 residues, 294 favoured, 4 outliers, then the four outliers and the allowed residues listed by name with their angles." width="300">
</p>

Clicking a point selects that residue and takes the view to it, and so does
clicking its row in the list under the plot — outliers first, then the
residues that are allowed but not favoured. The plot is square, because φ and
ψ run over the same range, and the list takes whatever the panel has left.
Outliers are marked by shape and luminance as well as hue, because about 8% of men have
red–green colour vision deficiency and an outlier nobody can see is the one
finding the plot exists for.

*How it works.* Dihedrals computed from the coordinates; the regions are the
**published broad φ/ψ boundaries, not MolProbity's smoothed contours**, and
the panel's entry on the help page says so — a reader who took these for
MolProbity would report an outlier count nobody else could reproduce. An NMR
ensemble puts a point per residue *per model*, and the caption counts points
rather than calling them residues.

### 🔲 Matrix — predicted aligned error, or fit to density

<p align="center">
<img src="docs/images/panels/matrix.png" alt="The matrix tab on AlphaFold's P69905, haemoglobin alpha: a 142 by 142 predicted aligned error heatmap, green along the diagonal where the expected position error is lowest, with a 0 to 32 angstrom scale beneath it." width="300">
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

### The 32 verbs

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
| **`colour`** | Colours a selection, flat or by a property, on a scale whose colours you can name | `colour the protein by B-factor`, `colour the protein by B-factor from blue to red` |
| **`select`** | Marks atoms without changing how they look | `select residues within 5 Å of the ATP` |
| **`call`** | Names a selection so you can reuse it | `call that the active site` |
| **`count`** | Answers a number | `count the waters near the ligand` |
| **`measure`** | Measures geometry, and freezes the criteria | `measure the distance between the ATP and Lys72` |
| **`compute`** | Derives something: a surface, hydrogens, a map | `compute a surface` |
| **`mutate`** | Replaces a residue at measured geometry | `mutate residue 45 of chain A to alanine` |
| **`rename`** | Gives a chain another name, for the whole script | `rename chain I to chain P` |
| **`renumber`** | Numbers residues from somewhere else, gaps kept | `renumber chain I from 1` |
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

Against a 1098-sentence corpus — plain English a structural biologist
would type, and the literal commands PyMOL and ChimeraX users already know:

| | | |
|---|---|---|
| **understood** | **95.6%** | it parsed, **and GAWP did it** |
| &nbsp;&nbsp;· of those, a selection resolved | 281 | what it names was found in a real structure |
| &nbsp;&nbsp;· of those, the verb's own check | 757 | a number came back, the picture moved, a file arrived, a name was bound |
| &nbsp;&nbsp;· of those, not checkable here | 12 | each with its reason in the harness output |
| **refused** | 3.3% | not understood, so it goes to the on-device model and comes back as a suggestion — or, for another viewer's command, is declined by name |
| **dead** | **1.1%** | it parsed, and GAWP did not do it |
| &nbsp;&nbsp;· of those, GAWP said so | 12 | in a line that names what is missing |
| **silently wrong** | **0** | — |

**One number hides which part moved, so every sentence carries where it
came from** and the same run reports each origin:

| origin | n | understood | dead | refused |
|---|---:|---:|---:|---:|
| `F323` — one author's sentences; the grammar was tuned on these | 323 | 99.7% | 1 | 0 |
| `EN` — plain English, in the words of the PyMOL Wiki and the ChimeraX User Guide | 442 | 93.2% | 10 | 20 |
| `PML` — the literal PyMOL command | 171 | 96.5% | 1 | 5 |
| `CXC` — the literal ChimeraX command | 162 | 93.2% | 0 | 11 |

The first row is a regression figure: those sentences have been in view
since 2026-11-27 and nearly all of them work. The other three are the ones
to believe. PyMOL and ChimeraX lines are read by an interpreter that
re-says each as one or two GAWP sentences — the script records the GAWP,
and the card says which viewer the line was read as. What it will not
translate it declines by name: GAWP has no Python expressions over atoms,
no movie keyframes and no log window, and a corpus taken from other
programs' manuals will always contain some of those.

**How the three borrowed origins got here.** Those 775 sentences were
written from the two manuals without consulting the grammar, and measured
before anything was changed for them. This table is history — dated, not
gated; the one above is the live one:

| `docs-775`, understood | n | before | after, first run | 1.104 |
|---|---:|---:|---:|---:|
| all of it | 775 | 31.7% | 38.8% | 41.5% |
| plain English | 442 | 41.9% | 57.7% | 62.0% |
| &nbsp;&nbsp;· the half the new rules were written against | 223 | 45.7% | 61.9% | 65.0% |
| &nbsp;&nbsp;· the half nobody had read yet | 219 | 37.9% | **53.4%** | 58.9% |
| literal PyMOL commands | 171 | 15.2% | 12.9% | 12.9% |
| literal ChimeraX commands | 162 | 21.6% | 14.8% | 16.0% |

Read the bold figure. The rules were written looking only at the
odd-numbered English sentences; the even-numbered ones were measured once,
unread, and rose by 15.5 points where the half in view rose by 16.2 — so the
gain is in the language and not in the list. After that run the other half
was read too, which makes the last column a tuned number like the 99.1%
above it. The *before* column was measured by a more forgiving harness (see
below), so every gain is understated, and the two command rows fell because
the check got harder rather than because the grammar got worse. At 1.104
GAWP was not a PyMOL or a ChimeraX interpreter and those rows said so; it
is one now, which is the difference between the last column here and the
table above. `ml/eval/corpus.txt` is in the repository for anybody who
wants to see which sentences are still refused.

**One meaning, one line in the script.** Many spellings reach the same
statement, and the script records the canonical one whichever you typed — so
a figure built by two people who write differently is still one text they can
compare. Every row below is what the canonicaliser prints today:

| you type | the script records |
|---|---|
| `white background`, `bg_color white` | `colour the background in white` |
| `set cartoon transparency to 0.5` | `show the cartoon, 50% transparent` |
| `rotate 180 degrees` | `turn the view 180 degrees about y` |
| `zoom in` | `zoom the view by 0.8` |
| `what is the distance between A and B` | `measure the distance between A and B` |
| `recall the front view`, `restore front` | `use the front view` |
| `close 1ubq` | `hide 1ubq` |
| `select residues named ASP, GLU and HIS` | the three noun phrases, joined |

**A sentence that leaves something out is obeyed and told what was assumed.**
`rotate 180 degrees` names no axis, so GAWP turns about y *and says so*;
`zoom in` gives no distance, so the camera moves a fifth closer and says so;
`show hydrogen bonds` names no two sides, so it measures them across the whole
structure and says so. What makes a default safe is that the canonical form
records it — the script says `turn the view 180 degrees about y`, so it
replays exactly and a reader sees which axis turned.

**What the bands mean.** *Understood* is not the parser's word for it. A
sentence counts only when GAWP parsed it **and did it**, and what "did it"
means depends on the verb. A sentence whose object is a selection is put to
a real structure and the atoms it matched are counted, so a line that
quietly matches nothing cannot pass — and for `show`, `hide` and `colour`
that is only where the check starts, because matching atoms is not drawing
them. A style has to change the figure, asked from the same atoms in a
*different* style; a colour from another colour; and a hide is checked by
painting what was hidden and looking for it, since hiding anything turns
the camera and moves the picture whether or not the atoms went. Every
other verb is asked its own question: a measurement has to return a number,
a camera move has to change the pixels, an export has to leave a file, a
name has to resolve to the atoms it was given, `spin` has to have turned
the frame two seconds in. Two sentences
cannot be asked here and are named with the reason: one fetches from the
network, which the gate may not use, and one opens a panel in the app's
window, which a rendered figure does not contain. The result is reported in
bands rather than as one number because a metric that counts acceptances
rewards accepting a sentence without making it work.

**A refusal to act is not an act.** Until 1.104 the second half of that
check rendered the script twice and asked whether the report had gained a
line. Seven of the lines it gained said `NOT MEASURED` or `not applied` — so
GAWP declining to do something was being scored as GAWP doing it. Those
sentences are counted dead now unless the thing happened, and most of them
were made to happen: an angle between three atoms and a dihedral across four
are measured, a figure can be exported part-way through a `spin` so there
is a frame to look at, and a script that says `export` writes the file.

**Nothing in the dead band is silent.** One sentence is left there —
`colour by conservation` — and GAWP says what it did not do and why: it
needs an alignment a single structure does not carry. (`colour the surface
by electrostatics` was there too, until it was drawn as a Coulomb
potential.) In
the second corpus the dead band is 16.3%, and every sentence in it is either
a selection that matches nothing in any test structure or a line in which
GAWP says it would not. The first full run of that corpus found five that
*were* silent — `close`, `fit everything in the view`, `superimpose the two
structures`, `fit #2 in #1` and `save the coordinates as a PDB file` each
reported success having done nothing — and all five now either do it or say
so.

**The numbers above are re-measured by the gate, not remembered.**
`scripts/ci.sh` runs `scripts/language-coverage.sh` on every build and refuses
the build if the percentages, the corpus size, the row counts or the number
of silent sentences disagree with what the harness has just measured — for
the whole corpus and for each origin's row. If you are reading this, they
agreed.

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

## 📜 What changed, version by version

Only what a user would notice. Builds that carried nothing but release
plumbing are folded into their neighbour.

**1.108** — 95.6 in 100 of the 1098 sentences: 93.2 of the plain English,
96.5 of PyMOL's commands and 93.2 of ChimeraX's. Atoms can be picked and
then asked about: with three selected, `measure the angle of it` is the
angle at the one bonded to the other two; four and
`measure the dihedral of it`; two and `measure the distance of it`. The
app writes `export a spin movie` as a movie, each frame the figure. A
suggestion from the on-device model is dropped if it lost a number, chain
or code the request named, flipped the kind of verb, or would change
nothing. A legend that was drawn is no longer reported as having changed
nothing.

**1.107** — 95.2 in 100 of the 1098 sentences: 92.1 of the plain English,
96.5 of PyMOL's commands and 93.2 of ChimeraX's. A figure is the size a
script says (`export at 1024x768`), with a transparent ground if asked,
in perspective or `use the orthographic view`. Chains are things of
their own: `split atoms by chain`, `tile`, `combine`,
`align chain B to chain A`, `rename chain I to chain P`. There is more to
select (`select the visible atoms`, `select the cavities`), to measure
(`compute the volume of the ligand`) and to draw
(`colour the surface by electrostatics`, a ladder or stubs for the
bases, a weight for a map's lines, a named colour, a marker, a stated
key). A script can run another, and the command-line tool writes
`export a spin movie` as a movie. A structure opens on its broadest
face, so some open turned from where they did. The last 0.4 of the 95.2
is four sentences that ask for what the figure already is, which GAWP
now answers rather than fails to understand.

**1.106** — 87.6 in 100 of the 1098 sentences, and 80.8 of the plain-English
ones. A scale takes the colours you name:
`colour the protein by B-factor from blue to white to red`, which is also
how PyMOL's “spectrum b, blue_white_red” is now read. Phrases join whatever they begin with —
`select chain E and chain I`, `show ATP and MN as spheres` — where the
second chain or the second code used to end the sentence. A list inside
another clause (“select the arginines and lysines in helices”) is written
out as the two or three statements that say it, the way a PyMOL line is.
And one picture that was wrong is right: `hide the sticks of ATP` hid the
ligand, where it now takes the sticks off.

**1.105** — GAWP now does 86 in 100 of the 1098 sentences it is measured
against, up from 81, and 77 in 100 of the plain-English ones. A question
gets an answer instead of a search for atoms: `show the version`, `show the
views`, `show the colours`, `show the structure information`. The figure's
furniture is something a script says — `show a 10 Å scale bar`, `hide the
legend`, `label the figure as Kinase with ATP`, `label the ligand with an
arrow` — and the map and the labels take a colour of their own. Two loaded
structures can be aligned by number, as ChimeraX names them. Three
selections that were quietly wrong are right: a range inside a list of
residues, the backbone of DNA, and `select model 12`.

**1.104** — The language was measured against 775 sentences taken from the
PyMOL and ChimeraX documentation, and of the plain-English ones GAWP now does
62 in 100 where it did 42. Angles between three points and dihedrals across
four are measured, `measure the phi and psi of residue 72` answers, and
`compute SASA of the ligand` is the ligand's rather than the whole
structure's. Running every sentence instead of only parsing it found several
that reported success having done nothing — a bare `hide`, an `align` with
one structure, `save the coordinates as a PDB file` — and each now does it or
says why not.

**1.103** — The install went from 104 MB to 55 MB, almost all of it a folder
of structure files nothing in the interface could reach. What went in instead
is the electron density for the six built-in examples, so pressing Density on
one draws immediately with the network off. Two examples changed: the antibody
is now 5DK3, pembrolizumab, and the receptor 4AMJ, the β1 adrenoceptor with
carvedilol bound — both chosen because they have experimental data small
enough to ship, which the pair they replaced did not.

**1.101–1.102** — Map and surface work is faster. The mesher walks the grid it
is given rather than sorting every voxel in the map first.

**1.100** — One key in the corner of the canvas with a tab for each legend,
including a new one for electron density. Changing the figure no longer
recompiles a shader, so a colour change is immediate, and the two meters in
the margin are visible again.

**1.99** — The row of buttons above the sequence panel became a single
pull-down, giving the sequence its full width back.

**1.98** — The sequence panel's row labels are the controls now, and its
separate header row is gone. The ruler lost its tick marks: the first digit of
each number is the pointer, which is what you were reading anyway.

**1.97** — Every legend row acts when pressed — and this time each was checked
by pressing it rather than by asserting it could be. The eye beside a row is a
real toggle.

**1.96** — The right margin became an accordion, so the script, the
annotations and the interactions are open or shut independently instead of
competing for one column. The Ramachandran plot fills its panel. Legend rows
and the sequence ruler each got their own menu.

**1.95** — Every key on the canvas is a control. All nine legends a figure can
carry have rows you can click: motifs, domains, chains, chemistry, secondary
structure, hydrophobicity, B-factor, pLDDT, and anything you coloured by name.
Click to select what a row names, shift-click to add, option-click to hide
everything else. Range selection arrived with it: *select residues with a
B-factor between 20 and 30* means that band.

**1.94** — The legends drive the figure rather than describing it, and
hydrophobicity became a property the whole language can reach rather than a
menu item.

**1.92–1.93** — Nucleotides draw correctly. The filled base rings were notched
at every corner and a rod ran through the ribose; both are gone. *look at the
selection* moves the camera.

**1.91** — The navigation card's sliders move along the screen rather than
along the molecule's own axes, which is what a hand expects.

**1.90** — The built-in examples open on what matters in them rather than on
whatever orientation the file was deposited in.

**1.89** — Arrows run straight into the loops that follow them. A cartoon
arrow's tip is a blade, so a cone drawn to its midpoint left a slit.

**1.88** — *the selection* means what you have selected, and *that* still
means the last thing said. They were the same word to the parser before, so a
sentence about the selection followed whatever had last been mentioned.

**1.87** — Nucleotide bases are drawn one way at a time, which fixed a rod
across their bonds, gaps where their rings join and a selection halo drawn as
a dozen parallel lines — all one cause. DNA stands up on its helical axis and
opens with its base pairs drawn. An antibody stands in the classic Y with all
six CDRs found. Arrows meet the loops that leave them. The splash offers six
structures as buttons with labels, a Hydrophobicity button sits beside
Chemistry, and a loading indicator sits beside the light switch while
something is on its way.

**1.86** — The navigation card starts folded, and each of its rows opens onto
a slider carrying the figure's own units — degrees for a turn, ångströms for a
zoom or a slab. Dragging one writes the sentence it is about to say into the
script, so a figure built by dragging is still a figure you can read.

**1.85** — Every binding and shortcut is on the canvas, in a card listing what
the hand does and what the keyboard does. Two glyphs in its header choose
between a trackpad and a Magic Mouse, because the two send the same scroll and
the app cannot tell them apart. The card never appears in an exported figure.

**1.84** — Loading a structure hides its ordered water unless the script says
otherwise, written as a declared `hide the water` line so it is visible in the
margin and replayable.

**1.83** — A window you closed comes back. Window › GAWP Window reopens the
main window onto the session it had, and the Dock icon does too.

---

## ☑️ To do

Checked items shipped in the builds above. Unchecked ones are what this
project thinks it owes next, in roughly the order they matter.

- [x] **Every picture in this README regenerates from the real app**, offscreen,
      with no window and no unlocked screen — and doing it found six defects
      that had each been published as a picture of GAWP.
- [x] **The install is a third of its old size**, 104 MB down to 55 MB, and the
      six built-in examples carry their own electron density, so Density draws
      with the network off.
- [x] **Every legend on the canvas is a control.** All nine — motifs, domains,
      chains, chemistry, secondary structure, hydrophobicity, B-factor, pLDDT,
      and anything coloured by name — have rows you can click, and every click
      writes an ordinary sentence into the script.
- [x] **The right margin is an accordion** over six feature panels: chat,
      Ramachandran, matrix, PDB header, ligands and contacts.
- [x] **The sequence panel is a control, not a picture** — click a residue,
      drag a range, double-click to centre, drag the viewport box to travel.
- [x] **Nucleic acids draw correctly and stand up.** Bases are drawn one way at
      a time, DNA loads on its helical axis, and its base pairs are drawn.
- [x] **Antibodies stand in the classic Y with all six CDRs found**, against the
      published IMGT assignments.
- [x] **A sentence that leaves something out is obeyed and told what was
      assumed**, with the assumption recorded in the canonical form so the
      script still replays exactly.
- [x] **The language figures are re-measured on every build** and the gate
      refuses the build if the README disagrees with the harness.
- [x] **A release lands on four surfaces** — notarized download, website,
      GitHub and App Store review — each read back after it is written.
- [x] **Map and surface work is faster**: the mesher walks the grid it is given
      rather than sorting every voxel in the map first.

- [x] **The refused and dead bands, on the first corpus.** Refused went
      from 1.9% to 0.3% and dead from 1.2% to 0.6%, on a stricter check than
      the one that produced the old figures. Three sentences were left and
      each was a decision rather than a gap: “split the chains” is refused
      on purpose, electrostatics has since been drawn (below), and `colour by
      conservation` says it needs an alignment a single structure does not
      carry — it had been counted understood because its object matched
      atoms. `make it look nice` is now answered with the press style, and
      says so.
- [x] **A behavioural check for every verb.** 720 sentences are asked their
      verb's own question — a number, a moved picture, a file, a bound name —
      and 12 cannot be asked on a machine with no network and no window.
      `show`, `hide` and `colour` joined them in the build after 1.104: they
      had been believed when their object matched atoms, and asking for the
      picture found `hide the ligand` drawing the ligand.
- [x] **The same bands, on other people's sentences — and 95% of all of
      them.** The target, set on 2026-12-30, is for GAWP to do more than 95
      in 100 of the whole 1098-sentence corpus; it is an aim and not a gate,
      and it stands at 95.2% in 1.107. Of 442 plain-English sentences drawn
      from the PyMOL and ChimeraX documentation GAWP does 92.1%, refuses
      5.7% and parses-but-does-not-do 2.3%; of the 333 literal commands
      beside them it does 94.9% — 96.5% of PyMOL's and 93.2% of
      ChimeraX's. Since 1.105
      a scale takes named colours
      (`colour the protein by B-factor from blue to red`), chains and
      component codes join with `and`, and a list
      inside another clause's target is written out as named steps. Since
      1.106, and in 1.107: a script's own size in pixels is the
      figure's (`export at 1024x768`, at any shape, when it names no
      journal page); `export as png with a transparent background` writes
      a figure with no ground, its edges carrying their own coverage;
      `select the first 10 residues` goes by the order of the sequence;
      `select the visible atoms` is what the script's hides have left
      in the figure, at the point in the script where it is asked; and
      `align chain B to chain A` fits one chain of a structure onto
      another of the same structure and moves it there, with
      `unalign chain B` to put it back; `select the donors`,
      `select the carboxylates`, `select the first atom of each residue`
      and `select residues with atom count above 9` are selections; and
      `export chain I as pdb` in a script writes that chain's atoms — it
      had written a picture — with `export chain E as fasta` for the
      sequence; `clip the view to the ligand` puts a slab about it and
      `clip the view` one of ten ångströms; and
      `look along the long axis of chain I` looks down a thing's own
      axis; `colour the surface by electrostatics` draws the Coulomb
      potential of the structure's formal charges, under a key that says
      that is what it is; `show the protein as cartoon by B-factor`
      colours what it shows — it had parsed and drawn it grey; and
      `measure contacts between the ligand and the protein within 3.2 Å`
      is every pair of atoms that close; and `use the orthographic view`
      draws with parallel rays, rastered or traced, with
      `use the perspective view` to go back. A name may begin with an
      amino acid — `select the glycine loop`, once something has been
      called that — and on a kinase `select the DFG motif` is the three
      residues, from KLIFS's annotation. And `use the opening look`
      goes back: every style, colour, label and hide before it is taken
      off and the structure is drawn as it opened. A style comes off a
      part of what wears it — `hide the sticks of ATP`, when it was the
      small molecules that were shown as sticks. And a structure's
      chains come apart: `split atoms by chain` makes an object of each,
      `tile` lays them out on a grid, first one top left, and `combine`
      puts them back where the file has them.
      And three more: `compute the volume of the ligand` is what its
      molecular surface encloses, in Å³, counted on a grid against a
      1.4 Å probe; `use the 40° perspective view` is a field of view —
      PyMOL's `set field_of_view` — which keeps what is looked at the
      size it was; and PyMOL's “ligand sites” preset is the pocket as
      sticks, with a note saying so.
      “Polar contacts” are measured as the hydrogen bonds they are —
      they had been answered with every van der Waals contact, 86 where
      there are 22 — and PyMOL's whole-conformer selection is
      `select conformer A`.
      A comparison reports the RMSD as loaded beside the fitted one,
      which is what “without fitting” asks for, and a PyMOL line in a
      script file carries the notes about how it was read, as it
      always has when typed.
      `select the cavities` is the residues lining the hollows inside
      the protein: where a 1.4 Å probe fits and cannot get out. A
      pocket that opens to the outside is not one.
      A base drawing can be named the way ChimeraX names it:
      `show the nucleotides as a ladder`, or as stubs, slabs or filled
      rings. Stubs are new, and in the Bases menu.
      A script can run another: `load figure.pml`, or
      `run the script figure.pml`, puts that file's statements in the
      line's place — GAWP, PyMOL or ChimeraX — so the figure still
      carries every sentence that made it.
      A chain can be renamed and renumbered: `rename chain I to chain P`,
      `renumber chain I from 1`. Both hold for the whole script, labels
      and exported files carry them, and what is looked up by the file's
      own names — domains, motifs, UniProt numbers — still is.
      `export a spin movie` writes a movie — it had been writing a
      still. One whole turn, or the `spin for 6 seconds` the script
      names; an MP4 whose every frame is the figure, and which carries
      the script. PyMOL's “mset” and “mplay” and ChimeraX's “movie record”
      are read as that turn. The command-line tool writes it; the app
      does not yet, and says so.
      A map's lines have a weight: `show atoms with mesh width 0.5`, in
      points, or `make the mesh lines thinner`. They were one pixel
      whatever the page, and still are when nothing is said.
      A colour can be given a name, `use #3366CC as sky`, and used by
      it; `label the ligand with a marker` puts a dot where something
      is; a legend can be stated,
      `show the legend with red at -10, white at 0 and blue at 10`; and
      a label can be as tall as part of the molecule,
      `show atoms with label height 1.5`. PyMOL's “set_color” and
      ChimeraX's “key” and “label height” are read as these.
      Asking for something the figure already is gets an answer in
      English as it did in PyMOL: “turn on antialiasing”, “color the
      surface to match the atoms”. Nothing is written, because nothing
      changed.
      In 1.108: with three atoms selected,
      `measure the angle of it` is the angle at the one bonded to the
      other two, `measure the dihedral of it` reads four along their
      bonds, and `measure the distance of it` is between two. The corpus
      stands at 95.6%.
      What is left is features: objects of several loaded structures,
      which Marc has asked to be built and not only declined. The movie
      from the app is in 1.108.
      Most of what the two viewers' commands still lack GAWP declines by
      name, with the reason.
- [x] **Electrostatics, as a Coulomb potential.** `colour the surface by
      electrostatics` was one of the two dead sentences in the first corpus,
      for want of a Poisson–Boltzmann solver. It is drawn now as what the
      other viewers draw for those words: Coulomb's law over the formal
      charges, a dielectric that grows with distance, and a key that says
      so. Not yet in a build.
- [ ] **Partial charges and a solvent boundary.** The potential counts
      formal charges only — histidine and a ligand's amines are neutral —
      and is one value per atom, so a surface is coloured in patches. A
      Poisson–Boltzmann solve is still not something GAWP does.
- [ ] **Annotation for the families that have none.** Kinases (KLIFS), GPCRs
      (GPCRdb), antibodies (IMGT), G proteins and nuclear-receptor boxes are
      covered. Proteases want MEROPS, nuclear receptors want NucleaRDB generic
      numbering, and everything else falls back to Pfam domains.
- [ ] **Electron density is the slow path.** Moving the sigma slider one step
      takes about 22 seconds and switching to the difference map about 26 —
      both already a third faster than they were, and both still far too slow
      to explore a map by feel.
- [ ] **Large cryo-EM maps.** The density work above is measured on
      crystallographic maps; multi-gigabyte EM maps are the case that decides
      whether a session is pleasant.
- [ ] **The speckle on a clipped surface.** Bounded at the sample so it cannot
      spread, but the cause is still not found and it is recorded here rather
      than quietly carried.
- [ ] **Difference maps on demand without a download.** The 2mFo−DFc maps ship
      with the examples; Fo−Fc still fetches, and the predicate that tells the
      two apart does not reliably tell them apart.
- [ ] **The Timeline workspace.** `spin the protein for 5 seconds` followed
      by `export a spin movie` is a movie from the command-line tool since
      1.107, and from the app's ⌘E since 1.108. A timeline of more than
      one turn is the workspace that is not built.
- [ ] **VoiceOver on the canvas.** The panels, menus and legends carry labels;
      the figure itself is barely described to a screen reader.
- [x] **A second corpus, written by somebody else.** Now the `EN`, `PML`
      and `CXC` rows of `ml/eval/corpus.txt`:
      775 sentences whose tasks and words come from the PyMOL Wiki and the
      ChimeraX User Guide. It is two other communities' vocabulary, not two
      other people's typing — a corpus collected from real users is still
      the one worth having.
- [ ] **Measure the model's suggestions, every build.** Measured once, by
      hand: of 200 refused sentences the system model returned a line that
      parses for 111, GAWP actually does 74 of those, and about 33 are the
      one the user meant. That is a reading, not an instrument — a fixed set
      of refused sentences with the meant answer beside each is what the
      gate would need.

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
