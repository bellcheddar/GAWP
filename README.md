# 🧬 GAWP

> **A molecular viewer you drive in plain English. PyMOL and ChimeraX, without the command language.**

![swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white) ![platform](https://img.shields.io/badge/macOS-26%2B-000000?logo=apple&logoColor=white) ![metal](https://img.shields.io/badge/renderer-Metal-1C244B) ![language](https://img.shields.io/badge/26%20verbs-plain%20English-467FF7) ![model](https://img.shields.io/badge/on--device-Apple%20Foundation%20Models-9b51e0?logo=apple&logoColor=white) ![network](https://img.shields.io/badge/egress-classified%20%C2%B7%20ledgered-00897B) ![tests](https://img.shields.io/badge/tests-2%2C065%20green-00897B) ![mmcif](https://img.shields.io/badge/reads-mmCIF%20%C2%B7%20BinaryCIF%20%C2%B7%20PDB-2C6D60) ![maps](https://img.shields.io/badge/maps-CCP4%20%C2%B7%20MRC%20%C2%B7%20MTZ-2C6D60) ![sources](https://img.shields.io/badge/sources-RCSB%20%C2%B7%20AlphaFold%20DB-1C244B) ![export](https://img.shields.io/badge/export-journal%20presets%20at%20300%20dpi-467FF7) [![licence](https://img.shields.io/badge/licence-MIT-6A6F68)](LICENSE) ![author](https://img.shields.io/badge/author-Marc%20C.%20Deller%2C%20D.Phil.-1C244B)

<table>
<tr>
<td>🌐 <b>Website</b></td><td><a href="https://marcdeller.com" target="_blank" rel="noopener noreferrer">marcdeller.com</a></td>
<td>✉️ <b>Contact</b></td><td><a href="mailto:marc@marcdeller.com">marc@marcdeller.com</a></td>
<td>🐙 <b>GitHub</b></td><td><a href="https://github.com/bellcheddar/GAWP" target="_blank" rel="noopener noreferrer">bellcheddar/GAWP</a></td>
</tr>
</table>

---

**Graphical Atomic Workbench for Proteins**

Why it matters: every molecular viewer in use today asks you to learn its own
command language, and the one you learn first is the one you stay with, because
nobody wants to relearn "hide everything, not polymer" in a second dialect.
GAWP's commands are English sentences: you type what you want to see, the
sentence is written into a script, and that script IS the figure, so the
picture in your paper can be regenerated from the file a year later by somebody
who has never used the program. It is useful for: making publication figures
you can reproduce and diff, pulling a ligand and its pocket out of a structure
to send to a chemist, asking a structure the twenty small questions a day that
usually mean a web search, and reading somebody else's figure by reading its
script.

```
show the protein as cartoon
colour the protein by chain
show the waters near the ligand as spheres
how many residues are in chain A
mutate residue 45 of chain A to alanine
export at 1200x900 as pdf
```

That is not a macro language wrapped around a viewer. It is the whole
interface: the menus type those sentences, clicking a residue types one, and
dragging the camera types one.

It is a real program rather than a demonstration: 26 verbs and
**2,140 tests green**, with 82 Phase 4 and 73 Phase 1–3 acceptance checks that
run the binary and read its output, including 16 that drive the real mouse
pointer at the real window.

---

## 🔧 How it fits together

<img src="docs/architecture.svg" alt="GAWP's architecture: what you type, the parser, the script that holds the state, what it reads, and what you see." width="100%">

| Stage | What happens | Where |
|---|---|---|
| **You type a sentence** | Or click, or drag: all three produce the same sentence | the app |
| **The parser reads it** | 26 verbs, a closed vocabulary, no model involved | `GAWPGrammar` |
| **The script holds the state** | One statement a line, nothing changes without one | `GAWPStyle` |
| **The data is read** | mmCIF, BinaryCIF, PDB, maps, trajectories | `GAWPData` |
| **The figure is drawn** | Metal: impostors, surfaces, path tracing on demand | `GAWPRender` |

**And when a sentence is not one GAWP knows**, it goes to Apple's on-device
Foundation model, which proposes a sentence in the grammar. The proposal is
checked by the real parser and **offered, never applied**: a model that guesses
a noun you did not say is the one failure this design exists to prevent.
Nothing is sent anywhere, because the model runs on your Mac.

---

## ✨ What it does

| | |
|---|---|
| **Open a structure** | From the PDB, from AlphaFold DB, or a local file. Drop it on the window, press ⌘O, or type `load 1ubq` |
| **Say what you want to see** | `show the ligand as sticks`, `colour the protein by B-factor`, `hide water`, `show only the binding site` |
| **Select by meaning** | `the hydrophobic residues`, `residues in contact with the ATP`, `the cofactor`, `the disulfides`, `waters within 4 Å of chain B` |
| **Ask questions** | `how many waters are near the ligand`, `measure the distance between the ATP and Lys72` |
| **Click a residue** | Its atoms appear; click again and they go. ⌘-click for several |
| **Mutate** | `mutate residue 45 of chain A to alanine`, built at measured geometry |
| **Write coordinates out** | `export the ligand as pdb` (or `cif`), to send to somebody |
| **Export a figure** | At a journal's preset: 300 dpi, vector where it can be, with the script inside the file |
| **Save the session** | ⌘S writes the script. Opening it brings the session back |
| **Undo** | ⌘Z removes the last line and replays the rest, which is exactly what undo means here |

---

## 🚀 Running it

Requires macOS 26 or later, Swift 6 and the full Xcode toolchain (swift-testing
macros need it; `scripts/ci.sh` sets `DEVELOPER_DIR` rather than changing
system state).

```bash
scripts/bundle.sh                 # build/GAWP.app, signed, sandboxed
open build/GAWP.app
```

Four ways in: **drop** a structure on the viewport, **⌘O**, double-click a
`.cif`, `.mmcif` or `.bcif` in the Finder, or type `load 1ubq`. An accession
is resolved from the bundle, then the cache, then the PDB or AlphaFold DB in
that order, so the reference structures open with the network off.

Drag orbits, ⇧-drag pans, the wheel or a pinch zooms. A click opens the residue
under it. ⌘E exports at the journal preset's pixel width rather than the
screen's, because a screen is about 110 dpi and a journal wants 300.

### Without a window

```bash
swift build -c release

.build/release/gawp-cli canon "h wat >5 of lig"
#   → hide water more than 5 Å from the ligand

.build/release/gawp-cli count 1atp.cif "the waters near the ligand"
#   → 8 waters in 2 chains (8 atoms)

.build/release/gawp-cli write 1atp.cif "the ligand" ligand.pdb
#   → wrote ligand.pdb — 31 atom(s) of 3070, pdb

.build/release/gawp-cli mutate 1crn.cif 22 A tryptophan
#   → PRO22 of chain A → TRP · chi -65°, 94° (the commonest rotamer)

.build/release/gawp-cli run figure3.gawp --export nature-single
#   → 89 mm · 300 dpi · 1051 px, white figure ground, hybrid vector/raster,
#     legible-type check, provenance regenerable

.build/release/gawp-cli fetch rcsb 1ubq            # through the audited path
.build/release/gawp-cli fetch rcsb 4hhb --air-gap  # refused, and logged
```

```bash
.build/release/gawp-cli run figure.gawp --export nature-single \
    --out check.png --simulate deuteranopia
#   → the figure as a red-green colour-blind reader sees it. About 8% of men
#     have red-green CVD. The file is a CHECK, not the figure, and says so.
```

### 🎨 Style sheets

A named, versioned look, so every panel in a paper matches:

```json
{ "id": "elora.house", "name": "Elora", "version": "1.0",
  "publisher": "Elora Therapeutics",
  "statements": ["show the protein as cartoon",
                 "colour the protein by chain"] }
```

Put it in `styles/`, then write `use the Elora style`. The sheet's statements
are printed as they are applied, and its name and version go into the figure's
provenance: two panels made six months apart under one name are not necessarily
the same look.

Four sheets ship with GAWP, one per stylisation stage, because a stage with one
style on it is an effect and four is an idiom:

| | `use the … style` | the stage under it |
|---|---|---|
| **Ink** | the pen | lightness as line density (`with hatching`) |
| **Press** | the press | lightness as dot area (`with halftone`) |
| **Cut** | paper | lightness in bands (`with flat colour`) |
| **Wash** | water | lightness softened (`with a wash`) |

All four re-express one quantity and **none of them touches colour**, so a
figure coloured by chain is still coloured by chain under any of them and its
legend still means what it says. A sheet may use `show`, `colour` and `label`
only: it changes how a figure looks and never what it shows, because a house
style that quietly hid waters would remove content from every figure in a paper
while looking like a choice about appearance.

---

## 📐 The three ideas that shape everything else

**1. The language is English that parses like code.** Every terminal is an
English word, so `show the protein as cartoon in light grey, 60% transparent`
is both what a user types and what the parser consumes. There is no separate
script syntax to learn, and a figure is a text file that diffs in git.

**2. The model proposes and the grammar disposes.** Canonical English parses
with no model at all. Anything else goes to the on-device Foundation model,
whose answer is checked by the real parser and offered for you to accept, so
the model chooses *what* and the grammar guarantees *that it is valid*. A vague
term like "the cofactor" is resolved against a published list and **frozen**
into the script with a stamp, never recalled from model weights.

**3. Nothing changes without a script line.** Every gesture, every panel, every
menu item compiles to a statement you can read, edit and re-run. There is no
invisible state, which is what makes a figure reproducible a year later, and
what makes undo exactly "remove the last line and replay the rest".

---

## 📋 Layout

| Path | What is in it |
|------|---------------|
| `Sources/GAWPGrammar` | Lexer, parser, canonicaliser, freeze machinery, decoding automaton |
| `Sources/GAWPData` | mmCIF/BinaryCIF reader, selection engine, mutation, connectors, egress ledger |
| `Sources/GAWPRender` | Analytic impostors, sparse SDF, progressive accumulation, path tracer |
| `Sources/GAWPStyle` | Materials, export, annotation ribbon, provenance, planner |
| `Sources/GAWPApp` | The macOS app: viewport, command layer, sequence panel, script margin |
| `Sources/GAWPMigrate` | `.pml` reader, for coming from PyMOL |
| `Sources/gawp-cli` | Headless driver for all of the above |
| `fixtures/` | Committed structures and scripts: tests never touch the network |

The specs are the source of truth and each carries its own decision log:
`GRAMMAR.md`, `RENDERER.md`, `STYLE.md`, `ANNOTATION.md`, `DATASOURCES.md`,
`SYMMETRY_MAPS.md`, `INTERFACE.md`. `BUILD.md` governs the build;
`BENCHMARKS.md` records every measurement, including the ones that went wrong.

---

## 🧪 Two things worth knowing before changing anything

**Tests never touch the network.** Fixtures are committed, and connector tests
run against recorded responses whose request-to-file mapping is derived from
the manifests, so a manifest that changed stops resolving instead of passing
against a stale table. The one live path, `gawp-cli fetch`, is a command, not a
test.

**Nothing leaves the machine without the ledger seeing it.** Egress is
classified (`local`, `accession`, `metadata`, `sequence`, `coordinates`),
standing consent for sequence or coordinates is dropped at construction rather
than trusted, and the User-Agent is fixed with no setter: your name, your
address and your file names never appear in an outbound request. A cache hit
logs `local` at 0 bytes; air-gap mode logs `blockedByAirGap` and exits
non-zero.

The app is sandboxed and carries `com.apple.security.network.client`, which is
a client entitlement and not a server one: GAWP can make requests and cannot
accept them. It reaches exactly four hosts, each named in `DATASOURCES.md`
with its licence, and it looks in the bundle and then the cache before it
reaches any of them, so a reference structure costs no request at all.

```bash
scripts/ci.sh                 # build, the whole suite, the acceptance checks
GAWP_SKIP_PERF=1 swift test   # skips the GPU timing tests, which need the GPU
```

---

## 📄 Licence

MIT. GAWP uses no proprietary code, so the source is open with no condition
beyond keeping the notice: see [LICENSE](LICENSE).

---

## 👤 Author

**Marc C. Deller, D.Phil.**  
Structural biologist & drug discovery scientist  

<table>
<tr>
<td>🌐</td><td><a href="https://marcdeller.com" target="_blank" rel="noopener noreferrer">marcdeller.com</a></td>
<td>✉️</td><td><a href="mailto:marc@marcdeller.com">marc@marcdeller.com</a></td>
<td>🐙</td><td><a href="https://github.com/bellcheddar/GAWP" target="_blank" rel="noopener noreferrer">github.com/bellcheddar/GAWP</a></td>
</tr>
</table>

<table>
<tr>
<td>🧪</td><td><a href="https://structural-biology.com" target="_blank" rel="noopener noreferrer">structural-biology.com</a></td>
<td>🚀</td><td><a href="https://mdeller.com" target="_blank" rel="noopener noreferrer">mdeller.com</a></td>
</tr>
</table>
