#!/usr/bin/env python3
"""
Build gawp.mdeller.com into `resources/site/web/`.

**WHY A GENERATOR AND NOT A PAGE.** Three things on this site are also
things in the application: the grammar, the privacy policy and the support
answers. Written out by hand, each becomes a second copy that is correct on
the day it is pasted and wrong on the day the app changes — which is the
failure this repository has already had once, with the privacy policy: on
2026-12-04 the served copy was missing two of the hosts it claimed, in its
own first sentence, to list.

So nothing load-bearing here is typed into the page:

  * the verb table comes from `gawp-cli grammar`, which prints
    `HelpContent` — the model behind the app's OWN help screen, built from
    `Verb.allCases` and the menu catalogue. A verb added to the grammar
    appears on this page without anyone remembering to add it.
  * the six multifunction panels come from the same place.
  * Privacy and Support are rendered from the markdown in
    `resources/appstore`, and are published BOTH as tabs and as pages of
    their own at /privacy and /support, which is what Apple is given.
  * the bundled-structure count is counted, not written.
  * the sources row comes from `gawp-cli connectors --json`, which prints
    `Connectors.all` — the same manifests the resolver fetches through and
    the egress ledger records. Until 2026-12-05 that row was eight
    hand-written `<div>`s while GAWP shipped twelve connectors, so the site
    had been silently wrong about RCSB Model Server, PDBe validation, the
    Chemical Component Dictionary and the local filesystem for as long as
    each had existed. A hand-typed list cannot disagree with anything.

What IS written here is the prose around them, and the figures, which are
photographs of the running app taken by `scripts/shots.sh`.

    ./scripts/make-site.py            write resources/site/web
    ./scripts/make-site.py --check    fail if it is not current (CI)
"""

from __future__ import annotations

import html
import json
import pathlib
import re
import subprocess
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from mdlite import blocks, inline          # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
WEB = ROOT / "resources/site/web"
IMG = WEB / "img"

APP_STORE = "https://apps.apple.com/app/id6837992059"

# **THE DIRECT DOWNLOAD, AND WHY IT IS A FILE AND NOT A CONSTANT.**
#
# Marc, 2026-12-10: a download button beside the App Store one. The button
# therefore has to name a version, a size and a file that EXISTS, and a
# constant in this script would go stale the moment a release did not
# update it — which is the failure `site-images.py` was written to stop in
# the pictures. `notarize.sh` produces the artefact and this manifest is
# written beside it, so the page can only claim what a release actually
# built. No manifest, NO BUTTON: a store-only page is the truth when there
# is nothing to download, and a button that 404s is worse than none.
DOWNLOAD_MANIFEST = ROOT / "resources/site/download.json"

def download() -> dict | None:
    if not DOWNLOAD_MANIFEST.exists():
        return None
    import json
    d = json.loads(DOWNLOAD_MANIFEST.read_text())
    for k in ("version", "file", "bytes"):
        if not d.get(k):
            raise SystemExit(f"site      download.json has no {k}")
    return d


# **THE SIZE IS NOT SPELLED HERE ANY MORE.** It was, and so was the same
# number in `readme-download.py`, which is how the button said 28 MB of a
# 27.6 MB file. `download_manifest.megabytes` is the only definition now,
# and `readme-download.py --check` is what keeps the README honest to it.
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from download_manifest import megabytes  # noqa: E402
REPO = "https://github.com/bellcheddar/GAWP"
EMAIL = "marc@marcdeller.com"

SPELLED = {10: "Ten", 11: "Eleven", 12: "Twelve", 13: "Thirteen",
           14: "Fourteen", 15: "Fifteen", 16: "Sixteen", 17: "Seventeen",
           18: "Eighteen", 20: "Twenty", 24: "Twenty-four",
           25: "Twenty-five", 26: "Twenty-six", 27: "Twenty-seven",
           28: "Twenty-eight", 29: "Twenty-nine", 30: "Thirty",
           31: "Thirty-one", 32: "Thirty-two", 33: "Thirty-three",
           34: "Thirty-four", 35: "Thirty-five", 36: "Thirty-six"}


def spelled(n: int) -> str:
    # **A MISSING ENTRY USED TO RETURN THE DIGIT, QUIETLY.** The fixture
    # count went to 29, which was not in the table, and `spelled` handed
    # back "29" — a numeral in the middle of a sentence where every other
    # count is a word, on the App Store listing, with nothing failing.
    # The listing is the one output nobody re-reads before a release, so
    # the gap has to shout.
    if n not in SPELLED:
        raise SystemExit(
            "make-site: no spelling for %d. Add it to SPELLED; the "
            "listing prose needs a word, not a numeral." % n)
    return SPELLED[n]


# ── the three facts that are counted rather than written ──────────────

def bundled_count() -> int:
    """`.cif` only, matching `GAWPApp.bundledSamples` and the store test."""
    return len(list((ROOT / "fixtures/cif").glob("*.cif")))


def cli() -> pathlib.Path:
    """The gawp-cli binary — THE NEWEST ONE, not a fixed preference.

    `ci.sh` builds debug and release, and they are built minutes apart.
    Preferring release found a binary from before the subcommand this
    script calls existed, and the failure was an exit status 2 from a
    usage message nobody saw.
    """
    built = [ROOT / rel for rel in
             [".build/release/gawp-cli", ".build/debug/gawp-cli"]]
    built = [p for p in built if p.exists()]
    if not built:
        raise SystemExit(
            "site      no gawp-cli in .build — run `swift build` first.\n"
            "          The grammar page is generated from the shipping\n"
            "          grammar; there is deliberately no written fallback.")
    return max(built, key=lambda p: p.stat().st_mtime)


def grammar() -> dict:
    out = subprocess.run([str(cli()), "grammar"], check=True,
                         capture_output=True, text=True).stdout
    return json.loads(out)


def connectors() -> list[dict]:
    """Every data source GAWP can reach, from the shipping manifests.

    `requests` is the connector's own answer to "does this ask anything of
    anybody" — the local-filesystem connector is declared like the rest so
    the egress ledger sees it, and it contacts nothing. Filtering on that
    field rather than on `id != "local"` keeps the rule about egress and
    not about a name.
    """
    out = subprocess.run([str(cli()), "connectors", "--json"], check=True,
                         capture_output=True, text=True).stdout
    return json.loads(out)


# ── small HTML helpers ────────────────────────────────────────────────

def esc(text: str) -> str:
    return html.escape(text, quote=True)


def figure(name: str, alt: str, caption: str, eager: bool = False) -> str:
    """One screenshot.

    `loading="lazy"` on everything but the two figures above the fold:
    five of the seven live on tabs that are `display:none` until clicked,
    and without it every one of them is fetched before the first tab has
    finished drawing.
    """
    load = "" if eager else ' loading="lazy"'
    return (f'<figure><img src="img/{name}.png" alt="{esc(alt)}"{load} '
            f'width="1280">\n'
            f"<figcaption>{caption}</figcaption></figure>")


def doc(md_path: str) -> str:
    """A markdown document as the body of a `.doc` section.

    Rendered into this page's own classes. The `# ` title is dropped: the tab already names the page.
    """
    md = (ROOT / md_path).read_text()
    # **THE VERSION A POLICY APPLIES TO IS NOT A LITERAL.**
    #
    # `privacy-policy.md` carried "version 1.77" by hand. On the day 1.78
    # shipped, the download button on that same page said 1.78 and the
    # policy line under it said 1.77 — one page making two claims about
    # which build it describes, and nothing in the gate able to tell.
    # Apple is given this document.
    #
    # The DATE stays hand-written, because it is the date the text last
    # changed and only a human knows that. The version is substituted from
    # the same manifest the download button reads, so the two cannot
    # disagree again.
    d = download()
    if d and d.get("version"):
        md = re.sub(r"(version )\d+(?:\.\d+)*(?=[.,*\s])",
                    r"\g<1>" + d["version"], md)
    body, lede_done = [], False
    for kind, lvl, payload in blocks(md):
        if kind == "h" and lvl == 1:
            continue
        if kind == "h":
            tag = "h2" if lvl == 2 else "h3"
            body.append(f"<{tag}>{inline(payload)}</{tag}>")
        elif kind == "p":
            if not lede_done and payload.startswith("*") \
                    and payload.endswith("*"):
                body.append(
                    f'<p class="stamp">{inline(payload.strip("*"))}</p>')
            else:
                body.append(f"<p>{inline(payload)}</p>")
            lede_done = True
        elif kind == "ul":
            items = "\n".join(f"<li>{inline(x)}</li>" for x in payload)
            body.append(f"<ul>\n{items}\n</ul>")
        elif kind == "table":
            rows = [r.strip("|").split("|") for r in payload]
            head = "".join(f"<th>{inline(c.strip())}</th>" for c in rows[0])
            cells = [f"<tr>{head}</tr>"]
            for r in rows[2:]:
                cells.append("<tr>" + "".join(
                    f"<td>{inline(c.strip())}</td>" for c in r) + "</tr>")
            body.append('<div class="tablewrap"><table>\n'
                        + "\n".join(cells) + "\n</table></div>")
    return "\n".join(body)


