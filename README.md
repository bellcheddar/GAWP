# GAWP — Graphical Atomic Workbench for Proteins

A Swift-native macOS protein structure viewer, with a controlled natural
language for driving it and a small trained model that compiles English into
that language.

**Status:** all four `BUILD.md` phases complete. Over 1,800 tests green, plus
82 Phase 4 and 73 Phase 1–3 acceptance checks that run the binary and assert
against its output. Every `LLM.md` §6 gate passes. `BUILD.md` §6's G4 release
review is open and awaits sign-off.

This read **637 tests** for long enough to be wrong by nearly five hundred. A
number in a README is a claim like any other, and it was found by sweeping the
specs for assertive sentences and testing each — the same instrument that
caught two of `STYLE.md`'s own decision-log entries describing behaviour the
code did not have.

It is deliberately written as a floor rather than a figure. My first correction
said "1,111", which was wrong within the minute it took to add the test that
guards it — an exact count in prose is stale by construction, and the guard
checks the order of magnitude for the same reason.

---

## The three ideas that shape everything else

**1. The language is English that parses like code.** Every terminal is an
English word, so `show the protein as cartoon in light grey, 60% transparent`
is both what a user types and what the parser consumes. There is no separate
script syntax to learn, and a figure is a text file that diffs in git.

**2. The model is a compiler, not an oracle.** Canonical English parses with no
model at all. Freeform English is normalised by a 1.7B model whose output is
constrained by the real parser — so the model chooses *what*, and the grammar
guarantees *that it is valid*. A vague term like "the pocket" is resolved by a
tool lookup and **frozen** into the script with a version stamp, never recalled
from model weights.

**3. Nothing changes without a script line.** Every gesture, every panel, every
planner step compiles to a statement you can read, edit and re-run. There is no
invisible state, which is what makes a figure reproducible a year later.

---

## Layout

| Path | What is in it |
|------|---------------|
| `Sources/GAWPGrammar` | Lexer, parser, canonicaliser, freeze machinery, decoding automaton |
| `Sources/GAWPData` | mmCIF/BinaryCIF reader, selection engine, connectors, egress ledger |
| `Sources/GAWPRender` | Analytic impostors, sparse SDF, progressive accumulation, path tracer |
| `Sources/GAWPStyle` | Materials, export, annotation ribbon, provenance, planner |
| `Sources/GAWPMigrate` | `.pml` reader — PyMOL migration, and a corpus generator |
| `Sources/GAWPCorpus` | The four training-data generators and the sampler |
| `Sources/GAWPEval` | The seven §6 gate metrics |
| `Sources/gawp-cli` | Headless driver for all of the above |
| `ml/` | `uv`-managed Python: training, the constrained decoder, the eval harness |
| `fixtures/` | Committed structures and scripts — tests never touch the network |

The specs are the source of truth and each carries its own decision log:
`GRAMMAR.md`, `RENDERER.md`, `STYLE.md`, `ANNOTATION.md`, `DATASOURCES.md`,
`SYMMETRY_MAPS.md`, `INTERFACE.md`, `LLM.md`. `BUILD.md` governs the build;
`BENCHMARKS.md` records every measurement, including the ones that went wrong.

---

## Running it

Requires Swift 6 (built and tested on 6.4.2) and the full Xcode toolchain (swift-testing macros need it;
`scripts/ci.sh` sets `DEVELOPER_DIR` rather than changing system state).

```bash
scripts/ci.sh                              # build and the whole suite
swift build -c release

.build/release/gawp-cli canon "h wat >5 of lig"
#   → hide water more than 5 Å from the ligand

.build/release/gawp-cli run fixtures/figure3.gawp --export nature-single
#   → 89 mm · 300 dpi · 1051 px, white figure ground, hybrid vector/raster,
#     legible-type check, provenance regenerable

.build/release/gawp-cli fetch rcsb 1ubq     # through the audited egress path
.build/release/gawp-cli fetch rcsb 4hhb --air-gap   # refused, and logged

.build/release/gawp-cli plan "make a figure of the ATP site" > figure.gawp
#   → a stamped, reviewable script. Needs the planner checkpoint; nothing is
#     downloaded automatically, because an implicit fetch is unclassified egress.
```

```bash
.build/release/gawp-cli run figure.gawp --export nature-single \
    --out check.png --simulate deuteranopia
#   → the figure as a red-green colour-blind reader sees it. ~8% of men have
#     red-green CVD. The file is a CHECK, not the figure, and says so.
```

