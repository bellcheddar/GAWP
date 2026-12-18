# GAWP Symmetry, Maps, Measurements & Locale — Specification v0.1

**GAWP** · Graphical Atomic Workbench for Proteins
Status: design draft · 2026-11-17 · Marc C. Deller
Closes `GRAMMAR.md` §13 open items 1, 3, 5 and 6
Companions: `GRAMMAR.md` · `RENDERER.md` · `ANNOTATION.md` · `STYLE.md`

---

# 1. Symmetry and assemblies

## 1.1 Three sources, one mechanism

| Source | From | Typical count |
|--------|------|---------------|
| **Biological assembly** | `pdbx_struct_assembly` + `pdbx_struct_oper_list` | 2–60 |
| **Crystallographic** | space group + cell → symops + lattice translations | unbounded |
| **Helical** | `pdbx_helical_symmetry` — rise and twist | unbounded |

All three reduce to **a list of 4×4 transforms attached to a structure**.
`RENDERER.md` §7 renders them as instanced draws, so a 2M-atom capsid is
35k atoms × 60 instances at the cost of one copy of geometry.

## 1.2 Instances are not a hierarchy level

`GRAMMAR.md` §7.6 caps hierarchy at two levels (group → structure → member).
**Instances are an orthogonal axis**, not a third level: a transform list on a
structure, carrying per-instance provenance —

```
identity | assembly op k | symop k + lattice translation (u,v,w) | helical op n
```

## 1.3 Grammar

```
show the biological assembly
show assembly 2                          # entries often declare several
show the symmetry mates within 5 Å
   -> 4 mates · symops 2,3 · translations (0,0,0),(1,0,0)      [frozen]
show the unit cell
show a 2×2×2 supercell
hide the symmetry mates
show 3 turns of the filament            # helical
select residues touching a symmetry mate
```

Symmetry expansion is deterministic from the file and needs no freeze.
**`symmetry mates within 5 Å` resolves to a specific operator-and-translation set,
and that freezes.**

### 1.3a Built — 2026-11-28

`show the symmetry mates` and `hide the symmetry mates` work, at a default
radius of 5 Å. What exists:

- `Structure.cell` and `.spaceGroupName`, read from `_cell` and
  `_symmetry.space_group_name_H-M`. All six cell items or none.
- `SpaceGroupTable`, generated from gemmi's IUCr tables by
  `scripts/make-spacegroup-table.py` and committed: **1184 group spellings,
  16,699 operators**. Tests read the Swift file, never gemmi, so R7 holds.
  Marc chose gemmi over a hand-written subset.
- `Symop`, parsing the xyz triplets, with translations kept as exact
  rationals — `1/3` as a Double, multiplied out by a 3-fold axis, drifts.
- `CrystalFrame`, fractional ↔ Cartesian in the PDB convention.
- `SymmetryExpander.mates`, returning `AssemblyInstance`s per §1.2, with
  per-instance provenance (`symop 2 + lattice (1,0,0)`), dropping an
  operator that maps the asymmetric unit onto itself.
- The renderer draws them through the instance path, and the camera frames
  them.

| | operators | mates within 5 Å |
|---|---|---|
| 1ATP | 4 | 8 |
| 1CRN | 2 | 10 |
| 1UBQ | 4 | 10 |

**Verified without a second copy of the table:** every one of the 1184
settings is closed under composition modulo lattice translations, and no
mate puts an atom within 1.8 Å of the asymmetric unit.

**The freeze is built**, in both binaries, because a figure's provenance
must not depend on which one drew it:

```
show the symmetry mates
   -> the symmetry mates = 8 mates · symops 2,3,4 · translations (0,0,-1),(0,0,0),… [2026-11-28]
```

Deterministic from the file, so why freeze it at all? Because the ATOMS can
move. `mutate` is the one verb that changes coordinates, and a figure
published with eight neighbours must not come back with seven because a
sidechain was replaced. The identity is excluded — a record claiming the
structure is its own neighbour would be wrong in every crystal figure's
provenance.

**NOT yet built, and both are small:**

