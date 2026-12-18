# GAWP Style & Colour Vocabulary — Specification v0.1

**GAWP** · Graphical Atomic Workbench for Proteins
Status: design draft · 2026-11-17 · Marc C. Deller
Closes `GRAMMAR.md` §13 open item 4
Companions: `GRAMMAR.md` · `INTERFACE.md` · `RENDERER.md` · `DATASOURCES.md` · `ANNOTATION.md`

---

## 0. Diagnosis

PyMOL's colour vocabulary is a junk drawer:

```
grey80 · gray80 · tv_blue · deepsalmon · smudge · palecyan
slate · wheat · firebrick · density · brightorange
```

100+ names, no system, two spellings of grey, none guessable. Worse, they are
**sRGB-naive**: `green` is perceptually far brighter than `blue`, so a structure
coloured by chain has one chain visually shouting. A real figure-quality defect
nobody attributes to the colour table. And the default is green carbons.

---

## 1. Colour — systematic, not a name list

**12 hues × 5 steps.** Derivable rather than memorised.

```
hues      red · orange · yellow · lime · green · teal
          cyan · blue · indigo · violet · magenta · pink
steps     pale · light · (base) · deep · dark
neutrals  white · grey 10%…90% · black
```

`pale cyan` · `deep blue` · `dark violet` · `grey 80%` · `#5B9CFF`

### Defined in OKLCH, not sRGB

At a given step **every hue has the same perceived lightness**. Colour six chains
and none dominates. A one-off cost in the palette definition that quietly improves
every figure the app ever makes.

Legacy PyMOL/ChimeraX names are accepted on input and canonicalised —
`deepsalmon` parses, records as `deep pink`.

---

## 2. Styles — closed set of fourteen

| Group | Styles |
|-------|--------|
| Atomic | `lines` · `sticks` · `ball and stick` · `spheres` · `dots` |
| Polymer | `cartoon` · `ribbon` · `tube` · `worm` · `trace` |
| Surface | `surface` · `mesh` |
| Volume | `volume` · `slice` |

`worm` rather than PyMOL's `putty`; `putty` and `sausage` accepted as input
synonyms. **Legacy jargon is accepted on input and canonicalised to plain
English** — a migration feature and how the vocabulary stays teachable.

H-bonds, distances and labels are deliberately **not** styles. A hydrogen bond is
the visual form of a `measure` result, so it belongs to that verb.

---

## 3. Decorations

```
with yellow carbons          with outlines            with 2 Å carve
with hydrogens               with shadows             with a 1.4 Å probe
60% transparent              with ambient occlusion   with sidechains
with labels                  with flat sheets         without arrows
with filled bases            with base blocks         with a base ladder
without bases
```

### The nucleic-acid base options

A cartoon of a duplex has to say what a base looks like, and all three
reference packages make that a setting rather than a shape. GAWP's four are
theirs, under plain-English names:

| GAWP | PyMOL | ChimeraX | Mol\* |
|------|-------|----------|------|
| `with filled bases` *(default)* | `cartoon_ring_mode 3`, `cartoon_ring_finder 1` | `nucleotides fill` | `nucleotide-ring` |
| `with base blocks` | — | `nucleotides slab shape box` | `nucleotide-block` |
| `with a base ladder` | `cartoon_ring_mode 0`, `cartoon_ladder_mode 1` | `nucleotides ladder` (and `stubs`) | — |
| `without bases` | both modes `0` | `nucleotides atoms` | — |

`with a base ladder` spans a **pair** where there is one, which is what the
word means and what ChimeraX draws; a base with no partner gets the half-rung
ChimeraX calls a stub. Each half carries its own residue's colour, as
ChimeraX's rungs are "colored by the ring fill color of each residue" — one
cylinder for the whole pair would make every rung in a `colour by chain`
duplex claim to belong to chain A.

`as tube`, `as worm` and `as trace` draw no bases at all, whatever is asked:
a trace is a claim about where the backbone runs and nothing else.

**All three join the base to the backbone, and none of them joins it at C1'.**
PyMOL's rung starts on the phosphate-to-phosphate line; Mol\*'s
`nucleotide-block-mesh` and `nucleotide-ring-mesh` both run a cylinder from the
base's own N9 (purine) or N1 (pyrimidine) to the residue's **trace atom**;
ChimeraX attaches its rungs and stubs "at the C3' tether position". Three
different points on the backbone, and not one of them is the sugar atom the
base is bonded to.

The numbers are theirs too, and they are small enough that getting them wrong
is invisible in a figure: a filled ring is **0.125 Å thick** with a rim
cylinder of radius **0.1875 Å** (`cartoon_ring_width`, halved by PyMOL's own
code, and `ring_width * 3`); a block is **0.5 Å** thick (ChimeraX's
`thickness`); a bare rung is **0.25 Å** in radius (`cartoon_ladder_radius`,
which PyMOL overrides with the rim radius whenever a ring is filled).

Two are load-bearing and painful today:

| Decoration | Why |
|-----------|-----|
| **`with outlines`** | cel-shaded edges; enormously popular for figures, currently needs `ray_trace_mode` plus guesswork |
| **`with 2 Å carve`** | surface clipped to a selection's neighbourhood — the most common surface idiom in med-chem figures |

---

## 4. Ramps

Domain convention beats aesthetics. Each property gets a *correct* default.

| Property | Default ramp | Rationale |
|----------|-------------|-----------|
| **pLDDT** | **AlphaFold bands** (orange/yellow/cyan/blue at 50/70/90) | read instantly by everyone; deviating is harmful |
| **PAE** | AF green–white scale | ditto |
| conservation | ConSurf 9-bin maroon→cyan | convention |
| B-factor | sequential, viridis family | |
| charge / electrostatics | **diverging red–white–blue, symmetric about zero** | asymmetric scaling on signed data lies |
| RMSF / flexibility | sequential | |
| chain / secondary structure | categorical, colourblind-safe | identity, not magnitude |
| element | CPK, **carbon = the object's theme colour** | not a fixed green |
| density support (RSCC) | sequential with a hard threshold marker | |
| burial depth | sequential, 0–15 Å | a distance; the hot end is the buried end |
| per-residue RMSD | sequential, 0–5 Å | a distance between two models, not a signed quantity — nothing is "negatively deviated", so a diverging ramp would invent a midpoint |

### Three rules

**① Sequential for magnitude, diverging for signed, categorical for identity.**
Never rainbow for a sequential quantity — jet is perceptually non-monotonic and is
*still* PyMOL's `spectrum` default. Offer rainbow when explicitly asked; reviewers
sometimes want it.

**② Always emit a legend.** PyMOL colours by B-factor and says nothing about the
scale. A property-coloured figure without a scale is uninterpretable. GAWP
auto-generates a placeable legend chip.

**③ Normalisation is explicit and frozen.**

```
colour the predictions by PAE from 0 to 30
   -> range 0–30 Å                                [frozen]
```

The `from … to …` tail is part of the grammar (`GRAMMAR.md` §14, 2026-11-17).
Without it the range could only be set out of band, which is exactly the
condition that makes two auto-scaled figures silently incomparable.

Default is per-structure min/max, but **two structures each auto-scaled to their
own range are not comparable** — and they get compared constantly, including in
print. Making the range explicit and frozen kills that error class outright, and
costs nothing because the freeze machinery already exists.

---

## 5. Defaults

| Loaded | Default appearance |
|--------|-------------------|
| single chain | rainbow N→C cartoon; ligand element-coloured with a distinct carbon |
| multiple chains | categorical palette, colourblind-safe, perceptually even |
| **predicted model** | **coloured by pLDDT** |
| group of predictions | coloured by confidence, sorted |

### The predicted-model default is deliberate

**If you load an AlphaFold or Boltz model, the first thing you should see is which
parts to believe.** A uniform colour invites over-trust, the field's current
systemic problem. Overridable, but the default should be the honest one.

---

## 6. Materials and lighting — named, not sliders

For `RENDERER.md` tiers B and C:

```
materials   matte (default) · glossy · metallic · glass · waxy · clay · toon
lighting    three point (default) · flat · rim · dramatic · ambient only
```

`show the protein as cartoon in waxy deep blue`

The material prefixes the colour rather than taking a modifier of its own, so
the phrase reads as one appearance and the canonical form keeps the word order
typed (`GRAMMAR.md` §14, 2026-11-17).

`clay` — AO only, no specular — is the best material for reading shape and almost
nobody knows to build it by hand. Tier A approximates all materials so the look
stays continuous rather than snapping when the camera settles.

---

## 7. The figure owns its background

The app viewport is dark for working; journals want white.

**Resolution: the figure's background is a property of the figure, not the app.**
The working viewport shows the figure's white background sitting inside the dark app
chrome, exactly like Lightroom's canvas. What you compose is what exports, and
nobody is surprised at submission.

---

## 8. Export

### Journal presets

```
export as a Nature single column      # 89 mm, 300 dpi min, 600 for line art
export as a Cell double column
export as a slide                     # 16:9
export as a poster
```

Shipping set: Nature · Science · Cell · PNAS · eLife · ACS/JACS · IUCr · slide ·
poster · thesis.

### Minimum legible type

The exporter **warns, or refuses**, if any label would land below ~5 pt at final
size. A figure whose labels end up 4 pt is wasted work, and no tool currently checks.

### Hybrid vector/raster

Cartoons, ribbons, labels and measurement lines export as **true vectors** via a 2D
projection pass; surfaces and volumes raster; the two composite. PyMOL's output is
always raster, so this is a visible quality difference on any journal page.

---

## 9. Colourblind safety as a live check

Default categorical palettes are Okabe–Ito derived. Plus a
**`simulate deuteranopia`** toggle (and protanopia/tritanopia) — one shader pass,
and it would be used constantly once it exists.

~8% of men have red–green CVD, and the standard red/green apo-holo figure is
illegible to them.

This is also why `ANNOTATION.md` §7 encodes trust as texture rather than colour:
**never put information in hue alone when it can be avoided.**

---

## 10. Style sheets

A named, versioned, shareable bundle of palette, styles, materials, lighting and
export preset.

```
use the Elora style
```

Every figure in a paper matches, and a lab gets a visual identity without
copy-pasting `.pml` fragments between students. Same declarative distribution model
as connectors (`DATASOURCES.md` §1.5) and annotation packs (`ANNOTATION.md` §5) —
three subsystems, one pattern.

---

## 11. Grammar delta

```ebnf
style       := lines | sticks | "ball and stick" | spheres | dots
            |  cartoon | ribbon | tube | worm | trace
            |  surface | mesh | volume | slice
colour      := [step] hue | "grey" percent | hex
            |  "by" property ["from" value "to" value]
step        := pale | light | deep | dark
hue         := red | orange | yellow | lime | green | teal
            |  cyan | blue | indigo | violet | magenta | pink
material    := matte | glossy | metallic | glass | waxy | clay | toon
lighting    := "three point" | flat | rim | dramatic | "ambient only"
decoration  := "with" (carbons | outlines | shadows | carve | probe
            |  hydrogens | sidechains | labels | arrows
            |  hatching | halftone | …)
            |  "with" ("filled bases" | "base blocks" | "a base ladder")
            |  "without" (arrows | bases)
verbs       += "use" style-sheet
```

