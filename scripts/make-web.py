#!/usr/bin/env python3
"""
Render resources/appstore/web/*.html from their Markdown sources.

**WHY THIS EXISTS.** The privacy policy was written twice: once as
`resources/appstore/privacy-policy.md` and once as the HTML served at
mdeller.com. On 2026-12-04 the markdown listed every host GAWP can
contact, including `klifs.net` and `gpcrdb.org` added in build 60, and
the served HTML listed neither — while both documents claimed, in the
same sentence, to list every host. Apple reads the served one. A rule
written twice is a rule that will be repaired once.

The hand conversion had also broken the bullet list under "What is
stored on your Mac": a wrapped continuation line was emitted as a
paragraph after `</ul>`, so the live page read

    - A content cache of files fetched from the databases above, so the same
    structure is not downloaded twice and so GAWP works offline.

with the second line outside the list. That is fixed here by joining
wrapped lines before rendering rather than by emitting one element per
source line.

Run by `deploy-web.sh` before it uploads, and checked by CI, so the
served page cannot drift from the markdown again.
"""

from __future__ import annotations

import html
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from mdlite import blocks, inline          # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
WEB = ROOT / "resources/appstore/web"

# (markdown source, output page, <meta name=description>)
PAGES = [
    ("resources/appstore/privacy-policy.md", "privacy.html",
     "GAWP collects nothing about you: no account, no analytics, no telemetry."),
    # **SUPPORT JOINED IT ON 2026-12-04**, when gawp.mdeller.com gained a
    # Support tab. Apple links to the page below; the site shows the same
    # markdown. Hand-written HTML here would have been the second copy, and
    # the docstring above is the account of what the second copy did last
    # time.
    ("resources/appstore/support.md", "support.html",
     "Support for GAWP, a protein structure viewer for macOS."),
]


def render(md: str, description: str, page: str) -> str:
    style = (WEB / "_style.html").read_text().rstrip("\n")
    sibling = ('<a href="https://mdeller.com/gawp/privacy.html">Privacy policy</a> ·\n'
               if page == "support.html" else
               '<a href="https://mdeller.com/gawp/support.html">Support</a> ·\n')
    bs = blocks(md)
    title = next(t for kind, lvl, t in bs if kind == "h" and lvl == 1)

    body, first_para_done = [], False
    for kind, lvl, payload in bs:
        if kind == "h" and lvl == 1:
            continue
        if kind == "h":
            body.append(f"\n<h{lvl}>{inline(payload)}</h{lvl}>\n")
        elif kind == "p":
            # THE LEDE is the first paragraph, italic in the markdown and
            # grey in the page. Matching the hand-written page it replaces.
            if not first_para_done and payload.startswith("*") \
                    and payload.endswith("*"):
                body.append(
                    f'<p class="lede">{inline(payload.strip("*"))}</p>')
            else:
                body.append(f"<p>{inline(payload)}</p>")
            first_para_done = True
        elif kind == "ul":
            items = "\n".join(f"<li>{inline(x)}</li>" for x in payload)
            body.append(f"<ul>\n{items}\n</ul>")
        elif kind == "table":
            rows = [r.strip("|").split("|") for r in payload]
            # Row 1 is the header, row 2 the |---|---| rule, the rest data.
            head = "".join(f"<th>{inline(c.strip())}</th>" for c in rows[0])
            out = [f"<tr>{head}</tr>"]
            for r in rows[2:]:
                cells = "".join(f"<td>{inline(c.strip())}</td>" for c in r)
                out.append(f"<tr>{cells}</tr>")
            body.append("<table>\n" + "\n".join(out) + "\n</table>")

    return (
        f'<!doctype html><html lang="en-GB"><head>{style}\n\n'
        f"<title>{html.escape(title)}</title>\n"
        f'<meta name="description" content="{html.escape(description, quote=True)}">\n'
        '</head><body><header class="md-header"><div class="md-header-inner">\n'
        '<a href="https://marcdeller.com"><span class="md-logo-dot"></span>'
        "Marc C. Deller, D.Phil.</a>\n"
        f"<h1>{inline(title)}</h1></div></header>\n<main>\n"
        + "\n".join(body)
        + "\n\n<footer>GAWP is a macOS application by Marc C. Deller.\n"
        # **THE SIBLING PAGE, NOT THIS ONE.** With one generated page the
        # footer could name Support unconditionally; with two, that put a
        # link to itself at the foot of the support page.
        + sibling
        + '<a href="https://gawp.mdeller.com">gawp.mdeller.com</a> ·\n'
        '<a href="https://marcdeller.com">marcdeller.com</a></footer></main>'
        "</body></html>\n"
    )


def main() -> int:
    check = "--check" in sys.argv
    stale = 0
    for src, out, desc in PAGES:
        want = render((ROOT / src).read_text(), desc, out)
        dest = WEB / out
        have = dest.read_text() if dest.exists() else ""
        if have == want:
            print(f"web       {out} is current with {src}")
            continue
        if check:
            print(f"web       {out} DOES NOT MATCH {src} — "
                  f"run ./scripts/make-web.py", file=sys.stderr)
            stale += 1
            continue
        dest.write_text(want)
        print(f"web       wrote {out} from {src}")
    return 1 if stale else 0


if __name__ == "__main__":
    sys.exit(main())
