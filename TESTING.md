# Testing GAWP

A short, honest list of what to try and what is not there yet. If something
below is wrong, that is the bug — the point of this file is that nothing in it
should surprise you.

## Getting it running

```bash
scripts/bundle.sh          # build/GAWP.app, ad-hoc signed, sandboxed
open build/GAWP.app
```

**Open it with `open`, not by running the binary directly.** Both work, but a
bundle signed with a real Developer ID poisons macOS's `secinitd` for its
bundle identifier and then hangs on direct execution; `open` goes through
LaunchServices and is unaffected. `sudo killall -9 secinitd` clears it. This
is a macOS behaviour, reproduced every time GAWP is signed, and is recorded in
`BENCHMARKS.md` rather than worked around.

For a signed, notarization-ready build:

```bash
GAWP_SIGN_IDENTITY="Developer ID Application: …" scripts/bundle.sh
# prints:  notarize  $TMPDIR/GAWP-notarize.zip
```

## The five minutes that cover most of it

1. **Open the app.** The empty canvas says how many structures ship inside it.
2. **⌘K, then `load 1ubq`.** It should open as a rainbow cartoon, not as grey
   spheres, and the two lines that did it should be in the script — ⌘2.
3. **Click `cartoon`, `sticks`, `surface` in the left rail.** Each writes the
   statement it means into the script. A button here is a way of typing.
4. **Drag to orbit.** The scale bar bottom right should change its number and
   not its length.
5. **Click an atom.** The inspector names the residue, top right.
6. **⌘K, `colour the protein by B-factor`.** A legend appears bottom left.
7. **⌘E.** The figure saves on a **white** ground with the legend drawn and
   the script embedded in the PNG. `gawp-cli regenerate figure.png` rebuilds
   it from the file alone.
8. **⌘K, `load 1bna`.** A B-DNA duplex with filled base rings, not two wires.
   Every base should be visibly **joined to its strand** — a rung leaving the
   tube, the ribose ring filled, then the base. Then try the other three
   shapes, which are the ones PyMOL, ChimeraX and Mol\* offer:
   `show the nucleic acid as cartoon with base blocks`,
   `show the nucleic acid as cartoon with a base ladder`,
   `show the nucleic acid as cartoon without bases`.
9. **⌘K, `use the Ink style`.** Cross-hatched shading with cel outlines — and
   the rainbow legend from step 2 disappears, because the sheet repaints every
   atom one colour and a legend over a flat figure describes nothing.
10. **⌘K, `look at the protein from the top`.** Six directions: front, back,
    left, right, top, bottom.

## What is deliberately not there

Each of these is a decision or a known gap, not a defect:

| | |
|---|---|
| `lasso` and `measure` on the rail | **built.** Drag a loop with the lasso and it writes the `select` line you could have typed; click two residues with measure and it writes `measure the distance between … and …`. Each still explains itself when picked. |
| Artist styles (molart) | **one of them.** `use the Ink style` gives a cel-shaded cartoon with outlines and cross-hatched shading. The post-process stage it needs now exists (`with hatching`); the remaining painter styles are presets on it and are not written. |
| Tier C / `with shadows` | traces **spheres, cartoons and both together**. The ribbon's own triangles go into the acceleration structure, so a traced cartoon is the cartoon on screen. A SURFACE is still refused with the reason: there is no mesh for one, and tracing the atoms under it would hand back a space-filling model under the name of a surface. Tracing also runs LIVE — the viewport rasters while you drag and refines by path tracing once the camera stops. |
| Timeline over MD | **works for DCD.** Load the structure first, then open the `.dcd` — a trajectory carries no topology, so it attaches to what is loaded and its frames become models. XTC is still not read: its compression is several hundred lines of bit-level code whose failure mode is coordinates that are plausible and wrong. **The DCD reader has not been checked against a file written by CHARMM or NAMD** — only against files written from the published layout — so a real trajectory is the first real test. It refuses loudly rather than guessing when anything does not match. |
| Nucleic acid cartoons | all four base shapes are there, each joined to the backbone, and `with a base ladder` spans Watson–Crick pairs as ChimeraX's `ladder` does — a base with no partner gets a half-rung, its `showStubs`. Pairing is found from GAWP's own hydrogen-bond criteria (two or more bonds between two bases that are not sequence neighbours), so a **non-canonical pair** — Hoogsteen, wobble, a G-quadruplex — is paired only if it satisfies those; nothing looks for base-pair *families* or reports which kind a pair is. |
| Network | there is none, by design. No entitlement, no fetch. `gawp-cli fetch` is the audited path and is not in the app. |

## What to report, and what it needs

A bug report that moves fastest carries **the script**. Every figure GAWP
exports has its script inside it, so attaching the PNG is usually enough. If
the app is misbehaving before a figure exists, ⌘2 and copy the script panel.

The two things worth saying loudest:

- **A figure that is wrong rather than ugly.** GAWP's whole claim is that the
  picture matches the script. Anything where it does not is the most important
  class of bug here, and it outranks anything cosmetic.
- **A number you measured off the screen that turned out wrong.** The scale
  bar, the legend's range, a residue identifier in the inspector. These are
  claims, and a wrong claim is worse than a missing one.