### Style sheets

A named, versioned look, so every panel in a paper matches:

```json
{ "id": "elora.house", "name": "Elora", "version": "1.0",
  "publisher": "Elora Therapeutics",
  "statements": ["show the protein as cartoon",
                 "colour the protein by chain"] }
```

Put it in `styles/`, then write `use the Elora style`. The sheet's statements
are printed as they are applied, and its name and version go into the figure's
provenance — two panels made six months apart under one name are not
necessarily the same look.

Four sheets ship with GAWP, one per stylisation stage, because a stage with
one style on it is an effect and four is an idiom:

| | `use the … style` | the stage under it |
|---|---|---|
| **Ink** | the pen | lightness as line density (`with hatching`) |
| **Press** | the press | lightness as dot area (`with halftone`) |
| **Cut** | paper | lightness in bands (`with flat colour`) |
| **Wash** | water | lightness softened (`with a wash`) |

**All four re-express one quantity and none of them touches colour**, so a
figure coloured by chain is still coloured by chain under any of them and its
legend still means what it says. Neither can a sheet move an atom, which is a
property of the form rather than a promise:

A sheet may use `show`, `colour` and `label` only. **It changes how a figure
looks and never what it shows**: a house style that quietly hid waters would
remove content from every figure in a paper while looking like a choice about
appearance.

`GAWP_SKIP_PERF=1` skips the GPU timing tests, which need the GPU to themselves.

### The app

```bash
scripts/bundle.sh                 # build/GAWP.app, signed, sandboxed
open build/GAWP.app
```

Four ways in. **Drop** a structure on the viewport, **⌘O**, double-click a
`.cif`, `.mmcif` or `.bcif` in the Finder — or, with no file to hand, **⌘K**
and `load 1ubq`: every reference structure ships inside the bundle, and the
empty canvas says how many.

A file opens the way `gawp-cli` opens it — cartoon, coloured by chain or N→C,
with the defaults written into the script as the lines you could have typed.
**The tool rail writes statements too**: clicking `cartoon` types
`show the protein as cartoon`, so there is nothing a button can do that the
script does not record.

**⌘E** exports at the journal preset's pixel width rather than the screen's,
because a screen is ~110 dpi and a journal wants 300 — on the figure's white
ground rather than the app's, with the legend drawn and the script embedded, so
a reviewer can regenerate it from the file.

Drag orbits, ⇧-drag pans, pinch zooms. A click selects the residue under it and
one line above the command bar names it, with the four verbs that act on it;
clicking the background clears it. That line is the only chrome that speaks: it
names a problem, an armed tool, what you are pointing at, the last answer, the
selection or the structure, in that order, and the one beneath reappears when
the one above it ends. The scale bar bottom right reads the camera, so it is
true at whatever zoom you are at.

It is sandboxed with no network entitlement, so it reads and writes only files
you picked yourself. `--open <accession>` loads one of the bundled structures
without the panel.

### The model

```bash
cd ml
./train/run_phase3_r5.sh                   # LoRA, logs to Weights & Biases
./train/ship.sh out/gawp_qwen3-1.7b_250k_r5   # fuse → 4-bit → gates on both
./eval/run_gates.sh <model>                # the seven gates, shipping decoder
```

Model artifacts follow the house convention `project_model_tokens_round`.
`ml/models/`, `ml/out/` and `ml/data/` are git-ignored — weights and corpora do
not belong in the repository.

---

## Two things worth knowing before changing anything

**Tests never touch the network.** `BUILD.md` R7. Fixtures are committed, and
connector tests run against recorded responses whose request→file mapping is
derived from the manifests, so a manifest that changed stops resolving instead
of passing against a stale table. The one live path, `gawp-cli fetch`, is a
command, not a test.

**Nothing leaves the machine without the ledger seeing it.** Egress is
classified (`local` · `accession` · `metadata` · `sequence` · `coordinates`),
standing consent for sequence or coordinates is dropped at construction rather
than trusted, and the User-Agent is fixed with no setter — the user's name,
email and file names never appear in an outbound request. A cache hit logs
`local` at 0 bytes; air-gap mode logs `blockedByAirGap` and exits non-zero. The
silence of the Network panel is only trustworthy because the ledger sees
everything, including the paths nobody thought to audit.
