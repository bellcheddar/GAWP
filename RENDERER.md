# GAWP Renderer Architecture — Specification v0.1

**GAWP** · Graphical Atomic Workbench for Proteins
Status: design draft · 2026-11-17 · Marc C. Deller
Companions: `GRAMMAR.md` v0.1 · `INTERFACE.md` v0.1

---

## 0. Targets

| Requirement | Target |
|-------------|--------|
| Interactive frame rate | **120 Hz** (8.3 ms) on ProMotion |
| Scene size | **2M+ atoms** (virus capsid) without degradation |
| Surfaces | regenerate **during drag** — no spinner, ever |
| Publication render | path-traced, **under 1 second** |
| Trajectories | 10,000 frames scrubbed at 120 Hz, no I/O |
| Volumes | cryo-EM maps with **instant** contour-level changes |
| Concurrency | always-on ML models **without** stealing from the render loop |

---

## 1. Foundational decision — analytic primitives, no meshes

PyMOL and ChimeraX tessellate spheres into triangle meshes. At 2M atoms that is
100M+ triangles before a single bond is drawn, which is why both degrade badly on
large assemblies.

GAWP draws **one point primitive per atom** and solves the ray–sphere intersection
analytically in the fragment shader, writing true depth.

```
vertex   → emit screen-aligned quad sized by projected radius
fragment → solve |o + td − c|² = r² ; discard on miss ;
           write exact sphere depth + analytic normal
```

Same approach for bonds (ray–cylinder) and cartoons (swept quadratic ribbons).

### Consequences

- **Perfect spheres at any zoom.** No tessellation, no geometric LOD, ever.
- Memory is O(atoms), not O(triangles):
  `float3 pos + half radius + uint16 attr` ≈ **20 bytes/atom**.
  A 2M-atom capsid is **40 MB** of geometry.
- **Metal 3 ray tracing supports custom intersection functions**, so the path tracer
  consumes the *same* analytic spheres. One geometry representation, two renderers.
  This is what makes §2 possible.

---

## 2. Three tiers over one scene — the WYSIWYG fix

PyMOL's worst structural flaw: `ray` produces a different image from the viewport
you were composing in. You compose in one renderer and publish from another.

GAWP is **one renderer at three sample counts**.

| Tier | Trigger | Budget | Technique |
|------|---------|--------|-----------|
| **A · Interactive** | during drag | 8.3 ms | impostor raster + SSAO, dynamic resolution scale |
| **B · Settled** | camera stops | ~250 ms | progressive accumulation — true AO, soft shadows, DOF |
| **C · Publication** | on export | <1 s | Metal RT path trace + ANE/MPS denoise |

Tier B is the differentiator and nobody currently does it: the image visibly
**settles** over ~20 frames rather than showing a preview-quality placeholder.
Tier C is Tier B with more samples and a denoiser, over identical scene data.

**Dynamic resolution** during interaction (0.7× while dragging, full res when
settled) is standard in games, absent from every molecular viewer, nearly free,
and is most of how 120 Hz is held on a capsid.

**REVERSED ON 2026-12-02, and tier A's row above with it.** The paragraph is
kept because the reasoning still holds for the renderer it was written about.
A drag has path traced since 1.53, and 0.7× upscales a ONE-SAMPLE denoised
image: every silhouette stair-steps, and no denoiser mends that, because
aliasing is missing resolution rather than noise. Marc, having watched both:
*"Use full sharpened resolution while turning"*. So every tier renders every
pixel, `RenderTier.resolutionScale` is 1.0 throughout, and `--dragtest` fails
if a drag changes resolution at all. What a figure costs at full size is
measured rather than traded away; see the decision log.

---

## 3. Surfaces — an SDF you raymarch, not a mesh you wait for

"Regenerates during drag" is only achievable by never building a display mesh.

1. Compute a **sparse, bricked signed distance field** on the GPU — occupied space
   only, VDB-style.
2. **Raymarch the SDF** in a fragment shader. Probe radius, contour level and carve
   distance become **uniforms**.
3. Marching cubes runs **only on export**, when geometry is needed for a vector figure.

### Consequences

- Changing probe radius or carve distance is a uniform update — instant, animatable.
- Coarse bricks raymarch while fine bricks still compute: the surface appears
  immediately and sharpens.
- Hiding waters or changing a selection recomputes **only affected bricks**.

The same machinery serves cryo-EM maps: 3D texture, hardware trilinear filtering,
raymarched isosurface, **sigma level as a uniform**. Dragging a contour slider with
no lag is a small thing Coot and ChimeraX users notice within ten seconds.

---

## 4. Unified memory — the actual moat

What it buys, stated concretely, because this is the argument a Linux workstation
with a 24 GB card cannot answer.

A 50k-atom system at 10,000 frames, 16-bit fixed point relative to a per-frame
bounding box (0.01 Å precision across a 300 Å box needs 15 bits):

```
10,000 frames × 50,000 atoms × 3 axes × 2 bytes  =  3.0 GB
```

Resident. GPU-addressable. **Zero streaming.** Scrubbing the Timeline is a
buffer-offset change, giving 120 Hz scrubbing of a 3 GB trajectory with no I/O.

Parse mmCIF directly into `MTLStorageModeShared` and there is **no upload step
anywhere in the app**.

---

## 5. Compute placement

### The hard constraint

**ANE is only reachable through Core ML.** You cannot write a kernel for it, so ANE
work means *compiled Core ML models*, not general compute. Models containing
unsupported ops **silently fall back** to GPU or CPU, so placement must be verified
with `coremltools` and surfaced in app diagnostics rather than assumed.

| Target | Work | Rate |
|--------|------|------|
| **ANE** (Core ML) | pocket detection (3D CNN), map denoising, 3Di/fold embeddings, rotamer scoring, auto-framing, Whisper dictation | 1–30 Hz, async |
| **GPU compute** (MPSGraph/Metal) | SASA, contact maps, RMSD superposition, trajectory PCA, map FFTs, SDF generation | per-frame or background |
| **CPU** (Accelerate/simd) | parsing, topology, the English parser, small linear algebra | — |

ANE has its own execution path and does not contend for GPU shader cores, so
always-on models run **while** the renderer holds 120 Hz. They do share memory
bandwidth, which is the real budget to watch on large trajectories.

**Rule: no Core ML inference on the render thread, ever.** Results land in a
double-buffered slot and are consumed on a later frame.

---

## 6. Threading — the invariant behind "no spinner"

Three command queues — render (high priority), compute, blit — synchronised with
`MTLSharedEvent`, never CPU semaphores.

> **The render thread never blocks on anything. Any work that cannot finish inside
> the frame budget publishes to a double-buffered "latest ready" slot, and the
> renderer always draws the most recent complete result.**

This single invariant converts "fast renderer" into "never shows a spinner." It is
an architectural property rather than an optimisation, so it must be present from
the first commit.

---

## 7. Attributes on the GPU — where grammar meets renderer

Per-atom attribute arrays live GPU-side: B-factor, occupancy, pLDDT, PAE,
conservation, charge, RMSF, plus user-defined. Colour is computed **in-shader**
from a selected attribute and a ramp texture.

`colour the predictions by PAE` is therefore a **uniform swap**, not a re-upload —
instant, and trivially animatable between attributes.

### Two convergences that make grammar decisions free

| Grammar decision | Renderer implementation |
|------------------|------------------------|
| **Non-destructive alignment** (`GRAMMAR.md` §9) | a per-structure model matrix in the instance buffer — coordinates genuinely never touched |
| **Biological assemblies** (`GRAMMAR.md` open item 1) | instanced draws with per-instance 4×4 transforms; a 2M-atom capsid is 35k atoms × 60 instances |

---

## 8. Picking

GPU ID buffer: render atom indices into an `R32Uint` texture, read back one pixel.
Exact, scales to any atom count, one frame of latency. Lasso selection renders the
same ID buffer and tests the polygon on GPU.

Built early in the spine because `select` is the first grammar verb that needs the
renderer.

---

## 9. Frame budget at 120 Hz

8.3 ms, 2M-atom scene, M3 Ultra:

| Stage | Cost |
|-------|------|
| impostor raster, 2M atoms | ~1.5 ms |
| SSAO | ~1.0 ms |
| surface raymarch (when shown) | ~2.5 ms |
| volume raymarch (when shown) | ~2.0 ms |
| UI composite | ~0.5 ms |
| **headroom** | **~0.8 ms** |

Surfaces and volumes together do not fit at full quality. **Budget by exception:**
one heavy element at full quality at a time, everything else at interactive quality
until the camera settles.

---

## 10. What not to build

| Avoid | Why |
|-------|-----|
| A general scene graph | molecules are flat SoA arrays plus instance transforms; scene graphs solve a hierarchy problem that does not exist here and wreck cache behaviour at 2M atoms |
| SceneKit / RealityKit for the viewport | too opinionated, wrong performance profile; use Metal direct via `CAMetalLayer` |
| SwiftUI in the viewport | excellent for chrome, completely wrong for the render surface |
| Hand-rolled linear algebra | use `simd` and Accelerate |

---

## 11. Risks

| # | Risk | Mitigation |
|---|------|-----------|
| 1 | **Core ML opacity** — ANE cannot be properly profiled and models degrade silently | startup self-check reporting actual compute-unit placement, surfaced in diagnostics |
| 2 | **Custom intersection functions** in Metal RT are far less battle-tested than triangle paths | keep a tessellated path-tracer fallback behind a flag |
| 3 | **ProMotion variable refresh** with `CAMetalLayer` presentation | careful presentation scheduling; judder reads worse than a fixed 60 |
| 4 | **Metal-only means no Linux, ever** | accepted; the renderer is the component that could never be ported |

---

## 12. Build spine

```
impostor raster + mmCIF loader
  → picking (GPU ID buffer)
  → attribute colouring
  → SDF surfaces
  → tier B accumulation
  → volumes
  → trajectory buffers
  → path tracer
```

Picking lands third because `select` is the first grammar verb requiring the
renderer; Canvas and Script cannot be proven without it.

---

## 13. Decision log