---

## 12. Shipping order

**v1 — everything needed to make a *correct* figure**
12×5 OKLCH palette · all fourteen styles · transparency · `with carbons` ·
`with carve` · `with outlines` · pLDDT and PAE ramps with explicit frozen ranges ·
auto legends · figure-owned background · journal presets with the type-size check

**v1.1 — everything needed to make a *beautiful* one**
materials · lighting presets · hybrid vector export · CVD simulation · style sheets

**Ramp normalisation and the auto legend are quietly the two highest-value items on
the whole list**, because they fix published-figure errors rather than appearance.

---

## 13. Decision log

| Date | Decision |
|------|----------|
| 2026-12-03 | **HAVING FOUND THE CRYO-EM BLANK, WENT LOOKING FOR THE SAME SHAPE IN THE OTHER STRUCTURE CLASSES.** Two more. A NUCLEIC ACID puts zero points on the Ramachandran plot — it is about the protein backbone and a nucleotide has neither angle — so 1BNA and 1EHZ drew an empty square under *"0 residues · 0 favoured · 0 outliers"*, true and indistinguishable from a plot that failed. And an NMR ENSEMBLE counted points as residues: 1D3Z is 76 residues in ten models and the caption read **"740 residues"**, which a reader takes for the size of the protein and is wrong tenfold. Plotting every model is right — an ensemble's spread is what the plot is FOR — so the caption says *"740 points from 10 models"* instead. **THE TWO SURFACES DISAGREE DELIBERATELY:** `ValidationReport` takes model 1 alone for the RSRZ trace, because ten overlapping CURVES called one curve is a different kind of lie from a scatter showing a spread. |
| 2026-12-03 | **A CRYO-EM ENTRY HAS NO RSRZ, AND THE MATRIX TAB DREW A BLANK PLOT ABOUT IT.** 6VXX reported *"0 residues with an RSRZ · 2979 modelled residues have none"* over an empty axis. Everything worked: the report fetched, parsed and described itself honestly. The reason is chemical — **RSRZ is a real-space R-factor Z-score and measures fit to a density from DIFFRACTION**, so a cryo-EM report carries none. R2 in its purest form: the statement was true, and a blank plot under a true caption is indistinguishable from a tab that has failed. It now names the method and why that method yields no such number. **The shape of the mistake matters more than the fix:** the tab was built and tested against an X-ray entry and an AlphaFold model, both halves worked, and cryo-EM — the second commonest method in the PDB — was a case the design never acknowledged. Three of today's defects came from the panel being exercised on one small crystal structure. |
| 2026-12-03 | **THE LARGE-STRUCTURE PASS: a sequence nobody can read, and a list built eagerly.** 1ATP showed neither, because 53 contact rows build fine and 370 residues fit in a bubble. On 6VXX: *"what is the sequence"* put **1,316 characters** into a 256 pt column — a wall of letters that pushes every other answer off the panel and that nobody reads in that form anyway, when GAWP already has the sequence panel with its ruler. A long chain now gives its length, its ends and a pointer there; a 20-residue peptide still comes whole, because for twenty residues the complete answer IS the readable one. And the contact table built all **285** rows eagerly. **THE PROJECT ALREADY HAD THAT RULE AND IT IS SUBTLER THAN "USE LazyVStack":** `lines` states *lazy only when there is a scroll view to be lazy in*, because `ImageRenderer` gives one no viewport and the transcript once drew NOTHING in `--storeshot` — background rendered, not one line of text, proved by filling it red. A blind swap would have left the table blank in every stored figure, which is the second time today a view fine on screen would have broken a saved one. |
| 2026-12-03 | **SIXTY-THREE COPIES OF ONE SUGAR IS ONE LIGAND.** The panel had only ever been looked at on 1ATP, 370 residues; put the spike trimer through it — 23,694 atoms, 2,844 residues — and all three tabs hold up (NAG drawn at MW 221.2, 156 hydrogen bonds, 2,844 φ/ψ points, 21 outliers). But the card read *"1 of 63"*, and all 63 are NAG, one sugar repeated at every glycosylation site. Marc asked for navigation *"to switch if there are multiple"* and he meant multiple LIGANDS: stepping through sixty-three copies to discover they are the same molecule is not switching between anything. Navigation steps between distinct components now and says how many there are — the spike offers ONE thing to look at, `63 copies bound, best placed at NAG 1 D`; 1ATP offers two rather than three. The ranking still sees every copy, and the one shown is the best placed, because its own contacts earned the position. The change correctly broke an assertion that 1ATP offers three components, which was describing the behaviour just decided to be wrong. |
| 2026-12-03 | **THE LIGAND RANKING FROZE THE WINDOW FOR 13.8 SECONDS ON THE SPIKE TRIMER.** Asked after the main-actor parsing stall: the panel's own computations are cached on the structure revision, but the FIRST call comes from `body`, on the main actor, while the window waits. Measured on 6VXX — 23,694 atoms, 63 bound components, the largest structure in the corpus — `LigandChoice.rank` took **13.82 s**, because it compared each candidate's atoms against every polymer atom in turn. `NeighbourGrid` has been in `Selection` since Phase 1 and does exactly that job: **0.77 s, eighteen times faster, every count unchanged** (1ATP's ATP still 27 contacts at score 116; 2RH1 still carazolol 20 against cholesterol's 13). The other three are fine — contacts 1.24 s, Ramachandran 0.42 s, facts 0.41 s, each including the file parse. **A CORRECTNESS TEST COULD NOT HAVE CAUGHT IT:** the answers were right the whole time and only the time was wrong, so the new test bounds the work rather than the answer. Twice in a row now the defect has been performance, and both times every unit test passed. |
| 2026-12-03 | **THE CHAT ROUTES ITS MISSES THROUGH THE ON-DEVICE MODEL, WHICH PICKS WHICH FACT AND NEVER WHAT IT SAYS.** A term list is a guess about vocabulary: it answered Marc's four questions and missed *"how sharp is the data"*. The model is shown the index's KEYS, never any values, and whatever it replies is looked up — so the value and source a reader sees are the stored ones, and a wrong routing answers a DIFFERENT question correctly with that answer's own source printed beneath it. Naming what each key means took paraphrase routing from 1 of 4 to 4 of 4; the hint is the fact's own `terms`, so it cannot drift. `FactRouting.accept` lives in GAWPData so the one safety-critical rule is exercised by tests rather than by reading a log. **THEN THE GATE FAILED AT 17/18 AND IT WAS MINE:** `View` is `@MainActor`, so `await fetch(...)` resumes there and the parse after it runs ON THE MAIN THREAD — an XMLParser pass over 162 kB, a JSON parse of an N×N matrix, a CIF per ligand, plus the UniProt fixture I had just grown from 6 kB to 161 kB. The check's own comment records being extended from 450 ms to 2 s once before, so raising it again would have hidden a real stall behind a guard that cannot fail. Parses run detached now: 18/18 on four runs and on 1ATP. **Every one of the 2,526 unit tests passed throughout, because none of them draws anything.** |
| 2026-12-03 | **THREE OF THE APP'S FOUR DATABASE FETCHES WERE PARSING A RECORD, MINING IT FOR A CHIP AND DROPPING IT** — the UniProt entry, the Pfam domains and the KLIFS record, all in one function. Swept for deliberately rather than tripped over a fourth time. KLIFS was the costliest: *"is the DFG in or out"* is the first thing a kinase person asks of a kinase structure, and the answer was arriving in every fetch and being thrown away. 1ATP now answers `DFG-in`, cited to KLIFS structure 5902, which is right for PKA with ATP and the inhibitor peptide bound. A structure with no KLIFS record answers neither that nor the kinase name, rather than inferring a conformation from the fold. **GPCRdb IS LEFT ALONE ON PURPOSE:** its data is per-residue segment mapping, TM1 to TM7, which already appears on the sequence ruler where it belongs — a mapping to look at, not a fact to recite. A judgement, so it is written down rather than left as an apparent oversight. |
| 2026-12-03 | **TWO OF THE FIVE SOURCES MARC NAMED FOR THE CHAT TAB WERE NOT IN IT.** He listed *"the PDB header, PDB, UniProt, Pfam, and sequence"*. Pfam was being fetched, turned into chips and dropped — the identical pattern to the UniProt entry, running at the same time — and the sequence was never asked for at all. Both are facts now: 2RH1 answers *7 transmembrane receptor (rhodopsin family)* and 1ATP's chain I gives the PKI(5-24) peptide. **THE PFAM CITATION NAMED THE WRONG DATABASE:** `PfamDomain.accession` is the FAMILY — PF00001 is the rhodopsin-family 7TM receptor — and the label read *"Pfam, for UniProt PF00001"*. The domain was right and the trail led to a UniProt entry that does not exist, which in a panel whose purpose is that an answer traces to whoever said it is the worst defect available. **AND "STILL ARRIVING" WAS REPORTED AS "NOT LOADED AT ALL":** asked a few seconds after a load, the panel said UniProt was absent about a fetch that landed a moment later. True of that instant and misleading as an answer, because a reader told a source is missing stops asking. R2 is not only about wrong numbers — a refusal that misdescribes WHY is a plausible wrong answer too. It also meant the screenshot harness was photographing a refusal about a source on its way: a picture of the harness rather than of the panel. |
| 2026-12-03 | **EVERY CLICK IN THE NEW PANEL TAKES THE SEQUENCE RULER'S OWN PATH.** Marc ruled on 2026-12-02 that a residue click should *"zoom and center on that residue … use 'look at' specs"*, and asked for the Ramachandran points, the contact rows and the ligand card to be *"clickable and interactive with the structure"*. All four wrote a bare `select`: true to the letter of §1 and useless, because it lit a residue that might be anywhere on screen or off it. They now go through `openFromPanel`, which runs the SAME three lines a ruler click runs — sticks, selection, `look at` — so a residue opened from a contact row IS the same open residue as one opened from the ruler: clicking it on the ruler closes it, undo reaches it, ⌘S saves it. None of that would hold for a panel poking the scene with its own select line. A hydrogen bond opens BOTH its residues, since framing half a contact answers half the question. **Found by the whole-panel pass, not by any tab:** each one was correct in isolation, and the inconsistency shows only against the rule the ruler already follows. |
| 2026-12-03 | **THE FACT INDEX WAS BUILT, GATED, AND REACHABLE FROM NOTHING — FOUND BY LOOKING AT ALL SIX TABS AT ONCE.** `StructureFacts` had 46 facts and 20 tests and could be driven only from `gawp-cli ask`: the chat tab had no input box, so nobody using the application could ask a single question. This project's commonest defect, sitting on the headline feature of the panel, and invisible tab by tab — each one looked finished on its own. Tiling all six into one image is what showed it. `ChatRouting` routes a typed line on the grammar's own closed verb list: one of the 26 verbs means a statement and goes to `submit`, so §1 still holds for a line typed into a chat box; anything else is a question, and a trailing `?` overrides the verb because *"show me the cysteines?"* is asking. Pulling that thread found a second instance: `fetchUniProtAnnotations` parsed the entry, mined it for chips and **threw the entry away**, so the function text reached nothing — and *"What is the function of this protein?"* is the one of Marc's four that no local computation can answer. **TWO GUARDS THEN CAUGHT WORK I HAD JUST WRITTEN:** a hardcoded `font(.system(size: 11`, which is the type scale quietly acquiring an exception; and the chat's `TextField` drawn into a `--storeshot` pass, where `ImageRenderer` paints an amber placeholder in exactly the colour `ci.sh` counts — the gate said *"the figure or the command line did not draw"* about a figure that had drawn perfectly, and only opening the image showed the yellow bar. |
| 2026-12-03 | **ALL SIX OF MARC'S MARGIN TABS WORK, AND THE LAST ONE CAUGHT A 404 THAT READ AS A FINDING.** The matrix tab draws a PAE heatmap for a prediction and an RSRZ trace for a deposited structure, chosen by `ExperimentalMethod.isPredicted` rather than guessed. **PDBe'S ENTRY-FILES PATH IS CASE-SENSITIVE and GAWP normalises the other way:** `1atp_validation.xml` is 162 kB, `1ATP_validation.xml` is a 404, and a PDB accession is upper-cased everywhere here because that is how RCSB serves it. The panel said *no matrix: HTTP 404* about an entry whose report exists — R2's plausible wrong answer exactly, since a 404 reads as "this entry has no validation report" and a reader concludes something about the STRUCTURE when the only fact is that the question was spelled wrong. The case requirement is declared on the `Endpoint` so the next caller does not rediscover it. Also: the heatmap was BANDED, cells at fractional offsets drawn half a point oversize overlapping unevenly — a moiré that reads as structure in the data and was entirely the drawing; and loading an AlphaFold model from a scratchpad path did nothing at all, because the app is sandboxed and cannot read outside its container, so there was no structure, no fetch, and a tab that looked merely empty. |
| 2026-12-03 | **THE LIGAND CARD, AND WHAT "NOT CRYSTALLISATION ARTIFACTS" HAD TO MEAN.** Marc's fifth margin tab, with *"not on white, transparent background to match glass"* — one line that settled build-versus-fetch for the whole card, since RCSB's ready drawings are black on an opaque white rectangle and a fetched image has no atoms to click. `LigandChoice` writes the artifact rule down where a test can reach it: size, burial, and the PDB's common additives. **2RH1 BROKE THE FIRST VERSION** — the β2-adrenergic receptor's card opened on CHOLESTEROL rather than carazolol, because cholesterol is 28 heavy atoms against 22 and size was all it trusted; carazolol is the more buried (20 protein contacts against 13), and the lipids a membrane protein crystallises in are additives in exactly the sense glycerol is. They are DEMOTED and not hidden, because some structures are about cholesterol. Checked against four where the subject is not arguable: ATP for PKA, haem for haemoglobin, carazolol for 2RH1, nothing for ubiquitin. **EVERY FETCH CAME BACK `cancelled`** while the request was hung off a `.task` on the margin: a `.task` dies with the identity of the view it is attached to, so the card reported a network error for a request made correctly and then killed by SwiftUI. It starts from the load path now, like every other fetch in the file. ATP draws with MW 507.2 · cLogP −1.63 · TPSA 279.1, each naming its method, with the S-and-P variant in brackets so nobody compares it with PubChem's different figure unknowingly. |
| 2026-12-03 | **THE SIX-FEATURE PANEL, AND THE PLIP TABLE WHOSE DATA WAS ALREADY IN THE MARGIN.** Marc, 2026-12-02: *"a new multi-feature glass panel to the right margin, replacing the current command lists panel … 6 main functions with navigation at the top"*. The script transcript did not go: it became the chat tab's content, which is what he asked for when he said that tab would also drive the structure. **`Interactions.Kind` HAS CARRIED `contacts` SINCE THE PANEL BESIDE IT WAS BUILT**, and that panel drew `kind.count` alone — every hydrogen bond's atoms and distance computed, handed to the view and dropped at the point of drawing, which is this project's commonest defect in the shape that compiles, renders and looks finished. 1ATP gives 53 contacts in 8 kinds and they check against the biochemistry rather than only themselves: Lys72 and Asp184 on the phosphates, Glu121 and Val123 at the hinge, the glycine-rich loop amides, Glu127 on the ribose. **THREE DEFECTS FOUND BY LOOKING AT THE REAL WINDOW:** the table's columns were inconsistent — `Contact.subjectAtoms` is named for its selection but `Measure.hydrogenBonds` fills it with DONOR and ACCEPTOR, so one row read `SER 53 E N / ATP O1G` and the next `ATP N6 / GLU 121 E O`, one table disagreeing with itself about which column is which; two panels in one column both headed *interactions*; and `heavy-atom fallback` on its own line tripled the height of a 53-row table, leaving four rows where twelve fit. **THE REACH GUARD REFUSED THE NEW FILE** until something read it, which is exactly its job — a panel is the easiest possible instance of built-and-unasserted. `--tab` and `--expand` set the same `@State` the buttons write, through the same binding, because a harness flag down a different path photographs what nobody can click. |
| 2026-12-03 | **THE CHAT TAB ANSWERS ONLY WHAT IT CAN CITE, AND EVERY DEFECT IN IT WAS FOUND BY ASKING.** Marc's first margin tab, plus *"make sure the chatbot is extended to include generic questions and not just my specific examples"* and *"chains traditionally includes protein only … DNA and rna would be included"*. `StructureFacts` builds 46 citable facts from the coordinates, the header and UniProt; `Fact.source` is required by the type, so "answer only what you can cite" is enforced rather than remembered, and a question reaching nothing returns nil. **WHAT RUNNING IT FOUND, none of which failed a test:** chains read 7 for 1ATP (the mmCIF LABEL count; the two anyone means are E and I) and that same number made the weight 90.1 Da heavy, exactly five missing peptide-bond waters; the peptide-linkage allow-list answered *"no polymer chains"* for a DNA duplex, fixed by asking the file's own `EntityType` instead; 1BNA weighed 160.0 Da heavy, exactly two HPO3, because the dictionary entries are nucleoside MONOphosphates and its 5' ends are free hydroxyls; *"how many aromatic residues"* answered **"370 polymer residues, 103 waters"** because `aromatic` and `residues` scored alike; *"what is the r-free"* was refused by a panel holding the answer, because a hyphen is not a letter and the term could never match; *"when was it deposited"* answered with the list of DEPOSITORS; R-work was suppressed whenever R-free was absent, so every pre-1995 entry went silent; and **the title was emitted twice, once cited to the coordinates it did not come from** — the worst defect available in a file whose purpose is that an answer traces to whoever said it. **ONE BUG WAS GIVING RIGHT ANSWERS:** `atomNames` is a NAME TABLE and was being indexed with atom indices, which gave the correct 5'-phosphate verdict on both 1BNA and 1EHZ by coincidence — so the duplex weight matching the published 7292.8 Da was luck. It surfaced only because the RNA charge came out −1 instead of −76. Both weights are unchanged by the fix. |
| 2026-12-02 | **THE MATRIX TAB READS TWO FILES, AND ONE OF THEM IS NOT THE ONE THE API OFFERS.** Marc's third margin tab: *"Aligned residue vs Scored residue matrix plot from alphafold.com for modeled structures, for experimental structures, this will display RSRZ vs residue"*. The PAE half is AlphaFold's `*_predicted_aligned_error_v6.json`, same accession and same egress class as the model. The RSRZ half looked like PDBe's `residuewise_outlier_summary`, and that endpoint gives RSRZ as an **outlier flag and not a value** — measured on 1ATP, a list of `outlier_types` per residue with `RSRZ` among them — so a plot built from it is a scatter of ticks where a reader expects a trace. The values are in the wwPDB validation report: 354 residues on 1ATP, −1.556 to 2.592, one above the wwPDB's own threshold of 2. That report also carries **RSCC**, which `STYLE.md` already lists as a colour property and which no coordinate file could supply. **BOTH SHAPES WERE READ FROM REAL RESPONSES**, not assumed, and two measurements prove the PAE matrix is read correctly rather than merely parsed: the diagonal is exactly 0 (a residue aligned on itself, zero by construction — a transposed or ragged read breaks it and a count of values does not), and one pair reads 17.0 Å one way against 10.0 Å the other, so nothing silently symmetrised it. **A REFUSAL WAS REWRITTEN RATHER THAN DELETED:** `colour by PAE` has said *"v1 cannot read it yet"* since Phase 2 and that stopped being true, but PAE is pairwise and colouring one residue still needs a reference the grammar cannot name — so it now says THAT. A refusal naming the wrong obstacle sends someone to fix what already works. |
| 2026-12-05 | **§8'S HYBRID FIGURE NOW HAS A SECOND CONTAINER, AND THE FURNITURE IS DRAWN ONCE FOR BOTH.** `FORMAT` has named `svg` since 2026-11-18 and `export as svg` was refused by name because GAWP had a vector writer and no SVG container for it. It has one: the same `VectorFigure` serialises to PDF or to SVG — cartoon and surface facets as `<polygon>`, the raster layer as an embedded data URI, text as `<text>` so a label stays editable in the illustrator a journal uses. **The legend, the measurement lines and the scale bar go through a shared `FigureCanvas` rather than a second serialiser**, because this is the third format to draw them and the first two disagreed twice: the PDF put labels on top of their own swatches, then drew a one-column key beside the PNG's two. A canvas means every placement decision stays in one copy and only the spelling of a rect, a dashed line and a run of text differs. **Both vector formats now honour the figure's stated GROUND**, which the PDF path filled white regardless — harmless while a raster layer covered it, illegible for a pure-vector figure on a dark ground — and so does the LEGEND, which was `ink: 0.12, dark: false` in the vector writer and `dark: false` in the app's raster path while `gawp-cli` passed the real ground. One rule, four callers, three holding a constant. Both found by exporting `colour the background in black` and looking at the files. |
| 2026-12-02 | **A LIGAND IS DRAWN FROM ITS CONNECTION TABLE, AND FOUR OF ITS FIVE DEFECTS WERE INVISIBLE TO EVERY ASSERTION.** Marc's fifth margin tab, with *"not on white, transparent background to match glass"* — which also settles build-vs-fetch: RCSB's ready-made ligand SVGs are black strokes on a white rectangle, and a fetched image has no atoms to click, which the PLIP table needs. The dictionary's `pdbx_model_Cartn_*_ideal` is no use either: a 3-D conformer projected to a plane folds rings onto themselves. So rings are placed first as regular polygons and everything hangs off them. **What looking at the picture found, none of which failed a test:** (1) all four of dasatinib's ring systems drawn on the origin, because the first ring of EVERY system went to (0,0) and chain growth cannot move a placed ring — placing and growing alternate now; (2) a hung ring laid straight along its bond, over the ring it hangs from — it tries a fan of directions and keeps the clearest; (3) a fused ring placed on the NEAR side of the shared bond, caffeine's pentagon centre at (0.481, 0.376) against its hexagon's (0.500, 0.409) — the side is geometric now, away from the centroid of what is drawn; (4) **the layout non-deterministic**, three runs giving three pictures, because it walked a Swift Dictionary and that order is randomised per process. In every one of those, each atom was present, each bond correct, each ring regular and each bond the same length. What the suite CAN hold, measured over all 39 committed components: bond-length spread 1.0000, closest non-bonded pair 0.720 bond lengths, every ring regular, everything inside the unit square, and two runs identical. The suite says in writing that passing it is necessary and not sufficient. |
| 2026-12-02 | **THE LIGAND CARD'S THREE NUMBERS, EACH BY ITS PUBLISHED METHOD, AND PINNED TO A REFERENCE SET.** Marc, of his BoltzMaker card reading `MW 488 · cLogP 3.3 · TPSA 107`: *"Implement the published method"*. **MW** comes from `_chem_comp.formula_weight`, the entry's own figure. **TPSA** is Ertl 2000: the classic figure sums NITROGEN AND OXYGEN, and PubChem publishes the same method with sulfur and phosphorus added — on dasatinib 106.51 and 134.75, and I told Marc his card disagreed with the literature before working it through by hand and finding it was me holding up the wrong variant. **cLogP** is Wildman–Crippen 1999. **The first Crippen table typed every atom of dasatinib and summed to 3.584 against a published 3.314** — refusing nothing, 0.27 out, which is one or two atoms in the wrong row and is invisible from the number. It was NOT tuned until it read 3.3: one point can be matched by a table carrying two errors that cancel. `fixtures/ccd/ref` holds 37 molecules isolating one environment each, generated by `scripts/make-crippen-fixtures.py` with their reference values beside them, **and ATP and dasatinib are held OUT of it**. Holding ATP out paid twice: it found the phosphate and ether rows (1.43 out), and then found that its anomeric carbon is a METHINE on an aromatic nitrogen where the code had only ever seen a methyl (0.26 out) — Crippen splits those by hydrogen count at −0.0516, 0.1193 and −0.0967. Final: 37 of 37 on both numbers, held-out ATP −1.63 against −1.629 and dasatinib 3.31 against 3.3135. `isPinnedToReferenceValues` stays as a switch, because anyone adding a row should set it back to false until the set covers what they added. An atom with no row refuses by name rather than summing over the rest. |
| 2026-12-02 | **AN INTERACTION IS A ROW, NOT A TALLY — and two of the tallies were counting something else.** Marc's sixth tab: *"Full PLIP table with interaction types, atoms, distances, etc."*. `Interactions.profile` found every pair and kept only a count and a residue list, so the panel could say `hydrogen bonds 22` and not which atoms, how far apart, or which test produced each one. Every `Kind` now carries `contacts`: the atoms on each side, the distance, and what the distance IS — atom to atom for a pair, centroid to centroid for a ring, said in the row rather than left to assume. `count` is `contacts.count`, so the figure above the table and the rows below it cannot drift apart. **Two numbers change, and both were wrong.** `contacts` deduplicated by ENVIRONMENT ATOM, so `hydrophobic 13` meant thirteen protein-side atoms had been touched, which is not thirteen interactions. And a guanidinium has three nitrogens against a phosphate's four oxygens, so one arginine on one phosphate is up to twelve atom pairs inside 5.5 Å and is ONE salt bridge. Both follow PLIP's own collapsing rule now — the closest contact per residue pair — and each criteria line says so, so the number is reproducible from the words beside it. Measured on 1ATP's ATP against its protein: hydrophobic 13 → 9 (18 raw pairs), salt bridges 17 raw pairs → 3 bridges, hydrogen bonds and water bridges unchanged at 22 and 4. |
| 2026-12-02 | **STICKS ARE ELEMENT-COLOURED BY DEFAULT: carbons keep the colour they have, everything else takes CPK.** Marc: *"stick colors should default to showing element colors (C=current, N=blue, O=red)"*. §4 already says this of a LIGAND — "carbon takes the object's theme colour, so a ligand reads as belonging to its structure" — and the rule lived in `Defaults.ligandAppearance`, **which production code never called**: only a test did, which is this project's commonest defect wearing its usual clothes. So a residue opened by a click, the commonest sticks in the app, came out one flat colour with its oxygens and nitrogens indistinguishable from its carbons, and a stick figure that cannot be read by element is a stick figure drawn for nothing. The default now lives in `SceneRenderer` where every selection reaches it, and it is reported on its own line like every other colour decision. **Every statement beats it**: `with <colour> carbons` has already run and more precisely; `colour … by <property>` records its atoms and they are left alone. A plain `colour the ligand in yellow` is NOT skipped — it sets the carbons, which is the `with yellow carbons` idiom said shorter, and §4's own reading of it. Only the BOND styles (sticks, ball and stick, lines): spheres are a space-filling picture whose point is shape. `ElementDefaultTests` fails with the default removed and again if it is allowed to overwrite a stated scheme. |
| 2026-12-01 | **§1's promise about legacy colour names is kept for the names people actually type.** §1 says legacy PyMOL and ChimeraX names are accepted on input and canonicalised; the table behind it held twenty-six, so "purple", "brown", "forest", "skyblue", "gold" and "navy" were refused, and after "in" an unknown colour was read as a scope and answered *nothing in this structure is called 'purple'*. The table now holds the rest of PyMOL's named colours and the everyday English ones. **Each maps to the NEAREST of the sixty stepped hues, by distance in OKLab** — the name's sRGB against the palette in the space the palette is defined in — rather than by eye, so the mapping is a measurement anyone can redo and not somebody's taste. Three kinds of name are handled by rule instead of by entry: a joined step and hue ("darkred", "lightgreen") is read as the two words; "purple" is a synonym for the HUE violet, so that it composes with a step; and PyMOL's element colours and "density" stay out, because each is already a noun (the 2026-11-27 finding in `Vocabulary.swift`). Nothing is added to what GAWP writes: the palette is still 12 hues × 5 steps, and the script records the canonical name. `VocabularyMatrixTests` holds every entry's value to being a colour the grammar writes. |
| 2026-12-01 | **A SURFACE COVERS THE MACROMOLECULE AND NEVER ITS WATER, unless the water is what was asked for.** Marc's ruling: *"surface should be protein only and should never include the waters unless explicitly asked for"*. He was looking at 1ATP covered in white blotches. `show a surface` canonicalises to `show atoms as surface`, `atoms` is every atom in the file, and each ordered water had been given a blob of solvent-excluded surface of its own; the ATP analogue and both manganese ions were sealed inside the pocket as well. The mesh was correct and the atom set was not. The rule is by class and is decided by what the selection CONTAINS, as `fullSizeWater` decides which waters a style named: a selection holding any polymer atom surfaces its polymer atoms; one with no polymer but something other than water (`the ligand`) surfaces that without the waters; one that is water and nothing else surfaces the water. So the explicit route is always one statement, `show water as surface` or `show the ligand as surface`, beside a protein surface or alone. What is left out is REPORTED on the surface's notice line with how to get it back, because a rule that silently drops atoms from a selection is R2's plausible wrong answer. **The canonical form `show atoms as surface` is unchanged**: changing what `show a surface` renders to would move the decoding automaton and the training corpus, and the rule belongs where the atom set is chosen. The rail, the menu and `--surface` already write `the protein`. A second defect surfaced with the first: waters a surface leaves out were still counted as named by an explicit style and drawn at full van der Waals radius, as white balls standing on the surface; they keep the 0.25 Å nonbonded radius now. `SurfaceCoverage` in `GAWPData`; `SurfaceCoverageTests` asserts on the surfaced atom set. |
| 2026-11-17 | Systematic 12 hues × 5 steps palette; no legacy name list |
| 2026-11-17 | Palette defined in OKLCH — equal perceived lightness per step |
| 2026-11-17 | Legacy PyMOL/ChimeraX names accepted on input, canonicalised |
| 2026-11-17 | Closed set of fourteen styles; measurements are not styles |
| 2026-11-17 | pLDDT/PAE ramps follow AlphaFold convention exactly |
| 2026-11-17 | Ramp range is explicit and frozen; no silent per-structure autoscaling in comparisons |
| 2026-11-17 | Every property-coloured figure emits a legend |
| 2026-11-17 | Predicted models default to colour-by-pLDDT |
| 2026-11-17 | Element colouring: carbon takes the object's theme colour, never fixed green |
| 2026-11-17 | Materials and lighting are named presets, not slider sets |
| 2026-11-19 | **Correction, same day: "built and reachable" was true of one subcommand and false of every figure.** The entry below said the five presets were "implemented as a view-space light rig and reached through `--lighting`". `gawp-cli raymarch --lighting` honoured them; `gawp-cli run --lighting` rendered all five **byte-identically**, because the three shaders every figure uses had one hard-coded light and `Lighting.intensities` — carrying the numbers since task 4.14 — was read by nothing. Now wired through the impostor, ribbon and cylinder shaders, with the rig in the camera uniform and the intensities reported on export. Found by testing the claim in this log rather than trusting it. A decision log records what was decided; it is not evidence of what was built. |
| 2026-11-19 | **Lighting presets are built and reachable; their SENTENCE FORM is still unspecified.** §6 demonstrates materials with `show the protein as cartoon in waxy deep blue` and gives lighting no example at all, and §11's delta lists `lighting := …` without showing where it attaches. Materials prefix a colour because they qualify one selection's appearance; lighting is scene-level and has no such slot. Rather than invent a sentence, the five presets are implemented as a view-space light rig and reached through `--lighting`; the grammar attachment is left to the spec. **This is the one §6 capability a script cannot yet state**, which under §1 means a figure using a non-default rig is not fully described by its script — so the default is `three point` and a script that says nothing gets exactly what §6 says it should. |
| 2026-11-17 | The figure owns its background, independent of app chrome |
| 2026-11-17 | Export enforces a minimum legible type size |
| 2026-11-17 | Hybrid vector/raster export; cartoons are vectors |
| 2026-11-17 | Style sheets as a declarative, shareable bundle |
| 2026-11-20 | **`with shadows` applies, instead of naming a CLI flag.** §11's `decoration` production has listed `shadows` since the spec was written and the implementation answered it with *"shadows need the tier C path; use --trace"* — a decoration the grammar accepts, pointing at something the grammar cannot say. It now routes the figure through tier C, and refuses loudly for the styles tier C cannot draw rather than substituting spheres for a ribbon. The v1 decoration list in §12 is unchanged: this is v1.1's "everything needed to make a *beautiful* figure", alongside materials and lighting. |
| 2026-11-20 | **`frosted` is the eighth material, and the grammar kept a second copy of the list.** molart ships `glass` and `frosted` as separate looks; GAWP had only the first, so a figure could be transparent-and-sharp and not transparent-and-soft. Transmission 0.45 against glass's 0.75, roughness 0.70, a sheen rather than a highlight — and not reachable by any combination of the other seven, which `MaterialVocabularyTests` asserts rather than assumes. Adding it exposed a duplication: `GAWPGrammar` sits below `GAWPStyle` and cannot import it, so `Vocab.materials` is a hand-written copy of `Material.allCases` — and it stayed at seven, leaving the material present in the renderer and `in frosted white` unparseable. The two lists are now compared in the one test target that imports both modules. |
| 2026-11-20 | **`with hatching` is the first real stylisation stage, and it had to exist before any artist preset.** v1.1 scope item 5 estimated molart's fifteen painter styles as presets on existing machinery, from counting words in the source — and `posterise` is a boolean on the `toon` material while `hatch` is `HonestyTexture.hatched`, the texture for alternate conformations. There was no post-process stage at all. Hatching rather than a brush or swirl effect because it **cannot move anything**: it re-expresses luminance the renderer already computed, and an effect with nowhere to hide a lie is the cheapest guard against the beautiful-and-quietly-dishonest style this item exists to avoid. Line DENSITY carries the tone — the first version varied only stroke darkness and inked identical pixel counts at luma 200 and 140, which is a screen over the figure rather than hatching. Spacing is physical, scaling with dpi, or a 300 dpi figure hatches four times as finely as a screen-resolution one: the scale bar's mistake in another costume. Ink is the local colour darkened rather than black, so a figure coloured by chain stays coloured by chain and its legend still means something. `with outlines` is applied after, because an outline is the subject's edge and hatching drawn over it would break the line into dashes. |
| 2026-11-26 | **The two exporters disagreed about the order of the pen passes, and the figure shows it.** The row above ends *"`with outlines` is applied after"*; `gawp-cli` applied it BEFORE, under a comment of its own saying that would be wrong, while `GAWPApp` had it right and cited *"the CLI's"* order as its authority. The guard read `GAWPApp.swift` alone. An outline is the subject's edge at a flat ink value, and hatching afterwards reads that ink as deep interior shade and re-inks the line: 1ubq as a toon cartoon with both, 33,569 inked pixels the wrong way against 28,549 the right way, the extra 5,020 being half of the figure's 9,987 outline pixels, and 1.20% of the figure between the two. Every pass that FILLS the subject now runs before the pen goes round it, asserted at both call sites and in pixels. |
| 2026-11-26 | **`with halftone` is the second stylisation stage, and there had to be a second.** v1.1 item 5's own conclusion is that the painter styles need *"a post-process pass first — halftone, ink wash, brush direction, flat-colour segmentation — and the presets after it"*. With one stage the presets are combinations of a single effect with the seven materials and five lightings, which is the "fifteen combinations wearing painters' names" failure the item was written to avoid. Halftone rather than brush direction, of the three left, because it is the one that **cannot move anything** — hatching's criterion applied to the choice of the next effect, not to a style built on it. Dot AREA carries the tone, not dot darkness, which is what a halftone screen is: a radius taken straight from the tone screens a mid grey at a quarter coverage instead of half, measured 0.026/0.306/0.936 against 0.200/0.697/0.982 for the three tones tested. The screen is at 45°, as a press screens a single ink, or the lattice lines up with the pixel grid and reads as scan lines — on a figure made of horizontal ribbons, as a property of the molecule. Both interior passes re-express the shading the RENDERER computed and never each other's ink, which is the row above in its other costume. |
| 2026-11-26 | **`Press` is the second style sheet, and the first on the second stage.** `Ink` is the pen idiom: cel-shaded cartoon, outlines, cross-hatching. `Press` is the press one: flat toon colour, a 45° screen and the same outline. Shipped as a SHEET, which is what makes it structurally unable to move atoms — §10 permits a sheet only `show`, `colour` and `label`, and no verb in that set could. Two idioms on two stages is the shape the remaining presets take; thirteen more sheets on one stage would not have been. |
| 2026-11-26 | **A PDF carries none of the three pen passes, and said it carried all of them.** `with hatching`, `with halftone` and `with outlines` ink the raster buffer; a `.pdf` target discards that buffer and rebuilds the figure out of vector facets. The CLI resolved the format AFTER running them, so `use the Press style` to a `.pdf` announced 78,633 screened and 9,820 outlined pixels into a file with neither, and the app dropped them without a word. A report that is wrong about the file beside it is worse than the silence the pass reporting was written to end: a reader takes the facet count as confirmation that what they asked for is in the file. Both exporters now say which passes the format cannot carry, from one list and one parse of the decorations — the two halves of a rule disagreeing is how the pass ORDER went wrong two rows above. Applying them into the PDF's raster layer was the alternative and is refused for now: §8's hybrid raster layer is for geometry that has no paths, and a screen-space pass over the whole figure would make every hatched PDF a raster one. |
| 2026-11-26 | **§8's promise about vectors was false of the vector format, and of the app in both formats.** *"Labels and measurement lines export as true vectors"*: `FigureFurniture` was written into `gawp-cli`'s raster exporter on 2026-11-25, announced to testers as "measurements and the scale bar export", and referenced from nowhere else. So the PDF — the format the sentence is about — carried neither the measurement nor the scale bar, and the app carried neither in a PNG either, having drawn its measurements in the VIEWPORT through `MeasurementOverlay`. That is the distinction `FigureFurniture` was created to erase, reappearing one layer up. Both renderers now split "draw into a context" from "wrap a context round a pixel buffer", so the PDF draws the same furniture at `scale` 1, its user space being points; placement is the single `MeasurementLines.place` the viewport uses, so the file and the screen agree. The arguments are REQUIRED at all four call sites rather than defaulted, which is `RibbonMesh`'s `arrows: Bool = true` lesson applied before it costs anything. |
| 2026-11-26 | **`with hatching` was typable, un-suggestable, and impossible for the model to produce — for as long as it has existed.** The vocabulary keeps THREE lists of decorations: `Vocab.decorations` is what the parser accepts, `Vocab.decorationHeads` feeds the decoding automaton and the command bar's completions, and `GAWPCorpus.Generator.decorations` is what the model is taught. `hatching` shipped in 1.35 in the first alone, used by the `Ink` style sheet, so `ml/eval/automaton.json` carried transitions for `outlines` and `flat sheets` and none for it, and `constrained.py` masks its logits with that machine. `halftone` arrived the same way this morning and was caught by writing the guard: `decorations` must be a subset of `decorationHeads`, which would have failed on the day. 443 → 447 transitions. Being in the corpus list is a change to the NEXT training round and not to the shipped model, which has seen neither word; thirteen of the parser's decorations are still absent from that list, most of them for a reason worth keeping. |
| 2026-11-26 | **`with flat colour` is the third stylisation stage, and the last one v1.1 item 5's list permits.** The item names four post-process passes and **brush direction is the one that would move ink across the figure**, which is the criterion `HatchPass` was chosen under and which rules it out rather than in. So the machinery is hatching, halftone, flat colour and a wash. This is the one most of the remaining presets need: cut paper, poster and block print are all a figure reduced to a few flat areas of one colour. **It is NOT `toon`'s `posterise`**, which is a boolean inside one material's shader and reaches the toon material alone — a surface, a sphere field or a ramp-coloured cartoon cannot. This quantises the FIGURE after everything is drawn. Lightness is banded and chromaticity is not: the pixel is scaled towards its band by one factor rather than each channel being rounded, or a figure coloured by chain comes back with chains that no longer match their legend. **The bands are centres, not fenceposts** — `i / (levels - 1)` makes the darkest band zero, so every shadow is scaled to black and its colour is gone, which `hueSurvives` caught on the first run with a deep blue reading a red/blue ratio of 0.0. `Cut` is the sheet on it. 447 → 449 transitions. |
| 2026-11-29 | **§5's defaults gain a fourth line: the small molecules open as sticks.** Marc: *"All small molecules, ligands, co-factors and crystallization components should load as sticks by default unless instructed otherwise."* They opened as full van der Waals spheres, which is the wrong default for the thing a reader is usually looking AT — ATP in a kinase site was a grey blob with its bonds buried inside it, and `Defaults.ligandAppearance` has returned `.sticks` since Phase 2 with only a test ever calling it. **It is a LINE, not a renderer setting**, the same argument as the traced default above: the hetero style was state with no sentence behind it, so it could not be read in the margin, replayed, or changed by editing the script. "Unless instructed otherwise" then costs nothing — `notOverwriting` already drops any default whose verb and object the author has written. The line is emitted only when the file has something for it to be about; 1UBQ gets no line, because a default that resolves to nothing is noise. The water is **not** in the set and keeps the renderer's own PyMOL-sized handling: a hundred ordered waters as sticks is a white hedge where the figure was. |
| 2026-11-30 | **A DRAG NOW TRACES, and the refusal that stopped it was stale.** The live path trace was gated on `.settled` because "§2 budgets 8.3 ms for an interactive frame and a traced sample does not fit in it" — written when tier C drew only spheres. A SCRIPTED SPIN was never subject to it, because a spin leaves the tier settled: 1ubq turns 121° while tracing 285 of 286 frames at 59.1 fps. So Marc could watch a figure ray-trace while a script turned it and not while he turned it himself. The budget is measured now rather than assumed: gpu median 11.2 ms still, 12.7 ms spinning, which holds 60 fps and is over §2's 8.3 ms — said out loud rather than redefined. |
| 2026-11-30 | **AND A MOVING FRAME IS ONE SAMPLE, so it must be denoised.** A camera in motion cannot accumulate — averaging across views smears one figure into another — so every frame of a drag or spin is a single path-traced sample: salt-and-pepper noise far worse than the stippling that started this. `Denoiser` already existed for the export, edge-aware à-trous guided by the first hit's normal and albedo, and its own note says "the spatial half is the whole of what applies", which is as true of a moving frame as a still one because it never looks at another frame. Filtered below 16 samples and not above, where it would cost detail rather than remove noise. Cost 1.8 ms. |
| 2026-11-30 | **THE DENOISER MUST NOT TOUCH THE ACCUMULATOR, which cost a figure.** `accumulate` returns its own persistent target — the running mean — and `Denoiser.denoise` ping-pongs into whatever it is handed. Filtering in place destroyed the mean and the next frame accumulated onto its own filtered output: a feedback loop that rendered as saturated red, green and blue blocks on black, with the molecule gone entirely. Found by looking at the figure, which no test would have done. It filters a same-format copy now. |
| 2026-11-30 | **A TRACED FIGURE WAS PAINTED OVER TWENTY FRAMES AFTER IT APPEARED, ON EVERY LOAD.** The live view traced only while `hasSettled()` was false, so the frame after the twentieth sample fell through to the rasteriser and replaced the finished picture with a plainer one. The gate had printed it all along as `tier C 20 of 174 frames path traced live`; nobody read that as 154 frames of overwriting. Harmless while `with shadows` was asked for, and every load once it became the default — from outside, ray tracing that flashes and vanishes. `.settled` alone decides tracing now: settling adds a sample, settled re-presents what `AccumulationPass` already holds, because the naive repair traces forever at 60 fps for an image that cannot improve. 20 of 174 → 361 of 361 at 59.4 fps. |
| 2026-11-30 | **THE RIBBON WAS FLAT-SHADED IN TIER C, and its vertex normals were in the buffer unread.** The closest-hit code took each triangle's geometric normal, which draws the approximation rather than the surface: visible faceting down every helix and strand. The previous comment named the plumbing as its reason — `triangle_data` has to be spelled on the intersector, the function table and the bounding-box intersection function. That is three words and a correct cartoon. Interpolated with barycentric weights, falling back to the geometric normal when a vertex normal is degenerate, since normalising a zero would paint NaN speckle. |
| 2026-11-30 | **AND THE VIEWPORT JUDGED A TRACED FIGURE BY THE RASTER SAMPLE COUNT.** `hasSettled()` defaults to `ExportSampling.settle`, 20 — right for a jittered raster, nowhere near for Monte Carlo, whose noise falls as 1/√N. `ExportSampling.traced` already says tier C needs more and the live path never read it. Marc saw it as stippling on the ribbons. `liveTraced = 256`, higher than the export's 64 rather than lower, because this one is free once reached: the viewport accumulates one sample a frame and then holds the result, where an export pays for every sample. About four seconds of visible refinement after the camera stops, then nothing. |
| 2026-11-29 | **ALL FIVE SCREEN-SPACE PASSES WERE DEAD BY DEFAULT, and each reported success.** `renderTraced` returns `ids: [], depth: []` — a path tracer accumulates radiance and rasterises nothing — so the traced frame said nothing about what was at a pixel. §3's four stylisation passes and `with outlines` all guard on the depth count, so all five returned 0 having touched no pixel, and all five printed their own applied-line anyway. Harmless while `with shadows` was opt-in; the DEFAULT from the day the loader began emitting it into every script, and shipped that way in 1.47 (47). **The gate's four checks could not catch it**, because each matched `[0-9]*` and `0 pixels softened` satisfies that: the check written to prove the wash softened something passed while it softened nothing. Fixed at both ends — the traced frame now carries guides rendered from `traceCam` itself (the trace reframes a perspective copy, so depth from the export camera would be a plausible buffer describing a different image, and every pass would then ink the WRONG pixels, which is worse than zero), and the gate's counts now require `[1-9][0-9]*`. 1ubq: wash 0 → 65,210, hatching 0 → 26,433, halftone 0 → 44,131, flat colour 0 → 66,560, outlines 0 → 7,660. Found by asking why a wash softened nothing, not by a failing test. |
| 2026-11-26 | **`with a wash` is the fourth stage, and the four are one quantity treated four ways.** Lightness as line density, as dot area, in bands, and softened. None of them touches chromaticity, so a figure coloured by chain is still coloured by chain under any of them: that is not a convention observed four times but the reason each effect was picked over the one it beat. The wash is the one that had to be narrowed to keep it — a blur over COLOUR bleeds a ligand's orange into the protein beside it and the legend stops being exact at the boundaries a reader is looking at, so only the lightness is blurred, subject-only, which also leaves the silhouette exact rather than fading it into a halo. **And the article is part of the operand**: `with a wash` arrives as `a wash`, so the exporters' equality test against `wash` was false and the pass parsed, round-tripped, printed "decoration with a wash: not applied in v1" and changed nothing — found by rendering, and now matched the way `probe` and `carbons` already were. 449 → 451 transitions. `Wash` is the sheet, and with it item 5's machinery is complete: brush direction, the last name on the estimate's list, is refused by the item's own criterion. |
| 2026-12-18 | **`colour by heteroatom` IS A CLAIM ABOUT THE NON-CARBONS**, and the first version said it was a scale. ChimeraX's own `color.py` filters element 6 out of what it repaints; PyMOL's `util.cnc` is the same rule; GAWP's `with yellow carbons` is its mirror image. So the scheme hands back the element indices and the RENDERER skips carbon — which means nothing in `GAWPStyle` can tell it from `by element`, and the claim had to be asserted against a built scene. **That test failed twice and both failures were the test**: a flat colour cannot be the probe, because a flat colour and a scheme on one key are mutually exclusive AND the flat pass runs after the scheme pass whatever the script said; and two schemes on one key replace each other, because `colourSchemes` holds one per selection. The version that holds uses two selections, asserts both halves, requires the two schemes to differ on fifty-plus atoms so "unchanged" cannot pass it, and carries a control proving `by element` does repaint carbons. The figure also announced *"auto-scaled"* until `heteroatom` joined `element` and `chain` as categorical — §4 rule ②'s fault inverted, found by reading the CLI's own output rather than by a test. **Left open and recorded:** `colour atoms in red` then `colour atoms by heteroatom` discards the red, under a rule whose stated reason — that otherwise the renderer would have to choose — does not hold here, since the two partition cleanly. `color grey, all` then `util.cnc` is the canonical PyMOL workflow, so this is worth a ruling; exempting it also needs the flat pass to stop overwriting scheme-painted atoms, which is a change to pass ordering rather than to one rule. |
| 2026-12-18 | **A `show` DECIDED WHICH `colour` WON, and the figure disagreed with its own script in silence.** `show the protein as cartoon` / `colour atoms in red` / `colour the protein in blue` drew a RED cartoon, with both colour statements reported as applied. `SceneState.inOrder` sorted by `assertionOrder` — a subject's FIRST mention BY ANY VERB — so the `show` claimed `the protein`'s number before either colour ran, and the protein's blue painted before the earlier, broader red. Adding `hide atoms` in front made it come out blue, which is the right answer by accident: one added line, nothing else changed, opposite result. **The same trap was found in `SceneRenderer` before and fixed on one path only** — the visibility loop walks `scene.script` and says in a comment that `assertionOrder` was its first two failed attempts; the seven colour, style, material, transparency and carve loops twenty lines away were left on it. **`RenderOrderTests` already asserted the right property and could not fail**: every script in it is colour statements and nothing else, so first mention and last colouring are the same statement. The order is stamped at each dictionary WRITE now, per field, and `assertionOrder` was deleted rather than left beside the new map — a first-mention clock that still compiles is what the next person reaches for. Ordering by LAST mention is the obvious repair and is also wrong (a trailing `show atoms as spheres` brings the red back), so that direction has its own test, which passed before the fix. |
| 2026-12-18 | **A REFUSAL NAMED SIX OF THIRTEEN, and the type carrying it is reached by nothing.** `SceneError.unknownRamp` is what a figure built from `colour the protein by bananas` reports, and its advice — "pick a property with a convention (pLDDT, PAE, B-factor, conservation, charge, RMSF)" — was a hand-written copy of a list `Ramps.default(for:)` had grown past. Occupancy, chain, secondary structure and rainbow had been missing since each was added; depth, flexibility, RSCC and RMSD joined them within hours of starting to draw. **Advice naming half the answers reads as though the other half do not exist**, and sends somebody to ask for a feature that shipped. It reads `Ramps.conventionalProperties` now, with `RampTests.theRefusalNamesEveryRamp` failing in both directions — a drawable property dropped from the list, and a list entry with no ramp. The user-facing refusal on the render path, through `ColourProperty.names`, was already complete and names all twenty-one. **And the finding underneath:** `GAWPRender.Scene` carries a whole second implementation of statement application beside `SceneState`/`CommandLayer`, and nothing names it — not the app, not the CLI, not `GAWPRender` itself, only `SceneTests`. `ReachabilityTests` misses it because `var body: some SwiftUI.Scene` satisfies its `\bScene\b` search; the guard written to catch an unreachable feature was blinded by Apple naming a protocol the same word. Recorded, not patched: whether that type is dead or is an API the app never migrated to is an architecture question. |
| 2026-12-18 | **A NEGATIVE CONTROL CAME BACK GREEN, and what it found is that one edit had two halves and only one was guarded.** `Flexibility.perAtom` was changed to normalise to 0…1 and `Ramps.flexibility` was given the matching domain, in the same edit, because a 1UBQ figure's key had no entries and its caption read *range 0–26* — a contact count. Reverting the NORMALISATION broke nothing: `ComputedColouringTests.theyDraw` still saw nine distinct slots and a spanning range, because `ColourScheme.indices` and `effectiveRange` both auto-scale to whatever the data happens to be. The test had been covering the domain, which is the other half. **So a declared domain now gives a property TWO sources for one scale** — the domain, which `legend()` draws, and the data span, which the caption states — and a figure whose key reads 0–1 over a picture spanning 0–26 is a key that lies about the figure beneath it. The invariant holding them together is that the auto range must lie INSIDE the declared domain, and `theKeyAgreesWithThePicture` is the guard; it fails for its own cause, which `theyDraw` did not. |
| 2026-12-18 | **A KEY WITH TWO ENTRIES UNDER A NINE-COLOUR FIGURE, and the guard that allowed it.** The RSCC legend read `0 / 1 / well supported` beneath a figure with nine distinct slots in it, because the tick decimals were `Int(-log10(step)).magnitude` — truncation, so every tick of a 0…1 ramp rounded to a whole number. `RampTests.legends` asked only that the entries were not EMPTY, which is the assertion that let it through. The fix is exponent-based, and it had its own off-by-one: clamping to zero BEFORE adding the place a 2.5-step needs gave `0.0 Å²` … `100.0 Å²` on the B-factor key, where the step is 25 and 2.5 × 10¹ is an integer. Every declared domain was simulated through the tick arithmetic in one pass to catch it. Two guards go with it — every continuous key has at least four entries and no repeated label, and §4's hard threshold marker must sit BETWEEN the ticks it falls between, reading its value from `DensitySupportCriteria` rather than a second copy of 0.8. |
| 2026-12-18 | **§4's RSCC ROW HAD NO IMPLEMENTATION AT ALL, and the ramp I wrote for it was then the wrong one twice over.** `git show HEAD:Sources/GAWPStyle/Ramp.swift | grep rscc` returns nothing: the row had specified a default ramp for a colouring that did not exist, so there was no ramp to be wrong before today. The table reads *"density support (RSCC) | sequential with a hard threshold marker"*. My first version was red → yellow → green — the colouring validation reports use — and `sequentialRampsAreMonotonic` failed it on the first run. Reading the row the guard pointed at showed the ramp was ALSO missing the second half of its own specification: `Ramp` had no way to mark a threshold, so a figure's key could not draw the line the whole figure is read against, and no test could have caught that because nothing could express it. The marker is a field now, and the legend inserts it in order, at the ramp's own colour for that value — so the key shows which side of 0.8 each colour falls on rather than introducing a colour the figure does not contain. **AND THE LINE COMES FROM `DensitySupportCriteria`, not from a literal.** 0.8 appears in the key and in `select residues well supported by density`; two copies of it is a figure and a selection that can disagree about which residues are good. **The spec's sequential ramp is also the better one here, for a reason this project has a feature about:** red against green is the one pairing eight per cent of men cannot separate, and a validation figure is read for WHERE the bad residues are. **A second ramp was caught in the same run:** `flexibility` declared no domain, so its legend came back with NO ENTRIES and the note "no range" — a colour bar nobody can read — and the figure it did draw was captioned *range 0–26*, a contact count. The quantity has no units and no absolute scale, so it is reported as what it is: a relative ranking inside one structure, normalised to 0…1, with the ramp's domain to match. |
| 2026-12-18 | **THE RULE THE ROW BELOW SETTLED IS AMENDED, and three of §3's own decorations had been unsayable the whole time.** That row ends *"the filter claims the word first, and the decoration takes it only when no filter wants it"*, which was right and decided nothing: no decoration name was also an entity name, so the guard never chose. `the bases` — Marc's ruling of 2026-12-18 — gave it a collision, and the enumeration `decorations ∩ entity spellings` turned up THREE: `bases`, `hydrogens` and `sidechains`. So `show the nucleic acid as cartoon without bases` (§3's table, and GAWP's own menu), `show the protein as cartoon without hydrogens` and `… without sidechains` all answered *Expected end of statement, found "without"* — the exact symptom the row below was written to cure, in the same clause, for the three words where it mattered. **The amendment: precedence applies only where both readings are available.** In MODIFIER position, after `as cartoon` has stopped the noun phrase's filter parse, a filter cannot attach at all — so "the filter wins" was not handing the sentence to the filter, it was refusing the sentence. Both readings are reachable now, each in its own position: `show the protein without hydrogens as cartoon` is a filter on the noun phrase, `show the protein as cartoon without hydrogens` is a decoration on the style, and each renders back as itself. |
| 2026-11-21 | **`without arrows` is in §3's list and the grammar could not say it.** Three words into the decoration table and the parser answered *Expected end of statement, found "without"* — `without` was claimed only by the selection filter (`without hydrogens`, GRAMMAR.md §5.4). So `Decoration.withoutArrows` existed, was mapped in `Scene.decorations`, had a test asserting how it spells itself, and named a phrase nobody could type. It was worse than unwired: `RibbonMesh.build` took `arrows: Bool = true` and **all five of its call sites used the default**, so even a statement that could be said would have changed nothing. Both halves are fixed by one mechanism — `RibbonOptions`, a single value carried from the script to the mesh, so that a new cartoon option cannot be half-wired. The `without` ambiguity resolves exactly as `with` already does: the filter claims the word first, and the decoration takes it only when no filter wants it. |
| 2026-11-21 | **The four nucleic-acid base options are decorations, not styles.** §2's set stays closed at fourteen. A base shape is not a representation of the polymer — it is a setting on the cartoon, which is how PyMOL (`cartoon_ring_mode`), ChimeraX (`nucleotides`) and Mol\* all factor it too. Adding `ladder` or `slab` as a fifteenth and sixteenth style would have reopened a set whose whole justification is that PyMOL's representations accumulated and overlap. |
| 2026-12-07 | **A grey resolves to a grey, because the table has had grey slots since the day this was first wrong.** `PaletteTexture.indices()` appends a block of greys and explains why: a desaturated colour has no near hue, so it landed on green, and "a wrong answer that looks deliberate". The block was added and `nearestPaletteIndex` was never changed to search it, so every grey in every scheme still snapped to a hue: grey 80% → slot 17, r0.60 g0.84 b0.63. `colour the protein by hydrophobicity` drew its neutral band pale green under a legend whose swatch is grey — a figure contradicting its own key, which §4 calls the one failure this tool cannot have. The search now walks the greys too. Slot 0 stays out of it: it holds grey 80% but means "the style's default", so resolving a written grey onto it would follow the style rather than the sentence. |
| 2026-12-07 | **THE CARD DREW THE LIGAND TWICE AS WIDE AS IT WAS WORKED OUT.** Marc: *"fix the ligand rendering so the bonds and angles look chemically correct, the structure is squished and not a correct projection."* `LigandDepiction.finish` normalises to the unit square with the aspect kept — one `span`, one `scale`, both axes — because a skeletal drawing is only right if every bond is the same length and every ring a regular polygon. The card then multiplied x by its canvas width and y by its height, 260 and 130 points, so ATP reached the screen with its horizontal bonds **exactly 2.000** times its vertical ones and its bond angles a mean of 14.9° and a worst of **35.4°** from the geometry the layout computed: a 120° aromatic angle drawn at 84°. **Every test of this was green**, because the suite and `gawp-cli component --depict` both read the unit coordinates, which were right all along; the one step between them and the screen lived inside a `Canvas` closure where nothing could measure it. The arithmetic is now `Layout.placement(inWidth:height:inset:)` in GAWPData, fitting the CONTENT's box with one scale so a wide molecule still crosses a wide card, and `LigandDrawnGeometry` measures drawn bond lengths and drawn angles at four box shapes including the card's own and its transpose. One of those tests runs the OLD mapping through the same checks and insists it fails them, so the suite cannot quietly stop testing. |