# ── the stylesheet ────────────────────────────────────────────────────
#
# **IT IS ALSO THE HIT COUNTER.** mdeller.com counts a visit by watching
# nginx's log for one request that only a rendering browser makes
# (`apps.json`'s "beacon" field); the HTML document itself is no good,
# because every scanner on the internet fetches that. This stylesheet is
# the request, which is why `deploy/nginx-gawp.conf` serves it
# `no-cache, must-revalidate` rather than with the year-long cache the
# images get: a revalidation still logs a line, an `immutable` copy in the
# browser logs nothing and the returning reader is invisible.

CSS = """/* gawp.mdeller.com — generated by scripts/make-site.py, do not edit. */
/* **DARK IS THE DEFAULT, NOT THE SYSTEM'S CHOICE.** Marc, 2026-12-05:
   *"add a dark/light switcher and default load to dark"*. So the bare
   :root carries the dark tokens and light is opted into, rather than the
   page following `prefers-color-scheme` — every figure on it is a
   screenshot of a dark application, and the page should look like the
   thing it is selling. The switcher writes `data-theme` on <html> and
   remembers it; a head script applies the stored value before first
   paint, so a reader who chose light never sees a dark flash. */
:root{
  --bg:#0d1014; --surface:#151a21; --surface-2:#1d242d; --ink:#e9eef5;
  --ink-2:#93a2b6; --line:#293342; --brand:#7ab8ff; --brand-ink:#a8d0ff;
  --brand-soft:#132536; --ok:#4fd1a5; --on-brand:#0d1014;
  --mono:'Roboto Mono',ui-monospace,SFMono-Regular,Menlo,monospace;
  --sans:'Inter',-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif;
  color-scheme:dark;
}
:root[data-theme="light"]{
  --bg:#fcfdff; --surface:#ffffff; --surface-2:#eef3f9; --ink:#0f1722;
  --ink-2:#55657b; --line:#d7e1ee; --brand:#1e73be; --brand-ink:#15568f;
  --brand-soft:#e9f2fb; --ok:#0a7f5c; --on-brand:#ffffff;
  color-scheme:light;
}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--ink);font-family:var(--sans);
  font-size:16px;line-height:1.62;-webkit-font-smoothing:antialiased}
h1,h2,h3,h4{text-wrap:balance;line-height:1.16;margin:0}
h1{font-size:clamp(31px,5.2vw,52px);font-weight:800;letter-spacing:-.03em}
h2{font-size:clamp(23px,3.1vw,32px);font-weight:700;letter-spacing:-.022em}
h3{font-size:19px;font-weight:700;letter-spacing:-.012em}
h4{font-size:15px;font-weight:700}
p{margin:0}
a{color:var(--brand)}
code,.mono{font-family:var(--mono)}
.wrap{max-width:1080px;margin:0 auto;padding-left:16px;padding-right:16px}
.eyebrow{font-size:11px;font-weight:700;letter-spacing:.14em;
  text-transform:uppercase;color:var(--brand)}
.lede{font-size:clamp(17px,2.1vw,20px);color:var(--ink-2);max-width:64ch}
.skip{position:absolute;left:-9999px}
.skip:focus{left:8px;top:8px;z-index:50;background:var(--surface);
  padding:9px 14px;border-radius:8px;border:1px solid var(--brand)}
/* masthead and tabs */
.mast{position:sticky;top:0;z-index:30;background:var(--surface);
  border-bottom:1px solid var(--line)}
.mast-in{display:flex;align-items:center;gap:14px;padding-block:11px;
  flex-wrap:wrap}
.logo{display:flex;align-items:center;gap:10px;text-decoration:none;
  color:var(--ink);flex:none}
.logo img{width:34px;height:34px;border-radius:8px;display:block}
.logo b{font-size:19px;font-weight:800;letter-spacing:-.02em;display:block}
/* **THE BACKRONYM UNFOLDS FROM THE FOUR LETTERS ABOVE IT.** The initials
   are always there; each tail is wiped in with clip-path, which reserves
   its space and so cannot reflow the masthead mid-animation. The whole
   string is in the markup, so a reader with motion reduced, with the
   animation between cycles, or with the stylesheet unloaded gets the same
   sentence. */
.backro{font-size:11px;color:var(--ink-2);font-family:var(--mono);
  display:block;line-height:1.25;white-space:nowrap}
.backro i{font-style:normal;color:var(--brand);font-weight:700}
.backro em{font-style:normal}
@media (prefers-reduced-motion:no-preference){
  .backro em{display:inline-block;clip-path:inset(0 100% 0 0);
    animation:unfold 15s ease-in-out infinite}
  .backro span:nth-of-type(2) em{animation-delay:.45s}
  .backro span:nth-of-type(3) em{animation-delay:.9s}
  .backro span:nth-of-type(4) em{animation-delay:1.35s}
  .backro span:nth-of-type(5) em{animation-delay:1.8s}
}
@keyframes unfold{
  0%{clip-path:inset(0 100% 0 0)}
  7%,84%{clip-path:inset(0 0 0 0)}
  93%,100%{clip-path:inset(0 100% 0 0)}
}
@media (max-width:620px){.backro{display:none}}
.appearance{appearance:none;flex:none;width:34px;height:34px;padding:0;
  border:1px solid var(--line);border-radius:9px;background:var(--surface);
  color:var(--ink-2);cursor:pointer;display:grid;place-items:center}
.appearance:hover{color:var(--brand);border-color:var(--brand)}
.appearance svg{width:17px;height:17px;display:block}
.appearance .t-sun{display:block}
.appearance .t-moon{display:none}
:root[data-theme="light"] .appearance .t-sun{display:none}
:root[data-theme="light"] .appearance .t-moon{display:block}
.tabs{display:flex;gap:3px;overflow-x:auto;flex:1;min-width:0;
  scrollbar-width:none}
.tabs::-webkit-scrollbar{display:none}
.tabs a{text-decoration:none;color:var(--ink-2);font-size:14px;
  font-weight:600;padding:8px 13px;border-radius:8px;white-space:nowrap}
.tabs a:hover{color:var(--ink);background:var(--surface-2)}
.tabs a[aria-current="page"]{color:var(--brand);background:var(--brand-soft)}
/* buttons */
.btn{display:inline-flex;align-items:center;gap:9px;text-decoration:none;
  font-weight:700;font-size:15px;border-radius:11px;padding:13px 20px;
  border:1px solid transparent}
.btn-primary{background:var(--brand);color:var(--on-brand);
  border-color:var(--brand)}
.btn-primary:hover{background:var(--brand-ink);border-color:var(--brand-ink)}
.btn-ghost{background:transparent;color:var(--ink);border-color:var(--line)}
.btn-ghost:hover{border-color:var(--brand);color:var(--brand)}
/* **THE TWO WAYS TO GET IT ARE THE SAME SHAPE.** Marc, 2026-12-10: the
   direct download should be "same size and aligned with the button above
   it". A fixed width rather than content width, because the two labels are
   different lengths and buttons that differ by a few pixels read as a
   mistake rather than as a pair. max-width keeps it honest on a phone. */
.btn-get{width:330px;max-width:100%;box-sizing:border-box;
  align-items:flex-start}
/* **IN THE HERO THEY ARE THE TERMINAL'S WIDTH, NOT 330px.** Marc,
   2026-12-22: the emulator graphic goes to the top of the right column, the
   three buttons go under it, "the same width as the emulator graphic", and
   all three the same height. The width is the grid column's, so it is
   whatever `.term` is and cannot drift from it; `width:auto` lets the grid
   stretch them instead of the fixed pair width winning. */
.hero-get .btn-get{width:auto;max-width:none}
.btn-get svg{flex:none;margin-top:1px}
.btn-get small{display:block;font-weight:500;font-size:11.5px;opacity:.85;
  margin-top:3px;line-height:1.45}
/* **EQUAL HEIGHT BY CONSTRUCTION, NOT BY A MAGIC NUMBER.**
   Both buttons carry a title and exactly two short lines under it, so they
   are the same height because they hold the same shape. The alternatives
   were worse: `align-items:stretch` equalises nothing once the row wraps
   and the buttons stack, which is the case Marc was looking at, and a
   min-height is a floor that the longer label steps straight over the
   moment a release adds a word.
   `nowrap` is the guard on that: the first line to wrap would make one
   button taller than the other, and it would do it silently. `> span` so
   the count nested inside the second line stays inline. */
.btn-get small > span{display:block;white-space:nowrap}
.dl-count{opacity:.9}
.btn small{display:block;font-size:11px;font-weight:500;opacity:.85}
.btn-row{display:flex;gap:12px;flex-wrap:wrap;align-items:center;
  margin-top:22px}
/* **EQUAL HEIGHT BY SHAPE, BECAUSE `1fr` ROWS DO NOT DO IT.** Marc asked
   for all three the same height. `grid-auto-rows:1fr` was the first try and
   it changed nothing, for a reason worth writing down: `1fr` distributes
   FREE space, and a grid whose own height comes from its content has none —
   so each row still sized to its button and the screenshot showed 96px,
   96px, 50px. A `min-height` would have hidden that rather than fixed it,
   and it is the floor the comment on `.btn-get small` already warns about.
   What makes them equal is the same thing that makes the first two equal:
   all three now carry a title and exactly two short lines, so they are the
   same height because they hold the same shape, and they stay equal when a
   release changes a word. Checked by rendering the page headless and
   measuring, not by reading the CSS. */
.hero-get{display:flex;flex-direction:column}
.hero-get .btn-row{display:grid;grid-auto-rows:1fr;gap:10px;margin-top:14px}
/* panels and sections */
.panel{display:none}
.panel.on{display:block}
section{padding-block:44px;border-bottom:1px solid var(--line)}
section:last-of-type{border-bottom:0}
.hero{padding-block:52px 46px}
.hero-grid{display:grid;grid-template-columns:1.05fr .95fr;gap:38px;
  align-items:start}
@media (max-width:880px){.hero-grid{grid-template-columns:1fr;gap:28px}}
.term{background:var(--surface);border:1px solid var(--line);
  border-radius:13px;overflow:hidden}
.term-bar{display:flex;gap:6px;padding:11px 14px;
  border-bottom:1px solid var(--line);background:var(--surface-2)}
.term-bar i{width:10px;height:10px;border-radius:50%;background:var(--line);
  display:block}
.term-body{padding:16px 18px;font-family:var(--mono);font-size:14px;
  line-height:1.95;min-height:132px}
.term-line .v{color:var(--brand);font-weight:500}
.caret{display:inline-block;width:8px;height:16px;background:var(--brand);
  vertical-align:text-bottom;margin-left:2px}
@media (prefers-reduced-motion:no-preference){
  .caret{animation:blink 1.1s steps(1) infinite}}
@keyframes blink{50%{opacity:0}}
.term-state{border-top:1px solid var(--line);padding:11px 18px;
  font-size:12.5px;color:var(--ink-2);font-family:var(--mono);
  background:var(--surface-2)}
figure{margin:0;display:flex;flex-direction:column;gap:8px;min-width:0}
figure img{width:100%;height:auto;border-radius:11px;
  border:1px solid var(--line);display:block}
figcaption{font-size:12.5px;color:var(--ink-2)}
.grid2{display:grid;grid-template-columns:1fr 1fr;gap:22px}
.grid3{display:grid;grid-template-columns:repeat(3,1fr);gap:18px}
.top{align-items:start}
.mid{align-items:center}
@media (max-width:840px){.grid2,.grid3{grid-template-columns:1fr}}
.card{background:var(--surface);border:1px solid var(--line);
  border-radius:12px;padding:18px 20px;display:flex;flex-direction:column;
  gap:8px;min-width:0}
.card p{font-size:14.5px;color:var(--ink-2)}
.spec{background:var(--surface-2);border:1px solid var(--line);
  border-radius:10px;padding:14px 17px;font-family:var(--mono);
  font-size:13.5px;line-height:1.8;overflow-x:auto;white-space:pre;
  color:var(--ink)}
.spec .v{color:var(--brand);font-weight:500}
.spec .c{color:var(--ink-2)}
.steps{counter-reset:s;display:flex;flex-direction:column;gap:14px;
  margin-top:20px}
.step{display:grid;grid-template-columns:30px 1fr;gap:14px;
  align-items:start}
.step i{counter-increment:s;width:30px;height:30px;border-radius:50%;
  background:var(--brand-soft);color:var(--brand);font-style:normal;
  font-weight:700;font-size:13px;display:grid;place-items:center;
  font-family:var(--mono)}
.step i::before{content:counter(s)}
.step p{font-size:15px;color:var(--ink-2)}
.step h4{margin-bottom:2px}
.tablewrap{overflow-x:auto;border:1px solid var(--line);border-radius:11px;
  background:var(--surface);margin-top:14px}
table{border-collapse:collapse;width:100%;font-size:14px;min-width:560px}
th,td{text-align:left;padding:9px 14px;border-bottom:1px solid var(--line);
  vertical-align:top}
th{font-size:11px;letter-spacing:.1em;text-transform:uppercase;
  color:var(--ink-2);background:var(--surface-2);font-weight:700;
  white-space:nowrap}
tr:last-child td{border-bottom:none}
td.verb{font-family:var(--mono);font-weight:500;color:var(--brand);
  white-space:nowrap}
td.ex{font-family:var(--mono)}
td.ex b{color:var(--brand);font-weight:500}
td.ex em{color:var(--ink-2);font-style:normal}
.chips{display:flex;flex-wrap:wrap;gap:8px;margin-top:4px}
.chip{font-size:12.5px;font-family:var(--mono);background:var(--brand-soft);
  color:var(--brand);border:1px solid var(--brand);border-radius:999px;
  padding:4px 11px}
.chip.plain{background:var(--surface-2);color:var(--ink-2);
  border-color:var(--line)}
.srcrow{display:flex;flex-wrap:wrap;gap:10px;margin-top:14px}
.src{font-size:12px;border:1px solid var(--line);border-radius:7px;
  padding:6px 10px;background:var(--surface);min-width:0}
.src b{display:block;font-size:12.5px;color:var(--ink)}
.src span{color:var(--ink-2);font-family:var(--mono);font-size:11px}
.meter{display:flex;flex-direction:column;gap:6px}
.meter-top{display:flex;justify-content:space-between;font-size:12.5px;
  font-family:var(--mono)}
.meter-top b{color:var(--brand);font-weight:500}
.meter-bar{height:7px;border-radius:4px;background:var(--surface-2);
  overflow:hidden}
.meter-bar i{display:block;height:100%;background:var(--brand);
  border-radius:4px}
.doc{max-width:72ch}
.doc h2{font-size:23px;margin-top:34px}
.doc h3{margin-top:28px}
.doc p{margin-top:11px;color:var(--ink-2)}
.doc .stamp{font-family:var(--mono);font-size:13px}
.doc ul{margin-top:11px;padding-left:20px;display:flex;
  flex-direction:column;gap:7px}
.doc li{color:var(--ink-2);font-size:15px}
.doc li::marker{color:var(--brand)}
.doc table{min-width:520px}
.doc code{font-size:13px}
.callout{background:var(--brand-soft);border:1px solid var(--brand);
  border-radius:11px;padding:16px 19px;margin-top:18px}
.callout p{color:var(--ink)}
.linklike{appearance:none;border:0;background:0;padding:0;font:inherit;
  color:var(--brand);text-decoration:underline;cursor:pointer}
footer{padding-block:34px 54px;border-top:1px solid var(--line);
  margin-top:10px}
.foot{display:grid;grid-template-columns:repeat(auto-fit,minmax(176px,1fr));
  gap:18px}
.foot .lbl{font-size:11px;font-weight:700;letter-spacing:.1em;
  text-transform:uppercase;color:var(--ink-2);display:block;
  margin-bottom:4px}
.foot a,.foot .mono{font-family:var(--mono);font-size:13.5px;
  word-break:break-all}
.foot a{color:var(--brand);text-decoration:none}
.foot a:hover{text-decoration:underline}
.legal{margin-top:26px;font-size:12.5px;color:var(--ink-2)}
:focus-visible{outline:2px solid var(--brand);outline-offset:2px;
  border-radius:6px}
"""


