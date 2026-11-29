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
