# These eight pictures are older than the app — deferred, 2026-12-07

**Decided by Marc on 2026-12-07** (decision sheet of that date, logged in
`BUILD.md` §8): leave all eight and re-shoot at the next release. The
alternatives offered were re-shooting all eight himself with network, or
splitting the six that need no network to me while he did the two that do.

Without this file the only record of the staleness was that sheet, which is
not in the repository. `scripts/screenshots.sh` prints the first line of this
file before it uploads anything, so the set cannot be pushed to the store
without the staleness being said out loud.

## What was measured, not assumed, on 2026-12-07

Six of the eight shoot from committed fixtures, so each was re-shot to a
scratch name and compared with the shipped file, which was not touched:

| shipped asset | against the app of 2026-12-07 |
| --- | --- |
| `02-ligand` | differs |
| `03-contacts` | differs |
| `04-gpcr-helices` | differs |
| `05-surface` | differs |
| `07-duplex` | differs |
| `08-help` | differs |
| `01-kinase-motifs` | not checkable offline — the motifs are a KLIFS fetch |
| `06-predicted` | not checkable offline — a UniProt accession from AlphaFold |

All six that can be checked differ. The two that cannot were shot on the same
day by the same hand, and the chrome has moved under them since in the same
ways.

## Why not just re-shoot the six

Because a set of fourteen pictures from two different builds is worse than
eight from one, and because an offline re-shot of `01-kinase-motifs` is a
kinase screenshot **with no motifs in it** — which looks right, reads as a
product that does not do what the listing says, and is worse than a dated
picture that does.

## What re-shooting needs

    ./scripts/shots.sh            # all eight, from screenshots/scripts/*.gawp
    ./scripts/shot-check.sh       # refuses any size Apple will not accept
    ./scripts/screenshots.sh      # pushes the set; refuses a non-draft version

`01-kinase-motifs` needs the KLIFS connector reachable and `06-predicted`
needs AlphaFold; the other six run from `fixtures/`. Delete this file in the
same commit as the refreshed pictures.