- **Reading the freeze BACK on replay.** §6's rule is that the frozen
  binding is the authority, and the replay still recomputes. This is the
  same half of §6 that `V1_4.md` §4 records for every other frozen term, so
  it is one piece of work rather than a symmetry one.
- **The bare `within 5 Å` spelling.** The grammar has `within N Å of X` and
  no bare-radius filter, so the radius is the 5 Å default until that filter
  exists. `SceneState.symmetryRadius` already reads a radius when one is
  given.

**The assembly wins when both are asked for**, and says so rather than
silently composing: an assembly operator multiplied by a crystal operator
places a copy nowhere the file describes, and §1.1's three sources are a
list of transform sets rather than something to compose.

## 1.4 Default on load — DECIDED

PyMOL and ChimeraX show the file contents (the asymmetric unit). Mol* and the RCSB
viewer show assembly 1.

**GAWP defaults to assembly 1 and states the discrepancy in the badge:**

```
1abc · assembly 1 · 2 copies   (ASU contains 1 chain)
```

Rationale is model honesty: the most common silent figure error in the field is
publishing half a dimer because the ASU held one chain. Defaulting to the
biologically meaningful object **and naming the difference** fixes it. Switching is
one click and the choice is written into the script.

## 1.5 What symmetry is actually for

Not "show mates" as an end in itself. Two real daily questions:

| Question | Mechanism |
|----------|-----------|
| **Is this interface real?** | crystal contact vs biological interface, PISA-style — feeds `ANNOTATION.md` §7 |
| **Is my ligand on a special position or at a crystal contact?** | constant worry in fragment work, currently answered by generating mates and squinting |

The useful selector is contact-driven, and the filter term `a crystal contact`
(`ANNOTATION.md` §8) is exactly this.

---

# 2. Maps and volumes

## 2.1 The silent-wrong-map trap

`.map` / `.mrc` / CCP4 are straightforward. **MTZ is not** — it holds reflections,
so a map needs an FFT, which needs amplitude and phase columns. `FWT/PHWT` gives
2mFo-DFc; `DELFWT/PHDELWT` gives the difference map. Choose wrong and you are
looking at a different map with no indication.

**Auto-detect conventional PHENIX/REFMAC column names, state the choice, freeze it.**

```
load refine_001.mtz as the map
   -> FWT/PHWT → 2mFo-DFc, 1.9 Å, grid 0.3 Å                   [frozen]
```

## 2.2 Four decisions

| # | Decision | Rationale |
|---|----------|-----------|
| 1 | **Carve by default** | a whole map is visual fog; default to a carve radius around the selection or view |
| 2 | **Difference maps get signed, paired contours automatically** | detect Fo-Fc and set +3σ green / −3σ red symmetrically unasked — the most-used operation in ligand fitting, currently four commands |
| 3 | **Sigma and absolute both, explicitly** | crystallographers think in σ, cryo-EM in absolute. **State what σ is computed over** (whole map, by convention) because it changes the number and nobody says which they used |
| 4 | **Contour level is a uniform** (`RENDERER.md` §3) | dragging it is instant — the feature a Coot refugee notices in ten seconds |

```
show the difference map at 3 sigma
   -> +3σ green, −3σ red, carved 2 Å around the ligand
```

## 2.3 Further verbs

```
sharpen the map by −50 Å²
colour the map by local resolution
slice the map through ATP
show the map as mesh
show the map within 2 Å of ATP
```

Plus half-map comparison, FSC, and masks.

## 2.4 Where this closes a loop

Per-residue real-space correlation is computed from map plus model and **feeds the
density-support annotation layer** (`ANNOTATION.md` §7). That is what makes

```
select residues not well supported by density
```

work. Maps stop being a separate feature and become **the evidence base for model
honesty**.

## 2.5 Scope boundary — stated deliberately

**Interactive rebuilding is ISOLDE's defended territory and v1 does not fight it.**

Be excellent at *looking at* maps — instant contours, carving, difference maps,
density-support annotation — and leave real-space refinement alone until the core
is unarguable. Naming this boundary now prevents a year of effort aimed at
ChimeraX's strongest flank.

