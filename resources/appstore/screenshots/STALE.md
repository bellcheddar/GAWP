# What still needs re-shooting, and why it stopped

Rewritten 2026-12-29. The 2026-12-10 entry said every capture was blocked
behind a locked Mac. That is no longer the constraint, and the fix was not
to wait for the screen.

## Done — all ten captures, with the screen off

Marc, 2026-12-29: *"i want full independency from the screen going
forward"*.

`scripts/storeshots.sh` renders the whole application offscreen through
`ImageRenderer`, which draws at scale 2 regardless of the physical display:
1440x900 points comes out 2880x1800 pixels on a 1920x1080 scale-1 panel,
with no window, no focus and no unlock. The eight App Store captures and
the website's own two (`resources/site/full`, GLP-1R) are all generated
that way and all re-made on 2026-12-29.

`shots.sh` — which drives a real window and reports `the session is LOCKED`
— is no longer how either set is taken.

### What that cost, and what it caught

The old captures were a window photographed by hand. The new ones are the
same application rendered twice per shot, and making the second route work
exposed defects the first route hid, every one of them real in the shipping
app:

* **The margin column never drew.** Its gate read the raw `@State`
  structure while four other surfaces read the snapshot fallback — one
  surface out of step with four.
* **`ScrollView` draws nothing under `ImageRenderer`.** Three surfaces had
  it: the script column, the help page, and the interactions panel. The
  third is why `03-contacts.png` had an empty box where its contact list
  belongs. The substitution now has a name — `ScrollViewOrNot` — instead of
  a fourth copy.
* **`motifSource` was never set** on either annotate path. `LoadOrientation`
  branches on it, so no fetched annotation could orient anything: 7LCJ came
  out lying on its side under a caption promising its extracellular domain
  was at the top. The legend read `motifs` where it should have read
  `KLIFS motifs`.
* **`gawp-cli` never asked for the biological up direction.** The app did.
  One structure, two binaries, two different figures — 1BNA stood upright
  in the window and lay across the diagonal in the tool.
* **`--script` meant two different things**, and they raced: the margin's
  script for a snapshot, and a harness mode that runs the script and exits.
  `05-surface.png` lost the race, wrote nothing, exited 0, and the
  generator copied the previous shot — a picture of 4AMJ that was the right
  size, not a flat field, and passed `shot-check.sh`. The generator now
  deletes its output first and fails loudly if it does not reappear.

## Still not done — the README images

`docs/images/gawp-splash.png`, `docs/images/gawp-1atp.png` and the six
under `docs/images/panels/`. All dated 2026-12-04, all showing the old
column, and **nothing scripts them**: they were cut by hand, which is why
they rot.

The 2026-12-10 note said the hard part was the per-tab panel crops, because
a `.gawp` script cannot choose a feature tab, and that the honest answer was
*"the app gains a flag that opens a named tab"*. That flag now exists:
`--panel <name>` takes a `MarginSection` and is what makes `03-contacts.png`
a picture of the contacts rather than a second copy of `02-ligand.png`. A
README generator can be written on top of it and `storeshots.sh`, which
already takes `OUT` and `SCRIPTS`.