| 2026-12-14 | **`with ambient occlusion` is a decoration, and it always was — in three places out of four.** `Decoration.ambientOcclusion` carries it, `Style.canonical` renders it, the completions offer it, and `GrammarVocabulary.decorations` did not list it. So the app suggested a phrase the parser then refused as "neither a decoration GAWP draws nor a filter it computes", which is worse than never offering it. It selects `Lighting.ambientOnly` — §6's pairing with `clay`, shape read by occlusion with no key light — a mode that worked and could be reached only through the CLI's `--lighting`. The app has no flags, so the app could not ask for it at all. **Three paths trace** and the lighting is chosen once, in `TracedFigure.lighting`, because a lighting picked in one of them is a figure that changes when you export it: the live viewport passed no lighting and was always three-point. |

| 2026-12-14 | **§11 defines `lighting` and no production references it.** The vocabulary was specified and the sentence was not, so all five modes worked in the renderer and four could be reached only by the CLI's `--lighting` flag — the app, which has no flags, could not ask for them. §12 lists "lighting presets" as a v1.1 item beside materials and style sheets, both of which ship. Spelled as a decoration (`with rim lighting`, `with dramatic lighting`, `with flat lighting`, `with three point lighting`), because that is how `with ambient occlusion` already arrives and a figure should not have two grammars for one idea; `ambient only` keeps its own spelling. In the completion HEADS list too, which `AutomatonSyncTests` asserts: `with hatching` was typable and unsuggestable from the day it shipped. |