# **THE TABS DO NOT NEED THIS FILE.** Navigation is `:target` in the
# stylesheet and the tabs are ordinary links, so the whole site works with
# JavaScript off — which matters here more than usual, because the page
# argues that the application does not need a network and it would be a
# poor advertisement if its own site needed a framework. What is left is
# the two things that are genuinely behaviour: the Air-Gap demonstration
# and the replay of the hero.

JS = """/* gawp.mdeller.com — generated by scripts/make-site.py, do not edit. */
(function () {
  'use strict';

  /* Dark is the default and light is opted into, which is the opposite of
     the usual arrangement and is deliberate: every figure on this page is
     a screenshot of a dark application. The head script has already
     applied a stored choice before first paint; this only has to switch
     it and write it down. A browser that refuses localStorage (private
     mode, blocked site data) still switches, it just forgets. */
  var root = document.documentElement;
  var button = document.getElementById('appearance');
  if (button) {
    button.addEventListener('click', function () {
      var light = root.getAttribute('data-theme') !== 'light';
      if (light) { root.setAttribute('data-theme', 'light'); }
      else { root.removeAttribute('data-theme'); }
      try { localStorage.setItem('gawp-theme', light ? 'light' : 'dark'); }
      catch (e) { /* nothing to do: the page still looks right */ }
    });
  }

  /* The hero replays itself typing. It starts from the finished state,
     which is in the HTML: the first paint is a complete figure's worth of
     script, and a reader who arrives with motion reduced, with JavaScript
     off, or during the delay sees exactly the same four sentences. */
  var demo = document.getElementById('demo');
  var state = document.getElementById('demo-state');
  if (!demo || !state ||
      window.matchMedia('(prefers-reduced-motion: reduce)').matches) { return; }

  var SEQ = [
    { verb: 'load', rest: ' 1atp',
      state: '1 statement \\u00b7 protein kinase A \\u00b7 3070 atoms' },
    { verb: 'hide', rest: ' water',
      state: '2 statements \\u00b7 103 waters hidden' },
    { verb: 'show', rest: ' the protein as cartoon',
      state: '3 statements \\u00b7 the catalytic subunit drawn' },
    { verb: 'colour', rest: ' the protein by motif',
      state: '4 statements \\u00b7 19 motifs keyed from KLIFS' },
    { verb: 'load smiles', rest: ' CC(=O)Oc1ccccc1C(=O)O',
      state: '5 statements \\u00b7 aspirin \\u00b7 13 heavy atoms, read by RDKit' }
  ];
  var resting = demo.innerHTML, restingState = state.textContent;
  var caret = document.createElement('span');
  caret.className = 'caret';
  var rows, i, j;

  function begin() {
    demo.textContent = '';
    rows = SEQ.map(function () {
      var d = document.createElement('div');
      d.className = 'term-line';
      demo.appendChild(d);
      return d;
    });
    state.textContent = '';
    i = 0; j = 0;
    step();
  }

  function step() {
    if (i >= SEQ.length) {
      /* Back to the resting markup, so the page ends where it began and a
         second visit to the tab is not a half-typed line. */
      demo.innerHTML = resting;
      state.textContent = restingState;
      return;
    }
    var line = SEQ[i], full = line.verb + line.rest;
    j += 1;
    var shown = full.slice(0, j);
    rows[i].innerHTML = '<span class="v"></span><span></span>';
    rows[i].firstChild.textContent =
      shown.slice(0, Math.min(j, line.verb.length));
    rows[i].lastChild.textContent = shown.slice(line.verb.length);
    rows[i].appendChild(caret);
    if (j >= full.length) {
      state.textContent = line.state;
      i += 1; j = 0;
      setTimeout(step, 620);
    } else {
      setTimeout(step, 34);
    }
  }

  setTimeout(begin, 1300);

  /* **THE DOWNLOAD COUNT, WRITTEN BY THE SERVER THAT SERVED THEM.**

     downloads.json is produced on the droplet by gawp-downloads.sh from
     nginx's own log of finished responses, so this number is copies of
     GAWP that arrived — not clicks on the link, which is what a handler
     here could have counted and would have overstated.

     Shown from one download up. A floor was in here briefly — hide it
     until it reads impressively — and that is a marketing decision taken
     on Marc's behalf about a number he asked to see. If the true number
     is small, the true number is small. Zero is the one case held back,
     because "0 downloaded" says nothing a missing line does not.

     No placeholder either: if the fetch fails the button keeps the text
     the server rendered, rather than flashing a wrong number first. */
  fetch('downloads.json', { cache: 'no-store' })
    .then(function (r) { return r.ok ? r.json() : null; })
    .then(function (d) {
      if (!d || typeof d.completed !== 'number' || d.completed < 1) return;
      var el = document.querySelector('.dl-count');
      if (!el) return;
      el.textContent = ' \u00b7 ' + d.completed.toLocaleString() +
                       ' downloaded';
    })
    .catch(function () { /* the button is already correct without it */ });
}());
"""


