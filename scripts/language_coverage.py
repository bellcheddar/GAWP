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
  ABSENT      understood, resolves to nothing against the structure on the
              command line, and resolves to SOMETHING against another of
              the committed fixtures. The sentence works; this structure
              has no disulfide, no nucleotide or no hydrogen. Reported
              separately and NOT counted dead.
  DEAD        understood, names a selection, and that selection resolves to
              nothing against EVERY committed fixture. Split again by
              whether GAWP said so:
                 spoken  it printed `NOTHING MATCHED` or a refusal. A user
                         knows. This is a coverage gap, not a lie.
                 silent  it reported success having selected nothing.
                         INTERFACE.md §0's PyMOL tell 7, and the only band
                         in this report that is a defect by itself.
  REFUSED     the parser does not accept it. Honest, and it reaches the
              on-device model, which can ask.

**THE ABSENT BAND EXISTS BECAUSE THIS FILE PROMISED IT AND DID NOT DELIVER
IT.** The paragraph above said DEAD meant "on a structure that could have
satisfied it" from the day it was written, and the code resolved all 323
sentences against the ONE structure in `sys.argv[2]`. Measured 2026-11-27:
`select the disulfides` is 36 of 327 atoms in 1crn and 432 of 23,694 in
6vxx, and was being published as dead because a kinase has none. A harness
that reports its own fixture as a language defect sends somebody to fix a
language that works, which is the failure this file was written to prevent.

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

# **EVERY COMMITTED FIXTURE, in the order most likely to satisfy a sentence
# the command-line structure cannot.** A sentence is only dead if none of
# these can satisfy it. The list is deliberately the whole of `fixtures/cif`
# rather than a chosen subset: a subset is a judgement about which nouns
# matter, made by whoever last edited this file, and a sentence naming a
# noun nobody thought of would be scored dead by it.
#
# R7: all of these are committed. The harness reaches no network.
FIXTURE_DIR = "fixtures/cif"


def fixtures(first: str) -> list[str]:
    """`first`, then every other committed fixture, each one once."""
    import glob
    rest = sorted(glob.glob(os.path.join(FIXTURE_DIR, "*.cif")))
    out = [first]
    for f in rest:
        if os.path.abspath(f) != os.path.abspath(first):
            out.append(f)
    return out


# **A SENTENCE WHOSE OBJECT IS THE PREVIOUS SELECTION cannot be scored one
# sentence at a time.** `invert the selection` rewrites to `select atoms not
# in it`, and `it` means whatever was selected before — so resolving it
# against a fresh structure is asking a question with half the sentence
# missing, and the harness scored four sentences dead for an emptiness it had
# created itself.
#
# These get a script: `load`, something selected, then the sentence, which is
# what a user does. `select nothing` is in the list because its whole effect
# is on a selection that exists.
PRONOUNS = (" it", " them", " that", " those", " these")


def needs_an_antecedent(line: str) -> bool:
    low = line.lower()
    return (low.endswith(PRONOUNS) or " it " in low or " them " in low
            or low in ("select nothing", "select none"))


def resolve_in_a_script(cli: str, structure: str, line: str) -> tuple[int, bool]:
    """Score a sentence that needs something selected before it.

    `run` is the binary that reports a statement which did nothing, and
    since 2026-11-27 it carries the pronoun forward exactly as the app
    does. No notice for the line means it was applied.
    """
    import tempfile as _tf
    body = "load %s\nselect the protein\n%s\n" % (structure, line)
    with _tf.NamedTemporaryFile("w", suffix=".gawp", delete=False) as f:
        f.write(body)
        path = f.name
    r = subprocess.run([cli, "run", path], capture_output=True,
                       text=True, timeout=120)
    os.unlink(path)
    o = (r.stdout or "") + (r.stderr or "")
    said = "not applied" in o or "error:" in o
    return (0 if said else 1), said