## 2026-12-15 — the helix, and a PyMOL formula that does not travel

Marc: *"while you are looking make the helices more like pymols"*.

One thing changed and one thing did not, and the second is the interesting
one.

**Changed: the section is a true ellipse.** PyMOL's default helix is
`cCartoon_oval` — `cartoon_fancy_helices` 0, `cartoon_cylindrical_helices` 0 —
and `CartoonExtrudeOval` calls `ExtrudeOval(ex, quality, cartoon_oval_width,
cartoon_oval_length)`, 0.25 by 1.35. GAWP already had those dimensions and
drew them as a superellipse at exponent 5: a rounded rectangle, which is a
shape PyMOL uses for no cartoon kind at all. It is 2 now. On 2RH1 that moves
0.68% of pixels — real, and small.

**Not changed: where the face points.** `RepCartoonComputeRoundHelices`
(`cartoon_round_helices` is 1) estimates a point on the helix axis from four
consecutive Cα,

```c
add3f(v1, v4, t0);  add3f(v2, v3, t1);
scale3f(t0, 0.2130F, t0);  scale3f(t1, 0.2870F, t1);
add3f(t0, t1, t0);
```

— the weights whose radial parts cancel over the 300° that four Cα span — and
takes the face as `cross(axis direction, tangent)`. GAWP uses
`Cα(k) − midpoint(Cα(k−1), Cα(k+1))`. Four points average a residue of noise
where three see it, so I ported PyMOL's and measured the residual roll per
sample, bisector against the port:

    2RH1  sd 0.86° max 10.69°  |  sd 4.17° max 64.43°
    1N8Z  sd 2.10° max 18.24°  |  sd 6.66° max 62.28°
    1UBQ  sd 1.25° max  7.18°  |  sd 9.05° max 65.03°