---

# 3. Measurement kinds

## 3.1 Catalogue

```
measure distance between CA of Lys72 and the ATP phosphate
measure the angle between X, Y and Z
measure the dihedral …
measure hydrogen bonds between ATP and the site
measure contacts between chain A and chain B
measure clashes in the mutant
measure the buried area between the mutant and wild type
measure RMSD between the open state and frame 1
measure the radius of gyration of the protein
measure the centre of mass of the ligand
```

## 3.2 Three rules

**① Every measurement is a named, frozen result** with a visual form.
`call that the catalytic distance` works, and results export as a table alongside
the figure.

**② H-bond criteria are explicit and frozen.** PyMOL, ChimeraX and PISA report
different H-bond counts for the same structure **because their cutoffs differ**,
and none of them state it.

```
measure hydrogen bonds between ATP and the site
   -> 4 bonds · donor–acceptor ≤ 3.5 Å, D–H···A ≥ 120°         [frozen]
```

Now two people get the same answer and a reviewer can see why.

**③ Clashes use validation conventions** — MolProbity-compatible overlap
thresholds — so GAWP's number matches the wwPDB report rather than being a fourth
opinion.

---

# 4. Locale and spelling

Both spellings always parse: `colour`/`color`, `grey`/`gray`,
`neighbour`/`neighbor`, `centre`/`center`.

The canonical form follows a **locale stamp written into the script header** at
creation:

```
# gawp 0.1 · locale en-GB
```

Default from system locale, overridable, and stamped so a script reads
**consistently** for whoever opens it rather than switching dialect mid-file.

---

# 5. Decision log