def resolve(cli: str, structure: str, line: str, png: str) -> tuple[int, bool]:
    """(atoms selected, did GAWP say anything about selecting none).

    The second half is the whole reason this function exists. "Resolved to
    nothing" and "reported success having resolved to nothing" are different
    defects, and only the second is a lie — INTERFACE.md §0's PyMOL tell 7.
    Before this, the harness measured the first and published it as the
    second.
    """
    r = subprocess.run([cli, "render", structure, png, line],
                       capture_output=True, text=True, timeout=120)
    o = (r.stdout or "") + (r.stderr or "")
    m = re.search(r"selected\s+(\d+) of", o)
    n = int(m.group(1)) if m else -1
    spoken = bool(re.search(r"NOTHING MATCHED|selects nothing|error:", o))
    # **THE ENGINE'S OWN CLASSIFICATION, not a guess from this file.**
    #
    # `hide the labels`, `show the ramachandran` and `colour the background
    # in white` name things that are NOT MADE OF ATOMS — a decoration, an
    # overlay, the figure's ground — and the scene applies all three. The
    # engine says so in as many words ("is not an atom selection"), and this
    # harness counted them dead anyway, because it asked only whether atoms
    # had resolved.
    #
    # Scoring them dead is the same mistake as scoring 1crn's disulfides
    # dead against a kinase: a measurement that reports working behaviour as
    # a defect. The marker is the engine's phrase rather than a list of
    # nouns kept here, so a noun added tomorrow is classified by the code
    # that knows.
    if "is not an atom selection" in o:
        return -2, True
    return n, spoken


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
    # **AN ACTION IS UNDERSTOOD AND HAS NO STATEMENT.** `undo`, `pan left`
    # and `show the sequence` are answered by the command bar before the
    # parser, so there is no line to resolve and nothing for the dead-band
    # check to do. Reported with no lines, which `main` counts as
    # understood.
    #
    # Before this, `parse --as-typed` had nothing to say about them and
    # they came back as refusals — which is how `show the sequence` was
    # counted dead on the day it was built. The same mistake this harness
    # was repaired for at the top of the night: measuring one binary and
    # publishing the number as if it were about the other.
    if re.search(r"^action\s+", out, re.M):
        return True, []
    lines = [m.group(1).strip()
             for m in re.finditer(r"^render\s+(.*)$", out, re.M)]
    if lines:
        return True, lines

    # **A VERB THAT ANSWERS IN PROSE IS STILL UNDERSTOOD, 2026-12-11.**
    #
    # `help` was one of Marc's five E.7 picks, it has worked since the day it
    # was built, and this harness counted it as NOT UNDERSTOOD every time it
    # ran — because it prints the 26 verbs and a few example sentences rather
    # than a `render` line or an `action` line, so it fell through to the
    # refusal branch below and was published as a sentence GAWP cannot read.
    #
    # The number this harness produces is now asserted by `scripts/ci.sh`
    # against the README, so a blind spot here is no longer a note in a log:
    # it is a figure the build enforces. One sentence of 323 is 0.3%, which
    # is small and was still wrong in the direction that flatters nobody.
    #
    # The test is THE BINARY'S OWN EXIT CODE, not a second guess at its
    # prose. `gawp-cli parse --as-typed` exits 0 when GAWP understood the
    # sentence and 1 when it refused it, which is the classification the
    # engine already makes; the same reasoning as `resolve`'s "is not an
    # atom selection" branch, which asks the engine instead of keeping a
    # list of nouns here. No lines come back, so the dead-band check has
    # nothing to do, exactly as for an `action`.
    if r.returncode == 0 and not re.search(r"^error:", out, re.M):
        return True, []

    m = re.search(r"error:\s*(.*)$", out, re.M)
    return False, [m.group(1).strip() if m else out.strip()[:90]]



# **WHAT A STATEMENT DID, asked of the figure rather than of the parser.**
#
# The band below this comment exists because `SELECTION_VERBS` covers five
# verbs and the corpus uses twenty-seven. For the other twenty-two the
# harness had no question to ask beyond "did it parse", and on 2026-12-18
# that turned out to be 70 of 272 sentences — a quarter of the headline.
# `count` was genuinely silent on the script path and nobody knew.
#
# **THE CHECK IS DIFFERENTIAL, and that is the whole design.** A list of
# evidence prefixes to grep for would pass vacuously: every render prints
# `wrote <file>`, so any sentence at all would "report". Instead a BASELINE
# script is rendered once, and a sentence is checked by rendering the same
# script with that sentence added and requiring at least one line the
# baseline did not produce. A sentence that changes nothing produces
# nothing new, and the method cannot pass it.
#
# Numbers are normalised to `#` before comparison, because `settle 20
# samples in 1.31s` is a different string on every run and the same fact.
# That is also why a `count` of a different number counts as new: the
# baseline has no `count` line at all.
NUMBERS = re.compile(r"[\d.]+")


def shape_of(lines: list[str]) -> set[str]:
    """The lines with every number replaced, so timings do not read as news."""
    return {NUMBERS.sub("#", ln.rstrip()) for ln in lines if ln.strip()}


