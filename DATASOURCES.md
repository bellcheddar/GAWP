# GAWP Data Sources & Connectors — Specification v0.1

**GAWP** · Graphical Atomic Workbench for Proteins
Status: design draft · 2026-11-17 · Marc C. Deller
Companions: `GRAMMAR.md` · `INTERFACE.md` · `RENDERER.md` v0.1

---

## 0. Thesis

A catalogue of endpoints is the easy half and the useless half. Four architectural
rules determine whether any of this is usable in a pharma environment, and they
come before any URL.

---

## 1. Architecture

### 1.1 Cache-first, offline-always

Every fetch lands in a **local content-addressed store**, keyed by accession plus
source version. A viewer that hangs because EBI is slow is unusable on a plane or
in a cryo-EM suite.

> **The app must open and work fully with the network off**, degrading only to
> "this annotation is not cached yet."

### 1.2 Air-gap mode and the egress ledger

If GAWP resolves an undisclosed target's sequence against UniProt, a sequence has
left the building.

- **Network panel** — every outbound request listed: what was sent, where, when,
  why. Auditable, exportable, defensible to an IT security review.
- **Air-gap mode** — a hard switch blocking all external calls. The app stays fully
  functional on local data and local compute.
- **Nothing containing coordinates or sequence leaves the machine without explicit,
  per-action consent naming the destination.** Lookups *by accession* are a
  different egress class from *posting a sequence* to a search service, and
  connectors must declare which they are.
- **Prefer local compute over remote API** wherever a local option exists: bundle
  Foldseek and MMseqs2 rather than calling their servers.

Combined with the on-device LLM this is a complete story: *nothing about your target
ever leaves this Mac, and here is the log that proves it.* No competitor can say it.

### 1.3 Annotations freeze exactly like vague terms

Falls out of `GRAMMAR.md` §6 for free, and makes external data scientifically safe.

```
colour the kinase hinge by conservation
   -> hinge = A/Glu81, A/Met84, A/Thr86        [frozen, KLIFS 2026-10 release]
   -> conservation = ConSurf, accessed 2026-11-17, 142 homologues
```

Remote databases are revised. UniProt reclassifies a motif, KLIFS re-annotates a
pocket, and a published figure silently becomes wrong. Freezing **the resolved
residue list plus the source version** means a figure reproduces in ten years, and
`re-resolve` reports exactly what changed.

### 1.4 The entity resolver is the real engineering problem

Not the APIs — the identifier graph between them.

```
PDB entry ⇄ asym/auth chain ⇄ UniProt accession ⇄ gene ⇄ ChEMBL target
    ⇄ Pfam/InterPro domain ⇄ GPCRdb/KLIFS numbering ⇄ ligand CCD ⇄ ChEMBL/PubChem
```

- **SIFTS is the keystone** — residue-level PDB↔UniProt mapping, which every
  annotation ultimately needs.
- **UniChem** handles chemistry cross-references.
- This lives in **one internal service with a frozen cache**, never scattered
  across call sites.

This is where `GRAMMAR.md` §9.1 earns its keep: author numbering is what is in the
paper, UniProt numbering is what annotations use, and SIFTS is the only honest
bridge. Every motif lookup is author → UniProt → motif → back to author, frozen at
each hop.

### 1.5 Connectors, not hardcoded clients

60+ sources exist and more arrive yearly. Each is a **declarative connector
manifest** — base URL, auth, rate limit, response mapping, licence terms, egress
classification — not bespoke Swift.

- users add internal sources themselves
- connectors ship independently of app releases
- the egress ledger gets its classification for free

**GAWP as an MCP server** (agents drive the viewer) **and as an MCP client**
(it consumes tool servers already running).

---

## 2. Catalogue

**Tier 0** = cannot ship without · **1** = v1.x · **2** = later · **L** = licensed, user credentials

### 2.1 Structures and experimental data

