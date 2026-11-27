"""Score a corpus of plausible sentences against GAWP's grammar.

See `language-coverage.sh` for why this exists at all.

**THREE THINGS, MEASURED SEPARATELY, because the first version of this
conflated them and reported a number about itself.** It rendered every
sentence against one kinase and called the result works/dead/refused, so:

  * `color by chain`, `spin`, `export` and every camera sentence came back
    "dead" — they have no atom selection to resolve, and `render` says so.
  * `fetch 1ubq` and `align 1ubi to 1ubq` came back "refused" — they name
    structures the harness had not loaded.
  * `select all hydrogens` came back "dead" on a structure with no
    hydrogens, which is the RIGHT answer to that sentence.

None of those is a grammar failure, and reporting them as ones would send
somebody fixing a language that works. So:

  UNDERSTOOD  the parser accepts it. This is what the grammar controls, and
              it is the number to watch.
  DEAD        understood, names a selection, and that selection resolves to
              nothing on a structure that could have satisfied it. The band
              a user cannot tell from success.
  REFUSED     the parser does not accept it. Honest, and it reaches the
              on-device model, which can ask.

A sentence naming an accession other than the loaded one is excluded from the
resolve check and counted as understood, because its object is a structure
the harness never loaded.
"""
import os
import re
import subprocess
import sys
import tempfile

# Verbs whose object is an atom selection, so a resolution of nothing means
# the sentence did nothing. `compute` and `measure` name a KIND, `load` a
# file, the camera verbs a viewpoint.
SELECTION_VERBS = ("select ", "show ", "hide ", "colour ", "label ")


def render_of(cli: str, said: str) -> tuple[bool, list[str]]:
    """(understood, the canonical lines) or (False, [the reason]).

    **`--as-typed`, NOT `parse`, because the question is what GAWP
    understands and not what the parser does.** Two sentence shapes are
    resolved by the command layer before the parser sees them, because
    neither can be ONE statement: `show only the ligand` is a hide and a
    show, and `zoom in` is relative to a camera that a file does not have.
    `gawp-cli parse` refuses both.

    Measured through `parse` alone, this harness therefore counted every
    sentence of those two shapes as "not understood", and the coverage
    number published on 2026-11-27 understated the app by exactly that much.
    A measurement of the wrong binary is the plausible wrong answer R2
    forbids, and it was mine.
    """
    r = subprocess.run([cli, "parse", "--as-typed", said],
                       capture_output=True, text=True, timeout=60)
    out = (r.stdout or "") + (r.stderr or "")
    lines = [m.group(1).strip()
             for m in re.finditer(r"^render\s+(.*)$", out, re.M)]
    if lines:
        return True, lines
    m = re.search(r"error:\s*(.*)$", out, re.M)
    return False, [m.group(1).strip() if m else out.strip()[:90]]


def main() -> int:
    corpus, structure, cli = sys.argv[1], sys.argv[2], sys.argv[3]
    loaded = os.path.basename(structure).split(".")[0].lower()
    rows = []
    for line in open(corpus, encoding="utf-8"):
        line = line.rstrip("\n")
        if not line or line.startswith("#"):
            continue
        rows.append(line.split("\t")[-1])

    out_dir = tempfile.mkdtemp(prefix="gawp-coverage-")
    png = os.path.join(out_dir, "frame.png")
    understood, dead, refused, elsewhere = [], [], [], []

    for said in rows:
        parsed, lines = render_of(cli, said)
        text = " ; ".join(lines)
        if not parsed:
            refused.append((said, text))
            continue
        # Names another structure: understood, not resolvable here.
        others = [a for a in re.findall(r"\b[0-9][a-z0-9]{3}\b", text.lower())
                  if a != loaded]
        if others:
            elsewhere.append(said)
            understood.append(said)
            continue
        # **A SENTENCE THAT EXPANDS TO SEVERAL LINES IS ALIVE IF ANY OF THEM
        # IS.** `show only the ligand` is a hide and a show; the hide
        # selecting nothing would not make the sentence dead.
        selecting = [l for l in lines if l.startswith(SELECTION_VERBS)]
        if not selecting:
            understood.append(said)
            continue
        alive = False
        for l in selecting:
            r = subprocess.run([cli, "render", structure, png, l],
                               capture_output=True, text=True, timeout=120)
            o = (r.stdout or "") + (r.stderr or "")
            m = re.search(r"selected\s+(\d+) of", o)
            if not ("selects nothing" in o or "error:" in o
                    or (m and m.group(1) == "0")):
                alive = True
                break
        if alive:
            understood.append(said)
        else:
            dead.append((said, text))

    n = len(rows)
    print("corpus      %s — %d sentences" % (corpus, n))
    print("structure   %s (for the resolve check)" % structure)
    print()
    print("understood  %4d  %5.1f%%   the parser accepts it" % (
        len(understood), 100 * len(understood) / n))
    print("dead        %4d  %5.1f%%   understood, selects nothing here" % (
        len(dead), 100 * len(dead) / n))
    print("refused     %4d  %5.1f%%   not understood; reaches the model" % (
        len(refused), 100 * len(refused) / n))
    print("            %4d          of the understood name another structure"
          % len(elsewhere))
    print()
    if dead:
        print("the dead ends, worth checking against the structure by hand:")
        for said, text in dead:
            print("  %-44s → %s" % (said[:44], text[:44]))
        print()
    groups: dict[str, list[str]] = {}
    for said, why in refused:
        groups.setdefault(why.split(",")[0][:58], []).append(said)
    print("refusals by reason, commonest first:")
    for key, said in sorted(groups.items(), key=lambda kv: -len(kv[1])):
        print("  %3d  %s" % (len(said), key))
        for ex in said[:2]:
            print("         e.g. %s" % ex[:64])
    return 0


if __name__ == "__main__":
    sys.exit(main())
