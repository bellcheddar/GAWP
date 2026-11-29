# Recorded connector responses

Tier 0's acceptance criterion (`BUILD.md` 4.18) is that every connector
"pass offline tests against recorded fixtures" — so these files stand in for
the network, and `BUILD.md` R7 forbids a test from reaching it.

Each file is named `<connector-id>.<endpoint-id>.<accession>.<ext>` so a
`RecordedTransport` can resolve a request to a file by manifest alone, without
a per-test mapping that could drift from the manifests it is supposed to
exercise.

They are deliberately MINIMAL rather than real captures: a recorded response's
job here is to prove the connector resolves, the egress class is recorded and
the parse path runs. A full capture would make the repository large and would
test the remote service's content rather than GAWP's handling of it.

## What the AlphaFold stand-in is NOT

`afdb.prediction.P00000.cif` is **1CRN — crambin, an X-ray crystal structure**.
It carries an `_exptl` block, so GAWP classes it as measured, not computed.

That is fine for what this directory is for: it proves the AlphaFold DB
connector resolves, records its egress class and parses. **It is not a
predicted model**, and it cannot be used to verify STYLE.md §5's predicted
default — a file with an `exptl` block takes the measured path by definition,
so the check would pass for the wrong reason.

The predicted path is verified against `fixtures/cif/synth-pred.cif`, which is
synthetic, says so in its first line, and carries no `exptl` block. Neither
file is a real AlphaFold download; `alphafold.ebi.ac.uk` returns 403 to this
client and R7 forbids a test from reaching it.

This note exists because I read this fixture's NAME and briefly took it for a
prediction. A stand-in is honest while its limits are written down and
misleading the moment they are not.

## The UniProt entry is a TRIM OF A REAL RESPONSE, not a hand-made stand-in

`uniprot.entry.P07550.json` is different from the others in this directory and
the difference matters. It was recorded from `rest.uniprot.org` on 2026-11-29,
by accession, with Marc's explicit per-action consent (`BUILD.md` §6.6) — one
GET, nothing sent but the accession `P07550`.

The full response is 148 KB and 100 features. What is committed is 8 KB and
**one feature of each type**, plus a second glycosylation, disulphide and
binding site, because 2RH1 models one of each of those pairs and not the
other. The field names, the nesting and the values are the service's own and
were not typed from memory: `primaryAccession`, `uniProtkbId`,
`features[].type`, `features[].location.start.value` and its `modifier`,
`features[].description`, `features[].ligand.name`.

**Why that is worth the one request.** The alternative was to write the shape
from knowledge of the UniProtKB schema and test the parser against it. If a
field name had been wrong, the tests would have passed against my own mistake
and the panel would have shown no features against the real service — a
plausible wrong answer with a green suite behind it, which is the thing R2
exists to prevent and the thing the AlphaFold note above is a confession of.

P07550 rather than 1ATP's kinase because `fixtures/recorded/sifts.mappings.2rh1.json`
already maps 2RH1 chain A to it: the whole chain — SIFTS to accession,
accession to features, UniProt numbering to author numbering — runs offline
against committed files, which is R7.

## Pfam, KLIFS and GPCRdb — recorded 2026-11-29, same rule as UniProt

Marc authorised three more accession-keyed GETs, one per service, for the
same reason as the UniProt entry above: writing a parser from memory of a
schema gives a green suite over a wrong field name and an empty panel against
the live service.

| file | request | trimmed? |
|---|---|---|
| `pfam.entries.P07550.json` | `www.ebi.ac.uk/interpro/api/entry/pfam/protein/uniprot/P07550/` | no — 520 bytes whole |
| `klifs.structures.1atp.json` | `klifs.net/api/structures_pdb_list?pdb-codes=1atp` | no |
| `klifs.residues.5902.json` | `klifs.net/api/interactions_match_residues?structure_ID=5902` | no — all 85 positions |
| `gpcrdb.residues.adrb2_human.json` | `gpcrdb.org/services/residues/adrb2_human/` | **yes** — 413 residues to 72 |

**What the GPCRdb trim keeps and why.** The full reply is every residue of
the protein, 40 KB. What is committed is every residue of TM3 and TM6 — two
whole segments, so a parser that mis-handles a boundary shows — plus the
first and last residue of all fourteen other segments. Every branch runs on
real rows: numbered and unnumbered residues, helices and loops, N- and
C-terminus.

**Three facts about these services that the fixtures record.**

KLIFS is keyed by **PDB id**, not by accession, and it answers in **author
numbering already** — `Xray_position` is the number on the ruler, so the
SIFTS hop that UniProt and Pfam need does not apply and must not be applied.
It also costs TWO requests: the entry gives a `structure_ID`, and the pocket
mapping is keyed by that.

GPCRdb is keyed by its own protein name, which is the UniProt **entry name**
lowercased — `ADRB2_HUMAN` → `adrb2_human` — not the accession. Its
`sequence_number` IS the UniProt position, so that one does need the hop.

Pfam arrives through InterPro and a domain may be **discontinuous**: one
entry, several `fragments`, each with its own start and end. A parser that
reads `fragments[0]` alone would silently shorten every split domain.