TABS = [("start", "Start"), ("grammar", "Grammar"),
        ("annotation", "Annotation"), ("ondevice", "On device"),
        ("privacy", "Privacy"), ("support", "Support")]


def target_rules() -> str:
    """`:target` navigation, so the tabs work with JavaScript off.

    The default tab is the one shown when nothing is targeted, which is
    what `:has()` says and no older selector can. Everything else here is
    one rule per tab: show its panel, light its link.
    """
    out = [".panel{display:none;scroll-margin-top:72px}", ".panel:target{display:block}",
           "body:not(:has(.panel:target)) #start{display:block}",
           'body:not(:has(.panel:target)) .tabs a[href="#start"]'
           "{color:var(--brand);background:var(--brand-soft)}"]
    for name, _ in TABS:
        out.append(f'body:has(#{name}:target) .tabs a[href="#{name}"]'
                   "{color:var(--brand);background:var(--brand-soft)}")
    return "\n".join(out) + "\n"


def masthead(here: str = "") -> str:
    """The sticky header.

    `here` names the standalone page this is being drawn on, if any. On
    the index the tabs are bare fragments and the stylesheet lights the
    current one with `:target`; on `privacy.html` there is no target to
    match, so the links point back at the index and the current tab is
    marked with `aria-current`, which the same rule already styles.
    """
    def link(name: str, label: str) -> str:
        if not here:
            return f'    <a href="#{name}">{esc(label)}</a>'
        mark = ' aria-current="page"' if name == here else ""
        return f'    <a href="./#{name}"{mark}>{esc(label)}</a>'

    links = "\n".join(link(name, label) for name, label in TABS)
    home = "./#start" if here else "#start"
    return f"""<header class="mast">
  <div class="wrap mast-in">
    <a class="logo" href="{home}">
      <img src="img/icon.png" alt="" width="34" height="34">
      <span><b>GAWP</b><span class="backro"><span><i>G</i><em>raphical</em></span>
        <span><i>A</i><em>tomic</em></span>
        <span><i>W</i><em>orkbench</em></span>
        <span><em>for</em></span>
        <span><i>P</i><em>roteins</em></span></span></span>
    </a>
    <nav class="tabs" aria-label="Sections">
{links}
    </nav>
    <button class="appearance" type="button" id="appearance"
            aria-label="Switch between dark and light appearance">
      <svg class="t-sun" viewBox="0 0 24 24" fill="none" stroke="currentColor"
           stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle
           cx="12" cy="12" r="4.2"/><path d="M12 2v2.4M12 19.6V22M4.2 4.2l1.7
           1.7M18.1 18.1l1.7 1.7M2 12h2.4M19.6 12H22M4.2 19.8l1.7-1.7M18.1
           5.9l1.7-1.7"/></svg>
      <svg class="t-moon" viewBox="0 0 24 24" fill="currentColor"
           aria-hidden="true"><path d="M21 13.1A9 9 0 1 1 10.9 3a7.2 7.2 0 0 0
           10.1 10.1z"/></svg>
    </button>
  </div>
</header>"""


# A tray with an arrow into it: the macOS download glyph, drawn here rather
# than fetched so the page keeps its promise of carrying its own assets.
DOWNLOAD_MARK = (
    '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" '
    'stroke="currentColor" stroke-width="2" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="M12 3v12"/><path d="m7 11 5 5 5-5"/>'
    '<path d="M4 17v2a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-2"/></svg>')

SOURCE_MARK = (
    '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" '
    'stroke="currentColor" stroke-width="2" stroke-linecap="round" '
    'stroke-linejoin="round" aria-hidden="true">'
    '<path d="m9 18-6-6 6-6"/><path d="m15 6 6 6-6 6"/></svg>')

APPLE_MARK = (
    '<svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor" '
    'aria-hidden="true"><path d="M16.4 12.8c0-2.3 1.9-3.4 2-3.5-1.1-1.6-2.8-'
    '1.8-3.4-1.8-1.4-.1-2.8.9-3.5.9s-1.8-.9-3-.8c-1.5 0-2.9.9-3.7 2.3-1.6 '
    '2.7-.4 6.8 1.1 9 .8 1.1 1.7 2.3 2.9 2.2 1.2 0 1.6-.7 3-.7s1.8.7 3 '
    '.7 2-1.1 2.8-2.2c.9-1.2 1.2-2.5 1.3-2.5-.1 0-2.5-1-2.5-3.6zM14.2 '
    '5.9c.6-.8 1-1.9.9-3-.9 0-2 .6-2.7 1.4-.6.7-1.1 1.8-.9 2.9 1 0 2.1-.5 '
    '2.7-1.3z"/></svg>')


def requires_line():
    """What the app needs, for whichever button a reader presses.

    Marc, 2026-12-10: put the "macOS 26 or later" sentence on the direct
    download too. It is a property of the app and not of the shop, so both
    buttons say it, and both read it from the same place — a literal
    repeated twice is two facts that drift at the first release that
    changes one of them.
    """
    d = download()
    return (d or {}).get("requires", "macOS 26 or later, Apple silicon")


def download_button() -> str:
    """The direct download, or nothing at all.

    Beside the App Store button rather than instead of it: the store copy
    updates itself and is what most people should take, so it keeps the
    primary style and this one is quieter. It states the version, the size
    and that it is notarized, because a 25 MB zip from a personal domain
    is a thing a careful person is right to hesitate over, and "notarized
    by Apple" is the fact that answers the hesitation.
    """
    d = download()
    if not d:
        return ""
    # **THE SAME SENTENCE AS THE BUTTON ABOVE IT.** Marc asked for the
    # "macOS 26 or later" line here too, and it belongs on whichever button
    # a reader actually presses: the requirement is a property of the app,
    # not of the shop. It is read from the manifest rather than repeated as
    # a literal, so the two can only disagree if a release says they do.
    #
    # **THE COUNT IS EMPTY UNTIL IT IS KNOWN.** `gawp.js` fills `.dl-count`
    # from downloads.json. No placeholder, no "0 downloads": a number that
    # is wrong for the first 200 ms is worse than a number that appears
    # once it is true, and if the fetch fails the button simply says what
    # it said before anyone counted anything.
    return (f'<a class="btn btn-ghost btn-get" '
            f'href="download/{d["file"]}" download>{DOWNLOAD_MARK}'
            f'<span>Download {d["version"]} directly'
            f'<small><span>{d["requires"]}</span>'
            f'<span>{megabytes(d["bytes"])} &middot; notarized'
            f'<span class="dl-count"></span></span></small>'
            f'</span></a>')


