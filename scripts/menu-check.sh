#!/bin/bash
# ── THE MENU BAR IS THE ONE SURFACE A SCREENSHOT CANNOT REACH ──────────
#
# It is not in the window, so `screencapture -l<window>` never sees it, and
# opening a submenu needs a click. `--dumpmenus` walks `NSApp.mainMenu` and
# prints what macOS ACTUALLY built, which is a different claim from what the
# catalogue says it should have — and only the first is what a user clicks.
#
# Two defects have already come from the gap and are named in the source:
# ⌘0 was once bound twice, and the catalogue declared `key: "a"` for Select
# All while AppKit built that item with NO key equivalent at all, because the
# Edit menu's own Select All holds ⌘A and **SwiftUI drops the loser
# silently**. As `MenuCatalogue.swift` puts it: declaring a shortcut that does
# not exist is worse than declaring none, because the menu prints it beside
# the item and the key does nothing.
#
# Nothing ran `--dumpmenus` until this script. Usage:
#   scripts/menu-check.sh [dump-file]
# With no argument it launches the built app to make one.
set -uo pipefail
cd "$(dirname "$0")/.."

dump="${1:-}"
if [ -z "$dump" ]; then
  dump=$(mktemp -t gawp-menus)
  if [ ! -x build/GAWP.app/Contents/MacOS/GAWP ]; then
    echo "menu-check: build/GAWP.app is not built; nothing to dump" >&2
    exit 1
  fi
  timeout 120 ./build/GAWP.app/Contents/MacOS/GAWP --dumpmenus \
    -ApplePersistenceIgnoreState YES > "$dump" 2>/dev/null
fi

if ! grep -qE '\[[0-9]+:.\]' "$dump"; then
  echo "menu-check: the dump carries no shortcuts at all — it did not run" >&2
  exit 1
fi

python3 -I - "$dump" <<'PY'
import re, sys
dump = open(sys.argv[1]).read()
CMD, SHIFT, OPT = 1048576, 131072, 524288

def pretty(mask, key):
    s = ""
    if mask & 262144: s += "^"
    if mask & OPT:    s += "⌥"
    if mask & SHIFT:  s += "⇧"
    if mask & CMD:    s += "⌘"
    return s + key.upper()

# What AppKit built. EVERY item is recorded, keyless ones included: an item
# that lost its shortcut is still in the bar, and its absence of a key is the
# only evidence that it lost one.
built, order, byTitle = {}, [], {}
for line in dump.split("\n"):
    if not line.strip() or line.strip().startswith("-"):
        continue
    m = re.search(r'^(\s*)(.*?)\s+\[(\d+):(.)\]\s*$', line)
    if m:
        combo = (int(m.group(3)), m.group(4))
        title = m.group(2).strip()
        built.setdefault(combo, []).append(title)
        order.append(combo)
    else:
        title, combo = line.strip(), None
    byTitle.setdefault(title, []).append(combo)

fail = 0

# 1. NOTHING IS BOUND TWICE in the bar the user clicks. This is the ⌘0 defect.
dupes = {c: t for c, t in built.items() if len(t) > 1}
if dupes:
    fail = 1
    for c, titles in dupes.items():
        print(f"  ✘ {pretty(*c)} is bound to {len(titles)} items: "
              + ", ".join(titles))
else:
    print(f"  ✔ no shortcut is bound twice ({len(built)} distinct, "
          f"{len(order)} items)")

# 2. EVERY SHORTCUT THE CATALOGUE DECLARES SURVIVED. This is the ⌘A defect.
#    Only `MenuCatalogue` is checked: a `.keyboardShortcut` in `GAWPApp` may
#    sit on a view rather than a menu item — ⌘K is a zero-opacity button in a
#    `.background` that focuses the command bar — and a view shortcut is
#    CORRECTLY absent from `NSApp.mainMenu`. Asserting otherwise would be a
#    check that fails on working code.
cat = "\n".join(l.split("//")[0]
                for l in open("Sources/GAWPStyle/MenuCatalogue.swift"))
declared = []
for m in re.finditer(r'MenuCommand\("([^"]+)"[^)]{0,200}?key:\s*"([^"]+)"'
                     r'([^)]{0,80})', cat, re.S):
    title, key, rest = m.group(1), m.group(2), m.group(3)
    mask = CMD + (SHIFT if "shift: true" in rest else 0) \
               + (OPT if "option: true" in rest else 0)
    declared.append((title, mask, key))

if not declared:
    print("  ✘ the catalogue declares no shortcuts at all — the parse broke")
    fail = 1