Five times the spread and steps that reverse. The reason is in the cross
product: along a helix the axis and the chain tangent are separated only by
the pitch angle, so their cross product is short and its direction is mostly
whichever estimate is rougher. PyMOL survives that because it computes ONE
window per helix and back-fills the four Cα behind it from that single axis
step. Computing it per control point, which this builder must, feeds the
estimate's own jitter straight into the face.

So it was reverted and the numbers are in the comment above `outward`. This is
the counterweight to the arrow entry below: reading the reference
implementation was worth four rounds of guessing there, and here the same
reading produced a change that had to be measured and thrown away. A formula
does not necessarily travel out of the loop it was written for.

## 2026-12-15 — the arrow is PyMOL's, line for line

Marc, with a screenshot of two cyan β-arrows: *"they still look bad, arrows
should be crisp and clean like this pymol example attached, take a deep dive
into pymol to learn how it does it"*, and then *"while you are looking make
the helices more like pymols"*.

So I stopped designing an arrowhead and went and read
`layer1/Extrude.cpp` and `layer2/RepCartoon.cpp`. Four things were different,
and the first one is the one that mattered.

**1. The head tapers to a point, and only the broad dimension moves.**

```c
subN = I->N - sampling;                                    /* head = 1 residue */
if (a == subN) scale3f(s0, 0.50F, s0);                     /* the waist */
s0[2] = s0[2] * ((1.5F * ((I->N - 1) - a)) / sampling);    /* the head */
```

