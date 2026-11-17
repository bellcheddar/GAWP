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
