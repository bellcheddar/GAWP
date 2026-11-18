# Recorded PDB entries

106 public entries, fetched 2026-11-18 to make task 3.3's ~200k grounded pairs
reachable. Four single-chain fixtures could not supply that; these span enzymes,
kinases, GPCRs, proteases, nucleic acids, membrane proteins, metalloproteins,
antibodies, virus capsids and PETases.

Committed because `BUILD.md` R7 forbids tests from touching the network. All 106
parse through the real mmCIF reader.

## Two egress logs, and why there are two

| File | Written by | Entries |
|------|-----------|---------|
| `EGRESS.log` | the ad-hoc bash script that fetched these | **48 of 106** |
| `egress.jsonl` | `gawp-cli fetch`, through `EgressLedger` | every call |

**`EGRESS.log` is kept as evidence, not as a record to rely on.**

These fixtures were fetched before `gawp-cli fetch` existed — the project had
only `NoTransport`, so there was no audited path to use. The script wrote its
own plain-text log, which is exactly the "code path nobody audited" that
`ANNOTATION.md`-adjacent reasoning in task 4.18 warns about: *the absence of
entries in a ledger that sees everything, not the absence of a code path that
was never audited.*

And it failed in the way an ad-hoc log does. The script began with
`: > "$LEDGER"`, truncating on every invocation, so three batches of fetches
left only the last one's 48 entries. **It did not merely bypass the ledger; it
silently discarded 58 of its own records** — and nothing complained, because
nothing was checking.

`egress.jsonl` is the real thing: append-only, one JSON object per call, with
the egress class, the policy decision, the payload digest and a description that
names the public accession and nothing of the user's. A cache hit appears as
`local` at 0 bytes; an air-gapped attempt as `blockedByAirGap` at 0 bytes.

The lesson is recorded in `BENCHMARKS.md` under the same date. Re-fetching these
through the audited path would tidy the record and destroy the evidence, so it
has not been done.