def executed(cli: str, structure: str, out_dir: str,
             extra: list[str], stem: bool = False) -> tuple[bool, list[str]]:
    """Render a script and return (it ran, the lines it printed).

    **`--out` IS WHAT MAKES IT RUN.** `executeScript` is reached only when
    an output path is given; `gawp-cli run` without one parses and reports
    a count, and `--report` alone is inert. So a behavioural check has to
    render, and this is the cheapest honest form of it: 1.6s a sentence on
    the release build, against 93s on a debug build, which is the
    difference between a check that runs in the gate and one that does not.
    """
    script = os.path.join(out_dir, "probe.gawp")
    # **A STEM WITH NO EXTENSION LETS THE SCRIPT'S OWN CLAUSE DECIDE.** With
    # one, the path wins and an `export as …` sentence can change nothing.
    png = os.path.join(out_dir, "probe" if stem else "probe.png")
    with open(script, "w", encoding="utf-8") as fh:
        fh.write("load %s\n" % structure)
        fh.write("show the protein as cartoon\n")
        for line in extra:
            fh.write(line + "\n")
    try:
        r = subprocess.run([cli, "run", script, "--export", "nature-single",
                            "--out", png],
                           capture_output=True, text=True, timeout=300)
    except subprocess.TimeoutExpired:
        return False, ["timed out"]
    out = (r.stdout or "") + (r.stderr or "")
    return r.returncode == 0, out.splitlines()


