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
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
WEB = ROOT / "resources/appstore/web"

# (markdown source, output page, <meta name=description>)
PAGES = [
    ("resources/appstore/privacy-policy.md", "privacy.html",
     "GAWP collects nothing about you: no account, no analytics, no telemetry."),
]


def inline(text: str) -> str:
    """Markdown inline spans to HTML, escaping everything else.

    Order matters: escape FIRST, then introduce tags, so a `<` in the
    prose cannot become markup and a tag this function adds cannot be
    escaped by it.
    """
    out = html.escape(text, quote=True)
    out = re.sub(r"`([^`]+)`", r"<code>\1</code>", out)
    out = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", out)
    out = re.sub(r"(?<![*\w])\*([^*]+)\*(?!\*)", r"<em>\1</em>", out)
    out = re.sub(r"\[([^\]]+)\]\(([^)]+)\)", r'<a href="\2">\1</a>', out)
    return out


def blocks(md: str):
    """Group the markdown into blocks, joining wrapped lines.

    A paragraph, a table or a list item can span several source lines;
    treating each line as its own block is what broke the bullet list.
    """
    lines = md.splitlines()
    i, out = 0, []
    while i < len(lines):
        line = lines[i]
        if not line.strip():
            i += 1
            continue
        if line.startswith("#"):
            level = len(line) - len(line.lstrip("#"))
            out.append(("h", level, line.lstrip("#").strip()))
            i += 1
        elif line.lstrip().startswith("|"):
            rows = []
            while i < len(lines) and lines[i].lstrip().startswith("|"):
                rows.append(lines[i].strip())
                i += 1
            out.append(("table", 0, rows))
        elif line.lstrip().startswith(("- ", "* ")):
            items = []
            while i < len(lines) and lines[i].strip():
                if lines[i].lstrip().startswith(("- ", "* ")):
                    items.append(lines[i].lstrip()[2:].strip())
                else:
                    # A CONTINUATION of the item above, not a new block.
                    items[-1] += " " + lines[i].strip()
                i += 1
            out.append(("ul", 0, items))
        else:
            para = []
            while i < len(lines) and lines[i].strip() \
                    and not lines[i].startswith("#") \
                    and not lines[i].lstrip().startswith(("|", "- ", "* ")):
                para.append(lines[i].strip())
                i += 1
            out.append(("p", 0, " ".join(para)))
    return out


def render(md: str, description: str) -> str:
    style = (WEB / "_style.html").read_text().rstrip("\n")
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
        '<a href="https://mdeller.com/gawp/support.html">Support</a> ·\n'
        '<a href="https://marcdeller.com">marcdeller.com</a></footer></main>'
        "</body></html>\n"
    )


def main() -> int:
    check = "--check" in sys.argv
    stale = 0
    for src, out, desc in PAGES:
        want = render((ROOT / src).read_text(), desc)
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
