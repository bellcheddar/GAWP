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
import multiprocessing
import subprocess
import sys
import tempfile

# Verbs whose object is an atom selection, so a resolution of nothing means
# the sentence did nothing. `compute` and `measure` name a KIND, `load` a
# file, the camera verbs a viewpoint.
import verb_checks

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
    # `the selection` is a second antecedent: `select atoms not in
    # selection` is what `invert the selection` becomes, and against a
    # structure with nothing selected it can only refuse.
    return (low.endswith(PRONOUNS) or " it " in low or " them " in low
            or re.search(r"\bselection\b", low) is not None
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


BINDS = re.compile(r"^call (?:the selection|that|it) (.+)$")


def binding_before(cli: str, rows: list, index: int, line: str):
    """The canonical lines of the sentence before this one, if that
    sentence binds a name and this line uses it.

    **A NAME IS USED ON THE LINE AFTER IT IS GIVEN, AND EVERY LINE HERE
    WAS SCORED ALONE.** Both viewers' documentation shows naming as a
    pair — `name gloop :50-55`, then `select gloop` — and the corpus took
    both lines. Scored one at a time, the second asks a fresh structure
    for a name nobody has given it and is dead by construction, whatever
    GAWP does. (What GAWP did, for the English pair, was worse than dead:
    `select the glycine loop` did not parse at all. That was real, and is
    why this was looked at.)

    Only the line immediately before, only when its last statement is a
    `call`, and only when the name it binds appears in this line — and
    the caller comes here only for a line that did NOT resolve alone, so
    a sentence that stands alone is still scored alone. (The first
    version came here first, and PyMOL's `select act_site, byres atp
    around 3.5` went from understood to dead: the line before it binds
    `atp`, which is also the residue's own name, and the line was being
    held to selecting the bound set when it selects what is AROUND it.)

    Returns (the bare name, the lines that bind it) or None.
    """
    if index == 0:
        return None
    ok, before = render_of(cli, rows[index - 1])
    if not ok or not before:
        return None
    m = BINDS.match(before[-1])
    if not m:
        return None
    bare = re.sub(r"^the ", "", m.group(1).strip().lower())
    if not bare or not re.search(r"\b%s\b" % re.escape(bare), line.lower()):
        return None
    return bare, before


def resolve_after_its_binding(cli: str, structure: str, given: tuple,
                              line: str) -> tuple[int, bool]:
    """Score a line that uses the name the sentence before it bound.

    The script gives the name, then selects the whole protein so that
    the selection is no longer the bound set, then runs the line. A
    `select` OF THE NAME must come back with exactly the atoms the name
    was given — the count taken straight after the binding — and not the
    protein's. A `select` that uses the name inside something larger
    must select atoms, and not the protein; any other verb must have
    been applied without a notice.
    """
    import tempfile as _tf
    bare, before = given
    is_select = line.startswith("select ")
    of_the_name = re.fullmatch(r"select (?:the )?%s" % re.escape(bare),
                               line.strip(), re.I) is not None
    with _tf.TemporaryDirectory() as d:
        path = os.path.join(d, "bound.gawp")
        with open(path, "w", encoding="utf-8") as fh:
            fh.write("load %s\n" % os.path.abspath(structure))
            for b in before:
                fh.write(b + "\n")
            fh.write("count atoms in selection\n")
            fh.write("select the protein\n")
            fh.write("count atoms in selection\n")
            fh.write(line + "\n")
            if is_select:
                fh.write("count atoms in selection\n")
            fh.write("export at 160x120\n")
        r = subprocess.run([os.path.abspath(cli), "run", path],
                           capture_output=True, text=True, timeout=300,
                           cwd=d)
    o = (r.stdout or "") + (r.stderr or "")
    said = "not applied" in o or "error:" in o or "NOT DRAWN" in o
    if said:
        return 0, True
    counts = [int(n) for n in re.findall(r"^count\s+(\d+) atoms", o, re.M)]
    if not is_select:
        return (1, False) if len(counts) == 2 and counts[0] > 0 else (0, False)
    if len(counts) != 3:
        return 0, False
    bound, protein, got = counts
    if of_the_name:
        ok = bound > 0 and got == bound and bound != protein
    else:
        ok = bound > 0 and got > 0 and got != protein
    return (got, False) if ok else (0, False)


VISIBILITY = re.compile(r"\bthe (visible|hidden) (atoms|residues)\b")


def resolve_on_show(cli: str, structure: str, line: str) -> tuple[int, bool]:
    """Score a sentence about what is ON SHOW, after something is hidden.

    `render` runs one statement with nothing hidden, where "the visible
    atoms" is every atom and a reader that ignored the question entirely
    would score the same. So the sentence is run in a script, after `hide
    chain I` (and the opening look's own `hide the water`), three times:

      A  as written
      B  with the phrase replaced by the same set SPELLED OUT — `atoms not
         in the water not in chain I`, or `the water and chain I` for what
         is hidden — which is plain set algebra and asks nothing about the
         scene
      C  with the phrase replaced by `atoms`, everything

    A must report the numbers B reports, and must not report the numbers C
    reports. The second half is what makes the first worth having: if the
    hide changed nothing about the answer, A, B and C all agree and this
    returns a failure, not a pass.
    """
    import tempfile as _tf
    m = VISIBILITY.search(line)
    if not m:
        return 0, False
    spelled = ("the water and chain I" if m.group(1) == "hidden"
               else "atoms not in the water not in chain I")
    verb = line.split()[0]

    def numbers(statement: str, phrase: str):
        """The count the script reports for `phrase` after `statement`.

        A `select` is asked for its selection; any other verb is asked to
        have reported a line of its own, and then for the count of the
        phrase it was given. (Not for the label's position or the like:
        the opening look, and so the camera, depends on the words in the
        script, and two spellings of one set were measured 12 pixels
        apart for that reason alone.)
        """
        with _tf.TemporaryDirectory() as d:
            path = os.path.join(d, "probe.gawp")
            with open(path, "w", encoding="utf-8") as fh:
                fh.write("load %s\nhide the water\nhide chain I\n%s\n" % (
                    os.path.abspath(structure), statement))
                fh.write("count atoms in selection\n" if verb == "select"
                         else "count %s\n" % phrase)
                fh.write("export at 160x120\n")
            # `cli` is a relative path and the figure is written beside
            # the script, so the script's directory is the working one.
            r = subprocess.run([os.path.abspath(cli), "run", path],
                               capture_output=True, text=True, timeout=300,
                               cwd=d)
        o = (r.stdout or "") + (r.stderr or "")
        if "not applied" in o or "error:" in o or "NOT DRAWN" in o:
            return None
        lines = o.splitlines()
        if verb != "select" and not any(
                ln.startswith(verb + " ") for ln in lines):
            return None
        got = []
        for ln in lines:
            if ln.startswith("count "):
                got += re.findall(r"\d+", ln)
        return got or None

    a = numbers(line, m.group(0))
    if a is None:
        return 0, True
    b = numbers(line.replace(m.group(0), spelled), spelled)
    c = numbers(line.replace(m.group(0), "atoms"), "atoms")
    if a == b and a != c:
        return 1, False
    return 0, False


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
    # The assembly that is already on screen is not atoms either — "they
    # are instances rather than atoms" — and the engine says it in a
    # different sentence. The scene check then asks the report.
    if "is what you are already looking at" in o or "is already drawn" in o:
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
# **THE BEHAVIOURAL BAND LIVES IN `verb_checks.py` NOW.**
#
# From 2026-12-18 to 2026-12-29 this file held a DIFFERENTIAL: a sentence
# had "done something" if the report gained a line the baseline lacked.
# It replaced "it parsed" and was a real improvement — it found `count`
# silent on the script path. It was also satisfied by the line `NOT
# MEASURED: GAWP does not compute a dihedral yet`, which is the engine
# saying no. Seven of the 65 sentences it passed were that.
#
# One check per verb replaced it. The differential is gone rather than
# kept as a fallback, because a fallback that accepts anything is where
# the next verb without a check would quietly land.


# **PROCESSES, NOT THREADS.** Both passes below were thread pools, and
# on 2027-01-01 adding threads made the harness SLOWER: 166 s at 6, 186 s
# at 16, 199 s at 24, for one stratum. More than half of those 166 s was
# this interpreter at 100% of one core — reading figures pixel by pixel
# is Python, and Python threads take turns. The work is the same and so
# is its order; each worker is now a fork of this process, so a closure
# is still a closure and nothing has to be pickled but what comes back.
_WORK = None


def _apply(item):
    return _WORK(item)


def each(work, items, jobs):
    """`work` over `items`, in order, `jobs` processes at once."""
    global _WORK
    _WORK = work
    if jobs <= 1 or len(items) <= 1:
        return [work(x) for x in items]
    with multiprocessing.get_context("fork").Pool(processes=jobs) as pool:
        return pool.map(_apply, items, chunksize=1)


def main() -> int:
    corpus, structure, cli = sys.argv[1], sys.argv[2], sys.argv[3]
    loaded = os.path.basename(structure).split(".")[0].lower()
    rows = []
    # **A STRATUM, WHEN THE CORPUS NAMES ONE.** `docs-775` holds plain
    # English beside literal PyMOL and ChimeraX commands, and one figure
    # over all three answers no question anybody asked: a grammar for
    # English is not failing when it declines `select br. all within 4 of
    # resn ATP`. The middle column is `STRATUM:source` there and a stale
    # label in `fable-323` as it was first written. Both are origins in
    # `ml/eval/corpus.txt` now, and only a colon makes a stratum.
    stratum_of: dict[str, str] = {}
    # The sentence's number IN ITS ORIGIN — the first column. The odd/even
    # split of the English stratum is read from it, so the split does not
    # move when the file is reordered or another origin is put above it.
    number_of: dict[str, int] = {}
    # `GAWP_COVERAGE_STRATUM=PML,CXC` scores those origins only: a quarter
    # of the corpus in a quarter of the time, while working on one of them.
    # The gate never sets it.
    only = {x for x in os.environ.get("GAWP_COVERAGE_STRATUM", "").split(",")
            if x}
    for line in open(corpus, encoding="utf-8"):
        line = line.rstrip("\n")
        if not line or line.startswith("#"):
            continue
        cells = line.split("\t")
        stratum = (cells[-2].split(":")[0]
                   if len(cells) >= 3 and ":" in cells[-2] else None)
        if only and stratum not in only:
            continue
        rows.append(cells[-1])
        if stratum:
            stratum_of[cells[-1]] = stratum
        if cells[0].isdigit():
            number_of[cells[-1]] = int(cells[0])

    out_dir = tempfile.mkdtemp(prefix="gawp-coverage-")
    png = os.path.join(out_dir, "frame.png")
    understood, dead, refused, elsewhere = [], [], [], []
    absent, silent, scene_level = [], [], []
    parse_only = []

    # **ONE SENTENCE AT A TIME, SEVERAL AT ONCE.** Each sentence is scored
    # on its own — its own processes, its own frame file — so the order
    # they are scored in cannot matter, and the lists are put back in
    # corpus order afterwards. 775 sentences took ten minutes in a row.
    def classify(job):
        index, said = job
        png = os.path.join(out_dir, "frame-%d.png" % index)
        understood = []
        dead = []
        refused = []
        elsewhere = []
        absent = []
        silent = []
        scene_level = []
        parse_only = []
        found = (understood, dead, refused, elsewhere, absent, silent, scene_level, parse_only)
        parsed, lines = render_of(cli, said)
        text = " ; ".join(lines)
        if not parsed:
            refused.append((said, text))
            return found
        # Names another structure: understood, not resolvable here.
        others = [a for a in re.findall(r"\b[0-9][a-z0-9]{3}\b", text.lower())
                  if a != loaded]
        if others:
            elsewhere.append(said)
            understood.append(said)
            # Checked below when every structure it names is a committed
            # fixture — `gawp-cli run` resolves `load 1crn` on disk and
            # never fetches, so R7 is not in question for those.
            have = {os.path.basename(f).split(".")[0].lower()
                    for f in os.listdir("fixtures/cif")}
            if all(a in have for a in others):
                parse_only.append(said)
            return found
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
            return found
        # **THE SENTENCE IS ALIVE IF ANY OF ITS LINES RESOLVES HERE.**
        alive = False
        quiet_here = False
        not_atoms = False
        for l in selecting:
            if VISIBILITY.search(l):
                n, spoken = resolve_on_show(cli, structure, l)
            elif needs_an_antecedent(l):
                n, spoken = resolve_in_a_script(cli, structure, l)
            else:
                n, spoken = resolve(cli, structure, l, png)
                # Alone it found nothing: was it given its name on the
                # line before? See `binding_before`.
                if n in (0, -1):
                    given = binding_before(cli, rows, index, l)
                    if given:
                        again = resolve_after_its_binding(
                            cli, structure, given, l)
                        if again[0] > 0:
                            n, spoken = again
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
            # **AND THEN ASKED WHETHER THE PICTURE CHANGED.** "Not made of
            # atoms" was where a sentence went to be believed: `colour the
            # surface by electrostatics` printed NOT DRAWN and was counted
            # understood here for 14 sentences in 323.
            parse_only.append(said)
            return found
        if alive:
            understood.append(said)
            # **A LABEL THAT SAYS SOMETHING IS ASKED WHAT IT WROTE.** The
            # object resolving shows the label has somewhere to go, and
            # nothing about what it says: `with their element` and `with
            # their B-factor` were both understood on that, for as long
            # as both drew the default label. See `Bench.label`.
            if any(verb_checks.LABEL_CLAUSE.match(l) for l in selecting):
                parse_only.append(said)
            # And a statement about the figure is asked for the figure.
            elif any(verb_checks.FIGURE_STATEMENT.match(l) for l in selecting):
                parse_only.append(said)
            # **AND SO IS A SHOW, A HIDE OR A COLOUR — 2026-12-30.** These
            # were understood when their object selected atoms, which is
            # what `show the ligand as spheres` did while it drew sticks.
            # The object resolving says the statement has something to
            # act on. Whether it acted is a picture.
            elif any(re.match(r"(show|hide|colour) ", l) for l in selecting):
                parse_only.append(said)
            return found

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
            return found

        dead.append((said, text))
        if quiet_here:
            silent.append((said, text))
        return found

    # 16, measured on one stratum once the probes stopped queueing for
    # the GPU: 43 s at 6, 30 s at 10, 24 s at 16, the same verdicts.
    jobs = int(os.environ.get("GAWP_COVERAGE_JOBS", "0")) or min(
        16, os.cpu_count() or 1)
    if True:
        for found in each(classify, list(enumerate(rows)), jobs):
            for into, new in zip((understood, dead, refused, elsewhere, absent, silent, scene_level, parse_only), found):
                into.extend(new)

    n = len(rows)

    # **THE BEHAVIOURAL PASS — ONE CHECK PER VERB**, 2026-12-29.
    #
    # See `verb_checks.py` for why the differential it replaces was not a
    # check. It runs BEFORE the bands are printed, because it changes
    # them: a sentence GAWP parsed and then declined to do is not
    # understood, and until today it was counted as if it were.
    no_check, no_verb = verb_checks.missing(cli)
    if no_check or no_verb:
        print("error: the verbs and their checks disagree. No check for: "
              "%s. A check for no verb: %s. Every verb gets one, or the "
              "understood band has a hole in it again."
              % (no_check or "none", no_verb or "none"), file=sys.stderr)
        return 1
    did, declined, quiet, cannot_run = [], [], [], []
    per_verb: dict[str, list[int]] = {}
    if parse_only:
        # A bench holds a scratch directory and its own baselines, so each
        # worker gets one, and the verdicts are put back in corpus order.
        def check_some(mine):
            bench = verb_checks.Bench(cli, structure, os.getcwd())
            verdicts = []
            try:
                for said in mine:
                    _, canon = render_of(cli, said)
                    verdicts.append((said,) + tuple(bench.check(
                        said, canon,
                        antecedent=any(needs_an_antecedent(l)
                                       for l in canon),
                        # The engine's own word that the object is not
                        # atoms (`hide the surface`): there is nothing
                        # for the marker colour to find.
                        atoms=said not in not_atoms_said)))
            finally:
                bench.close()
            return verdicts

        not_atoms_said = set(scene_level)
        shares = [parse_only[k::jobs] for k in range(jobs)]
        by_sentence = {}
        if True:
            for verdicts in each(check_some, [m for m in shares if m], jobs):
                for said, verdict, why, verb in verdicts:
                    by_sentence[said] = (verdict, why, verb)
        for said in parse_only:
            verdict, why, verb = by_sentence[said]
            tally = per_verb.setdefault(verb, [0, 0, 0, 0])
            if verdict == "did":
                did.append((said, why)); tally[0] += 1
            elif verdict == "declined":
                declined.append((said, why)); tally[1] += 1
            elif verdict == "silent":
                quiet.append((said, why)); tally[2] += 1
            else:
                cannot_run.append((said, why)); tally[3] += 1
    not_done = {s for s, _ in declined} | {s for s, _ in quiet}
    understood = [s for s in understood if s not in not_done]
    selects_nothing = len(dead)
    for said, why in declined:
        dead.append((said, why))
    for said, why in quiet:
        dead.append((said, why))
        silent.append((said, why))

    # Every sentence and the band it landed in, for whoever is about to
    # work on the grammar and needs the list rather than two examples of
    # each reason. Written only when asked for; the gate does not ask.
    dump = os.environ.get("GAWP_COVERAGE_DUMP")
    if dump:
        dead_why = dict(dead)
        why = dict(refused)
        with open(dump, "w", encoding="utf-8") as fh:
            for number, said in enumerate(rows, 1):
                band = ("refused" if said in why
                        else "dead" if said in dead_why else "understood")
                fh.write("%s\t%s\t%d\t%s\t%s\n" % (
                    band, stratum_of.get(said, "-"), number, said,
                    why.get(said) or dead_why.get(said, "")))
    print("corpus      %s — %d sentences" % (corpus, n))
    print("structure   %s (for the resolve check)" % structure)
    print()
    print("understood  %4d  %5.1f%%   parsed, and GAWP did it" % (
        len(understood), 100 * len(understood) / n))
    print("dead        %4d  %5.1f%%   parsed, and GAWP did not do it" % (
        len(dead), 100 * len(dead) / n))
    print("  of those  %4d          select nothing in ANY fixture"
          % selects_nothing)
    print("  of those  %4d          GAWP said it would not: not measured, "
          "not applied, not found" % len(declined))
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
    print("            %4d          understood on the verb's own check: a "
          "number, a moved picture, a file, a bound name" % len(did))
    print("            %4d          understood on the parser's word, because "
          "this machine cannot ask (named below)" % len(cannot_run))
    if stratum_of:
        dead_set = {s for s, _ in dead}
        refused_set = {s for s, _ in refused}
        print()
        print("by stratum  %-9s %5s %11s %6s %8s" % (
            "", "n", "understood", "dead", "refused"))

        def row(name, mine):
            if not mine:
                return
            d = sum(1 for r in mine if r in dead_set)
            f = sum(1 for r in mine if r in refused_set)
            u = len(mine) - d - f
            print("stratum     %-9s %5d %5d %4.1f%% %6d %8d" % (
                name, len(mine), u, 100 * u / len(mine), d, f))
        present = set(stratum_of.values())
        for name in [x for x in ("F323", "EN", "PML", "CXC") if x in present] \
                + sorted(present - {"F323", "EN", "PML", "CXC"}):
            row(name, [r for r in rows if stratum_of.get(r) == name])
        # The three that came from the other viewers' documentation, as
        # one row: the figure `docs-775` was published as.
        row("docs", [r for r in rows
                     if stratum_of.get(r) in ("EN", "PML", "CXC")])
        # **THE HALF THAT WAS NOT TUNED ON.** Rules were written against
        # the odd-numbered English sentences and the even-numbered ones
        # were left alone, so the second row says whether a rule family
        # generalises or merely memorised its examples. Numbered by the
        # sentence's own number in its origin, which never changes.
        english = [(number_of.get(r, k), r) for k, r in enumerate(rows, 1)
                   if stratum_of.get(r) == "EN"]
        row("EN tuned", [r for k, r in english if k % 2 == 1])
        row("EN held", [r for k, r in english if k % 2 == 0])
    if per_verb:
        print()
        print("one check per verb — what each was asked, and how the "
              "sentences that reached it fared:")
        print("  %-11s %4s %8s %6s %6s   %s" % (
            "", "did", "declined", "silent", "cannot", "the question"))
        for verb in sorted(per_verb, key=lambda v: -sum(per_verb[v])):
            a, b, c, d = per_verb[verb]
            asked = verb_checks.QUESTIONS.get(verb) or verb_checks.VERBS.get(
                verb, ("", "the command bar changes the script as it says"))[1]
            print("  %-11s %4d %8d %6d %6d   %s" % (verb, a, b, c, d, asked))
        unused = sorted(v for v in verb_checks.VERBS
                        if v not in per_verb
                        and verb_checks.VERBS[v][0] != "resolve")
        if unused:
            print("  no sentence in this corpus reached: %s"
                  % ", ".join(unused))
    print()
    if declined:
        print("parsed, and GAWP said it would not:")
        for said, why in declined:
            print("  %-44s %s" % (said[:44], why[:110]))
        print()
    if quiet:
        print("parsed, and nothing happened — the silent band:")
        for said, why in quiet:
            print("  %-44s %s" % (said[:44], why[:110]))
        print()
    if cannot_run:
        print("understood on the parser's word — not checkable here, each "
              "with its reason:")
        for item, why in cannot_run:
            print("  %-46s %s" % (item[:46], why))
        print()
    if absent:
        print("absent from this structure, satisfied by another fixture:")
        for said, where in absent:
            print("  %-44s → %s" % (said[:44], where))
        print()
    if selects_nothing:
        print("the dead ends that select nothing — no committed fixture "
              "satisfies these:")
        for said, text in dead[:selects_nothing]:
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
