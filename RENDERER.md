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