| Source | What it gives | Tier |
|--------|---------------|------|
| **RCSB PDB** | GraphQL data API, search API, BinaryCIF, PDB-NextGen | **0** |
| **PDBe (EBI)** | REST API, **SIFTS residue mappings**, PDBe-KB aggregated annotations | **0** |
| **AlphaFold DB** | predicted models by UniProt accession, pLDDT, PAE | **0** |
| **PDBeChem / CCD** | chemical component dictionary — correct ligand chemistry | **0** |
| **EMDB** | cryo-EM maps and metadata | **0** |
| **PDB-REDO** | re-refined, often better versions of deposited structures | 1 |
| **wwPDB validation** | official validation reports | 1 |
| PDBj | mirror plus own services | 2 |
| ModelArchive / SWISS-MODEL | deposited and homology models | 2 |
| PED | IDP / disordered ensembles | 2 |
| SASBDB · BMRB · EMPIAR | SAXS, NMR, raw EM | 2 |
| PDB-IHM | integrative / hybrid models | 2 |
| BFVD | viral structure predictions | 2 |

### 2.2 Sequence, family and function

| Source | What it gives | Tier |
|--------|---------------|------|
| **UniProt** | the annotation backbone — features, motifs, active/binding sites, PTMs, variants, isoforms | **0** |
| **InterPro** | one API over Pfam, PROSITE, SMART, PANTHER, CDD, Gene3D, SUPERFAMILY, PRINTS, HAMAP, PIRSF, NCBIfam | **1** |
| **Foldseek** | structure search / fold similarity — **run locally** | **1** |
| CATH / Gene3D | domain classification | 1 |
| SCOPe / ECOD | fold classification | 2 |
| **ELM** | short linear motifs — what UniProt does not cover | 1 |
| ConSurf | per-residue conservation | 1 |
| MobiDB / DisProt | disorder | 2 |
| EBI Job Dispatcher | HMMER, Clustal Omega, MUSCLE as services | 2 |
| NCBI BLAST / E-utilities | sequence search, cross-references | 2 |

### 2.3 Family-specific

| Source | Domain | Tier |
|--------|--------|------|
| **GPCRdb** | GPCRs — structures, mutations, **Ballesteros–Weinstein + GPCRdb generic numbering** | **1** |
| **KLIFS** | kinases — **85-residue binding-site numbering**, ligand interactions, DFG/αC states | **1** |
| **Kincore** | kinase conformational classification (DFG-in/out, αC-in/out) | 1 |
| **ESTHER** | α/β-hydrolase superfamily — **cutinases, esterases, PETases** | 1 |
| CAZy | carbohydrate-active enzymes | 2 |
| MEROPS | proteases (+ Schechter–Berger S1/S1′ pocket nomenclature) | 2 |
| Guide to PHARMACOLOGY (IUPHAR) | curated targets and ligands | 1 |
| SAbDab / Thera-SAbDab / IMGT | antibodies, therapeutic antibodies | 1 |
| STCRDab · IEDB | TCR, MHC / epitopes | 2 |
| NucleaRDB · TCDB · CYPED · RedoxiBase | nuclear receptors, transporters, P450s, peroxidases | 2 |
| MetalPDB · ASD | metal sites, allosteric sites | 2 |
| PDBePISA · PDBsum · PRODIGY | interfaces, interaction summaries, affinity | 1 |
| BioLiP | biologically relevant ligand sites | 2 |
| OPM · PDBTM · MemProtMD | **membrane plane placement** | 1 |

ESTHER is deliberate: PETases sit in the α/β-hydrolase fold, so for Elora that is
the family resource worth wiring in early.

### 2.4 Chemistry and bioactivity

| Source | What it gives | Tier |
|--------|---------------|------|
| **ChEMBL** | bioactivity, targets, mechanisms, ADMET | **1** |
| **PubChem** | PUG-REST, compound properties | 1 |
| **UniChem** | chemistry ID cross-referencing — resolver plumbing | 1 |
| BindingDB / PDBbind | affinities for complexes | 1 |
| ZINC / Enamine REAL | purchasable and make-on-demand space | 2 |
| SureChEMBL | patent chemistry | 2 |
| DrugBank · CCDC · COSMIC · PhosphoSitePlus | high value, **not redistributable** | **L** |

