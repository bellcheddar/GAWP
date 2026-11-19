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