def tab_start(bundled: int, bindings: list[dict],
               vision: list[dict]) -> str:
    return f"""<div class="panel" id="start">
  <div class="wrap hero">
    <div class="hero-grid">
      <div>
        <h1>A molecular viewer you talk to in sentences.</h1>
        <p class="lede" style="margin-top:18px"><strong>This is not your
          granddad&rsquo;s PyMOL, and there is no PyMOL inside it.</strong>
          GAWP was vibe coded from scratch in Swift: real-time ray tracing,
          the Apple Neural Engine on demand, Apple&rsquo;s built-in Foundation
          Models so you reach the commands by language rather than by syntax,
          and sequence, motif, family and structure annotation no current
          viewer puts in front of you.</p>
        <p class="lede" style="margin-top:14px">Type what you want to see.
          GAWP builds the figure, and the sentence you typed stays on screen as
          the thing that made it. Change the sentence, change the figure. Send
          the figure to a colleague and the sentences travel inside it.</p>
      </div>
      <div class="hero-get">
        <div class="term" aria-label="Four sentences building a figure.">
        <div class="term-bar"><i></i><i></i><i></i></div>
        <div class="term-body" id="demo">
          <div class="term-line"><span class="v">load</span> 1atp</div>
          <div class="term-line"><span class="v">hide</span> water</div>
          <div class="term-line"><span class="v">show</span> the protein as cartoon</div>
          <div class="term-line"><span class="v">colour</span> the protein by motif<span class="caret"></span></div>
        </div>
        <div class="term-state" id="demo-state">4 statements &middot; protein
          kinase A &middot; 19 motifs keyed from KLIFS</div>
      </div>
        <div class="btn-row">
          <a class="btn btn-primary btn-get" href="{APP_STORE}">{APPLE_MARK}
            <span>Download on the Mac App Store<small><span>{requires_line()}
              </span><span>free &middot; updates itself</span></small></span></a>
          {download_button()}
          <a class="btn btn-ghost btn-get" href="{REPO}">{SOURCE_MARK}
            <span>View the source<small><span>MIT licence, every test with
              it</span><span>Swift 6 &middot; Metal &middot; no
              telemetry</span></small></span></a>
        </div>
      </div>
    </div>
  </div>

  <section class="wrap">
    <span class="eyebrow">Quickstart</span>
    <h2 style="margin-top:8px">Your first figure, in under a minute</h2>
    <p class="lede" style="margin-top:12px">Six worked examples ship inside the
      app &mdash; a kinase, an ion channel, a DNA duplex, an antibody, a GPCR
      and KRAS &mdash; so this works before you have downloaded anything or
      connected to anything. Each of them carries its own electron density, so
      the map draws instantly and with the network off.</p>
    <div class="steps">
      <div class="step"><i></i><div>
        <h4>Install and open it</h4>
        <p>No account, no sign-in, nothing to configure.</p></div></div>
      <div class="step"><i></i><div>
        <h4>Press &#8984;K to focus the command bar</h4>
        <p>It sits along the bottom of the window, beside the search
          field.</p></div></div>
      <div class="step"><i></i><div>
        <h4>Type three sentences</h4>
        <div class="spec" style="margin-top:9px"><span class="v">load</span> 1ubq
<span class="v">show</span> the protein as cartoon
<span class="v">colour</span> the protein by rainbow</div></div></div>
      <div class="step"><i></i><div>
        <h4>Export it</h4>
        <p><span class="mono">export the figure as png</span> writes the image
          with its own script embedded, so whoever you send it to can rebuild it
          exactly.</p></div></div>
    </div>
  </section>

  <section class="wrap">
    <span class="eyebrow">What it looks like</span>
    <h2 style="margin-top:8px">The window</h2>
    <div class="grid2" style="margin-top:22px">
      {figure("kinase", "GAWP showing protein kinase A as a cartoon coloured "
              "by its pocket motifs, with a legend, a sequence ruler and "
              "panels of measurements.",
              "One structure, four sentences, and everything the app worked "
              "out about it alongside.", eager=True)}
      {figure("surface", "GAWP showing haemoglobin as a solvent-accessible "
              "surface coloured by hydrophobicity, with a key.",
              "Every colouring carries a key, because a coloured figure "
              "without one cannot be read.", eager=True)}
    </div>
    <section style="margin-top:34px">
      <h2>And you can move it with your hands</h2>
      <p class="lede" style="margin-top:10px">Every one of these writes its
        own line, so a figure you arrived at by hand is still a script you
        can replay.</p>
      <table class="grammar" style="margin-top:18px">
        <tbody>
{binding_rows(bindings)}
        </tbody>
      </table>
      <p style="margin-top:14px;color:var(--ink-2);font-size:15px">Generated
        from the same table the app&rsquo;s help page reads, which lists a
        gesture only once it works &mdash; so this page cannot advertise one
        that does not.</p>
    </section>
    <section style="margin-top:34px">
      <h2>And the card that tells you how</h2>
      <p class="lede" style="margin-top:10px">A glass card sits at the top
        left of the viewport with every gesture and every shortcut in it, in
        two columns &mdash; what the keyboard holds, and what the hand does.
        It starts as a pill and unfolds a group at a time. It is generated
        from the same two tables the help page reads, so it cannot show you a
        shortcut the app does not have, or miss one it does.</p>
      <p style="margin-top:14px;color:var(--ink-2);font-size:15px">The six
        rows that move the view open onto a slider each, in the figure&rsquo;s
        own units &mdash; degrees for a turn, angstroms for a zoom or a slab.
        The sentence the slider is about to say is written under the track as
        it moves, and dragging it emits that sentence, so the drag lands in
        the margin as a line you can replay or edit. Every value each slider
        can reach was put through the grammar, not a sample of them.</p>
      <p style="margin-top:14px;color:var(--ink-2);font-size:15px">Two glyphs
        in its header choose between a trackpad and a Magic Mouse. GAWP does
        not guess, because it cannot: the two send the same precise scroll
        event, and there is no public flag that separates them. A trackpad can
        be <em>proven</em> by a pinch or a twist, which no mouse sends; a mouse
        cannot be proven at all. So the card asks, and the shape of each cell
        follows the answer &mdash; a rounded pill for a trackpad, a dashed box
        for a mouse &mdash; which means a cropped screenshot still reads
        correctly.</p>
      <p style="margin-top:14px;color:var(--ink-2);font-size:15px">It
        disappears while a figure is exporting. A legend baked into your PNG
        is a defect, not a feature, and this card was turned down once for
        being one.</p>
    </section>
    <section style="margin-top:34px">
      <h2>One reader in twelve</h2>
      <p class="lede" style="margin-top:10px">About one man in twelve has
        red&ndash;green colour vision deficiency. The red/green figure is a
        convention of the field and it is illegible to them &mdash; and the
        author cannot tell, because the colours look right to the author.</p>
      <p style="margin-top:14px">So GAWP lets you look through the other eye,
        and because it is a sentence it is part of the script: it saves,
        replays and exports like any other line, so a figure can record that
        it was checked.</p>
      <table class="grammar" style="margin-top:18px">
        <tbody>
{vision_rows(vision)}
        </tbody>
      </table>
      <p style="margin-top:14px">The transform is
        Vi&eacute;not&ndash;Brettel&ndash;Mollon, the one Coblis, Sim
        Daltonism and Color Oracle use, so a figure checked here and a figure
        checked by a reviewer&rsquo;s tool agree. It is applied in linear
        light &mdash; the step most implementations skip, and skipping it
        flatters a figure that is worse than it looks.</p>
      <p style="margin-top:14px">The deeper rule is that meaning is never
        carried by hue alone where it can be avoided. How far to trust a model
        is drawn as <strong>texture</strong>: not modelled is ghosted, an
        alternate conformation hatched, an engineered mutation outlined, a
        crystallisation additive dotted. One texture per flag, and no colours
        &mdash; so it survives any colour vision, and it survives a greyscale
        print.</p>
      <p style="margin-top:14px">It reaches the figures a reviewer asks for.
        Real-space correlation is conventionally drawn red through yellow to
        green &mdash; exactly the pairing one man in twelve cannot separate,
        on the one figure whose whole purpose is to show <em>where</em> the
        questionable residues are. GAWP draws it as a sequential ramp that is
        monotonic in lightness, with a hard mark on the key at the line the
        field reads it against, so it survives colour-blind vision and a
        greyscale print and still says where the line falls.</p>
      <p style="margin-top:14px;color:var(--ink-2);font-size:15px">Generated
        from the same list the app reads, so this page cannot name a lens the
        viewer does not have.</p>
    </section>
  </section>
</div>"""


def vision_rows(vision: list[dict]) -> str:
    """The colour-vision lenses, from `gawp-cli grammar`.

    **GENERATED, for `binding_rows`' reason.** The lenses are
    `ColourVision.allCases`; a page that spelled them itself could advertise
    one the viewer does not have, and nothing would say so.
    """
    out = []
    for row in vision:
        out.append(
            '          <tr><td class="mono">{}</td><td>{}</td></tr>'.format(
                esc(row["statement"]), esc(row["label"])))
    return "\n".join(out)


