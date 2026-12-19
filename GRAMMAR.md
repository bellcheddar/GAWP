# GAWP Command Grammar — Specification v0.1

**GAWP** · Graphical Atomic Workbench for Proteins
Status: design draft · 2026-11-17 · Marc C. Deller

---

## 0. Thesis

The command language is plain English that a **parser** handles deterministically.
The LLM authors it; the LLM never executes it.

Everything in this document follows from one goal: a `.gawp` script must be
simultaneously **readable prose** and an **exact machine record** — reproducible
byte-for-byte in ten years, offline, with no model present.

---

## 1. Why not PyMOL / ChimeraX

```
select site, byres (polymer.protein within 5 of (resn ATP and not elem H))
```

Seven specific failures:

| # | Sin | Consequence |
|---|-----|-------------|
| 1 | Punctuation soup (`,` `()` `.`) | unreadable to newcomers |
| 2 | `,` overloaded — arg separator *and* name delimiter, position-dependent | silent misparse |
| 3 | Cryptic stems — `resn`/`resi`/`elem`/`byres`/`polymer.protein` | memorisation tax |
| 4 | Mixed fixity — `byres(...)` wraps, `within 5 of` infixes | no mental model |
| 5 | Boolean precedence without parens | **silently wrong selections** |
| 6 | Hidden state — meaning depends on which objects are loaded/enabled | scripts not portable |
| 7 | Untyped — errors surface as empty selections, not messages | undebuggable |

The **verbs were never the problem**. `show` / `hide` / `color` are fine.
The problem is the **noun phrases**. That is where this grammar spends its budget.

ChimeraX's `#1.2/A:45-67@CA` is tighter but is a *path specifier* — dense,
learnable, opaque, and it leaks the data model into the user's face.

---

## 2. Architecture — two tiers, mandatory echo

| Tier | Input | Handled by | Deterministic |
|------|-------|-----------|---------------|
| **1 Canonical** | controlled English | plain parser, **no model** | yes, forever |
| **2 Freeform** | anything the user says | small LLM normalises to Tier 1 | model-dependent, **always echoed** |

Controlled natural language = a formal grammar whose terminals are English words.
Reads like prose, parses like code. Precedent: Gherkin, SQL, **Inform 7**.

### The AppleScript trap
AppleScript reads like English and is miserable, because you can never predict
*which* English works and there is no visible canonical form to learn from.

GAWP avoids it by **always echoing the canonical line**. The user learns the
dialect by osmosis. The model proposes; the script records.

### Consequences
- scripts replay identically with no model, offline, on any hardware
- scripts are verifiable by reading — no inference required
- the model can be swapped or upgraded freely; scripts never rot
- any claim the model makes must come from a tool call, with provenance

### Input ergonomics
Abbreviate on input, prose on output. Experts must not feel patronised.

```
you type:     h wat >5 of lig
script says:  hide the water more than 5 Å from the ligand
```

Units canonicalise too: `5A`, `5 ang`, `5 angstroms` → `5 Å`.
British and American spellings both accepted (`colour`/`color`); canonical is
whichever the user's locale prefers, stored consistently per-script.

---

## 3. Sentence shape

```
VERB  the THING  [as STYLE]  [in COLOUR]  [with MODIFIER]  [over FRAME-SCOPE]
```

```ebnf
statement     := verb object-phrase? modifier* frame-scope? comment?
              |  "call that" name
              |  "call those" name
              |  "re-resolve" name

comment       := "#" text
```

One statement per line. Indent to continue a noun phrase:

```
select charged residues in chain A
    within 8 Å of the ligand
    not buried
call that the rim
```

---

## 4. Verbs — closed set of 16

| Verb | Shape |
|------|-------|
| `load` | `load 1abc` · `load mutant.cif as the mutant` · `load x.pdb with x.xtc as the simulation` · `load smiles CC(=O)Oc1ccccc1C(=O)O` |
| `show` | `show NOUN [as STYLE] [in COLOUR] [with DECORATION]` |
| `hide` | `hide NOUN` |
| `colour` | `colour NOUN in COLOUR` · `colour NOUN by PROPERTY` |
| `select` | `select NOUN` → sets the `that`/`them` register |
| `call` | `call that NAME` · `call those NAME` |
| `measure` | `measure KIND between NOUN and NOUN` |
| `align` | `align NOUN to NOUN [by their ATOMS]` |
| `unalign` | `unalign STRUCTURE` |
| `compare` | `compare STRUCT to STRUCT [by PROPERTY]` |
| `label` | `label NOUN with PROPERTY` |
| `look at` | `look at NOUN [from DIRECTION]` |
| `spin` | `spin [about AXIS] [for N seconds]` |
| `compute` | `compute KIND for NOUN [over FRAME-SCOPE]` |
| `export` | `export [at WxH] [as FORMAT]` |
| `re-resolve` | `re-resolve NAME` |

Input-only, never written to script: **`work on STRUCTURE`** (see §7).

### 4.1 `load smiles` — the one place a non-word is taken whole

`load smiles <string>` reads a typed molecule. The string is taken as **one
chunk, verbatim**, because a SMILES is full of characters the grammar
otherwise owns:

    load smiles CC(=O)Oc1ccccc1C(=O)O     aspirin
    load smiles CN1C=NC2=C1C(=O)N(C)C(=O)N2C    caffeine
    load smiles c1ccccc1                  benzene

**Brackets belong to the SMILES and nowhere else.** The parser refuses
parentheses everywhere in the grammar — that rule is what keeps filters flat
(§5.1) — and it makes exactly one exception: the chunk immediately after the
word `smiles`. So `load smiles CC(=O)O and show (x)` is still refused, and the
refusal names the second bracket rather than the molecule.

What arrives is a `ChemComponent`, the same thing a ligand code resolves to,
so every sentence that can name a ligand can name a typed molecule. A string
RDKit cannot read is refused in RDKit's own words, which say which character
it stopped at.

---

## 5. Noun phrases

```ebnf
object        := object-phrase ("and" object-phrase)*
object-phrase := noun-phrase | name filter*                # name+filters: 2026-12-18
noun-phrase   := [count] entity list? filter*

entity        := "atoms" | "everything" | "all"
              |  "residues" | "chains" | "sidechains" | "the backbone"
              |  "the protein" | "the nucleic acid" | "the ligand"
              |  "the water"                              # articled: 2026-12-18
              |  "hydrogens" | "metals" | "heteroatoms"
              |  "the small molecules"                    # non-polymer, not water
              |  "helices" | "sheets" | "loops" | "the interface" | "the pocket"
              |  "structures" | "predictions" | "models"
              |  "the symmetry mates"                    # SYMMETRY_MAPS.md §1.3
              |  "the bases" | "the sugars"              # a nucleotide, by atom name
              |  "the glycans" | "the lipids"            # 2026-12-18

list          := id ("," id)* (("and" | "or") id)?        # union, FLAT, no nesting
```

### 5.1 Filters — all keyword-led

Every filter begins with a distinct keyword, so the grammar parses
unambiguously with no lookahead and no model.

```ebnf
filter        := "not"? filter-term

filter-term   := "in" scope
              |  "from" int "to" int
              |  "named" id
              |  "within" dist "of" object-phrase
              |  "more than" dist "from" object-phrase
              |  "touching" object-phrase
              |  "with" property comparator value
              |  "of" structure-ref
              |  "that moved" comparator dist "from" structure-ref
              |  "mutated from" structure-ref
              |  "present in" structure-ref
              |  "missing from" structure-ref
              |  "the equivalent" entity "of" structure-ref
              |  "at" member-ref
              |  "buried" | "exposed"
              |  "charged" | "polar" | "hydrophobic" | "aromatic"
              |  "conserved" | "variable"
              |  "flexible" | "rigid"
              |  "clashing" | "mutated" | "moved"
```

Example of a single legal noun phrase:

```
hydrophobic residues buried in chain A within 8 Å of the ligand
```

### 5.2 Booleans — DECIDED

- **Juxtaposition means AND.** Filters intersect, left to right.
- **Unary negation on a single filter is legal** — `not buried`, `without hydrogens`.
  It binds to exactly one filter. No precedence risk.
- **Boolean combination is banned.** No nested `and`/`or`, no parentheses.
- Complex logic is expressed as **named steps**:

```
select residues within 5 Å of ATP
call that the site
select charged residues in the site
    not buried
colour them red
```

#### `and` has three unrelated jobs — keep them separate

```
chains A and B                     # union — plural entity LIST
charged residues not buried        # intersection — juxtaposed FILTERS
measure contacts between A and B   # neither — verb ARGUMENTS
```

**Rule: `and` only ever joins items in a list, never filters.**

### 5.3 References and pronouns

```ebnf
reference     := "it" | "that" | "them" | "those" entity? | name
```

The parser keeps a deterministic last-result register. No model needed.
Pronouns eliminate most of the reason people write nested selections.

### 5.4 `call that` generalises

`call that X` names **any** result — selections, structures, frame sets,
transforms, averages. One mechanism, everywhere.

---

## 6. Vague terms and freezing — DECIDED

"the binding site" is **not deterministic**. Replaying a script against an
updated structure or a better detector could resolve it differently, silently
breaking a published figure. That would be worse than PyMOL, not better.

**Vague terms resolve once. The resolution is written into the script.**

```
colour the binding site red
   -> binding site = A/45-49, A/72, A/118-121
      [frozen 2026-11-17, pocket-CNN v1.2]
```

- the file is readable prose **and** an exact machine record
- replay uses the frozen binding — identical figure, forever
- version stamps are **part of the file format**, not comments
- `re-resolve the binding site` is the only way to update it
- the UI must expose a **"everything frozen in this script"** panel, or frozen
  bindings become invisible technical debt in a 200-line figure script

Vague terms requiring resolvers include: `the binding site`, `the pocket`,
`the interface`, `the catalytic triad`, `the hinge`, `the HRD motif`,
`the oxyanion hole`, and every superlative (`the best`, `the top 5`).

### Errors propose, never guess

```
> colour the catalytic triad green

  I don't have "catalytic triad" for 1abc.
  Chymotrypsin-like fold detected — did you mean His57, Asp102, Ser195?
  [use these]  [pick in viewer]  [define it myself]
```

Never resolve a vague term silently. Propose, confirm, freeze.

---

## 7. Multi-structure

### 7.1 Three axes — do not conflate

| Axis | What it is | English | Source |
|------|-----------|---------|--------|
| **Identity** | different entities | `the mutant`, `1abc` | separate files/fetches |
| **Member** | samples of one thing, one true at a time | `frame 40`, `model 3`, `seed 7` | MD, NMR, AF/Boltz, EM classes |
| **Alternate** | conformations coexisting **simultaneously** | `conformer A` | crystallographic altloc |

Altlocs are **both present at once**, occupancy-weighted. They are not frames.
Conflating them is how a figure silently shows half a disordered sidechain.

### 7.2 Naming

```
load 7xyz as the mutant
load 1abc as wild type
load boltz_run_7/*.cif as the predictions
load petase.pdb with petase_md.xtc as the simulation
```

- no `as` clause → name from accession or filename stem
- **names may not contain reserved words**: `as in with of at from to within over`
- quote to escape: `as "the apo form at pH 5"`
- leading articles stripped on parse: `of mutant` == `of the mutant`

### 7.3 No hidden state — `work on` is expanded away

```
work on the mutant            # input convenience, NEVER written to script

you type:     show chain A as cartoon
script says:  show chain A of the mutant as cartoon
```

**Every script line is self-contained.** Reorder, delete, or copy any line and
the meaning never changes. PyMOL's sin #6 stays dead.

### 7.4 Groups — filters generalise to structures

The `with PROPERTY COMPARATOR VALUE` filter needs no new syntax to work on
structures instead of residues:

```
hide predictions with ipTM below 0.7
show the top 5 predictions by ipTM
colour the predictions by PAE
align the predictions to 1abc
```

Collective determiners: `each`, `all`, `any`, `the best`, `the worst`,
`the top N`, `the first`, `the last`. All superlatives freeze.

### 7.5 Hierarchy depth — capped at two

**group → structure → member.** Deeper nesting is forbidden.

English degrades past two levels (`seed 3 of prediction 17 of the predictions`
is already unpleasant; three levels is unreadable). Deeper hierarchies flatten
into additional named groups. The escape hatch is Python.

This is a constraint on the data model chosen to protect the grammar, not the
reverse — readability of the noun phrase is the product thesis.

---

## 8. Members and frames

### 8.1 Vocabulary adapts to provenance

One internal concept, domain-correct English chosen by what the file is:

| Load | Canonical word |
|------|---------------|
| XTC / DCD / NetCDF | `frame` |
| NMR multi-model PDB | `model` |
| AlphaFold / Boltz output | `seed` |
| cryo-EM class series | `class` |

All synonyms accepted on input and canonicalised — `frame 3` against an NMR
ensemble records as `model 3`. The grammar speaks the dialect of the data.

### 8.2 Frame scope — composes as a modifier

```ebnf
member-ref    := ("frame"|"model"|"seed"|"class"|"state") (int | "first" | "last")
alt-ref       := "conformer" id

frame-scope   := "at" member-ref
              |  "over" member-ref "to" member-ref
              |  "over the" ("first"|"last") int members
              |  "over the trajectory"
              |  "in every" ordinal member
              |  "when" condition               # resolver → freezes to a frame list

aggregate     := "averaged" | "the average" | "the median" | "the spread" | "RMSF"
```

```
at frame 40                     over frames 1 to 500
at the first frame              over the last 100 frames
over the trajectory             in every 10th frame
when the pocket is open         # frozen frame list
```

---

## 9. Alignment — frozen, non-destructive

In PyMOL, `align` **moves coordinates** and the session gives no way to tell
whether what you see is original. Silent reproducibility hole.

In GAWP, alignment records a **named transform**; coordinates are never touched.

```
align the mutant to wild type by their CA atoms
   -> RMSD 1.24 Å over 243 atoms
   -> chains A→A, B→C
   -> transform recorded                      [frozen 2026-11-17]
```

`unalign the mutant` drops it. The transform is frozen data in the script, so
the superposition is as reproducible as the selection.

### 9.1 Numbering rule — load-bearing

**`residue 238` always means author numbering of the named structure.**
Never a global index. Never `label_seq_id`.

Cross-structure equivalence only ever goes through a frozen alignment:

```
show residue 238 of the mutant and the equivalent residue of wild type
```

In a program with ten constructs at different numbering offsets, this one rule
kills an entire class of silent figure errors.

### 9.2 Comparison filters take explicit complements

No sticky "current comparison" — no hidden state.

```
show residues of the mutant that moved more than 2 Å from wild type
show residues mutated from wild type
show the water present in wild type but missing from the mutant
```

---

## 10. Escape hatches — ship in this order

| Order | Hatch | Cost | Why this slot |
|-------|-------|------|---------------|
| 1 | **PyMOL selection passthrough** | days | reuses the `.pml` parser already needed for migration — nearly free |
| 2 | **Embedded Python** (PyMOL `cmd.*` shim) | weeks–months | where serious users and the whole plugin story live |
| 3 | **Swift plugin API** | v2, deliberately last | a plugin API is a **frozen ABI**; cannot freeze one while the scene model, selection semantics and renderer still move |

```
select pymol`byres (polymer within 5 of organic)`
call that the site
```

Ship Swift plugins early and you either break every plugin at v1.3 or support
a design you have already outgrown. Python plugins can be refactored under you;
compiled ones cannot.

---

## 11. File format

- plain text, UTF-8, extension `.gawp`
- one statement per line; `#` comments
- indented continuation lines extend a noun phrase
- frozen bindings as indented `->` lines with bracketed version stamps
- diffs beautifully in git: a reviewer sees exactly which residues changed
  between submission and revision

Figure provenance is additionally embedded in exported PNG/PDF metadata, so a
reviewer can regenerate Figure 3 from the figure itself.

---

## 12. Test corpus

The examples below are the parser's **first regression suite** and the seed set
for synthesising LLM training pairs.

### 12.1 Ligand-site figure

```
load 1abc
hide atoms
show the protein as cartoon in light grey, 60% transparent
show ATP as sticks with yellow carbons
show sidechains within 4.5 Å of ATP as sticks with cyan carbons
   -> 7 residues · A/Lys72 Asp86 Glu91 Phe146 Leu18 Val25 Thr183
measure hydrogen bonds between ATP and those sidechains
look at ATP
export at 1200x900
```

PyMOL equivalent is 14 lines of punctuation soup. `with yellow carbons`
replaces the universal-but-weird `and elem C` idiom.

`hide atoms` is the second line because the PyMOL original's second line is
`hide everything`, and because `load` applies a default presentation — the
protein, the small molecules as sticks, and the water. Without it this
example and the script it claims to be equivalent to draw different figures:
this one keeps a hundred waters the other removed. See the decision log,
2026-12-17.

### 12.2 Co-crystal comparison — the daily SBDD job

```
load 7xyz as the mutant
load 1abc as wild type
align the mutant to wild type by their CA atoms
   -> RMSD 1.24 Å over 243 atoms, chains A→A B→C        [frozen]

show both as cartoon, 70% transparent
colour wild type in light grey
colour the mutant in light pink

show residues of the mutant that moved more than 2 Å from wild type as sticks
   -> 6 residues · A/Phe146 Leu18 Val25 Thr183 Lys72 Asp86
label them with their names
look at the ligand of the mutant
export at 1200x900
```

### 12.3 Boltz triage — the workflow nothing does well today

```
load boltz_run_7/*.cif as the predictions
   -> 512 structures, 5 seeds each

align the predictions to 1abc
hide predictions with ipTM below 0.7
   -> 43 remain
show the top 5 predictions by ipTM as cartoon
colour them by PAE
label them with ipTM
look at the interface
```

