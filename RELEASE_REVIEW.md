# G4 — v1 release review

**Prepared 2026-11-18 for Marc's decision.** `BUILD.md` §6 names G4 a real stop,
so this assembles the four things §279 asks for and states plainly what I could
not verify. It is material for a decision, not a decision.

---

## 1. Benchmark table

| Measurement | Spec | Measured | |
|---|---|---|---|
| Tier A frame, 2M atoms @ 1920×1080 | ≤ 8.3 ms (`RENDERER.md` §2) | **2.36 ms** median, 3.08 ms p95 | 3.5× margin |
| Throughput | — | 849k atoms/ms | |
| GPU resident per atom | ≤ 20 B (`BUILD.md` 2.4) | **17.2 B** worst of 110 real structures | 0 over budget |
| SDF brick | one 2 KB page (`RENDERER.md` §3) | exactly 2048 B | storage = bricks × 2 KB |
| Alignment, identical sequences | — | 0.36–0.95 Å RMSD on four real homolog pairs | textbook |
| `align` → `unalign` | bitwise identical | holds on 4 proteins, 1–2 chains | |
| Corpus, longest example | ≤ 128 tokens | **max exactly 128**, 0 over of 250,000 | |
| Planner load / plan | "on demand" (`LLM.md` §3) | 2.9 s / 1.5 s, 16 GB MoE | |
| `swift test` | green, no skips | **700 tests, 0 failures, 0 skips** | incl. GPU timing |

## 2. Eval report — `gawp_qwen3-1.7b_250k_r6_fused` (bf16)

| Gate | Threshold | Value | |
|---|---|---|---|
| grammar validity | ≥ 100.00% | **100.00%** | PASS |
| exact match | ≥ 99.00% | **100.00%** | PASS |
| execution equivalence | ≥ 99.50% | **100.00%** | PASS |
| held-out family | ≥ 95.00% | **100.00%** | PASS |
| silent wrong-residue | ≤ 0.00% | **0.00%** | PASS |
| ambiguity ask-rate | ≥ 90.00% | **100.00%** | PASS |
| adversarial | ≥ 95.00% | **96.86%** | PASS |

n = 2,800 cases across four separately-bucketed populations. Two-pass decoding
(free decode; the parser-derived mask consulted only where the grammar rejects
the result): 0 repairs on `valid`, `test` and `heldout-family`, 9 of 700 on
`adversarial`.

**Task 3.9 — keep bf16.** 4-bit regresses exact match by **2.14 points**
(100.00% → 97.86%), outside the ≤1 point tolerance. The only clean comparison in
the project: same corpus, splits, decoder and seeds, differing only in precision.

## 3. Figure comparison against PyMOL for the same scene

**Verified: the `GRAMMAR.md` §12.1 PyMOL script converts to the committed GAWP
figure line for line, byte-identical.**

```
$ diff <(gawp-cli convert fixtures/pml/figure3.pml) fixtures/figure3.gawp
IDENTICAL
```

Both describe the same scene: protein as cartoon at 60% transparency, ATP as
sticks with yellow carbons, sidechains within 4.5 Å with cyan carbons, hydrogen
bonds measured, camera on ATP, 1200×900 export.

**What I could NOT do: render either and compare the images.** That needs a
running app, and there is none (§4). The *scene* equivalence is established; the
*visual* comparison §279 asks for is outstanding and is a real part of this gate.

## 4. The `INTERFACE.md` §7.3 Python tells

§7.3 says "re-run this list against the real app". **Five of the eight are
decided by values rather than appearance and are now asserted on every commit**
(`PythonTellsTests`). Three need eyes on a running app.

| # | Tell | Status |
|---|---|---|
| 1 | 16px icons, three rows deep | **PASS** — one set at 17px, single 1.6 stroke |
| 2 | Grey gradient headers, 1px bevels | **needs eyes** |
| 3 | Tabbed panels, tree widgets | **PASS** — tabs derived from session contents; absent, not disabled |
| 4 | A modal dialog per parameter | **needs eyes** |
| 5 | 11px font, no hierarchy | **GAP — nothing encodes a type scale** |
| 6 | Inconsistent padding | **PASS** — 8pt grid, `snap`/`isOnGrid`, idempotent |
| 7 | No animation, or stutters | **partial** — 8.3 ms budget met with 3.5× margin; smoothness needs the app |
| 8 | Dark theme = inverted light theme | **PASS** — 0 of 7 greys is the other's complement; depth ramp *reverses*; light gains chroma |

Tell 8 is the one most easily faked, so it is measured rather than asserted:

```
role              dark  light  100-dark  inversion?
viewportGround       8     97        92     no
chromeGround        14     93        86     no
text                95     16         5     no
…  0 of 7 roles is a numeric inversion
```

---

## 5. The finding this review exists to surface

**There is no app.** The build produces eight libraries and a CLI. There is one
`NSViewRepresentable` (`MetalCanvas`, 157 lines), no app target, no `.xcodeproj`.

`INTERFACE.md` §8 is explicit: *"Canvas — proves the Metal renderer. Script —
proves the grammar. **Together these two are v1.**"*

The chrome, command layer and script workspace exist as **behaviour models**
(`Shell.swift`, `CommandLayer.swift`, `ScriptWorkspace.swift`, `Theme.swift`)
with their own stated rationale — *"the behaviour §2 and §7 specify is
checkable, and checking it in a view means not checking it"* — and they are
tested. That decision looks right to me. But the models are not a shippable
application, and `BUILD.md`'s task list never asked for one: task 3.10's
criterion is "no state change without a script line (**instrumented**)", which
the model satisfies without a rendered panel.

So: **BUILD.md's phases are complete, and completing them does not produce the
v1 INTERFACE.md describes.** That is a gap between two specs, not a failure of
either, and resolving it is a scope decision rather than a build step — which is
exactly the kind of thing §6 reserves for you.

### What I would do next, if you want it

1. An app target wrapping `MetalCanvas` plus the script workspace model — the
   smallest thing that makes tells 2, 4 and 7 checkable and the figure
   comparison possible.
2. A type scale in `Theme.swift`, closing tell 5.
3. The PyMOL side-by-side render, once there is something to render with.

## 6. Also outstanding

- **`ml/.venv`** — rebuildable, still syncing to iCloud. Deleting it is
  destructive and outside my authorisation.
- **The schedule is too long.** r6's validation degraded from 0.000 at step 500
  to 0.017 at 900 while train loss sat at zero from 550. The 500-step checkpoint
  is retained. Cutting iterations is the next experiment, and I did not run it
  because it would have moved a second variable.