#
#    **AND IT MATCHES THE ITEM, NOT JUST THE KEY.** The first version asked
#    only whether the combination existed anywhere in the bar, and the ⌘A
#    control PASSED on it: AppKit's own Edit > Select All already holds ⌘A,
#    so a catalogue item that declared ⌘A and was then silently dropped still
#    found the key "built" — on somebody else's item. A check that cannot
#    catch the one defect it was written for is worth nothing.
#
#    **AND IT MATCHES THE ITEM, NOT JUST THE KEY — TWICE OVER.** The first
#    version asked only whether the combination existed anywhere in the bar,
#    and the ⌘A control PASSED on it: AppKit's own Edit > Select All already
#    holds ⌘A, so a catalogue item declaring ⌘A and then silently dropped
#    still found the key "built", on somebody else's item. Matching the TITLE
#    was not enough either, because the catalogue's own item is titled
#    "Select All" too. What settles it: every item in the bar carrying the
#    declared title must carry the declared key. A dropped item is still in
#    the bar, keyless, and that keyless twin is the evidence.
for title, mask, key in declared:
    seen = byTitle.get(title)
    if not seen:
        fail = 1
        print(f"  ✘ {pretty(mask, key):<5} {title} — no menu item of that "
              "name was built at all.")
        continue
    bare = [c for c in seen if c != (mask, key)]
    if bare:
        fail = 1
        how = ", ".join("no key" if c is None else pretty(*c) for c in bare)
        print(f"  ✘ {pretty(mask, key):<5} {title} — DECLARED, but an item of "
              f"that name was built with {how}. SwiftUI drops the loser "
              "silently and the menu still prints the key beside the item.")
    else:
        n = "" if len(seen) == 1 else f" ({len(seen)} items, all keyed)"
        print(f"  ✔ {pretty(mask, key):<5} {title} — built{n}")

# 3. THE README'S TABLE IS THE DECLARATION, AND IT IS CHECKED BOTH WAYS.
#
#    Claim 2 can only see shortcuts written as `key: "x"` literals. The Show
#    menu's ⌥⌘1–6 come from `styleKeys[st]` through `styleEntries`, and the
#    Workspace menu's ⌘1–4 are built in `GAWPApp`, so a source parse saw 4 of
#    GAWP's 16 and called it done. The table in `README.md` covers all of them
#    whatever built them, because it is compared against the BAR: a shortcut
#    added without a row fails, and a row the app does not build fails.
OS_OWN = {"Hide GAWP", "Hide Others", "Show All", "Quit GAWP",
          "Start Dictation…", "Emoji & Symbols", "Minimize", "Zoom",
          "Bring All to Front", "About GAWP", "Services"}

# Rebuild the bar with its menu paths, since the table names the menu.
inbar, top, windowItems = set(), None, []
for line in dump.split("\n"):
    if not line.strip(): continue
    indent = len(line) - len(line.lstrip())
    m = re.search(r'^(\s*)(.*?)\s+\[(\d+):(.)\]\s*$', line)
    title = m.group(2).strip() if m else line.strip()
    if indent == 0:
        top = title
        continue
    if title not in OS_OWN and indent > 0 and title != "Services":
        windowItems.append((top, title))
    if m and title not in OS_OWN:
        inbar.add((pretty(int(m.group(3)), m.group(4)), top, title))

readme = open("README.md").read()
if "<!-- MENU-CHECK:" not in readme:
    print("  ✘ README.md has no shortcut table marked for checking")
    fail = 1
else:
    body = readme.split("<!-- MENU-CHECK:", 1)[1]
    intable = set()
    for row in re.finditer(r'^\|\s*`([^`]+)`\s*\|\s*([^|]+?)\s*\|'
                           r'\s*([^|]+?)\s*\|\s*$', body, re.M):
        intable.add((row.group(1), row.group(2), row.group(3)))
    missing = inbar - intable
    extra = intable - inbar
    if not intable:
        print("  ✘ the README table parsed to no rows at all")
        fail = 1
    elif missing or extra:
        fail = 1
        for k, t, ti in sorted(missing):
            print(f"  ✘ {k} ({t} › {ti}) is in the menu bar and NOT in the "
                  "README table")
        for k, t, ti in sorted(extra):
            print(f"  ✘ {k} ({t} › {ti}) is in the README table and NOT in "
                  "the menu bar")
    else:
        print(f"  ✔ the README table is the menu bar, both ways "
              f"({len(intable)} shortcuts)")

# 4. **THE WINDOW MENU HAS A WAY BACK TO A WINDOW THE USER CLOSED.**
#
#    App Review, 21 December 2026, build 1.79, Guideline 4 — Design: "when
#    the user closes the main application window there is no menu item to
#    re-open it." They were right, and nothing in this file could have said
#    so: claims 1 to 3 only see items that carry a SHORTCUT, and the item
#    that was missing had none to miss.
#
#    So this one asserts PRESENCE, by menu and by title, which is the claim
#    App Review actually made. `OS_OWN` carries the Window items macOS puts
#    there itself — Minimize, Zoom, Bring All to Front — and none of them
#    reopens a closed window, so an item outside that set is what is being
#    looked for. See `WindowReopenCommand`.
ours = [t for (k, top, t) in
        [(None, top, ti) for top, ti in windowItems] if top == "Window"]
if ours:
    print("  ✔ the Window menu can reopen a closed window ("
          + ", ".join(sorted(ours)) + ")")
else:
    fail = 1
    print("  ✘ the Window menu carries only the items macOS puts there, so "
          "closing the window leaves the app running and unreachable — this "
          "is the App Review rejection of build 1.79 (Guideline 4, Design)")

sys.exit(fail)
PY