### 12.4 PETase MD

```
load petase.pdb with petase_md.xtc as the simulation
   -> 10,000 frames

colour residues by RMSF over the trajectory
show residues that moved more than 3 Å over the trajectory as sticks
   -> 11 residues · A/Ser160 Asp206 His237 …             [frozen]

select frames when the pocket is open
   -> 2,847 frames                                       [frozen, pocket-CNN v1.2]
call those the open frames
compute the average structure over the open frames
call that the open state
compare the open state to frame 1 by RMSD
```

---

## 13. Resolved items

All items formerly open are now specified.

| # | Item | Resolution |
|---|------|-----------|
| 1 | Symmetry & assemblies | **Closed** — `SYMMETRY_MAPS.md` §1 |
| 2 | Chemistry-level vague terms | **Closed** — `ANNOTATION.md` §3; a motif is a named resolver |
| 3 | Maps and volumes | **Closed** — `SYMMETRY_MAPS.md` §2 |
| 4 | Style vocabulary | **Closed** — `STYLE.md` |
| 5 | Measurement kinds | **Closed** — `SYMMETRY_MAPS.md` §3 |
| 6 | Spelling canonicalisation | **Closed** — locale stamp in script header; `SYMMETRY_MAPS.md` §4 |

### Grammar additions made by those documents

```ebnf
filter-term   += conserved | "in a pocket" | glycosylated | phosphorylated
              |  "not observed" | engineered | "in the membrane"
              |  "a crystal contact" | "at a crystal contact"
              |  "a biological interface" | "at a biological interface"
              |  "well supported by density"
              |  "touching a symmetry mate"

numbering     := author | uniprot | generic           # GPCRdb, KLIFS, IMGT, …
style         := (see STYLE.md §11 — fourteen styles)
colour        := (see STYLE.md §11 — 12 hues x 5 steps, OKLCH)
verbs         += "use" style-sheet | "sharpen" | "slice" | "unalign"
verbs         += "pan" "the view" "to" x y z                 # Å, one decimal
verbs         += "zoom" "the view" "to" distance "angstroms"
```

## 14. Decision log

