#!/usr/bin/env python3
"""
The small Markdown reader `make-site.py` uses.

**IT WAS SPLIT OUT WHEN THERE WERE TWO GENERATORS**, and it is kept
separate now there is one. `make-web.py` rendered the pages Apple linked
to at mdeller.com/gawp; on 2026-12-05 those became 301s to
gawp.mdeller.com/privacy and /support, which `make-site.py` generates
from the same markdown, and the second generator went with the second
copy. This file stays where it is because the thing it reads — the two
documents in `resources/appstore` — is not the site, and a reader
looking for how the privacy policy becomes HTML should find a file about
markdown rather than four hundred lines about a web page.

It handles exactly what those two source documents use: headings, wrapped
paragraphs, bullet lists, pipe tables, and the inline spans `code`,
**strong**, *em* and [links](…). Nothing else, on purpose: a general
Markdown engine is a dependency, and these are two files in one repository.
"""

from __future__ import annotations

import html
import re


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
    treating each line as its own block is what broke the bullet list in
    the hand-converted privacy page.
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


def title_of(md: str) -> str:
    """The document's `# ` heading — the one thing both pages need by name."""
    return next(t for kind, lvl, t in blocks(md) if kind == "h" and lvl == 1)