`ExtrudeRectangle` writes x, y, z in that order, so `s0[1]` is
`cartoon_rect_width` (0.40, the half-THICKNESS) and `s0[2]` is
`cartoon_rect_length` (1.40, the half-width across). Nothing in the arrow path
multiplies `s0[1]`. The head keeps the strand's full thickness all the way to
a tip of exactly zero width, and the section never changes shape.

GAWP's `arrowProfile` had, since the 2026-12-13 "the second arrow was a
flare" fix, interpolated half-width, half-thickness AND the profile exponent
toward the loop's circle across the head. That removed the flare by removing
the arrowhead: what it draws is a leaf. Three separate fixes had been aimed at
the *flare* and none at the *head*, and the leaf is what Marc has now objected
to four times.

The flare was real. PyMOL does not have it because **PyMOL never joins the
two**: `CheckExtrudeContigFlags` raises `extrudeFlag` wherever the cartoon
type changes, and `prioritize(a, b)` returns `cCartoon_loop` for two different
types, so a strand and the loop after it are separate extrusions sharing one
point and no band. `RibbonMesh.build` now breaks its triangle strip at the tip
for the same reason and caps the cut with a fan. The caps are collected and
emitted after the segment's rings are down, because the strip indexes rings as
`base + offset * m` and a vertex appended between two rings shifts every ring
after it — that one was caught by reading the indexing before rendering, not
after.