def main() -> int:
    corpus, structure, cli = sys.argv[1], sys.argv[2], sys.argv[3]
    loaded = os.path.basename(structure).split(".")[0].lower()
    rows = []
    # **A STRATUM, WHEN THE CORPUS NAMES ONE.** `docs-775.txt` holds plain
    # English beside literal PyMOL and ChimeraX commands, and one figure
    # over all three answers no question anybody asked: a grammar for
    # English is not failing when it declines `select br. all within 4 of
    # resn ATP`. The middle column is `STRATUM:source` there and a stale
    # label in `fable-323.txt`, so only a colon makes it a stratum.
    stratum_of: dict[str, str] = {}
    for line in open(corpus, encoding="utf-8"):
        line = line.rstrip("\n")
        if not line or line.startswith("#"):
            continue
        cells = line.split("\t")
        rows.append(cells[-1])
        if len(cells) >= 3 and ":" in cells[-2]:
            stratum_of[cells[-1]] = cells[-2].split(":")[0]

    out_dir = tempfile.mkdtemp(prefix="gawp-coverage-")
    png = os.path.join(out_dir, "frame.png")
    understood, dead, refused, elsewhere = [], [], [], []
    absent, silent, scene_level = [], [], []
    parse_only = []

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
            # **COUNTED UNDERSTOOD ON THE PARSER'S WORD ALONE.**
            #
            # Nothing below this point can run: the resolve check asks how
            # many ATOMS a line selected, and a `measure`, camera, map or
            # session sentence selects none by its nature. So the sentence
            # is understood because it PARSED, and nothing here has asked
            # whether GAWP then did it.
            #
            # That is the shape of the hole `colour the protein by
            # bananas` fell through for months: it parsed, it was written
            # into the script, it coloured nothing, and this harness
            # called it understood. That one was reachable by the resolve
            # check only because `colour` is a selection verb and the
            # OBJECT resolved — the property was never examined at all.
            #
            # Reported rather than quietly folded into the total, because
            # a figure that is 84.2% understood reads very differently
            # when part of it means "it parsed". Closing this means a
            # per-verb behavioural check — a measurement that returns a
            # number, a camera that moves, a map that loads — and that is
            # real work. Naming the size of it is the first step.
            understood.append(said)
            parse_only.append(said)
            continue
        # **THE SENTENCE IS ALIVE IF ANY OF ITS LINES RESOLVES HERE.**
        alive = False
        quiet_here = False
        not_atoms = False
        for l in selecting:
            if needs_an_antecedent(l):
                n, spoken = resolve_in_a_script(cli, structure, l)
            else:
                n, spoken = resolve(cli, structure, l, png)
            if n > 0:
                alive = True
                break
            if n == -2:
                not_atoms = True
                break
            if not spoken:
                quiet_here = True
        # Not an atom selection at all: the scene applies it, and there are
        # no atoms for this check to count.
        if not_atoms:
            understood.append(said)
            scene_level.append(said)
            continue
        if alive:
            understood.append(said)
            continue

        # It resolved to nothing HERE. Before calling that a defect, ask
        # whether any structure in the repository can satisfy it — a kinase
        # has no disulfide, and refusing to check is how this harness
        # published 1crn's 36 atoms as a dead sentence.
        where = None
        for other in fixtures(structure)[1:]:
            def alive_in(l: str, where: str = other) -> bool:
                if needs_an_antecedent(l):
                    return resolve_in_a_script(cli, where, l)[0] > 0
                return resolve(cli, where, l, png)[0] > 0
            if any(alive_in(l) for l in selecting):
                where = os.path.basename(other)
                break
        if where:
            absent.append((said, where))
            understood.append(said)
            continue

        dead.append((said, text))
        if quiet_here:
            silent.append((said, text))

    n = len(rows)
    # Every sentence and the band it landed in, for whoever is about to
    # work on the grammar and needs the list rather than two examples of
    # each reason. Written only when asked for; the gate does not ask.
    dump = os.environ.get("GAWP_COVERAGE_DUMP")
    if dump:
        dead_set = {s for s, _ in dead}
        why = dict(refused)
        with open(dump, "w", encoding="utf-8") as fh:
            for said in rows:
                band = ("refused" if said in why
                        else "dead" if said in dead_set else "understood")
                fh.write("%s\t%s\t%s\t%s\n" % (
                    band, stratum_of.get(said, "-"), said,
                    why.get(said, "")))
    print("corpus      %s — %d sentences" % (corpus, n))
    print("structure   %s (for the resolve check)" % structure)
    print()
    print("understood  %4d  %5.1f%%   the parser accepts it" % (
        len(understood), 100 * len(understood) / n))
    print("dead        %4d  %5.1f%%   selects nothing in ANY fixture" % (
        len(dead), 100 * len(dead) / n))
    print("  of those  %4d          silently — reported success having done "
          "nothing" % len(silent))
    print("refused     %4d  %5.1f%%   not understood; reaches the model" % (
        len(refused), 100 * len(refused) / n))
    print("            %4d          of the understood name another structure"
          % len(elsewhere))
    print("            %4d          understood, absent from %s, alive "
          "elsewhere" % (len(absent), os.path.basename(structure)))
    print("            %4d          understood, not made of atoms (a "
          "decoration, an overlay, the ground)" % len(scene_level))
    print("            %4d          UNCHECKED: parsed, and nothing here "
          "asked whether GAWP did it" % len(parse_only))
    # **THE BEHAVIOURAL PASS**, 2026-12-18. See `executed` above for why it
    # renders and why it is differential.
    if stratum_of:
        dead_set = {s for s, _ in dead}
        refused_set = {s for s, _ in refused}
        print()
        print("by stratum  %-5s %5s %11s %6s %8s" % (
            "", "n", "understood", "dead", "refused"))
        for name in sorted(set(stratum_of.values())):
            mine = [r for r in rows if stratum_of.get(r) == name]
            d = sum(1 for r in mine if r in dead_set)
            f = sum(1 for r in mine if r in refused_set)
            u = len(mine) - d - f
            print("stratum     %-5s %5d %5d %4.1f%% %6d %8d" % (
                name, len(mine), u, 100 * u / len(mine), d, f))
    did, said_nothing, cannot_run = [], [], []
    if parse_only:
        ran, base = executed(cli, structure, out_dir, [])
        baseline = shape_of(base)
        if not ran:
            print("error: the baseline script did not run, so no sentence "
                  "below can be checked against it", file=sys.stderr)
            return 1
        for said in parse_only:
            _, canon_lines = render_of(cli, said)
            # **ANSWERED BEFORE THE PARSER, so there is no statement to
            # run.** `undo`, `pan left` and `show the sequence` are handled
            # by the command bar; a script containing one does not parse,
            # and the app is the only place they could be checked. Named
            # rather than counted as silent, because a limit of this
            # harness is not a defect of the language.
            if not canon_lines:
                cannot_run.append((said, "answered by the command bar, "
                                         "so a script cannot carry it"))
                continue
            # **R7: NO NETWORK IN A CHECK.** `fetch 1atp from the pdb`
            # would reach outside the machine, which this repository does
            # not do from a build or a test. The sentence is fine; the
            # check cannot be the thing that proves it.
            joined = " ; ".join(canon_lines).lower()
            if "fetch" in joined or "from the pdb" in joined:
                cannot_run.append((said, "would fetch over the network, "
                                         "which R7 forbids here"))
                continue
            head = canon_lines[0].lower()
            # **IT ASKS FOR THE RENDER THIS CHECK ALREADY FORCES.** A
            # figure-export sentence cannot add a line the baseline lacks,
            # because `--out` makes the baseline export too — so the
            # differential finds nothing and the sentence looks silent
            # while being the one thing that demonstrably worked. Ten of
            # the first twenty "silent" sentences were this artifact, and
            # reporting them would have been a worse number than the one
            # this band replaced.
            #
            # Narrow on purpose: `export the structure as pdb` and `save
            # the session` are NOT figure exports — they write coordinates
            # and a session file, and both turned out to write nothing at
            # all, which is a real finding and stays one.
            if head.startswith("export") and "the structure" not in head:
                cannot_run.append((said, "asks for the png this check "
                                         "already writes — a no-op, not a "
                                         "silence; see the control below"))
                continue
            # **ITS EFFECT APPEARS ON A LATER STATEMENT.** `call that the
            # site` binds a name; nothing shows until something uses it.
            # Run alone it looks silent, and it is not: with `colour the
            # site red` after it, 31 atoms take the colour.
            if head.startswith("call "):
                cannot_run.append((said, "binds a name; the effect shows "
                                         "on a later statement"))
                continue
            ok, lines = executed(cli, structure, out_dir, [said])
            if not ok:
                cannot_run.append((said, "the script did not run"))
                continue
            fresh = shape_of(lines) - baseline
            if fresh:
                did.append((said, sorted(fresh)[0]))
            else:
                said_nothing.append(said)
        print("            %4d          of those, DID something the "
              "baseline did not" % len(did))
        print("            %4d          of those, executed and printed "
              "NOTHING new" % len(said_nothing))
        print("            %4d          of those, this harness cannot run "
              "(named below)" % len(cannot_run))
        # **THE POSITIVE CONTROL FOR THE EXPORT GROUP.**
        #
        # Ten sentences above are excluded for asking GAWP to export a
        # figure while this check is already exporting one. That reason is
        # only honest if the export STATEMENT can still be shown to do
        # something, or "excluded" quietly becomes "unchecked for ever".
        #
        # It can, and the way to see it is to stop overriding it: `--out`
        # with an extension decides the format and the script's clause is
        # ignored — "the PATH wins", which ExecuteScript says in those
        # words. Given a stem with NO extension the clause decides, so
        # `export as svg` writes a vector figure where the baseline writes
        # a png. That is why the ten are no-ops rather than silences: they
        # all ask for the png they were going to get anyway.
        ran_svg, svg_lines = executed(cli, structure, out_dir,
                                      ["export as svg"], stem=True)
        # **THE `wrote` LINE, NOT ANY MENTION OF SVG.** The first version of
        # this control asked whether "svg" appeared anywhere, and it passed
        # in BOTH directions — because the overridden case says so out
        # loud: *the script says `as svg` and --out names `.png`; the PATH
        # wins, writing png*. A control that cannot fail is the thing this
        # whole band was built to stop, and it was caught by inverting it
        # rather than by reading it.
        wrote = [ln for ln in svg_lines if ln.startswith("wrote")]
        vector = any("svg" in ln.lower() for ln in wrote)
        print("            %4s          control: an export statement that "
              "asks for a DIFFERENT format is obeyed"
              % ("ok" if ran_svg and vector else "FAILED"))
        if not (ran_svg and vector):
            print("error: `export as svg` did not produce a vector figure, "
                  "so the ten sentences excluded above as no-ops cannot be "
                  "called no-ops", file=sys.stderr)
            return 1
    print()
    if said_nothing:
        print("executed and said nothing — the silent band, by verb:")
        for item in said_nothing:
            print("  %s" % item)
        print()
    if cannot_run:
        print("not checkable here, each with its reason:")
        for item, why in cannot_run:
            print("  %-46s %s" % (item[:46], why))
        print()
    if parse_only:
        # Grouped by the canonical verb, because the work of checking them
        # is per-verb: a measurement has to return a number, a camera has
        # to move, a map has to arrive.
        by_verb = {}
        for said in parse_only:
            _, lines = render_of(cli, said)
            head = (lines[0].split(" ")[0] if lines else "?")
            by_verb.setdefault(head, []).append(said)
        print("unchecked by this harness, grouped by the verb that would "
              "have to be checked:")
        for head in sorted(by_verb, key=lambda k: -len(by_verb[k])):
            group = by_verb[head]
            print("  %4d  %s" % (len(group), head))
            for said in group[:3]:
                print("          e.g. %s" % said)
        print()
    if absent:
        print("absent from this structure, satisfied by another fixture:")
        for said, where in absent:
            print("  %-44s → %s" % (said[:44], where))
        print()
    if dead:
        print("the dead ends — no committed fixture satisfies these:")
        for said, text in dead:
            mark = "SILENT" if (said, text) in silent else "said so"
            print("  %-6s  %-38s → %s" % (mark, said[:38], text[:38]))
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