def binding_rows(bindings: list[dict]) -> str:
    """One row per action, the gestures beside it.

    **GENERATED, LIKE `verb_rows` BELOW AND FOR ITS REASON.** The source is
    `NavigationBindings.helpRows()` through `gawp-cli grammar`, and it yields
    only rows whose status is `.works` — a gesture appears here by being
    built, never by being written down.
    """
    out = []
    for row in bindings:
        out.append(f'<tr><td class="verb">{esc(row["action"])}</td>'
                   f'<td class="ex">{esc(row["gestures"])}</td></tr>')
    return "\n".join(out)


def verb_rows(verbs: list[dict]) -> str:
    """One row per verb, with the verb set off from the rest of the sentence.

    **THE SPLIT IS ON THE VERB'S OWN SPELLING**, which `gawp-cli grammar`
    gives alongside the example, rather than on the first word — `look at`
    and `re-resolve` are two tokens and one is a hyphen.
    """
    out = []
    for row in verbs:
        verb = row["verb"]
        example = row.get("example")
        if example is None:
            # A verb the menus offer no sentence for is listed with its gap
            # stated, exactly as the app's own help page lists it.
            cell = '<em>no example sentence yet</em>'
        elif example.startswith(verb):
            rest = example[len(verb):]
            cell = f"<b>{esc(verb)}</b>{esc(rest)}"
        else:
            cell = esc(example)
        out.append(f'<tr><td class="verb">{esc(verb)}</td>'
                   f'<td class="ex">{cell}</td></tr>')
    return "\n".join(out)


def tab_grammar(g: dict) -> str:
    n = len(g["verbs"])
    return f"""<div class="panel" id="grammar">
  <div class="wrap">
    <section>
      <span class="eyebrow">The language</span>
      <h2 style="margin-top:8px">{spelled(n)} verbs. That is the whole
        language.</h2>
      <p class="lede" style="margin-top:12px">There is no second scripting
        syntax underneath this one. What you type in the command bar is what
        gets saved, what gets replayed, and what travels inside an exported
        figure. This table is generated from the shipping grammar on every
        build, so it cannot list a verb the app does not have, or miss one it
        does.</p>
      <div class="tablewrap">
        <table>
          <thead><tr><th style="width:140px">Verb</th>
            <th>A sentence that works</th></tr></thead>
          <tbody>
{verb_rows(g["verbs"])}
          </tbody>
        </table>
      </div>
    </section>

    <section>
      <h2>What you can name</h2>
      <p class="lede" style="margin-top:10px">Verbs act on nouns. These are the
        ones GAWP understands without you defining anything.</p>
      <div class="grid3" style="margin-top:20px">
        <div class="card"><h3>Parts of the model</h3>
          <div class="chips">
            <span class="chip">the protein</span><span class="chip">the ligand</span>
            <span class="chip">water</span><span class="chip">the nucleic acid</span>
            <span class="chip">the small molecules</span><span class="chip">metals</span>
            <span class="chip">heteroatoms</span><span class="chip">the cofactor</span>
          </div></div>
        <div class="card"><h3>Structure</h3>
          <div class="chips">
            <span class="chip">helices</span><span class="chip">sheets</span>
            <span class="chip">loops</span><span class="chip">the interface</span>
            <span class="chip">the pocket</span><span class="chip">the disulfides</span>
            <span class="chip">the N terminus</span><span class="chip">backbone</span>
            <span class="chip">sidechains</span>
          </div></div>
        <div class="card"><h3>Everything else</h3>
          <div class="chips">
            <span class="chip">atoms</span><span class="chip">residues</span>
            <span class="chip">chains</span><span class="chip">the map</span>
            <span class="chip">the view</span><span class="chip">the session</span>
            <span class="chip">the background</span><span class="chip">the symmetry mates</span>
          </div></div>
      </div>
    </section>

    <section>
      <h2>How to be specific</h2>
      <p class="lede" style="margin-top:10px">Qualifiers narrow a noun. They
        compose, so a long selection is still one readable sentence.</p>
      <div class="spec" style="margin-top:18px"><span class="v">select</span> the residues within 4 angstroms of the ligand
<span class="v">colour</span> residues 45 to 70 of chain A in deep blue
<span class="v">show</span> the protein as cartoon in waxy light grey, 60% transparent
<span class="v">measure</span> hydrogen bonds between the protein and the ligand</div>
      <div class="callout">
        <p><b>It refuses rather than guesses.</b> A sentence that cannot be
          reproduced is not accepted, and the refusal says what to type
          instead.</p>
        <div class="spec" style="margin-top:12px;background:var(--surface)"><span class="v">zoom</span> in
<span class="c">GAWP's camera sentences are absolute, so "zoom in" has no size.
Say "zoom the view to 30 angstroms" &mdash; a script has to be able to
reproduce the figure, and a relative step only means something
if you know where the camera was.</span></div>
      </div>
    </section>

    <section>
      <h2>The same list is in the app</h2>
      <div class="grid2 mid" style="margin-top:20px">
        {figure("help", "The GAWP help page listing every verb beside an "
                "example sentence.",
                "One click from the canvas, and no internet needed to read "
                "it.")}
        <div>
          <p class="lede">Click an example in the app and it drops into your
            script, ready to run against whatever you have open.</p>
          <p style="margin-top:14px;color:var(--ink-2);font-size:15px">That
            page and this one are built from the same thing &mdash; the list of
            verbs the parser accepts &mdash; so they cannot disagree about what
            the language is.</p>
        </div>
      </div>
    </section>

    <section>
      <h2>A molecule you type</h2>
      <p class="lede" style="margin-top:10px">A SMILES string is a structure
        like any other: one sentence, and it is in the figure.</p>
      <div class="spec" style="margin-top:18px"><span class="v">load smiles</span> CC(=O)Oc1ccccc1C(=O)O
<span class="c">aspirin &mdash; read and built in three dimensions</span>
<span class="v">load smiles</span> CN1C=NC2=C1C(=O)N(C)C(=O)N2C
<span class="c">caffeine</span>
<span class="v">show</span> the ligand as sticks
<span class="v">measure</span> the distance between atom 1 and atom 9</div>
      <p style="margin-top:16px;color:var(--ink-2);font-size:15px">What arrives
        is the same kind of thing a ligand code resolves to, so every sentence
        that can name a ligand can name what you typed: the ligand card draws
        it flat with its formula, weight, TPSA and cLogP, the viewport builds
        spheres and sticks from its coordinates, and the selection grammar
        names its atoms. It is not a second way of drawing a molecule.</p>
      <div class="callout">
        <p><b>RDKit does that reading, and it is inside the app.</b> Version
          2025.03.6, 22 libraries, signed and shipped &mdash; so a string you
          type is read on your own Mac. Nothing is uploaded, and GAWP asks no
          service what your molecule is. A string RDKit cannot read is refused
          in RDKit's own words, which name the character it stopped at.</p>
        <p style="margin-top:10px">It is the one scientific library GAWP
          vendors, for three things it will not write itself: reading SMILES,
          laying a molecular graph out flat, and embedding one in three
          dimensions. BSD 3-clause; the licences ship with it.</p>
      </div>
    </section>
  </div>
</div>"""


def panel_cards(panels: list[dict]) -> str:
    """The six multifunction panels, straight out of `HelpContent.panels`.

    Written there in `FeatureTab` order rather than retyped, so a seventh
    tab cannot appear in the app and not here.
    """
    return "\n".join(
        f'<div class="card"><h3>{esc(p["title"])}</h3>'
        f'<p>{esc(p["says"])}</p></div>' for p in panels)


def source_cards(sources: list[dict]) -> str:
    """The sources row, from `Connectors.all`.

    Two rules, both data rather than typing:

      * **a source that contacts nothing is not a destination.** The local
        filesystem is a connector so the ledger sees it; it has no host and
        belongs in no list of places data goes. Same reasoning as
        `PrivacyPolicyTests.allHostsDeclared`, which skips it for having no
        host at all.
      * **CC-BY wants the licence named, CC0 does not.** Attribution is a
        condition of the former and not of the latter, so the chip carries
        the licence exactly when the licence asks to be carried. Written as
        a test of the string rather than a list of connector names, so a
        twelfth source under CC-BY is attributed without an edit here.
    """
    cards = []
    for c in sources:
        if not c["requests"]:
            continue
        says = esc(c["summary"])
        if c["licence"].startswith("CC-BY"):
            says += " &middot; " + esc(c["licence"])
        cards.append(f'<div class="src"><b>{esc(c["name"])}</b>'
                     f"<span>{says}</span></div>")
    if not cards:                         # cli ran, manifests came back empty
        raise SystemExit("site      no connectors in `gawp-cli connectors "
                         "--json` — the sources row would be published "
                         "blank.")
    return "\n".join("        " + c for c in cards)