| Date | Decision |
|------|----------|
| 2026-12-25 | **THE CAMERA WALK COULD NOT SEE WHAT WAS SELECTED, IN ALL THREE OF ITS CALLERS.** `ViewStatements.apply` takes a `spheres` closure so that resolving a noun stays out of a camera walk, and every caller built a `SelectionEngine(structure:)` of its own to answer it — `GAWPApp.applyCamera`, the CLI's script path, and the CLI's single-line path. **A fresh engine has nothing bound**, and *the selection* is a BOUND name: it is written by `binding(selectionTo:)` when a `select` executes, somewhere else entirely. So `look at the selection` — which ⌘J writes and ⌥⌘F's submit writes — framed nothing and left the camera where it was, in the app and in `gawp-cli` alike. Three copies of the same gap, which is what made it worth one object rather than three patches: `SelectionBinding` holds the engine, answers the noun questions, and rebinds on a `select` through a new per-statement hook on `apply` — called before the switch, so a `look at` sees the selects that precede it and not the ones that follow. **It rebinds on a `select` and nothing else**, keeping Marc's ruling of 2026-12-24: binding this word from the antecedent is what made `colour the selection in red` answer with whatever was last coloured, and a test holds a `colour` to leaving it alone. **Half of the defect was in the grammar** — `look at the selection` parsed as `literal("the selection")` rather than as a referent — so the two were inverted separately, and they fail differently: without the parser fix the walk says *look at the selection selects nothing*, without the binding it says *look at selection selects nothing*. See `GRAMMAR.md`. **The gate was green throughout**, because its ⌥⌘F check asserts the sentence is WRITTEN, not that the camera moved — the same shape as the open-edge count that read 0 with the arrow notch in the photograph. Found by looking at the app. **AND THE CONTROL THAT WAS MISSING IS NOW WRITTEN**: a test walks every camera sentence in `MenuCatalogue.all` through `apply` with a selection bound the way a reader pressing ⌘J would have had one, and fails on the walk's own words for a sentence that framed nothing — seven sentences, and reverting the parser fix names exactly one, *look at the selection*. Its first draft ran on 1BNA and reported four more, all of them honest: a DNA duplex has no ligand, so `look at the ligand` frames nothing there and a test reading that as a defect would have been measuring its fixture. It runs on 1ATP, which carries ATP, two metals and a peptide, so every noun the view menu names is present; and it counts what it checked, because a catalogue with no camera sentences would otherwise pass it in silence. |
| 2026-12-24 | **THE FILLED-RING FRAME WAS NOTCHED AT EVERY CORNER, AND THE ARROW GAP'S OWN LESSON NEARLY MISSED IT.** Marc, with a photograph of 1BNA: *"there are gaps where the bond corners join in the ring groups"*. `appendPlate` frames a filled base with one `appendStick` per ring edge, and `appendStick` is open at both ends under a comment saying *"the ends are hidden inside the sugar and the plate, so capping them would add triangles nobody can see"*. That is true of the glycosidic rung, whose ends are buried, and **false of the rim**, whose ends sit on the ring's OUTER corners in full view: two open tubes meeting at a hexagon's 120° interior angle leave a wedge of background at every vertex — nine per purine, on every base in a duplex. One comment covering two callers, where it was written for one. **It is the arrow-to-loop notch of the same day, one representation across**, and the fix is simpler because the tubes share an endpoint exactly: a sphere of the tube's own radius centred there meets both along their whole end circles, so the wedge closes by construction and not by fit. It also caps the two rungs, which converge on the glycosidic nitrogen — itself a ring vertex — at the same radius. **MEASURED AS A GAP, NOT A TOPOLOGY**, because the arrow fix had already been caught by this: an open-edge count there read 0 with the notch still in the photograph. The probe is the point a reader sees through — the outward bisector at a corner, one rim radius out — and the inversion is honest: remove the beads and a hexagon's corner reads **0.0966 Å** from any surface, half the rim radius, a nine-ring 0.0650 Å. A positive control checks the probe can tell a triangle from a decagon, since a blind metric would score every ring alike, and a fourth test holds the flat-rim block path bead-free — a sphere there would bulge past a 0.5 Å slab's own faces. **THE SOURCE SETTLES BOTH HALVES, AND IT WAS WORTH FETCHING.** Marc's item also said *"read the PyMOL code to see how it does DNA bases; our connectivity looks wrong"*, and the join above was first justified only geometrically. `RepCartoon.cpp` emits each rim edge as `shadercylinder2ndcolor(cgo, v_i[i], axis, ring_width_for_mode, 0x1f, …)` and `CGO.h` defines `cCylShaderCap1Flat` 0x01, `cCylShaderCap2Flat` 0x02, `cCylShaderCap1RoundBit` 0x04, `cCylShaderCap2RoundBit` 0x08, with `cCylShaderCap1Round` being flat|round — so **0x1f sets both caps and both round bits**. PyMOL's frame is round-capped at both ends of every edge; two hemispheres of equal radius at a shared vertex are a sphere, so the bead is the port rather than a repair invented for it. **The other half of the complaint is not a defect at all.** The same call site gives PyMOL's rung as `v_outer` — the 1/3 : 2/3 point on the phosphate chord — to `coord(bas)`, where `bas` is set only where the atom name matches exactly `N1` or `N9`, at `ladder_radius = ring_width * 3`. That is endpoint for endpoint and radius for radius what GAWP already draws, and PyMOL fills the ribose too, so a rung crossing it is PyMOL's own geometry. What GAWP was missing at that end was the cap, which the bead now supplies — the rungs converge on the glycosidic nitrogen, itself a ring vertex, at the same radius. So *"a rod overlapping bonds"* and the corner gaps were one defect with one fix, and the third of Marc's three — *"the selection halo has multiple lines"* — was already closed: a photograph of 1BNA at 1 Å shows one outline. |
| 2026-12-17 | **A CARTOON THAT IGNORED `hide` AND IGNORED `colour`, BECAUSE THE RIBBON TOOK THE BACKBONE NITROGEN'S COLOUR.** Found by rendering figures to look at them, not by a test. On 1HVR, `colour the protein in yellow` then `show residues within 5 angstroms of the ligand as sticks` drew yellow sticks threaded through BLUE β-strand arrows, and no `colour` statement could shift them; the blue also outlived `hide atoms`, and no legend explained it. **The renderer's own scene report had been printing the cause all along**: `element   residues within 5 Å of the ligand as sticks → 140 non-carbon atom(s) by element, carbons unchanged`. `show X as sticks` element-colours X implicitly, and `SceneRenderer` built its per-residue ribbon colour under the rule *"first atom of the residue wins; a residue is one colour"* — where the first atom of an amino acid is the backbone **N**, which element colouring paints CPK blue. Every symptom follows: blue because that is nitrogen's colour; only on residues a `show … as sticks` names, because only they are element-coloured; immune to `colour` because the element pass runs after the colour pass and overwrites the non-carbons; the sticks themselves unaffected because sticks are mostly carbon and carbons are what that pass leaves alone; surviving `hide atoms` because `show` puts those atoms back in the figure; and unkeyed because no colour STATEMENT produced it. **The fix takes the colour of the atom the ribbon actually follows.** `Ribbon` traces Cα for a peptide and P — or C4' at a terminal residue with no phosphate — for a nucleotide, so `RibbonResidueColour` ranks Cα > P > C4' > file order; slot 0 still means "keep looking", so a residue whose first atoms carry no colour is not stuck at the style default. Extracted to a pure function so the control is a test rather than a source match: nine tests, and restoring "first atom wins" fails six. Verified by rendering as well — blue arrows before, yellow after. **THREE WRONG EXPLANATIONS CAME FIRST, all plausible, all cheaper to read than to re-derive:** the slot-0 fallback (but `colours[]` is written for every atom by the colour statements); the `selectedResidue:` closure, whose comment reads "THE CARTOON SHOWS WHAT IS SELECTED" (but `selectedResidues` is filled only from an explicit `select`); and `sticks` being a polymer-group style (`Style.group` puts it in `.atomic`). Reading the instrument would have beaten all three. |
| 2026-12-11 | **MARC'S FOUR, ANSWERED IN THE WIZARD AND WORKED TO.** Three of the four changed nothing and that is the point of having asked: a choice I could have guessed is still a choice I had no standing to make. **The drag budgets stay exactly where they are** (`both`) -- and the other half of that choice turned out to be a no-op, because **the card I put in front of him was wrong.** It said every G2 drag budget was measured through a perspective camera. It was not. The gate runs the real app under `--dragtest`, the app's viewport is `Camera(isOrthographic: true)` at `GAWPApp.swift:10262` and `:10452`, and the threshold is not a camera measurement at all: `FrameBudget.current` is 70% of the PANEL's own frame, which is where 11.7 ms comes from on a 60 Hz display. What is genuinely perspective is the package tests and the history-reuse comparison -- the blotch bug -- and that was already recorded. There is no second row to add, and adding one labelled orthographic beside an identical one labelled perspective would be inventing a distinction. See `BENCHMARKS.md`. **`appCamera` stays in the gate** (`keep`), lengthening the longest stage, because the defect class it guards -- the harness measuring something the app does not do -- has cost this project twice and a test nobody runs is not a regression test. **The scroll stage stays unbudgeted** (`leave`): scrolling in honestly costs more as the figure fills the glass, a fixed rate there would fail on physics, and the numbers are on the record every run. That one was my own judgement call from 1.76 and the one I was least sure of; it now has an owner who is not me. The fourth is in `APPSTORE.md`. |
| 2026-12-10 | **A DRAGGED FRAME'S HISTORY IS LOOKED UP ALONG THE PIXEL'S OWN RAY. IN THE APP IT HAD NEVER BEEN FOUND AT ALL.** Marc, on 1.76: *"fix the dark blotches, they are more visible now, otherwise the ray tracing is looking better."* The working diagnosis was that the bounce is traced at one pixel in four while the view moves and the filter makes blobs of the sparse samples. **That was wrong, and what was wrong with it is the finding.** `TemporalReuse` finds a pixel's world point as the first hit's distance from the eye, laid along the line from the eye through the pixel. Every perspective ray is that line. Through an ORTHOGRAPHIC camera the rays are parallel and only the middle one is: a point ten angstroms off the axis lands about three off it, the previous frame is asked about a pixel a hundred away, the same-surface test refuses what is there, and the pixel starts again from this frame's sample. **The viewport's camera is orthographic (`Camera(isOrthographic: true)`) and every test of a dragged frame in the package builds a perspective one.** Measured on 1UBQ as the app opens it, dragged as `--dragtest` drags it: **1.0 samples of bounced light a pixel, 97.4% of pixels with exactly one**, where the perspective camera every budget was taken through reads 10.8 and 9.0%. So for as long as `TemporalReuse` has existed a dragged frame in the app has had no history of its bounced light: one quarter-rate sample, copied across its 2 x 2 block, through the spatial filter alone. That is the blotch, the period-two dot patches beside it and most of the boil. 1.75's row below ("carried sixteen frames") describes the test harness and not the app. `RayTracedTierC.coverage`, written for 1.76, already says the distance "along an orthographic [ray] is not [the distance along it], so it is solved for rather than assumed" and solves it (`along`); the same solution was never carried back to the file it was true of. **The fix is that solution, in `reproject`** — the pixel's ray from the near and far planes as the tracer builds it, and the point on it that far from the eye. Through a perspective camera it is the same point. `ImpostorRenderer.rayReprojection = false` is the lookup as it was. **Cost: none measurable** (medians within run-to-run on all three figures; see `BENCHMARKS.md`). Through the app's camera and gesture, old then new: the frame's error from converged 4.48 → 3.84 of 255 (cartoon), 6.69 → 3.60 (spheres), 8.03 → 6.10 (sticks); what changes frame to frame 5.44 → 3.80, 7.84 → 3.96, 9.58 → 6.97; bounced-light speckle away from edges 1.01 → 0.80, 0.93 → 0.68, 2.05 → 1.31; the blotch measure below, bounced light, 1.11 → 0.71, 2.86 → 0.95, 3.17 → 1.50. The settle takes the same time to the same picture, and its first step is smaller (5.21 → 3.76) because the frame the hand comes off is nearer. **Two things about measurement.** (1) `speckle` rates a blotchy frame as clean: it is the error less its own 3 x 3 mean, and a patch eight pixels across is its own 3 x 3 mean. `SmoothTracingTests.blotch` is the error averaged over 5 x 5 less the same over 33 x 33, counted only where the converged picture is itself flat at that scale; without that last condition it mostly measured where a shadow's edge sits. It covers 17% of a cartoon's interior and 2-3% of a spheres or sticks figure's, so on those two it is a thin sample. (2) `SmoothTracingTests.appCamera` drags through both cameras and both lookups and fails on the old one (6.1 samples a pixel perspective, 6.0 orthographic; 1.3 as it was). **Tried and not kept:** choosing which pixel of each 2 x 2 block bounces by a per-block hash rather than a fixed rotation, because a steady pan of a pixel a frame starves some surface points under the rotation (seen in the per-pixel counts) — no measurable change in error, speckle or blotch through either camera. **Measured and not affordable:** the bounce at every pixel, after the fix, takes the cartoon's error from 3.84 to 3.32 and its bounced-light blotch (first form of the measure) from 1.45 to 1.07, at four times the bounce rays; 1ATP has 1.2 ms of headroom. **NOT fixed:** a surface a turn has just uncovered has no history to find and is rebuilt at a sample every fourth frame (10% of a cartoon's pixels have one sample at any moment of the gesture, 30% four or fewer), so a soft unevenness follows a strand that has just passed in front of another; a small occluder's shadow in a moving frame is one lamp sample smoothed over half an angstrom and reads as a soft dark spot until the view rests (direct light, untouched here); and `aoRays`, a uniform that was declared, passed, packed and never read by the kernel, is deleted rather than wired — nothing called it with a value. |
| 2026-12-10 | **AN EDGE PIXEL IN A DRAGGED FRAME IS SHOWN AS WHAT THE EDGE COVERS OF IT, FROM RAYS SENT THAT FRAME — NOT FROM THE FRAMES BEFORE.** After the row below, what a dragged frame had left was at its edges: one centred ray a pixel, so a silhouette pixel was the figure or the ground and nothing between, with `MovingFrame`'s stair-blending over it. 32% of the default cartoon's pixels are within two of an edge, 70% of a sticks figure's; speckle over the whole figure read 2.59 of 255 against 0.88 away from edges. **Temporal antialiasing was built first and rejected on measurement**: a Halton-jittered primary ray, history reprojected by the nearest depth in 3 x 3, clamped to the neighbourhood, resampled Catmull-Rom. On the cartoon at half a degree a frame the edge pixels were 12.6 of 255 from the converged picture against 8.5 without it, and the whole frame 6.48 against 4.32. The reprojection was not at fault (its scale swept 0.8 to 1.4, best at 1.03). A one-dimensional model says why: an edge moving a pixel and a half a frame has its history resampled between pixels every frame, which widens it as fast as jitter narrows it, and a jittered frame is itself further from the truth than a centred one. Only a nearly still view gains, and that view is about to be accumulated anyway. **What is aliased at a silhouette is visibility, not shading** — the light on both sides is already in the neighbouring pixels. So `RayTracedTierC.coverage` finds the pixels whose four neighbours are not all on their own surface (hit against miss, or off the centre's tangent plane by more than 0.06 Å + 0.0015 x depth), sends four primary rays through each on a fixed rotated grid and four more where those disagree, and records for each ray which of the 3 x 3 neighbours' surfaces it landed on. `MovingFrame` shows the pixel as the mean of those neighbours' composed colours. No history, so nothing ghosts; a fixed pattern, so an edge moves only when the molecule does; primary rays alone, bounded to the depths the neighbours found. It fades with `edgeWeight` over the first sixteen rest samples exactly as the stair-blending does, and the settle from the seventeenth sample on is unchanged to the digit. **The design limit was GPU time on 1ATP**: eight rays through every listed pixel put its median at 12.0 ms against 11.7, and a ray here costs six nanoseconds because the kernel walks the scene itself. Group size, whole-tile dispatch and tile-ordered lists did not help; asking four neighbours rather than eight, short rays, and four-then-four did (10.5 ms). `coverageAA = false` is the 1.75 frame. NOT covered: an edge of a shadow or a crease on one surface (still the stair-blending alone), a feature thinner than a pixel that none of the nine centres met, and the light at an edge pixel, which is its neighbours' and as noisy as theirs. Numbers in `BENCHMARKS.md`. |
| 2026-12-10 | **A DRAGGED FRAME AND A SETTLED ONE ARE THE SAME ESTIMATOR, AND THE SHADOW IS SOFT IN BOTH.** Marc, on 1.74: *"im still seeing too much speckling and noise, and its taking too long to settle down after rotation, i want it removed, so it looks like smooth ray tracing throughout"*. Measured at 1280 x 960 on 1UBQ as the app opens it (`SmoothTracingTests`, which passes `moving: true` — no earlier test did, so every offline "moving frame" traced its bounce at every pixel where the app traces one in four). Four causes, in the order they cost: (1) **a moving frame's shadow ray went to the lamp's centre and a settled one's to a lamp 2.4° across**, so every shadow was hard and stair-stepped in motion and changed character on release; the direct light away from edges read 1.47 of 255 of speckle against a converged frame. (2) **The settle handed over between three different pictures** — the carried composite, the whole mean filtered at each doubling, and the bare mean at 256 — five visible steps of 6.7, 2.4, 1.8, 2.0 and 1.9 of 255, the last of which REMOVED the filter. (3) **The accumulator is a running mean in half floats and stops converging near 128 samples**: 1.72 from a float-summed reference at 129 samples, 3.07 at 257. The "converged" picture was further from the truth than the step before it. (4) A pixel a turn uncovered on a frame it did not bounce took its 2x2 neighbour's bounced light whatever surface that was on, at a silhouette the ground's, which is none: black flecks along every uncovered edge, kept as history. **Now** (`ImpostorRenderer.unifiedSettle`): the lamp is soft on every frame, with the sample pattern fixed to the screen while the view moves so it does not boil; `TemporalReuse` keeps the direct light, the bounced light and the shadow's SHARE of the direct light apart, reprojected in motion and as per-pixel running means at rest, in full floats; `Denoiser.live` filters the bounced light and the share only — never albedo, never the unshadowed light — with stops that narrow as each pixel's count grows, a depth stop that allows for the surface's slope, a world-space bound of 0.5 Å on the shadow (a penumbra is a width in angstroms: without it the filter spread an eight-pixel atom's shadow over the whole atom and `MotionFlickerTests` caught it), and no work at all on ground pixels; a pixel with no bounced light says so with a count of nought and is filled from its own surface. The settle is then one picture getting better: steps of 4.4, 1.1, 0.9, 0.7 and 0.4, error 4.79 → 2.57 → 2.01 → 1.56 → 1.21 → 1.03 and never rising. In motion the direct light away from edges reads 0.48 (was 1.47), the frame 4.32 from converged (was 5.87), and the GPU frame on 1UBQ fell from 8.6 to 5.5 ms median because four in five pixels are ground. **NOT DONE, and named:** a third of a cartoon's pixels are within two of an edge, and there the dragged frame is still one ray through the pixel's centre plus FXAA; whole-frame speckle is 2.59 against 3.00, and tracing the bounce at every pixel instead of one in four moves it to 2.57. What is left of the complaint in motion is aliasing of primary visibility, not noise, and no filter of this kind reaches it. §2 holds: the scene data is untouched. `BENCHMARKS.md` carries the numbers. |
| 2026-12-07 | **A SETTLE CROSSFADES FROM THE CARRIED COMPOSITE TO THE ACCUMULATED MEAN, instead of swapping one for the other in a single frame.** Marc: *"structure raytracing is still flickering and speckling after rotation"*. `tracedLiveFrame` showed the `MovingFrame` composite whole for the first fifteen samples and the accumulator's mean whole from the sixteenth, and **the two are not the same picture**: the composite is an exponential average with a sixteen-frame window, so it never converges, while the mean is a true 1/N average, which does. `MovingFrame.compose` now takes the mean and a weight and mixes at the end, after the edge blending, so the FXAA still runs on the moving picture rather than on the mixture. **The measurement is the point of this row.** `MotionFlickerTests` reads a figure WHILE it turns and must subtract the motion to do it; nothing read the frames AFTER the hand comes off, which is both the easier measurement — the camera is still, so a converged renderer changes nothing between frames and every change is flicker by definition, with no reference render and no tolerance — and the one the complaint is about. New `SettleFlickerTests` holds the camera still for 24 frames after an eight-frame drag. Ubiquitin as sticks, mean frame-to-frame change in luma of 255: **1.1 every frame to the thirteenth, 1.42 at the fourteenth — a 29% step with 30 pixels in a thousand moving by more than 16 of 255, with nothing on screen moving at all — then 0.1**. After: a falling curve, no step, under 2 pixels per thousand. At `blend == 0`, which is every frame of a drag, the arithmetic is bit-for-bit what it was, which is what leaves `MotionFlickerTests` untouched. |
| 2026-12-07 | **A β-STRAND'S ARROWHEAD TAPERS OVER A RESIDUE, not over whatever fraction of the run a residue happens to be.** Marc, with a screenshot: *"weird-looking artifacts for beta strands where the sheet is a thin line edge on"* — large facets, sharp notches and thin slivers. Isolated by rendering the same figure with and without arrows: they vanished with arrows off, which named `RibbonProfile.widthScale`. The taper `1.5 * (f - 0.85) / 0.15` was driven by `runFraction`, which takes only the few values `k / span` a strand's residue count produces; for a six-residue strand those are 0, 1/6 … 1, and **the only one inside the head is `f = 1`, where the scale is exactly zero** — so an ordinary strand got no flare at all and one ring of nothing, which is the sliver. `RibbonSample.arrowTail` counts residues to the end of the stretch as a continuous quantity, marked in a post-pass per segment, and the profile is sampled every `1/subdivisions` of a residue: the widest head ring is `1.5 * (1 - 1/8)` = 1.3125 and the tip is under 0.02 Å. **Three tests passed throughout and two of them could not have failed.** `arrowhead()` asked the pure function for `f = 0.86`, a value no strand produces. `perStrandFractions` asserted `max() > 0.8`, which is true of the collapse as well as of an arrow. `arrowWidens` asserted *nothing at all*, in two independent ways — its `runFraction` window 0.82–0.9 never matched, so the `if let ringIndex` body never ran, and its width helper still indexed `ring * 4 + k` from the four-corner era. All three are rewritten against real 1UBQ geometry and fail on the defect. |
| 2026-12-02 | **CHANGING THE GROUND THROWS AWAY THE ACCUMULATED PICTURE.** Marc: *"canvas not switch dark or light mode until i click on the screen"*. A settled traced figure is RE-PRESENTED rather than re-traced — `presentTraced` resolves what is already in the accumulator and spends no sample — and the ground is baked into those samples. So flipping the appearance repainted every panel in the window and left the canvas showing the old ground until something reset the accumulator, which a click on the molecule does. The raster path never showed it, because it clears with the ground on every frame: right for the renderer it was written for, and silently wrong from the day tracing became the default. `Engine.tracedGround` holds what the samples were traced against and the draw resets when it differs. |
| 2026-12-02 | **THE SELECTION OUTLINE: three separate faults, two fixed and one named.** Marc: *"pink selection halos not consistently showing on waters"*. (1) **Nothing drew it outside the app at all.** `ImpostorRenderer.render` applies the outline to an exported frame under a comment saying "the CLI and the app both come through here, so they cannot differ" — and they did: the APP writes the selection bitmask in `applySelection` and `SceneRenderer.build` never did, so `gawp-cli run … --export` produced 0 pink pixels in 1,687,500 with `select residue 170 of chain E` in the script. `build` writes `selectedAtoms` now. (2) **The edge rule was blind to small marks.** Mol\*'s central difference, `m(x+s) != m(x-s)`, says nothing about an object narrower than `2s`: at `edgeScale` 2 a mark of 1–2 pixels got NO outline and one of 3–4 got a ring with an unpainted core. Each neighbour is compared with the CENTRE now; above `2s` the two rules are identical (`wideMarksKeepTheirCentre`), below it the object paints solid, and `smallMarksAreOutlined` fails on the old rule. **Measured honestly: at a normal zoom this is worth 1.4%** — 11,448 halo pixels against 11,287 on 1ATP's 103 waters — because a water there is eighty pixels across, not three. (3) **What actually made it hard to see is thickness**, so `edgeScale` goes 2 → 3; inside-only drawing is what makes that safe. **STILL OPEN:** the outline is not drawn on a MOVING traced frame at all — `finishTraced` takes `outline: !pickIDsStale` and a drag never clears that flag, because the ids come from a raster pass the drag does not run. Fixing it means the tracer writing its own mask, which is a change to the trace kernel and is not in this build. |
| 2026-12-02 | **A DRAG RENDERS EVERY PIXEL, AND THE LINE THAT EXPLAINED WHY IT DID NOT IS GONE WITH THE MECHANISM.** Marc, on 1.56: *"remove text 'Turning at 17% resolution...'"* and *"Use full sharpened resolution while turning"*. This retires the rows of 2026-11-30 and 2026-12-01 below and reverses §2's dynamic resolution, which was written for a RASTERED drag where the upscale hides under hard edges. A traced drag upscales a one-sample denoised image and every silhouette stair-steps; no denoiser mends that, because aliasing is missing resolution rather than noise. So `RenderTier.resolutionScale` is 1.0 on every tier, `DragResolution`, `ImpostorRenderer.movingFrameSink`, `Engine.tracedDragScale` and `dragResolutionNotice` are deleted, `beginInteraction` sets one scale and nothing changes it, and `--dragtest` fails on ANY change of resolution while the button is held rather than on the second. **The trade is now visible instead of explained**: a figure that turns slower is something Marc can see and judge; a figure that went soft under his hand needed a caption in the corner to understand. **Measured, both fixtures at 2880 px, a six-second held drag:** 1UBQ 60.0 fps, 16.7 ms median interval, 18.0 p95, GPU 10.35 ms median; 1ATP (3,070 atoms, cartoon and sticks) 60.1 fps, 16.6 ms median, 17.5 p95, GPU 15.53 ms median — 93% of a 60 Hz frame and still inside it. 360 of 360 frames traced on both, 0 rastered, the drawable 2880 px wide throughout and 0 changes of resolution while the button was held. At 120 Hz 1ATP would not hold, and the honest answer then is that this machine is 60 Hz and the figure is sharp on it. |
| 2026-12-01 | **A TRACED DRAG PICKS ITS RESOLUTION FROM WHAT FULL SIZE WOULD COST, per pixel, and says when it has gone down.** Supersedes the mechanism in the 2026-11-30 row below; the budget (70% of the display's frame) stands. The rule compared the recent GPU time with the budget at whatever resolution was in force: down to 0.7× above it, back to full below 60% of it. 0.7× is 49% of the pixels, so any figure between 1.0 and 1.22 budgets at full size satisfies both and changes resolution every thirty frames; `DragResolutionTests` reproduces it (not seen on a fixture: 1UBQ is 0.92 budgets here, and over the line only when the machine is busy; 1ATP is between 1.6 and 1.9). The window was also every frame the GPU drew, including a settled figure being re-presented. `DragResolution` keeps milliseconds PER PIXEL over the last thirty frames that ran the moving pipeline (`ImpostorRenderer.movingFrameSink`) and asks one question at either size; full resolution returns only below 85% of the budget. `--dragtest` fails on more than one change of resolution while the button is held. And R2: a drag at 0.7× now says so in the viewport, with what full size costs and what the display allows, instead of being quietly softer. |
| 2026-12-01 | **THE FIRST SAMPLE OF A VIEW IS TRACED WITHOUT JITTER, ITS DIRECT LIGHT IS NOT FILTERED, AND A MOVING FRAME IS JUDGED BETWEEN FRAMES.** Marc, on 1.55: *"ray traced image noisy and 'sparkled' on rotation, i want it to look smooth and ray traced at all time"*. The reuse and the filter below were measured as one frame's error against a converged image, which cannot see a pixel that is slightly too bright in one frame and slightly too dark in the next. `MotionFlickerTests` measures what changes between frames instead, two ways: against the change a converged picture makes between the same two cameras, and with the camera rocked between two orientations so that every other frame is of THE SAME VIEW and any difference is the renderer's alone. Looked at as pictures, nearly all of it lay on silhouettes and on the edges of shadows. Cause: a moving frame is one sample, and the lens and the lamp were jittered, so an edge pixel was figure or ground, lit or dark, by a coin thrown again each frame; the à-trous filter then ran over the whole picture with its colour stop wide open at one sample, which flattened the shading without reaching the edges. Three changes. (1) `RayTracedTierC.trace(centred:)`: the first sample of a view goes through the pixel's centre and at the middle of the lamp, so the first hit and its direct light are exact and repeat. (2) `TemporalReuse` hands back the direct and the bounced light APART; only the bounced light is carried (sixteen frames, was six: it belongs to the surface and the molecule does not deform under a drag) and filtered, and `MovingFrame` adds the direct light back untouched. Direct light keeps no history across a move and all of it at rest. (3) `MovingFrame` blends the staircase one centred ray leaves on every silhouette (FXAA, nine taps, untouched where four neighbours agree). Measured on 1UBQ at 640×480, same-view difference in luma of 255, 1.55 then now: spheres 0.96 → 0.12, sticks 2.24 → 0.10, cartoon 0.57 → 0.03, surface 0.68 → 0.08; pixels per thousand differing by more than 16: 7.1 → 0.1, 21.7 → 0.4, 5.8 → 0.0, 5.3 → 0.0. Error against the converged image fell too (sticks 1.99 → 1.40, spheres 1.44 → 1.16), so it was not bought with blur. Cost on 1UBQ at 2880×1800: 10.7 ms a moving frame, was 10.5. **What is given up:** a moving frame's shadows are hard and its edges are FXAA's, and both become the settled figure's soft shadow and averaged edge over the sixteen frames after the camera stops; the hand-over at the sixteenth frame drops the edge blend, a slight sharpening about a quarter of a second after release. `tracedLiveFrame(split: false)` is the 1.55 frame, kept because the tests are the difference. |
| 2026-12-01 | **THE TRACED RIG IS SPENT ON DEPTH, and the measure that called the last one a success could not see depth.** Marc, on 1.53: *"looks like the old rastered version, flat and no depth"*. Tracing was running on every frame; the picture was flat. The camera-fixed rig of the row dated the same day below copied the rasteriser's sum, `amb + key·dKey + fill·dFill`, with a 30% ambient floor at every hit and an unshadowed fill, and three things followed: it summed to 1.7 on an open face, so highlights clipped; the fill and the floor reached a cavity exactly as they reached a face, leaving occlusion only 70% of the ambient to work on; and the key stood 30° off the line of sight, where a light hides its own shadows behind what casts them. **It was reported as fixed on MEAN luma, 23 to 118, which measures brightness.** The spread relative to the mean is what sees depth, and on 1ATP it had fallen: 0.55 to 0.70 in 1.52 (dark, orientation-dependent, but deep), 0.34 as a cartoon and 0.25 as a surface in 1.53, against 0.21 for the rasteriser. Now: the preset's three intensities are shares of one budget; the key keeps its share and is shadowed; the fill and the ambient are pooled into the sky, which only a bounce that escapes collects; a 12% floor of that pool keeps a deep pocket dark rather than black; the key rakes at 53° from the same side, (0.5, 0.7, 0.65) in view space; and an exposure of 1.45 puts an open, key-facing surface at about its own colour. So the two tiers now differ in how steeply the key falls and agree about which side it comes from and that it turns with the camera. Measured in real screenshots of 1ATP on the dark ground, luma of the chain's pixels, standard deviation over mean: cartoon 0.34 → 0.43 (and 0.41 turned 180°), surface 0.25 → 0.40; mean 119 → 89 and 139 → 102; 95th percentile 155 to 157, which is that colour's own brightness, where it had been 174 to 176 and clipped. Exposure was chosen by looking at 1.0, 1.35 and 1.6. `TracedDepthTests` asks the question directly: a sphere at the bottom of a well of sixteen others is 28 of 255 where the same sphere in the open is 202; under the 1.53 rig those were 97 and a clipped 255, and the test fails on it. **The tracer also marks a selected cartoon residue** as the ribbon shader does (10% lift away from its own luminance, 25% more at the rim, the unlit cyan glow at 1.35), reading the selection as the low bit of the packed pick id. |
| 2026-12-01 | **A LATER STATEMENT BEATS AN EARLIER `with shadows`: an obstacle stated after it rasters, one stated with it is refused.** `TracedFigure.obstacles` (the row below) refused every figure that had one, and the first figure it refused was one whose author never asked to trace anything: `load 1ubq`, `hide water`, `use the Ink style`. The loader opens every structure `as cartoon with shadows`; the sheet then restyles it `in toon`, and the CLI exited 1 on the gate's own stylisation figure. A default must never turn an explicit style into a failure. The default cannot be told from a request by who wrote it, since it is a line in the script on purpose and a saved script replays it like any other. It can be told by where it is: the default is written at the load, so whatever the author states comes after it. `TracedFigure.verdict` replays the script to the last statement that says `with shadows` and asks whether the obstacle was already stated there. If it was (the same statement, or an earlier one), the author asked for two things that cannot both be drawn and is refused by name, exit 1. If it came later, the figure is rastered with a notice naming what could not be traced, exit 0. The same holds for an author's own `with shadows` followed by a change of mind, which is how every other pair of statements reads. An obstacle only the built scene knows (instances, a map's mesh) is not attributed to a line and yields to raster. `--trace` on the command line is an insistence and still refuses. All five sheets in `styles/` run to exit 0: Ink and Press raster with the notice, Cut, Wash and Elora trace. |
| 2026-12-01 | **A TRACED FIGURE HAS ITS STICKS, and there is one gather of what a traced figure contains.** `RayTracedTierC.build` took spheres and a ribbon and no bonds, so every traced figure was drawn without them: `show the small molecules as sticks with shadows` on 1ATP printed `sticks 33 bonds` and drew ATP as 33 unconnected dots, in the viewport and in the export. Marc met it as a clicked residue opening as loose spheres. Bonds are now a third primitive structure of bounding boxes with an ANALYTIC ray-cylinder intersection function, the open cylinder the rasteriser's `cylinder_fragment` solves, so §1's "one geometry, two renderers" holds for sticks as it does for spheres; each half takes its own atom's colour. The cause was three copies of "what is in a figure": the app, the export and the tests each walked the scene for the tracer and none looked at `state.bonds`. `RayTracedTierC.build(from: SceneGPUState)` is now the one gather and all three call it. **And what tier C still cannot draw is refused by name rather than left out** (`TracedFigure.obstacles`), found by reading what the raster `draw` is handed and the tracer is not: a transparent selection (the tracer is opaque), more than one instance (an assembly or symmetry mates traced as one copy), a material other than matte, a density map, and in the viewport a second structure or an alignment. Each of those was being traced as the figure without the thing. `--dragtest 6` after: 1UBQ 59.6 fps, gpu 10.50 ms. |
| 2026-12-01 | **THE FIRST SIX SAMPLE DIMENSIONS ARE A LOW-DISCREPANCY SEQUENCE.** Pixel jitter, shadow ray and first bounce draw from Roberts' R6 sequence, rotated per pixel and per dimension and stepped in 32-bit fixed point so it does not lose its fraction at high sample counts; deeper bounces stay white noise. Successive samples at a pixel then cover the lens, the lamp and the hemisphere evenly, whether they are the accumulator's or the frames of a drag. Unfiltered error against a 512-sample WHITE reference, white → stratified: spheres 1.72 → 1.67 at 4 samples, 0.84 → 0.64 at 16, 0.40 → 0.33 at 64; cartoon 0.64 → 0.66, 0.32 → 0.24, 0.15 → 0.11. So a settling figure reaches a given quality in roughly 60% of the samples from sixteen up, and nothing at four. At 256 the white run is nearer (0.15 against 0.19), which is the reference sharing half its samples with it and not a bias: the stratified error falls monotonically. `RayTracedTierC.Sampler.white` is kept because the test of one is the difference from the other. |
| 2026-12-01 | **A MOVING TRACED FRAME REUSES THE ONE BEFORE IT (`TemporalReuse`), and each frame is seeded afresh.** Two findings. (1) The sampler was seeded with the accumulator's index, and a moving camera resets the accumulator, so every frame of a drag was sample zero and drew the same random numbers at the same pixels. Each live frame now takes its own seed; measured by putting the old seed back, that alone is worth 1.51 → 1.39 on the 0.5°/frame turn below and 1.17 → 1.13 on the pan, so it is real and small. (2) `Denoiser.swift` said there was "no motion to vector and no history to reproject"; a drag has traced since aa5dda0, and the only thing that moves is the camera, which is known exactly. The first hit's world point follows from the distance already in the guide, last frame's view-projection says where it was, and the history is taken tap by tap only where the previous frame recorded the same distance and albedo. **Direct and indirect light keep separate histories**, because the lamp is fixed to the camera: reusing whole pixels for six frames regardless measured WORSE than no reuse at one degree a frame (2.29 against 1.70), so the tracer hands over the first hit's direct light separately; the indirect keeps six frames at any speed and the direct keeps `round(1.5 / degrees per frame)`, down to none. Twelve frames of motion then the last frame against 256 samples, 1UBQ spheres at 640×480, alone → with reuse: still 1.60 → 1.08, 0.25°/frame 1.64 → 1.36, 0.5° 1.65 → 1.39, 1° 1.70 → 1.48, 3° 1.75 → 1.67, 6° 1.77 → 1.72; a pan 1.60 → 1.13; cartoon at 0.5° 0.65 → 0.60, surface 1.37 → 1.16. The reused image is shown until the accumulator's own mean has six samples, so releasing the mouse no longer drops the picture back to one. Cost on 1UBQ at 2880 px: gpu median 8.76 ms → 10.3 ms, still 59.9 fps. **Tried and rejected:** reusing the indirect light alone (safe at any speed, 3 to 6%: most of a one-sample frame's noise is in the shadowed key and the silhouettes); a single nearest history tap (no better than four validated ones and it bleeds the ground into edges). |
| 2026-12-01 | **THE DENOISER IS JUDGED AGAINST THE CONVERGED IMAGE, and by that measure it was making frames worse.** Its one test measured how much it reduced the difference between neighbouring pixels, which any blur satisfies. Against a 512-sample reference (1UBQ, 320×240, mean absolute error of 255) the à-trous filter left a frame FURTHER from the truth than it found it at every count the viewport filters at: spheres 3.36 → 3.94 at one sample, 1.72 → 3.66 at four, 1.20 → 3.54 at eight. A molecule defeats a normal stop and an albedo stop together, because it is hundreds of spheres of one colour: a lit atom and a shadowed one behind it agree in both, and four passes reach thirty pixels. Three changes, each measured: a DEPTH stop (0.4 Å along the ray, from the first hit's distance, now in the albedo guide's alpha); a COLOUR stop that narrows as 1/√samples and halves per pass, since a shadow's edge is in neither guide; and no filtering at all at or past eight samples (`denoiseBelow`, was sixteen), which also stops the EXPORT filtering its 64-sample mean (0.40 → 0.48 with the repaired filter, so it is skipped). After: spheres 3.36 → 2.58 at one sample, 2.41 → 2.04 at two, 1.72 → 1.61 at four; cartoon 1.31 → 1.12, 0.92 → 0.81, 0.64 → 0.60; surface 2.56 → 2.01, 1.87 → 1.63, 1.36 → 1.32. `DenoiseErrorTests` holds it to *filtered is nearer the reference than unfiltered*. |
| 2026-12-01 | **A MESHED SURFACE IS TRACED; the refusal was for a reason that had stopped being true.** `TracedFigure.untraceable` refused every surface, in the export and (since 2026-11-30) in the viewport, on the ground that a surface "is raymarched rather than built from triangles". Since 1a29705 the app's surface is a triangle mesh in `SceneGPUState.ribbon`, either as the whole buffer or appended to the polymer style's, and that buffer is what tier C builds its triangle structure from. So the surface on screen is now the surface traced, with the atoms beneath it hidden exactly as they are for the rasteriser. `SceneGPUState.surfaceInRibbon` is set where the triangles go in, not inferred from the style's name, and the rule asks it. **Still refused, by name, because each would still be a substitution:** a surface with no mesh in the buffer (the raymarched path, which the CLI's default `build` still takes) and a TRANSPARENT surface, since tier C's triangles are opaque. `--dragtest 6` on 1ATP as a surface over a cartoon: 336 of 336 frames traced, 56.0 fps. |
| 2026-12-01 | **THE TRACER'S LIGHT IS THE RASTERISER'S, AND IT IS FIXED TO THE CAMERA.** Marc, on 1.52: *"the lighting seems inconsistent and seems to change on rotation, light in some orientations and darker looking in others, but overall the scene is too dark."* Two causes, both in `RayTracedTierC`. (1) `trace` took `light: SIMD3(0.4, 0.8, 0.45)` and used it as a WORLD direction, while every raster shader lights in VIEW space (`kDir = (0.3, 0.5, 1.0)`), so the two tiers disagreed about where the lamp was and a traced figure turned underneath one bolted to the depositor's frame. (2) A bounce that left the molecule collected `background`, so the ambient light WAS the theme: white on a light ground, nothing on the dark one, where every face the key missed sat at the 12% floor. Now one rig: the tracer carries the rasteriser's key and fill directions into world space through the camera's orientation each frame, takes its intensities from the same `Lighting` preset (`amb + key·dKey + fill·dFill`, the key shadowed, the fill not), and a bounce that escapes collects the preset's ambient rather than the ground colour. The ground is what the eye sees behind the figure and no longer what lights it. An export goes through the same `trace`, so the figure and the viewport cannot differ. Screenshots of 1ATP at four quarter turns before and after are cited in `BENCHMARKS.md`. `gawp-cli run --lighting X` reaches the trace as well, which it did not: the flag was resolved after the traced branch had drawn. **Not done:** the rim light, which is behind the figure where a first hit never faces it. Measured on 1ATP as a cartoon on the dark ground at four quarter turns about y, mean luma of the chain's pixels: 22.7, 49.0, 49.2, 24.8 before; 118.4, 112.8, 115.6, 110.8 after. |
| 2026-12-07 | **NOTHING IN THE GATE HAD EVER DRAGGED A SURFACE, and the stage that claimed to measured a still camera.** `ci.sh`'s surface stage is introduced with TASK 4.1's acceptance — "surface visible DURING DRAG" — and runs `--frametest`, which renders a still camera by its own documentation; the drag stage beside it ran 1ubq and 1atp in their default styles. So the row above dated 2026-12-01, "336 of 336 frames traced, 56.0 fps" on 1ATP as a surface over a cartoon, was taken by hand and by nothing since. `--dragtest 6 --surface` works and always did: 1UBQ gives 359 frames in 6.0 s at 59.8, 59.8 and 59.7 fps across three runs, 359 of 359 path traced, frame interval 16.7 ms median against the display's own 16.7, and every drag criterion met — including the 95% of display rate the stage fails on. It is the drag loop's third case now. **And it shows what the budget line is not:** a GPU median of 19.58 ms against 11.7 while 59.8 fps is delivered and the interval sits on the display's own. Per-frame GPU time is not a frame-rate prediction. |
| 2026-12-07 | **THE FRAME REPORTS NAMED THE BUDGET THIS TABLE REPLACED, for a week.** The row above retired §2's flat 8.3 ms on 2026-11-30 in favour of 70% of the PANEL's own frame, and every frame report went on printing `(§2 budget 8.3 ms)` beside its median. On a 60 Hz panel that reads `8.56 ms median … (§2 budget 8.3 ms)` and looks over budget, when the budget in force is 11.7 ms and the frame is comfortably inside it — the number a reader compares against was a claim the spec had already withdrawn. The reports compute it now: `FrameBudget.sentence`, one copy, used by `--frametest` and by the drag report, printing `budget 11.7 ms — 70% of this 60 Hz panel's frame; §2's 8.3 ms is 1/120 s`. **The first version printed `7036263102520f this 60 Hz`**: the sentence carries a literal `%` and was interpolated INTO a `String(format:)`, where it was read as a conversion and ate an argument. It is appended now. **What `--frametest` enforces is unchanged** — an empty viewport, no frames, a sleeping display or no window, and nothing about time — so its surface stage sits at 31.73 ms against 11.7 and the gate is green. Frame TIME is gated on the path where it is felt instead: `--dragtest` fails on less than 95% of the display's rate. Left as it is rather than widened on the way past. |
| 2026-11-30 | **A TRACED DRAG RENDERS AT FULL RESOLUTION, and drops only when the panel says it must.** §2's 0.7× while dragging was written for a RASTERED drag, where the upscale hides under hard edges. A traced drag upscales a one-sample denoised image and every silhouette stair-steps — Marc's "not very smooth" — and no denoiser can mend it, because aliasing is missing resolution rather than noise. **And §2's 8.3 ms is 1/120 s**: spending that budget on a 60 Hz panel dropped 1ubq to 0.7× at 8.76 ms, half of the 16.7 ms the display actually had, handing back the jagged edges for nothing. The budget is now 70% of the PANEL's own frame — stricter than §2 at 120 Hz, honest at 60 — read from the last thirty frames mid-drag with hysteresis, since a scale that flips on one frame reallocates every float target and causes the stutter it is avoiding. 1ubq holds full resolution at 59.7 fps; 1atp as spheres falls back to 0.7× as designed, and still only reaches 29.9 fps. |
| 2026-11-17 | Analytic primitives throughout; no tessellated meshes for display |
| 2026-11-17 | One scene, three tiers (interactive / settled / publication) — viewport *is* the render |
| 2026-11-17 | Dynamic resolution scaling during interaction |
| 2026-11-17 | Surfaces as sparse bricked SDF, raymarched; marching cubes on export only |
| 2026-11-17 | Volumes raymarched from 3D texture; contour level is a uniform |
| 2026-11-17 | Trajectories 16-bit fixed point, fully resident in unified memory |
| 2026-11-17 | ANE via Core ML only, async, never on the render thread |
| 2026-11-17 | Render thread never blocks; latest-ready double buffering |
| 2026-11-17 | Attributes GPU-resident; colour computed in-shader from ramp texture |
| 2026-11-17 | GPU ID-buffer picking |
| 2026-11-17 | No scene graph, no SceneKit/RealityKit; SwiftUI for chrome only |
| 2026-11-20 | **A nucleic-acid cartoon fills the base rings; the backbone is a tube at PyMOL's `cartoon_tube_radius`.** `as cartoon` on DNA drew a bare backbone trace — the existing guard asserted 1BNA builds two segments, which it always did, and two bare wires is not a duplex figure. The bases are now drawn as PyMOL's `cartoon_ring_mode 3` does it: the ring's own atoms, in perimeter order, extruded into a plate, with a stick along the real glycosidic bond rather than to the ring's centroid. Nothing is idealised to a standard geometry, so a propeller-twisted or syn base is drawn as modelled. A first attempt fitted a rectangular slab to each ring's bounding box and was rejected on sight: a purine's outline has a notch where its two rings fuse, and squaring that away leaves a card floating near a wire. The backbone was separately wrong — DSSP assigns every nucleotide `coil`, so a duplex fell through to `cartoon_loop_radius` (0.2 Å) instead of `cartoon_tube_radius` (0.5), two and a half times too thin, which is why the strands read as wire. `RibbonSample` now carries `isNucleic` so the profile can tell the two polymers apart. |
| 2026-11-20 | **The camera orients before it frames, on every path, and frames on what the figure shows.** `Camera.orient` — the principal-axes rotation PyMOL's `orient` performs — existed, was tested, and was called from exactly one site: the one-shot `render` command. Every figure built through a *script* framed without ever rotating, so the view was whichever way the coordinates were deposited; for 1BNA that is straight down the helix axis, and the duplex drew as two concentric circles. Proved by rendering the same structure both ways. Framing also read `total = structure.atomCount` — every atom in the file, hidden or not — while claiming in its own comment to cover "what is actually visible", so `hide water` removed 80 atoms from the picture and the camera still backed off to cover them. It cannot read `visible` either: that array means "draw an atom impostor" and a cartoon clears it for its own backbone. The set is snapshot after the hides and before any style, the one point where it means what the camera needs. |
| 2026-11-20 | **A vector figure draws the style the script asked for.** `VectorExport.facets` takes a `style:` with a `.cartoon` default and the PDF path never passed one, so `show the protein as trace` rasterised as a 0.15 Å thread and printed as a full cartoon ribbon — 3,364 facets either way, measured on the same duplex. The exporter's own rule is that *"a figure whose vector and raster forms disagree is worse than one that only rasterises"*, and this was that disagreement, hidden behind a default argument. The scene now carries the style it built the ribbon with, and CI compares a cartoon export against a trace export of the same structure rather than checking either alone. |
| 2026-11-20 | **A figure is framed on its screen extents, including every atom's radius.** `frame(centre:radius:)` sets the view's half-height to the bounding-sphere radius, which is right for a sphere and wrong for a molecule — and worst immediately after `orient`, which turns the subject broadside by construction. Measured against PyMOL on 1UBQ at the same preset: PyMOL fills the canvas, GAWP sat at a little over half the frame width. The extents are now taken in the camera's own basis after orienting and both axes fitted, the horizontal through the aspect ratio. The radius is part of the extent rather than an afterthought: framed on atom centres, 1ATP as spheres clipped along two edges, and a solvent-excluded surface reaches a further 1.4 Å probe radius past the atoms it was built from. CI checks the pair — no ink on the border, and a floor on frame coverage — because a fill check alone passes a clipped figure and a border check alone passes an over-padded one. |
| 2026-11-21 | **A base is joined to its strand, and the join is PyMOL's, not a line between two atoms.** Marc: *"Nucleic acid bases should be connected to the strands, see how the other 3 packages do it and match the style options."* GAWP drew one stick per nucleotide, C1'→N9 — a real glycosidic bond, the right length, and **both of its ends off the backbone path**, which is splined through P. So every base floated beside its strand with a gap, and the figure read as plates scattered near a wire. `RepCartoon.cpp` starts its rung somewhere else entirely: `if(ring_mode) { scale3f(p5, 0.333333F, outer); scale3f(p3, 0.666667F, tmp); } else { scale3f(p3, 0.5F, outer); scale3f(p5, 0.5F, tmp); } add3f(tmp, outer, outer); v_outer = outer; subtract3f(bas, v_outer, axis);` — a point **on the phosphate-to-phosphate line**, which is the line the tube follows. The C1'→base stick PyMOL also draws is a *second* cylinder, drawn only when a ring is filled; GAWP had been drawing the second one and not the first. Two more things came out of reading the source rather than guessing: `cartoon_ring_finder` defaults to 1, whose condition is a ring containing `C4` **or `C4'`**, so PyMOL fills the **ribose** as well as the base — ChimeraX's `fill` says the same in words, "filled rings (base and ribose)" — and that ring is the physical bridge between backbone and base; and `cartoon_ring_width` is 0.125 **halved by the code itself**, so a filled ring is a 0.0625 half-thickness pane whose body comes from a rim cylinder at `ring_width * 3`, where GAWP had a uniform 0.20 plate. Matching the start point is necessary and not sufficient: PyMOL's point is on the straight chord while the tube follows a spline through it, so the rung is additionally projected onto the sampled path — the gap is then zero by construction rather than small by luck, and the figure's own report prints the widest gap it measured. |
| 2026-11-21 | **The base shape is a style option, because it is one in all three packages.** `with filled bases` (PyMOL `cartoon_ring_mode 3` + `ring_finder 1`, ChimeraX `nucleotides fill`), `with base blocks` (ChimeraX `slab shape box`, Mol\*'s nucleotide block), `with a base ladder` (PyMOL `ring_mode 0` + `ladder_mode 1`, ChimeraX `ladder`), `without bases` (PyMOL's two zeroes, ChimeraX `nucleotides atoms`). Filled is the default. The rectangular block is the shape Marc called "terrible" in November and it is back **as an option and not as the only answer** — squaring off a purine's notch is wrong when it is the only way to draw a base and right when a figure wants a clean read at thumbnail size, which is why two of the three packages ship it. `STYLE.md` §2's style set stays closed at fourteen: these are decorations, which is also how PyMOL and ChimeraX factor them. |
| 2026-11-21 | **`hide` reaches the cartoon, including `hide everything`.** The ribbon was narrowed to a residue set only under `restrictTo`/`excluding` — the transparency split's own narrowing — so a plain `hide` set atom visibility and the ribbon never read it. On 1BNA, `hide residues from 5 to 24` reported *"→ 407 atoms"* and still drew 178 samples and all 24 bases; `hide everything` reported *"→ 566 atoms"* and drew the whole duplex. This renderer's own comment two hundred lines earlier says a failed `hide` is the worst statement to drop in silence, *"there is nothing in the image to notice"* — and this one reported the right count before having no effect on the only thing in the picture. The fix reads **`inFigure`**, not `visible`: by the time the ribbon is built `visible` means "draw an atom impostor", and the surface pass has already cleared it for every atom underneath a surface, so reading it would delete the ribbon from a transparent-surface-over-cartoon figure. `inFigure` is the snapshot taken after the hides and before any style pass, which already existed for the camera and for the same reason. Found while photographing a close-up of the new base geometry — the hides in the test script did nothing and the count in the report gave it away. |
| 2026-11-21 | **A ladder spans the pair, which is what the word means.** `with a base ladder` drew one stub per nucleotide — PyMOL's behaviour, and ChimeraX's `stubs` — so a duplex asked for a ladder came out as two rows of rungs pointing at each other across a gap: Marc's complaint about the bases, one rung further along. ChimeraX's `ladder` draws a rod BETWEEN hydrogen-bonded residues, so pairing had to be real rather than assumed, and that turned out to be blocked on a defect of its own: `measure hydrogen bonds` answered **0** on a B-DNA duplex, because `HBondChemistry` was protein and water only. With the bases typed, a pair is **two or more bonds between two bases that are not sequence neighbours in the same chain** — both halves load-bearing, since one bond alone is a minor-groove contact and a neighbour is a neighbour however many bonds it makes. **Residue indices are global**, and an index-only neighbour test threw away the pair between the 3' end of chain A and the 5' end of chain B: 22 of 24 bases paired, with the one missing pair invisible in the figure unless counted. Each base draws its own half of the rod, meeting at the midpoint, so each half carries its own residue's colour — ChimeraX colours rungs "by the ring fill color of each residue", and one cylinder for the whole pair would make every rung in a `colour by chain` duplex claim to belong to chain A. The end point is **one function shared by the mesh and the PDF exporter**, because that exporter has already been caught twice taking a default the screen did not. |
| 2026-11-30 | **A drag traces, and a camera sentence rebuilds nothing.** §2's table gives tier A to the rasteriser; 1.50 let a traceable figure trace on the interactive tier and claimed it worked from a scripted `spin`, which never runs the gesture's path. Measured with a real held drag (`--dragtest 8`, 1UBQ): 10.2 fps, 3 of 82 frames traced, the scene rebuilt 80 times and the tracer 79. The cause was not the tier: a drag rewrites the sentence stating its turn every tenth of a degree, each rewrite is a `SceneState.revision`, and the canvas answered every revision with `SceneRenderer.build`, a new acceleration structure, a re-resolved selection and a raster frame for picking. Now a revision whose figure lines are unchanged (`Engine.figureChanged`) rebuilds nothing; the accumulator resets when the frame finds the camera moved, whatever moved it; the pick buffer is refreshed unpresented on the first still frame; and the sentence is re-applied to the camera when the gesture ends, not under the pointer. After: 59.8 fps, 479 of 479 traced, 16.7 ms p95 interval, 0 rebuilds, traced gpu 5.4 ms median at the 0.7× drag resolution. **Only measured on 660 atoms**; tier A stays raster for a figure the tracer refuses (surfaces), and the tier's 0.7× drop still costs one dropped frame at the press (30 ms worst). |
| 2026-12-07 | **A boundary between two colours draws one of them, and is refined until it stops looking like a mesh.** `RibbonOut.colourIndex` was an interpolated varying read as `palette.read(uint(...))`, so a triangle spanning a blue vertex and an orange one sampled every slot between them — and the table is twelve hues × five steps, not a ramp. Marc: *"weird-looking artifacts"*, 1.890% of the canvas on an impossible hue. Two answers were tried and rejected in front of him: `[[flat]]` (no rainbow, but the colour steps along mesh edges — *"heavy triangulation"*), then a vertex-stage lookup with the COLOUR interpolated (smooth, but orange and blue are near complementary so the blend is grey at the midpoint — *"still gray borders between the orange and blue"*, and grey is that legend's third category, so the border asserted neutral residues that do not exist). What stands: the fragment keeps the interpolated colour only as a reference and draws whichever of its own triangle's three vertex colours it is nearest, so no colour that no vertex holds is ever drawn; the tracer takes the largest barycentric weight, which is the same choice. |
| 2026-12-07 | **The triangles that straddle a colour change are split; the rest of the surface is not.** Snapping puts the boundary inside the triangle instead of on its edge, which halves the staircase without removing it: a vertex carries one slot, so the path can only be as fine as the 0.5 Å sampling. Making the whole surface finer would cost everywhere — 1ATP is 88k vertices at 0.5 Å and ~350k at 0.25 Å — for detail only the boundary can show. `InterleavedMesh` therefore splits a triangle into four only when its three vertices disagree, two levels deep, each midpoint taking its colour from the field at its own position. 1ATP went 88k → 177k vertices and 180k → 314k triangles, and the whole export still runs in 2.3 s. The work scales with the LENGTH of the boundary, not the area of the surface. |
| 2026-12-07 | **The excluded surface is an exact Euclidean transform, not a chamfer, because the error was 7.4% of every atom.** `SolventExcluded` swept 3×3×3 chamfer weights under a note saying the error was "far below the probe radius it is compared against" — but the distance *is* compared against the probe, so a few per cent of it lands as a few per cent of the probe in where the surface sits, and always outwards, since a chamfer path can never be shorter than the straight line. One carbon, whose excluded surface must be a 1.70 Å sphere, came back at 1.826 Å. Felzenszwalb–Huttenlocher instead: three separable lower-envelope passes, exact, still O(cells), and the same atom comes back at 1.770 Å. The remaining 0.07 Å is per-cell seeding of the solvent region, which is a different error and still open. No test caught the original because the only radius test in the file reads the raw field, which the chamfer never touched. |
| 2026-12-07 | **No smoothing pass on the surface mesh, and the reason is a measurement.** Marc asked for surfaces *"smoother and less bobbly"* and a Taubin pass is the obvious answer. On a single atom the mesh's own radial error is 0.0126 Å rms on a 0.4 Å grid; four passes gave 0.0111 Å and a slightly worse worst vertex. There was nothing to smooth, so the pass was removed rather than kept as a cost with no effect. Two incidental findings are recorded in `MarchingCubes` where they matter: the quads are emitted with inconsistent winding, which nothing had depended on because every normal comes from the field, so normals rebuilt from triangles point inward in patches; and the lumps that remain are the molecular surface itself, which is bumpy at the atomic scale because the molecule is. |
| 2026-12-07 | **The transform measures to a cell centre; the solvent starts before it, and that half-cell is subtracted rather than tuned away.** After the exact Euclidean transform a lone carbon's excluded surface still read 1.770 Å against the 1.70 Å it must be — the same +0.175 of a voxel at 0.6, 0.4, 0.3 and 0.2 Å sampling, which is what identified it as discretisation. Majority voxelisation (a cell is solvent if the boundary passes within half of it) overshoots to −0.40 of a voxel, and a constant between the two would be fitting a number until the measurement came out. Instead each pass carries the index of the solvent cell its distance came from, and the answer steps from that centre to the interface along the line joining them, by the amount the accessible field reports there: first order, exact where the boundary is flat across one cell. 1.719 Å, 1.1%, and ~0.045 of a voxel at every sampling. Marc chose on this day to leave the surface a true solvent-excluded one rather than smooth it further, so this is where it stops. |
| 2026-12-07 | **A SETTLING IMAGE IS SHOWN AT DOUBLINGS, NOT EVERY FRAME.** Marc reported shimmer after a rotation stops against three builds; twice I fixed something adjacent and he still saw it. Photographed this time: a 400 × 400 patch of 1UBQ captured seven times a second through a real release changes by a mean of 3.27 per pixel at 0.1 s, 0.46 at 1.0 s and **0.000 once settled**, with 27%, 6% and 0% of pixels moving more than 6/255. The settled image is perfectly still and the noise is already as low as it can be — the denoiser stops at eight samples because past that it was measured moving the image further from a 512-sample reference. What the eye is given is a few percent of pixels changing EVERY FRAME for a second and a half, and a moving noise pattern reads as crawling whatever its amplitude. So the samples are unchanged and only the showing is thinned: `RefinementSteps.shows(from:to:)` admits a new image when the count crosses a power of two, nine times over a convergence instead of about a hundred. **Skipping `cmd.present` between doublings was the first form of this and cost a fifth of the frame rate** — 1UBQ's surface fell from 59.1 to 54.6 fps with a 336 ms worst frame, because a drawable leaves the layer's pool of three whether or not it is presented and is only returned when the frame completes, so `nextDrawable` waits. Every frame is presented now and the composed image is kept and copied forward between doublings instead, with the copy confined to the settle because a moving camera resets every frame and could never show it again (55.9 fps at a 31.6 ms p95 with it on dragged frames, 57.5 at 19.1 without). Of the twenty captures after a release, seventeen used to differ from the one before and now eight do, with twelve pixel-identical; seventeen consecutive changing captures became five. Convergence is unchanged: 1.53 s on 1UBQ, 2.25 s on the surface against 2.14 s before. `--dragtest` reports the count of showings and fails above a dozen. |
| 2026-12-11 | **WHERE TWO COLOURS MEET ON A RIBBON, THE CHOICE IS MADE BY COLOUR AND NOT BY CORNER, and it is the choice that is antialiased.** Marc sent a strand whose colour boundary was a sawtooth. The tracer took the colour of the corner with the largest barycentric weight, which on a triangle with two corners alike swings the line a sixth of a ring step either side of the midline at any resolution; the rasteriser took the nearest candidate to the interpolated colour, which is the midline. Both comments said the tiers agreed and nothing had compared them: 6.69 pixels in a thousand differed through the app's camera, 0.29 now. Both now call `boundaryChoice` (`ColourBoundary`): weights summed by colour, larger sum wins. **No colour is interpolated** (attempt 2 stands rejected: orange and blue make the legend's grey); a jittered sample is hard and the settled picture is their average. Only a dragged frame's single centred sample is softened, by one pixel: the rasteriser from `dfdx/dfdy` of object position, the tracer in its `coverage` kernel from the rays of the two pixels beside it met with the hit triangle's plane, which is the same sum under either camera (hue error against 32 samples 204.6 to 27.9 orthographic, 202.4 to 35.5 perspective). The pixel is shown as 1 to 4 eighths of the neighbour across the line by `cover`; it is never shaded as a mixture, because the albedo guide is how the history and the filter tell surfaces apart (two builds found that out as dark dots and as a line hard in shadow). **And the width is not worked out in `trace`**, where it was first: that cost every figure up to 0.9 ms for code none of its pixels ran. Costs 0.2 to 0.3 ms of a dragged frame's median, one texel read in `coverageFind`. `boundaryAA` restores the old rule in both tiers. `ColourBoundaryTests`; BENCHMARKS.md 'where two colours meet on one ribbon'. |

| 2026-12-12 | **THE FACETS WERE THE NORMALS, AND THE JAGGED COLOURS ARE NOT FIXED.** Marc, with three screenshots: *"Surfaces still look messy, poor quality, and not smooth or consistent enough. I can see triangular facets and jagged transitions between colors … the goal is a better-quality, smooth surface like the attached chimerax.png."* Two complaints, two causes, and only one of them is now answered. **The facets.** `MarchingCubes` took its normal as a central difference of the field at `cell ± 1` — integer lattice points — while the Surface Nets vertex sits somewhere INSIDE that cell at `local`. Every vertex in a cell therefore received the same normal regardless of where in the cell it was, quantised to the voxel lattice: a flat-shaded cell wearing a smooth mesh, which is what a triangular facet is. `SparseSDF.sample(at:)` takes a continuous point, so the gradient is now taken AT the vertex, half a voxel each way; the lattice gradient remains the fallback for a brick boundary, where `sample` returns nil on one side and a one-sided difference is all there is. The shading is continuous in the figure now and no facet is visible on 1UBQ at 92,609 triangles. **The colour boundaries are still stepped, and two attempts measured worse or barely better.** Vertex colour is a palette INDEX per vertex, so a boundary can be no finer than a triangle edge; `refiningColourEdges` already subdivides mixed-colour triangles twice. A THIRD level moved the stepping index from **1.060 to 0.989 — 6.7% — for 60% more triangles** (92,609 → 148,403), which is the wrong curve to climb. Splitting each mixed edge by bisection at the point where `colourFor` changes, rather than at its midpoint, measured **1.164: worse than doing nothing**, because the colour sampled exactly AT a boundary is ambiguous and those vertices came out arbitrary. Both were reverted. **The metric needed its own positive control before any of that meant anything.** The first one counted horizontal colour crossings and reported 3566 against 3564 — blind, because a left-to-right scan counts one crossing per row whether the edge is straight or a staircase. Counting vertical crossings too gives the stepping index, and a synthetic straight edge scores 0.000 against a synthetic staircase's 1.440, so the number can tell the two apart before it is believed about a real surface. What remains is a colour channel that is an index at all: ChimeraX interpolates colour, not palette slots. |

| 2026-12-12 | **THE BLOTCHINESS WAS THE NORMALS AGAIN, ONE LAYER DOWN.** Marc, looking at the figure after the per-vertex gradient fix: *"surfaces … still look … too blotchy and not smooth"*, against ChimeraX. Taking the gradient at the vertex removed the FACETS and could not touch this. A solvent-excluded field is a Euclidean distance transform on a 0.5 Å grid: a distance transform is built from discrete steps, so its gradient carries the grid's own noise however finely it is sampled, and the result is a smooth SHAPE lit by a noisy normal field. That is what mottling inside one colour is. Averaging each normal over the vertices it shares a triangle with, two passes, drops the mottling index from **0.976 to 0.661** — the floor of a clean synthetic gradient, which measures 0.668, against a noisy one at 11.722. **GEOMETRY IS NOT TOUCHED.** Laplacian smoothing of the POSITIONS is the usual move and it shrinks the surface: a pocket closes by a fraction of an Ångström per pass, and a figure making a claim about a binding site would be making it about a smaller site. Only the normals are averaged, so the surface still passes exactly where the field put it. **AND THE METRIC'S FIRST CONTROLS WERE USELESS.** A straight edge and a staircase both scored 0.000 for mottling — they are flat colour, so they prove the number ignores flat regions and say nothing about whether it can see noise. A smooth luminance ramp against the same ramp with ±14 of noise separates 0.668 from 11.722, and only then does 0.976 → 0.661 mean anything. The gap left to ChimeraX is the colour boundary, which is an index per vertex and so can be no finer than a triangle edge. |

| 2026-12-13 | **Marc's ruling on the surface: it is the colour boundaries.** Asked in a wizard whether the rebuilt surface was good enough, or whether what he still sees is the colour boundaries, the lighting, or the shape, he chose the boundaries and the shader work with them. That settles what the two reverted experiments could not: the stepping index moved 1.060 → 0.989 for 60% more triangles at refinement level 3, and the wrong way (1.164) when I bisected at the colour change, because neither attacks the cause. A vertex carries a palette *slot*, an index, so a boundary cannot be finer than a triangle edge no matter how the surface is lit or how many triangles it has. The fix is to carry colour per vertex and let the rasteriser interpolate it, which is what ChimeraX does: the blend band is one triangle wide and reads as a clean line rather than a staircase. The warning in `InterleavedMesh.init` — that interpolating would "average two slots into a third" — is right about slots and is the reason the vertex must stop carrying one. Measured on the stepping index against the same 1UBQ baseline; the synthetic controls (straight 0.000, staircase 1.440) still bound it. |

| 2026-12-13 | **The surface does not need a new shader; it needs the one the ribbon already has.** Looking for where to interpolate surface colour, I found `RibbonOut.colour` and the note above it: the ribbon's colour boundaries are already antialiased, each vertex carrying candidate colours and the fragment mixing them by the share of the pixel each covers — a line one pixel soft, built on 2026-12-11 in answer to Marc's *"smooth jagged color transitions like this"*. The same report. The surface was never given it, so it still draws the hard quantised edge the ribbon stopped drawing a month ago. That note also records attempt 2, which blended across the whole triangle and drew a grey band half an ångström wide between orange and blue — which is precisely what naive per-vertex RGB interpolation would do to a surface, so the obvious reading of "interpolate colour instead of palette slots" is the one already tried and rejected here. Wire the ribbon's mechanism to the surface instead of inventing a second one; the stepping index (1UBQ baseline 1.060, controls 0.000 and 1.440) says whether it worked. |

| 2026-12-13 | **Correction to the row above, before anyone builds from it.** The ribbon's soft edge cannot simply be wired to the surface. `RibbonOut` carries one `float4 colour`; the softness is computed in the ribbon's *vertex* function from its ring topology — `dx`, `dy`, `inward` and `share` are all expressed in ring steps, and a surface mesh from marching cubes has no rings, no strips and no consistent neighbour direction. What transfers is the *principle* (all-or-nothing except within half a pixel of the line), not the code. For a surface the equivalent of "how far is this pixel from the boundary" is a screen-space derivative: carry the two candidate colours and a blend scalar that is 0 on one side of the change and 1 on the other, then let `fwidth` of that scalar set a transition exactly one pixel wide. That keeps the band pixel-sized at every zoom, which is the property attempt 2 lacked — its band was half an ångström wide, so it grew as you zoomed in. Vertex format, raster shader and the export path all have to agree, which is why this is a change and not a patch. |

| 2026-12-13 | **The surface vertex is 8 floats — x y z slot nx ny nz 0 — and the last one is padding.** Two designs were considered against it. (a) *Nothing new: derive the candidates from the interpolated slot.* Between vertex slots 17 and 18 the interpolated value crosses 17.5 at the boundary, and `fwidth` of it says how many slots a pixel is worth, so `smoothstep` around the crossing gives a one-pixel band with no format change at all. It fails on non-adjacent slots: a triangle spanning slot 17 and slot 40 interpolates through every hue between, which is exactly the 2026-12-07 rainbow (`RibbonOut.colour` attempt 1's predecessor), and the fragment cannot recover the two endpoints from the interpolated value alone. (b) *Carry both candidates and the blend.* Needs slot A, slot B and a scalar — three channels where one is spare — so the vertex goes to 10 floats and the vertex descriptor, the raster path and the export path all have to agree. (b) is the one to build; (a) is written down because it looks free and costs a regression Marc already reported once. |

| 2026-12-13 | **The surface has no vertex format of its own — it borrows the ribbon's.** I changed `InterleavedMesh` to 10 floats for the candidate-slot pair, built it clean, and only then followed the mesh to the GPU: `SceneRenderer` pours it straight into `RibbonMesh.upload(vertices:indices:)`, an 8-float buffer. Widening one side of a shared buffer does not crash; it reinterprets the other side at the wrong offset and draws geometry that still looks like geometry. Reverted to 8 before any of it shipped, with the finding kept at the constant. This reframes the whole change and makes it smaller: the colour boundary is the **ribbon's** format and shader, which the surface inherits for free — and that fragment already softens its own colour edges, which is why ribbons stopped stepping on 2026-12-11 and surfaces did not. The question to settle first is no longer "what shader does a surface need" but "why does the surface, drawn by the ribbon's shader, not get the ribbon's soft edge" — most likely because the per-vertex fields that path reads are never populated for a surface. Three rows of design above this one were written before I checked which buffer the mesh lands in; this is the row that was worth having first. |

| 2026-12-13 | **And the mismatched stride was caught, by a test that is not about strides.** Between reverting the width and reverting the packing I left the loop writing 10 floats into an 8-float buffer. Nothing crashed, the build was clean, and 2874 tests passed — the one that failed was *"a slow turn ends nearer the converged image with reuse than without"*, a ray-tracing convergence test, which noticed because garbage normals do not converge. Worth knowing which test guards this: the renderer's own geometry assertions did not, and neither did any surface test. After the packing was restored, 2875 pass. |

| 2026-12-13 | **Why the surface does not get the ribbon's soft edge: it is not on that path.** The ribbon packs `[x y z colour nx ny nz 0]` at `RibbonMesh.swift:196` and `:229` — byte-identical to the surface's eight floats, one palette slot, same unused eighth. A vertex carrying one slot cannot feed a fragment that mixes two candidates by pixel share, so the soft edge of `RibbonOut.colour` attempt 3 is fed from somewhere richer, and `RibbonMesh.upload(vertices:indices:)` — the entry `SceneRenderer` hands the surface to — is not it. This is the built-but-not-wired shape again, and the third time in two days: a fix landed on one path while the other callers kept the defect (see `fetch the electron density`, and the ramp list before it). **Next: find which buffer feeds the soft-edge fragment, and whether the surface can be handed to that entry instead of this one.** That is a wiring question, not a shader question, and it is the cheapest form this change has taken yet — three rows of increasingly elaborate design above this one are superseded by it. |

| 2026-12-13 | **Resolved: one shared buffer, widened once.** `RibbonMesh.upload` is the single entry for the ribbon, the surface and the map, and it hardcodes `verts.count / 8` of its own. There is no second, richer path: the ribbon's soft edge is computed from vertex ORDER, because its vertices are laid out in rings of `defaultSides`, so the shader can reach a neighbour by index arithmetic. A marching-cubes surface has no such order, which is why the ribbon stopped stepping and the surface did not, and why the mechanism genuinely does not transfer — the earlier correction was right for the wrong reason. **The plan, which all four rows above converge on:** widen the shared vertex to 10 — `x y z slotA nx ny nz slotB blend pad` — in `InterleavedMesh.floatsPerVertex`, in `upload`, and in the ribbon's own packing, where `slotB = slotA` and `blend = 1` leave it exactly as it is today. The surface fills the real pair by unwelding only its mixed-colour triangles (cost proportional to boundary length), and the fragment mixes the two by `smoothstep` over `fwidth(blend)`, which is one pixel wide at every zoom — the property attempt 2's half-ångström band lacked. The ray-tracing convergence test is the guard if a stride is missed. |

| 2026-12-13 | **`ColourBoundary.metal` already exists, and so does `ColourBoundaryTests`.** The widening above failed one test — *"the tracer and the rasteriser draw a boundary in the same place"*, in a suite called *"where two colours meet on one surface"* — which is how I learned that the surface's colour boundary is not unhandled at all: there is a dedicated shader include (`RibbonMesh.swift:697`) and a test suite holding the raster and traced paths to the same line. The ten-float change was reverted whole; nothing of it shipped. **Every design row above this one is suspect, because all of them assumed the mechanism was missing rather than present and imperfect.** Read `ColourBoundary.metal` and `ColourBoundaryTests` FIRST next time, measure what that mechanism actually does to the stepping index, and only then decide whether it needs widening or tuning. Four rows of plan written without reading the file that already does the job is the cost of not looking first. |

| 2026-12-13 | **And the soft edge is already live on the surface.** `boundaryChoice` takes three corner slots, barycentric weights and screen derivatives — no ring topology, so it is general to any triangle, and my earlier claim that it could not transfer was wrong. All three call sites (`RibbonMesh.swift:888`, `RayTracedTierC.swift:1373` and `:1799`) pass `soft: true`, and the surface is drawn by the ribbon's own pipeline. So the surface already gets a one-pixel-soft colour boundary on both the raster and traced paths. **That means the stepping Marc still sees has a cause none of today's rows guessed.** Candidates, in the order worth testing: the stepping index measures a PNG from the export path, which may not be either of these shaders; the softness is one pixel, so at 300 dpi a boundary that is geometrically a staircase still reads as a staircase with soft treads; and the triangle edges themselves, not the colour, may be what shows. Measure which, with the positive control the metric already has, before touching a shader. |

| 2026-12-13 | **Three metrics, two of them blind, and that is why five attempts measured nothing.** The stepping index used all session was `vertical ÷ horizontal` colour crossings, validated on a *vertical* straight line (0.000) against a *vertical* staircase (1.440). On a real surface, whose boundaries run at every angle, that ratio sits near 1.0 whether the boundary is smooth or jagged — it measures orientation, not smoothness. Second attempt, 4-neighbour perimeter against a majority-smoothed copy, is Manhattan length, which is invariant to staircasing: smooth curve 0.000, staircased curve 0.000. Third works and is validated three ways: **classify each pixel by HUE** (a category keeps its hue as it is shaded; quantising RGB makes every shading band a boundary and those outnumber the real edges several-fold), then count boundary pixels that disagree with a majority vote over a window wider than the steps. Smooth curve **0.031**, the same curve shaded **0.031** — shading no longer fools it — staircased curve **0.304**. |
| 2026-12-13 | **What the valid metric says.** 1UBQ surface, coloured by chemistry: no edge refinement **0.256**, `refiningColourEdges: 2` **0.244** for 82% more triangles, and smoothing the colour LABELS over triangle-sharing neighbours **0.244 — nothing**, so that attempt was reverted. The surface sits at 0.244 against a staircase at 0.304 and smooth at 0.031: it is a staircase. **The cause is the vertex lattice.** Surface Nets places one vertex per grid cell, so vertices sit on a regular 0.5 Å lattice; a boundary defined by per-vertex labels can only run between vertices, which is a staircase with 0.5 Å treads — about ten pixels at slide zoom, which is exactly what the screenshot shows. Refinement adds midpoints ON the original edges, so it quarters the tread and leaves the staircase. Nothing that assigns labels to vertices can do better. |
| 2026-12-13 | **So the ten-float design was right, and now there is evidence for it.** Give each vertex the two candidate slots and a signed scalar that is positive on one side of the category boundary and negative on the other. The scalar interpolates, so the fragment's zero crossing is a straight line at the exact boundary position INSIDE the triangle, not at a vertex — the staircase stops being representable. `fwidth` on the same scalar sets a one-pixel-wide transition at any zoom. The earlier revert stands as a fact about the buffer, not a verdict on the design: `RibbonMesh.upload` is shared by ribbon, surface and map, so all three widen together, with the ribbon writing `slotB = slotA` and `blend = 1`, which is the identity. Guard: the ray-tracing convergence test catches a stride mismatch. |

| 2026-12-13 | **The boundary is cut where it actually is, and the refinement that quartered triangles is deleted.** For every triangle whose corners disagree, six bisections on `colourFor` along each mixed edge find where the category really changes — a sixty-fourth of an edge — and two vertices go exactly there, one labelled each side, so the line needs no interpolation to land in the right place. Two-colour triangles only: three colours meet at a point rather than along a line, and a straight cut there would assert an adjacency the field does not have. **Jaggedness 0.244 → 0.212, with 60,106 triangles against 92,609 — better boundaries and 35% fewer triangles.** Adding the old quartering back on top gives 0.210 for 129,691 triangles, so it buys 1% for 116% and is gone; nothing passed its parameter, so it deleted cleanly. The remaining gap to the smooth control (0.031) is a real molecular surface's boundaries being genuinely intricate, not a staircase: by eye the sawtooth Marc could see is gone. `scripts/jaggedness.py` and its controls are checked in, so the next change to this is measured against the same three numbers. |
| 2026-12-13 | **`show the unit cell` drew twelve lines nobody could see, and finding out why found two larger defects.** The box was built from `UnitCell.corners` and `edges` and appended to the ribbon's line pipeline — the one the density mesh brought in this morning. It reached the GPU: 8 vertices, 24 indices, the draw call issued, `lineIndexCount == 24` read back at the draw site. The exported PNG was identical to the one without it, byte for byte, 0 of 1,687,500 pixels, on a white ground and a black one. Two wrong answers first: the palette slot (0 means "the style's default", so I gave it grey 55%) and the framing (1CRN's atoms span x −3…24 inside a 40.96 Å cell, so the box was never off-screen). The real cause: **`--export slide` is path traced, and the tracer knows only triangles.** Every line the rasteriser draws is absent from a traced figure. |
| 2026-12-13 | **The map had been composited as a SURFACE over a frame that already had the mesh in it.** Marc asked for "a fine mesh, not a surface, use pymol like defaults"; `SceneRenderer` was taught to draw a wireframe and the CLI's figure path was not, so `ExecuteScript` went on uploading the isosurface's triangles and blending them at 45% — **568,576 pixels** of translucent surface veiling the cartoon the density exists to justify, over the top of the correct mesh. Both pictures were rendered side by side before the change was kept. It survived because a density map is an obstacle to tracing (`TracedFigure.obstacles`), so a map figure falls back to raster, where the mesh does draw: the figure looked half right, and the half that was wrong was the half added last. |
| 2026-12-13 | **A mesh may be nothing but lines, and `appendLines` said otherwise.** It routed through `upload`, which returns false on an empty index list — correct for a cartoon, where no triangles means a failed build, and wrong for a wireframe layer, which has no triangles by design. Every caller is written `if appendLines(…) { … }`, so both new composites returned false and drew nothing, silently, with no error to see. This is why the cell box measured 0 pixels even after the composite existed. `appendLines` now builds the vertex buffer itself when there are no triangles, leaves `indices` nil, and the renderer's triangle draw is already guarded on `indexCount > 0`. |
| 2026-12-13 | **`colour the background black` was obeyed by the rasteriser and ignored by the tracer.** `renderTraced` has taken a `background` since tier C was written; `TracedFigure.render` never passed one, so it defaulted to white. The same script therefore produced a black figure when something stopped the trace and a white one when nothing did — which is how the pair that found it was built: identical scripts, one showing a density map (raster, black) and one not (traced, white). Threaded through both call sites, the CLI's and the app's. The app's export had the same defect: a dark viewport traced a white page, against §9's promise that the export is what the viewport shows. |
| 2026-12-13 | **The box was inside no frame, and the first fix reached two paths of three.** `show the unit cell` drew correctly and ran off all four edges of the window: every camera frames `visiblePoints`, which is atoms, and a 40.96 Å cell around a 27 Å protein does not fit in a frame chosen for the protein. The extent is now `SceneGPUState.framingPoints` — `visiblePoints` plus the drawn furniture — set LAST in `build`, after the surface's probe widening and the empty-scene fallback, either of which a copy taken earlier would have silently undone. `visiblePoints` stays the atoms because `Camera.orient` reads it to choose a view DIRECTION, and a cell is axis-aligned: orienting on it would spin the molecule to suit the crystal rather than the reader. The CLI and the app's two offscreen exports took it immediately; **the live viewport did not**, because it builds its own sphere list from `renderAttributes` in `Engine.fitVisible` and is the third path that frames the same picture. Photographed in the real window three times — to find it, to watch the first fix change nothing there, and to confirm the second. The scale bar went 5 Å to 10 Å, which is the camera actually pulling back. |
| 2026-12-13 | **The transparency split deleted the thing it was splitting, and the comment describing the defect sat four lines above the line that caused it.** `SceneRenderer.build` narrows the ribbon twice — once for the figure, and again under `restrictTo`/`excluding`, which only the transparency split passes. The first reads `inFigure` and carries a comment saying that reading `visible` here "would delete the cartoon from the commonest two-layer figure there is — a transparent surface over a ribbon". The second read `visible`. Under a surface `visible` is false for every atom beneath it, so the restricted ribbon kept no residues, the front layer of the split drew nothing, and `show the protein as cartoon` + `show the protein as surface, 50% transparent` on 1CRN exported a blank page carrying a legend and a scale bar: 99.76% ground colour, "0 pixels blended" printed under a scene report that said 21,136 surface vertices and 361 cartoon samples had been built. Task 2.13 is what it broke. Now 802,477 pixels blended. Found by widening the grammar — the sentence is one of the refused phrases in `language-coverage.sh` — and then LOOKING at the figure the newly-accepted sentence produced, which is the only reason it was found at all: every count in the report was right. |
| 2026-12-13 | **And it is still not task 2.13's picture.** The figure is a pale surface against the ground; the ribbon is not visible through it. Two mechanisms disagree: `SceneRenderer` bakes the surface into the ribbon's own mesh (`overlaySurface`, one buffer one draw, which is what makes it appear in the app at all), so the base frame already carries an OPAQUE surface over the cartoon — and the `surfaceOverModel` composite that exists to blend it at alpha then finds nothing nearer and reports 0 pixels. `TransparentFigure.compose` splits by SELECTION, and here the cartoon and the surface are the same selection in two styles, so the split cannot put one behind the other. Correct would be base = cartoon, layer = surface at alpha, which is a split by STYLE. Recorded rather than rammed through: the app cannot composite on the CPU, so changing where the surface is baked risks a transparent surface vanishing from the viewport, and that trade belongs in a decision, not in a patch. |

### 2026-12-13 — the pass that was written, tested, and never constructed

`TransparencyPass` implements weighted blended OIT (McGuire & Bavoil 2013).
`grep -rn "TransparencyPass(" Sources/ Tests/` returns five hits and every
one of them is in `TransparencyTests.swift`. Nothing in `Sources/` ever
built one. Task 2.13's acceptance criterion — "50% surface over cartoon
correct, not approximate" — was unmet by the only pass written to meet it,
and the gate was green because the pass's own tests pass.

It could not have been wired as it stood: `accumulate(_ layers:)` draws one
SCREEN-FILLING QUAD per layer. That is what makes order-independence
testable and what makes it useless for a surface, which is triangles. The
missing half was a geometry path — `mesh_oit_fragment` beside `mesh_vertex`
in `RibbonShaders`, and `accumulate(mesh:alpha:…)` beside the layer one,
rendering into the same two attachments with the same weight.

Three things then had to stop fighting over one surface:

1. `SceneRenderer` appended the surface to the polymer style's mesh, which
   IS the opaque pass. A transparent surface is now held in
   `state.transparentSurface` instead and never goes in there.
2. `ExecuteScript`'s `surfaceOverModel` composite drew it a second time.
3. `TransparentFigure.compose` splits by SELECTION, and a cartoon with a
   surface over it is one selection in two styles, so its front layer is
   the whole molecule. With the surface out of the opaque mesh it drew the
   atoms as spheres over the correct figure.

**And the defect that only a working transparent surface could reveal.**
The fix for §12.1's binding-site figure — sidechain sticks beside a cartoon
— hands visibility back to every non-polymer style's atoms. A surface is a
non-polymer style, so the atoms the surface branch had just hidden were
handed straight back, and every surface-over-cartoon figure has been
drawing the whole molecule in spheres inside the surface. Opaque, it was
behind a wall; at 50% it is the first thing you see. Measured, not guessed:
`surfaced=327 visible=0` at the hiding branch, and solid spheres in the
figure at 90% transparent, which is where the surface is faint enough that
what is underneath has to be something else.

Tests: order-independence for TRIANGLES (the same mesh submitted
back-to-front must resolve identically, with a positive control that
anything was drawn at all), the surface held out of the opaque mesh with an
opaque-surface control that it still rides along, and no visible atoms
under a surface with a positive control that sticks beside a cartoon still
show — that last control is the §12.1 figure, which this fix must not undo.

A note for the next person who edits a test here: `swift build` does not
compile the test targets, so a `#expect` comment built with `+` passes a
clean build and fails `test-fast.sh`. Two of mine did, again.

Open, and visible in the figure now: small axis-aligned facets scattered
over the surface, on the SDF grid. They were always in the mesh and an
opaque surface hid them. This is the "blotchy, not smooth" Marc reported on
2026-12-12, now measurable because you can see through to it.

### 2026-12-13 — the quad that belonged to no edge

The transparent surface, once it worked, showed small hard-edged patches a
few shades darker than the surface around them. Everything ruled out by
rendering: not the colour-boundary cut (they survive a one-colour figure),
not the multisample (they survive `--samples 1`), not the cartoon or the
depth buffer (they survive with nothing underneath), not duplicate
triangles (0 coincident), not separate islands (2 components, one of them
a genuine interior cavity).

What they were: **3,226 of 43,436 edges with more than two triangles on
them.** `MarchingCubes.mesh` is Surface Nets, and Surface Nets emits one
quad per lattice edge that CROSSES the isosurface. This emitted one per
group of four neighbouring cells that each had a vertex, and never tested
the edge at all. Four crossed cells sit around a non-crossing edge wherever
the surface folds back within a cell of itself — a pocket, a side chain
against a wall — and each got a quad bridging two sheets.

The file's own note said Surface Nets "has no ambiguous-case problem to get
subtly wrong", which is true of the algorithm and was not true of this
implementation of it.

Proof before the fix, not after: deleting exactly the triangles that touch
a seam edge replaced every patch with a HOLE of the same shape in the same
place. 7.4% → 0.1%, boundary edges 10 → 0, 2,118 fewer triangles, and the
opaque figure unchanged — it never showed the defect, because the bridges
are inside the surface.

`smoothingNormals` was the previous answer to Marc's "blotchy and not
smooth", and it could not have worked: the defect was geometry, not
shading. The normals are still worth having.

`Manifoldness` is reported by `gawp-cli` on export and is not computed in
the live path, where a contour drag rebuilds the surface inside §9's frame
budget.

### 2026-12-13 — and the viewport, which is where it was photographed

The exports drew the transparent surface correctly while the viewport drew
none at all. Three things were wrong in a row, each found by measuring and
none by reading:

1. **The pipelines were cached by nothing.** One accumulate pipeline and
   one resolve pipeline, built for whichever attachment formats arrived
   first. The viewport renders into `AccumulationPass.format` while it
   settles and into the drawable's own format when it does not, so one of
   the two was always wrong. Keyed by format now.
2. **The depth buffer was `dontCare`.** After the opaque encoder ends, its
   contents are undefined — nothing downstream had ever read depth. The
   transparency pass reads it, to keep a surface from showing through the
   cartoon in front of it, and an undefined buffer rejected every
   fragment. Stored now, and only when a transparent surface follows.
   Found from the app's own log: `transparent=true alpha=0.5 idx=102924`
   proved the mesh and the alpha were arriving, which left the pass
   itself, which left what it reads.
3. **The accumulation targets were `shared`.** 1ATP: 16.6 ms of 16.7 with
   shared, 14.8 with private, against an opaque control of 12.0.

The order matters as a lesson. The first two produced an identical
symptom — no surface, no error, nothing in any log — and the only way
through was to print what the live path actually held and work inward from
there.

### 2026-12-13 — the metric was wrong twice, and the figures caught it

Both faults made the surface look worse than it is, and both were found by
measuring a second structure and not believing the result.

**It welded by position.** Right for classic marching cubes, which emits a
vertex per cell EDGE; wrong for Surface Nets, which emits one per CELL and
shares it by index. Welding merged two cells whose vertices landed on the
same quantised point, and 1UBQ reported 1,300 edges with one triangle — a
surface full of holes, in a figure with none. Unwelded: 4.

**It measured the mesh after the colour cut.** The cut puts two vertices
at every colour boundary, one per side, deliberately. Measuring the drawn
mesh therefore measures the cut: 11,670 free edges on 1UBQ. The
measurement is taken on the mesher's output now, before the cut, carried
on `InterleavedMesh.manifoldness` and filled in only when the caller asks.
A test holds that line: a rainbow surface and a plain one must score the
same, with a control that the rainbow really does carry more vertices.

Corrected, both structures, unwelded, before the cut:

| | 1CRN before | after | 1UBQ before | after |
|---|---|---|---|---|
| seam edges | 3,226 (7.4%) | 58 (0.1%) | 5,309 (7.2%) | 88 (0.1%) |
| boundary edges | 10 | 0 | 28 | 4 |

The remaining 4 on 1UBQ are cells on a brick's outer face whose far
corners have no brick. An absent sample is now read as outside the surface
rather than as a reason to drop the cell, which closes them.

**And the white gap in the 1UBQ figure is not a hole.** Closing those four
and re-rendering left it unchanged, pixel for pixel: it is a genuine
opening through the molecule. A measurement that had been believed would
have sent the next person looking for a mesh defect that is not there.

### 2026-12-13 — the residues an interaction is to

Marc: *"interactions should show residues that bond by default."* A
`measure the interactions between the protein and the ligand` drew
thirty-eight dashed lines with their distances onto a cartoon — lines with
nothing nameable at the far end. PyMOL and PLIP's own figures both show the
partner sidechain.

`LoadDefaults.impliedLines(for:notOverwriting:)` emits `show sidechains
touching <partner> as sticks`, the selection the Pocket button already
submits. A LINE, not renderer state: it appears in the margin and the
provenance, it replays, and "unless instructed otherwise" costs nothing —
any `show` the author wrote about that partner suppresses it.

**There are two measure paths in the CLI**, a frozen script's and an
ordinary one's. Wiring only the first printed nothing and changed no pixel;
the figure is what said so. Both go through one local function now, and the
app's `recordMeasurements` calls the same shared function.

**And the sidechains came out flat chain-red.** The element pass that puts
blue on nitrogen and red on oxygen skipped any atom a colour scheme had
painted — and `colour the protein by chain` is a default on every structure
that loads, so the pass could only ever fire on ligands and waters. Colour
by chain is a claim about CARBONS: PyMOL's `util.cbc` and ChimeraX's `color
bychain` both leave heteroatoms their element colours, and Marc's own stick
rule says *"C=current, N=blue, O=red"*. Chain is treated as the identity
scheme it is; b-factor, rainbow and the rest are per-atom answers and still
keep every atom.

### 2026-12-13 — the shadow ray started below its own facet

A traced surface carried scattered black speckle and short dark dashes.
The shadow ray left along the SHADING normal, by a fixed 1e-3 Å. A mesh is
shaded with interpolated vertex normals so its facets do not show, and
`dot(n, L)` can be positive on that normal while the facet itself faces
away — the ray starts under its own facet, hits a neighbour, and the pixel
is black. 1e-3 Å is also two and a half orders of magnitude smaller than a
0.5 Å surface triangle.

The geometric normal was already computed a few lines above, as the
fallback for a degenerate vertex normal; it is now carried out of that
branch alongside the shading one, with the facet's longest edge. The ray
leaves along the geometric normal by 5% of that edge.

1,180 regions on 1UBQ stopped being dark, 1,167 of them under 50 px with a
median of ONE pixel; 39 regions totalling 53 px became dark. A thousand
one-pixel regions is acne. One or two large ones would have been a shadow
lifted off its caster, which is why the distribution is what gets reported
and not the total. See `BENCHMARKS.md` for the two metrics that could not
see any of this, one of which was counting the scale bar.

### 2026-12-13 — the line that replaced the default took the tracing with it

Marc, 2026-11-29: *"all structures should be raytraced as default on
load"*, and the sentence that asks for it is `with shadows` on the opening
`show` line — a LINE IN THE SCRIPT rather than a renderer setting, for the
three reasons recorded with that decision.

Suppression of an opening default is by verb and object. So anyone who
typed `show the protein as surface` replaced `show the protein as cartoon
with shadows` whole, and the tracing went with it: no tier C, and a flat,
lifeless figure. **That is the surface Marc said looked nothing like
ChimeraX.** The same surface with `with shadows` traces, and the lobes
read as solid.

The author's style is theirs. A decoration they never mentioned is still
the default's to give, so `OpeningLook` now carries a `graft` — the
decorations the suppressed line held that the author's own line does not —
and `without shadows`, or `with shadows` said by hand, takes it back.

**Three paths apply the opening defaults** — the live session, the app's
snapshot, and the CLI — and all three read the same `OpeningLook`. All
three graft. The live one is the only one a person looks at.

### 2026-12-13 — the same graft, three paths, two of them wrong first

The CLI amends the author's statement before applying it, and never
rewrites their `.gawp`. Getting the app to the same place took two wrong
versions, and each was wrong in a way the figure could not show:

1. **Emitted beside the line.** The graft went out as a default of its
   own, so the journal read `show the protein as surface with shadows` on
   line 3 and the author's own `show the protein as surface` on line 4.
   The figure was right and the record disagreed with it.
2. **Amended at submit.** Held until the author's line arrived — and
   never fired once. The opening look is deferred until the load is in
   the journal, and an opened `.gawp` has run all of its statements by
   then. It compiled, it was dead, and the only thing that said so was
   the app's own log. The screenshot could not: the figure looked
   identical either way, because the decoration had already reached the
   scene by another route in the version before it.

The third applies the decorated statement to the scene where the
defaults run. The journal keeps BOTH lines, which is the app's documented
behaviour for a default a later line replaces — and the record is
faithful, which was checked rather than assumed: replaying those four
lines through the CLI traces, and grafts nothing further, because the
author's own line 3 already says `with shadows`.

**The log said what the screenshot could not.** Version 2 was found by
printing a line when the graft fired and seeing no line, not by looking.

### 2026-12-13 — the second arrow, and the grain

Marc, looking at the figures: *"we still have ugly looking second arrows
at the end of strands"*, *"arrow ends should lead directly into a
cylindrical loop"*, *"still seeing blotches on your screenshots of
surfaces"*.

**The second arrow was a flare, not an arrow.** `widthScale` takes the
head's half-width to ZERO at the tip, while the half-thickness stays at
the strand's 0.40 and the profile stays rectangular. The next sample is
the loop at its full (0.20, 0.20) circle. So the ribbon pinched to a
blade and flared back out over one segment — and a flare on the end of a
taper reads as a second, smaller arrowhead whether it was meant as one or
not. The head now interpolates all three of the things that make a
cross-section — half-width, half-thickness, and the exponent that says
rectangle or circle — from the strand's at the barbs to the loop's at the
tip, so the arrow's last ring IS the tube's first. The barbs are
untouched: an arrowhead is wider than its shaft, and that step is what
makes it read. A strand that ends a chain has nothing to lead into and
keeps its point.

**It was written twice before it did anything.** The first version
recomputed the base dimensions from the kind — and `RibbonMesh` passes
`blendedDimensions` for every sample, so the caller overrode it every
time. It compiled, it was dead, and the figure came out identical pixel
for pixel. `ArrowIntoLoopTests.baseIsHonoured` is the control for it.

**The grain was raw Monte Carlo.** The denoiser does not run on an export
— `denoiseBelow` is 8 and the export asks for far more — so what gets
written is unfiltered, and 64 samples left speckle a reader can see on a
flat helix. `scripts/noise-vs-reference.py` measures the RMS difference
from a 1024-sample render of the same scene over the pixels that carry
ink, because local variance cannot tell noise from a crease and a figure
is mostly creases. 64 scored 2.47 with a worst pixel of 28; 256 scores
0.89 and 9, for 1.43 s against 0.53 s. The export now takes 256.

### 2026-12-24 — the tip is a blade, and the metric could not see a notch

Marc, with a second photograph of the same join: *"Still a gap between
arrows and loop... I want the arrow to go straight into the cylindrical
loop with no artifacts"*.

**The fix before this one assumed the tip was a point. It is a blade.**
On 2026-12-23 the junction's flat disc became a cone apexed on
`samples[i-1].position`, on the stated ground that the head "tapers to a
true POINT". Measured on 1ATP at all four of its sheet-to-loop breaks,
the arrow's last ring has sixteen corners lying **0.133 to 0.400 Å** from
the centreline, against the loop's circular **0.200**. `widthScale` takes
the half-WIDTH to zero and `arrowProfile` leaves the half-thickness at
0.40 — PyMOL's own behaviour, restored deliberately by `6ca4fd4` — so the
tip is a knife edge 0.8 Å long. A cone to the midpoint of that edge
touches it at one point, and the slit either side is the wedge of black
in the photograph. The two rings are 0.398 Å apart.

**The join is now a band** from the arrow's last ring to the loop's
first, sixteen corners to sixteen, with its OWN vertices. Its own because
that is why the strip is broken here at all: one vertex carries one
normal, and sharing the rings averages the blade's flat face into the
tube's round one and rounds the tip off — the "soft arrows" of
2026-12-14. A separate band seals the join and keeps the crease. It
cannot flare into a second arrowhead, the reason for the break, because
it runs from a zero-width edge out to a 0.20 Å tube: it opens from
nothing rather than spreading from the arrow's width. The index count
goes back to exactly `spans * sides * 6`, as if the strip had never
broken; the vertices differ, not the faces.

**And the obvious metric was blind to it.** The first version of the test
counted open edges — used by one triangle rather than two — and reported
**zero with the defect in place**, because the cone is itself a closed
surface. The arrow and the loop were two watertight solids touching at a
point, with a notch between them, and topology cannot see a notch. Found
only by inverting it. The test now asks the question the eye asks: on the
straight line from each corner of the arrow's last ring to the matching
corner of the loop's first, is there any surface? **0.1906 Å uncovered
before — a whole tube radius — and 0.0000019 Å after.** Confirmed in a
render of 1ATP: the black notch at the yellow and cyan arrow tips is
gone, and 1,520 pixels of 5,184,000 changed, all of them at joins.
**That render is 1UBQ, not 1ATP, and I first wrote 1ATP here.**
`--storeshot` renders a hard-coded 1UBQ through `storeFigure` and uses
`--script` only for the command-bar text, so the structure named in the
script never reaches the figure — the same lookalike-flag trap this
project has recorded before. Caught when two renders of different
structures came back byte-identical. The before/after is still a valid
before/after of one scene; the eleven joins are 1ATP's, counted by
`RibbonJunctionTests`, and the two were conflated.

**`intoLoop` went with it.** `arrowProfile` took the argument and no line
of its body read it, from `6ca4fd4` on 2026-12-15 — Swift does not warn —
and `ArrowIntoLoopTests.chainEndIsTheSame` asserted that `false` and
`true` gave the same half-width, which is a function compared with
itself. Both are deleted. `RibbonSample.arrowIntoLoop` stays: it is how
`ArrowRunTests` and `RibbonMeshTests` find the tips that get a band.

### 2026-12-14 — the facet was arbitrary, and the normals were not

Yesterday's silhouette fix uses the facet to tell a silhouette from the
back of a sheet. It assumed the facet had a meaningful side. It does not:
**`MarchingCubes` does not wind its quads consistently.** Half of a
surface's triangles disagree with their own vertex normals, on 1UBQ and
on 1CRN, and making the two winding branches identical does not change
that — so the circulation around a lattice edge is not the same
rotational direction for all three axes.

Nothing had ever depended on it, because nothing back-face culls. The
silhouette test did, and so it was wrong on half the surface. Orienting
the facet against the shading normal first — the same thing the shadow
offset three lines below had been doing all along — removed another 299
regions of darkness and added 2.

**And then a wrong theory, measured and dropped.** The dark chevrons that
survive under `ambient only` looked like flipped normals: about one
triangle in a hundred has vertex normals more than a right angle apart.
An orientation pass was written to flip any vertex that disagrees with
its neighbours. It flipped **one vertex in all of 1UBQ**, which is what
proved those triangles to be sharp geometry rather than sign errors —
where the probe rolls into a crease between two atoms, the surface really
does turn through more than a right angle inside one triangle. The pass
was deleted rather than shipped: one vertex is a no-op with a
changelog entry, which is the defect this repository ships most often.

`SurfaceNormalsTests` keeps the measurement with a bound of 2%, because a
real sign fault would put it in the tens of per cent — which is exactly
what was feared, and exactly what the number ruled out.

### 2026-12-14 — the mode whose purpose was reading shape came out flat

`Lighting.ambientOnly` turns every directional light off and reads shape
by occlusion alone. Wired to a sentence it produced a figure with almost
no shape in it: flat colour regions, the silhouette barely there.

The exposure. 1.45 was chosen so an open face lit by the KEY lands at the
colour's own brightness — and with no key the whole budget moves to the
sky, which put `skyLevel` at 2.3 and a first bounce reaching it at
2.3 x 0.55 = 1.28 of the albedo. Most of the surface clipped to white,
and what clips cannot show a gradient. The one mode whose entire purpose
is reading shape by occlusion was being asked to show that gradient in
the part of the range where it had already been thrown away.

A rig with no directional light now exposes at 1.0. The default lighting
is untouched — verified pixel for pixel on the 1UBQ surface, not argued.

### 2026-12-14 — the rim light the tracer threw away

`rig.z` carried the rim intensity into the path tracer's uniforms and
**nothing read it**. The raymarch path has a third directional light and
applies it, so every figure lost its separation light the moment the
camera settled and the trace replaced the raster frame — a figure that
changed appearance for no reason the author could see or name.

With the rim in, two things had to follow. It joins the exposure budget
(`key + fill + rim + ambient`), because a third light laid on top of a
tuned rig is a brighter figure, not a better lit one: the rim takes its
share FROM the key, which is what the raymarch has always done. And it
goes into BOTH halves of the denoiser's direct/shadow split, which the
comment there asserts multiply back to `directLight` exactly — an
unshadowed light left out of `open` breaks precisely that invariant, and
the guide the denoiser smooths would have lost the separation light.

The default figure moves RMS 25.7 of 255 and is not worse: the interior
is a shade less blown out. `with rim lighting` moves 92.

**And the build check that hid it.** `swift build | grep -E "error:.*swift:"`
matches nothing, because the path comes BEFORE `error:` on the line. Three
builds "passed" that had failed, and every render they produced was the old
binary — which is why a rim wired end to end measured RMS 0.00 and read as
a no-op worth abandoning. The grep was the bug, not the rim.

## 2026-12-14 — a lone ion drawn as sticks is drawn as nothing

Marc: *"the metal label on K 403 on the built in example for 1BL8 is
displaced and not on the metal"*.

The label was on the metal. There was no metal.

`show the small molecules as sticks` is the opening default and it claims
KcsA's three potassiums along with any ligand. The stick pass then shrinks
every atom in a stick selection to the bond radius, 0.18 Å, and its own
comment says why: the atoms survive only to "cap the cylinders and round
the joints", and at full van der Waals radius a stick figure reads as
space-filling instead.

That reasoning is sound and it stops at the ion. **No cylinder reaches a
monatomic ion.** There is no joint to round, so the shrink does not turn
the atom into a cap — it deletes it. A 0.18 Å sphere is sub-pixel at any
framing a reader would choose.

Measured, before: `colour the metals in red`, `show the metals as spheres`,
`look at the metals` → **0 red pixels of 1,687,500**, while the report
said `spheres   the metals — full van der Waals radii`. The same script on
1HHO, whose iron is not in a stick selection, drew 159. Both reported the
same line. The report was describing the radius it had set, not the radius
that survived.

After: the three ions draw at full radius, and `ViewportLabels.anchor`
puts each label on the atom it names — the placement was never wrong.

The rule lives in `BondTable.bondless(among:atomCount:)` so the renderer
has one home for it, and `StickScopeTests` checks it against 1BL8 itself:
three potassiums in `the small molecules`, no bond touching any of them.
The positive control is 1ATP's ATP, where every atom is bonded and nothing
is spared — without it, a `bondless` that returned its input would pass.

**What this guard does not cover.** No test constructs a `SceneRenderer`,
so nothing in CI asserts the renderer still calls `bondless`. Deleting the
call would leave the suite green. The check that caught it, and the check
that confirmed the fix, was a screenshot of the real app.

**Metals also get their own default.** `show the metals as spheres` is
emitted after the small-molecules line, so it wins, and `notOverwriting`
drops it the moment a script says anything about the metals itself. Wired
through all four paths that build defaults — `ExecuteScript` and the app's
three — because the repo's commonest defect is a fix wired into one.

**Still open, not fixed here.** `ModelHonesty` lists `K` unconditionally as
a crystallisation additive, so KcsA's selectivity-filter ions carry the
dotted stipple and the legend "crystallisation chemistry, not a ligand of
interest". In this structure they are the subject. The file says so — it
carries `metalc` coordination records for all three — but reading
`_struct_conn` to tell a functional metal from a buffer salt is a separate
change.

## 2026-12-14 — the two colour-boundary fixes cancelled each other

Marc: *"the surface should be smoother and I want smoother transitions
between colors, and not straight line edge transitions"*.

There are two mechanisms for a surface colour boundary in this repo and
each one disables the other.

`SurfaceBuilder` cuts every two-colour triangle along the real boundary,
found by bisection on the colour field, and puts **two** vertices at each
crossing, one labelled per side — so the boundary is exact rather than a
choice between lattice points. `ribbon_fragment` softens a colour edge by
finding a second colour among its triangle's three corners.

After the cut there is never a second colour. Every sub-triangle is one
colour by construction, `boundaryChoice` returns `second == first`, and the
soft path returns without doing anything. The boundary became a
geometrically perfect knife edge: measured on 1BL8 coloured by chain, a
**one pixel** transition.

**The band.** Each vertex now carries how far it is from the nearest seam
and which colour is across it, as `other + fraction` packed into
`normal.w`, and the fragment mixes the two by `0.5 + 0.5 * fraction`. The
half rather than the fraction itself is what makes it continuous: at the
seam both sides compute the same even mix, so the two ramps meet at one
colour instead of at a step. 0.8 Å either side — a little over one voxel
at the mesher's 0.5 Å sampling, so the band also covers the straight
segment the boundary polyline draws inside each triangle, which is the
other half of what Marc asked for.

**`normal.w`, because there is no ninth float.** The surface borrows the
RIBBON's vertex format and widening one side of a shared buffer
reinterprets the other at the wrong offset. That channel is the cartoon's
pick ID, so the band is switched on by a uniform around the one draw that
wants it. `CameraUniforms.seam` is LAST in the struct: two of the three
Metal copies of that layout stop short of the end, and a field anywhere
else misaligns every matrix after it in those copies.

**And sharing vertices broke it.** One channel holds two numbers and the
rasteriser interpolates the whole float, which is harmless only while every
corner of a triangle agrees on the integer part. A triangle with one vertex
on a seam and two inland is exactly the case where they do not, and it is
the commonest triangle in the band. The first version drew a bright yellow
fringe along every teal/salmon boundary — two colours that mix to pale
green, so the fringe was not a blend at all but a third palette slot read
by accident. Band triangles are now unshared, so the cost follows the
LENGTH of the boundary, as the cut already does: 1BL8 goes from 106,464
vertices to 187,692 with the triangle count unchanged.

**Measured.** Hard colour steps across the boundary fell from 1,208 to 858
(−29%), the median step from 76 to 56 of 255, p90 from 187 to 165. The
cartoon is byte-identical, twice over — the uniform gate holds.

**Where it was actually wrong.** The APP's surface boundaries were already
soft: with the band forced to zero, an app screenshot of 1BL8 by chain
differs by 0.06%. So this is the export path, which is where the knife edge
was measured and where it is now a band. Marc's image was an exported
figure, not the viewport.

**Still open.** Some hard steps remain. Three-colour triangles are
deliberately not cut — three colours meet at a point, not along a line —
so no seam vertex is placed there and the band does not reach them.

## 2026-12-14 — and it drew the entire surface selected

The band shipped behind a uniform so the cartoon's pick ID would be safe.
It was not safe, and the suite found it in a place I had already checked
and cleared.

`show the protein as surface` on 1UBQ got slower to converge while it
turned: `MotionFlickerTests` measured the temporal error at 3.40 where it
had been 1.63, and the frame-to-frame mean doubled with it. Nothing looked
broken in a still.

**Three wrong answers first,** each of which cost a 160-second run:

*That the band's gradients are harder to reuse.* Plausible — a reprojected
frame resolves a flat colour exactly and a ramp approximately. Killed by
narrowing the band to 0.4 Å and getting a **bit-identical** number.
A measurement that does not move when its supposed cause moves is a
measurement of something else.

*That it was the bondless-ion change in the same working tree.* Reverted
it; the number did not move.

*That it was the band at all.* Set the band to zero — the whole mechanism
off — and the number **did not move**. Which left only the value written
into the channel, independent of anything reading it as a band.

**`fmod(packed, 2.0) > 0.5`, in the tracer.** The raster shader was taught
to refuse a fractional pick ID and the traced path has the same decode at
`RayTracedTierC.swift:1476`, with no uniform to tell it what mesh it has.
`fmod(7.999, 2)` is 1.999, so roughly half the palette read as selected and
the figure traced with a highlight over half its area, every frame.

Its own comment, four builds old, says *"the first build of this drew the
entire cartoon selected"*. The same bug, in the same line, caught the same
way, by a mesh that did not exist when it was written.

**A pick ID is a whole number.** That is the entire test, it needs no
uniform, and it is now in both decoders. The uniform still gates the band;
the whole-number check is what makes the channel safe to share at all —
and the next mesh to borrow this format will not need to know the rule to
be protected by it.

**One gap left, named.** The tracer has no seam uniform, so a surface
rendered THROUGH the tracer alone still has hard colour edges. Nothing
Marc sees goes down that path — the export rasterises the surface layer
and composites it over the traced model, which is why the exported figure
blends and the flicker fixture does not — but a future traced-only surface
would need the band taught to that shader too.

## 2026-12-14 — a ball, not a full sphere

The lone-ion fix had a size, and I did not choose it; I kept whatever the
sphere pass had already written, which is the full van der Waals radius.
A potassium at 2.75 Å beside sticks of 0.18 Å is the largest object in the
figure, and the ion was supposed to be *present*, not the subject.

`TracedBondsTests` is what said so. It renders `show the small molecules
as sticks` twice, once with the bond list withheld, and requires the bonds
to add half as much again in covered pixels. On a file with bondless ions
the atoms alone now covered so much that the bonds could not clear the
bar. The test was not measuring ion size and found it anyway, because an
oversized atom and a missing bond look the same to a pixel count.

0.28 of van der Waals is the ball-and-stick scale `Style` already defines,
and an atom that cannot be bonded is exactly what ball-and-stick draws as
a ball. On 1BL8 the three channel potassiums stay plainly visible and
plainly not the point.

## 2026-12-14 — the framing check could not be passed

The gate's framing stage required the figure's ink to cover a fraction of
the frame: 45% for spheres and surface, 10% for cartoon. 1UBQ as spheres
covers 37% of a frame it fills tightly, with nothing clipped and no margin
to give back. The rest of the box is background between the molecule's
lobes, and no camera move can fill it.

Measured: cartoon 10%, spheres 37%, surface 33%, against floors of 10%,
45%, 45%. **Two of the three could never pass and the third passed by
rounding.** The check was measuring how SOLID a style is — a property of
the style and the molecule — and calling it framing.

**Why it went unseen for 731 commits.** The stage is third from last, after
build, test, bundle, versions and the marketing site. A gate run that stops
at any of those never reaches it. Mine stopped at the site check, I fixed
that, and the next run was the first to arrive here in a long time. A check
nobody reaches is a check nobody has, and it looks exactly like a check
that passes.

**What framing actually controls** is how much of the frame the figure
SPANS, which does not care how solid the style is: cartoon 70%, spheres
83%, surface 77% on the wider axis, against 28% for the same figure zoomed
to 200 Å and 11% at 500 Å. The floor is 55%, with about a factor of two
either side. The wider axis, because an export's aspect ratio is fixed and
a molecule's is not — a tight frame fills one axis and leaves margin on the
other, and 1UBQ's cartoon is wider than it is tall.

**The scale bar nearly spoiled it.** Measured over the whole frame, the
500 Å figure — one dot of ink in a field of white — still spanned 51%,
because the scale bar does. The span now ignores the bottom 15%.

**And it now has a positive control.** The gate renders the same figure at
200 Å and fails if the check accepts it. The old floor would have had no
way to say that it had stopped working, which is how it stayed broken.

## 2026-12-14 — white came out 254, and only when traced

`scripts/export-check.sh` renders `show the protein as surface` on a white
ground and compares the file's commonest colour to the ground the figure
declares. It found 254 254 254 over 64% of the frame against a declared
255 255 255 — a figure that lands on a journal's white page inside a faint
grey box.

The rasterised export of the same figure was 255 255 255. Two paths, one
colour, neither of them changed in months.

**`1.055 * pow(1, 1/2.4) - 0.055` is exactly 1, and in `Float` it is
0.99999994.** Neither 1.055 nor 0.055 is representable, and the
subtraction keeps the error. Times 255 that is 254.99998: it ROUNDS to 255
and TRUNCATES to 254, so the answer depended on which of the two a
pipeline happened to do, and the two paths happened to differ.

`Palette.white` is `OKLab.resolve(L: 1, C: 0, H: 0)`, whose linear value
is exactly 1 — the matrix is fine — so this was every white in the
product, waiting for a consumer that truncates.

The encode is now done in `Double` and narrowed once at the end. The error
is about 6e-8 and a `Double` carries the subtraction exactly where it
matters. Clamping the result to 1 instead would have fixed white and left
the same error everywhere else.

**Measured:** traced white ground 254 → 255, a mid-tone ground
(218 233 255) unchanged in both paths before and after, 2,974 tests green.

**And it was pre-existing**, confirmed by building 35ced8a and seeing the
same 254. The third such thing found in one afternoon by fixing the gate
stage in front of it — see the framing note above, and `INTERFACE.md` on
parity and on the click checks. Four checks, all long broken, all behind
one that failed earlier and stopped the run.

## 2026-12-14 — a spec demo figure could not be exported at all

`fixtures/figure3.gawp` has a transparent selection in it. Tier C does not
draw transparency, `with shadows` is the default nobody types, and the CLI
answered a trace refusal with `exit(1)`. So the figure exported **nothing**:
no file, status 1, for a script that names no decoration at all.

It is not an obscure fixture. It is the spec's own demo, it measures
fifteen hydrogen bonds, and under the default it drew none of them.

**Six checks had been failing on it**, all with one cause and all reported
as passing by `README`:

| check | wanted |
|---|---|
| 4.14 materials reach the shader | `metallic — specular 0.90` |
| 4.14 a material reaches the figure | `waxy — specular 0.25` |
| 4.15 the §7 demo script produces a figure | `1051×788 at 300 dpi` |
| 4.17 a regenerated figure keeps its measurement lines | `15 line(s) drawn` |
| 12.1 transparency reaches the figure | `pixels blended` |
| 1.5 figure3 | wrote nothing |

Every one of them is a raster-path feature — materials, transparency,
measurement lines, the export's own size line — that never ran because the
figure went to the tracer and the tracer refused.

**The refusal's rule is right and was applied to the wrong alternative.**
This file's header says *"a warning above a wrong figure is still a wrong
figure"*, and it means tracing the atoms under a ribbon and calling the
result a ribbon. A RASTERED figure is not that: it honours every statement
in the script and has no shadows. The choice was never between a right
figure and a wrong one. It was between a right figure without shadows and
no figure, and the CLI picked no figure.

A trace refusal now rasters and says what was lost. `--trace` insists and
still refuses with the reason — it is never a default, so a run that names
it means it. `verdict` already yielded to raster when it could see the
conflict coming; this is the same yield at the only point that has the
whole figure in front of it, so it cannot be missed.

**The app had this right all along** and catches the same refusal, reports
it and writes the figure anyway. The usual defect in this repo is a fix
wired into one path and not the others; this was one binary never given a
fix the other had.

**After:** phase 4 93/93, phase 1-3 76/76 — the counts README cites.

**Insisting is saying it on the statement.** `ci.sh` checks that `show the
protein as surface, 50% transparent with shadows` still fails, and it must:
the author named the transparency and the shadows together, so the
contradiction is theirs and a figure missing one of them is not what they
asked for. figure3 names neither — it inherits `with shadows` from the
opening default — so it rasters.

Telling the two apart needed the script AS TYPED. `scene` cannot answer it,
because the opening default's decoration is grafted onto the line that
replaced it: `show the protein as cartoon in light grey, 60% transparent`
becomes `... with shadows`, and a decoration nobody typed now sits on a
statement the author did type. The same merge filed one statement in the
parity report under two names on the same day — `INTERFACE.md`, 2026-12-14.
`script.statements` is the file, and the file is the author.

**And `regenerate` reads a transcript, not an author.** The script embedded
in a figure carries the graft, so read back it looks typed, and a figure
that exported BY RASTERING refused to regenerate itself. `regenerate` is
the only caller of `runScript`, so it says so. **Still open:** the card
should record the script as written and let replay re-apply the defaults,
so the two runs agree by construction instead of by a flag. That is a
provenance change and is not made here.

## 2026-12-14 — the honesty stipple was over the point of the structure

`ModelHonesty.additives` is a list of three-letter codes, and a code cannot
tell a buffer salt from a selectivity filter. `K` is on it because most
potassiums in the PDB come out of the crystallisation drop. In 1BL8 the
three potassiums ARE the filter — the reason the structure was solved — and
GAWP drew the dotted "the crystallographer added this" texture over them.

Every structural zinc in the fixtures had it too: 1CHC, 1FBV, 1HCQ and 2F6J
are zinc fingers, and their zinc was annotated as an additive.

This is the 1BNA failure again, stated the other way round. There the note
says an honesty texture must never read as a rendering fault; here it reads
as an annotation and says something false.

**Geometry, not `_struct_conn`,** for the reason `SelectionEngine` already
gives for disulphides: the category is optional and predicted models have
none. A coordinated ion is one with polymer N/O/S at coordination distance,
and that is in every file by construction. Measured across the fixtures,
within 3.2 Å:

| ion | contacts |
|---|---|
| 1BL8 K401, K403 (filter) | 7, 8 |
| 1BL8 K402 (central cavity) | **0** |
| 1CHC, 1FBV, 1HCQ, 2F6J zinc fingers | 4 each |
| 1SUP Ca276, Na277 | 7, 5 |
| 1EHZ Mg (tRNA) | 0, 0, 2, 2, 3 |
| 1PPN UNL301 | 1 |

Three or more is coordinated. Nothing sits at the boundary but 1EHZ's
MG590, whose three are inner-sphere contacts to RNA — a specific site by
any crystallographic reading.

**And an ion in the same site as a coordinated one.** K402 has NO protein
contact: it sits in the water-filled central cavity, 3.30 Å from K403,
which has eight. Stippling one of three would read as a rendering fault,
which is the thing 1BNA taught. The next nearest ion-to-ion distance in the
fixtures is 7.32 Å, so 4 Å separates "the same site" from "two sites". One
pass, not transitive, so a chain of buffer ions cannot walk the flag away
from the protein.

**The control is the whole value.** Sparing every ion passes every test
about potassium and zinc and deletes the feature, so 1EHZ's magnesiums must
still be flagged and `CoordinatedIonTests` requires it. 2,979 tests green.

## 2026-12-14 — the soft boundary was in the export and not in the window

Marc asked this morning for *"smoother transitions between colors, and not
straight line edge transitions"* on the surface. The band that answers it
went into `SurfaceBuilder` and the raster shader, and `gawp-cli` switched
it on around its surface layer. **Nothing else ever did.** `seamBand` was
assigned in exactly one file — `ExecuteScript.swift` — so the figure Marc
exported had the soft boundary and the window he looked at did not. The
repo's commonest defect, on the item he raised it for.

Three paths were missing it: the live viewport, and the app's own two
export renders.

**And the live one was missing it twice.** The first wiring wrapped the
raster `draw` call. The boundary then went soft while the camera moved and
HARD the moment it came to rest, because a settled viewport shows the
traced frame — the one he stops on and the one he photographs. The band is
now set for the whole frame.

### The tracer had no band at all

`RayTracedTierC` resolved a ribbon colour by `boundaryChoice` and never
read the seam. The first attempt detected the surface the way the pick id
is detected — a cartoon packs a whole number into `normal.w`, a surface
packs a fraction — and needed no uniform.

**`ColourBoundaryTests` failed it, and was right to.** Three ways:

- a dragged boundary pixel landed 45 thousandths from the settled one's
  hue, because the tracer now blended where the rasteriser, gated by its
  uniform, did not;
- one case came out `nan`;
- *"the guide of a hydrophobicity figure holds 3408 colours"* — which is
  the 2026-12-11 ruling arriving in the form of a number. Neither tier may
  draw a colour no vertex holds, because orange and blue blend to a grey
  that the legend beside them has a category for.

So the tracer takes the width as an argument and gates on it, exactly as
the rasteriser gates on `CameraUniforms.seam`. The two tiers switch the
band on together or not at all. `Uniforms` gained `seam` LAST, as the
raster copy did.

The band stays off wherever the surface shares a buffer with a cartoon:
one draw, one uniform, and `normal.w` cannot be both a pick id and a
distance. The pick pass zeroes it outright — a pick frame drawn with the
band on answers no click.

Photographed before and after on 1UBQ, halves coloured blue and orange:
a hard line, then a gradient. 2,982 tests green.

### The rung must stop at the sugar — 2026-12-25

**This supersedes the claim in the 2026-12-24 entry above, and the `1.92`
section of `BENCHMARKS.md`, that a rod crossing the filled ribose "is
PyMOL's own geometry, not a GAWP defect". That was wrong.** It was reached
by reading `RepCartoon.cpp`'s ring-filling code and its rung code and not
noticing that the two are joined by a reassignment between them.

Marc, on 1BNA: *"the sugar is not connected to the backbone and the rod
still goes through the sugar with multiple connectivity"*, and then, when
I had explained rather than looked: *"there should not be a rod going
through the sugar"*.

He was right. GAWP drew ONE rod from the backbone to the base's N1/N9,
which passes the ribose on the way, plus a second from C1' to the same
nitrogen. The filled pentagon was therefore attached to nothing: it hung
in space with a rod through it.

**What `RepCartoon.cpp` does, in the order it does it:**

```c
if((ring_mode) && ((finder == 1) || (finder >= 3))) {
  if((c1_at >= 0) && (base_at >= 0)) {
    int save_at = sugar_at;        // C3' — NUCLEIC_NORMAL1/2
    sugar_at = c1_at;
      … shadercylinder2ndcolor(…, ladder_radius, 0x1f, …)   // C1' -> base
    base_at = save_at;             // BOTH now point at C3'
    sugar_at = save_at;
  }
}
if((base_at >= 0) && (sugar_at >= 0)) {
  … v_outer = 1/3·P5 + 2/3·P3 …
  subtract3f(cs->coordPtr(bas), v_outer, axis);             // -> C3'
}
```

`bas` is `base_at`, which those two assignments have just turned into the
sugar's C3'. So with a filled ring PyMOL draws **two short bonds** —
backbone chord to C3', and C1' to N1/N9 — and **neither crosses the ring**.
Without `ring_mode` the reassignment never happens and the second rod runs
to the base, which is the ordinary ladder rung; that is why `.ladder` and
`.blocks` are unchanged.

`Ribbon.rungEnd` now returns `rung.sugarAtom` for `.filled`. The atom was
already in hand — it had been read for `v_outer`'s own fallback — which is
part of why this survived four rounds of looking at the bases.

**Measured, not eyeballed.** `SugarRungTests` intersects each rung with
its own ribose's plane and asks whether the hit lies inside the ring
polygon strictly between the rod's ends, and separately asks how far the
rod's far end is from the nearest ring ATOM. Inverted, both fail with
numbers: the worst rung ended **1.4950911 Å** from any atom of its own
ribose (so no ribose was joined to anything), and 2 of 24 rungs pierced
the polygon's interior outright. The piercing count is the conservative
one — a rod that passes through the plate's rim rather than dead through
its middle is not counted, which is why "2 of 24" understates a picture in
which every pentagon looked speared. The distance test is the one that
describes all 24.

### The legend became a control — 2026-12-25

Marc: *"Let's brainstorm ways to make all legends (motifs, domains,
hydrophobicity, etc etc.) interactive with structure on the canvas. I am
thinking things like click a legend to select range on structure, show
residue range etc etc. Provide 4 concepts via a single artifact."* Four
concepts went out; his answer was *"Decision made, combine all concepts"*,
with **A (the legend is a selector)** marked as the one to build first.
All four are in:

