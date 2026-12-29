# GAWP Annotation & Motif Awareness — Specification v0.1

**GAWP** · Graphical Atomic Workbench for Proteins
Status: design draft · 2026-11-17 · Marc C. Deller
Companions: `GRAMMAR.md` · `INTERFACE.md` · `RENDERER.md` · `DATASOURCES.md` v0.1

---

## 0. Thesis

**Generic residue numbering is a first-class concept.**

GPCRdb solved it with Ballesteros–Weinstein. KLIFS solved it with its 85-residue
pocket numbering. Antibody people solved it three times over (Kabat, Chothia, IMGT).
Kinase people have Hanks & Hunter subdomains. **Every family independently invented
"a numbering scheme conserved across the family so equivalent positions can be
discussed" — and nobody generalised it.**

GAWP generalises it.

---

## 1. Numbering frames

A structure carries **several simultaneous numbering frames**, and the grammar
selects in any of them.

```
select 6.48                  # GPCRdb — toggle-switch Trp, in ANY GPCR
select the DFG motif         # KLIFS
select CDR-H3                # IMGT
select switch II             # P-loop NTPase G3 motif
select residue 238           # author numbering, always present
select UniProt 310           # canonical sequence position
```

All resolve to the same underlying atoms and **freeze** (`GRAMMAR.md` §6).

The point: **6.48 works across every GPCR ever loaded.** The user stops having to
remember that it is Trp286 in this particular construct. That is how the field
talks, and no viewer supports it.

A numbering frame is formally just a mapping `label → residue`, resolved through
SIFTS and frozen — the same machinery as everything else. Author numbering
(`GRAMMAR.md` §9.1) remains the always-present default frame.

---

## 2. Four annotation layers

These must be **visually distinguishable at all times**. A user needs to know
instantly whether "active site" came from the coordinates, a model, UniProt, or a
colleague's hunch.

| Layer | Source | Offline | Examples |
|-------|--------|---------|----------|
| **① Intrinsic** | the coordinates alone | always | DSSP secondary structure, SASA, contacts, H-bonds, clashes, Ramachandran, cavities |
| **② Derived** | local models, ANE/GPU | always | pocket detection, flexibility, conservation, disorder, pKa, 3Di embeddings |
| **③ Transferred** | external DB via the resolver | once cached | UniProt features, Pfam/InterPro domains, ELM motifs, GPCRdb/KLIFS numbering, PTMs, variants |
| **④ Asserted** | the user | always | "this is the catalytic triad", "this loop is disordered in our crystal" |

### Layer ④ matters more than it looks

A structural biologist's most valuable annotations are the ones they worked out
themselves, and no existing tool gives them anywhere to live except a lab-book
photo. Make them **versioned, frozen, exportable and shareable** and GAWP becomes
the place institutional knowledge accumulates.

---

## 3. A motif is a named resolver

"Motif" covers wildly different objects:

| Kind | Example |
|------|---------|
| sequence pattern | PROSITE `[LIVM]-x(2)-G-[ST]-G-K-[ST]` |
| non-contiguous residue set | catalytic triad Ser160 / Asp206 / His237 |
| geometric arrangement | the oxyanion hole — geometry, not sequence |
| domain range | Pfam domain 45–180 |
| generic-numbering position | 6.48, DFG, CDR-H3 |
| profile / HMM match | Pfam HMM hit |
| 3D template | zinc-site coordination geometry |

One unifying definition:

> **A motif is a named resolver returning a frozen residue or atom set, plus the
> evidence that produced it.**

The resolver *kind* varies — pattern, mapping, geometry, template, model — but the
**output shape never does**. The entire annotation system is therefore
**a registry of named resolvers**, and `GRAMMAR.md` §6 already built the freeze
machinery for it. `select the oxyanion hole` is just another vague term.

---

## 4. Automatic family detection

On load, without being asked:

```
sequence → UniProt (exact match, else local MMseqs2)
        → InterPro / Pfam domains
        → family classifier: kinase? GPCR? Ig domain? α/β-hydrolase?
        → load matching numbering schemes and motif sets
```

A small classifier over **Foldseek 3Di structural embeddings** makes the family call
on ANE, offline, in milliseconds.

So an unfamiliar PDB entry opens and the app **already knows it is a protein
kinase**, has labelled hinge, gatekeeper, DFG, αC-helix and activation loop, and
offers KLIFS numbering. This is the demo that makes people switch, and it is only
possible because family packs and numbering frames are declarative.

---

## 5. Annotation packs

Same distribution model as connectors (`DATASOURCES.md` §1.5): a declarative bundle
of numbering scheme definitions, motif resolvers, canonical landmarks and reference
alignments. GPCR pack, kinase pack, antibody pack, hydrolase pack.
Community-writable, shipped independently of the app.

**Hardcoding twenty families in Swift is how this project dies of maintenance.**

---

## 6. Family inventory

Ranked by relevance to this author's own work.