The emitted silhouette now matches PyMOL's digit for digit:

    GAWP   1.000 0.500 1.312 1.125 0.938 0.750 0.562 0.375 0.188 0.000
    PyMOL  1.000 0.500 1.313 1.125 0.938 0.750 0.563 0.375 0.188 0.000

**2. A strand is a true rectangle, and a helix a true ellipse.**

`ExtrudeRectangle(ex, width, length, 0)` emits `Ns = 8`: four corners, each
listed TWICE so each copy carries its own face normal, `(0,±1,0)` and
`(0,0,±1)`. The duplication is the whole trick — a shared corner averages two
faces and shades the edge round. `cartoon_flat_sheets` is 1 by default, so
that IS a PyMOL strand. The default helix is `cCartoon_oval`
(`cartoon_fancy_helices` 0, `cartoon_cylindrical_helices` 0), and
`CartoonExtrudeOval` calls `ExtrudeOval(ex, quality, 0.25, 1.35)` — a true
ellipse.

GAWP drew both as a superellipse at exponent 5, a rounded rectangle, which is
a shape PyMOL uses for no kind at all. `RibbonMesh.rectangleSection` now
builds the sheet's ring from corners with per-face normals, sixteen points
rather than eight because every ring in a strip must have the same count as
its neighbours. The helix exponent is 2.