def tab_annotation(g: dict, sources: list[dict]) -> str:
    return f"""<div class="panel" id="annotation">
  <div class="wrap">
    <section>
      <span class="eyebrow">Automated annotation</span>
      <h2 style="margin-top:8px">It reads the structure before you ask it
        anything.</h2>
      <p class="lede" style="margin-top:12px">Open a file and GAWP goes and
        finds out what is in it: metal sites, modified residues, ligand binding
        sites, disulfides, domains, and the functional motifs specialists use to
        describe a fold. You type nothing to get any of this, and every item
        names where it came from.</p>

      <div class="grid2 top" style="margin-top:26px">
        {figure("kinase", "A kinase coloured by nineteen pocket motifs, each "
                "named in a legend.",
                "A kinase, opened, with nothing typed but the four sentences "
                "in the script. The pocket is divided into its named motifs "
                "and keyed.")}
        <div>
          <h3>What it found here, unprompted</h3>
          <div class="chips" style="margin-top:10px">
            <span class="chip">2 metal sites</span><span class="chip">Mn site 351</span>
            <span class="chip">Mn site 352</span><span class="chip">1 ligand site</span>
            <span class="chip">2 modified residues</span><span class="chip">TPO 197</span>
            <span class="chip">SEP 338</span><span class="chip">19 pocket motifs</span>
          </div>
          <p style="margin-top:16px;color:var(--ink-2);font-size:15px">Two of
            those residues are phosphorylated, which is why this enzyme is
            active, and the app says so by name and number rather than leaving
            you to notice. The pocket motifs are the ones a kinase chemist
            works in: the glycine-rich loop, the &alpha;C helix, the hinge, the
            gatekeeper, xDFG.</p>
        </div>
      </div>

      <h3 style="margin-top:34px">And it knows what kind of molecule it is
        looking at</h3>
      <div class="grid2 top" style="margin-top:14px">
        <div>
          <h4 style="margin-top:0">Antibodies</h4>
          <p style="color:var(--ink-2);font-size:15px">The six CDRs are found
            from IMGT&rsquo;s own anchor positions rather than by counting
            residues from the start of the chain, so they survive the
            insertions and deletions that make one antibody&rsquo;s loops a
            different length from another&rsquo;s. Where the anchors cannot be
            placed GAWP says so and draws nothing, instead of putting a
            confident label on the wrong loop. An intact antibody is also
            stood up in the classic Y, with the CDRs at the top.</p>
          <h4>Nucleic acids</h4>
          <p style="color:var(--ink-2);font-size:15px">A duplex is aligned to
            its own helical axis on loading, so it stands vertically rather
            than lying at whatever angle the depositors chose, and the
            base-pair hydrogen bonds are drawn without being asked
            for.</p>
        </div>
        <div>
          <h4 style="margin-top:0">KRAS and the G&nbsp;domain</h4>
          <p style="color:var(--ink-2);font-size:15px">Switch&nbsp;I and
            switch&nbsp;II are named, along with the rest of the G1&ndash;G5
            boxes &mdash; the loops whose position is the whole question in a
            KRAS figure.</p>
          <h4>Colour by what matters</h4>
          <p style="color:var(--ink-2);font-size:15px">A
            <strong>Hydrophobicity</strong> button sits beside Chemistry and
            colours by the Kyte&ndash;Doolittle scale. And selection reads
            residue names, so <span class="mono">select all SER</span> and
            <span class="mono">select SER 140</span> both work.</p>
        </div>
      </div>
    </section>

    <section>
      <h2>A different family, a different reference, the same sentence</h2>
      <p class="lede" style="margin-top:10px">This is the receptor the oral
        GLP-1 drugs act on, with one of them bound. Nothing about it is a
        kinase, and
        <span class="mono" style="color:var(--brand)">colour the protein by motif</span>
        still works: the segments come from a receptor database instead, and
        the legend names every one.</p>

      <div class="grid2 top" style="margin-top:22px">
        {figure("gpcr", "The GLP-1 receptor with its sixteen transmembrane "
                "segments and loops coloured and named in a legend.",
                "Sixteen segments keyed &mdash; the seven transmembrane "
                "helices, the loops between them, the amphipathic helix 8 and "
                "both termini. The extracellular domain is at the top because "
                "GAWP orients a receptor that way on load.")}
        {figure("drug", "A close view of the bound drug in sticks, coloured by "
                "element, inside segment-coloured helices.",
                "The same figure with the camera on the ligand: danuglipron "
                "in its pocket, every residue within 4 &#8491; of it "
                "selected and haloed.")}
      </div>
      <p style="margin-top:18px;color:var(--ink-2);font-size:15px">Anything the
        reference does not cover keeps its default colour rather than being
        guessed at &mdash; which is also how you can see at a glance how much of
        a construct is the protein you asked about and how much is a tag or a
        fusion partner.</p>
    </section>

    <section>
      <h2>Where it shows you</h2>
      <p class="lede" style="margin-top:10px">Six panels share one slot in the
        right margin, so the window never fills with floating windows. Each
        answers one question about whatever is loaded.</p>
      <div class="grid3" style="margin-top:20px">
{panel_cards(g["panels"])}
      </div>
    </section>

    <section>
      <h2>Every claim carries its source</h2>
      <p class="lede" style="margin-top:10px">Nothing on screen is an
        unattributed guess. The app names the database, the licence and the
        release behind each assignment, and maps residue numbering between them
        rather than assuming they agree.</p>
      <div class="srcrow">
{source_cards(sources)}
      </div>
      <div class="callout" style="margin-top:22px">
        <p><b>Only the accession ever leaves your Mac.</b> Looking something up
          sends an identifier such as <span class="mono">1ATP</span> and nothing
          else. Your coordinates, your sequences and your scripts stay where
          they are. The <a href="#ondevice">On device</a> tab has the full
          account.</p>
      </div>
    </section>

    <section>
      <h2>And it measures, rather than estimating</h2>
      <div class="grid2 mid" style="margin-top:20px">
        {figure("contacts", "A table of contacts between a ligand and a "
                "protein, each row naming both atoms and the distance.",
                "Every contact between the ligand and the protein, named and "
                "measured. For this kinase: 29 hydrogen bonds, 9 hydrophobic "
                "contacts, 7 metal coordinations, 4 water bridges and 3 salt "
                "bridges.")}
        <div>
          <p class="lede">Hydrogen bonds, hydrophobic contacts, salt bridges,
            metal coordination, water bridges, halogen bonds and stacking, each
            row naming both atoms and the distance in &aring;ngstr&ouml;ms.</p>
          <p style="margin-top:14px;color:var(--ink-2);font-size:15px">Where a
            measurement relies on a fallback &mdash; a missing hydrogen, an
            ambiguous protonation &mdash; the row says so. A number you cannot
            account for is worse than no number.</p>
        </div>
      </div>
    </section>
  </div>
</div>"""


def tab_ondevice(g: dict, bundled: int) -> str:
    verbs = len(g["verbs"])
    return f"""<div class="panel" id="ondevice">
  <div class="wrap">
    <section>
      <span class="eyebrow">On-device model</span>
      <h2 style="margin-top:8px">The model runs on your Mac. Nothing is sent
        anywhere to use it.</h2>
      <p class="lede" style="margin-top:12px">GAWP answers questions about the
        structure you have open, in the same panel you type sentences into.
        That model is on your machine: no API key, no account, no
        per-question cost and no upload.</p>

      <div class="grid2 top" style="margin-top:26px">
        <div class="card">
          <h3>Ask it something</h3>
          <div class="spec" style="margin-top:6px">is the DFG in or out?
<span class="c">DFG-in
source: KLIFS structure 5902</span></div>
          <p>{esc(g["chat"])}</p>
        </div>
        <div class="card">
          <h3>Or tell it something</h3>
          <div class="spec" style="margin-top:6px"><span class="v">show</span> the binding site nice and big
<span class="c">&rarr; look at the residues within 5 angstroms
  of the ligand</span></div>
          <p>Loose English is turned into a sentence from the grammar and shown
            to you before it runs. You accept the sentence, so the script stays
            something you can read, re-run and send to somebody else.</p>
        </div>
      </div>
    </section>

    <section>
      <h2>With the network off</h2>

      <div class="grid2 top" style="margin-top:20px">
        <div class="card">
          <h3>Still works, switched off</h3>
          <div class="chips" style="margin-top:6px">
            <span class="chip plain">{bundled} bundled structures</span>
            <span class="chip plain">your own files</span>
            <span class="chip plain">anything already cached</span>
            <span class="chip plain">every one of the {verbs} verbs</span>
            <span class="chip plain">the on-device model</span>
            <span class="chip plain">export and figure replay</span>
          </div>
        </div>
        <div class="card">
          <h3>Needs the network</h3>
          <div class="chips" style="margin-top:6px">
            <span class="chip plain">fetching a new accession</span>
            <span class="chip plain">motif and segment lookups</span>
            <span class="chip plain">sequence features</span>
            <span class="chip plain">density maps</span>
          </div>
          <p style="margin-top:8px">Each of these sends an identifier and
            receives a file. With Air-Gap Mode on, the attempt is refused and
            still written to the ledger.</p>
        </div>
      </div>
    </section>

    <section>
      <h2>Instrumented, so you can see what it is doing</h2>
      <div class="grid3" style="margin-top:20px">
        <div class="card">
          <div class="meter">
            <div class="meter-top"><span>on-device model</span><b>ready</b></div>
            <div class="meter-bar"><i style="width:100%"></i></div>
          </div>
          <p style="margin-top:6px">The model's state is on screen, not hidden.
            You can see when it is thinking and when it is idle.</p>
        </div>
        <div class="card">
          <div class="meter">
            <div class="meter-top"><span>GPU</span><b>13.9 of 16.7 ms</b></div>
            <div class="meter-bar"><i style="width:83%"></i></div>
          </div>
          <p style="margin-top:6px">A frame budget you can watch. If a figure is
            heavy, the app tells you rather than quietly dropping frames.</p>
        </div>
        <div class="card">
          <div class="meter">
            <div class="meter-top"><span>egress ledger</span><b>local only</b></div>
            <div class="meter-bar"><i style="width:34%"></i></div>
          </div>
          <p style="margin-top:6px">Every request considered, made, refused or
            blocked, with what it would have carried. Kept on your Mac and never
            transmitted.</p>
        </div>
      </div>
      <div style="margin-top:24px">
        {figure("predicted", "GAWP showing a predicted model coloured by "
                "confidence, with a Ramachandran plot beside it.",
                "A predicted model, coloured by its own confidence, with the "
                "geometry checked beside it. The caption names the method "
                "rather than implying a standard it does not use.")}
      </div>
    </section>

    <section>
      <h2>Consent is per request, not a setting you forget</h2>
      <p class="lede" style="margin-top:10px">GAWP sorts every possible
        outbound request by what it would carry. Anything that would send an
        accession goes ahead. Anything that would send coordinates or a
        sequence stops and asks you, naming the destination, every time.</p>
      <div class="callout">
        <p>There is no analytics, no crash reporting, no advertising identifier
          and no telemetry of any kind, and the app makes no upload requests at
          all. The <a href="#privacy">Privacy</a> tab lists every host it can
          contact and what is sent to each.</p>
      </div>
    </section>
  </div>
</div>"""