| Family | Convention / landmarks | Why |
|--------|----------------------|-----|
| **Antibodies / Ig** | Kabat · Chothia · IMGT · Martin · AHo numbering; CDR definitions (ANARCI) | every biologics programme; mutCALR |
| **P-loop NTPases / small GTPases** | **P-loop (G1), switch I (G2), switch II/DxxG (G3), NKxD (G4), SAK (G5)** | **KRAS-G12D** — switch I/II is the whole conversation |
| **Kinases beyond KLIFS** | Hanks & Hunter subdomains I–XI, HRD, DFG, gatekeeper, hinge, αC, activation loop, Gly-rich loop | KLIFS covers the pocket; the domain has more landmarks |
| **Helicases** | Walker A/B, RecA-like motifs I–VI | **WRN** |
| **α/β-hydrolases** | nucleophile elbow, catalytic triad positions, oxyanion hole | **PETases — Elora** |
| **DUBs / USPs** | catalytic triad, Cys/His boxes | USP work |
| **Cytokine receptors** | WSXWS motif, FnIII domains, D1/D2 | D.Phil, Oncostatin-M |
| **Proteases** | MEROPS clans, **Schechter–Berger S1/S1′/S2 pocket nomenclature** | pocket naming is how med chem talks |
| **P450s** | I-helix, FxxGxxxCxG heme motif, SRS 1–6 | metabolism |
| **Nuclear receptors** | NucleaRDB generic numbering, AF-2, helix 12 | |
| **Ion channels** | S1–S6, selectivity filter, pore helix, voltage sensor | K⁺ channel work |
| **Small interaction domains** | SH2 / SH3 / PDZ / WW / bromodomain peptide registers (0, −1, −2) | |
| **Transporters** | TCDB, MFS / ABC fold conventions | |
| **Structural motifs** | zinc fingers, EF-hands, coiled coils, knottin disulfide connectivity | |
| **Glycosylation** | N-X-S/T sequons, glycan trees (GlyTouCan) | |
| **Membrane placement** | OPM / PDBTM / MemProtMD membrane plane | *where is the bilayer* — essential for GPCRs and channels |

Membrane plane is the sleeper. For GPCR and channel work "which residues are
actually in the bilayer" is a constant question currently answered by squinting.

---

## 7. The model-honesty layer

A different kind of annotation: not *what is this*, but **what should you not
believe**. No viewer has it, and it addresses the single biggest unaddressed
failure mode in modern structural biology.

| Flag | Why it burns people |
|------|--------------------|
| **Unobserved residues** | missing loops, zero-occupancy atoms, poly-Ala stretches, sidechains built with no density — figures routinely show loops never observed |
| **Engineered mutations** | most GPCR structures carry 4–10 thermostabilising mutations; nothing tells you this is not wild type |
| **Fusion partners** | BRIL, T4 lysozyme, rubredoxin — regularly mistaken for part of the target |
| **Expression artifacts** | His-tags, cloning scars, non-native termini |
| **Crystallisation additives** | PEG, glycerol, buffer components modelled as "ligands" — is that a fragment or cryoprotectant? |
| **Crystal contacts vs biological interfaces** | PISA-style classification |
| **Per-residue density support** | RSCC / RSR / EDIA from validation — trust at residue resolution |
| **Alternate conformations** | altlocs shown honestly as coexisting (`GRAMMAR.md` §7.1) |

### Visual rule

Encode trust as **texture, not colour** — ghosted or hatched for unobserved,
outlined for engineered — so it never fights colour-by-property.

Pairs exactly with the predicted-model confidence story: pLDDT/PAE for computed
models, density support for experimental ones, **one consistent visual language for
"how much of this is real."**

This is a credibility feature, not a convenience one.

---

## 8. Grammar integration

Annotations become both **selectable** and **filterable** — no new syntax, just new
entities and filter terms in the existing catalogue.

```
select the DFG motif
show CDR-H3 as sticks
hide the fusion partner
show engineered mutations as spheres
select 6.48 and 7.43
colour residues by conservation
select residues in the activation loop not observed
show glycosylated residues
select residues in the membrane
hide crystallisation additives
```

New filter terms for `GRAMMAR.md` §5.1:

```
conserved · in a pocket · glycosylated · phosphorylated · not observed
engineered · in the membrane · a crystal contact · well supported by density
```

The last one reduces the whole model-honesty layer to a usable filter.

---

## 9. The annotation ribbon

Annotation turns a structure into a Christmas tree unless its primary surface is 2D.
A **genome-browser-style track ribbon** under the viewport, linked bidirectionally
to the 3D view.

```
┌────────────────────────────────────────────────┐
│  structure                                      │
├────────────────────────────────────────────────┤
│ sequence     MKTAYIAKQRQISFVKSHFSRQLEERLGLIEV… │
│ secondary    ━━━━╲╱╲╱━━━━━━━━▭▭▭▭▭━━━━╲╱╲╱━━━ │
│ domains      ▭▭▭▭ Pkinase 23–291 ▭▭▭▭▭▭▭▭▭▭▭▭ │
│ motifs          ▌G-loop    ▌HRD  ▌DFG          │
│ conservation ▁▃▅█▇▅▃▁▂▅█████▇▅▃▁▂▃▅▇█▇▅▃▁▂    │
│ observed     ━━━━━━━━┄┄┄┄┄━━━━━━━━━━━━━┄┄━━━━ │
│ variants        ▾        ▾▾   ▾                │
└────────────────────────────────────────────────┘
```

- hover a track → residues light up in 3D
- click a domain → it selects
- drag across conservation → a selection

Lives in the Canvas shell as a collapsible bottom strip. This is the best interface
for protein annotation and is essentially a genome browser applied to one sequence,
which nobody has built properly.

---

## 10. When sources disagree

They will. UniProt says Ser160, a PROSITE pattern hits Ser162, the user asserted
Ser160.

**Policy: never silently pick.**

- show all candidates
- rank by evidence layer: ① intrinsic > ④ asserted > ③ curated transferred > ③ pattern-matched
- surface the disagreement as a **visible signal**

"Three sources, two answers" is scientifically interesting information, not an error
to hide — and exactly what the command layer should volunteer rather than bury.

---

## 11. Shipping order

**v1 — needs no network at all**
- layer ① intrinsic: free, offline, no dependencies
- layer ④ asserted: cheap and immediately differentiating
- annotation ribbon with sequence, secondary structure, observed/unobserved tracks
- model-honesty flags straight out of the mmCIF: unobserved residues, altlocs,
  additives, expression tags

**v1.1**
- entity resolver + UniProt + InterPro → layer ③ turns on
- **kinase and GPCR packs** — between them an enormous fraction of industrial
  structural biology