### 2.5 Literature

| Source | Note | Tier |
|--------|------|------|
| **Europe PMC** | better API than PubMed, open full text, no key | **1** |
| PubMed / E-utilities | authoritative; 3/s, 10/s with key | 1 |
| bioRxiv / medRxiv | preprints | 1 |
| Crossref · OpenAlex · Semantic Scholar | DOI metadata, citation graph | 2 |

Structure→citation links come free from RCSB, making "what paper is this structure
from and what did it claim" a tier-1 feature.

### 2.6 Variants, disease, systems

| Source | What it gives | Tier |
|--------|---------------|------|
| **Open Targets** | target–disease associations, GraphQL | 1 |
| **gnomAD** | population variants, GraphQL | 1 |
| AlphaMissense | variant effect predictions | 1 |
| ClinVar · dbSNP | clinical variants | 2 |
| cBioPortal | cancer genomics | 2 |
| MaveDB | deep mutational scanning | 2 |
| STRING · IntAct · Reactome · KEGG | interactions, pathways | 2 |
| Human Protein Atlas · Expression Atlas · PRIDE | expression, proteomics | 2 |

### 2.7 Prediction and compute

| Source | Mode | Tier |
|--------|------|------|
| **Boltz** (BoltzMaker campaigns) | local — campaign ingest, triage into the Sheet workspace | **1** |
| ColabFold / MMseqs2 | local or server | 1 |
| ESMFold · Chai-1 · AF3 | server or local | 2 |
| ProteinMPNN · RFdiffusion | local | 2 |
| PropKa / H++ / PDBFixer | protonation | 1 |
| CheckMyMetal / Privateer | metal and glycan validation | 2 |

### 2.8 Enterprise and internal — the adoption gate

| Source | Why it matters | Tier |
|--------|---------------|------|
| **Local filesystem / project folders** | MTZ, mmCIF, maps, XTC/DCD, CCP4 projects | **0** |
| **PSILO** (CCG) | internal structure repository | 1 |
| Benchling · Dotmatics · Revvity Signals | ELN / LIMS | 2 |
| S3 / Globus / SLURM output | HPC results | 1 |
| Rockmaker | crystallisation | 2 |

A pharma structural biologist's structures are mostly **not** in the PDB. Without
internal connectors GAWP is a toy for public data; this tier makes it the daily
driver.

---

## 3. Practical traps

| Trap | Handling |
|------|----------|
| **Contact details in requests** | NCBI and EBI ask clients to identify themselves, conventionally with an email in `User-Agent`. Default to a generic string (`GAWP/1.0`). **Never** include the user's address unless they explicitly opt in per source — it quietly leaks who is looking at which target. |
| **Licence hygiene** | DrugBank, COSMIC, PhosphoSitePlus, CCDC cannot be bundled or cached-and-redistributed. Connectors carry licence terms as metadata, fetch under user credentials, cache marked non-exportable. |
| **Rate limits** | Per-connector token buckets, exponential backoff, shared cache. Batch endpoints where they exist (RCSB GraphQL and UniProt both take ID lists) so a 500-structure triage does not hammer PDBe 500 times. |

---

## 4. Shipping order

**v1 — tier 0 plus the resolver**
RCSB · PDBe + SIFTS · AlphaFold DB · CCD · EMDB · local filesystem · entity resolver
with frozen cache · **Network panel and air-gap mode from day one.**

Retrofitting an egress audit is far harder than building it in, and it is the
feature that passes a pharma security review.

**v1.1**
UniProt · InterPro · local Foldseek · PDB-REDO · wwPDB validation · Europe PMC ·
ChEMBL · GPCRdb · KLIFS

**Beyond**
Community connectors. A declarative manifest means GAWP's authors need not write them.