| Date | Decision |
|------|----------|
| 2026-12-05 | **`svg` IS WRITTEN, so `FORMAT`'s four are four.** The 2026-11-19 row below records `export as svg` being refused outright, for the right reason — *"GAWP has a vector writer, which is what `.pdf` uses, and no SVG container for it"* — and a refusal is a promise to come back. Task 4b.6 is that container: the same `VectorFigure` builds one figure and serialises it as PDF or as SVG, with the cartoon as `<polygon>` paths, the raster layer as an embedded data URI, and the legend, measurement lines and scale bar as `<text>` and `<path>` through `FigureCanvas` — the shared sink that exists so the furniture cannot be laid out per format, which it has been twice before with visible results. The script travels in a `<metadata>` block and `gawp-cli regenerate figure.svg` reads it back: on `fixtures/figure3.gawp` the regenerated SVG is **byte-identical** to the original but for its timestamp. `FigureFormat.requestable` and `allCases` now name the same four, and the gap between them is kept in the type because a grammar ahead of its writers is the normal state and the refusal must never be silent again. |
| 2026-12-05 | **§5.1'S OWN EBNF LISTED THREE TERMS THAT PARSED AND SELECTED NOTHING.** `a crystal contact` and `a biological interface` were refused by the engine — *"needs data GAWP has not computed yet"*, true since the operators arrived on 2026-11-28 and nothing asked them — and `touching a symmetry mate`, which this grammar lists beside them, answered *"nothing in this structure is called 'a symmetry mate'"*: false twice, since the mates exist and the phrase is not a name. All three now run ONE computation (`SYMMETRY_MAPS.md` §1.5 and its log): contacts against the generated copies by the same van der Waals rule `touching` uses, split by whether the deposited assembly generates the copy. `at a crystal contact` and `at a biological interface` are added as INPUT spellings beside the canonical ones — §1.5 writes the term with `at` itself and that sentence did not parse — the way `sulphur-containing` sits beside `sulfur-containing`: a second way to say the same thing, never a changed canonical form, because changing one is a retraining matter (`V1_4.md` §3b). |
| 2026-12-01 | **THE VOCABULARY WAS CROSSED WITH ITSELF, AND A SHORTHAND NOW WORKS IN EVERY POSITION ITS SIBLING DOES.** Marc, after the row below: *"find any remaining gaps and inconsistencies, especially in grammar … I want the foundation model to be more adaptable with a bigger vocabulary and increased flexibility on what it can do."* The row below fixed one missing rule; the defect was the ASYMMETRY, so the whole vocabulary was enumerated rather than spot-checked: every verb and verb synonym against every entity, style, colour, property, decoration, flag and measurement, in the frames a person types — 34,098 sentences through the command layer, each written line parsed again and resolved against eight committed fixtures. **The rule that governs every change: this widens what may be TYPED and not what GAWP WRITES.** §3, §4 and §5 are untouched; no canonical form is new; every rewrite's output is a sentence the grammar already had, and `VocabularyMatrixTests` rebuilds the cross-product from `Vocab` on every run and holds each written line to parsing back as itself. **What it found, and what each is now.** (1) *A verb's synonym did not take the verb's shorthands.* The synonyms are expanded after the shorthand rewrites, which all ask whether the first word is literally the verb — so the abbreviations §2 advertises fell through: "col rainbow" was a selection NAMED rainbow (this morning's bug, to the letter, by another door), "c red" likewise, "display sticks" was refused as not atoms. A synonym of the two verbs with shorthands is now that verb first. (2) *One colour, five outcomes.* `colour the protein in red` and `colour the protein red` worked; with "with red" the line was written as typed, REFUSED when a script ran and APPLIED by the one-shot render; "colour in red" was written with no object; "colour red chain A" was a selection named "red chain A"; "with dark gray" was written as "with dark in grey". All now render as the first. (3) *One property, five outcomes.* `colour the protein by rainbow` worked; bare after an object it was refused, after "in" it was read as a scope, after "with" it parsed and was refused at run time. All now render as the first, as do "using", "according to", "based on" and "by its". (4) *The property slot was open.* After "by", ANY single word was taken as the property and written down — "by spectrum", "by bfactors", "by Rainbow" with its capital — and then not drawn. For the two verbs that colour, the property is the closed list of fourteen, so its other names (`ColourProperty.synonyms`, input only) are read as the name GAWP writes. Every other verb keeps the open slot. (5) *`hide` read fourteen style names where `show` read fifty-four.* "hide licorice" and "hide stick" were selections named that. A dead spelling now writes the line `hide sticks` always wrote; a spelling that already worked ("hide the surface", "hide cartoons") is left exactly as typed, because a saved script already holds it. (6) *A style hidden "for the protein" was hidden everywhere*, and the clause was written down as though honoured. It is refused. (7) *"residues 72 through 80" selected residue 72* — "through" is the plane of a slice and a modifier on every verb. Between two numbers it is a range. The one sentence found that gave a wrong answer rather than none. (8) *"all the"* was a syntax error where "all" was not, for 114 of 162 entity spellings. (9) *Names said in full*: "aspartic acid", "lys 72", "Lys-72", "magnesium ions", "water molecules", "residues that are charged". (10) *Colours*: STYLE.md §1 promises legacy names on input and the table held twenty-six. It holds the rest of PyMOL's and the everyday ones now, each mapped to the NEAREST palette entry by distance in OKLab rather than by eye; "purple" is a synonym for the hue `violet` so that it composes with a step; a joined step and hue ("darkred") is read as the two words. **Three things the matrix found that are REFUSED rather than widened, because the written line could not be read back.** A synonym of `the pocket` took a scope the canonical noun refuses, and wrote a line the parser then rejects — nine spellings of one noun producing a script that cannot be reloaded; the synonym is now refused where the noun is (see the 2026-11-18 row: scoping a derived entity is still the author's open item, and it needs §6 to say what a frozen pocket means under a filter). A `between` whose first operand is a list wrote two "and"s and split differently on the way back in. And a flag with its noun left off ("select hydrophobic") is NOT rewritten, though 32 of 36 were dead: `call that exposed` is a legal sentence, a stateless parser cannot tell the two apart, and rewriting would change what a saved line means — so the engine's refusal now proposes the full form instead, which is §6's rule. **And four verbs that threw the rest of the sentence away.** The verbs that take a bare name — `use`, `unalign`, `re-resolve` and the two `call` forms — returned without asking whether anything was left: "unalign the mutant with outlines" was `unalign the mutant`, and "call that the rim in red" named the selection and dropped the colour. Found through the on-device model, whose answer "use the elora style as sticks" was validated by a parse that had discarded half of it. They read to the end now, and a committed parity fixture turned out to hold a line of stray prose that only this had been letting through. These refusals are a new error kind, `nothingMayFollow`, because the constrained-decoding mask guesses "a clause is opening" from a preposition and for a finished sentence that guess is always wrong. **And a familiar spelling that selected everything.** "greater than" and "less than" were rewritten to "over" and "under", and neither is a comparator: "over" is the frame scope of §8.2. So "residues with B-factor greater than 40" became a `with` clause GAWP does not know followed by a span of frames — `gawp-cli select` returned all 3,070 atoms of 1ATP where `select residues with B-factor above 40` returns 995, and a script refused the line. The grammar test for that rewrite expected the "over" and had passed since the day it was written, because it compared two strings and never asked the engine. They are `above` and `below` now, as §5.1 has always said; "B factor" with a space is `B-factor`; and `TargetSymmetryTests` resolves the sentences rather than comparing them. **And one list that had drifted.** `SelectionEngine` kept its own table of the nouns a filter may point at, topped up by hand twice; it was 65 spellings behind the parser's, so `select the strands` worked and the same noun after "within 5 Å of" was *nothing in this structure is called 'the strands'*. It asks the grammar's table now (`GrammarVocabulary.entity(named:)`), and `TargetSymmetryTests` sweeps that table. The same path answered *"'the active site' is a vague term and GAWP has no resolver for it yet"* for a noun that resolves one position to the left. **Left for the author, each with its cost, in `BENCHMARKS.md` under the same date**: bare entities have two or three written forms (`select water`, `select the water`); a filter's target is written as typed; six properties in `Vocab.properties` parse after `colour … by` and are not colourings; and the nouns the matrix found no word for (bases, sugars, glycans, lipids, the first N residues). |
| 2026-12-01 | **A BARE PROPERTY NOW COLOURS BY IT: `colour rainbow` is `colour atoms by rainbow`.** Marc loaded 1atp, typed `color white`, then `color rainbow`, and the figure stayed white. `white` is a colour, so the bare-colour shorthand already gave `colour atoms in white`; `rainbow` is a PROPERTY, so it was read as the NAME of a selection, resolved to nothing and changed nothing. The CLI said so — "nothing in this structure is called 'rainbow'" — and the app showed an unchanged figure. Two shorthands that look alike, one of which works, is worse than neither working. **Only when the property is the whole tail**: `chain` and `element` name properties AND entities, so the first version rewrote `colour chain E` into `colour atoms by chain E` and stranded the `E`, which four tests in `FamiliarSpellingsTests` and a backticked spec example caught. A shorthand is what someone types INSTEAD of a sentence. The names live in `ColourProperty` in this module and `GAWPStyle.MissingInput.known` reads them from there, because the parser and the renderer disagreeing about what a property is would be the drift this project keeps paying for. |
| 2026-11-23 | **`the ramachandran` added to §5 as an ENTITY, not a verb.** Marc asked for "the ramachandran to grammar and as an overlay on the workspace, make the data points interactive with the protein selection in the viewer". §4's verb list is closed at twenty and a plot is a thing you SHOW rather than a new thing you do, so this follows `the map` exactly: a noun, which gives `show the ramachandran` and `hide the ramachandran` for free and would give `colour the ramachandran by …` if a ramp is ever wanted. `the ramachandran plot` is a synonym and canonicalises to `the ramachandran`. **It is NOT an atom selection** and the engine throws `notAnAtomSelection` rather than returning an empty one — an empty selection is indistinguishable from "nothing matched", which is INTERFACE.md §0's PyMOL tell 7, and `show the ramachandran` would draw nothing and report success. **An overlay rather than a fifth workspace**: INTERFACE.md §1 gives ⌘1–4, and the plot is something you read BESIDE the molecule, which is also what makes the two-way interaction worth having. A click on a point WRITES a statement — `select residue 48 of chain A` for the point on Lys48 — rather than reaching into the scene, so §1's rule that nothing changes state without a script line holds and the figure still regenerates from its own provenance; a selection made anywhere fills the matching points, resolved through `SelectionEngine` so the plot and the viewport's halo cannot disagree. The caption states `Ramachandran.basis` because `isMolProbityEquivalent` is false: a reader who took these for validation contours would report an outlier count nobody else can reproduce. |
| 2026-11-24 | **§5 amended: an indefinite article before a style is read, not refused.** `show the protein as a cartoon` was a syntax error — "Expected a style, found 'a'" — and a refusal would have been survivable. What was not: the TRANSLATOR is constrained by this parser, so asked for that sentence the model emitted `show the protein`, a valid statement SILENTLY MISSING THE STYLE. Same for `as a ribbon` and `as a surface`. The user asks for a cartoon, gets a canonical line without one, and nothing says a word — R2's own failure, reached by typing ordinary English. Marc's instruction on this class is explicit: *"I want gawp to be aware of subtle language changes like this so it is flexible"*, said of `compare with` against `compare to`. The article carries no meaning before a style, so it is SKIPPED rather than given one and the canonical form stays `as cartoon`; §5's `style` production is unchanged and only the clause that reads it is tolerant. Not before a format or a journal preset, since an article before a format — export as a png — is not English anyone writes. `load 1ubq as a` still names a structure `a`, and `as an ellipsoid` is still refused — the article must not turn a good error into a guess. Found by running the translator over ordinary phrasings after an audit of environment variables showed its checkpoint present and wired. |
| 2026-11-24 | **FIXED: `hide atoms` is now undone by a later `show`, and an open question comes with it.** `scene.hidden` was a set of SELECTION TEXTS and `show` removed only its own key, so two spellings of overlapping atoms never met. Measured on 1UBQ as the white fraction of the exported figure: `hide water` then `show water as spheres` drew the waters (0.58); `hide the protein` then `show the protein as cartoon` drew the protein (0.76); `hide atoms` then `show the protein as cartoon` drew NOTHING (1.00). The first two worked only because the keys happened to match. `SceneRenderer` now applies visibility by walking `scene.script` IN ORDER — already how `polymerStyle` is chosen — so hide and show are last-one-wins per atom. **The open question is for the author:** `PymolReader` still DROPS `hide everything`, explaining that "GAWP opens on an empty scene, so a blanket hide is a no-op". That premise is false — `load` applies a default presentation — and a translated script therefore keeps waters its first line asked to remove. Emitting `hide atoms` now works and produces the clean figure, verified by rendering it; but it also adds an eighth statement to §12.1's canonical seven, which `PymolTests` pins exactly. So the translation change is a change to a documented canonical form and is left here rather than made. The same question applies to §12.1 itself: typed by hand, with no hide, it shows waters too. Found by dropping a PyMOL script on the app. |
| 2026-11-24 | **Open item for the author: the language cannot say a figure's GROUND, so `--ground` cannot be honoured where reproducibility is promised.** `STYLE.md` §7 makes the ground the figure's property and `gawp-cli render` takes `--ground`; `run` accepted it and ignored it. Honouring it on `run` works and then breaks something larger: `FigureProvenance` carries the script, the stamp, the application and the date, so a figure made on black REGENERATES WHITE — the one promise §3 makes about a GAWP figure, broken silently, since the regeneration succeeds and differs. The grammar has no spelling for it: `colour the background black` parses and resolves to nothing, `the background` being no selection, and §5 defines no such noun. So `run` now REFUSES the flag and names why. Giving the language a ground — `export on black`, which already parses as `export on in black` and is nonsense, or a `set` verb §4 does not have — is a language decision, recorded here rather than guessed, like the noun-phrase conjunction and `look at … from DIRECTION` above. Found by wiring the flag, watching the pixels change, and asking `regenerate` what it thought. |
| 2026-11-27 | **`mutate residue 45 of chain A to alanine` — the twenty-sixth verb, and the only one that changes coordinates.** Marc's fifth E.7 pick. Every other verb leaves the file's atoms alone, and `compute hydrogens` says why in as many words: *"placed, not added, because a figure whose coordinates changed without a `load` behind it is one the script cannot regenerate"*. A mutation is allowed to change them because it HAS a statement behind it and the construction is deterministic — so the atoms on screen are a function of (the file, the `mutate` lines), re-derived from the file whenever the script changes. Undo a mutation and the residue comes back. A mutation applied in place would outlive its own statement the first time anybody pressed ⌘Z. **I asked Marc where the sidechain's shape should come from**, because GAWP never invents coordinates and a rotamer library cannot be fetched, and I said in asking that bond lengths and chi values written from memory would be the plausible wrong answer R2 forbids. He chose ideal geometry at the commonest rotamer, and clash avoidance by rotation. **So the numbers are not from memory: every one was measured from the 66,847 residues in the 118 structure files committed to this repository**, and `AminoAcidGeometryTests` measures them again from those files on every run. They agree with what a crystallographer expects — CA–CB 1.522 Å against Engh & Huber's 1.521, C–S 1.810 against 1.808, chi-1 at −65° for almost every residue, valine's +175° and serine's +65° being the two that differ, exactly as in every rotamer library. **Three defects found by measuring rather than trusting.** The measuring script's torsions were sign-flipped, caught by asking it for an α-helix's φ and ψ and getting +60/+43 where the answer is −57/−47. `place` used `a - b` where the construction needs `b - a`, which negates two frame axes and maps every torsion to torsion + 180: the bond and the angle came out exactly right, so every atom sat in a plausible place and every rotamer was the wrong one — caught by a test that places an atom at a stated torsion and measures it back, all the way round the circle. And the viewport keyed its geometry upload on the structure's ID, which a mutation does not change: the card reported the mutation, the atom count rose from 327 to 334, and the figure went blank. **PROLINE IS REFUSED BY NAME**: its ring closes onto the backbone nitrogen, so building one means changing the backbone — φ confined to about −60°, the N losing its hydrogen — and three carbons placed without touching it would be a residue that looks like a proline and is not one. Mutating AWAY from proline is fine. A clash is avoided by searching a small grid about the measured rotamer, the commonest winning every tie, and what remains is reported with the distance and the residue it hits; the report distinguishes "the commonest rotamer" from "rotated to avoid a clash", because the first is the likely conformation and the second is a forced guess. It is not a modelling program: no minimisation, no backbone change, no repacking of the neighbours, and that line travels with the figure. **AND AN ENSEMBLE IS REFUSED**, which asking what a mutation does to 1D3Z found: an NMR ensemble is ten models of the same molecule and GAWP's residues are one per model, so a sentence naming residue 45 names ten of them. Mutating the first left nine originals overlaid on it and reported *"CB overlaps PHE45 CB by 2.71 Å"* — the new atom clashing with the residue it had just replaced, in another model. One mutant and nine originals is not a model of anything. Mutating all ten is the other defensible answer and is a decision rather than a repair, so it is recorded and not guessed. |
| 2026-11-27 | **Undo, redo and `help` — and not one of the three is a verb.** Marc asked for all three having declined them the day before; with the tool rail gone and typing the only way in, a person's first minute is a blank command bar and their first mistake has no way back. **Undo is dropping the last line and replaying.** There is nothing to invert: §1 makes the SCRIPT the state and §6 promises replay gives an identical figure, so dropping the line and replaying IS the undo — and an inverse per verb (un-colour, un-hide, un-align) would be twenty-five chances to be subtly wrong about a figure in the one way the user cannot check. It runs through `rebuildFromScript`, the same replay a script edit already uses, so there is no second path to one state. It is NOT a statement: an undo is an edit to the script, and the script is the record — a line removed is visible in the script itself, so there is nothing for a statement to record. ⌘Z and ⇧⌘Z, replacing SwiftUI's own Undo items, which were in the Edit menu wired to a document undo manager GAWP does not have: there, greyed out, doing nothing. **A `load` is refused**, because dropping it would leave a structure on screen that the script does not name — state with no statement behind it, the one thing §1 forbids outright — and the refusal says which line it is rather than greying a menu item out. The redo stack lives in the view and not in `ScriptWorkspace`, because that type IS the script and a script does not carry the lines that are not in it; any new statement clears it, since a redo applied after the script has moved on would put a line back into a figure it was never part of. **`help` is generated from what GAWP accepts.** Every sentence it offers comes from `MenuCatalogue`, which `MenuCatalogueTests` already runs through `Canon.parse`, and the verb list from `Verb.allCases` — so help cannot suggest a sentence the grammar refuses and a verb added tomorrow appears in help the same day. A hand-written help text would be a second description of the language, and the first time it disagreed with the parser it would be teaching people sentences that do not work. `help <word>` answers with the sentences that word appears in, which is more use than a definition, matched on whole words so `help c` does not match every sentence with a letter c; a verb with no example says so rather than pretending not to know the word. Like `count` and `save the session` it is intercepted before the parser, because it changes nothing and is not a statement about a molecule. **It needed a new `Echo.Problem` case and the first one was wrong twice**: `.question` made the card read "Needs a criterion" above a list of examples, and then `.answered` carrying its text into the parity harness's refusal string made the app report `refused help` — the string that decides the outcome is non-empty for a refusal, so an answer became one. |
| 2026-11-27 | **`export the ligand as pdb` — coordinates are a FORMAT, not a new verb.** Marc's third E.7 pick: *"write what you have selected out to a file you can open in PyMOL or send to someone"*. GAWP could write pictures and scripts and not one coordinate, so the thing a structural biologist does fifty times a week — pull a ligand and its pocket out and send it to a chemist — could not be done at all. `export` already means "write this out" and §4's FORMAT already decides what comes out, so FORMAT gains `pdb`, `cif` and `mmcif` (a spelling of `cif`) and no verb is added. What gets written is what the sentence NAMES, and when it names nothing, what is SELECTED — `export as pdb` after `select the water within 5 Å of the ligand` writes those waters, which is the shape the request always takes. **PDB's own limits are refused, not truncated.** The format is fixed-width and from 1976: five columns for the serial, four for the residue number, ONE for the chain id. Every other tool wraps the number round or renames the chain silently, and the file that comes out is readable and wrong — atoms bonded to the wrong residues, chains merged. So a selection PDB cannot hold is a refusal that names `cif`, which has none of those limits and is why both are in the same writer. **And the defect found on the way: `ExportClause.read` kept its own third copy of the format list**, after the parser's and `FigureFormat`'s — a format in the grammar and not in that set was read as the default `png`, so `export the ligand as pdb` would have parsed, reported success and written a PICTURE. That is the exact silent wrong answer `FigureFormat.swift` was created to stop, one release after it was created to stop it. It reads `FigureFormat.requestable + .coordinates` now, and a test walks every format the grammar accepts to show none falls between the lists. **The column check that could not fail**: the first version asked only whether columns 31-38 parsed as a number, and a record shifted one column left still does — ` 16.223` plus the first digit of y reads as ` 16.2238`. Planting that shift passed both the column check and the read-back round trip, because GAWP's reader trims where PyMOL reads a fixed slice. Each column is now compared against the atom's own coordinate. |
| 2026-11-27 | **`the session` is a noun, `save the session as yesterday` writes it, and four working camera statements were telling the user they had done nothing.** Marc picked session save off fable's E.7 list as the biggest single gap: *"right now closing GAWP loses the figure"*. He was right — ⌘S was bound to Export Figure and nothing in the app wrote the script anywhere. **A noun rather than a verb**, like `the map` and `the ramachandran`: §4's list is closed, `save` already existed for `save the view as closed`, and only the thing being saved is new. `turn` does NOT take it, because there is nothing to rotate about a session and the word would make a sentence that parses and cannot mean anything. **There is nothing to serialise beyond the script**, which is not a shortcut but §1's own claim since Phase 1: every visible state change writes a statement, so the statements ARE the session, and a format carrying anything else would be a second record of the same state that stops being reproducible the first time the two disagree. The file is therefore a `.gawp` script both binaries already read, reopening a session is opening a script, and a colleague can read one in a text editor. It goes through a save panel because a sandboxed app has no writable place of its own; a session in the container's caches would be invisible and deleted when space ran short. A `load "<path>"` line is called out at save time, since macOS does not let the app keep that permission across a relaunch. **The statement is NOT written into the script**: the saved file would otherwise open, reach its own `save the session`, and raise a save panel at the person who had just opened it. **And the defect found by running it end to end**: `ViewStatements.savedName` asked no question about the object, so `save the session as yesterday` would have stored the CAMERA under that name and written no file — a new noun under an existing verb silently reuses that verb's executor. **Then the larger one.** The list of verbs whose object is not an atom selection lived in three places; its own comment warned that "the two must agree — which is an argument for this function existing rather than a third copy being written later", a third copy was written later, and the camera's four verbs were added to none of them. Measured in the app, with every statement working: `turn the view 90 degrees about y` → *changed nothing: 'the view' is not an atom selection*; `pan the view to 1 2 3` → that plus *`pan` is not applied in the viewport*; same for `zoom the view to 48 angstroms`; `save the view as closed` → *changed nothing*. Four statements, five false reports, in the one place the user reads — R2's plausible wrong answer pointed at the reader instead of the data, shipping since 1.39. It is `Verb.objectIsNotAnAtomSelection` now, with an exhaustive switch, so a verb added tomorrow will not compile until somebody decides which kind it is. |
| 2026-11-27 | **`zoom in` means a fifth closer, and the script still says where.** Marc's ruling, asked for because the words were refused by name and the refusal was the honest half of a gap: GAWP's camera sentences are absolute so that a script reproduces its figure, and `zoom in` has no size until somebody chooses one. Inventing a step would have frozen a number nobody chose into every script using the word. He chose 20%, the step a trackpad pinch feels like. **The parser still does not know the words**, and that is the design rather than a leftover: `CommandLayer.relativeZoom` resolves them against the camera as it is NOW and writes the absolute sentence, so `zoom in` at 40 Å writes `zoom the view to 32 angstroms`. The command bar gained a relative word and the FILE FORMAT did not, which is the same arrangement the scroll wheel has always had: a relative gesture, an absolute line. A `.gawp` file containing `zoom in` is still refused, because a file has no "where the camera was". **Out is the exact inverse of in, not 20% the other way**: taken literally, out would be ×1.2, and in-then-out would leave the camera at 0.96 of where it started — a figure that drifts every time somebody changes their mind. ×1.25 inverts ×0.8 exactly, and the difference between 1.2 and 1.25 is invisible where a camera that does not return is not. `pan left` stays refused everywhere: nobody has chosen its step. **And the coverage harness was measuring the wrong binary**, which this found: it scored sentences through `gawp-cli parse`, so every `show only X` and every relative zoom counted as not understood while the app understood them. `parse --as-typed` asks what the command bar would do, and the published 61.9% became 63.5%. |
| 2026-11-27 | **`count` is the twenty-fifth verb, and the one that is never written into a script.** Marc picked it off fable's E.7 list: *"answers a number in the log rather than changing the picture"*. Until today the only way to get a number out of GAWP was to select something and read the halo's own count off the margin — changing the figure in order to ask a question about it. **The unit comes from the NOUN, not from the atoms**: "how many waters" is not a question about atoms, because a water is one oxygen in most files and three in a neutron structure, so answering in atoms would be arithmetically correct and useless. `count the waters` counts waters, `count the chains` chains, `count the atoms` atoms, and `the protein` counts in residues — the case the obvious derivation, "does the word end in s", gets wrong, and the commonest thing anyone counts. The numbers you did not ask for follow in brackets. **It is not applied.** §1 forbids a visible state change without a statement; a count changes nothing, and a figure's script is a recipe for the figure, so twenty questions would leave twenty lines that redraw nothing on reload. `CommandLayer.run` answers it and returns before the loop that would write it. It still PARSES and round-trips like any other statement, so a `.gawp` file may carry one and `gawp-cli run` reports the number — a script documenting its own figure. `how many X are there` rewrites to it, because nobody walks up to a viewer and says "count the waters" first; the copula is dropped only before a word that can begin a filter, since `are` is not in the language and a rule about every one of them would be a rule about a word the grammar does not have. `how far is …` stays refused: it is a measurement and a different question. **A count of zero is an ANSWER**, so `UnappliedStatements.forEmptyResolution` and the app's `explainEmptyResult` both make an exception for it — reporting "changed nothing" would be true of every count ever typed — while a count that could not RESOLVE still reports, because "nothing is called 'chain Q'" is a different thing from "there are none". **AND AN ENSEMBLE IS COUNTED PER MODEL**, which the same question found as the mutation defect: asked what it does to 1D3Z, `count the residues` answered **760 residues in 10 chains** for ubiquitin. Arithmetically correct, and it reads as a decamer — it is 76 residues in one chain, modelled ten times, and nothing in the answer looks like a defect. A count is taken within one model now and the sentence says how many there are: *76 residues in each of 10 models*. That phrase goes in the VALUE and not the criteria, because a reader who misses it misreads the number by a factor of ten. Neither this nor the mutation defect was visible on a crystal structure, which is what every other test of this release used. |
| 2026-11-27 | **The coverage harness is in the repo, and it found three defects from the same day.** Fable's E.5 #19: its 323 sentences are committed as `ml/eval/fable-323.txt` and `scripts/language-coverage.sh` scores them — understood 61.9% against the 36.5% fable measured, with the dead band down from 21.4% to 16.1%. **`bonds` is no longer a style synonym**: PyMOL draws bonds as sticks so the mapping looked free, and it turned `show hydrogen bonds` into `show hydrogens as sticks` — a sentence about hydrogen bonding into one about hydrogen ATOMS — and `show disulfide bonds` into `show disulfide as sticks`, destroying the noun added hours earlier. Both parsed and resolved, which is the worst outcome of the four. The style-first rule also read the ADJECTIVE in `show a transparent surface` as the noun, so a decoration word before a style now stops it. And the serious one: **`select the carbons` saved as a line that would not reload.** It renders `select atoms of element C`, and re-parsing that gave an `ofStructure` filter — atoms of a structure called "element C" — which resolves to nothing. The render round-tripped perfectly, so every existing test passed; it was the AST that differed and only resolution could see it. §1 makes the script the state, so this is the one failure a figure cannot survive. `of element <SYM>` is now read as the element filter, with the symbols taken from the same table the renderer writes from, and `CanonicalRoundTripTests` resolves twenty-six paraphrases against their own saved forms so the asymmetry cannot come back. Also refused by name rather than silently: `show only X`, which the command layer expands into two lines, where a parser can only make one statement — the app and a hand-written script used to disagree about those words. |
| 2026-11-27 | **Switches, selection algebra, and `show only`.** Fable's E.3 #12 and E.4 #17. `turn on`/`turn off` are how PyMOL and ChimeraX spell showing and hiding, and `turn` in GAWP is the camera verb, so `turn off the water` was *Expected "the view", found "off"*; it is `hide the water` now, with the camera forms untouched. A DECORATION switch stays refused: `turn on shadows` is `show WHAT with shadows?`, and attaching a decoration to whatever happened to be loaded is the plausible-wrong-answer failure, so the sentence reaches the model instead. `invert the selection` becomes `select atoms not in it` and `expand the selection by 4 Å` becomes `select residues within 4 Å of it`, both sayable in GAWP's own grammar because `it` is already the pronoun for the current selection. **`show only X` needed two statements**, so it lives in `CommandLayer` rather than the parser: `Canon.parse` returns one statement while `Echo.lines` has always been an array, and the sentence means hide-everything-else AND show-the-thing. It expands to `hide atoms not in X` then `show X` — hide first, so the thing asked for is visible at the end whatever state it was in — and a style in the sentence goes with the SHOW, since hiding "the ligand as sticks" would be meaningless. Both lines enter the script as themselves, so a reader can see exactly what "only" meant. One correction: `4 Å` arrives either as one token carrying its unit or as a number followed by `Å`, and requiring the number to be last made `expand the selection by 4 Å` fail while the rule looked right. |
| 2026-11-27 | **Disulphides, the chain ends, and metal coordination** — fable's E.4 #16. All three PARSED before today as literal names, so they selected nothing: `select the disulfides` is the first thing a crystallographer checks in a new fold, the termini are what every construct figure labels, and metal coordination is the point of half the structures in the PDB. Disulphides are found by GEOMETRY rather than from `struct_conn`, because that category is optional and predicted models carry none: two cysteine SG atoms within 2.5 Å, where a real S–S bond is 2.03 Å. The cutoff was measured rather than assumed — on the spike trimer there are 36 bonded pairs at 2.02–2.03 Å and **not one pair between 2.5 and 3.0 Å**, so the rule sits in a clean gap. Crambin gives its published three bridges (36 atoms), ubiquitin correctly gives nothing. The termini are the first and last observed polymer residue of EVERY chain, not just the first: a trimer has three of each, and answering with one would be a plausible wrong answer in exactly the figures where the word matters. `coordinating the metal` and `coordinated by the metal` canonicalise to `within 2.8 Å of the metal`, CheckMyMetal's and MetalPDB's first-shell cutoff, so the figure records the distance rather than a word. Two gaps closed alongside: the new nouns needed entries in the engine's TARGET table as well as the grammar's, since a filter operand arrives as a name — `coordinating the metal` came back "nothing in this structure is called 'the metal'" while `select metals` worked, the same half-support `the cofactor` had. And the un-articled `c terminus` had to go: `c` is the abbreviation for `colour`, so it opened a statement as *colour a thing called "terminus"*, which the automaton sync test caught in the same run. |
| 2026-11-27 | **The camera, said the way people say it** — fable's E.3 #9, the largest package in its plan. `the view` is the camera's only object, so a sentence that leaves it out is unambiguous and can be supplied: `turn 90 degrees about y`, PyMOL's `turn y 90`, and `turn the view by 30 degrees` all reach `turn the view 90 degrees about y`. A preposition after a framing verb is noise — `centre on the ligand`, `zoom on the ligand` and `focus on the ligand` are all `look at the ligand`, where before they PARSED as `look at on the ligand` and rendered back unchanged, so they looked accepted. ChimeraX's named directions become axes to look along, with the convention stated rather than guessed: the top looks down y, the front down z, the side down x. `look down the z axis` is `look along` it. **A relative move is refused by name, with the form that works.** `zoom in` used to parse as `look at in` — a sentence about a thing called "in" — because `zoom` is a synonym for `look at` and any trailing word became its object. GAWP's camera sentences are absolute, because a script has to reproduce the figure and a relative step only means something if you know where the camera was, so `zoom in`, `zoom out`, `pan left` and `move closer` now throw a message naming `zoom the view to <N> angstroms`. Inventing a step size would freeze a number nobody chose into every script that used the word; **the size is a question for Marc.** The error is also `.dead` in the continuation model rather than a viable prefix, so the decoder's mask cannot offer the fine-tuned model a sentence the parser will refuse. One correction inside this work: `90 degrees` lexes as ONE token carrying its unit, so splicing a separate `degrees` word made a sentence the parser's own lexer would never have produced. |
| 2026-11-27 | **Pictures, sources, and the small syntax every other tool has.** Fable's E.3 #8, #11 and #10. `save` in GAWP means save the VIEW, so every sentence about writing a picture was answered *Expected "the view", found "an"*; `save an image`, `save a picture`, `save figure.png`, `take a screenshot` and `render the image` now become `export the figure`, while `save the view as closed` is untouched — one verb, two objects, two meanings, which is why this is a rule and not a synonym. `draw` dispatches the same way, as fable warned it must: a picture word makes it `export`, a structure noun makes it `show`. `load 1ubq from the PDB` and its RCSB, PDBe, wwPDB and AlphaFold spellings parse and DROP the source, because GAWP's fetcher resolves an accession through its own audited path with an egress ledger and does not take a mirror from the sentence; an unknown source such as `from disk` is still refused rather than swallowed. And the familiar spellings: `residues 40-50`, `B factor greater than 50`, `chain E residue 45` (PyMOL writes the broad scope first, GAWP the narrow one), `everything except water`, `compare A and B` (the one verb where `and` means `to`), and a verbless `distance between A and B`, which is PyMOL's own command. Three corrections inside this work: the chain/residue swap first appended `of chain E` at the END of the statement and carried the colour with it; a rule turning `and` into `to` after `between` broke the very sentence it was added for, since §3 spells a measurement `between A and B`; and the verbless openings had to be added to the automaton's start state, because a word the parser accepts and the automaton cannot form is a sentence the fine-tuned model can never emit even though a user can type it. |
| 2026-11-27 | **Style-first, `make` on its complement, and the determiners finished.** Fable's E.3 #6 and #7 and E.2 #3a. People say the style before the thing — `show cartoon`, `show sticks for the ligand`, `show the protein surface`, `show the surface of the protein` — and three of those four PARSED, as sentences about things called "cartoon" and "the protein surface", which resolve to nothing. They rewrite to `show NOUN as STYLE`. `make`/`generate`/`create`/`build`/`give` dispatch on what ENDS the sentence, because the word means five things: a style gives `show NOUN as STYLE`, a colour gives `colour NOUN in COLOUR`, no object plus a style gives `show atoms as STYLE`, and anything else — `make it look nice`, `make the protein 50% transparent` — is still refused, which is what reaches the model. `show me X` drops the indirect object. `every`, `any` and `each` join `all` as determiners: `select every cysteine` used to render back unchanged, which meant it was looking for a thing called "every cysteine". Four things this rewrite broke and had to learn: `hide` cannot be style-first, because `hide the surface` became `hide atoms as surface` and GAWP applies that as *hide → 660 atoms* with the style ignored — a per-style hide is a capability it does not have, and the rewrite would silently clear the figure; a sentence already carrying `as` or `in` before its style must be left alone, or `show the protein in cartoon` gains a second introducer; the style's start must be found by scanning FORWARD, because walking back from the end matches `stick` inside `ball and stick` and splices `as` into the middle of the phrase; and a synonym cannot point at `make`, since the rewrite runs before the synonym table is read. |
| 2026-11-28 | **`the symmetry mates` — the crystal copies around this one.** `SYMMETRY_MAPS.md` §1.3's own spelling, with `the crystal contact` as a synonym because §1.5 says that is what the word is FOR: "is this interface real?" and "is my ligand at a crystal contact?" are the two daily questions and both start from seeing which copies come near. **NOT AN ATOM SELECTION, which is the whole of its design** — §1.2 makes an instance a transform plus a label rather than a third hierarchy level, so `show the symmetry mates` sets a scene property exactly as `colour the background in …` does, and `select the symmetry mates` is refused by name with the count said out loud. The operators come from a table generated from gemmi's IUCr tables (1184 group spellings, 16,699 operators) and committed, because writing crystallographic operators from memory is the plausible-wrong-answer R2 forbids where it would matter most; the table is checked by closure under composition and by the mates not clashing with the asymmetric unit, neither of which needs a second copy of it. The radius defaults to 5 Å. Three things followed. The engine's string branch for the lattice spellings had to stop catching `the symmetry mates`, which made the new entity case unreachable for one build — a guard that cannot fail, created and caught inside ten minutes. The shared reporter `UnappliedStatements` had to learn that a statement's OBJECT can be a scene property, not only that a VERB's object never selects, because it was printing the engine's refusal for a `show` — a refusal whose own text says "`show the symmetry mates` draws them". And the camera framed the asymmetric unit alone, so the first crystal-packing figure ran off all four edges: `visiblePoints` now carries the instances, which also fixes a biological dimer framing one monomer, a defect the assembly path had carried since instancing was wired. |
| 2026-11-27 | **`the co-factor` is a §6 frozen term, resolved against PDBe's published list.** It meant `the ligand` for one day, which was right in a one-ligand figure and wrong in exactly the structures anyone says the word about: on 1ATP it selected the ATP, and PDBe does not call ATP a cofactor. No viewer defines the word — PyMOL, ChimeraX and Mol* were all checked — so the only defensible answer is somebody else's citable list, and `Cofactors.swift` freezes it: 27 classes, 364 chemical component ids, fetched from `https://www.ebi.ac.uk/pdbe/api/pdb/compound/cofactors`, committed rather than fetched at run time because R7 forbids a networked test and a figure's meaning must not change when a database is updated. The rule is resolve-one-or-propose: exactly one match selects it and FREEZES the answer into the script with the class and the list that decided it (`show the cofactor as sticks  -> the cofactor = HEM (Heme, PDBe cofactor list) [stamp]`), several are listed with their classes and nothing is chosen, and none names the components that ARE present — because "no cofactor" about a structure with a visible ligand reads as a bug. Three things followed. The refusal needed its own error case: the first version reused `needsResolver`, whose sentence says "GAWP has no resolver for it yet. It is not that this structure lacks one", both halves false here, in a message written to prevent that exact falsehood. The nucleotide explanation became conditional, because on the β2 receptor it explained that PDBe excludes ATP to a user who had not mentioned any. And `the cofactor` parsed without being PUBLISHED: `GrammarVocabulary.entities` is built from `entityPhrases`, not from `Entity.allCases`, so the exported automaton and the on-device model's prompt had never heard of a word the parser understood. That gap is now a test over `Entity.allCases` with an explicit list of the cases that deliberately have no noun phrase. |
| 2026-11-29 | **`the small molecules` — the set a default style needed and §5 could not say.** Marc: *"All small molecules, ligands, co-factors and crystallization components should load as sticks by default unless instructed otherwise."* That set had no noun. `heteroatoms` is every HETATM and INCLUDES the solvent, so a style line over it would draw a hundred ordered waters as sticks; `the ligand` deliberately excludes water, metals AND the crystallisation additives, so it is a third of what he asked for. The new noun is `heteroatoms` minus the solvent: the ligand, the co-factors, the ions and the glycerol-and-sulfate chemistry that came out of the drop. **The ions are IN.** A buffer's sodium is as much a component of the drop as its glycerol, and the stick style draws a sphere per atom as well as the bonds, so a monatomic component stays visible rather than vanishing for want of one — measured in the real window on 1ATP's two manganese before the set was decided, because the alternative was to invent an exclusion for a problem that does not exist. |
| 2026-11-29 | **`and` between noun phrases cost twice as much per term, and GAWP writes that sentence itself.** §5's conjunction is decided by TRYING to parse a noun phrase after the `and` and rolling back — the right way to tell `show residue 238 of the mutant and the equivalent residue of wild type` from the filter conjunction §5.2 refuses. But the lookahead remembered nothing, and `parseFilters` re-entered it one level down, so each term re-parsed the whole tail: measured in a debug build, 0.1 s at six residues, 14 s at twelve, no answer after twenty minutes at twenty-five. `ResidueOpening.selectStatement` joins the open residues with `and`, so a drag across a dozen residues on the sequence ruler wrote a line the parser never came back from — a HANG, in a sentence no user typed. The lookahead is pure (it restores the cursor and discards the phrase), so it is now cached on `(cursor, stopAtFilters)`, which is exact rather than an approximation: 150 residues parse in 0.54 s and nothing the grammar accepts or refuses has changed. `ConjunctionCostTests` holds the ceiling and the ratio. |
| 2026-11-29 | **The cache made it cheap; it did not make it shallow, so GAWP writes the list instead.** Deciding the first `and` still means descending through every `and` after it, one stack frame per term — sixty of them killed a test bundle with SIGBUS, which is a crash and not a refusal. Two changes. **One:** `ResiduePhrase.listed` writes §5's `list` production, `residues 45 and 46 and 47 of chain A`, which is ONE noun phrase, is read flat, and takes 0.01 s at sixty and milliseconds at three hundred; the conjunction is left for joining CHAINS, where the count is two or three however many residues are open. Every sentence GAWP writes for itself now has that shape. **Two:** a hand-typed chain past 48 conjuncts is refused with `tooManyConjuncts`, which names the shorter spelling. The refusal is raised for the whole statement rather than at the `and` that hit the limit, because the truncated lookahead otherwise falls through to §5.2 and tells the user they joined two FILTERS, which they did not — a refusal in the wrong words is R2's plausible wrong answer wearing an error's clothes. |
| 2026-11-26 | **A statement that parses and resolves to nothing is no longer a success.** Marc's ruling, from fable's measurement: of 323 plausible sentences, 36.5% did what was meant and **21.4% parsed and then did nothing** — the largest single band, and the one a user cannot tell from working. Worse, the model never saw one of them: `CommandLayer.compile` treats a parse as understanding, so the only sentences offered for translation were the ones the PARSER had already rejected — the half of the language least likely to need help. Now both halves report. In the app, a line whose object resolves to nothing asks the on-device model what was meant and OFFERS the answer, exactly as a line nothing parsed does; the staleness check had to change with it, because it compared the model's request against the text in the box and the second caller passes a canonical line, so every such suggestion would have been computed and silently dropped — a guard that cannot pass. In the CLI, `run` prints the same notices it prints for `spin`: `select not applied — 'atoms named ZZ9' selects no atoms, so …`, where before a script with three dead lines in five answered `ok — 5 statements`. `remove` and `delete` map to `hide` in the same ruling, since GAWP never destroys atoms and `delete water` is a first-minute sentence now the icons are gone. |
| 2026-11-26 | **The whole chemistry vocabulary, after Marc said the six sentences were examples.** *"The examples I gave were not all inclusive, so include all, the example cbeta should also include all other residue atom names."* Residue classes now also include `positive`, `negative`, `positively charged`, `negatively charged`, `aliphatic`, `small`, `tiny`, `neutral`, `nonpolar`/`non-polar`/`apolar` and `sulfur-containing`/`sulphur-containing`, with VMD's and IMGT's memberships cited in `ResidueChemistry` rather than invented; `neutral` is computed as the complement of `charged` so it cannot drift from the set it is defined against. `surface` is `exposed`, recognised only in front of a noun because the word also ends the measure kind `the solvent accessible surface` — which it broke the moment it was a flag everywhere. Elements became selectable at all: `the carbons`, `sulfur atoms`, `the manganese`, through a new `ofElement` filter resolving against the same table the reader uses, since `colour by element` had existed since Phase 1 with no way to SELECT one. Atom names take both spellings — `CB atoms` and `beta carbons`, `CA atoms` and `alpha carbons` — and the generic `<NAME> atoms` rule already covered every other residue atom name: `CG`, `OD1`, `NE2`, `SD`, `OG1`, `CZ`, `NZ`, `OE1`, `C1'`. A multi-word adjective in front of a noun was impossible until now, which is why `negatively charged residues` had been falling through to the name lookup. |
| 2026-11-26 | **Chemistry, and the synonyms a person actually types.** Marc, with the tool rail coming out of the window: *"I want GAWP to be able to cope with most obvious sentences it is given"*, and six chemistry sentences by name. Added: `acidic` and `basic` as flags, whose sets were already in `ResidueChemistry` with no word to reach them; residue names in English (`cysteines`, `lysine residues`, `LYS residues`) canonicalising to `residues named CYS`, with the ONE-LETTER codes deliberately excluded because `C` is cysteine, carbon and chain C; `CB atoms` as `atoms named CB`, where `CA atoms` means the α-carbon and calcium stays reachable as the component; `in contact with` and `contacting` as spellings of `touching`; `all`/`everything` as determiners in front of a noun phrase; the article stripped before a component id, so `the ATP` is ATP; and `the co-factor` as the ligand, with its limits recorded where the synonym is. A filter's target may now DESCRIBE rather than name — `within 4 Å of hydrophobic residues` — which needed the noun phrase to travel on the filter and cost a filter in the attempt: the target swallowed the outer phrase's trailing filters until it was scoped to a head. Verb synonyms from fable's reading of PyMOL's `keywords.py`, ChimeraX's command index and Mol*'s query language: `get`, `download`, `display`, `paint`, `superpose`, `superimpose`, `overlay`, `pick`, `highlight`, `deselect` (a whole statement, `select nothing`) and `calculate`. **`make` and `generate` are deliberately not synonyms**: of seven `make` sentences collected, one meant show-as-a-style, two colour, one transparency, one "build me a surface" and two were taste. A word that means five things needs a rule, not a table line. |
| 2026-11-26 | **The camera's CENTRE and SCALE became sayable: `pan the view to 12.3 4.5 -6.7` and `zoom the view to 19.8 angstroms`, the 23rd and 24th verbs.** `turn the view …` made the orientation sayable on 2026-11-25 and stopped there, and the app's own source carried the gap in writing — *"a pan and a zoom are still exempt … a figure's centring and scale still do not travel in its script"*. The visible symptom was a zoom silently discarded by the next statement, because the camera is rebuilt from the script after every line and the script did not know the zoom had happened. Both new sentences are ABSOLUTE, like `turn`'s net angle and for the same reason: a relative `pan by` would write one line per gesture and replay somewhere else. `zoom` remains a synonym for `look at` when an object follows it — `zoom ATP` frames ATP, as it does in every other viewer — and keeps its own verb only in front of `the view`, so the count grows by two and not three. The unit word is written for a distance and omitted for a coordinate: `to 19.8 angstroms` could otherwise read as a factor, while `to 12.3 4.5 -6.7 Å Å Å` says three times what a reader already knows. |
| 2026-11-23 | **Observation for the author: an unparseable LINE aborts the CLI's whole script and costs the app only that line.** `sharpen the map by -50 A^2` (ASCII where the grammar wants `−50 Å²`) is refused by BOTH binaries, so they agree about the grammar. They disagree about the other nineteen statements around it: `gawp-cli run` stops at the parse error and writes no figure, while the app reports `refused` for that line and applies the rest, then exports a figure from them. Neither is silent and the user is told in both. The question is whether a FIGURE should come out of a script GAWP could not fully read, and §5's conjunction rule above already answers the analogous case inside one statement — "a part that cannot be resolved as a phrase throws rather than being skipped — so a mistyped half is heard about instead of silently halving the figure". The same reasoning applied to a script argues the app should refuse to EXPORT when any line was refused, while staying usable interactively, which is the narrow change: it leaves the command bar alone and makes the artifact match the script. Recorded rather than made, because it changes what the app does with a user's work and the principle is stated for statements, not scripts. Found by running one representative statement for all twenty verbs through both binaries and comparing, which is a check the parity corpora cannot make: they contain only lines that parse. |
| 2026-11-23 | **`and` joins NOUN PHRASES — §5 amended, closing the open item of 2026-11-19.** That entry recorded §9's own worked example, `show residue 238 of the mutant and the equivalent residue of wild type`, as unparseable and left the conjunction to the author: §5 gives `noun-phrase := [count] entity list? filter*` with no conjunction of noun phrases, so the example sat outside the grammar by one production. Marc authorised the addition, and §5 now reads `object := noun-phrase ("and" noun-phrase)*`. **It binds at the noun phrase and never at the filter.** §5.2 is unchanged and `and` still never joins filters, so `show residues within 5 Å of ATP and buried` is refused exactly as before, and `select residues from 44 to 50 of chain A and chain B` is the UNION of two phrases rather than "of chain A and chain B". That reading is forced by §5.2 rather than chosen here; a user who wants the other meaning writes two statements, which also makes the script say which they meant. The two are told apart by TRYING to parse a noun phrase after the `and` and rolling back, because deciding it from a keyword list would be a second definition of what a noun phrase is. **`or` was NOT added**: no disjunction was authorised and inventing one would be the parser writing grammar. **`the equivalent <entity> of <structure-ref>` now also heads a noun phrase.** §5.1 lists it among the filters and it names its own entity inside its own text, so read as a filter the second half of §9's example has no head — which is why that example still would not parse once the conjunction existed. It renders as itself rather than as `the residue the equivalent residue of wild type`, and round-trips. A conjunction resolves as the union of its parts, and a part that cannot be resolved AS A PHRASE throws rather than being skipped — so a mistyped half is heard about instead of silently halving the figure. A part that resolves to NO ATOMS contributes none, which is what a single phrase already does: `show the metals` on a structure with none selects nothing and is reported as such, and the conjunction must not invent a different rule for the same words. **I had written the opposite here** and the R1 sweep caught it inside a minute, because the example I chose to illustrate it did not parse either. |
| 2026-11-17 | Two-tier architecture; LLM out of the parse path |
| 2026-11-17 | Implicit AND + named steps only; unary negation legal; no parens |
| 2026-11-17 | `and` joins list items only, never filters |
| 2026-11-17 | Vague terms freeze on first use, with version stamps |
| 2026-11-17 | All three escape hatches, sequenced PyMOL → Python → Swift |
| 2026-11-17 | `work on` is input-only and expanded away; no hidden state in scripts |
| 2026-11-17 | Alignment non-destructive, transform frozen in script |
| 2026-11-17 | Author numbering always; cross-structure equivalence via frozen alignment |
| 2026-11-17 | Member vocabulary adapts to file provenance |
| 2026-11-17 | Hierarchy capped at two levels: group → structure → member |
| 2026-11-17 | All six open items closed across STYLE.md, ANNOTATION.md, SYMMETRY_MAPS.md |
| 2026-11-17 | Generic residue numbering is a first-class numbering frame (ANNOTATION.md) |
| 2026-11-17 | Default view on load is biological assembly 1, discrepancy stated |
| 2026-11-17 | §12.2 corpus updated: `salmon` is a legacy colour name and canonicalises to `light pink` per STYLE.md §1. Legacy names remain accepted on input. |
| 2026-11-17 | **Two modifier forms added, both already required by `STYLE.md`.** `by <property> from <N> to <M>` (§4 rule ③, the frozen ramp range) and a named material prefixing a colour, `in waxy deep blue` (§6). Neither parsed before: `STYLE.md` was written after the grammar, and these were the two places it added syntax rather than vocabulary. Found by the Phase 2 scene layer, whose tests use the spec's own example statements verbatim. |
| 2026-11-17 | **`measure` takes a scope tail.** `SYMMETRY_MAPS.md` §3 lists `measure clashes in the mutant`, `measure the radius of gyration of the protein` and `measure the centre of mass of the ligand`; none parsed, because `in`/`of` fell through to the colour-modifier path. Added, and the definite article is now part of the canonical form for the singular-noun kinds (buried area, radius of gyration, centre of mass, distance, angle, dihedral) and absent for the plural and acronym ones, matching §3's own examples. |
| 2026-11-17 | **Multi-word properties match longest-first.** `consumeProperty` consumed a single token, so `local resolution` — a listed property — took "local" and left "resolution", making it unusable. |
| 2026-11-17 | **`at least` and `at most` removed from the comparators.** Both were in the vocabulary and the filter parser consumes one token, so neither could ever match. §5 specifies `above` and `below`; mapping the others onto them would be semantically wrong, since those are exclusive and "at least" is inclusive. Removed rather than half-supported. |
| 2026-11-17 | **`advance()` throws instead of trapping.** It returned `t[i]` with no bounds check, so any unguarded call at end-of-input crashed the process — `show at` was enough, and a dozen call sites were unguarded. Found by constrained decoding fuzzing the parser (task 3.1). `unexpectedEnd` is also the right answer semantically: `show at` is incomplete, not wrong. |
| 2026-11-17 | **Observation, no change: the `of <structure>` scope takes a noun phrase, not a bare literal.** `show chain A of 2rh1 as cartoon`, `show the ligand of 2rh1 as sticks` and `show water of 2rh1 as spheres` all parse; `show CAU of 2rh1 as sticks` does not, because a bare ligand code is consumed by `consumeName`, which has no scope tail. §7's only example of the construction (`show chain A of the mutant as cartoon`) is a noun phrase, so the grammar is left alone and generator ② uses the specified form. Worth the author's attention as an open item: a user who types a three-letter ligand code is likely to expect the scope to attach there too. |
| 2026-11-18 | **`as <name>` belongs to `load` alone; every other verb requires a real style.** The `as` clause fell back to consuming a bare name whenever no style matched, for any verb, so `show the protein as nonsense-style` parsed and round-tripped. §4 gives the naming form only to `load` (`load mutant.cif as the mutant`), and every other `as` in the spec introduces a style. This mattered beyond the grammar: constrained decoding takes its mask from this parser, so the mask would have accepted `show the protein as banana`. Found by a corpus test asserting that a deliberately broken template is refused. |
| 2026-11-18 | **`with <colour> carbons` now accepts a stepped colour.** The decoration clause used `consumeName()`, which stops at a modifier boundary — and a bare hue is one — so `with yellow carbons` worked while `with light green carbons` and every other stepped colour failed. STYLE.md §11 defines the decoration production (`"with" (carbons \| outlines \| shadows \| carve \| probe \| hydrogens \| …)`) and §71's example is `with yellow carbons`; the colourable decorations are `carbons` and `hydrogens`, being the only ones the spec gives a colour. Found by the PyMOL translator, which maps `grey80` to "light grey". |
| 2026-11-18 | **`without <entity>` implemented.** §5.4 names `without hydrogens` verbatim as a legal unary negation beside `not buried`, and it did not parse. It is subtractive and applies at ATOM granularity even under a residue-granular noun: excluding hydrogens from a sidechain selection drops hydrogen atoms, not every residue that has one. `not without hydrogens` is REJECTED — `without` is itself the negation, a double negative is not a specified form, and the first implementation silently ignored the `not`, which changed the selection rather than refusing it. |
| 2026-11-18 | **`the nucleic acid` added to §5, and `the protein` no longer matches DNA.** §5 listed no nucleic-acid entity at all, so the grammar could not name DNA or RNA — a viewer that cannot say "the DNA" cannot make a figure of a protein–DNA complex, which is a large share of structural biology. Worse, `the protein` resolved to *any polymer*: on the Drew–Dickerson dodecamer, a pure B-DNA duplex, it selected 486 of 566 atoms, and in a complex it would have selected both and captioned the result "the protein". The file states which — `entity_poly.type` distinguishes `polypeptide(L)` from `polydeoxyribonucleotide` — and the reader was parsing that row for its sequence and **discarding the type**. `the DNA` and `the RNA` canonicalise to `the nucleic acid`, because a caption says DNA while the script keeps one canonical form. Found by committing the first non-protein fixture. |
| 2026-11-18 | **`FORMAT` defined, and `export [as FORMAT]` now parses.** §4 specifies `export [at WxH] [as FORMAT]` and the grammar defines no `FORMAT` production anywhere, so the clause was never implemented: `as` always introduced a style, and `export as png` failed with *Expected a style, found "png"*. `FORMAT := png \| pdf \| svg \| tiff` — the two formats the specs themselves name, plus the two a journal submission routinely asks for. **JPEG is deliberately excluded**: a lossy codec on a figure that encodes scientific claims is a corruption the reader cannot see. Which formats the renderer can actually *write* is a separate question, answered loudly at export time rather than by refusing to parse — a format the grammar cannot say is a format a user cannot ask for, and R2 prefers a clear refusal to a silent absence. |
| 2026-11-18 | **Observation, no change: `the interface` and `the pocket` accept no scope.** `show the interface in chain A as surface` and `colour the pocket of 1ubq in red` both fail, while all ten other entities accept both the `in chain X` and `of <structure>` forms. These are the two DERIVED entities — computed from the structure rather than read out of it — so the asymmetry is coherent, and §5 specifies no scoped form for either. Found by generator ④'s canonicality check. An open item for the author: scoping a derived entity is meaningful (the interface *of a given chain*) and a user is likely to try it. |
| 2026-11-18 | **§7.3's self-containment claim is qualified: it holds for every form §7.3 discusses and NOT for pronouns.** §7.3 says "Reorder, delete, or copy any line and the meaning never changes", but §5.3 provides pronouns and `colour them in red` means whatever the previous line selected. §7.3's real assertion is that `work on` is expanded away so no line inherits a hidden scope — true, and narrower than order-independence. The Script workspace therefore classifies each line as self-contained or depending on its predecessor, reorders the former freely, and REFUSES a reorder that would change what a pronoun refers to, offering `call that <name>` as the fix (§5.4's stated purpose). Resolving the pronoun silently into a residue list was rejected: it invents a binding the register owns, and that expansion is where a wrong residue enters. |
| 2026-11-18 | **The constrained-decoding mask was sound but incomplete, and is now both.** `viability` treated any real token in the wrong place as a dead end, but the first word of a multi-word terminal throws exactly that — so `ball and stick`, `hydrogen bonds`, `buried area`, `radius of gyration`, `centre of mass`, `local resolution` and every stepped colour were UNREACHABLE under the mask, and task 3.1's 100% validity was partly achieved by shrinking the language. Also fixed: `between` reports a missing operand as "end of statement" where the classifier recognised only "end", and a trailing clause keyword (`in`, `of`, `within`, `as`, `by`, …) awaits an operand rather than being wrong. The governing principle is now explicit — a false `viablePrefix` costs only exploration, since the finished statement is still validated by a full parse, while a false `dead` costs language, so doubt resolves to viable. `above`/`below` are deliberately excluded, being comparators that need a property before them. |
| 2026-11-18 | **The verb set is 18, not 16, and four of SYMMETRY_MAPS.md's own map examples did not parse.** §2.3 lists `sharpen the map by −50 Å²` and `slice the map through ATP` under "Further verbs", so under R1 those examples win and §4's prose count is corrected — the same correction INTERFACE.md §2 needed when it said "the eight things" above a list of seven. Also added: `the map` as an ENTITY (§2.3 writes `show the map within 2 Å of ATP` and `colour the map by local resolution`, which only a noun can take); `at <N> sigma` as a MODIFIER (§2.2's `show the difference map at 3 sigma` — it had to go to `modifierHead`, because `filterHead` claimed `at` first and modifierHead defers to it); and `through <name>` as a clause head. The error message now reads the count from `Verb.allCases` so it cannot drift again. |
| 2026-11-18 | **The lexer accepts a typographic minus.** The specs write U+2212 throughout — `sharpen the map by −50 Å²` — and `Double("−50")` is nil, so the token fell through to `.word` and the statement would not parse. U+2212, en dash and em dash all normalise to a hyphen for numeric classification, which is also what a user pasting out of a PDF or a word processor will arrive with. `Å²` is now a unit token in its own right. |
| 2026-11-18 | **Multi-word flags implemented** (`ANNOTATION.md` §7): `well supported by density`, `a crystal contact`, and their negations. SYMMETRY_MAPS.md §2.4 names `select residues not well supported by density` as the sentence the whole density-support layer exists to make work, and it did not parse. Matched longest-first, since `well supported by density` would otherwise read as the word `well` followed by a `by` clause. Negation needed the EARLY `not` return in `filterHead`, not a new `case` — the switch sits behind that return, so a case added there was dead code that compiled and changed nothing. |
| 2026-11-18 | **`residue 238` implemented — §9.1's load-bearing rule had nothing to bear on.** §9.1 says "`residue 238` always means author numbering of the named structure. Never a global index. Never `label_seq_id`" and gives `show residue 238 of the mutant` as its example; the form did not parse. A bare number after `residue`/`residues` is now a range filter, canonicalised internally to the existing `from N to N` so there is ONE representation of a residue range, and rendered back as the bare number since `from 238 to 238` is not what anyone types. Found while building the annotation ribbon (task 4.10), whose click gesture needs exactly this form. |
| 2026-11-19 | **`everything` and `all` added to §5 as synonyms of `atoms`.** Neither was in the grammar, so `colour everything by charge` reported *"nothing in this structure is called 'everything'"* — false in the same way §6's vague-term errors were, and about a word every PyMOL user types without thinking: §12.1's own migration example opens with `hide everything`. The converter handled it, so a migrated script worked while the same word typed by hand did not. Not a new entity — `atoms` already resolves to the whole universe, so these are synonyms exactly as `the DNA` is one for the nucleic acid. Found by checking whether a charge ramp could be applied to a whole file. |
| 2026-11-19 | **Observation, no change: `for <noun>` parses as `forDuration`.** §4's `compute KIND for NOUN` and `spin [for N seconds]` share the `for` keyword, and the parser gives both the kind `.forDuration` — so a scope operand arrives labelled as a time. The executor reads both kinds and the behaviour is correct, but `compute SASA for the protein` first reported "over everything" while the user had named a scope: the NUMBER was right and the SCOPE was silently the whole structure. The two are distinguishable on whether the operand is a quantity, and changing the kind moves the decoding automaton, so it is left for the author rather than repaired silently. Found by implementing §4's own `compute` form. |
| 2026-11-19 | **Open item for the author: §9's own example needs two things §5 does not define.** §9 writes, under "Cross-structure equivalence only ever goes through a frozen alignment", the fenced example `show residue 238 of the mutant and the equivalent residue of wild type`. It cannot parse, and the reason is not a defect in the parser: §5 gives `noun-phrase := [count] entity list? filter*` with **no conjunction of noun phrases**, so `show <noun phrase> and <noun phrase>` is outside the grammar (`show water and the ligand` is refused too, correctly). **Correction, same day:** `the equivalent <entity> of <structure-ref>` IS specified — §5.1 lists it among the filters, and I had looked only at §5's entity production. It was the one filter in §5.1 that nothing implemented (`Filter.Kind.equivalent` in the AST since Phase 1, the keyword in the table just as long, no clause reading either) and it is now built, resolving through the frozen alignment exactly as §9 requires. What remains for the author is only the `and` joining two clauses: §5 gives `filter*` as a sequence and §5.2 says `and`/`or` never joins filters, so §9's example sits outside the grammar by one conjunction. §5's `list` production, which DOES apply to every entity, was separately found unimplemented for residues and is now built. |
| 2026-11-19 | **Open item for the author: `look at NOUN [from DIRECTION]` names a non-terminal §5 never defines.** §4's verb table gives the form, `Modifier.Kind.fromDirection` has existed since Phase 1, and **no clause produces it** — `look at ATP from the front` does not parse. §5 defines `colour`, `step`, `hue`, `material`, `lighting` and the rest, and no `direction`, so building this means inventing a closed vocabulary (axes? named views? `down the two-fold`?) and that is a language decision, not a repair. Recorded rather than guessed, for the same reason as the noun-phrase conjunction above. Found by sweeping every `Modifier.Kind` for a producer, which also showed `fromDirection` to be the only case nothing creates — the reachability test covers public TYPES, not enum cases. |
| 2026-11-19 | **Correction: `FORMAT` parsed and two of its four were never written.** The 2026-11-18 entry below defines `FORMAT := png \| pdf \| svg \| tiff`, "the two formats the specs themselves name, plus the two a journal submission routinely asks for". All four parsed. `export as svg` and `export as tiff` wrote files with **PNG magic bytes** under `.svg` and `.tiff` names, and reported *"wrote … at 300 dpi"* — a raster sent to a journal that asked for vector, with the output claiming it had done what was asked. TIFF is written now (`CGImageDestination` already took a type identifier), and carries NO embedded script, so a TIFF figure is not regenerable and the export line says so — `iTXt` is PNG's own structure. SVG is refused outright: GAWP has a vector writer, which is what `.pdf` uses, and no SVG container for it. Found by testing a claim in this log rather than trusting it. |
| 2026-11-20 | **`use` added as the twentieth verb — `STYLE.md` §11 states it outright.** The grammar delta there reads `verbs += "use" style-sheet`, and §10 gives the form: `use the Elora style`. Added the same way `sharpen` and `slice` came from `SYMMETRY_MAPS.md` §2.3 and `annotate` from `ANNOTATION.md` §2 — the count is corrected here rather than a spec's own backticked example being left unparseable (R1). §4's prose says 16; the running total is now **20**. The sheet's name is taken literally, like `re-resolve`'s and `unalign`'s argument, because a lab's name for its own look is not something the grammar owns. A sheet may use only `show`, `colour` and `label`: it changes how a figure looks and never what it shows, so a house style cannot quietly hide waters in every figure of a paper. |
| 2026-11-20 | **`with shadows` is the script's request for tier C, and a spec had already said so.** The release review recorded ray tracing as blocked on a design decision — *"none of the twenty verbs covers it… no spec names a syntax for it, so it is not a build task"* — and the counter-evidence was in GAWP's own error message: `decoration with shadows: shadows need the tier C path; use --trace`. `STYLE.md` §11's grammar delta lists `shadows` among the decorations, so the syntax was named a spec ago and only the wire was missing. Answering it with a **command-line flag** was the part that mattered: §7 stamps provenance so a reader can regenerate a figure from its script, and a figure that needs a flag the script does not record is one the script cannot regenerate. `--trace` stays as a synonym. Tier C draws spheres, so a cartoon or surface asking for shadows is now REFUSED with the reason rather than traced anyway — that printed a warning and produced the figure until today, and a warning above a wrong figure is still the figure a reader keeps. |
| 2026-11-20 | **`look at NOUN from DIRECTION` is built, and `DIRECTION` is the six faces of a box.** The 2026-11-19 entry recorded this as an open item because §5 defines no `direction` non-terminal and inventing one "is a language decision, not a repair". It is still a decision, and this is the one most consistent with the specs rather than a free invention: §4's own example names `the front`, so `front` has to be in the vocabulary, and the natural closure of one face is the other five — `front`, `back`, `left`, `right`, `top`, `bottom`, which is also what every viewer in the field offers under exactly these words. **Symmetry-relative views are deliberately excluded**: `down the two-fold` needs an axis the statement does not name, and that is the decision the entry was actually waiting on. The article is optional in and canonical out, so `from top` renders as `from the top`. R1 is satisfied: §4's example parses. **`from` heads a distance filter too**, so the discrimination exists on both sides — the modifier declines `from` unless a direction follows, and the filter declines it when one does. With only one side built, `from the front` parsed and `from top` did not, because a bare name backtracks out of a filter and an entity does not; half a discrimination looks built. The camera turns relative to the ORIENTED view, because "the top" means the top of what the user is looking at and not +Y in the depositors' frame, and an unknown direction leaves the camera alone rather than defaulting to the front — so a seventh direction added without a case fails loudly instead of quietly showing the front. |
| 2026-11-21 | **`without` can head a decoration as well as a filter.** `STYLE.md` §3's decoration list ends `without arrows`, and the statement `show the protein as cartoon without arrows` answered *Expected end of statement, found "without"* — the word was claimed only by `filterHead` for §5.4's `without hydrogens`. The discrimination is the one `with` on the line above already uses, and the one `from` needed for `from the front`: the **filter claims it first**, because selecting atoms is the older and more load-bearing reading, and the decoration takes it only when no filter wants it. The second half matters as much: the word after `without` has to BE a decoration. Claiming it on any noun made `select sidechains without bananas` parse — a typo quietly becoming a modifier, on the one verb that has no `with` clause to catch it — which the corpus test for `without hydrogens` caught within a minute of the change. Both branches now require what they name: an entity for the filter, a decoration for the decoration. |
| 2026-11-25 | **A bare hue before the object is the object.** Fixes the entry below it. `load blue` parsed as an `inColour` modifier with NO OBJECT and rendered `load in blue`; `select blue`, `show blue` and `hide blue` did the same. The fix is narrower than the one that was deferred: **a modifier modifies something**, so the bare-colour shorthand applies only once an object has been read, and before that a hue is the object. `modifierHead` takes `afterObject`, and the two sites that decide "object or modifier?" pass `false`. §4, §5 and the canonical forms are untouched — `colour them red` still renders `colour them in red`, and no valid sentence can need a colour clause with nothing to colour. `load blue` now loads a file called blue, and `select blue` selects something named blue, which reports no atoms match rather than rendering nonsense. |
| 2026-11-24 | **A bare hue after `load` or `select` is swallowed as a colour, and the statement renders as nonsense.** `load blue` does not load a structure called blue: it parses as an `inColour` modifier with NO OBJECT and renders `load in blue`, which means nothing and does nothing. `select blue` does the same. Found while writing the margin's tests, because the margin drew a blue swatch beside a line that sets no colour, and the margin was right — it draws what the parser says. The defect is narrow: only an EXACT hue word is taken, and only by a verb that accepts `in <colour>`. `load blueprint`, `load cyan.pdb` and `load 1ubq` are all correct. The practical cost is small, since few files are named exactly `red`, but it is a SILENT WRONG ANSWER of the kind R2 forbids — nothing refuses, nothing warns, and `load in blue` is rendered back as though it were a sentence. **Not fixed here**: requiring `load` to take an object before a colour clause is allowed touches §4 and §5 and the canonical forms, which are the author's call. Pinned by `MarginTokensTests.bareHueIsSwallowed`, which asserts TODAY's behaviour and tells whoever fixes the grammar to delete it and this row together. |
| 2026-11-23 | **Synonymous prepositions canonicalise, per verb — the grammar accepts more spellings and still renders one.** Marc: *"Surely compare 'with' and compare 'to' should be the same? I want GAWP to be aware of subtle language changes like this so it is flexible. This was the idea behind using the LLM in the first place."* He is right, and `compare 1ubi with 1ubq` was a dead end: it produced a decoration modifier instead of a target, so the app answered "nothing to compare it with" while `compare 1ubi to 1ubq` reported an RMSD. **§4's closed verb set is unchanged and so is the canonical rendering** — `compare A with B` renders as `compare A to B`, exactly as `5A` renders as `5 Å` and `color` as `colour`. Several spellings in, ONE form out, so a script stays deterministic and a diff stays readable. The table is `Vocab.prepositionSynonyms`, keyed by verb because the same word means different things elsewhere: `with` is a target for `compare`, a DECORATION in `show … with shadows`, a PROPERTY in `label … with residue name` and a FILTER in `residues with B-factor above 40`. Accepted now: `compare`/`align` take `with · against · onto · versus · vs`; `label` takes `by`; `spin` takes `around` for `about`; `measure KIND from A to B` is `between A and B`; and **`show NOUN in STYLE` is `as STYLE`** — that one was not a refusal but a SILENT WRONG ANSWER, parsing as the filter `in <a structure called cartoon>`, selecting nothing, drawing nothing and rendering back unchanged so it looked accepted. Each has a control test asserting the word keeps its other meanings. |

| 2026-12-17 | **`about -y`, BECAUSE HALF OF EVERY DRAG SAID THE LONG WAY ROUND.** Marc's ruling of 2026-12-18, `negative-named`, with the note *"Grammar should be aware of x y and z"*. Drag the figure one way and the script said `turn the view 22.9 degrees about y`; drag it the same amount the other way and it said `337.1 degrees about y`. Both are the same rotation and both replay exactly, which is why no round-trip guard ever saw it: those ask where the camera lands, never whether the sentence can be READ. `rotation(from:to:)` snaps to a NAMED axis wherever it can, and the only way to name an anti-aligned axis positively is to go the long way round — so this was deliberate, and it shipped on the gesture people use most. In a product whose whole claim is that the script is readable, a reader of their own script met a number that looks like a mistake on half the drags they make. The grammar now accepts `-x`, `-y` and `-z` and means them; `rotation(from:to:)` prefers the short angle about a negated named axis; and `axisPhrase` spells it. Old lines are untouched and still parse, so no frozen record moves. **The axis vocabulary that made this a choice rather than a bug report was added the same day**: `about banana` used to parse, canonicalise to itself — GAWP reporting that it had understood — and then be dropped in silence by the renderer, which is R2's worst outcome. That guard hardcoded `["x", "y", "z"]` beside `Vocab.axes`, which already held exactly that list; it reads the vocabulary now, so the two cannot drift. |
| 2026-12-17 | **A DRAGGED PAN SAID SOMETHING THE CAMERA DID NOT DO, AND NOW SAYS ONE DECIMAL.** Marc's ruling of 2026-12-18, `round-the-drag`. `CommandLayer.coordinate` wrote two decimals and the pan clause parses one, so the card said `pan the view to 12.5 3 -4.25` and the camera sat at `pan the view to 12.5 3 -4.3` — at most 0.05 Å, invisible in the viewport, and a figure nobody would call wrong. **§1 makes the script the state, and here it was not.** `coordinate`'s own comment called two decimals *"the same two-decimal form the drag's own sentence uses"* while `CommandLayer.angstroms`, three lines below it, is one decimal and is documented as *"the same shape the camera's own sentences use"* — one of the two camera formatters disagreed with the parser, and the comments asserted they agreed. It is one decimal now, so every pan GAWP writes says exactly where the camera is. **The blast radius was a tenth of what the decision card estimated, and the card was wrong because I had not read far enough.** `GAWPApp` carries its OWN `coordinate`, already one decimal, and that is what writes the app's dragged pan, its zoom distance and its slab thickness — all three already round-tripped. The only caller of the two-decimal one was `CommandLayer`'s own pan-step sentence. Nothing stored changes, and no frozen record moved. **The test that pinned the defect carried its own instruction** — *"the drag round-trips now, so delete this test"* — and it was written to fail in either direction, which is why the change could not be made quietly. |
| 2026-12-18 | **BOTH NUMBERS OF EVERY NOUN, and `colour by heteroatom`.** Marc: *"Color by heteroatom should work, so include it"*, *"Use synonyms, so hetatom works too"*, *"Also make sure plurals work for this and all other grammar objects"*. The noun table had been grown a spelling at a time and whoever added one rarely added its other number, so the gap was invisible — each noun worked in the sentence its author tried. **Measured: 101 of 133 implied counterparts did not resolve**, `ligands` among them while `the ligand` had worked all along. They are CURATED, not generated: a mechanical `s` toggle proposes `densitys`, `2fo-fcs`, `boths` and `c-terminu`, and misses `termini`, the one plural no `s` rule reaches. The toggle PROPOSES; the additions and `pluralExempt` — every spelling whose other number is not a word, with its reason — decide. `PluralCoverageTests` pairs the two, so a noun added in one number fails rather than joining a backlog, and a second test holds each exemption to being still needed. Running the guard found twelve more a reading had missed, including `pockets` and `metal ion`. `carbons` turns out not to be an entity at all — it resolves through the element path, so it is checked as a sentence. **`by heteroatom` means what the field means by it**: ChimeraX's `color.py` filters `element_numbers != 6` and PyMOL's `util.cnc` colours all but carbon, so carbons keep the colour they had and the non-carbons take their element colours — the mirror of GAWP's existing `with yellow carbons`. It also corrected `ChimeraXReader`, which mapped `byhetero` to `element` and so repainted carbons an imported session had left alone. |
| 2026-12-18 | **`colour the protein by bananas` PARSED, and coloured nothing.** It canonicalised unchanged and went into the script; the figure came out in whatever the load default had chosen, with nothing said about the line. §5's `by <property>` slot is open on purpose — `compare the models by RMSD` and §12.3's `show the top 5 predictions by ipTM as cartoon` name data `ColourProperty` does not own, and Marc's `props: build-four-drop-two` ruling took ipTM out of the colouring list the same afternoon while leaving it sayable as a ranking. **So the test is not the verb**: `colour` always colours, `show` colours unless the object carries a count, and the rule reads `NounPhrase.count`. Checked before a line was written: every `colour … by X` in the specs and corpus names a known colouring except `bananas` and `unicorn`, which exist to be refused; of the four `show … by` forms, `dssp` canonicalises into the list, `chain` is in it, `ipTM` carries a count and `by default` is prose. It went in `Canon.parse`, the one place every path shares, for the reason the `fetch the map` rewrite above it gives. **And it nearly removed three colourings from the list it protects**: `Continuations.viability` masks the constrained decoder and its switch is exhaustive, so the new refusal had to be classified, and the obvious `.dead` would have made `local resolution`, `secondary structure` and `temperature factor` unreachable to the model — the parser cannot match a two-word spelling against one token, so a first word alone falls to the open slot. It asks `ColourProperty.beginsAColouring` instead. The guard for that then failed two of three cases for being better than expected: `secondary` and `temperature` are synonyms in their own right and come back `.complete`, not `.viablePrefix`. |
| 2026-12-18 | **A CANONICAL SENTENCE IS WRITTEN DOWN IN THREE PLACES, and fixing two of them left the gate red.** `h wat >5 of lig` and its expansion are quoted in `LexerTests`, in §2 of this document, and a third time in `scripts/phase123-audit.sh` as acceptance check 1.2; `show spheres, resn HOH` is quoted in `PymolTests` and again as check 3.4. The article ruling changed what GAWP writes, both test suites and both spec quotations were updated, and the gate still failed — 74 of 76 Phase 1-3 checks — because the audit scripts live outside `Tests/` where neither the test sweep nor `speccheck.sh` reaches them, and **nothing in the repository enumerates the places a canonical sentence is quoted.** The grep that found them (`"(hide\|show\|select\|count\|colour)[^"]*\b(water\|backbone)\b"` over both audit scripts) also showed what not to touch: eval JSONL rows whose prompt and reference match each other, a style fixture, and an expectation that is a refusal message are not canonical-form assertions, and the twenty-two `hide water` lines in `ci.sh` are INPUTS that exercise the bare spelling the grammar still accepts. Two edits out of twenty-eight matches. The open question this leaves is whether the canonical forms should have one source the quotations are generated from, as the verb table on the site already is. |
| 2026-12-18 | **THE GROUND HAS BEEN SAYABLE FOR WEEKS, AND THE REFUSAL WENT ON DENYING IT.** The 2026-11-24 row below records that the language cannot name a figure's ground, so `run --ground` was refused and the gap left as an open item for the author. Probed today before asking Marc to decide it: `colour the background in black` parses, resolves, reports `ground black · #000000`, and the exported corner pixels of a black and a white ground differ — it reaches the figure, not just the log. `select the background` refuses with *"it is the figure's ground, not part of the molecule"* and names the statement that sets it. **The item closed itself and nothing came back to the message.** `run --ground` was still telling users *"the script cannot say its ground"* — a falsehood, delivered in the one place somebody who wants the feature looks. It now names the statement, the way the `--material` refusal beside it always has. **The refusal was right and its reason was stale**, which is the harder half of this failure mode: a correct behaviour explained by a sentence that has quietly become untrue. |
| 2026-12-18 | **`use deuteranopia vision` — THE ACCESSIBILITY CHECK, SAYABLE.** Marc: *"lets also add colorvision grammar as this is a good accessibility feature."* GAWP has had the simulation since 2026-11-20 — Viénot–Brettel–Mollon, a `--simulate` flag and a live toggle agreeing to 3/255 — and **no way to say it in the language**. So a figure's script could not record that it had been checked, and a collaborator could not re-run the check by replaying the script. **NO NEW VERB, which is what §4's closed list requires:** `use` already tells a style sheet from a saved view *"by the noun the phrase ends in — which is how a reader tells them apart too"*, and a lens is the third noun it takes. `use normal vision` turns it off, and the lens is found by walking the script BACKWARDS, last one wins — the rule `polymerStyle` is chosen by. A running variable would have made a later `normal` indistinguishable from never having asked. The recogniser returns `ColourVision??`: `.some(nil)` means "this statement asks for no lens" and `nil` means "this is not about vision at all", and a caller that flattened the two would turn every style sheet in every script into a lens reset — pinned by a test, and restoring the flattening fails it. R2 is served by `namesAVision`: `use banana vision` is refused as a bad LENS rather than reported as a missing style sheet, which would have been a true sentence about the wrong thing. **Wired into the app as well as the CLI in the same edit**, because "correct code reachable from one of the two paths that produce the same picture" is this project's commonest defect and the menu toggle sitting beside it would have made the omission look like success. |
| 2026-12-18 | **THE SIMULATED FIGURE IS THE FIGURE.** Marc: *"remove the simulated rules, all of these figures are simulated, so the figure is what it is."* Two places disclaimed it. The CLI printed *"THIS FILE IS A CHECK, not the figure. The colours in it are not the ones the script asks for"*, and the context bar read *"simulating <lens> — not the figure"*. Both are gone. The reasoning they carried was that a checking artefact mistakable for the figure would put colours in a paper nobody chose — a real worry, and answered the wrong way round: every figure GAWP draws is a simulation of a molecule, and one seen through a reader's own cones is not a lesser figure. It is the figure, for that reader, which is the entire point of having the lens. **Both still NAME the lens**, because that is provenance of the same family as `not modelled` beside it in the bar, and because a lens left on is exactly the thing that goes unsaid until a figure has been tuned against it. The ruling was about the caveat, not about the record. |
| 2026-12-18 | **`select water` AND `select the water` WERE TWO SPELLINGS OF ONE MEANING, AND ONE OF THEM WAS SILENTLY BREAKING THE SCENE.** Marc's ruling `article: articled`, from the decision sheet of 2026-12-18. Both forms parsed and each was written back AS TYPED, so the same figure could be saved two ways and the corpus the model trains on carried both. **The rule that decides which is canonical is not new:** the row of 2026-11-26 settled it for `measure` — the article "is now part of the canonical form for the singular-noun kinds … and absent for the plural and acronym ones, matching §3's own examples" — and `water` and `backbone` were the only singular entities on the wrong side of it, every other one (`the protein`, `the ligand`, `the cofactor`, `the nucleic acid`) already carrying it. **THE PLURALS ARE DELIBERATELY UNTOUCHED, and that is a judgement I am flagging rather than burying:** `hide atoms` is §12.1's second canonical line as of yesterday, `PymolReader` emits it, and `show the atoms` is not a sentence anybody writes — so `atoms`, `residues`, `chains`, `metals`, `hydrogens`, `helices`, `sheets` and `loops` still write bare. The sheet's own example sentence was `select the water`; if Marc meant the plurals too, this row is where the scope is recorded and the change is the same one again. **AND IT FIXED A DEFECT NOBODY HAD REPORTED.** `CommandLayer` keys the scene on the object's CANONICAL TEXT, so before today `hide water` stored the key `water` and `show the water` removed the key `the water` — the water stayed hidden while the script said to show it, with nothing anywhere saying so. One spelling means one key. **The blast radius was 25 assertions and the corpus generator**, which refused to write a corpus at all until its entity pool agreed: a slot fills a TARGET, and a target that parses to something other than itself is a bad label. The generator catching it is the guard working. Scripts already on disk are untouched and still load — both spellings parse, and only what GAWP WRITES changed. |
| 2026-12-18 | **`the bases`, `the sugars`, `the glycans` and `the lipids` — four nouns a structural biologist has and the grammar did not.** Marc's ruling `nouns: all-four`. The vocabulary matrix found the gap and the failure was already LOUD and in the right place: each phrase parsed as a NAME, the way `call that the rim` makes one, and then refused at resolution with *nothing in this structure is called 'the bases'*. So this was a language decision, not a defect, and the condition it was chosen on was that **each resolves mechanically** — none needs a judgement call, so none is a §6 vague term and none needs a freeze. `the bases` and `the sugars` split a nucleotide BY ATOM NAME: the sugar is the primed atoms, the phosphate is `P` with its oxygens, the base is what is left — a partition, which is what `FourNounsTests` asserts rather than asserting a count, because a partition is falsifiable and a count is not. `the glycans` reads the PDB's own marking: `_chem_comp.type` says `D-saccharide, beta linking` for NAG in the entry itself, and branched entities and saccharide polymers count too, so a glycan reaches the noun however the depositor modelled it. **`the lipids` is the one with no marking in the file at all** — the PDB classes CLR and PLM as `non-polymer`, exactly like a drug — so it is a NAMED LIST plus the component's own `_chem_comp.name`, and its limit is stated where the list is: a lipid that is neither listed nor named as one is not matched, and `the lipids` does not promise to be every lipid in the entry. Detergents are deliberately out; a figure captioned "lipids" with LDAO in it would be wrong in the way that matters. **AND THE AMBIGUOUS WORD IS ANSWERED RATHER THAN GUESSED AT:** `the sugars` means the ribose to a crystallographer and the glycan to a glycobiologist, so on a structure with no nucleic acid it refuses by name and says which word this grammar gives the carbohydrate — *the sugars in it are NAG, which this grammar calls `the glycans`*. An empty selection there would have been a true statement about the ribose and the wrong answer to the question. Measured: 228 base and 192 sugar atoms of 1BNA's 566, 28 glycan atoms of 1N8Z, 101 lipid atoms of 2RH1 (CLR and PLM, not CAU and not 12P). |
| 2026-12-18 | **`colour the pocket of 1ubq in red` was a syntax error for a month, and the reason was §6 rather than §5.** Marc's ruling `derived: compute-then-filter`. Ten entities accepted `in chain X` and `of <structure>`; the two DERIVED ones took neither, and the row of 2026-11-18 says why — a frozen pocket under a filter had no defined meaning. The ruling settles it the way that needs no new freeze semantics: **the scope narrows the computed result**. `resolve(_ np:)` already works in that order, `baseSet` then the filters, so the detector runs exactly as it did and the filter intersects what came back. The other reading — restrict the input the detector runs on — is arguably the truer answer and was rejected as the much larger change, since each detector would need a restricted mode. **ONE LINE OF PARSER, AND ONE DEFECT IT WOULD HAVE INTRODUCED.** `frozenPocket` read `baseSet(.pocket)` — the whole lining, every time — which was exactly right while the pocket could take no filter, and would have written residues into the script that the statement never selected the moment it could: a figure drawn on one chain and a frozen binding naming both, so replay would change the picture. It asks `resolve` now, which is what the statement actually selected. Measured on 1ATP: the pocket is 196 atoms in chain E against the whole lining, and the two freeze differently. **Two R1 declarations and one corpus exclusion went with it** — `SpecExampleTests` carried both sentences as known-unparsable and `Ambiguity.scopableEntities` filtered the two entities out, with a comment recording it as an open item for the author. It was the author's, and he has answered it. |
| 2026-12-18 | **`show CAU of 2rh1 as sticks` needed an AST change, and I filed it as a repair first and was wrong.** Marc's ruling `scope: literal-filters`. Every noun-phrase spelling of the scope worked; a bare three-letter component code did not, and the refusal FOLLOWED THE SPEC: §5 reads `noun-phrase := [count] entity list? filter*`, so filters attach to noun phrases and a named selection is not one. §5's `object` production is amended today — `object-phrase := noun-phrase \| name filter*` — and `ObjectPhrase.literal` carries a filter list. **The filters ride on the NAME rather than the name being promoted to an entity**, because the alternative lets the parser decide from a word's SHAPE what kind of thing it is: a three-letter code would become a component noun, and a selection a user had named `CAU` would stop being findable. Defaulted in the enum case, so the existing constructions are unchanged — but every PATTERN MATCH had to be told, which is the point of an associated value rather than a side table: a consumer that ignores the filters cannot compile, and six of them were made to say so. **`parseFilters` is reused rather than reimplemented**, and that is what keeps `colour my pocket in red` safe: `filterHead` declines `in` when a colour follows and `from` when a direction does, and a narrower copy on this path would have lost both discriminations — which is exactly the half-built state the `from the front` / `from top` row of 2026-11-20 is about. |
| 2026-12-18 | **A PRECEDENCE RULE THAT HAD NEVER ONCE FIRED, and when it finally did it threw the sentence away.** `modifierHead`'s `without` case read `filterHead() == nil` — the FILTER claims `without` first, the decoration takes it only when no filter wants it — and the comment above it argues the case carefully. It was a rule about a collision that did not exist: no decoration name was also an entity name, so the guard decided nothing. `the bases` gave it one, and `show the nucleic acid as cartoon without bases` — **a sentence in GAWP's own menu** — came back *Expected end of statement, found "without"*. **PRECEDENCE BETWEEN TWO READINGS IS ONLY MEANINGFUL WHERE BOTH ARE AVAILABLE.** `modifierHead` is consulted in MODIFIER position, after the noun phrase's own `parseFilters` has run and been stopped by `as cartoon`. A filter cannot attach there at all, so "the filter wins" did not hand the sentence to the filter; it refused the sentence. The decoration takes the word where a filter cannot have it, and both readings stay reachable in their own positions: `show the protein without hydrogens as cartoon` is a FILTER on the noun phrase and `show the protein as cartoon without hydrogens` is a DECORATION on the style, each rendering back as itself. **AND THE COLLISION WAS NOT ONE WORD BUT THREE.** Enumerating `decorations ∩ (entityPhrases ∪ entitySynonyms)` gives `bases`, `hydrogens` and `sidechains` — so `show the protein as cartoon without hydrogens` and `… without sidechains`, both spellable from `STYLE.md` §3's own list, had been syntax errors since the `without` modifier was added, and nothing said so because no test said those sentences out loud. A word that is not a decoration is still declined, which is what keeps `select sidechains without bananas` an error. |
| 2026-12-18 | **RSCC AND RMSD, THE OTHER HALF OF `build-four` — and both needed WIRING rather than arithmetic.** Depth and flexibility need only coordinates. These two need a second INPUT, and `ColourScheme.indices(for:in:range:)` is handed a `Structure` and nothing else — no map, no alignment. So each is computed ONCE where its input lands and rides on the structure, exactly as `motifs` and `domains` do, and the refusals name the missing input instead of calling the property unknown: *real-space correlation needs the OBSERVED MAP … `show the map` fetches one*, and *per-residue RMSD is a deviation BETWEEN two structures, and this figure has one*. **The calculated half of RSCC did not exist anywhere.** `DensitySupport.perResidue` takes `calculated:` as a parameter and its own header says why — scattering factors and an FFT belong with the MTZ path — so the function had been correct and uncallable since task 4.6. `CalculatedDensity` is a real-space sum of Gaussians, one per atom, weighted by ELECTRON COUNT and widened by the atom's B-factor, and the header states plainly that it is not a structure-factor calculation and why that is enough: RSCC is a Pearson correlation, so it needs the right SHAPE over an envelope and not the right absolute density. **AND IT UNCOVERED A FEATURE THAT HAD NEVER RUN.** `select residues not well supported by density` is `SYMMETRY_MAPS.md` §2.4's worked example and task 4.6's acceptance criterion, with a resolver, a refusal, frozen criteria, a three-state answer and a test — and `SelectionEngine.densitySupport`, the property that carries the data, was assigned in `DensitySupportWiringTests` and in NO line of `Sources/`. The sentence refused in both binaries, every time, with a message about loading a map that loading a map did not change. It reads the structure's own RSCC now, so the selection and the colouring are two views of one correlation. **RMSD reads the FROZEN alignment and never makes its own** (§9: cross-structure equivalence only ever goes through a frozen alignment), measures on the atoms that alignment itself used, and is DROPPED by `unalign` in both binaries — a deviation measured against a superposition that no longer exists is a stale number that still looks measured. **The `measure` precedent is what made the freeze defect findable, and the freeze defect was mine, in the edit that fixed it:** `frozenPocket` asked `statement.object?.nounPhrase`, which is nil for `the active site` and `the binding site` — they reach the engine as LITERALS — so those spellings silently froze the unscoped lining while `the pocket` froze the scoped one. Two parse shapes, one of them handled: this project's commonest defect, reintroduced by the change written to prevent it, and caught by that change's own control on 1ATP. It asks `resolve(_ object:)` now, which handles both. |
| 2026-12-18 | **Six properties parsed and drew nothing; four are being built and two are withdrawn.** Marc's ruling `props: build-four-drop-two`. `Vocab.properties` listed nineteen and `ColourScheme` implemented sixteen, so `colour the protein by depth` parsed, wrote itself into the figure's script, and answered *NOT DRAWN in v1 — is not a colouring GAWP knows* while naming sixteen alternatives. Loud, which is why this was a promise rather than a defect. **`depth` and `flexibility` are built, and each says what it is NOT.** Depth is the distance to the nearest solvent-EXPOSED ATOM, not Chakravarty & Varadarajan's distance to the nearest bulk WATER — the same ranking, about a water radius apart — and flexibility is PREDICTED from contact number, not measured from motion. Both legends carry the method for that reason: `depth to surface` and `flexibility (predicted)`. **Flexibility nearly shipped under the wrong key:** `Ramps.default(for: "flexibility")` returned the RMSF ramp, titled `RMSF` and measured in ångströms, and the day it started drawing it would have claimed an ensemble measurement over a single structure. It has its own ramp, and a test asserts it is not RMSF's. **`ipTM` and `pTM` left the property list, the corpus template and the ambiguity table.** They are one number for a whole prediction, so there is nothing per-atom to ramp; drawing them would mean a flat fill with the score in the key, which is a figure that looks like a colouring and is not one. They stay real and stay reported, and `the top 5 predictions by ipTM` — §12.3's own example — is a RANKING, which still parses. **AND LOOKING AT THE FIGURE FOUND WHAT THREE GREEN CHECKS COULD NOT:** the colouring was right, the legend entries were right, the test passed, and the caption read *range 0–5.70519 Å*. `%g` defaults to six significant figures, which was invisible while every domain was a declared round number. Five decimals of a quantity measured to about one is false precision, and a caption is a claim like any other. |
| 2026-12-17 | **`hide everything` WAS THROWN AWAY BY THE PyMOL READER, and the comment explaining why said something false.** The line read *"GAWP opens on an empty scene, so a blanket hide is a no-op"* and skipped the statement entirely. `load` applies a DEFAULT PRESENTATION — the protein, the small molecules as sticks, and the water — so a script whose second line clears the scene was translated into one that keeps every water the author asked to remove. The translation parsed, read plausibly and drew a different figure: R2's wrong answer, arriving in silence. The reader did not even record it in `skipped`, so nothing anywhere said a statement had been lost. **This was FOUND ALREADY, and left.** The row of 2026-11-24 says the premise is false, says emitting `hide atoms` produces the clean figure and that it was verified by rendering, and leaves it because it adds an eighth statement to §12.1's canonical seven, which `PymolTests` pins. The machinery it needs was built in that same row: `SceneRenderer` walks the script IN ORDER with visibility last-one-wins per atom, so `hide atoms` followed by `show the protein as cartoon` shows the protein — before that it showed nothing, which is why this could not have been done earlier. **THREE COPIES OF ONE EXAMPLE HAD DRIFTED APART.** §12.1's PyMOL original hides everything; §12.1's "equivalent" GAWP did not; and `fixtures/figure3.gawp`, the runnable demo of that very section, has carried `hide water` since it was written. The figure was ALREADY agreed to need a hide — the spec's prose and the reader were the two copies that never caught up, which is this project's commonest defect wearing its usual clothes. Confirmed by rendering 1UBQ both ways rather than by trusting the earlier note: a scatter of grey water spheres across the whole figure in one, absent in the other. §12.1 gains `hide atoms` as its second line so that it is equivalent to the script it claims to be equivalent to. **And a second guard was pinning the defect, in its own words:** `PymolIdiomCoverageTests` asserted *"a blanket hide emits nothing and is not reported as unsupported"*, repeating the false premise a second time — written twice, believed twice. It asserts both spellings emit `hide atoms` now, and restoring the drop fails the count, the canonical list and the idiom test. |
| 2026-12-17 | **`turn the view 22.9 degrees about banana` PARSED, canonicalised to itself, and then did nothing — the axis was never checked at all.** Found while building the two-finger twist, by asking what the clause does with a word it has never heard instead of with the words it expects. `ParserClauses`' named-axis branch was `let axis = try advance().raw`: ANY token became an axis. `Camera.axis` then returns nil for anything but `x`, `y`, `z`, and `ViewStatements`' `.turn` arm hits its `continue` — so the line sat in the script, spelled back by `canon` exactly as typed, with the figure never moving. **A silently dropped statement is the worst of the three outcomes.** A parse error tells the writer the word is wrong; a wrong rotation at least shows itself on screen; this showed nothing and reported that GAWP understood the sentence. §1 asks that no state change happen without a statement, and the converse — that a statement accepted as canonical means something — is what makes a script readable back. The clause now refuses anything but the three named axes and the general `about the axis a b c` form, which still takes negatives and three decimals; `spin` shares the clause and so shares the check. Seven spellings are asserted refused (`banana`, `-y`, `-x`, `7`, `q`, `axis`, `the`) and deleting the guard fails eight ways. **The automaton did not change by one transition**, which is the proof it narrowed only what was never enumerated: nothing GAWP generates or completes ever used a fourth axis word. **AND THE CANONICAL FORM IS NOW CANONICAL:** `about Z` came back as `about Z`, so one rotation had two spellings in the record, and it lower-cases. That broke 19,000 multi-turn corpus items at once — `Generator.axes` read `["X", "Y", "Z"]` and every sentence it made survived the `canonical == target` guard ONLY because the parser echoed the token back as written. It was a fourth list of one thing in the file whose own comment complains that a third list "drifted the same way as the second"; it is lower case now, since `Camera.axisPhrase` and every sentence GAWP writes for itself always were. The parser still accepts `about X` from a person. 27 verbs, unchanged: an axis is an operand, not a verb. |
| 2026-12-17 | **`Camera.roll` and the two-finger twist, which needed no new state and no new grammar — the row predicted both.** `NavigationBindings`' `Roll` row had carried the reason *"`Camera.roll` does not exist; the sentence comes free from `writeDragSentence` once it does"* since concept D was drawn, and both halves held. The method is three lines composing a rotation about local Z into `orientation`, exactly as `orbit` composes yaw and pitch — **and deliberately NOT a stored angle**, for the reason that deleted `Slab.offset` the same day: `viewMatrix`, the uniforms, `==`, every framing call and `rotation(from:to:)` already read `orientation`, and a twin beside it would have to be learned by each of them or quietly ignored. The sentence then costs nothing, because `writeDragSentence` already says the net rotation as an axis and an angle: a twist writes a sentence like `turn the view 25 degrees about z` through the path a drag uses, with no verb, no parser change and no corpus template. **What it DID need was its own settle.** The first version called `scheduleDragSentence` and stopped; `writeDragSentence` deliberately does not settle the render tier, because a mouse drag's write lands while the button is still down and `.onEnded` settles it there — and AppKit gives `rotate(with:)` no end event on this side. Every twist would have left the renderer at interactive quality until another gesture rescued it. `AppSurfaceTests`' tier guard, which counts the gestures that drop against the things that restore, is what caught it; `rollBy` now has `zoomBy`'s shape — a pause item of its own that writes and then settles. Trackpad only, and that is the hardware: a twist takes two fingers and a Magic Mouse has one surface, so a mouse row would promise what no mouse can do. |
| 2026-12-17 | **`clip the view to 12 angstroms` — the twenty-seventh verb, and the clipping Marc asked for by name.** His first item of the day listed four things: *"translation, zoom, clipping, and better navigation overall"*. Translation and zoom already had sentences (`pan the view to 12.5 3 -4.3` and `zoom the view to 19.8 angstroms`, both 2026-11-26) and clipping had no STATE, let alone a sentence — so a figure's depth could not travel in its script, the same gap the 2026-11-26 row closed for centring and scale. **It needed new state rather than a gesture bound to the planes that were already there.** `Camera.nearPlane` and `farPlane` exist and are DERIVED: `zoom(factor:)` recovers the molecule's radius as `r = (distance - nearPlane) / 2` and rewrites both, because a molecule does not change size when the camera moves — so a user-moved plane is wiped by the next scroll notch. `Camera.Slab` is separate state layered over them, read through `effectiveNear`/`effectiveFar` by `unjitteredProjection`, `CameraUniforms.depthParams`, `SurfaceRaymarch` and `Camera`'s hand-written `==` — which had to be told, or a slab change compares equal to no slab and the engine skips the redraw. **The shape is `zoom`'s exactly**, down to sharing `consumeViewDistance`: a verb, `the view`, `to`, and one length in ångströms, so the two cannot canonicalise differently. The unit is written for `zoom`'s reason with more force — a bare number after `to` would read as a factor, and a slab is a thickness, not a multiple of one. **NO POSITION, and an `offset` was written and then removed.** The slab is centred on the camera's target and `pan the view to 12.5 3 -4.3` already moves the target in three dimensions, so an offset would be a second way to say one thing and — since no sentence would have set it — a dead one. `NavigationBindings`' "Move the slab" rows say so: what is missing is a gesture for a depth pan, not state. **`look at` CLEARS IT**, which is Marc's ruling of the same day (`slabOnLookAt: "clear"`): re-framing means *show me this thing*, and a slab kept from the last subject hides the new one behind a plane nobody can see. Every `mutating func frame` clears it, asserted of all three by name — the first version cleared it beside the plane assignment in ONE of two fit branches, so a default framing kept the slab, and the test that asks of every path by name is what caught it. **AND A SCREENSHOT FOUND WHAT NINE GREEN TESTS COULD NOT.** 1UBQ as spheres clipped to 8 Å cuts open correctly and the revealed interiors came out as near-black crescents: a cut face sits inside a molecule where every light is occluded. Flipping the tracer's interior normal — which its own cylinder branch has always done and its sphere branch never has — is physically consistent and made the figure darker still. What viewers do instead is not shade a cut face with the scene's lighting at all; PyMOL paints an interior colour. The impostor path takes the camera-facing approximation; the tracer is left alone and the difference is recorded, because what a cut face looks like is a decision about GAWP's figures. 27 verbs now; the count lives here rather than in §4's prose, as it has for the last six. |
| 2026-12-12 | `fetch the electron density` answered "the map NOT FOUND" in the CLI and nothing at all in the app. `fetch` is a spelling of `load`, which is right for `fetch 1atp` and wrong for a map: a map is not a file on disk, it is a thing GAWP goes and gets, and `show the map` is the sentence that gets it. Marc's ask was *"All show synonyms should work ('display', 'fetch', 'add', 'draw')"*. **Fixed in `Canon.parse`, not in either consumer.** I fixed it twice first — in the CLI's loader, then in the app's `submit` — and both times the other half still had the bug, because opening a `.gawp` goes through neither. Three consumers, two fixes, one still broken: the defect this repository keeps finding in itself. A statement that should not exist is deleted where statements are made. `add` and `contour` joined the synonym table on the same pass; the 26 verbs are unchanged, since a synonym is a spelling of a verb and not a verb (`display` is not one of the 26 either). |
| 2026-12-13 | **THREE SPELLINGS A CRYSTALLOGRAPHER TYPES, ALL OF WHICH PARSED AND SELECTED NOTHING.** Found by RUNNING them against 1ATP rather than canonicalising them, which is the only reason they were found: each one parsed, each canonicalised to itself, and each then matched no atoms — so every grammar test here passed on all three, because they all ask whether a sentence parses. **(1) `129PHE`.** Coot writes the number first and so does half the PDB's validation output, so a reader types what is in front of them; `PHE129` has been rewritten to `residue 129 named PHE` since 2026-11-xx and the reverse order fell through as one opaque word. Same safety reasoning as the original, unchanged: **the code is kept**, so `54LEU` against 1ATP answers *"`residue 54 named LEU` selects no atoms"* rather than handing over whichever residue is at 54. **(2) `residues named PHENYLALANINE`.** `Vocab.residueNameWords` has held `phenylalanine → PHE` all along — `select the phenylalanines` read it and the `named` clause did not, so the same residue was reachable by one spelling and not the other. Mapped where the operand becomes a claim about the file, so the canonical form says `named PHE`, the string a reader can check against the coordinates. **(3) A BARE NUMBER IS A RESIDUE NUMBER.** `select 129` answered *"nothing in this structure is called 129"* — the shortest thing anybody types was the one shape that did nothing. The convention was already this app's own: ⌥⌘F's find box *"searches by number (`170`), name (`E170`) or motif (`DFG`)"*, so one number had two answers depending on which box it was typed into. **And the first version of that rule was wrong in the way this grammar is built to refuse.** It turned `show 010 as sticks with green carbons` into `show residue 010 as sticks` — `010` is a real PDB chemical component and is in these fixtures. The corpus generator caught it by refusing to write a label that no longer says what the sentence says; nothing else would have noticed a selection quietly changing its subject from a ligand to whichever residue shares its number. **A residue number has no leading zero and a component code may**, which is a discriminator in the token's own shape — read off `raw`, not `value`, because `value` is 10 for both `10` and `010` and the leading zero is exactly the information that tells them apart. **The residual ambiguity is stated rather than hidden:** a purely numeric component code with no leading zero — `222` — would still read as a residue. None of the 30 fixtures has one, every numeric-leading code they do carry has a letter in it (`1MA`, `2MG`, `5MC`, `7MG`, `H2U`, `M2G`), and the rule is narrow besides: the number must follow the verb directly, carry no unit, and not be followed by another number or a unit, so `spin for 10 seconds` and `show the map at 1.5 sigma` are untouched. |
| 2026-12-18 | **THE RULING'S THIRD PART SHIPPED AS A FIELD NOBODY READ.** `default-not-refusal` has three parts — a default, a canonical form that records it, and the user being TOLD — and for a day the third was `Statement.supplied`, **read by nothing but `SuppliedDefaultsTests`.** Six defaults were being supplied on every path and no user could see one: not from `gawp-cli canon`, not from a script run, not in the app's echo, not from an approved plan. The tests were green the whole time because they asked the AST what it had recorded rather than asking what a person would be shown — the `tests-that-measure-the-source` trap in its purest form, and found by asking WHO READS THE FIELD rather than whether the suite passes. All four consumers print it now, with the line number on the script path, because "the interface was not qualified" is useless without knowing which of nine selections it was about. `CommandLayer.Echo` gained `notes`, NOT DEFAULTED, so a consumer that forgets it cannot compile — the discipline the `literal-filters` ruling used the same morning when twelve construction sites were each made to say what they carry. **AND THE FIRST FIX FOR THE PLANNER ROUTE WAS ITSELF A NO-OP.** It re-parsed the step's `line`, which is `statement.render()` — already canonical, every default already applied — so the notes were always empty, and the test I wrote to cover it asserted exactly that and passed. `Step` holds the statement; it reads `statement.supplied` now. A fix whose test agrees with it is not a fix, and inverting the wiring is what proved the replacement: dropping `notes` on the Tier 1 path fails all four cases by name. |
| 2026-12-18 | **FIVE LANGUAGE RULINGS — Marc, by wizard, `language-rulings-2026-12-18`.** Answered at 02:54 on the sheet at `5zKtK9LsRqNEmxQqv26gPb`, and he took the recommended option on all five. **(1) `bound to X` IS `touching X`, always.** Not the coordination shell, and not a reading that varies with the target: the fourth option would have made one sentence canonicalise two ways depending on what the file turned out to contain, which §1 cannot have. A user who wants the 2.8 Å shell has `coordinating`, which already says so. **(2) THE BARE INTERFACE FILTER IS THE BIOLOGICAL ONE**, so `select residues at the interface` canonicalises to the biological spelling, with a note that the assembly was assumed — canonicalising as `select residues at a biological interface` and agreeing with the derived entity of the same name, which has meant the biological one since 4c.1 landed on 2026-12-05. The crystallographer who wants the lattice says `select residues at a crystal contact`, and the union is `select residues touching a symmetry mate`. **(3) `zoom in` GETS A STEP SIZE, and the 2026-11-27 row's open question is closed by it.** That row refused four sentences because a step nobody chose is not reproducible; the answer is the same shape as the rotation default — a definite factor written into the canonical form, so the figure replays exactly and the script shows the number. `a bit` is a smaller definite factor, not a vague one. **I did not infer this from the earlier ruling even though the logic was identical, because widening a ruling is his to do; this row is what asking instead looks like.** **(4) `turn the protein blue` COLOURS IT**, canonicalising to `colour the protein in blue`, so the rotation sense is untouched in what gets written. A colour is a closed list, which is what makes the positional rule safe here and did not make it safe for `around` — that word's two other meanings are both operands, and the suite now asserts all three readings. **(5) `make it publication quality` MAPS TO A PRESET and says which**, so a vague request is answered by an exact line a reader can check, rather than by a tool having taste. |
| 2026-12-18 | **A DEFAULT WITH A NOTE, NEVER A REFUSAL — Marc's ruling, `default-not-refusal`.** Asked whether `rotate 180 degrees` should be refused for naming no axis, he said no: *"Surely 'rotate 180 degrees' should work and not be refused? Unless an object is specified shouldn't it default to everything? Same for all other examples, a default is better than a refusal, with a note telling the user that a specific object was not named?"* This overturns the course I had proposed, which was to refuse by name on the precedent of `about banana` (2026-12-17) and of `zoom in`. **The precedent does not carry, and the reason it does not is worth stating:** `about banana` names an axis that does not exist and `zoom in` asks for a step size nobody chose, while `rotate 180 degrees` names a rotation that is complete except for a convention every viewer in the field already shares. Refusing it taught the user nothing they could not have been told while being obeyed. **WHAT MAKES THE DEFAULT SAFE IS THAT THE CANONICAL FORM RECORDS IT.** `rotate 180 degrees` canonicalises to `turn the view 180 degrees about y`, not to itself, so §1's claim that the script IS the state survives intact: the figure replays exactly, and a reader of the script sees which axis turned. A default that left the canonical form incomplete would be the silently dropped statement of 2026-12-17 wearing a friendlier face. The note is the third part and not decoration — the user is told the axis was not named, so a wrong assumption is correctable rather than invisible. Applied to all of it: a bare `zoom` and `orient` become `look at atoms`, which is what `look at everything` already canonicalises to; `save the session` and `export the structure as pdb` take a filename derived from the figure's own output path and say so. **Note for the open question this bears on**: the 2026-11-27 row leaves `zoom in`'s step size as *"a question for Marc"*, and this ruling's logic would answer it the same way — a default step, recorded absolutely in the canonical form, with a note. It is not applied there yet, because that row refuses four sentences on a reproducibility argument this ruling does not touch, and widening a ruling is Marc's to do rather than mine to infer. **The ruling also held the number, which the refusal would have cost.** All six sentences work now and the silent band is 0; coverage stayed at 84.2% because `rotate 180 degrees` is understood rather than refused, where my course would have moved it out and read 83.9%. |
| 2026-12-19 | **`zoom in` RESOLVES IN A FILE — the fifth ruling, and the one that needed a new sentence.** The 2026-11-27 row refused four sentences because a step nobody chose is not reproducible, and the `default-not-refusal` row of 2026-12-18 noted that its logic would answer the question the same way but declined to widen a ruling without asking. Marc widened it. **THE PRINCIPLE THIS RELAXES, AND THE CLAUSE OF IT THAT IS FALSE.** `Errors.relativeCameraMove` says camera statements are absolute *"because a figure's script has to reproduce the figure, and a relative step only means something if you know where the camera already was"*. The first clause is the purpose and is kept; the second is false of a SCRIPT, where everything above the line runs first from `load` onward. So `zoom in` canonicalises to `zoom the view by 0.8` — a `byFactor` modifier, a definite number a reader can check, replaying exactly. **`pan left` DID NOT COME WITH IT**, and that is the distinction: a zoom has a defensible default and a direction does not, because "left" needs a number of ångströms nobody has chosen. `zoom out chain A` stays refused too — you cannot zoom out onto a thing. **THE COMMAND BAR KEEPS WRITING THE ABSOLUTE**, because where a live camera exists `zoom the view to 32 angstroms` is strictly the more specified statement and `BUILD.md` §6 breaks ties that way; a file has no camera at parse time and gets the factor. **`a bit` IS A TENTH, AND I BUILT IT WRONG FIRST.** His ruling says in as many words that *"`a bit` is a smaller definite factor, not a vague one"*; I made it the same fifth and wrote a comment arguing that a second step size was a decision nobody had made — while the row recording that he had made it was already in this file. Reading the row is what caught it. 1/0.9 is not a two-decimal number, so factors render to four: rounding it to 1.11 would reintroduce, at a tenth of the size, the drift that choosing ×1.25 over ×1.2 was about. **AND THE STEP CONSTANT WAS IN THE WRONG MODULE.** It was `CommandLayer.zoomStep` while only the command bar resolved these words; `GAWPGrammar` cannot import `GAWPStyle`, so the choice was one constant in the grammar or the same 0.8 written twice — the `gawp-two-script-sources` defect. It is `ZoomSteps.zoomStep` now and `CommandLayer` forwards to it. The direction WORDS moved too, for a reason found by looking rather than by a test: they were a local `Set` in the parser, so `gawp-cli allowed zoom` offered none of `out`, `closer` or `further` — a word the candidate universe has never heard of cannot be proposed, which is the PLIP-kinds defect in a second place on the same day. |
| 2026-12-19 | **`show <KIND>` IS A MEASUREMENT FOR EVERY KIND, AND THE REFUSAL IT REPLACED IS RETIRED.** `rewriteShowAMeasurement` held SEVEN HAND-WRITTEN SPELLINGS covering three kinds, so the eight PLIP kinds added to `Vocab.measureKinds` hours earlier did not reach it: `show hydrogen bonds` was refused by name with a careful message while `show salt bridges` parsed as a show of a thing CALLED "salt bridges" and failed at execution with *nothing in this structure is called 'salt bridges'*. **Two lists that had to agree and did not, for the second time in one day** — the first was the same vocabulary against the decoder's candidate universe. It reads `Vocab.measureKinds` filtered by `Canon.twoSidedMeasure` now, which is the function that already answers this question for the `measure` default, so a kind added to the vocabulary reaches both at once; the abbreviations people type (`hbonds`, `h-bonds`, `h bonds`) stay written out, because no vocabulary table holds them. **AND THE BARE FORM TAKES THE DEFAULT RATHER THAN REFUSING.** `GrammarError.measurementNeedsTwo` said *"names a measurement without the two things it is between, and GAWP will not choose them"* — Marc's `default-not-refusal` ruling chose them, so `show hydrogen bonds` is `measure hydrogen bonds in atoms` with a note, and refusing the `show` spelling while obeying the `measure` one was two answers to one question. That was the error's only throw site, so the case is gone from the enum, its message and the viability switch. **I first wrote in its place that it was "still thrown, by the `between` clause", which was false and written without checking**; grepping for the throw found none, which is the `guard-that-cannot-fail` method. `show hydrogen bonds` also came out of `knownUnparsable`, where it sat because it once parsed WRONGLY — `bonds` was a style synonym for `sticks`, so the sentence became `show hydrogens as sticks`, about hydrogen ATOMS — and the restored test for it asserts the default while keeping that guard: the sentence must not come back as a style. |

### 2026-12-13 — `around the x axis`, and a refusal that was not a gap

`language-coverage.sh` reported 269 of 321 phrasings understood (83.3%)
and 52 refused; 270 and 51 (83.6%) after the rotation below. **A refusal there is information, not a defect list** — the
script's own summary says they reach the model, which is where an
ambiguous sentence belongs.

One of them was a real gap. `rotate the view by 90 degrees around the x
axis` was answered *Expected end of statement, found "around"*. The
capability had been there all along: `turn the view 90 degrees about y`
works, and so do `rotate` for `turn` and a `by` before the angle. Two
spellings were not — `around` for `about`, and `the y axis` for a bare
`y`. PyMOL spells the same operation turn x, 90 — unbackticked, because
it is PyMOL's syntax and not GAWP's, and `SpecExampleTests` reads every
backticked example in these files as a sentence this grammar must parse.
It is a daily operation.

The rewrite is scoped to a turn, because `around` does another job
elsewhere: `with 2 Å carve around the ligand` is a distance from a
selection, and a global rewrite would break the med-chem idiom. A test
holds that line.

**And one of them was not a gap.** A rewrite making `add outlines` and
`turn on shadows` parse was written, built and run — and `AddHydrogensTests`
failed it, because that decision is already recorded: `add` maps to
`compute` for hydrogens alone, and *"add a surface", "add shadows", "add
outlines" stay refused, where the model can ask*. The rewrite was taken
back out. A coverage number read as a to-do list would have undone a
decision made deliberately, with its reasoning written down beside it.

## 2026-12-14 — the error named the word and never the line

Opening a four-line script with one bad statement, the app said:

> shots-current.gawp is not a valid GAWP script.

That is the whole message. `openScript` wrote `try? Script.parse(text)`,
so the error — which names the word exactly — was thrown away, and the
reader got the verdict without the reason or the location. The CLI was
only a little better: `error: Expected end of statement, found "K".` with
no line either, on a script of any length.

Found from outside, by writing a script by hand and watching the app
refuse it. The statement was `show residue K 403 as spheres`, which the
grammar does not take: `K` there is the residue's three-letter code and
no code goes before the number. `show residue 403 of chain A as spheres`
works, and `show the potassium as spheres` is what a reader would write.
The point of the row is that NONE of that was discoverable from what the
app said.

`GrammarError.onLine(number:text:)` wraps a line's error with the line
number and the line itself. `Script.parse` wraps; `Canon.parse` does NOT,
because it is given one statement and "Line 1" is noise — and because
`Continuations` reads these errors to decide whether a half-typed phrase
is still a viable prefix, so a wrapper there would have made every prefix
look dead. Both are pinned by tests, the second as a control.

Now:

> Line 3, "show residue K 403 as spheres": Expected end of statement,
> found "K".

in the CLI and on the app's badge, from the same error.

### And a source-text test fired on the line wrapping

Making the app's message say more meant splitting a string literal, and
`AppSurfaceTests.failuresAreCards` greps `GAWPApp.swift` for the sentence
"is not a valid GAWP script". It failed — on how the source is WRAPPED,
not on what the app says, which was strictly better than before. Kept as
one literal rather than fought, and noted here because that family of
test has now cost four separate edits.

## 2026-12-15 — crossing the UI with the vocabulary

`VocabularyMatrixTests` crosses the vocabulary with itself. Nothing
crossed the UI with it, which is what BUILD.md §4 item 1 asked for:
*"a table of button → sentence → does it parse → does it resolve, with the
dead ones fixed."*

`ControlGrammarAuditTests` is that, and **the test is the deliverable, not
the table it produces.** A typed table is a snapshot of the day it was
written. The rows are read out of the app's own source instead: every
string literal at the top level of a `submit(...)` call is a sentence a
control writes, so a button added next month with a dead sentence fails on
the build it lands in.

The answer today is that **nothing is dead** — fourteen sentences, all
parse, all resolve or are declared non-selections.

**THE FIRST VERSION OF THIS AUDIT COULD NOT FAIL, AND A POSITIVE CONTROL
IS WHAT SHOWED IT.** Changing the Surface chip to write `show the flux
capacitor as surface` passed the whole audit. `couldNotResolveHere` was on
the list of acceptable outcomes, because `look at the selection` raises it
too — a pronoun and an invented name are the same error to a bare
structure. The fix is not to narrow the list but to resolve the way the
app does: the pronouns are BOUND first, so `the selection` resolves to 46
atoms for real and `the flux capacitor` does not resolve at all.

Three smaller things the reader of this test should know, each found by it
failing on its own reader rather than on the app:

  * `\(` inside a Swift string is an interpolation, not an escape. Eating
    it as one turned `colour \(phrase) by element` into the literal
    `colour phrase) by element`, and the audit's first three failures were
    its own extraction.
  * Not every literal inside `submit(...)` is a sentence. The call may
    wrap `replacingOccurrences(of: "the protein", …)`, whose argument is a
    fragment. Only literals at the call's own bracket depth are statements
    — which keeps both arms of `cond ? "…" : "…"` and drops the rest.
  * Filtering by leading verb looked principled and was wrong: `Verb`'s
    raw value is `lookAt`, so `look at the selection` would have been
    dropped silently. The guard that the audit found at least fourteen
    controls is what caught that.