**3. The sheet-flattening pass, and the control that said what it is for.**

`RepCartoonFlattenSheets` runs `cartoon_flat_cycles` (4) rounds of a 3-point
box average over the Cα points AND the orientation vectors, re-orthogonalising
each round. GAWP had the first half at λ 0.55 × 3 and neither of the others.

I added the missing half believing it was the fix for a twisting plank. **It
is not, and the control is in the doc comment above `flattenSheets`.** With
the pass at 4 cycles and at 0, the total residual roll along a strand —
measured about the tangent, so that curvature scores zero — is 153.0° against
153.6°, 97.9° against 97.9°, 171.5° against 174.2°. What moves is the worst
single step, down by a third to a half. The ~26°/residue that remains is the
sheet's own right-handed twist: it is in the coordinates and PyMOL draws it
too. The pass stays, because it is PyMOL's and because smoothing the steps
matters once a ring is four flat faces — but the comment now says that
instead of the thing I assumed.

That is the second time in two days a number was read as evidence for the
mechanism I had in mind rather than measured against its own absence. The flat
caps were the first: I was sure the blocky junctions were open strip ends,
added the caps, and the render came back unchanged.

**4. What the tests used to say.**

Seven tests failed on this change and every one of them encoded a behaviour I
had deliberately replaced — `ArrowIntoLoopTests` entire, the strand profile's
`widthScale(tail: 1) == 1`, and two mesh counts. They are rewritten as a
conformance suite against the three quoted PyMOL lines, so the numbers are
read off `Extrude.cpp` rather than off the implementation being tested.

One of them was measuring the wrong thing and had been since it was written:
`width()` in `RibbonMeshTests` was `distance(p(0), p(sides/2))`, which is the
width only while the section is a superellipse with point 0 at its widest. On
a rectangle ring point 0 is a corner and point n/2 the corner diagonally
opposite, so it returned the diagonal with the thickness mixed in. It now
projects the whole ring onto the binormal, which is honest for any section.

## 2026-12-15 — an arrowhead with no shaft is a spearhead in a loop

Marc: *"strands still have bad looking double arrows, this is the 4th time
this has been requested for a fix, so do a deep dive and fix it now"*.

**The three fixes before this one all answered the wrong question.**
2026-12-11 made the arrow flare at all; 2026-12-13 stopped its tip pinching
to nothing and flaring back out; 2026-12-14 stopped one strand's run being
cut at an `E`/`B` junction. Each repaired a mechanism that put a SECOND
head on one strand. **None of them asked which runs deserve a head.**

Every sheet run got one, and a run can be a single residue. DSSP writes `B`
for a residue whose only bridge partner is on no ladder — a β-bridge, which
by its own definition is not a strand — and they land scattered through the
loops. The width profile the mesh actually emits for a one-residue run,
measured sample by sample in Å of half-width:

    0.25 0.34 0.49 0.68 | 1.23 1.30 1.25 1.11 0.89 0.62 0.38 0.20 | 0.68 0.49

A flare from the loop to five times its width and a taper back to a point,
all inside one residue. There is no plateau for the barb to step off, so
what gets drawn is a **spearhead floating in a tube** — and when one lands a
residue or two from a real strand's tip, the figure has two arrowheads in
it. Photographed on 4CHA before and after: the pointed blades hanging off
the loops are gone and the ribbon runs through smoothly.

**62 of them across the five fixtures** — 34 of 1N8Z's 113 heads, 16 of
4CHA's 46, 9 of 9PAP's 18, 2 of 1UBQ's 7, 1 of 1HVR's 22. Not one structure
anybody had looked at was free of it. Every one-residue run in all five is
`allB`; every run containing an `E` is two residues or longer.

Arrowheads within three residues of the one before, before → after:
**1N8Z 12 → 3, 4CHA 2 → 0, 9PAP 2 → 0, 1HVR 1 → 0**, 1UBQ 0 → 0. 0.23% of
the 4CHA figure's pixels move. The three that remain in 1N8Z are a genuine
two-residue ladder three residues after a longer one — LEU46/TYR49 and
ASN137/TYR140 of chain A, LYS150/PHE153 of B — and suppressing those would
delete a real strand rather than a drawing artefact.

**Why the gate was green for all of it.** `ArrowRunTests` asserts barbs
never outnumber sheet runs. Each of these 62 WAS one barb on one run, so
the assertion was true the whole time. The defect is not how many heads a
run gets; it is whether the run is long enough to carry one. The new test
asserts that every head has at least two residues of run behind it, over
all five fixtures, with the rule removed by hand as its control — it fails
on all five — and a second control asserting those fixtures really do
contain one-residue runs, so it cannot pass on files that could never show
it.

**The rule is a SHAFT rule, not "`B` gets no head".** The geometry is what
fails: a one-residue `E` run, were DSSP ever to write one, would draw the
same spearhead. `markArrows` leaves `arrowTail` at `.infinity` for such a
run — which is already how "no arrow" is spelled, since `widthScale` and
`arrowProfile` both guard on `tail < 1` — so the run keeps its own
cross-section and `blendedDimensions` eases it into the loop at both ends,
symmetrically. A bridge is still drawn flat and still reads as `B` on the
secondary-structure track. Nothing points.

## 2026-12-14 — two arrowheads, and six menu items that did nothing

Marc: *"strands still look bad with double arrow heads"*.

**The second arrowhead.** `RibbonBuilder.markArrows` broke a run wherever
the sample KIND changed, and `E` and `B` are two kinds. `DSSP.assign`
writes ladders first and isolated bridges second, and its `set` only ever
fills a residue still marked coil — so a bridge lands exactly where a
ladder stops, which is a strand's own end. The run was cut there, the `E`
part counted as running into a loop because something followed it, and it
grew a barb mid-strand; the one-residue `B` after it grew a second. Two
arrowheads, a residue apart, inside one strand.

Measured on the fixtures: 1N8Z has 7 such junctions in 113 sheet runs.
1UBQ, 1ATP, 2F6J, 1FBV and 1HVR have none, which is why it survived —
every structure anyone had looked at was a structure that could not show
it.

`SecondaryStructureKind.isSheet` is the predicate `GRAMMAR.md` already
uses, and `arrowProfile` accepts both kinds identically, so the two were
never meant to be told apart here. `intoLoop` now means what its name
says. `ArrowRunTests` asserts barbs never outnumber sheet runs in 1N8Z,
with the old line restored by hand as the positive control — it fails.

**What this is not.** The width profile along a strand end is a single
arrow and always was: a plateau at the shaft, one step out to the barb,
one taper to the loop. A first measurement suggested two peaks and that
was my detector reading tent-filter ripple of ±0.01 Å as a feature.

**Six menu items that parsed and did nothing.** `cartoonOptions` reads a
cartoon's decorations off the statement carrying its `as <style>`
modifier — they belong to the statement that set the style, so a base
option cannot outlive it. A decoration on a line of its own belongs to no
style statement and is read by nobody.

The Decoration and Bases submenus added on 2026-12-14 wrote exactly that
form. Measured: `show the nucleic acid with base blocks` alone moved
**0.00%** of pixels; with `as cartoon` in it, **4.64%**. `without arrows`
alone **0.00%**; attached **1.06%**. The control for the differ is 16.67%
on two figures that really differ.

`DecorationMenuRouteTests` passed all six, because it asks whether a route
exists and whether the sentence parses. Both were true throughout. A
sentence that parses is not a sentence that acts, and that is the whole
lesson: `CartoonOptionMenuTests` now requires any menu sentence carrying a
cartoon-only decoration to name its style, and its own positive control is
the shipped form.

With the style named, the pair is reversible — `as cartoon with arrows`
after `as cartoon without arrows` returns the figure to 0.00% from the
default, because restating the style resets the options.

**And the note was about the wrong decoration.** `without arrows` fell
through `ExecuteScript`'s base-decoration branch and was answered with
"this structure has no nucleic acid, so there are no bases to draw". It
had been applied, on a protein that has no bases and was not asking. **FIFTH INSTANCE, 2026-12-18:** `AppSurfaceTests.appDerivesMaterial` matched the whole call expression `scene.inOrder(scene.materials).last`, and failed when `inOrder` gained the field whose order it wants — an edit that changed nothing about which material wins. The pattern leaves the arguments open now. It stays a source test because `GAWPApp` is an executable target the tests cannot import, which is the real reason this class keeps recurring here.
