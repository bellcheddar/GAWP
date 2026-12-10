# These eight predate the framing ruling

Shot 2026-12-10 at 03:55 from build 71, and the framing changed at 07:00 the
same morning: `Camera.frame` now fits a sphere about the pivot so that no
rotation can clip the figure (Marc's ruling of 2026-12-10, `BUILD.md` §8).
Every figure in these eight is therefore larger than the app now draws it —
1UBQ's went from 716×464 pt to 495×320, about a third smaller.

Nothing else about them is wrong: they came from one binary, both network
shots answered (KLIFS motifs in `01-kinase-motifs`, AlphaFold pLDDT in
`06-predicted`), and they are the right size and colour space.

## Why they were not re-shot the same morning

`scripts/shots.sh` photographs the real window with `screencapture -l`, and
the screen locked during the gate run that followed the ruling. A locked
session gives no application focus, so the script declines rather than
photograph a black rectangle. The offscreen `--storeshot` path exists but it
is the lookalike this repository rejected for the store set, so it was not
substituted.

## What to run when the screen is unlocked

    ./scripts/shots.sh                # all eight, from one binary
    python3 scripts/site-images.py    # the 1280-wide web copies
    ./scripts/deploy-site.sh          # publishing is a separate act
    rm resources/appstore/screenshots/STALE.md

The second line is the one that was missed on 2026-12-10: the captures were
re-shot and `resources/site/web/img/*.png`, which `site-images.py` derives
from them, stayed at their 2026-12-04 versions. A re-shoot is not finished
until the web copies and the live site have caught up.