| | what a gesture means |
|---|---|
| A | a row IS a selection — click selects, ⇧-click adds, clicking the selected row drops it |
| B | a row carries its own verbs — recolour (a menu of names), hide, frame |
| C | a row reads back — hovering shows the residue range and atom count |
| D | a row can solo — ⌥-click writes `hide everything except …` |

**Every gesture writes a sentence**, through `onStatement`, the path the
command bar and the menus already use. A figure built by clicking the key
is therefore reproducible by reading the script, and the legend gets no
private route to the figure.

`Legend.Entry` gained an optional *selection* string, an object phrase
rather than a set of residue indices. A motif's label is already the phrase — `select
the glycine-rich loop` has always parsed — so the row reuses it; the chain
key is the one place a phrase is built, because `select A` names no
chain and `select chain A` does. A sequential ramp's tick is a VALUE, not a set
of atoms, so those rows carry nil and offer no gesture.

The highlight reads `CommandLayer.selected`, the property every other
highlight in the app reads. **Not a set the overlay keeps for itself**: a
key that remembers what was clicked HERE goes on claiming a row is
selected after the command bar selects something else.

**AND THE FIRST VERSION WAS COMPLETELY DEAD.** The row had an
`onTapGesture`. `LegendSelectionTests` and `LegendStatementTests` were
green — every phrase resolved, every sentence parsed — and clicking a row
in the running app did nothing whatever. `--legendtest` posts a real click
at the frame the row itself reports and counts taps *before* deciding
anything about them, which is what `dragArrivals` was added for: it
reported **0 taps arriving**, so the click never reached the row. The
viewport this overlay sits on carries `.highPriorityGesture(panGesture)`,
and a parent's high-priority gesture outranks a child's gesture. The row
is a `Button` now — not a gesture, so the responder chain carries it — and
the same click writes `select the G1 box`.

Two harness mistakes on the way, both worth recording because both looked
like the feature failing. The click was first posted in SwiftUI's
coordinate space, top-left origin, while `NSEvent.mouseEvent` wants
AppKit's bottom-left: `metalFrame` and `dragOnce` have carried that
conversion one line apart since the drag test was written. And the first
failure message said "the row is not wired to `run`" on a run where no
click had arrived at all — one message for two different defects.

`ci.sh` gained a *legend click* stage, because a control nothing presses
is a control that stops working quietly.

## 2026-12-28 — a clip removes material from the WORLD, not just the picture

Marc: *"I am seeing a speckled mess inside the surface… `load 1atp, show
the protein as cartoon with shadows, followed by a clip`"*.

A slab takes the material in front of its near plane and behind its far
plane out of the picture. It did not take them out of the SHADING. Every
shadow ray fired from inside the cut hit the half of the molecule that is
no longer drawn, so the direct term was the ambient floor alone; every
bounce was swallowed by the same invisible material, so the pixel's only
brightness came from the rare path that escaped. That is an estimator
with unbounded variance, sampled 256 times — and 256 is where the live
view stops, so the outliers never average out. The photograph shows the
result: the exposed cartoon black, with red and blue dots all over it.

**`slabReach(u, origin, direction)` is the fix**, and it is one function
so the three ray kinds cannot disagree about where the slab ends. It
returns `1e4` — no limit — when nothing is cutting, and otherwise the
distance at which the ray crosses whichever plane it is heading for. The
shadow ray and every bounce are clamped to it; the eye ray is not,
because it already starts on the front plane and the projection's own far
plane is the back one.

**Two things make this safe.** It is gated on `u.slab.x`, so an unclipped
figure's rays are untouched and `ByteExactRenderTests` still holds. And a
bounce that leaves the slab now collects the sky, which is exactly what a
bounce escaping an unclipped molecule does — there is no new term, only a
shorter ray.

**A cut FACE is still painted flat** (`cutFace`, 2026-12-27, Marc's
ruling): `-dir` and the key's own rig, which is what `ImpostorShaders`
paints on a clipped sphere, so the two tiers agree. That branch fixed the
zoomed-in figure and none of the whole-protein one; the two are different
halves of the same report.

**A firefly clamp was written and removed.** Bounding the radiance inside
a cut to twice the rig is a bias, and once the rays respected the slab it
bought nothing measurable. An unbiased tracer is worth more than the last
half a firefly per thousand pixels.

### the measuring instrument was wrong twice before the subject was

`shownSpeckle` read a 600 px square at the centre of the frame and
reported 0.4 on a picture with a dense field of fireflies in the upper
left — a check that cannot see the defect it is named for is worse than
no check, because it says the thing is fixed. It reads the whole frame
now.

And the check that calls it measured whatever camera the checks above it
left: three runs of one binary read 0.4, 3.6 and 0.5. A clipped figure's
speckle depends on exactly which geometry the slab plane cuts, so the
view has to be pinned or the number means nothing. It says `look at the
protein` first.

## 2026-12-28 — a statement no longer compiles a shader

`Engine.prepareTracer` built a new `RayTracedTierC` whenever
`tracedRevision` was -1, and both `show` and `apply` set it — so every
figure-changing statement compiled ~1,200 lines of Metal and four compute
pipelines, two of them with linked intersection functions, on the main
thread inside the draw loop. `Engine.apply` dropped a stale surface field
by replacing the whole `SurfaceRaymarch`, compiling that shader on every
statement WITHOUT a surface, which is most of them.

Six figure-changing statements now compile **zero** Metal libraries,
where they compiled six. `RayTracedTierC.compiled` keeps the library and
the pipelines per device; `SurfaceRaymarch.clearField()` drops the field
without rebuilding the object.

**The tracer OBJECT is still rebuilt per statement, deliberately.**
Keeping it moved the clipped-surface reading while the unclipped figure
stood still, so something it carries and `build` does not reset was
describing the previous scene — `functionTable.setBuffer` at index 1 is
written only inside the bond branch, which is one candidate, but the
cause is not yet named. Only immutable compiled objects are shared.

## 2026-12-28 — the σ slider costs 30 s, and it is none of the things I fixed

Marc, 2026-12-28: *"I am noticing some slight delays and performance issues
with the beachball occasionally showing"*. The density key shipped the same
day put a σ slider in front of that, and the interaction harness measured
what moving it costs on 1ATP: **30 s a nudge**, with no download in it.

**Three suspects were measured and all three were innocent.**

| suspect | measured | verdict |
|---|---|---|
| the map download | no fetch at all on a slide — `fetchMapIfNeeded` returns early when the kind is unchanged | not it |
| `MapIsosurface.field` — bricking the cell voxel by voxel | **2 fields in 0.1–0.3 s** | not it |
| `SurfaceRaymarch.upload` — the field to a 3D texture | **0 calls** | not it |

The first of those was fixed before it was measured. Building the bricks on
every core moved the slide from 33.1 s to 28.6 s, which is inside the
run-to-run spread, and the counters then showed why: the contour is 0.3% of
the statement. The parallel loop was reverted — it was identical in output,
proved so by a serial-rebuild control, and bought nothing. What stayed are
the counters, because they are what killed the theory.

**It is `MarchingCubes.mesh`, and the profile is unambiguous.** Sampling the
real process during the slide (`sample`, 30 s, 1ATP):

```
Hasher._combine                                 2157
SIMD3<>.init<A>(_:rounding:)                    1500
FixedWidthInteger._convert<A>(from:)            1189
SparseSDF.sample(at:)                           1029
_merge<A>(low:mid:high:buffer:by:)              1011
MarchingCubes.mesh(_:_:)                         888
__RawDictionaryStorage.find<A>(_:hashValue:)     738
```

Four dictionary-bound steps over a volume that is far larger than the
protein surfaces this mesher was written for:

- `cells` is a `Set<SIMD3<Int32>>` built by inserting **every voxel of every
  brick** — one hash each.
- that set is then `sorted(by:)` — the `_merge` above.
- `vertexAt` is a `[SIMD3<Int32>: [UInt32]]`, a dictionary with an array
  value, written per crossed cell.
- `field(_:)` calls `SparseSDF.sample(at:)`, which does **its own
  dictionary lookup per sample** — eight per cell — and recomputes the
  brick index with `rounded(.down)` and an integer conversion each time.

None of that is wrong for an atom surface. A deposited map at 0.6 Å over a
whole unit cell is a different order of volume, and the mesher has no path
that knows it.

**Not fixed here, and deliberately so.** It is a careful rewrite of a
numerically exact hot loop — the mesh has to come out identical, which
means a positive control before a single line moves, not after. It is the
next piece of work, and `ci.sh`'s interaction timeout carries a note saying
to bring it back down when this lands.

**What this cost in the meantime:** the gate's 180-second timeout on the
interaction stage stopped fitting, because one check now sits inside a
known 60 s stall. It is 300 s with the reason written beside it. The number
is a hang detector and raising it cannot turn a failing check green — but a
detector that loose is a worse instrument, and it comes back down with the
fix.

## 2026-12-28 (later) — the mesher, rewritten, and what it actually bought

The walk in `MarchingCubes.mesh` no longer builds a `Set` of every voxel in
every brick and sorts it. Bricks go into a dense array over their own
bounding box — thousands of entries against millions of voxels — and both
the cell walk and the corner reads became arithmetic.

**The honest numbers**, 1ATP through the density key's own σ slider:

| | before | after |
|---|---|---|
| move the σ slider one step | 30.3 s | **22.1 s** |
| switch to the difference map | 32.6 s | 25.7 s |
| the whole density-key check | 85.6 s | 63.2 s |
| the clip-speckle check | 40.0 s | 29.1 s |
| the same check on 1UBQ | 13.0 s | 11.3 s |

About 27%. **It is not the 4× an intermediate version showed**, and that
is worth writing down, because the fast version was wrong.

**The wrong version, and what caught it.** The first `field(_:)` here was
reasoned out rather than transcribed: a lattice point sits on a voxel
centre, so the trilinear weights are 0 or 1 and the sample reduces to a
corner read by integer division. True in a brick's interior, false on its
faces — `SparseSDF.sample(at:)` picks the brick by a float floor and then
CLAMPS the corner reads into it, so a point on the far face of brick *k*
reads *k*'s own edge sample where integer division picks *k+1* and reads a
real one.

`MapMeshGoldenTests`, written before a line moved precisely to catch this,
**passed it**. The map's lattice happens to agree. The solvent-excluded
surface does not, and the app said so: the clip-speckle check on 1UBQ
went from 0.9 to 6.3 fireflies per 1000 px, over an allowance of 3.0. A golden over one caller is a golden over one caller.
`SurfaceMeshGoldenTests` now pins the other one, and it was inverted
against this exact bug — 27,706 vertices where there should be 27,636,
while the map golden sailed through.

So `field(_:)` is now a transcription of `sample(at:)` with the dictionary
lookup swapped for the grid, plus one exact shortcut: when the weights are
all zero, `lerp(a, b, 0)` is `a + (b - a) * 0`, which is `a` exactly in
IEEE arithmetic, so the corner is taken directly. The face case still goes
the long way, which is the whole reason the long way is still there.

**Still 22 s, and still the mesher.** `vertexAt` is a dictionary keyed by
cell, written per crossed cell, and the per-cell union-find and edge
bookkeeping run over every cell a brick covers. That is the next place to
look, and the two goldens are in place for whoever looks.

## 2026-12-28 (later still) — a clipped surface renders two ways, and the check was right

`Palette.all` is a computed `var`. Every one of its 59 call sites rebuilds
the whole table — each entry a linear string search through `hueAngles`
and a full `OKLab.resolve`, which is a `pow` and a `sincos`. And
`ColourScheme.nearestPaletteIndex` walks that table to choose a slot, per
residue. Profiling the density slider put `OKLab.resolve` at the top of
the GAWP symbols, three times the next one, under `nearestPaletteIndex`.

Making it a stored constant is a one line change, and a large win:

| 1ATP | mesher only | with the stored palette |
|---|---|---|
| move the sigma slider one step | 22.1 s | **15.4 s** |
| the whole density-key check | 63.2 s | 46.8 s |
| the clip-speckle check | 29.1 s | **13.6 s** |

**It is reverted, and the reason I first wrote down was wrong.**

The 1UBQ clip-speckle check went bimodal with it in — six runs of one
binary read 7.3, 0.3, 0.2, 7.1, 7.1, 0.3. Not scatter: two states. The
high readings carry grain 4.5–4.6 where the low ones carry 1.87, so the
RENDER is different, not the reading of it. I reverted the line, ran it
three times, got 0.3, 0.3, 0.2, and concluded the change caused it.

Then the gate ran the same reverted build and read **6.6, grain 3.94**.

So the bimodality is there without the change. Three passing runs are not
evidence of a fix when the failure is intermittent — that is the same
mistake as reverting a correct fix on one flaky reading, made earlier the
same day and written up two sections above. The palette change may shift
how often each state comes up; nothing here shows even that.

**What is actually established:** a clipped figure on 1UBQ renders in one
of two states. One is grain ~1.87 and essentially no fireflies; the other
is grain ~3.9–4.6 and 6–7 fireflies per 1000 px, over an allowance of 3.
Both come out of one binary with one script.

**That is Marc's original complaint, not an artefact of the check.** He
reported a speckled clipped surface on 2026-12-28 and the slab-shadow fix
above is one cause of it. This is a second, intermittent one, and the
check is doing its job by reporting it. It is not to be quietened: grain
tells the two states apart cleanly and is the handle for finding the race.

The stored palette waits on that, because its measurement is unreadable
until the figure renders the same way twice.

## 2026-12-28 — the clipped surface still speckles, half the time

Marc's original report on 2026-12-28 was a speckled clipped surface. The
slab-shadow fix above is one cause and it is real — it took the whole-frame
reading on a clipped cartoon from 8.1 fireflies per 1000 px to ~1.0. **It
is not the only cause, and the figure he photographed still happens.**

On 1UBQ, one binary and one script give one of two renders, roughly half
each:

| | grain | fireflies per 1000 px |
|---|---|---|
| clean | 1.87, the same value every time | 0.2–0.3 |
| speckled | 3.75–4.6 | 6.3–7.3 |

Both frames were saved and looked at. Same camera, same cut, same surface.
The speckled one carries a dense field of saturated red, blue and magenta
dots over the cartoon exposed inside the cut — Marc's photograph.

**What was ruled out, each by measurement rather than by reading code:**

| theory | measurement | verdict |
|---|---|---|
| one render is path-traced and the other is not | `TracedFigure.obstacles` asked at the moment of measurement: it reported the cut as traced in both | no |
| the accumulator is not reset when the clip lands | `Camera`'s own `==` covers `slab`, so `cameraMovedSinceLastFrame` resets | no |
| the slab uniform is missing on the bad frames | counted in `RayTracedTierC.trace`: ~256 frames with a slab at the cut reading, in BOTH states | no |

Four more theories died the same way after the first three:

| theory | measurement | verdict |
|---|---|---|
| Swift's per-process hash seed changes the mesh or BVH ordering | six runs under SWIFT_DETERMINISTIC_HASHING: still bimodal | no |
| the cut plane lands in a different place from run to run | reported from the live camera: slab 6.000, near 119.756, far 125.756, identical to three decimals in both states | no |
| the app builds a different surface mesh from the one the golden pins | reported from the live scene: 71261 vertices, 52088 triangles, centroid sum identical to the integer in both states | no |
| the reading catches the fade to the final picture, measuring a blend | an extra 1.5 s wait after the sample target: still bimodal | no |

**What it does need: a surface.** Drop `show the protein as surface` from
the check and the clipped figure reads 0.2 fireflies four times out of
four, with grain 5.94 every run — deterministic. Put it back and the
reading is bimodal. So the defect lives where the raymarched SDF surface
and the traced geometry meet inside a cut, and something about that is
decided differently from run to run.

Two more, and then a decision to stop:

| theory | measurement | verdict |
|---|---|---|
| the cartoon mesh differs, which is the geometry the fireflies are actually ON | reported from the live ribbon buffer: 81037 vertices, 71288 triangles, centroid sum identical to the integer across five runs | no |
| the clean state is a single held frame re-presented, which would explain its exactness | counted: about 815 fresh and 278 held frames at the cut reading, with no difference between the two states | no |

The ribbon was measured because the saved frames put the speckle on the
ribbons inside the cut, not on the surface — and the surface was what had
been measured, because the surface is the mesh with a golden. Measuring
the wrong geometry and reporting it identical is the same error as a
golden over one caller.

**The odds move with measurement timing.** Roughly half the runs speckled
across most batches; five of five with the ribbon reading added before the
measurement; one of five with an extra 1.5 s wait. Nothing was changed in
the renderer between those batches — only when the picture was read. That
is worth knowing before anyone counts runs to decide whether a change
helped: this check's pass rate responds to things that cannot affect the
image.

**Stopping here, deliberately.** Eleven explanations have been closed by
measurement and the mechanism is no nearer. Each new one costs a build and
five runs, and the theories were arriving faster than they could be
tested, which is how a guess gets mistaken for a finding. What is left is
on the GPU side and wants a frame capture, not another counter.

One asymmetry is worth handing on. The clean grain is **exactly 1.87**
every time it occurs, across every run in every experiment above; the
speckled grain varies (3.71, 3.73, 3.80, 3.81, 3.84, 3.85, 3.89, 3.91,
4.58, 4.63). Deterministic against stochastic is painted against
integrated, which says the flat-wall branch runs in one state and not the
other — and the three things that branch depends on, the slab uniform,
the cut plane and the geometry, are all now measured as identical. That
narrows what is left to the GPU side.

The mechanism is NOT established and nothing here should be read as if it
were. The instruments are in the check's own output now — which path drew
it, and how many traced frames carried a slab — so whoever picks this up
starts with the three dead ends already closed.

**The check is not to be quietened.** It is reporting a defect the user
reported first, it tells the two states apart cleanly by grain, and it has
caught two real regressions today besides this one. It will fail
intermittently in the gate until this is fixed, and that is the correct
behaviour for a check whose subject is intermittent.

## 2026-12-28 (overnight) — the speckle is bounded, not cured

Marc asked for a fix by morning. What there is instead is a **measured
mitigation and an honest account of why it is not a cure.**

**What ships.** The traced sample's radiance is clamped at the write-out
in `RayTracedTierC`, where every contribution has landed — sky and ground,
the flat cut-face paint, and each bounce's direct light:

| | fireflies per 1000 px | grain |
|---|---|---|
| clean render, before and after | 0.2–0.3 | 1.87, unchanged |
| speckled render, before | 6.3–7.3 | 3.7–4.6 |
| speckled render, after | 2.4–2.5 | 2.32 |

The clean figure is untouched — grain stays 1.87 exactly, which is the
constraint the ceiling was chosen against. The bad render loses two
thirds of its fireflies and now sits under the allowance. **The figure
still renders two ways. It is less wrong, not right.**

**A clamp that was inert, caught by its own control.** The first attempt
bounded only the indirect bounce term. Ten runs came back clean and would
have been reported as a fix. Dropping that same clamp to 0.15 moved the
settled grain from 1.87 to 1.88 and left the fireflies at 0.2 — so the
branch barely fires at all and the outliers do not come down that path.
Ten green runs meant nothing, because this check's pass rate moves with
timing on binaries that render identically.

**Fourteen explanations are now closed by measurement.** Tonight added:
the still-view history (forcing a restart two samples before the reading
produced NO speckle in three runs, and suppressing restarts entirely gave
four clean runs — both directions); the sample seed (pinned, and the
bimodality survived, so randomness is exonerated); the figure at each
settle's start (identical, 71288 triangles in both); and an accumulator
reset keyed on the traced geometry, which was built, measured and found
inert — it discarded zero settles on the runs that speckled.

**What is known.** Every input to the trace is identical between a clean
render and a speckled one: geometry, cut plane, slab uniform, seed,
sample count, and the picture measured. The surface must be present. One
correlation survived everything — a clean run makes exactly 36 still-view
restarts and a speckled one makes 35 or 37, over sixty runs — but forcing
and suppressing that event changes nothing, so it is a symptom sharing a
cause, not the cause.

**What I would do next**, and did not get to: the reset log differs
between the two states in ORDER rather than in count, with GAWPApp's
`show` branch and the `mapSignature` path interleaving differently. That
is the last unexplained divergence and the only one left that is upstream
of the trace.

## 2026-12-29 — the speckle was a palette read out of bounds

Marc, 2026-12-29: *"Find the speckle root cause."* It is found, and every
link in it is a number rather than an argument.

**`RayTracedTierC`, at the ribbon's colour-boundary blend:**

    float packedSeam = sw0 * ps0 + bc.x * ps1 + bc.y * ps2;
    if (u.seam.y > 0.5 && packedSeam != floor(packedSeam)) {
        float otherSlot = floor(packedSeam);
        float3 across = palette[uint(otherSlot)].rgb;

That float holds two different things. On a surface vertex it is the
other slot plus a distance; on a cartoon vertex it is the residue pick id,
packed as `(atom + 1) * 2 + selected`, a whole number in the thousands.
The branch told them apart by "a cartoon packs a whole number here and a
surface packs a fraction, so a fraction IS the test" — which is true of
each CORNER and false of a barycentric blend of three of them. A cartoon
triangle whose corners belong to different residues carries three
different whole numbers, and their blend is fractional nearly everywhere.
So every such triangle entered the branch, took half a pick id as a
palette slot, and indexed a 256-entry BUFFER with it.

The comment above that line asserted the invariant that would have made it
safe: *"All three corners of a band triangle carry the SAME `otherSlot`,
so interpolating the whole float is safe"*. True of a band triangle. The
line was also reached by cartoon triangles, which are not band triangles,
and nothing tested the claim.

**Why only the traced picture.** `RibbonShaders` reads the same slot with
`palette.read(uint(v.positionColour.w))` — a TEXTURE read, which clamps an
index past the end. The kernel reads `palette[uint(slot)]` out of a buffer
with nothing between it and the rest of the address space. Two tiers, one
bad slot, two different failures: the rasteriser draws a clamped edge
colour and the tracer reads whatever is next in memory.

**Why it needed a surface.** `u.seam.y` is set only when `seamBand` is,
and `ImpostorRenderer.seamBand` says of itself *"Zero everywhere but the
surface layer, because the channel it turns on — `normal.w` — is the
cartoon's pick ID. Set around the one draw that wants it."* The hazard was
known and the guard was "only enable it around the surface draw". But a
surface is APPENDED to the cartoon's own `RibbonMesh`, so the one draw
that wants it draws the cartoon too. `GAWPApp` sets it from
`built.surfaceInRibbon`, and `SceneRenderer` sets that flag from
`m.append(...)`, which returns true both when the surface goes in alone
and when it is merged over a cartoon. The comment beside it calls that
*"the surface alone in the ribbon buffer"*. It never meant that.

**Why it was permanent.** The garbage read can be any float in any one
channel. When it is not a number the pixel's radiance is not a number, and
a NaN entering a running average stays there for every sample that
follows. That is why 2048 samples removed a quarter of it and no more, and
why pinning the seed changed nothing: no part of this is random.

**Why last night's clamp bounded it without curing it.** Metal's `min` is
`y < x ? y : x`, so `min(NaN, 3.0)` is NaN and `min(Inf, 3.0)` is 3.0. The
clamp caught the finite garbage and passed the NaN, which is exactly the
measured result: 6.3–7.3 fireflies down to 2.4–2.5, and still two states.
The clamp has been removed and the figure measured without it: 0.3
fireflies and grain 1.80, identical to the clamped build. It was doing no
work once the cause was gone, and a mitigation justified by a disproved
theory does not get to stay on the strength of having once looked useful.

### What measured it, after nineteen theories had not

Every earlier instrument compared the two states at the END of the settle,
where every input is identical, and closed a theory a build. The reading
that broke it open cost nothing: the speckle rate AS the samples
accumulate.

| run | grain | speckle against sample count |
|---|---|---|
| clean | 1.87 | 14:5.0 → 44:1.1 → 164:0.3 → 260:0.3 |
| clean | 1.87 | 21:3.8 → 65:0.9 → 129:0.5 → 259:0.3 |
| speckled | 2.32 | 16:5.3 → 70:3.4 → 138:2.6 → 260:2.4 |
| speckled | 2.43 | 20:6.6 → 70:3.8 → 146:2.8 → 258:2.7 |

Both states start equally speckled. One converges away and the other
stalls at a floor. Dilution of a fixed early contribution would take 2.6
at 138 samples to 1.4 at 260; it read 2.4. Raising the ceiling to 2048
settled it: a speckled run went 2.7 at 136 samples to 2.0 at 2048, while
clean runs sat at 0.2. **Fifteen times the samples removed a quarter of
it, so the bad pixels were being re-contributed at every sample and were
never fireflies at all.** That one fact killed the premise the whole hunt
had been built on.

The picture named the mechanism. The saved frames, counted for strict
local maxima: the clean frame has NONE, the speckled frame has 199, all
199 with a channel at 250 or above and not one of them near-grey. Against
the clean frame at the same coordinates:

    (607,220)  255,40,1    ->  42,37,1
    (537,230)  255,48,0    ->  53,46,0
    (411,234)  255,67,57   ->  0,58,50
    (621,234)  255,36,255  ->  32,36,6

Green is identical between the two frames and red jumps by 213. Extra
light scales every channel; this does not. A single channel pinned at the
maximum while its neighbours arrive correct is a per-channel value, which
is a memory read and not a lamp.

Then the counters, which is where it stopped being an argument:

| build | out-of-range slots a run | non-finite samples | grain |
|---|---|---|---|
| before | ~1,500,000 | 4237 on the run that speckled, 0 on each that did not | 1.87 or 2.3x |
| slot read bounded | ~1,500,000 | 0 | 1.84 every run |
| branch fixed | 0 | 0 | 1.80 every run |

The non-finite count broke down as r 1446, g 0, b 2864 — green exactly
nought, which is the same per-channel signature the frames showed.

### What ships

**The test the comment asserted.** All three corners must be fractional
AND name the same other slot, which is what `SurfaceBuilder` writes on a
band triangle and what a cartoon cannot write. No new uniform: the
invariant was always checkable from the three values already to hand.

**The same test in the vertex shader**, because the raster path has the
same overload and drew the cartoon blended toward a clamped palette edge
whenever a surface was present. A cartoon vertex packs a whole number, so
its own value is the test, and deciding the branch on it rather than on
the uniform fixes a second thing at the same time: a cartoon vertex that
reached the seam branch also lost its selection flag and its pick id to
the two zeroes inside it, so a selected residue under a surface drew no
glow while the view moved and drew one the moment the traced frame took
over. The tracer tested `floor` and this did not. Picking itself was
never affected — the pick pass sets the band to zero and says why.

**A bounded palette read that counts what it had to bound**, and an
interaction check that REFUSES on a non-nought count rather than printing
it. Every slot GAWP writes comes from a `UInt8` and the buffer is padded
to 256, so nought is the only correct answer — and when the answer was 1.5
million a run, nothing asked. Proved capable of failing: with the old
condition restored the check refuses at 1,525,567.

### What this cost, and the lesson that is not about ribbons

Nineteen explanations closed by measurement over two days, two "fixes" that
did nothing, one of them green ten runs running. The defect was in a line
whose own comment stated the invariant it violated, three lines above a
buffer index with no bound on it, in a branch whose enabling flag was
documented as dangerous and guarded by a condition that did not mean what
its comment said.

Three of this project's own rules would each have found it on day one.
**Invert every check** — the slot index had never been inverted, and one
positive control reported 1.5 million faults. **Guards that cannot fail** —
"told apart by the draw that set the uniform" is a guard, and nothing ever
asked whether that draw was only the surface. **Read the file named for
it** — the defect is in the colour-boundary blend, and `ColourBoundary`
was read for its arithmetic and never for who reaches it.

And one new one. Every instrument until the trail measured the FINISHED
picture, because that is where the defect is visible. The finished picture
is where a defect is *least* distinguishable: fourteen mechanisms produce
the same end state and one of them produces a different path to it.
Measuring the approach rather than the arrival separated noise that
averages out from a value that never does, and that distinction was the
whole answer.