def tab_doc(name: str, eyebrow: str, heading: str, md_path: str) -> str:
    return f"""<div class="panel" id="{name}">
  <div class="wrap">
    <section class="doc">
      <span class="eyebrow">{esc(eyebrow)}</span>
      <h2 style="margin-top:8px">{esc(heading)}</h2>
{doc(md_path)}
    </section>
  </div>
</div>"""


FOOTER = f"""<footer class="wrap">
  <div class="foot">
    <div><span class="lbl">Contact</span>
      <a href="mailto:{EMAIL}">{EMAIL}</a></div>
    <div><span class="lbl">Marc C. Deller, D.Phil.</span>
      <a href="https://marcdeller.com">marcdeller.com</a></div>
    <div><span class="lbl">Apps</span>
      <a href="https://mdeller.com">mdeller.com</a></div>
    <div><span class="lbl">Consulting</span>
      <a href="https://structural-biology.com">structural-biology.com</a></div>
    <div><span class="lbl">Source</span>
      <a href="{REPO}">github.com/bellcheddar/GAWP</a></div>
    <div><span class="lbl">Install</span>
      <a href="{APP_STORE}">Mac App Store</a></div>
  </div>
  <p class="legal">GAWP is a macOS application by Marc C. Deller. Structure
    data from the RCSB PDB, PDBe, UniProt, AlphaFold DB, EMDB, KLIFS and
    GPCRdb, each used under its own licence and named in the app wherever it is
    shown.</p>
</footer>"""


DESCRIPTION = ("GAWP is a macOS molecular viewer driven by plain English "
               "sentences, with an on-device model and automatic structure "
               "annotation. The script is the figure.")


def index(g: dict, bundled: int, sources: list[dict]) -> str:
    return f"""<!doctype html>
<html lang="en-GB">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>GAWP &mdash; a molecular viewer you talk to in sentences</title>
<meta name="description" content="{esc(DESCRIPTION)}">
<meta name="color-scheme" content="dark light">
<script>
/* Before the first paint, or a reader who chose light sees a dark flash
   on every page load. Inline and tiny for that reason: a deferred script
   runs after the document has already been painted once. */
try{{if(localStorage.getItem('gawp-theme')==='light'){{
document.documentElement.setAttribute('data-theme','light');}}}}catch(e){{}}
</script>
<meta property="og:title" content="GAWP">
<meta property="og:description" content="{esc(DESCRIPTION)}">
<meta property="og:type" content="website">
<meta property="og:url" content="https://gawp.mdeller.com/">
<meta property="og:image" content="https://gawp.mdeller.com/img/kinase.png">
<meta name="twitter:card" content="summary_large_image">
<link rel="icon" href="img/favicon.png" sizes="32x32">
<link rel="apple-touch-icon" href="img/icon.png">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700;800&amp;family=Roboto+Mono:wght@400;500&amp;display=swap">
<link rel="stylesheet" href="gawp.css">
</head>
<body>
<a class="skip" href="#start">Skip to content</a>
{masthead()}
<main>
{tab_start(bundled, g["bindings"], g["vision"])}
{tab_grammar(g)}
{tab_annotation(g, sources)}
{tab_ondevice(g, bundled)}
{tab_doc("privacy", "Privacy policy", "GAWP collects nothing about you",
         "resources/appstore/privacy-policy.md")}
{tab_doc("support", "Support", "Getting help",
         "resources/appstore/support.md")}
</main>
{FOOTER}
<script src="gawp.js"></script>
</body>
</html>
"""


def standalone(name: str, title: str, eyebrow: str, heading: str,
               md_path: str, description: str) -> str:
    """One of the two documents as a page of its own.

    **BECAUSE A PRIVACY POLICY URL MUST NOT BE A FRAGMENT.** Apple is
    given a link to the policy, and `…/#privacy` is a link to the site
    whose correctness depends on the fragment surviving every tool
    between here and the reviewer. These are ordinary documents at
    ordinary URLs: no fragment, no JavaScript needed to show the text.

    They are generated from the same markdown as the tabs of the same
    name, so the two cannot drift — which is the whole argument of this
    file, applied to itself.
    """
    return f"""<!doctype html>
<html lang="en-GB">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{esc(title)}</title>
<meta name="description" content="{esc(description)}">
<meta name="color-scheme" content="dark light">
<script>
try{{if(localStorage.getItem('gawp-theme')==='light'){{
document.documentElement.setAttribute('data-theme','light');}}}}catch(e){{}}
</script>
<link rel="canonical" href="https://gawp.mdeller.com/{name}">
<link rel="icon" href="img/favicon.png" sizes="32x32">
<link rel="apple-touch-icon" href="img/icon.png">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700;800&amp;family=Roboto+Mono:wght@400;500&amp;display=swap">
<link rel="stylesheet" href="gawp.css">
</head>
<body>
<a class="skip" href="#doc">Skip to content</a>
{masthead(here=name)}
<main>
  <div class="wrap">
    <section class="doc" id="doc">
      <span class="eyebrow">{esc(eyebrow)}</span>
      <h1 style="margin-top:8px;font-size:clamp(26px,3.4vw,34px)">{esc(heading)}</h1>
{doc(md_path)}
    </section>
  </div>
</main>
{FOOTER}
<script src="gawp.js"></script>
</body>
</html>
"""


def main() -> int:
    check = "--check" in sys.argv
    g = grammar()
    bundled = bundled_count()
    sources = connectors()

    # A page that references an image nobody built is a page with holes in
    # it, and nothing else here would notice.
    missing = [n for n in ["kinase", "contacts", "surface", "predicted",
                           "help", "gpcr", "drug", "icon", "icon-512",
                           "favicon"]
               if not (IMG / f"{n}.png").exists()]
    if missing:
        print("site      missing images: " + ", ".join(missing)
              + "\n          run ./scripts/site-images.py", file=sys.stderr)
        return 1

    wanted = {
        "index.html": index(g, bundled, sources),
        "gawp.css": CSS + target_rules(),
        "gawp.js": JS,
        # The two documents Apple is given links to, each at a URL that
        # carries no fragment. Same markdown as the tabs of the same name.
        "privacy.html": standalone(
            "privacy", "GAWP — Privacy Policy", "Privacy policy",
            "GAWP collects nothing about you",
            "resources/appstore/privacy-policy.md",
            "GAWP collects nothing about you: no account, no analytics, "
            "no telemetry."),
        "support.html": standalone(
            "support", "GAWP — Support", "Support", "Getting help",
            "resources/appstore/support.md",
            "Support for GAWP, a protein structure viewer for macOS."),
    }

    stale = 0
    for name, want in wanted.items():
        dest = WEB / name
        have = dest.read_text() if dest.exists() else ""
        if have == want:
            print(f"site      {name} is current")
            continue
        if check:
            print(f"site      {name} IS NOT CURRENT — run ./scripts/make-site.py",
                  file=sys.stderr)
            stale += 1
            continue
        dest.write_text(want)
        print(f"site      wrote {name} ({len(want):,} bytes)")

    if not check:
        asked = sum(1 for c in sources if c["requests"])
        print(f"site      {len(g['verbs'])} verbs, {bundled} bundled "
              f"structures, {len(g['panels'])} panels, {asked} sources")
    return 1 if stale else 0


if __name__ == "__main__":
    sys.exit(main())