| Date | Decision |
|------|----------|
| 2026-12-18 | **THE TWO CALCULATORS ARE INTERNAL, because `ReachabilityTests` asked who else names them.** `CalculatedDensity` and `AlignmentDeviation` were written public, and the guard reported both as "public types no other module mentions — each is either dead or a feature nothing can reach". The first reading was that it had found a false positive, since the feature IS reached from the app and from the CLI. What it had found is that the reachable thing is `Structure.annotateRSCC`, `Structure.annotateRMSD`, `StructureSet.annotateRSCC` and `StructureSet.record`, and that is deliberate: §2.4's whole point is that the two front ends cannot compute real-space correlation two different ways, which a published calculator sitting beside them quietly undoes. Both types are internal now; the four `annotate*` methods are the module's surface for this, and nothing outside `GAWPData` names either calculator. |
| 2026-12-18 | **§2.4's WORKED EXAMPLE HAD NEVER RUN, and nothing anywhere said so.** `select residues not well supported by density` is this section's own example and task 4.6's acceptance criterion. It had a parser rule, a resolver, frozen criteria (`RSCC ≥ 0.80 over a 2.5 Å envelope, ≥30 points`), a deliberate three-state answer, a loud refusal and a passing test — and `SelectionEngine.densitySupport`, the one property that carries the data, was assigned in `DensitySupportWiringTests` and in **no line of `Sources/`**. So the sentence refused in the CLI and in the app, on every structure, with a message telling the user to load a map that loading a map did not change. The test passed because it assigned the property itself. Found on 2026-12-18 while building `colour by RSCC` for Marc's `props: build-four-drop-two`, which needed the same missing half: `DensitySupport.perResidue` takes `calculated:` as a parameter, and nothing in the repository could supply one. `CalculatedDensity` supplies it now — a real-space sum of Gaussians per atom, weighted by electron count and widened by B-factor — and the selection reads the structure's own RSCC, so the sentence and the colouring are two views of ONE correlation rather than two that could disagree. |
| 2026-11-17 | Symmetry from three sources reduces to one transform list per structure |
| 2026-11-17 | Instances are an orthogonal axis, not a third hierarchy level |
| 2026-11-17 | Default on load is **assembly 1**, with the ASU discrepancy stated in the badge |
| 2026-11-17 | Symmetry-mate *selections* freeze their operator/translation set |
| 2026-11-17 | MTZ amplitude/phase column choice auto-detected, stated and frozen |
| 2026-11-17 | Maps carve by default |
| 2026-11-17 | Difference maps get signed paired contours automatically |
| 2026-11-17 | σ computed over the whole map, by stated convention |
| 2026-11-17 | Per-residue RSCC feeds the model-honesty annotation layer |
| 2026-11-17 | v1 does not attempt interactive real-space rebuilding (ISOLDE's territory) |
| 2026-11-17 | Measurements are named, frozen results; H-bond criteria explicit and frozen |
| 2026-11-17 | Clash thresholds MolProbity-compatible |
| 2026-11-17 | Locale stamped in the script header; both spellings parse |
| 2026-11-21 | **A nucleic acid had no hydrogen-bond chemistry at all, and said so by answering zero.** `HBondChemistry`'s donor and acceptor tables were protein and water only, so `measure hydrogen bonds` on the Drew–Dickerson dodecamer — twelve Watson–Crick pairs, the most reproduced base-pairing geometry there is — reported **0 bonds**, under the frozen criteria it printed with full confidence. That is R2's prohibition exactly: zero is plausible, because a selection may truly have none, and nothing in the output distinguishes *none here* from *this molecule is not in my tables*. It is also the first measurement anyone makes on a duplex. The tables are now spelled per base — `DA`/`A`, `DG`/`G`, `DC`/`C`, `DT`/`T`, `DU`/`U` — rather than by atom name, because a bare name rule would make **adenine's N1 a donor** when it has no hydrogen and is the Watson–Crick acceptor, which is the over-counting §3's own header warns about one residue class earlier. Phosphate oxygens are listed under both `OP1`/`OP2` and `O1P`/`O2P`, since the PDB changed the spelling and both are in the archive. The criteria are unchanged, so invariant ② holds: 1BNA now reports 42 bonds, of which 32 are Watson–Crick across exactly 12 pairs — eight G·C of three bonds and four A·T of two. The three remaining base-to-base bonds join residues that are *adjacent in sequence*, which is guanine's 2-amino reaching the neighbouring pyrimidine's O2 across the minor groove of a CpG step; the guard asserts that too, because atom names alone cannot tell a pair from a neighbour and the bond count can. |
| 2026-12-05 | **§1.5'S TWO QUESTIONS CAN BE ASKED NOW, and the answer names its authority.** `a crystal contact` and `a biological interface` parsed as filter terms from the day the multi-word flags went in and were refused by the engine with *"needs data GAWP has not computed yet"* — accurate, and a description of a gap rather than of a missing feature: the operators, the cell and `SymmetryExpander.mates` had been there since 2026-11-28 and nothing asked them either question. Both now select, from ONE computation: the contacts against the generated mates, by GAWP's own van der Waals rule — heavy atoms, no water, vdW sum + 0.5 Å, `contacting`'s rule run the other way round — sorted by whether the deposited assembly also generates the copy that makes them. **Haemoglobin is why that sort matters**: 1HHO's α₂β₂ is generated by symop 7_555 (`y,x,-z`), so a selector that asked only "did a symop make it" would call the most-taught interface in structural biology a packing artefact. **AND THE OPERATOR IS PRINTED, NOT ONLY ITS INDEX.** This file's own `pdbx_struct_oper_list` calls that operation `7_555`; GAWP's index for it is 8, because `Symop.operators(ofSpaceGroup:)` orders P4₁2₁2 its own way. The index is frozen into figure records (§1.3, `GRAMMAR.md` §6) and cannot be renumbered, so the xyz triplet is printed beside it — `symop 8 (y,x,-z)` — and a reader looking the number up in the wrong table now has the operation in front of them instead. **AND IT IS NOT PISA.** This section and `ANNOTATION.md` §7 both say "PISA-style", meaning buried area and interaction energy; GAWP computes no energy here and reads the depositor's own assembly instead. That is an authority, not a measurement, so `gawp-cli select` prints it beside the counts — a deposition whose assembly is wrong is repeated here faithfully and visibly. A file with no cell or no space group is refused BY NAME, because an empty selection would read as "no residue touches a neighbour", which is a claim about a crystal the file does not describe. |
| 2026-12-12 | **THE APP HAD NEVER DRAWN DENSITY, AND THE GRAMMAR WAS NOT WHY.** Marc: *"'show electron density' currently doesn't work."* Three defects wore one symptom. **First**, `show the difference map` canonicalised to `show the map`: a modifier in front of a known noun was discarded rather than refused, so the two maps were one noun and decision 2 had nothing to key on. `the difference map` is now its own `Entity`, with `mfo-dfc`, `fo-fc`, `omit map`, `polder map` and `difference density` as its spellings. **Second**, no map could arrive except by hand: `openMap(at:)` was the only route, so the sentence answered *"asked for density and none is open"* — true, and useless. `Connectors.pdbeMaps` now fetches the deposited CCP4 for the open entry, **PDBe and not RCSB** because RCSB serves structure factors and `StructureFactors` says in its own header it has no FFT. **Third, and the one that mattered: `state.mapMesh` had exactly ONE consumer in the repository** — `ExecuteScript.swift` — so the mesh was built on every `show the map` in the app, handed back on the scene, and dropped. The CLI drew 782,892 triangles for 1ATP while the viewport drew nothing, which is why this looked like a parsing problem for as long as it did; opening a CCP4 by hand would have been just as blank. Found by tracing what the engine actually received (`mapShown=true map=loaded sigma=1.0`) rather than reasoning about the draw path, after three wrong fixes to caches and `onChange` ordering that each looked plausible. **AND §2.2 DECISION 1 WAS WRITTEN FOR THE PICTURE THIS PRODUCED.** The first build to draw anything contoured the whole asymmetric unit and buried the model in a white thicket — *"a whole map is visual fog"*, verbatim, four years of spec ahead of the screenshot. The default is now a 2 Å carve around every displayed atom, the radius §2.2's own worked example uses, overridden by `with N Å carve around <selection>`. Carved AFTER marching, never by culling bricks first: a brick clipped before the isosurface is traced ends in a cut face at the brick boundary, so the mesh would show the box it was culled with. **STILL OPAQUE IN THE VIEWPORT, and recorded rather than hidden.** The CLI and the export composite the contour at 45% as a second pass; the viewport cannot — it is a 120 Hz drawable path and the ribbon shader has no alpha — so the live contour shares the single ribbon slot the overlay surface already shares, opaque. A carved shell is legible where the whole map was not, but a ligand inside its density is not yet readable in the app the way it is in the exported figure. The fix is a blended map layer in the viewport pipeline, not a tweak. |

| 2026-12-13 | **Density is a mesh now, not a surface.** Marc: *"The electron density should be a fine mesh, not a surface, use pymol like defaults."* The carve to 2 Å stopped the map being a white thicket over the whole asymmetric unit; it did not stop it being opaque, because a solid isosurface hides the model inside it however tightly cropped — and the model is the thing you are looking at the density to judge. Drawn as a wireframe it is mostly holes, which is why `isomesh`, Coot and O all do it. Implementation: `MapIsosurface.wireIndices` turns the triangle list into unique edges, the map's vertices still ride in the ribbon's buffer, and a second index buffer joins them as lines. Its own pipeline (`mesh_vertex`/`mesh_fragment`), because the ribbon's fragment reads triangle corners from the index buffer for `ColourBoundary` and would read a triangle that is not there, and because a map must be **unlit**: shading a wireframe by the normals of a surface no longer drawn makes it brighten and dim as the camera moves, which reads as the density changing. PyMOL, Coot and O all draw map lines flat. **And the quad diagonals are dropped**: Surface Nets writes a quad as two triangles sharing a diagonal, so drawing all three edges of each triangle draws that diagonal too — half the lines in the picture, saying nothing the quad's four sides do not, and the single most visible difference from `isomesh`. Verified in the app at 1ATP: 2mFo-DFc blue at 1.0 σ and mFo-DFc green/red at ±3.0 σ, GPU 0.2 of 16.7 ms. |