- conservation via local MMseqs2 against a bundled UniRef subset — offline and
  private, which matters more than ConSurf's extra accuracy

**Beyond**
- community annotation packs
- remaining families from §6

**The most credibility-enhancing feature in the app is also the one that works in
air-gap mode.**

---

## 12. Decision log

| Date | Decision |
|------|----------|
| 2026-11-17 | Generic residue numbering is first-class; structures carry multiple simultaneous numbering frames |
| 2026-11-17 | Four annotation layers (intrinsic / derived / transferred / asserted), visually distinguishable |
| 2026-11-17 | User-asserted annotations are versioned, frozen, exportable, shareable |
| 2026-11-17 | A motif is a named resolver returning a frozen set plus evidence |
| 2026-11-17 | Automatic family detection on load via Foldseek 3Di embeddings on ANE |
| 2026-11-17 | Families ship as declarative annotation packs, not hardcoded Swift |
| 2026-11-17 | Model-honesty layer; trust encoded as texture, never colour |
| 2026-11-17 | Annotation primary surface is a 2D track ribbon, bidirectionally linked to 3D |
| 2026-11-17 | Conflicting sources are all shown and ranked, never silently resolved |
| 2026-11-17 | v1 annotation requires no network |
| 2026-11-20 | **Water is not crystallisation chemistry, and §7 was stippling it.** `HOH`, `DOD` and `WAT` were on `ModelHonesty.additives`, so every ordered water in every figure carried the `dotted` texture that means *"crystallisation chemistry, not a ligand of interest"*. Marc's correction: *"the waters are not crystallization additives, they are structural, so should not be stippled."* The distinction is the one this layer exists to make — glycerol and PEG got into the drop; an ordered water is **observed density**, modelled because it was seen, and often the subject of the figure, since a water bridging a ligand to a kinase hinge is the interaction being argued about. It also drowned what it annotated: 1BNA drew 80 stippled spheres over a 24-base duplex and read as a rendering fault rather than as an annotation, which is the one thing an honesty texture must never be. 2RH1 drops from 40-plus flags to the **9** that are actual bench chemistry. `SelectionEngine.additives` never contained water — it tests for it separately one line above — so two lists documented as "the same list" had already drifted, in the direction of the bug; they are compared now. |
| 2026-12-05 | §8's filter term `a crystal contact` computes (`SYMMETRY_MAPS.md` §1.5 and its decision log for the rule and its limits), and `a biological interface` with it, since they are one geometry sorted two ways. The §7 table's "PISA-style classification" is honoured in SHAPE and not in method: the classification comes from the deposited assembly rather than from buried area, and the answer says so. `at a crystal contact` is accepted as an input spelling beside the canonical one — §1.5 writes the term that way itself, and `residues at a crystal contact` did not parse. |
| 2026-12-06 | **§2's four selections all refused, and two of them refused on data the app already had.** `select the DFG motif`, `select 6.48`, `select CDR-H3` and `select switch II` are this document's own examples of why a structure carries several numbering frames. All four answered `nothing in this structure is called '…'`. KLIFS motifs and GPCRdb segments were being fetched, mapped to residue indices, written to `Structure.motifs`, used to colour the figure, used to orient the load, used to title the legend and read back by `StructureFacts` to answer *"what motifs does this kinase have"* in prose — and never passed to the selection engine. Fixed at `SelectionEngine.reference`, ahead of chain and component resolution, because `TM3` is a GPCRdb segment before it is a chain id. Sites as well as regions, so the one-residue gatekeeper is selectable. Matching is through `MotifNames.normalise`, which puts the query and the database's own spelling into one form (`αC helix` ≡ `aC`, `CDR-H3` ≡ `CDRH3`, `the DFG motif` ≡ `DFG`); `loop` survives normalisation because the glycine-rich loop is not called `glycine-rich`. |
| 2026-12-06 | **Two of Marc's seven families are computed, not fetched** (`source-strategy = bespoke`, `which-families` includes `gtpase` and `antibody`, *"find a way to cover CDRs"*). Antibody Fv had no reachable source at all: the 2026-12-05 coverage measurement found IGHG1 P01857 returns interfaces and a receptor binding site and never a CDR, because the CDRs are hypervariable and no HMM site annotation lands on them. Small GTPase G boxes are four consensus patterns the sequence carries in plain sight. Both are therefore the only motif sources that satisfy §11's *"works in air-gap mode"*, and the only ones `gawp-cli select` can answer. Applied on the **build path** — `MMCIFReader.build` and `PDBReader.read(_:)`, the two points every reader funnels through — rather than beside a fetch, because `gawp-cli` alone loads structures at eight call sites and three of them bypass `StructureFile.read`. A network source still wins: `MotifPrecedence` ranks KLIFS and GPCRdb above these. |
| 2026-12-06 | **CDR1 and CDR3 are placed; CDR2 is refused by name.** IMGT brackets CDR1 between Cys23 and Trp41 and CDR3 between Cys104 and the J-region Trp/Phe118, so both are length-adaptive without an alignment — verified exactly against the published IMGT assignments of two unrelated antibodies, both chains, CDR lengths 6 to 14, eight for eight. CDR2 has an anchored start and **no anchored end**: IMGT framework 3 begins at position 66 with no conserved residue to find. A window calibrated on trastuzumab's 10-residue CDR-H2 placed adalimumab's 8-residue CDR-H2 two residues long, and on a kappa light chain, whose CDR-L2 is the three residues `SAS`, returned ten — most of framework 3. So `select CDR-H2` throws `cannotBePlaced` carrying that reason, rather than drawing a loop in the wrong place in a figure somebody publishes. The refusal is checked **after** the assignment, so a future source that does place CDR2 answers instead of being overridden by today's limit. |
| 2026-12-06 | **A family is an ordered set of anchors, never a pattern hit.** `[WF]G.G` — the J-region motif CDR3 hangs off — matches the HER2 ectodomain at position 498 of the same file as the trastuzumab Fab, and `D..G` matches somewhere in most proteins of any length. Both families are therefore called only on the full anchor set at the right spacing: the G domain needs G1, G3 and G4 in order at G-domain spacing (G5 optional, being three residues and the weakest), and an Fv needs Cys104 and a Cys23/Trp41 pair in front of the J motif. Measured: of the sixteen committed structure fixtures exactly two answer — 6OIM and 1N8Z — with a kinase, a GPCR, a spike trimer, haemoglobin, ubiquitin, crambin, DNA and RNA among the negatives. |
| 2026-12-06 | **An unfetched motif names the database that would know it.** On a kinase opened with no network, `the DFG motif` answered `nothing in this structure is called 'the DFG motif'`, which is false twice: 1ATP has one, and GAWP knows KLIFS names it. R2 is not satisfied by a true-sounding denial, so `needsAnnotationSource` names the source and says GAWP has not asked. Only names that are meaningless outside their family are in that vocabulary — `hinge`, `linker` and `β1`–`β8` are deliberately absent, since a β3 is a β3 in any fold and claiming KLIFS would name it in a file that is no kinase trades one false sentence for another. |
| 2026-12-06 | **A source that colours the figure now has a row in the panel.** On 1N8Z the load coloured four stretches and titled the legend `Fv (IMGT)`, and the annotations panel showed four pending database headers and nothing for the source that had answered — this project's commonest defect, built and wired on one path only, reproduced one surface past the fix that found it. `MarginPanels.computedFamilyChips` draws the row from `Structure.motifs` and `Structure.motifSource`, one chip per region, carrying the residue phrases that open it so it is clickable like every other chip. Its header says **where the answer came from instead of a count** — `Fv (IMGT) · from the sequence · no database names a CDR` — because a reader who sees a family name in a column with `Pfam` and `UniProt` will reasonably assume IMGT was asked, and it was not. The row is empty whenever a database won, so no load can show two headers for one assignment. |
| 2026-12-06 | **The computed families are weighed by `MotifPrecedence`, not overwritten by whoever answers first.** The assignment is made in the reader, so the structure already carries it when the fetches land; the resolver built its answer set from the fetches alone, which meant the first database to return anything replaced the G boxes or the CDRs without the rule being consulted. That is the last-writer-wins `MotifPrecedence` was written to end, in the one path that bypassed it. The load's own answer is now seeded into the set, where — named nowhere in `order` — it ranks after every database and ahead of nothing at all: it colours the figure when nobody else answers, and yields the moment a specialist does. `specialist-wins` now reads the same whether the answer came over the network or out of the sequence. |
| 2026-12-06 | **The two family names live in one public place, `ComputedFamilies`.** `Structure.motifSource` is a `String` and every value it could previously hold was a database's name, so the panel grouped by it, the legend titled itself from it and the chip row named it. A family that is not a database needed all three to agree on the same spelling, and a literal repeated at six sites in the matcher plus two in another module is how they stop agreeing. The type also carries the one-line answer to *why there is no database to cite*, so the sentence the panel shows and the sentence this log records cannot drift apart. |
| 2026-12-06 | **The third computed family: the potassium channel pore, and a geometry gate a monomer cannot pass.** `which-families` includes `channel`; §6 names *"S1–S6, selectivity filter, pore helix, voltage sensor"*. Exactly one of those four is anchored in the sequence. `[TS][VI]G[YF]G` is five residues with eight spellings, so a long chain carries one by chance now and then — what makes a pore is that **four copies ring one axis**, the signature's carbonyls being the ion path and a potassium channel being four-fold by construction. Measured: KcsA (1BL8) four copies of `TVGYG` at 75, backbone radius 3.92–3.96 Å; hERG with astemizole (7CN1) four copies of `SVGFG` at 624, radius 4.26–4.29 Å. The two filters differ at two of five positions, so the class is a class and not one memorised string. Bounds are 2.5–8.0 Å with a 1.35 spread ratio against measured ratios of 1.010 and 1.007 — wide around two structures, and still nowhere near the tens of ångström four unrelated chance hits in one complex would be. |
| 2026-12-06 | **A one-protomer deposit answers nothing, and the negative control is the same protein as the positive.** hERG 5VA2 carries the same perfect `SVGFG` and deposits a **single protomer**, building its tetramer with an assembly operation — so the four copies are not in the coordinates and the family is not called. Reading the depositor's assembly instead would be a different claim from reading the coordinates, and this document keeps those apart (§3: a computed contact and a deposited assertion go in separate rows). 5VA2 is committed as a fixture **for that reason**: the strongest form the test can take is the same protein, the same signature, one chain, correctly refused. |
| 2026-12-06 | **`pore helix`, `S1`–`S6` and `voltage sensor` are refused by name.** The pore helix really does run up to the filter, but where it starts is a secondary-structure boundary, and `DSSP` is asked for on demand and never at load — so a ten-residue window counted back from the filter would be a boundary guessed rather than found, which is what CDR-H2 was refused for. S1–S6 and the voltage sensor have no sequence anchor at all. Each refusal **names what GAWP can answer instead**, so the sentence is a redirection rather than a denial. `signature sequence` (Doyle 1998) and `selectivity gate` reach the filter as aliases. |
| 2026-12-06 | **A refusal that fires on the wrong structure is itself the wrong answer.** Found by running the CLI, not by a test: a kinase asked for `CDR-H2` answered *"GAWP will not guess it: measured on two antibodies…"*, which tells a reader their kinase has a CDR2 whose length is merely uncertain, and an antibody asked for `the pore helix` got an explanation about selectivity filters. The table written to prevent R2's plausible wrong answer was producing one. Each entry in `FamilyMotifs.unplaceable` now carries the family it belongs to and fires only on a structure of that family; everything else falls through to `nothing in this structure is called '…'`, which is the true answer. Also a latent regression: `S4` would have refused on any entry with a chain or site called S4. |
| 2026-12-06 | **The fourth computed family: the nuclear receptor coactivator interface, and its anchor is not on the receptor.** §6 asks for *"NucleaRDB generic numbering, AF-2, helix 12"*. Generic numbering needs NucleaRDB; `H12` and `AF-2` have no conserved residue bracketing them and both are refused by name. What an anchor does bracket exactly is the coactivator's `LxxLL` — five residues, and the interface that decides whether a ligand reads as agonist. **The pattern is inside the receptor too, which is why the gate is not the pattern:** measured on 3ERD, `L..LL` matches three times per copy — `LAQLL` at 504 and `LYDLL` at 536 within the ER ligand-binding domain itself, and `LHRLL` at 690 on the eleven-residue GRIP1 peptide. Only the third is an NR box, so the test is on the arrangement: a short chain (≤25 observed residues), a long one (≥60), and a contact between them (measured 6.4 Å between α-carbons, bounded at 12). Swept over the nineteen committed fixtures — which include 1ATP's twenty-residue PKI inhibitor peptide bound to a 350-residue kinase, the gate's shape exactly — it matches nothing. |
| 2026-12-06 | **`helix 12` is refused by the grammar, not by the motif table, and an entry for it would be a guard that cannot fire.** `select helix 12` fails at parse: *Expected end of statement, found "12"*. It never reaches the selection engine, so the `unplaceable` row written for it could never have run — the same shape as the β-prefix filter that excluded nothing. `H12` is the spelling that gets through, and the sentence it answers with names helix 12 anyway. Found because the test for the refusal failed with a parse error rather than passing. |
| 2026-12-06 | **The fifth family, and the measurement that would not let it be called `protease`.** Marc's wizard ruling is `triad-only`: the catalytic triad, not the Schechter–Berger subsites. A triad cannot be read off a sequence — chymotrypsin's is Ser195-His57-Asp102 and subtilisin's Ser221-His64-Asp32, the same chemistry in unrelated folds, and in α-chymotrypsin the triad spans two of its three chains. So the test is the two hydrogen bonds of the charge-relay, measured on four proteases (4CHA, 1SUP, 9PAP, 1PPN), each of which broke a different piece of the obvious rule: the catalytic cysteine of papain is a HETATM named `OCS`, subtilisin's catalytic imidazole is modelled in two conformations of which only B is the triad, papain reverses the tautomer, and the sulphur bonds (3.65–3.80 Å) do not fit one ceiling with the oxygen bonds (2.61–3.42 Å). **Then the sweep over the twenty fixtures fired once, on 6VXX, the SARS-CoV-2 spike glycoprotein** — Ser1051, His1064, Glu725 at 2.89 and 2.90 Å in all three protomers. The spike is not a protease. Planarity does not separate them (papain's thiolate is 2.1 Å out of the imidazole plane, the spike's serine 0.12) and neither does accessibility (subtilisin's catalytic Ser221 is 0.0 % exposed, as is the spike's). So the family is named for what was measured — a **charge-relay triad** — and the family claim is left to MEROPS. R2 forbids the plausible wrong answer, and a figure of the spike titled `protease` is one. |
| 2026-12-06 | **The subsites are refused by saying nothing, which is Marc's ruling kept without asserting a family.** The first draft put `S1`, `S2` and `oxyanion hole` in `unplaceable` with a sentence explaining that a subsite is named for where the substrate sits. On a charge-relay structure that sentence asserts the structure HAS subsites, and it would have said so to the spike — the refusal-on-the-wrong-family defect fixed earlier the same day, reintroduced one level up by a family name that no longer claims a family. With no entry, `select S1` falls through to *nothing in this structure is called 'S1'*, which is true of the spike, of an unidentified protease and of ubiquitin. A ruling belongs in this log, not in a sentence that can only be said to the wrong reader. |
| 2026-12-06 | **A triad is a site, and the panel row added the day before read only regions.** `MotifRegions.split` sends three non-adjacent residues to `sites`, correctly. `SelectionEngine` has resolved motif names against `motifs` merged with `sites` since the §2 fix; `MarginPanels.computedFamilyChips` read `motifs` alone. All four earlier families answer in runs, so it was right on every one of them — and this family would have been selectable, colourable, nameable in prose and invisible in the panel whose whole purpose is to say which source answered. Found by reading the two functions side by side before writing the code that would have exposed it, which is the first time that order has held. |
| 2026-12-06 | **The fourth surface: `ask` could not name what the figure was coloured by.** `StructureFacts` held a `motifs` fact already, nested inside the KLIFS block and sourced `.klifs(id)`, so it existed only when a database had answered — while reading `structure.motifs`, which the five computed families fill at load with no network. Measured on 4CHA: coloured figure, titled legend, a panel row, `select the catalytic triad` returning six residues across two chains, and the prose surface answering *nothing loaded answers that*. The assumption that a family comes from a database, or answers in regions rather than sites, was made in FOUR places; the selection engine was the only one that had it right. `.coordinates` already prints *"this structure's coordinates"*, so the honest attribution needed no new case — it was simply out of reach behind the KLIFS condition. `what family is this` now carries the provenance line with the answer, so the MEROPS caveat travels with the claim instead of living in a source comment. |
| 2026-12-06 | **Families six and seven are one family: the cross-brace zinc module.** Marc's `zinc-anchors-only` ruling asked for the epigenetic reader and the E3 ligase, which are folds with no sequence anchor; the zinc module at the heart of both has a better anchor than any pattern, because the ions are in the coordinates. Rank a chain's eight Cys/His ligands in sequence order: a brace gives Zn-I 1,2,5,6 and Zn-II 3,4,7,8 (1CHC, 1FBV, 2F6J); a pair of zinc fingers gives 1,2,3,4 / 5,6,7,8 (1HCQ). All eighteen zincs measured have exactly four protein ligands in one chain. **1HCQ is the control and a sweep could not have replaced it: not one of the twenty-six earlier fixtures contains a single zinc atom**, so a sweep would have measured whether they have zinc, not whether the rule is selective. A RING and a PHD are indistinguishable by this measurement — the spacing register needs a domain boundary — so both names are refused with the reason and the family is named for the topology, as the charge-relay triad was named a day earlier. |
| 2026-12-06 | **1CHC was cited as evidence in four places and was not in the tree.** The zinc-brace rule was designed against 1CHC, 1FBV, 2F6J and 1HCQ, and the first of those was never committed — so BENCHMARKS' table, this log's row above, and two source comments all rested on a measurement nobody reading them could reproduce. R7 commits the fixtures precisely so a cited number is evidence rather than an assertion. 1CHC also earns its place rather than merely repairing a citation: 1FBV is a RING inside a 435-residue ligase and 2F6J a PHD inside a reader with a bromodomain, so either could in principle have been found by something about its neighbourhood; 1CHC is the C3HC4 domain ALONE, 71 residues and two zincs, and the rule finds the same 1,2,5,6 / 3,4,7,8 brace with nothing else in the file. Thirty fixtures now. |
| 2026-12-06 | **The interaction stage cannot tell a regression from a busy machine.** Six runs on one day, same application: three passed 18/18 and three failed at 17/18, and the failing check was not the same one twice. My first reading was machine load and the data does not support it — ci17 and ci18 were both full gates reaching the stage the same way and they disagreed — so it is recorded as an unexplained race of about 50%. ci17 and ci18 differed by a fixture, a test and three documents, none of which the app reads. Both failing checks are settle-budget checks, and the stage sits immediately after three path-traced GPU stages. Ruled out: the background release build (collected 850 lines earlier), the late parallel jobs, and `snapshotUtterance` switching the command well between a `Text` and a `TextField` — which would have explained the always-exactly 28-versus-25 beautifully, except that static is nil outside the store-shot path. **The budgets must not be raised**: this project has already had `pointing at a residue names it` fail with this exact message because of a genuine main-thread stall, and raising the timeout was the tempting fix then too. Recorded for Marc rather than decided. |
| 2026-12-06 | **The two entry wells were different heights, and the gate was right to say so.** `the two entry boxes are two boxes` failed four times in eighteen runs against an application nobody had changed, so I called it machine load, then corrected that to an unexplained 50% race. Both readings were theory on six observations. Twelve more runs printed **28 and 30** where every earlier failure printed 28 and 25, which killed the second story the hour I wrote it: across all eighteen runs the find well measured 28 every time and the command well measured 25, 28 or 30, so a 13 pt line was reporting a 13, 16 or 18 pt height depending on when it was asked and `entryWell` added 12 to whatever it got. The check was right — two wells of different heights are two different boxes, brief enough that a user sees a flicker and a gate sees luck. **Not fixed by the budget**: the 1.5 s wait was the tempting move, and this app already has `pointing at a residue names it` failing with its own timeout message from a real main-thread stall, where raising it would have hidden the stall behind a guard that cannot fail. `entryLine()` fixes both wells at one line of body type measured from `NSFont`, so it follows `TypeScale.body`. 0 failures in 20 runs after, 4 in 18 before. |
| 2026-12-10 | **The confidence row and the figure disagreed about the same number.** `06-predicted`, one of the eight App Store captures, showed P69905 in AlphaFold's deep blue from end to end above a `pLDDT` band that was yellow from end to end: pLDDT ≈ 95 drawn as `#0053D6` by the figure and as `#FDE725` — viridis's MOBILE end — by the row. `ConfidenceKind`'s own documentation had warned of exactly this since it was written, and the row's label and tooltip both switched on the kind; only `TrackRow`'s colour did not, naming `Ramps.bFactor` outright. Both quantities are 0–100 and both ramps are legible, so nothing could look broken — only wrong, and only to someone who read both halves of the window. The ramp now hangs off `ConfidenceKind` beside `label` and `goodEnd`, so the view has none of its own to get wrong. **The test that covered it demanded the defect**: `app.contains("Ramps.bFactor.colour(for:")`, which passed for exactly as long as the bug existed and went red on the fix, saying *"the confidence row no longer ramps the B-factor"*. Replaced by two behavioural checks and one narrow search asserting an ABSENCE; the search stays a search because `GAWPApp` is an executable target that no test bundle can import, and the test now says so. Found by looking at the picture, after the gate was green. |
| 2026-12-06 | **A motif coloured by name had no key, on every figure the families produce.** 1FBV's zinc brace and 6VXX's charge-relay triad each drew magenta over a chain-coloured cartoon with the legend still reading `chain`, because the legend is chosen by the colour property and a flat colour has none. §2 asks that the layers be visually distinguishable at all times and §4 rule ② that a figure without a key is uninterpretable; a colour with no key is the one thing a reader cannot place. Only motifs get an entry — every flat colour would put one under `colour wild type in light grey`, which the defaults emit for every single-chain structure. **The fix was wrong first**: `motifNamed` asked `structure.motifs`, and `MotifRegions.split` sends the triad's three non-adjacent residues to `sites`, so it found nothing. `MMCIFReader` records three earlier places that assumed a family answers in regions; this was the fourth, written three commits after I read that comment. One property now, `Structure.assignedMotifs`, which the selection engine asks too. Adding the sentence also exposed that the legend box never measured its own note and cut it mid-word — measured now, and capped, because past half the viewport `measurement` returns no legend at all. |
| 2026-12-06 | **The same refusal named an unparsable phrase twice, and I fixed one of them.** The fold-name refusal opened with *“GAWP can measure the zinc module here”* and closed by telling the reader to ask for the cross-brace zinc module. `the zinc module` is the phrase whose aliases were deleted this morning precisely BECAUSE it does not parse — `zinc` is an element token, so it answers *Expected end of statement, found ‘module’*. I corrected the closing sentence and left the opening one, so a reader following the refusal still reached a parse error, for three commits. The reachability suite could not see it: it parses the names a table HOLDS and never the prose explaining them. Now a test asserts both halves — that the deleted phrases still fail to parse, so the list stays true, and that no refusal contains one. Its first version fired on the corrected sentence, because `the cross-brace zinc module` contains `zinc module`; the entries are whole typeable phrases, article included, so none is a substring of a name that works. |
| 2026-12-06 | **The merge of motifs and sites lived in three places; now it lives in one.** A family of scattered residues is filed under `sites`, not `motifs`, so the selection engine, the margin's family chips and `motifNamed` each rebuilt `motifs.merging(sites)` for themselves — and `motifNamed`, written last, forgot to, which is how the legend fix shipped broken for an hour. `Structure.assignedMotifs` is the one place now. The chips were already correct, and nothing asserted it: every family covered by their tests answers in a run of three or more residues and so lands in `motifs`, meaning the coverage stopped growing exactly where the assumption starts being wrong. The charge-relay triad and the cross-brace zinc module are tested there now, on all three brace fixtures. |
| 2026-12-06 | **Two §2 layers were both called “motif” in the same panel.** 1FBV's margin listed `4 motifs` — PROSITE regex hits, layer ③, matched against a pattern database — directly above `cross-brace zinc module · from the ions`, a family measured from the coordinates, layer ①. One word for two layers, with nothing telling a reader which was measured and which was matched, which is what “visually distinguishable at all times” forbids. The individual rows already had it right: a suite requires every PROSITE name to contain `pattern` or `sequon`, because a pattern hit is not a function. Only the heading that counted them carried the ambiguous word, so it now reads `4 sequence patterns`. A test asserts no derived kind says `motif`, and its counterpart asserts the computed families still do — otherwise the collision could be ‘fixed’ by making both sides silent. Found in a screenshot, after the gate was green. |
| 2026-12-06 | **The ruler's buttons wrote statements and never read them back.** On 1CRN with `colour the protein by secondary structure` in force, the figure drew in helix/strand/loop colours, the row offered a `Secondary Structure` button, and `Chemistry` was selected — the window showing a state its own control would have changed. `SequenceColouring.structureStatement` already maps a button to the sentence it writes (Marc, 2026-12-03); the relationship was simply one-way. It is read backwards now, and **only for a scheme the row has a button for**: `colour the protein by chain` still leaves `.chemistry`, which is a deliberate default because chemistry is information the figure does not carry. The match is by string equality, which makes the spelling load-bearing — a statement not already canonical would be rewritten on submit, never compare equal again, and the row would silently never follow. A test asserts each button's sentence is its own canonical form, and that no two buttons write the same one, since reading a map backwards needs it injective. |
| 2026-12-06 | **`zoom to chain A` canonicalised to *look at to chain A*, and ten forms did.** The canonical text is what the command bar prints, what a saved script holds, and what GAWP teaches by — so ungrammatical canonical English is a product defect, not a cosmetic one. `Parser.swift` already had the rule that strips a preposition after a framing verb, with a comment reading *`look at on the ligand` is what it produced, and it parsed, which is worse than failing*; its list held `on onto in upon at` and not `to`, the preposition anybody actually uses after `zoom`. **No mechanical test could see it:** the output parses, means the right thing, is idempotent, and `validate` calls it canonical. Found by writing a screenshot script, typing `zoom to the cross-brace zinc module` and reading the reply. `CameraPrepositionTests` asserts the sentence across five verbs and six prepositions, and asserts that `zoom in` and `zoom out` stay refused, since a fix that turned a declined relative move into a silent reframing would be the R2 failure this is about. |
| 2026-12-06 | **A screenshot the script rejected stayed where a commit would have taken it.** With the session locked no window can take focus, so `shots.sh` captured 1440x900; `shot-check.sh` said *is 1440x900, not 2880x1800* and exited non-zero — and left the half-resolution PNG in `screenshots/`, a tracked directory of App Store images, under the name a good capture would have had. The loud failure was already there; what was missing was that the failure left no evidence resembling a success. Proven by forcing `GAWP_SHOTS_PIXELS=9999x9999`: rejected, removed, exit 1. |
| 2026-12-06 | **The third name that could never be typed, and the guard that ends it.** `zinc module` and `zinc brace` went into the alias table and were dead on arrival: `zinc` is an element token, so `select the zinc module` fails with *Expected end of statement, found "module"* before any table is read. `helix 12` was the same defect a day earlier, and my own refusal text then told the user to *ask for the zinc module*. No test could see it: the tables store only `normalise`d keys, so the spelling the grammar must accept had been discarded. `MotifNames.aliasSpellings` and `FamilyMotifs.unplaceableSpellings` now keep it, and one suite parses every alias, every refusal and every family name. It found `Fv (IMGT)` on its first run — parentheses read as nested boolean logic — which stays, because the numbering scheme is the load-bearing fact about that family, declared and asserted to still fail. The alias literal became a builder whose `precondition` names a duplicate instead of trapping at startup, which is what `LxxLL motif` did. |
| 2026-12-24 | **THE READER FOUND THE MOTIFS AND ONLY THE NETWORK COULD SHOW THEM.** Marc: *"Let's make all built ins default to load the motifs and their legends"*. They did not, because there were two mechanisms where there should be one feed into one. `MMCIFReader` and `PDBReader` run `FamilyMotifs` at READ time — which is why an antibody already stood in a Y and a channel already loaded filter-up, both offline — so `Structure.motifs` is populated before the window is drawn. But the only thing that ever turned motifs into a COLOURING was `adoptMotifs`, reached from `fetchUniProtAnnotations`, which returns early for a file with no PDB accession, when air-gapped, and when the network is unreachable. So the four families `FamilyMotifs` documents as *"the only motif sources that work with no network at all"* were reachable only down a path gated on the network. Opening 7RPZ gave a rainbow KRAS with no switch I, no switch II and no legend, while the same structure in the same session answered `select switch I` correctly — the engine read the structure and the figure read the lookup. `applyLoadDefaults` now seeds the same three variables the lookup seeds and calls the same adoption, so there is one mechanism with two feeds. The legend needed nothing: `SceneRenderer` already builds `motifLegend` whenever the colour property is `motif`, and the CLI prints *legend — G domain motifs, 5 entries*. Measured on all six featured structures: 1BL8 opens on its selectivity filter, 1IGT and 6XOX on their CDRs, 7RPZ on its G boxes and both switches; 1ATP has none offline because a kinase's motifs are KLIFS's, and 1BNA is DNA, which these rules say nothing about. |
| 2026-12-24 | **`isComputed` ANSWERED FALSE FOR EVERY STRUCTURE THAT MATCHED TWO RULES.** `FamilyMotifs.assignment` ends `families.joined(separator: " + ")`, and the predicate was `all.contains(source)` against a set of SINGLE names — so a compound source was read as a database answer. One fixture hits it and it is one of the six on the opening screen: 6XOX is a GLP-1 receptor solved with scFv16 and Nanobody 35, so its source is `Fv (IMGT) + charge-relay triad`, and `computedAnswer` never offered its CDRs to `MotifPrecedence` at all. It splits on the separator now and requires EVERY part to be computed, since a source mixing a lookup with a sequence rule is not "from the sequence" and printing *from the sequence · no lookup* under it would be a false provenance. |
| 2026-12-24 | **TWO CHARGE-RELAY TRIADS THAT DO NOT EXIST, ON A BUILT-IN.** `triadNucleophiles` held `OG1`, threonine's hydroxyl, from the commit that wrote the rule — unmentioned in that commit message and unmentioned in the paragraphs explaining `OG` and `SG` at length. Measured over every committed fixture it contributed exactly two findings, both on chain B of 6XOX: the Gβ subunit, a WD40 β-propeller with no catalytic chemistry, reported twice with identical His/+18/+4 spacing because a propeller repeats its blades. Removing it leaves papain (1PPN, 9PAP), subtilisin (1SUP), chymotrypsin (4CHA) and the spike (6VXX) byte-identical. The chemistry agrees: a threonine protease uses an N-TERMINAL Thr whose own α-amino group is the base, with no His-Asp relay behind it. This mattered more than it had because the featured structures now open with their motifs shown — a finding only a curious user saw became a label on the first screen. |
| 2026-12-24 | **THE GATE WROTE ONE OF THE README'S TWO TEST COUNTS AND CHECKED THE SAME ONE.** The check matched `N tests green` with a first-match-only *head*, and the rewriter substituted the same pattern, so the coverage paragraph's own citation — `**3,512 tests**`, no "green" after it — was invisible to both. This run rewrote line 75 to 3,518, passed, and left line 315 saying 3,512: two numbers for one suite in the file a reader meets first. A floor could not have caught it either, because an UNDER-claim clears a floor. Both forms are written from the run now, and the claims must AGREE with each other before the floor is applied — which is the property that actually failed. Inverted by setting one of the two to 3,400: the check fires and names both numbers. |
| 2026-12-29 | **THE TWO FEATURED STRUCTURES THAT COULD NOT SHOW THEIR OWN DENSITY WERE REPLACED.** Marc asked for the built-in examples to ship their electron density so they load faster, and four of the six had a deposited PDBe map. The other two could not be fixed by precomputing: `1igt-sf.cif` is a 404 where `7rpz-sf.cif` is a 200, so 1IGT has **no deposited structure factors at all** and the only map derivable from it is an Fcalc map — the model, not evidence for it, which contours to perfect density everywhere and is what `CalculatedDensity`'s own header refuses to produce for display. 6XOX is cryo-EM: EMD-22283 is a 240³ volume, 55.3 MB at float32, and cropping it to the model envelope (6.2 MB at +5 Å) was measured and then dropped. Marc: *"suggest a gold standard antibody structure for which a map exists and a GPCR with drug bound that is GPCR only?"* → **5DK3**, pembrolizumab, a full-length IgG4 with a 5.8 MB map, and **4AMJ**, β1AR with carvedilol, 1.7 MB. **The GPCR was chosen on residue count, not entity name.** Nearly every crystallised receptor carries a fusion partner spliced into the chain and the name does not say so: 2RH1 and 5X7D are listed as "Beta-2 adrenergic receptor" and are 500 aa because T4 lysozyme is inside that one chain; 4EIY is 447 and 6CM4 430 (BRIL); 4DKL lists "Endolysin" first. 4AMJ is 315 aa and alone, which `theReceptorIsAlone` now asserts so a future swap to a chimera fails here rather than in a figure. Consequences recorded rather than discovered: no built-in carries a compound motif source any more, so the `isComputed` split of 2026-12-24 is covered only by `6xox.cif` as a fixture; and the 209 Å pan case that drove the three-axis slider is no longer reachable from the splash, where the worst is now 1BL8 at 79.5 Å (4AMJ 26.7, 5DK3 42.2). The Y and the CDRs are re-measured on the new entry rather than inherited from the old one's green test. |