Sequencing logic: tier 0 gets structures on screen, the resolver makes annotation
*possible*, and v1.1 is where the app starts **knowing what it is looking at**.

---

## 5. Decision log

| Date | Decision |
|------|----------|
| 2026-11-17 | Cache-first; app fully functional offline |
| 2026-11-17 | Air-gap mode and egress ledger from day one, not retrofitted |
| 2026-11-17 | Coordinates/sequence never leave the machine without per-action consent |
| 2026-11-17 | Local compute preferred over remote API (bundle Foldseek, MMseqs2) |
| 2026-11-17 | Annotations freeze with source version, same machinery as vague terms |
| 2026-11-17 | Single entity-resolver service; SIFTS is the keystone mapping |
| 2026-11-17 | Sources are declarative connector manifests, not hardcoded clients |
| 2026-11-17 | GAWP acts as both MCP server and MCP client |
| 2026-11-17 | Generic `User-Agent`; user contact details never sent by default |
| 2026-12-06 | **Two families have no source row, because they have no source.** Antibody Fv CDRs and small-GTPase G boxes are computed from the sequence by `FamilyMotifs` (`ANNOTATION.md` §12, 2026-12-06). For CDRs this is not a shortcut: measured 2026-12-05, no residue-level source GAWP can reach annotates a CDR, because the CDRs are hypervariable and no HMM site annotation lands on them. Egress class **none** — no request, no accession, nothing leaves — which makes these the only motif sources that work in air-gap mode and in `gawp-cli`. The §2.3 rows for SAbDab/IMGT and MEROPS/NucleaRDB remain the plan for what a computation cannot give. |
| 2026-12-06 | **A third, and TCDB is not needed for it.** §2.3 reserves a TCDB row for channels and transporters; the potassium channel pore does not use it. The selectivity filter is five residues of sequence plus a four-fold geometry test, both read off the file in hand — egress class **none**, no request, no accession, nothing leaves. Three of Marc's seven families are now answered with no network at all, which is three more than any viewer answers in air-gap mode. The TCDB row stays as the plan for what a computation cannot give: the transporter fold conventions, and S1–S6, which have no sequence anchor and are refused by name today. |
| 2026-12-06 | **A fourth, and NucleaRDB is still needed — for the part a computation cannot give.** The NR box is an `LxxLL` on a short bound chain: five residues of sequence plus one contact distance, both read off the file in hand. Egress class **none**. What NucleaRDB would add is the thing this does not attempt: generic numbering across the receptor family, so an ER position and an AR position can be compared. That row stays. Four of Marc's seven families now answer with no network at all. |
| 2026-12-06 | **MEROPS is now load-bearing, and not for the triad.** The charge-relay triad is found with no network: two hydrogen bonds across a histidine, egress class **none**. What the measurement will not support is the word *protease* — the spike glycoprotein has the same arrangement — so the family assignment itself is MEROPS's to make, and this row stops being a nice-to-have. Five of Marc's seven families answer offline; the one claim none of them makes is the family name. |
| 1FBV | Cbl–UbcH7, a RING E3 ligase | the cross-brace zinc module's positive case: two zincs, eight ligands, interleaved 1,2,5,6 / 3,4,7,8 | RCSB, 2026-12-06 |
| 2F6J | BPTF PHD–bromodomain with H3K4me3 | the same brace in a histone reader, three copies — the measurement that makes the RING/PHD refusal honest | RCSB, 2026-12-06 |
| 1HCQ | estrogen receptor DNA-binding domain on DNA | the brace's negative control: eight real zincs, four-cysteine, sequential not interleaved — and the only zinc-bearing structure available to test selectivity, since no earlier fixture has any | RCSB, 2026-12-06 |
| 1CHC | equine herpes virus C3HC4 domain, solution NMR | the isolated RING: 71 residues, two zincs and nothing else, so the brace rule is shown to need no surrounding domain — and the structure four earlier citations rested on without it being in the tree | RCSB, 2026-12-06 |
