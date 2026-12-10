# What still needs re-shooting, and why it stopped

Written 2026-12-10, after the right-column change (switch at the top, model
panel pinned to the foot, three equal multifunction panels, a Ramachandran
plot that fills its panel). Every capture of the app made before today
shows the OLD column and is wrong in a way a reader will notice.

## Done — 7 of 8 App Store captures

01, 02, 03, 05, 06, 07, 08 were re-shot at 12:23–12:27 and show the new
column. Checked by eye, not just by exit code.

## Not done — and NOT because of the app

**`04-gpcr-helices.png` is still the 09:07 capture.** `shots.sh` reports:

    screen    the session is LOCKED, so no application can take
              focus and anything needing the window will decline
              to measure.

That is the whole of it. The script is correct, the app is correct, and the
shot fails reproducibly for as long as the Mac is locked. Unlock it and
run:

    GAWP_SHOTS_DIR="$PWD/resources/appstore/screenshots" \
      ./scripts/shots.sh 04-gpcr-helices \
      resources/appstore/screenshots/scripts/04-gpcr-helices.gawp

## Also waiting on the same unlock

* **The web copies** under `resources/site/web/img/`. They are derived from
  the eight captures above, and deriving seven new ones and one from this
  morning would put a picture of the old column on the live site next to
  seven of the new one. That is worse than leaving all eight alone, so the
  derivation and the deploy wait for 04.

* **The eight README images** — `docs/images/gawp-splash.png`,
  `docs/images/gawp-1atp.png` and the six under `docs/images/panels/`. All
  dated 2026-12-04, all showing the old column, and **nothing scripts
  them**: they were cut by hand, which is exactly why they are six days
  stale and why the site copies rotted the same way before them.

  They need a generator before they need a re-shoot. Writing one blind,
  while the screen is locked and it cannot be run even once, is how an
  untested script gets committed and believed — so it is written down here
  instead of guessed at. The hard part is the per-tab panel crops: a
  `.gawp` script cannot choose a feature tab, so the generator either
  drives the tab bar by click (the `osascript … click at` path used to
  check the layout today) or the app gains a flag that opens a named tab,
  which is the more honest of the two and testable from the gate.
