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
