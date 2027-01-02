#!/usr/bin/env python3
"""One behavioural check per verb — did GAWP do what the sentence said?

`language_coverage.py` could ask one question of an understood sentence:
how many atoms did its object select? That question exists for the five
verbs whose object is a selection. For the other twenty-two the harness
fell back on a DIFFERENTIAL — render the script with the sentence and
without, and call it done if the report gained a line.

On 2026-12-29 that was read line by line for the first time, and for seven
of the 65 sentences it passed, the line it had gained was the engine
saying it had NOT done it:

    measure the dihedral of residue 45    NOT MEASURED: GAWP does not
                                          compute a dihedral yet
    spin                                  not applied — a still figure
                                          cannot spin
    show hydrogen bonds to the ligand     a filter's target cannot carry
                                          a clause

A check that passes on the words "not measured" is not a check. And the
twenty it excused as uncheckable were the verbs with the plainest effects
of all: a file that arrives, a name that binds, a line that is undone.

So each verb has its own question here, and the question is about the
thing the verb is FOR:

    a measurement      returns a number
    a camera           moves the picture   (see figure_diff.py)
    a view             comes back when asked for
    a spin             turns the frame a moment later, and stops when told
    an export          a file arrives because the sentence asked
    a name             resolves afterwards to the atoms it was given
    a typed action     changes the script the way it says

`VERBS` below is the table. `missing()` compares it with the verbs the
binary itself publishes, so a twenty-eighth verb without a check fails
the run instead of joining the understood band on the parser's word.

**FOUR VERDICTS, AND ONLY ONE OF THEM IS UNDERSTOOD.**

    did        the check passed; the evidence is kept
    declined   GAWP said, in words, that it did not do it
    silent     nothing said, and nothing happened
    cannot     this machine cannot ask — each with its reason
"""
import json
import os
import re
import shutil
import subprocess
import tempfile

import figure_diff

NUMBERS = re.compile(r"[\d.]+")

# The engine's own ways of saying it did not do something. Matched on the
# lines a sentence ADDS to the report, never on the whole report: the
# baseline has refusals of its own (none today) and they are not this
# sentence's.
NOT_DONE = re.compile(
    r"NOT MEASURED|NOT APPLIED|NOT RUN|NOT FOUND|NOT WRITTEN|NOT COMPUTED"
    r"|NOT COUNTED|NOT DRAWN|REFUSED|not applied|was never loaded"
    r"|RELEASED NOTHING"
    r"|no view called|cannot carry a clause|^error:")

# The one thing a report may say that counts FOR a sentence without the
# picture changing: that what was asked for is already the case. Printed
# by `UnappliedStatements` for an assembly that is the deposited chains.
ALREADY = re.compile(r"^\w+\s+already so — ")

# A figure has changed when more of it than this has moved. Two renders of
# one script measured 0.00000 here at figure_diff.LEVEL, a label measured
# 0.00124 and the smallest camera move tried (2°) measured 0.07570 — so the
# floor sits an order of magnitude under the smallest real change and is
# still four hundred pixels of a 1051 × 788 page.
FLOOR = 0.0005
# Two manganese ions as spheres are 0.2% of 1ATP's figure; a tenth of the
# smallest thing a sentence hides is still far above a stray pixel.
MARKER_FLOOR = 0.00005

# Where every camera check starts from. NOT the opening view: `reset the
# view` and `look at everything` restore the opening view, so against it
# they change nothing and would be scored silent for doing their job.
DISPLACED = ["turn the view 35 degrees about y",
             "turn the view 20 degrees about x"]


def undone(line: str):
    """The statement that puts a scene where `line` would have to move it.

    A scene statement asked of a scene that already agrees with it changes
    nothing, and that is the statement working: `show atoms with shadows`
    on a figure that opens with shadows, `colour the background in white`
    on a white page. So when the plain comparison shows no change, the
    check is run again from the opposite state — the same reason the
    camera checks start from DISPLACED rather than from the opening view.
    None when no opposite is known, and then no change means no change.
    """
    low = line.lower()
    if low.startswith("hide "):
        if "label" in low:
            return "label the ligand"
        return "show " + line[5:]
    # A lighting rig has no `without` either: its opposite is another
    # rig. Three point is what a figure opens in, so asked of the opening
    # scene it changes nothing — and that is the statement working.
    m = re.match(r"(show (?:atoms|everything) with )(three point|flat|rim"
                 r"|dramatic) lighting$", line, re.I)
    if m:
        return m.group(1) + ("rim" if m.group(2).lower() == "flat"
                             else "flat") + " lighting"
    # **A SCALE BAR OF A STATED LENGTH IS ASKED FROM ANOTHER LENGTH.** From
    # `hide the scale bar` a bar of any length is a change, so a statement
    # whose number was read by nothing would pass. From a bar half or twice
    # as long, only the right length is.
    m = re.match(r"show an? ([\d.]+) Å scale bar$", line, re.I)
    if m:
        n = float(m.group(1))
        return "show a %g Å scale bar" % (n / 2 if n >= 10 else n * 2)
    # A size has no `without`: its opposite is another size.
    m = re.match(r"(show atoms with stick radius )([\d.]+)$", line, re.I)
    if m:
        return m.group(1) + ("0.06" if float(m.group(2)) > 0.12 else "0.4")
    m = re.match(r"(show atoms with sphere scale )([\d.]+)$", line, re.I)
    if m:
        return m.group(1) + ("0.4" if float(m.group(2)) > 0.7 else "1")
    m = re.match(r"(show atoms with label size )([\d.]+)$", line, re.I)
    if m:
        return m.group(1) + ("5" if float(m.group(2)) > 8 else "12")
    if " without " in low:
        return line.replace(" without ", " with ", 1)
    if " with " in low and low.startswith("show "):
        return line.replace(" with ", " without ", 1)
    # A material with no colour: matte is what a figure opens in, so
    # `colour atoms in matte` is asked from glossy, and every other
    # material from matte.
    m = re.match(r"(colour .+ in )(matte|glossy|metallic|glass|waxy|clay"
                 r"|toon|frosted)$", line, re.I)
    if m:
        return m.group(1) + ("glossy" if m.group(2).lower() == "matte"
                             else "matte")
    if low.startswith("colour the background"):
        return ("colour the background in white" if "black" in low
                else "colour the background in black")
    if low.startswith("show "):
        return "hide " + line[5:].split(" as ")[0].split(" with ")[0]
    return None


ATOMIC_STYLES = ("lines", "sticks", "ball and stick", "spheres", "dots")
POLYMER_STYLES = ("cartoon", "ribbon", "tube", "worm", "trace")
STYLE_LINE = re.compile(r"show (.+) as (%s)$"
                        % "|".join(ATOMIC_STYLES + POLYMER_STYLES), re.I)
COLOUR_LINE = re.compile(r"colour (.+) (in|by) (.+)$", re.I)


def setups(line: str):
    """The scenes a statement is asked again from, when it changed
    nothing in the opening one. Each is a list of lines to run first.

    **A STYLE IS ASKED FROM ANOTHER STYLE, AND FROM NOTHING ELSE —
    2026-12-30.** `show the ligand as spheres` changed 0.0000% of a figure
    that opens with its small molecules as sticks, and was understood:
    first because a `show` was scored on whether its object selected
    atoms, and then — had anyone asked for a picture — because the only
    opposite on offer was `hide the ligand`, from which sticks drawn
    under the name of spheres are a change like any other. So the
    opposite of a style is the SAME atoms in a DIFFERENT style, and a
    statement that cannot be told from it has not been obeyed.

    A colour is asked from another colour, and then from the same with
    its atoms put on show, because colouring water that a figure opens
    without is done and cannot be seen.
    """
    m = STYLE_LINE.match(line)
    if m:
        obj, style = m.group(1), m.group(2).lower()
        if style in ATOMIC_STYLES:
            other = "sticks" if style == "spheres" else "spheres"
        else:
            other = "tube" if style == "cartoon" else "cartoon"
        return [["show %s as %s" % (obj, other)]]
    out = []
    opposite = undone(line)
    if opposite:
        out.append([opposite])
    m = COLOUR_LINE.match(line)
    if m and not opposite:
        obj = m.group(1)
        other = "white" if "black" in m.group(3).lower() else "black"
        out.append(["colour %s in %s" % (obj, other)])
        out.append(["show %s as spheres" % obj,
                    "colour %s in %s" % (obj, other)])
    if line.lower().startswith("hide ") and "label" not in line.lower():
        out.append(["show %s as spheres" % line[5:]])
    return out

# **A STATEMENT ABOUT THE FIGURE, WRITTEN ON `atoms`.** `show atoms with
# shadows`, `show atoms without outlines`, `show atoms with stick radius
# 0.3`: the object is the default one and always resolves, so resolving
# says nothing. Until 2026-12-30 that is all these were asked — and `show
# atoms with stick radius 0.18`, which is the radius a stick already has
# and changes nothing by construction, was understood.
FIGURE_STATEMENT = re.compile(r"show (?:atoms|everything) with(?:out)? \S")

# A label with a clause after its object: `with …` or `as …`.
LABEL_CLAUSE = re.compile(r"(label .+?) (with|as) .+$")
# `label the figure …` is the figure's title, not a label on atoms.
FIGURE_TITLE = re.compile(r"label the (?:figure|image|picture)"
                          r"(?: as (.+))?$", re.I)
LABEL_LINE = re.compile(r"^label\s+(.*)$")
# A question about the program or the file: answered in the report, and
# nothing is drawn. `Report` in the grammar has the same six.
QUESTIONS = {
    "report": "the report answers, and the answer agrees with the binary, "
              "an earlier line or the structure's own file",
}
REPORT = re.compile(r"show the (version|view matrix|views|colours|"
                    r"alternate locations|assemblies|"
                    r"structure information)$")

# verb → (kind, what the check asks). The keys are the verbs as
# `gawp-cli grammar` spells them.
VERBS = {
    "show":       ("resolve", "its object selects atoms in a fixture"),
    "hide":       ("resolve", "its object selects atoms in a fixture"),
    "colour":     ("resolve", "its object selects atoms in a fixture"),
    "select":     ("resolve", "its object selects atoms in a fixture"),
    "label":      ("resolve", "its object selects atoms in a fixture; with "
                              "a clause, the clause changes what is written"),
    "load":       ("report",  "the report counts the atoms that arrived"),
    "measure":    ("report",  "the report carries the number"),
    "count":      ("report",  "the report carries the number"),
    "compute":    ("report",  "the report carries what was computed"),
    "mutate":     ("report",  "the report counts atoms out and atoms in"),
    "annotate":   ("report",  "the report counts the residues annotated"),
    "align":      ("report",  "the report carries the fit"),
    "unalign":    ("report",  "the report says what was released"),
    "compare":    ("report",  "the report carries the comparison"),
    "sharpen":    ("report",  "the report carries the map's new B"),
    "re-resolve": ("report",  "the report counts what the name now holds"),
    "look at":    ("camera",  "the picture moves"),
    "turn":       ("camera",  "the picture moves"),
    "pan":        ("camera",  "the picture moves"),
    "zoom":       ("camera",  "the picture moves"),
    "clip":       ("camera",  "the picture changes"),
    "slice":      ("camera",  "the picture changes"),
    "use":        ("use",     "a view moves the picture; a style is named "
                              "in the report or changes the picture"),
    "save":       ("save",    "a saved view comes back; a saved session "
                              "is written"),
    "spin":       ("spin",    "the frame two seconds in has turned, and "
                              "`spin nothing` leaves it at rest"),
    "export":     ("file",    "a file arrives because the script asked"),
    "call":       ("binding", "the name resolves to the atoms it was given"),
    "split":      ("objects", "a tiling after it moves the picture, and "
                              "without it is refused"),
    "tile":       ("objects", "objects a split made are moved apart"),
    "combine":    ("objects", "a tiled figure comes back to the opening one"),
    "rename":     ("renaming", "the new name counts atoms, and did not "
                               "before the statement"),
    "renumber":   ("renaming", "the number it starts from counts different "
                               "atoms than before the statement"),
}

# Where each verb's report lines begin.
TAGS = {"re-resolve": ("re-resolve", "resolve"), "load": ("load",),
        "compare": ("compare", "rmsd"), "align": ("align", "rmsd")}

MAGIC = {"png": b"\x89PNG", "pdf": b"%PDF", "tiff": (b"II*\x00", b"MM\x00*"),
         "tif": (b"II*\x00", b"MM\x00*"), "svg": (b"<?xml", b"<svg")}


# A journal page named in a sentence: it decides the size, whatever else
# the sentence says.
PAGE = re.compile(r"\b(column|slide|poster|thesis)\b", re.I)


def png_size(path):
    """(width, height) from a PNG's IHDR."""
    with open(path, "rb") as fh:
        head = fh.read(24)
    return (int.from_bytes(head[16:20], "big"),
            int.from_bytes(head[20:24], "big"))


def png_clear(path):
    """The share of a PNG's pixels that are fully transparent, 0.0 to 1.0.

    Read out of the file, not out of the report: 0.0 for a PNG with no
    alpha channel at all, and for one whose alpha is 255 throughout —
    which is what every GAWP figure was before 2026-12-31, whatever the
    sentence said about its background.
    """
    import struct
    import zlib
    data = open(path, "rb").read()
    pos, idat, width, height, kind = 8, b"", 0, 0, 0
    while pos + 8 <= len(data):
        (length,) = struct.unpack(">I", data[pos:pos + 4])
        tag = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + length]
        if tag == b"IHDR":
            width, height, depth, kind = struct.unpack(">IIBB", body[:10])
            if depth != 8 or kind != 6:
                return 0.0
        elif tag == b"IDAT":
            idat += body
        pos += 12 + length
    raw = zlib.decompress(idat)
    stride = width * 4
    prev = bytearray(stride)
    clear = 0
    at = 0
    for _ in range(height):
        f = raw[at]
        row = bytearray(raw[at + 1:at + 1 + stride])
        at += 1 + stride
        for i in range(stride):
            a = row[i - 4] if i >= 4 else 0
            b = prev[i]
            c = prev[i - 4] if i >= 4 else 0
            if f == 1:
                row[i] = (row[i] + a) & 255
            elif f == 2:
                row[i] = (row[i] + b) & 255
            elif f == 3:
                row[i] = (row[i] + ((a + b) >> 1)) & 255
            elif f == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pr = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                row[i] = (row[i] + pr) & 255
        clear += row[3::4].count(0)
        prev = row
    return clear / float(max(1, width * height))


def shape(lines):
    """Report lines with every number replaced, so a timing is not news."""
    return {NUMBERS.sub("#", ln.rstrip()) for ln in lines if ln.strip()}


def verb_of(canon_line: str):
    """The verb a canonical line opens with, longest spelling first."""
    low = canon_line.lower()
    for verb in sorted(VERBS, key=len, reverse=True):
        if low == verb or low.startswith(verb + " "):
            return verb
    # `look along` is `look at`'s other spelling in the canonical text.
    if low.startswith("look "):
        return "look at"
    return None


def published(cli: str):
    """The verbs the binary says it has."""
    r = subprocess.run([cli, "grammar"], capture_output=True, text=True)
    try:
        return sorted(e["verb"] for e in json.loads(r.stdout)["verbs"])
    except (ValueError, KeyError, TypeError):
        return []


def missing(cli: str):
    """(verbs with no check, checks for no verb). Both must be empty."""
    have = set(published(cli))
    return sorted(have - set(VERBS)), sorted(set(VERBS) - have)


# What only a network can answer: a PDB entry, a UniProt accession, an
# EMDB map.
ACCESSION = re.compile(
    r"\b(?:[0-9][A-Za-z0-9]{3}"
    r"|[OPQ][0-9][A-Z0-9]{3}[0-9]"
    r"|[A-NR-Z][0-9][A-Z][A-Z0-9]{2}[0-9]"
    r"|EMD-?[0-9]{3,6})\b")


# **HOW MANY SAMPLES A PROBE FIGURE IS TRACED WITH.** A figure with
# shadows traces, and every probe here is one; at the export's own count
# a probe takes 1.24 s of the one GPU and at 16 it takes 0.15 s. These
# figures are compared with each other for whether a sentence changed
# the picture, at a threshold of 24 levels a channel, and are not kept.
# `GAWP_COVERAGE_SAMPLES=0` traces them as an export would.
PROBE_SAMPLES = os.environ.get("GAWP_COVERAGE_SAMPLES", "16")
if PROBE_SAMPLES == "0":
    PROBE_SAMPLES = ""


class Bench:
    """A scratch directory a script can run in, with what sentences name.

    `styles` and `fixtures` are linked so `use the press style` finds its
    sheet; `mutant.pdb` is a real structure, because two corpora say `load
    mutant.pdb` and a sentence should not be scored dead for naming a file
    the harness forgot to provide.
    """

    def __init__(self, cli: str, structure: str, root: str):
        self.cli = os.path.abspath(cli)
        self.structure = os.path.abspath(structure)
        self.dir = tempfile.mkdtemp(prefix="gawp-verbs-")
        for name in ("styles", "fixtures"):
            os.symlink(os.path.join(root, name), os.path.join(self.dir, name))
        pdbs = sorted(f for f in os.listdir(os.path.join(root, "fixtures/pdb"))
                      if f.endswith(".pdb"))
        if pdbs:
            shutil.copy(os.path.join(root, "fixtures/pdb", pdbs[0]),
                        os.path.join(self.dir, "mutant.pdb"))
        cifs = sorted(f for f in os.listdir(os.path.join(root, "fixtures/cif"))
                      if f.endswith(".cif"))
        # `open the file mutant.cif`, for the same reason as mutant.pdb.
        small = "1crn.cif" if "1crn.cif" in cifs else (cifs[0] if cifs else None)
        if small:
            shutil.copy(os.path.join(root, "fixtures/cif", small),
                        os.path.join(self.dir, "mutant.cif"))
        # What a sentence may NAME: another committed structure, and the
        # deposited map of the one loaded. `gawp-cli run` finds `load 1ubq`
        # in fixtures/ and never fetches, so R7 is not in question.
        self.accessions = {f.split(".")[0].lower() for f in cifs}
        self.loaded = os.path.basename(structure).split(".")[0].lower()
        deposited = "fixtures/maps/deposited/%s.ccp4" % self.loaded
        self.map = deposited if os.path.exists(
            os.path.join(root, deposited)) else None
        self.also = []
        self.n = 0
        self._base = {}

    def close(self):
        shutil.rmtree(self.dir, ignore_errors=True)

    def run(self, lines, out="png", at=None, page=True):
        """Run a script. Returns (ran, report lines, figure path or None).

        `out`: "png" names a figure outright; None passes no `--out`, so a
        figure is written only if the SCRIPT asks for one.

        `page`: False passes no `--export`, so the page is whatever the
        SCRIPT names. A journal preset on the command line wins over a
        size in the script, so with it a sentence asking for 1000 by 800
        pixels gets a file — 1051 by 788 — and a file is all `file` used
        to ask for.
        """
        self.n += 1
        stem = "p%04d" % self.n
        script = os.path.join(self.dir, stem + ".gawp")
        with open(script, "w", encoding="utf-8") as fh:
            fh.write("load %s\n" % self.structure)
            for line in self.also:
                fh.write(line + "\n")
            fh.write("show the protein as cartoon\n")
            for line in lines:
                fh.write(line + "\n")
        argv = [self.cli, "run", script]
        if page:
            argv += ["--export", "nature-single"]
        figure = None
        if out:
            figure = os.path.join(self.dir, stem + "." + out)
            argv += ["--out", figure]
        if at is not None:
            argv += ["--at-seconds", str(at)]
        if PROBE_SAMPLES:
            argv += ["--samples", PROBE_SAMPLES]
        try:
            r = subprocess.run(argv, capture_output=True, text=True,
                               timeout=300, cwd=self.dir)
        except subprocess.TimeoutExpired:
            return False, ["error: timed out"], None
        text = (r.stdout or "") + (r.stderr or "")
        # The script's own name is in the report (`session p0003.gawp`), and
        # it differs on every run, so it is not news either.
        lines_out = [ln.replace(stem, "probe") for ln in text.splitlines()]
        return r.returncode == 0, lines_out, figure

    def base(self, key, lines, at=None):
        """A baseline, rendered once — per set of things loaded."""
        key = (key, tuple(self.also))
        if key not in self._base:
            ok, report, figure = self.run(lines, at=at)
            if not ok:
                raise RuntimeError("the baseline %r did not run: %s"
                                   % (key, report[-1:]))
            self._base[key] = (shape(report), figure)
        return self._base[key]

    def needs(self, canon):
        """The `load` lines a sentence's own words call for."""
        text = " ; ".join(canon).lower()
        loads = [c.lower() for c in canon if verb_of(c) == "load"]
        also = []
        for acc in re.findall(r"\b[0-9][a-z0-9]{3}\b", text):
            if acc in self.accessions and acc != self.loaded \
                    and not any(acc in ld for ld in loads) \
                    and "load %s" % acc not in also:
                also.append("load %s" % acc)
        # **A SECOND STRUCTURE, FOR A SENTENCE THAT COUNTS TWO.** `align
        # model 2 to model 1` and `align the two structures` name nothing
        # by accession, so the loop above loads nothing and the sentence
        # is told, correctly, that one structure is not two. The second is
        # the first other fixture there is; which one does not matter to
        # the question, which is whether the pair was found.
        if not also and not loads and re.search(
                r"\bmodel 2\b|\b(the two|both) (structures|models)\b", text):
            other = sorted(a for a in self.accessions if a != self.loaded)
            if other:
                also.append("load %s" % ("1ubq" if "1ubq" in other
                                         else other[0]))
        # A mesh width is the weight of a MAP's lines: asked of a figure
        # with no map it changes nothing, and would be scored silent for
        # want of anything to draw.
        if self.map and re.search(r"\b(map|density|rscc)\b|\bmesh width\b",
                                  text) and not loads:
            also.append("load %s" % self.map)
        return also

    def new_files(self, before):
        return sorted(set(os.listdir(self.dir)) - before)

    # ── the kinds ────────────────────────────────────────────────────────

    def fresh(self, report, key="plain", lines=()):
        base, _ = self.base(key, list(lines))
        return sorted(shape(report) - base)

    def declined(self, fresh):
        for ln in fresh:
            if NOT_DONE.search(ln):
                return ln
        return None

    def hidden(self, canon, pre=()):
        """`hide X`: X is not in the picture afterwards.

        Not "the picture changed". The camera is fitted to what the script
        says is in the figure, so a hide turns the view and a fifth of the
        picture moves whether or not the atoms went — which is how `hide
        the ligand` could draw all 31 atoms of the ligand, bonds included,
        in every figure with a cartoon in it since 2026-11-19, and be
        understood. So the atoms are painted the marker colour and looked
        for: on show as spheres they must be found (the control, without
        which a colour that did not take would pass), and after the hide —
        from the opening scene AND from spheres — they must not be.

        None when the object cannot be found even on show: it is not made
        of atoms a colour reaches (`hide the scale bar`), and the scene
        check answers instead.
        """
        obj = canon[-1][5:]
        paint = "colour %s in yellow" % obj
        show = "show %s as spheres" % obj
        lead = list(pre) + canon[:-1]

        def painted(lines):
            """How much MORE of the figure is the marker colour once the
            object is painted — not how much is. A figure that opens in
            a rainbow has yellow in it already (a monomer, or two
            structures loaded), and `hide 1ubq`, which works, was scored
            silent on the yellow of the kinase beside it."""
            ok, report, with_paint = self.run(lines + [paint])
            if not ok or with_paint is None:
                return None, report
            found = figure_diff.marker_fraction(with_paint)
            if found <= MARKER_FLOOR:
                return 0.0, report
            ok, _, plain = self.run(lines)
            if not ok or plain is None:
                return None, report
            return max(0.0, found - figure_diff.marker_fraction(plain)), report

        seen, _ = painted(lead + [show])
        if seen is None or seen <= MARKER_FLOOR:
            return None
        for first in ([], [show]):
            left, report = painted(lead + first + [canon[-1]])
            said = [ln for ln in report if ln.startswith("hide ")
                    and "HID NOTHING" in ln]
            if said or left is None:
                return "declined", (said[0] if said else
                                    (report[-1] if report else "did not run"))
            if left > max(MARKER_FLOOR, seen * 0.02):
                return "silent", ("still in the picture: painting `%s` "
                                  "the marker colour after the hide%s adds "
                                  "%.3f%% of the figure, against %.3f%% on "
                                  "show" % (obj, " from spheres" if first
                                            else "", 100 * left, 100 * seen))
        return "did", ("painting `%s` the marker colour adds %.3f%% of the "
                       "figure on show, and nothing after the hide"
                       % (obj, 100 * seen))

    def report(self, verb, canon):
        ok, report, _ = self.run(canon)
        fresh = self.fresh(report)
        no = self.declined(fresh)
        if no or not ok:
            return "declined", (no or (report[-1] if report else "did not run"))
        tags = TAGS.get(verb, (verb,))
        echoes = {NUMBERS.sub("#", c) for c in canon}
        told = [ln for ln in fresh
                if ln.lower().startswith(tags) and "#" in ln
                and not any(e in ln for e in echoes)]
        if told and verb == "align":
            moved = self.moved_within(canon)
            if moved is not None:
                return moved
        # **`-> —` IS THE ANSWER "NO NUMBER", AND IT CARRIES A DATE.** The
        # date has digits in it, so a measurement that said *this residue
        # has no backbone torsion* passed for one that had measured
        # (2027-01-02: `measure the dihedral of the ligand`). A line whose
        # value is the dash is the statement declining, in words.
        blank = [ln for ln in told if re.search(r"->\s*—", ln)]
        if told and len(blank) == len(told):
            return "declined", blank[0]
        told = [ln for ln in told if ln not in blank]
        if told:
            return "did", told[0]
        return "silent", "the report gained no %s line with a number" % verb

    WITHIN = re.compile(r"^align (.+?) to (.+?)( by their .*)?$")
    LOADED_NAME = re.compile(
        r"^([0-9][a-z0-9]{3}|model \d+|the (two|other) \w+|both \w+|#\d+)$",
        re.I)

    def moved_within(self, canon):
        """`align chain I to chain E`: one part of a structure onto another.

        The report's RMSD line is the same line an alignment of two loaded
        structures prints, and that one moves nothing in the file's
        coordinates. This one says atoms moved, so it is asked whether
        they did: the distance between the two parts is measured in a
        script with the statement and in one without, and must differ.
        A fit computed and never applied reports the same RMSD and leaves
        the distance where it was.

        None when the statement is of two loaded structures.
        """
        m = self.WITHIN.match(canon[-1])
        if not m or self.LOADED_NAME.match(m.group(1)) \
                or self.LOADED_NAME.match(m.group(2)):
            return None
        ask = "measure the distance between %s and %s" % (m.group(1),
                                                         m.group(2))

        def distance(lines):
            ok, report, _ = self.run(lines + [ask])
            got = [ln for ln in report
                   if ln.startswith("measure") and "->" in ln and "Å" in ln]
            return got[-1].split("->")[1].split("Å")[0].strip() if ok and got \
                else None

        before, after = distance(canon[:-1]), distance(canon)
        if before is None or after is None:
            return "declined", ("the distance between the two could not be "
                                "measured, so nothing says the atoms moved")
        if before == after:
            return "silent", ("it reported a fit, and %s is still %s Å from "
                              "%s" % (m.group(1), after, m.group(2)))
        return "did", ("%s was %s Å from %s and is %s Å after the fit"
                       % (m.group(1), before, m.group(2), after))

    # **A MEASUREMENT OF THE ATOMS THAT ARE SELECTED.** `measure the angle
    # of it` is of whatever is selected, and the bench's usual antecedent
    # is the ligand, which is not three atoms: the statement declines, and
    # rightly. So this check selects the atoms the sentence is about —
    # three, four or two of one residue's backbone — and asks for more
    # than a number: the answer has to be the one the sentence that NAMES
    # those atoms in order gives. A selection has no order, so a wrong
    # middle atom is a different angle, and this is where it would show.
    SELECTED_MEASURE = re.compile(
        r"^measure the (angle|dihedral|distance) of it$")
    PICKED = {"angle": ["CA", "C", "O"], "dihedral": ["N", "CA", "C", "O"],
              "distance": ["CA", "O"]}

    def selected_measure(self, kind, canon):
        names = ["atoms named %s in residue 72" % n
                 for n in self.PICKED[kind]]
        # Selected out of order, so that reading the selection in the
        # order it was said cannot pass.
        select = "select " + " and ".join(names[1:] + names[:1])
        explicit = "measure the %s between %s and %s" % (
            kind, ", ".join(names[:-1]), names[-1])

        def number(lines):
            ok, report, _ = self.run(lines)
            got = [ln for ln in report if "->" in ln
                   and ("°" in ln or "Å" in ln)]
            if not ok or not got:
                return None
            return got[-1].split("->")[1].split("·")[0].strip()

        if number(canon[:-1] + canon[-1:]) is not None:
            return "silent", ("it gave a number with nothing selected: "
                              "a measurement of no atoms")
        asked = number(canon[:-1] + [select, canon[-1]])
        named = number([explicit])
        if asked is None:
            return "declined", ("with %s selected it measured nothing"
                                % ", ".join(self.PICKED[kind]))
        if named is None:
            return "cannot", "the sentence naming the atoms did not measure"
        if asked != named:
            return "silent", ("%s of the selected atoms, and %s when they "
                              "are named in order" % (asked, named))
        return "did", ("%s, which is what naming %s in order gives"
                       % (asked, ", ".join(self.PICKED[kind])))

    def camera(self, canon, pre=()):
        _, base_fig = self.base("displaced", DISPLACED)
        ok, report, figure = self.run(DISPLACED + list(pre) + canon)
        fresh = self.fresh(report, "displaced", DISPLACED)
        if not ok:
            return "declined", (report[-1] if report else "did not run")
        moved = figure_diff.changed_fraction(base_fig, figure)
        if moved > FLOOR:
            return "did", "%.1f%% of the figure moved" % (100 * moved)
        no = self.declined(fresh)
        if no:
            return "declined", no
        # The camera may say what a scene statement may: that what was
        # asked for is already the case.
        said = [ln for ln in fresh if ALREADY.search(ln)]
        if said:
            return "did", said[0]
        # **`clip nothing` ON A VIEW THAT IS NOT CLIPPED CHANGES NOTHING,
        # and that is it working** — the reason `undone` exists for scene
        # statements. Asked again from a clipped view, and held to both
        # halves: the picture has to leave the clipped one AND arrive back
        # at the unclipped one.
        if canon[-1].lower() == "clip nothing":
            lead = DISPLACED + list(pre) + canon[:-1] + [
                "clip the view to 12 angstroms"]
            ok_o, _, fig_o = self.run(lead)
            ok_t, _, fig_t = self.run(lead + canon[-1:])
            if ok_o and ok_t:
                left = figure_diff.changed_fraction(fig_o, fig_t)
                back = figure_diff.changed_fraction(base_fig, fig_t)
                if left > FLOOR and back <= FLOOR:
                    return "did", ("%.1f%% of the figure changed, from a "
                                   "view clipped to 12 Å" % (100 * left))
        return "silent", "the figure did not change (%.4f%%)" % (100 * moved)

    def figure(self, canon):
        """A style: the picture changes, or the report names the sheet."""
        _, base_fig = self.base("plain", [])
        ok, report, figure = self.run(canon)
        fresh = self.fresh(report)
        no = self.declined(fresh)
        if no or not ok:
            return "declined", (no or (report[-1] if report else "did not run"))
        moved = figure_diff.changed_fraction(base_fig, figure)
        if moved > FLOOR:
            return "did", "%.1f%% of the figure changed" % (100 * moved)
        told = [ln for ln in fresh if ln.lower().startswith("use")]
        if told:
            return "did", told[0]
        return "silent", "the figure did not change and the report is as it was"

    def use(self, canon):
        # The name as it was written: `F1` and `f1` are two views.
        # **THE OPENING LOOK IS SEEN ONLY FROM SOMEWHERE ELSE.** Asked of
        # the opening figure the sentence is right to change nothing, and
        # `figure` below would score it silent for that. So the look is
        # changed three ways first — a colour, a hide, a style — and the
        # sentence has to bring back the figure the structure opened in:
        # not merely a different one, which undoing any one of the three
        # would also be.
        if canon[-1].lower() == "use the opening look":
            _, base_fig = self.base("plain", [])
            away = list(canon[:-1]) + ["colour the protein in red",
                                       "hide chain I",
                                       "show the ligand as spheres"]
            ok_a, rep_a, fig_a = self.run(away)
            ok_b, rep_b, fig_b = self.run(away + canon[-1:])
            if not (ok_a and ok_b):
                bad = rep_b if ok_a else rep_a
                return "declined", (bad[-1] if bad else "did not run")
            no = self.declined(self.fresh(rep_b))
            if no and "opening look" in no:
                return "declined", no
            left = figure_diff.changed_fraction(base_fig, fig_a)
            back = figure_diff.changed_fraction(base_fig, fig_b)
            if left > FLOOR and back <= FLOOR:
                return "did", ("a look changed over %.0f%% of the figure "
                               "came back to the one the structure opened "
                               "in" % (100 * left))
            return "silent", ("after it %.1f%% of the figure is still not "
                              "the opening one" % (100 * back))
        # **A COLOUR THE SCRIPT NAMES** changes nothing by being named,
        # so `figure` below would score it silent for being right. What
        # it has to do is paint, by its name, what the colour paints:
        # the same figure as the colour said outright, a different one
        # from the unpainted figure — and a different one from the name
        # used WITHOUT the line, or the name was a colour all along and
        # the sentence did nothing.
        named = re.match(r"use (\S.*) as (\S.*)$", canon[-1], re.I)
        if named:
            colour, name = named.group(1), named.group(2)
            lead = list(canon[:-1])
            _, base_fig = self.base("plain", [])
            ok_n, rep_n, fig_n = self.run(
                lead + [canon[-1], "colour the protein in %s" % name])
            if not ok_n:
                return "declined", (rep_n[-1] if rep_n else "did not run")
            no = self.declined(self.fresh(rep_n))
            if no:
                return "declined", no
            ok_h, _, fig_h = self.run(
                lead + ["colour the protein in %s" % colour])
            if not (ok_h and fig_h and fig_n and base_fig):
                return "silent", "the colour said outright drew no figure"
            painted = figure_diff.changed_fraction(base_fig, fig_h)
            if painted <= FLOOR:
                return "silent", ("%s itself painted nothing, so a name "
                                  "for it shows nothing" % colour)
            apart = figure_diff.changed_fraction(fig_h, fig_n)
            if apart > FLOOR:
                return "silent", ("by its name the colour painted a figure "
                                  "%.2f%% different from the colour itself"
                                  % (100 * apart))
            ok_u, _, fig_u = self.run(
                lead + ["colour the protein in %s" % name])
            if ok_u and fig_u and figure_diff.changed_fraction(
                    fig_h, fig_u) <= FLOOR:
                return "silent", ("`%s` paints that colour without being "
                                  "named, so the line did nothing" % name)
            return "did", ("use       `%s` painted %.0f%% of the figure as "
                           "%s does, and does not without the line"
                           % (name, 100 * painted, colour))
        m = re.match(r"use the (.+) view$", canon[-1], re.I)
        if not m:
            return self.figure(canon)
        # **A PROJECTION IS NOT A SAVED VIEW.** `use the orthographic
        # view` changes the rays and leaves the camera where it is, so the
        # question is whether the picture changed — from the opening
        # figure, which is in perspective, or from an orthographic one for
        # the sentence that asks for perspective. Asked of the saved-view
        # check below it would be scored silent for being right: nothing
        # saved under that name comes back.
        # **AND A FIELD OF VIEW IS ASKED AGAINST ANOTHER FIELD OF VIEW.**
        # Against the orthographic figure any perspective would pass, the
        # angle having done nothing. So the other figure is in perspective
        # too, at an angle this sentence did not ask for.
        fov = re.match(r"([0-9.]+)(°| degrees?) perspective$", m.group(1), re.I)
        if fov:
            other = "60" if abs(float(fov.group(1)) - 60) > 15 else "20"
            lead = list(canon[:-1]) + ["use the %s° perspective view" % other]
            ok_o, rep_o, fig_o = self.run(lead)
            ok_t, rep_t, fig_t = self.run(lead + canon[-1:])
            if not (ok_o and ok_t):
                bad = rep_t if ok_o else rep_o
                return "declined", (bad[-1] if bad else "did not run")
            no = self.declined(self.fresh(rep_t))
            if no:
                return "declined", no
            moved = figure_diff.changed_fraction(fig_o, fig_t)
            if moved > FLOOR:
                return "did", ("%.1f%% of the figure changed, from a %s° "
                               "field of view" % (100 * moved, other))
            return "silent", ("the figure is as it was at %s° (%.4f%%)"
                              % (other, 100 * moved))
        if m.group(1).lower() in ("orthographic", "perspective"):
            other = ("perspective" if m.group(1).lower() == "orthographic"
                     else "orthographic")
            lead = list(canon[:-1]) + ["use the %s view" % other]
            ok_o, rep_o, fig_o = self.run(lead)
            ok_t, rep_t, fig_t = self.run(lead + canon[-1:])
            if not (ok_o and ok_t):
                bad = rep_t if ok_o else rep_o
                return "declined", (bad[-1] if bad else "did not run")
            moved = figure_diff.changed_fraction(fig_o, fig_t)
            if moved > FLOOR:
                return "did", ("%.1f%% of the figure changed, from the %s "
                               "view" % (100 * moved, other))
            return "silent", ("the figure is as it was in the %s view "
                              "(%.4f%%)" % (other, 100 * moved))
        # **A VIEW HAS TO HAVE BEEN SAVED TO BE USED.** Asked of a script
        # that saved none, `use the front view` says "no view called front
        # has been saved" — correctly — and the sentence is scored dead
        # for the harness's omission. So the view is saved, the camera is
        # moved away, and the sentence has to bring it back.
        name = m.group(1)
        _, base_fig = self.base("displaced", DISPLACED)
        away = DISPLACED + ["save the view as %s" % name,
                            "turn the view 80 degrees about x"]
        ok_a, rep_a, fig_a = self.run(away)
        ok_b, rep_b, fig_b = self.run(away + canon)
        if not (ok_a and ok_b):
            bad = rep_b if ok_a else rep_a
            return "declined", (bad[-1] if bad else "did not run")
        left = figure_diff.changed_fraction(base_fig, fig_a)
        back = figure_diff.changed_fraction(base_fig, fig_b)
        if left > FLOOR and back <= FLOOR:
            return "did", ("a view saved as `%s` and left by %.0f%% of the "
                           "figure came back" % (name, 100 * left))
        no = self.declined(self.fresh(rep_b, "displaced", DISPLACED))
        if no:
            return "declined", no
        return "silent", ("after it %.1f%% of the figure is still elsewhere"
                          % (100 * back))

    def scene(self, canon, pre=()):
        """A statement about something that is not atoms: the picture
        changes, from the opening scene or from the opposite one."""
        lead = list(pre)
        # A stick radius is seen on sticks, and the opening scene has none.
        if "stick radius" in canon[-1].lower():
            lead.append("show the ligand as sticks")
        # And a sphere scale on spheres.
        if "sphere scale" in canon[-1].lower():
            lead.append("show the ligand as spheres")
        # And a label size on a label.
        if "label size" in canon[-1].lower():
            lead.append("label the ligand")
        # And a label height, in ångströms, on the same label.
        if "label height" in canon[-1].lower():
            lead.append("label the ligand")
        # And a mesh width on a mesh, which is the map's.
        if "mesh width" in canon[-1].lower():
            lead.append("show the map as mesh")
        # A label's colour is seen on a label, and a contour's on a
        # contour: the bench opens with neither.
        if canon[-1].lower().startswith("colour the labels "):
            lead.append("label the ligand")
        if canon[-1].lower().startswith("colour the map "):
            lead.append("show the map as mesh")
        # `make the surface 50% transparent` is about a surface, and the
        # bench opens on a cartoon. A sentence about a style is asked of
        # a figure that has one.
        # …and its plural, with or without the article: `hide the ribbons`
        # is the same sentence, and was asked of a figure with no ribbon.
        styled = re.match(r"(?:show|hide|colour) (?:the )?(surface|sticks"
                          r"|spheres|ribbon|lines|mesh)s?\b",
                          canon[0].lower())
        if styled:
            lead.append("show the protein as %s" % styled.group(1))
        _, base_fig = self.base(("scene", tuple(lead)), lead)
        ok, report, figure = self.run(lead + canon)
        fresh = self.fresh(report, ("scene", tuple(lead)), lead)
        # **A PANEL OF THE APP'S WINDOW IS NOT IN A FIGURE.** `show the
        # sequence` opens one when it is typed, and the run says so in as
        # many words: "Typing `show the sequence` opens it; a SCRIPT
        # cannot". This harness runs scripts and renders figures; it has
        # no window to look in, so it cannot say the panel opened and will
        # not say it did not. The Ramachandran plot says the same on an
        # `overlay` line.
        if ok and any(ln.startswith("overlay ") or "a SCRIPT cannot" in ln
                      for ln in fresh):
            return "cannot", ("it opens a panel in the app's window, and "
                              "this harness renders figures")
        no = self.declined(fresh)
        if no or not ok:
            return "declined", (no or (report[-1] if report else "did not run"))
        moved = figure_diff.changed_fraction(base_fig, figure)
        if moved > FLOOR:
            return "did", "%.2f%% of the figure changed" % (100 * moved)
        for first in setups(canon[-1]):
            lead2 = lead + canon[:-1] + first
            ok_o, _, fig_o = self.run(lead2)
            ok_t, rep_t, fig_t = self.run(lead2 + canon[-1:])
            if ok_o and ok_t:
                again = figure_diff.changed_fraction(fig_o, fig_t)
                if again > FLOOR:
                    return "did", ("%.2f%% of the figure changed, from `%s`"
                                   % (100 * again, "`, `".join(first)))
        said = [ln for ln in fresh if ALREADY.search(ln)]
        if said:
            return "did", said[0]
        return "silent", "the figure did not change (%.4f%%)" % (100 * moved)

    def save(self, canon):
        low = canon[0].lower()
        if "the view" not in low:
            return self.report_tagged(canon, ("session", "structure"))
        name = canon[0].split(" as ", 1)[-1].strip()
        _, base_fig = self.base("displaced", DISPLACED)
        away = DISPLACED + canon + ["turn the view 80 degrees about x"]
        ok_a, rep_a, fig_a = self.run(away)
        ok_b, rep_b, fig_b = self.run(away + ["use the %s view" % name])
        if not (ok_a and ok_b):
            bad = rep_b if ok_a else rep_a
            return "declined", (bad[-1] if bad else "did not run")
        left = figure_diff.changed_fraction(base_fig, fig_a)
        back = figure_diff.changed_fraction(base_fig, fig_b)
        if left > FLOOR and back <= FLOOR:
            return "did", ("turned away %.0f%% of the figure, and `use the "
                           "%s view` brought it back" % (100 * left, name))
        no = self.declined(self.fresh(rep_b, "displaced", DISPLACED))
        if no:
            return "declined", no
        return "silent", ("after `use the %s view` %.1f%% of the figure is "
                          "still elsewhere" % (name, 100 * back))

    RENAME = re.compile(r"^rename (.+) to chain (\S+)$")
    RENUMBER = re.compile(r"^renumber (.+) from (-?\d+)$")
    COUNTED = re.compile(r"\((\d+) atoms?\)|\b(\d+) atoms?\b")

    def renaming(self, verb, canon):
        """`rename chain I to chain P`, `renumber chain I from 1`.

        The report line says a chain has a new name. So the new name is
        asked for: `count atoms in chain P` has to count atoms after the
        statement, and count none, or be refused, in the same script
        without it. A renumbering is asked the number it starts from,
        which has to hold different atoms than it did.

        The question goes ABOVE the statement as well as below it in
        nothing here: a renaming holds for the whole script, and that is
        `parity-rename.gawp`'s to show in both binaries.
        """
        ok, report, _ = self.run(canon)
        no = self.declined(self.fresh(report))
        if no or not ok:
            return "declined", (no or (report[-1] if report else "did not run"))
        line = canon[-1]
        m = self.RENAME.match(line) if verb == "rename" \
            else self.RENUMBER.match(line)
        if not m:
            return "silent", "not a sentence this check can ask about: " + line
        if verb == "rename":
            ask = "count atoms in chain %s" % m.group(2)
        else:
            ask = "count atoms in residue %s" % m.group(2)
            # Where it is said of a chain, the chain's own residue.
            if re.match(r"^chain \S+$", m.group(1)):
                ask += " of " + m.group(1)

        def counted(lines):
            ok, rep, _ = self.run(lines + [ask])
            if not ok:
                return None
            got = [ln for ln in rep if ln.startswith("count")
                   and not NOT_DONE.search(ln)]
            for ln in reversed(got):
                hit = self.COUNTED.search(ln)
                if hit:
                    return int(hit.group(1) or hit.group(2))
            return 0

        after, before = counted(canon), counted(canon[:-1])
        if after is None:
            return "declined", "`%s` could not be asked after it" % ask
        before = before or 0
        if verb == "rename":
            if after > 0 and before == 0:
                return "did", "`%s` counts %d atoms, and none before" \
                    % (ask, after)
            return "silent", ("`%s` counts %d atoms after it and %d before"
                              % (ask, after, before))
        # (A renumbering onto the numbers the residues already have is
        # refused by the binary, and is `declined` above.)
        if after > 0 and after != before:
            return "did", "`%s` counts %d atoms, and %d before" \
                % (ask, after, before)
        return "silent", ("`%s` counts %d atoms after it and %d before"
                          % (ask, after, before))

    def objects(self, verb, canon):
        """`split atoms by chain`, `tile`, `combine`.

        A split moves nothing, in GAWP as in the programs it comes from,
        so its report line alone would be a sentence taken on its word.
        What it is FOR is the tiling after it: so the tiling is run with
        the split and without, and only the first may move the picture.
        A tiling needs objects, and is given them. A combining needs
        something to put back, and has to put back all of it.
        """
        _, base_fig = self.base("plain", [])
        lead = list(canon[:-1])
        if verb == "split":
            ok_s, rep_s, fig_s = self.run(canon + ["tile"])
            ok_t, rep_t, fig_t = self.run(lead + ["tile"])
            no = self.declined(self.fresh(rep_s))
            if no or not ok_s:
                return "declined", (no or (rep_s[-1] if rep_s else
                                           "did not run"))
            made = [ln for ln in self.fresh(rep_s)
                    if ln.lower().startswith("split") and "objects" in ln]
            moved = figure_diff.changed_fraction(base_fig, fig_s)
            alone = (figure_diff.changed_fraction(base_fig, fig_t)
                     if ok_t and fig_t else 0.0)
            if made and moved > FLOOR and alone <= FLOOR:
                return "did", ("%s; a tiling after it moves %.0f%% of the "
                               "figure, and without it none"
                               % (made[0], 100 * moved))
            return "silent", ("a tiling moved %.1f%% of the figure after "
                              "it and %.1f%% without it"
                              % (100 * moved, 100 * alone))
        if verb == "tile":
            pre = lead + ["split atoms by chain"]
            ok_a, rep_a, fig_a = self.run(pre)
            ok_b, rep_b, fig_b = self.run(pre + canon[-1:])
            if not (ok_a and ok_b):
                bad = rep_b if ok_a else rep_a
                return "declined", (bad[-1] if bad else "did not run")
            no = self.declined([ln for ln in self.fresh(rep_b)
                                if ln.lower().startswith("tile")])
            if no:
                return "declined", no
            moved = figure_diff.changed_fraction(fig_a, fig_b)
            if moved > FLOOR:
                return "did", ("the objects of a split were moved apart: "
                               "%.0f%% of the figure" % (100 * moved))
            return "silent", "after a split, the figure is where it was"
        pre = lead + ["split atoms by chain", "tile"]
        ok_a, rep_a, fig_a = self.run(pre)
        ok_b, rep_b, fig_b = self.run(pre + canon[-1:])
        if not (ok_a and ok_b):
            bad = rep_b if ok_a else rep_a
            return "declined", (bad[-1] if bad else "did not run")
        no = self.declined([ln for ln in self.fresh(rep_b)
                            if ln.lower().startswith("combine")])
        if no:
            return "declined", no
        away = figure_diff.changed_fraction(base_fig, fig_a)
        back = figure_diff.changed_fraction(base_fig, fig_b)
        if away > FLOOR and back <= FLOOR:
            return "did", ("a tiling that had moved %.0f%% of the figure "
                           "was put back" % (100 * away))
        return "silent", ("after it %.1f%% of the figure is still not "
                          "the opening one" % (100 * back))

    def report_tagged(self, canon, tags):
        ok, report, _ = self.run(canon)
        fresh = self.fresh(report)
        no = self.declined(fresh)
        if no or not ok:
            return "declined", (no or (report[-1] if report else "did not run"))
        told = [ln for ln in fresh if ln.lower().startswith(tags)]
        if told:
            return "did", told[0]
        return "silent", "nothing was written"

    def spin(self, canon):
        at = 2.0
        _, still = self.base("plain", [])
        stops = canon[-1].lower().strip() in ("spin nothing",)
        pre = ["spin"] if stops else []
        ok, report, figure = self.run(pre + canon, at=at)
        if not ok:
            return "declined", (report[-1] if report else "did not run")
        moved = figure_diff.changed_fraction(still, figure)
        if stops:
            # The control: without the sentence the frame HAS turned.
            ok_c, _, turning = self.run(pre, at=at)
            turned = figure_diff.changed_fraction(still, turning) if ok_c else 0
            if turned > FLOOR and moved <= FLOOR:
                return "did", ("a spin had turned %.0f%% of the figure %.0f s "
                               "in; after this it is at rest"
                               % (100 * turned, at))
            return "silent", ("the frame %.0f s in still differs by %.1f%%"
                              % (at, 100 * moved))
        if moved > FLOOR:
            return "did", ("%.0f%% of the figure has turned %.0f s in"
                           % (100 * moved, at))
        no = self.declined(self.fresh(report))
        if no:
            return "declined", no
        return "silent", "the frame %.0f s in is the frame at rest" % at

    # **AN EXPORT OF ATOMS IS CHECKED BY ITS ATOMS.** `export chain I as
    # pdb` was scored on a file arriving, and a file did: a PNG of the
    # whole figure. Five sentences passed on it until 2026-12-31.
    ATOMS = re.compile(r"\bas (pdb|cif|mmcif|fasta)\b|\.(pdb|cif|fasta)\b",
                       re.I)

    @staticmethod
    def atoms_in(path, ext):
        """How many atoms (or residues, for a sequence) a file holds."""
        with open(path, encoding="utf-8", errors="replace") as fh:
            lines = fh.read().splitlines()
        if ext == "fasta":
            if not lines or not lines[0].startswith(">"):
                return 0
            return sum(len(ln) for ln in lines if not ln.startswith(">"))
        return sum(1 for ln in lines if ln.startswith(("ATOM", "HETATM")))

    def written_atoms(self, canon):
        """(extension, count, report) of the atoms file a script writes."""
        before = set(os.listdir(self.dir))
        ok, report, _ = self.run(canon, out=None, page=False)
        made = [f for f in self.new_files(before) if not f.endswith(".gawp")]
        found = None
        for name in made:
            path = os.path.join(self.dir, name)
            ext = name.rsplit(".", 1)[-1].lower() if "." in name else ""
            if ext in ("pdb", "cif", "fasta") and found is None:
                found = (ext, self.atoms_in(path, ext))
            os.remove(path)
        others = [f for f in made if not f.endswith((".pdb", ".cif", ".fasta"))]
        return found, others, ok, report

    def atoms_file(self, canon):
        hit = self.ATOMS.search(canon[-1])
        # No format named: the structure is a PDB, the sequence a FASTA.
        want = (hit.group(1) or hit.group(2)).lower() if hit else (
            "fasta" if "sequence" in canon[-1].lower() else "pdb")
        want = "cif" if want == "mmcif" else want
        found, others, ok, report = self.written_atoms(canon)
        if found is None:
            no = self.declined(self.fresh(report))
            if no or not ok:
                return "declined", (no or (report[-1] if report
                                           else "did not run"))
            return "silent", ("the sentence asks for %s and no %s arrived%s"
                              % (want, want, ("; %s did" % ", ".join(others))
                                 if others else ""))
        ext, count = found
        if ext != want:
            return "silent", "the sentence asks for %s and a %s arrived" % (
                want, ext)
        if count == 0:
            return "silent", "the %s that arrived holds nothing" % ext
        unit = "residues" if ext == "fasta" else "atoms"
        # A part is fewer than the whole; the whole is what
        # `export the structure` writes to the same format.
        low = canon[-1].lower()
        whole = any(w in low for w in ("the structure", "the coordinates",
                                       "the sequence as")) \
            or low.strip() == "export the sequence"
        key = "atoms-" + ext
        if key not in self._base:
            every, _, _, _ = self.written_atoms(
                ["export the structure as %s" % ext])
            self._base[key] = every[1] if every else 0
        total = self._base[key]
        if not whole and total and count >= total:
            return "silent", ("the sentence names a part and the %s holds "
                              "all %d %s" % (ext, count, unit))
        if whole and total and count != total:
            return "silent", ("the sentence names the whole and the %s "
                              "holds %d of %d %s" % (ext, count, total, unit))
        return "did", "a %s arrived holding %d %s%s" % (
            ext, count, unit, "" if whole else " of %d" % total)

    def movie(self, canon):
        """`export a spin movie`: a movie, and something moving in it.

        Until 2027-01-01 this sentence was scored by `file` below, on a
        file arriving, and the file that arrived was a PNG of the figure
        at rest. Three sentences were understood on it. So: the file has
        to be a movie the binary can read back, with more than one
        frame, and the first frame has to differ from the middle one.
        """
        before = set(os.listdir(self.dir))
        ok, report, _ = self.run(canon, out=None)
        made = [f for f in self.new_files(before) if not f.endswith(".gawp")]
        movies = [f for f in made if f.lower().endswith(".mp4")]
        if not movies:
            no = self.declined(self.fresh(report))
            if no or not ok:
                return "declined", (no or (report[-1] if report
                                           else "did not run"))
            return "silent", ("no movie was written"
                              + (": it wrote %s" % ", ".join(sorted(made))
                                 if made else ""))
        path = os.path.join(self.dir, movies[0])
        r = subprocess.run([self.cli, "movie-info", path],
                           capture_output=True, text=True, cwd=self.dir)
        out = (r.stdout or "") + (r.stderr or "")
        frames = re.search(r"^movie\s+(\d+) frames", out, re.M)
        moved = re.search(r"^moved\s+([\d.]+)%", out, re.M)
        if r.returncode != 0 or not frames or not moved:
            return "silent", ("%s was written and is not a movie that "
                              "reads back" % movies[0])
        n, share = int(frames.group(1)), float(moved.group(1)) / 100
        if n < 2:
            return "silent", "the movie has %d frame" % n
        if share <= FLOOR:
            return "silent", ("%d frames, and the middle one is the first "
                              "one (%.1f%% differs)" % (n, 100 * share))
        return "did", ("%d frames, and %.0f%% of the picture differs "
                       "between the first and the middle one"
                       % (n, 100 * share))

    def file(self, canon, pre=()):
        if self.ATOMS.search(canon[-1]) or canon[-1].lower().strip() in (
                "export the structure", "export the sequence"):
            # `the selection` is the ligand the bench selects, as it is
            # for every other sentence that needs one.
            return self.atoms_file(list(pre) + canon)
        if re.search(r"\bmovie\b", canon[-1].lower()):
            return self.movie(list(pre) + canon)
        low = canon[0].lower()
        if any(w in low for w in ("the structure", "the session",
                                  "the coordinates")):
            return self.report_tagged(canon, ("structure", "session"))
        # The control, once: a script that does not say `export` writes no
        # figure when no `--out` is given. Without that, a file arriving
        # proves nothing about the sentence.
        if "nofile" not in self._base:
            before = set(os.listdir(self.dir))
            self.run([], out=None)
            stray = [f for f in self.new_files(before)
                     if not f.endswith(".gawp")]
            if stray:
                raise RuntimeError("a script with no export wrote %s, so "
                                   "the export check cannot be trusted"
                                   % stray)
            self._base["nofile"] = True
        # **A SENTENCE THAT NAMES A SIZE IS ASKED FOR THE SIZE.** Run with
        # no page on the command line, so the script's own is the only one,
        # and the file's dimensions are read out of it. Before 2026-12-31
        # `export at 1000x800` was understood on any file arriving, and the
        # file that arrived was 1051 by 788.
        sized = None
        if not any(PAGE.search(c) for c in canon):
            for c in canon:
                hit = re.search(r"\bat (\d+)x(\d+)\b", c)
                if hit:
                    sized = (int(hit.group(1)), int(hit.group(2)))
        before = set(os.listdir(self.dir))
        ok, report, _ = self.run(canon, out=None, page=sized is None)
        made = [f for f in self.new_files(before) if not f.endswith(".gawp")]
        for name in made:
            path = os.path.join(self.dir, name)
            ext = name.rsplit(".", 1)[-1].lower() if "." in name else ""
            head = open(path, "rb").read(8)
            want = MAGIC.get(ext)
            if want and head.startswith(want) and os.path.getsize(path) > 64:
                size = os.path.getsize(path)
                # **AND ONE THAT ASKS FOR NO GROUND IS ASKED FOR NONE.**
                # The clause parsed for months and the file came out on
                # white. A tenth of the frame clear is far below what any
                # figure leaves (three quarters, on the fixture) and far
                # above what an opaque file has, which is exactly none.
                if any("transparent background" in c.lower() for c in canon):
                    if ext != "png":
                        os.remove(path)
                        return "silent", ("the sentence asks for a "
                                          "transparent background and the "
                                          "file is a %s, which has none"
                                          % ext)
                    share = png_clear(path)
                    os.remove(path)
                    if share < 0.10:
                        return "silent", ("the sentence asks for a "
                                          "transparent background and "
                                          "%.1f%% of the file is clear"
                                          % (share * 100))
                    return "did", ("probe.png arrived with %.0f%% of the "
                                   "frame transparent" % (share * 100))
                if sized and ext == "png":
                    got = png_size(path)
                    os.remove(path)
                    if got != sized:
                        return "silent", ("the sentence asks for %d by %d "
                                          "pixels and the file is %d by %d"
                                          % (sized + got))
                    return "did", ("%s arrived at %d by %d pixels, the "
                                   "size asked for" % (("probe." + ext,)
                                                       + got))
                os.remove(path)
                shown = name if not name.startswith("p0") else "probe." + ext
                return "did", "%s arrived, %d bytes of %s" % (shown, size, ext)
        no = self.declined(shape(report))
        if no or not ok:
            return "declined", (no or (report[-1] if report else "did not run"))
        return "silent", "no figure arrived"

    def binding(self, canon):
        m = re.match(r"call (?:that|those|the selection) (.+)$", canon[-1],
                     re.I)
        if not m:
            return "cannot", "the name could not be read out of `%s`" % canon[-1]
        name = m.group(1)

        def counted(lines):
            ok, report, _ = self.run(lines)
            for ln in report:
                hit = re.match(r"count\s+.*\((\d+) atoms?\)", ln) \
                    or re.match(r"count\s+(\d+) atoms?", ln)
                if hit:
                    return int(hit.group(1)), report
            return None, report
        want, _ = counted(["count atoms in the ligand"])
        got, report = counted(["select the ligand"] + canon
                              + ["count atoms in %s" % name])
        if want and got == want:
            return "did", "`%s` holds the %d atoms it was given" % (name, got)
        no = self.declined(self.fresh(report))
        if no:
            return "declined", no
        return "silent", ("`%s` holds %s atoms; the ligand it was given has %s"
                          % (name, got, want))

    def typed(self, said):
        """A sentence the command bar answers before the parser."""
        r = subprocess.run([self.cli, "parse", "--as-typed", said],
                           capture_output=True, text=True, cwd=self.dir)
        out = (r.stdout or "").strip()
        if not out.startswith("action"):
            # `help`: an answer. It is understood if there is one — and
            # "I have no sentences with `color` in them" is not one. That
            # line is 41 characters, one more than this check asked for,
            # and `help color` was understood on it until 2026-12-30.
            if re.search(r"^I have no sentences with", out, re.M):
                return "silent", out.splitlines()[0]
            if r.returncode == 0 and len(out) > 40:
                return "did", "answered in %d line(s)" % len(out.splitlines())
            return "silent", "no answer"
        before = "show the ligand as sticks"
        r = subprocess.run([self.cli, "typed", before, said],
                           capture_output=True, text=True, cwd=self.dir)
        text = (r.stdout or "") + (r.stderr or "")
        script = [ln.split("|", 1)[1].strip() for ln in text.splitlines()
                  if ln.lstrip().startswith("|")]
        if re.search(r"^undo\s+dropped", text, re.M):
            if before not in script and not script:
                return "did", "the line before it is gone from the script"
            return "silent", "undo reported and the script still holds %r" % script
        if re.search(r"^reset\s", text, re.M):
            if not script:
                return "did", "the script is empty afterwards"
            return "silent", "reset reported and the script still holds %r" % script
        if re.search(r"^redo\s", text, re.M):
            r2 = subprocess.run([self.cli, "typed", before, "undo", said],
                                capture_output=True, text=True, cwd=self.dir)
            if "| " + before in (r2.stdout or ""):
                return "did", "the undone line is back in the script"
            return "silent", "redo did not put the line back"
        m = re.search(r"^pan\s+\S+ → `(.+)`", text, re.M)
        if m:
            verdict, why = self.camera([m.group(1)])
            return verdict, "wrote `%s`; %s" % (m.group(1), why)
        if re.search(r"^chrome\s", text, re.M):
            if script == [before]:
                line = re.search(r"^chrome\s+(.+)$", text, re.M).group(1)
                return "did", "%s, and the script is untouched" % line
            return "silent", "the panel toggled and the script changed too"
        return "cannot", "an action `gawp-cli typed` does not model"

    # ── the one entry point ──────────────────────────────────────────────

    def label(self, canon):
        """A label's clause has to change what is written.

        The report names every label it draws. The sentence is run, and
        then run again with its clause taken off: if the two wrote the
        same words, the clause was read by nothing — which is what every
        clause but `names` was until 2026-12-30.
        """
        def written(report):
            return [m.group(1) for m in map(LABEL_LINE.match, report) if m]
        m = LABEL_CLAUSE.match(canon[-1])
        ok, rep, figure = self.run(canon)
        if not ok:
            return "declined", (rep[-1] if rep else "did not run")
        mine = written(self.fresh(rep))
        no = [l for l in mine if "not applied" in l or "NOT DRAWN" in l
              or "REFUSED" in l]
        if no:
            return "declined", "label     " + no[0]
        if not mine:
            return "silent", "the report names no label"
        ok0, rep0, _ = self.run(canon[:-1] + [m.group(1)])
        bare = written(self.fresh(rep0)) if ok0 else []
        if mine == bare:
            return "silent", ("with and without its clause it wrote the "
                              "same: %s" % mine[0])
        # **AN ARROW HAS NO WORDS TO READ BACK, so it is looked for.** The
        # report says "an arrow, pointing at …" whether or not a path was
        # filled. Against the figure with NO label — not against the plain
        # label, from which an arrow that was never drawn is still a
        # change, because the plain label's text went.
        # **AND SO IS A MARKER**, which is a disc the height of the type:
        # a few hundred pixels of a million, so it is held to the floor a
        # single mark is held to and not the one a restyled chain is.
        mark = re.search(r" with an? (arrow|marker)s?$", canon[-1], re.I)
        if mark:
            ok1, _, without = self.run(canon[:-1])
            moved = (figure_diff.changed_fraction(without, figure)
                     if ok1 and figure and without else 0.0)
            floor = MARKER_FLOOR if mark.group(1).lower() == "marker" \
                else FLOOR
            if moved <= floor:
                return "silent", ("the report names %s and the figure "
                                  "has none (%.4f%% changed)"
                                  % ("an arrow" if floor == FLOOR
                                     else "a marker", 100 * moved))
            return "did", "label     %s — %.2f%% of the figure" % (
                mine[0], 100 * moved)
        return "did", "label     " + mine[0]

    def title(self, said, canon):
        """`label the figure as …`: the title is on the figure, and it
        says the words.

        Both halves. The picture changing shows that something was drawn
        top centre; it does not show WHAT, and the first title this bench
        ever saw read “electrostatics” for a sentence that said
        `electrostatic potential` — the vocabulary had folded the author's
        words into GAWP's on the way through. So the report's title line
        has to carry the words as they were said.
        """
        m = FIGURE_TITLE.match(canon[-1])
        _, base_fig = self.base(("scene", ()), [])
        ok, report, figure = self.run(canon)
        fresh = self.fresh(report, ("scene", ()), [])
        no = self.declined(fresh)
        if no or not ok:
            return "declined", (no or (report[-1] if report else "did not run"))
        line = [ln for ln in fresh if ln.startswith("title ")]
        if not line:
            return "silent", "the report names no title"
        words = m.group(1)
        # `fresh` lines have their numbers struck out (see `shape`), so the
        # words are struck the same way before they are looked for.
        if words and NUMBERS.sub("#", "“%s”" % words.strip()) not in line[0]:
            return "silent", ("the title does not say what was asked: %s"
                              % line[0])
        # **AND THE WORDS ARE THE ONES IN THE SENTENCE, not the ones in
        # the canonical line.** The canonical line is written by the same
        # parser that folded `electrostatic potential` into
        # `electrostatics`, so checking the title against it checks the
        # parser against itself — which is what the first version of this
        # did, and it passed with the folding put back. What was SAID is
        # the only copy the parser has not touched.
        drawn = re.search(r"“(.*)”", line[0])
        if words and drawn and drawn.group(1) not in NUMBERS.sub("#", said):
            return "silent", ("the title is not in the words that were "
                              "said: %s" % line[0])
        moved = figure_diff.changed_fraction(base_fig, figure)
        if moved <= FLOOR:
            return "silent", ("the report names a title and the figure did "
                              "not change (%.4f%%)" % (100 * moved))
        return "did", "%s — %.2f%% of the figure changed" % (
            line[0], 100 * moved)

    def cif(self, key):
        """A single-valued item of the structure's own mmCIF, or None."""
        try:
            with open(self.structure, encoding="utf-8") as fh:
                for line in fh:
                    if line.startswith(key + " ") or line.startswith(key + "\t"):
                        return line.split(None, 1)[1].strip()
        except OSError:
            pass
        return None

    def atom_rows(self):
        """How many atom records the structure's own file has."""
        n = 0
        try:
            with open(self.structure, encoding="utf-8") as fh:
                for line in fh:
                    if line[:5] == "ATOM " or line[:7] == "HETATM ":
                        n += 1
        except OSError:
            return None
        return n

    def altlocs(self):
        """How many atoms of the structure's own file carry an alternate
        location — counted from the file, not asked of GAWP."""
        cols, n = [], 0
        try:
            with open(self.structure, encoding="utf-8") as fh:
                for line in fh:
                    if line.startswith("_atom_site."):
                        cols.append(line.strip())
                    elif cols and line[:4] in ("ATOM", "HETA"):
                        f = line.split()
                        i = cols.index("_atom_site.label_alt_id")
                        if i < len(f) and f[i] not in (".", "?"):
                            n += 1
        except (OSError, ValueError):
            return None
        return n

    def reported(self, canon):
        """`show the version`, `show the views`: the report answers, and
        the answer is checked against something this bench can find out
        for itself.

        An answer is a line beginning `report`. That one exists says the
        question reached somebody; it does not say the answer is right, so
        each kind is asked something GAWP did not write: the version the
        binary gives for `--version`, a view this bench saved a line
        earlier, the structure's own file.
        """
        kind = REPORT.match(canon[-1]).group(1)
        ok, report, _ = self.run(canon)
        no = self.declined(report)
        if no or not ok:
            return "declined", (no or (report[-1] if report else "did not run"))
        lines = [ln[len("report"):].strip() for ln in report
                 if ln.startswith("report ")]
        if not lines:
            return "silent", "the report answers nothing"
        text = " ".join(lines)
        if kind == "version":
            r = subprocess.run([self.cli, "--version"], capture_output=True,
                               text=True, timeout=60)
            spec = re.search(r"spec (\S+)", r.stdout or "")
            if not spec or spec.group(1) not in text:
                return "silent", "not the version `--version` gives: " + text
        elif kind == "views":
            if "bench" in text:
                return "silent", "names a view nobody saved: " + text
            _, again, _ = self.run(["save the view as bench"] + canon)
            if not any(ln.startswith("report ") and "bench" in ln
                       for ln in again):
                return "silent", ("a view saved one line earlier is not "
                                  "listed: " + text)
        elif kind == "view matrix":
            def numbers(rep):
                return [float(x) for ln in rep if ln.startswith("report ")
                        for x in re.findall(r"-?\d+\.\d+", ln)]
            here = numbers(report)
            if len(here) != 16:
                return "silent", "not sixteen numbers: " + text
            _, again, _ = self.run(["turn the view 90 degrees about y"]
                                   + canon)
            if numbers(again) == here:
                return "silent", ("the matrix is the same after a quarter "
                                  "turn of the view")
        elif kind == "colours":
            named = re.findall(r"\b(red|blue|teal|violet)\b", text)
            if len(set(named)) < 4:
                return "silent", "names too few colours: " + text
            for hue in sorted(set(named)):
                r = subprocess.run([self.cli, "canon", "colour atoms in "
                                    + hue], capture_output=True, text=True,
                                   timeout=60)
                if r.returncode != 0:
                    return "silent", ("lists `%s`, which GAWP does not "
                                      "take as a colour" % hue)
        elif kind == "alternate locations":
            n = self.altlocs()
            if n is None:
                return "cannot", "the structure's file could not be read"
            if n == 0 and "no alternate locations" not in text:
                return "silent", "the file has none, and: " + text
            if n > 0 and not re.search(r"\b%d atoms\b" % n, text):
                return "silent", ("the file has %d, and: %s" % (n, text))
        elif kind == "structure information":
            n = self.atom_rows()
            entry = self.cif("_entry.id")
            if not n or entry is None:
                return "cannot", "the structure's file could not be read"
            if not re.search(r"\b%d atoms\b" % n, text):
                return "silent", ("the file has %d atom records, and: %s"
                                  % (n, text))
            if entry.upper() not in text:
                return "silent", ("the file is entry %s, and: %s"
                                  % (entry, text))
        elif kind == "assemblies":
            count = self.cif("_pdbx_struct_assembly.oligomeric_count")
            if count is None:
                return "cannot", ("this file lists its assemblies in a "
                                  "loop this bench does not read")
            if not re.search(r"— %s chain" % re.escape(count), text):
                return "silent", ("the file says %s chains, and: %s"
                                  % (count, text))
        return "did", lines[0]

    def check(self, said, canon, antecedent=False, atoms=True):
        """(verdict, evidence, verb) for one understood sentence."""
        if not canon:
            verdict, why = self.typed(said)
            return verdict, why, "typed"
        if atoms and canon[-1].lower().startswith("hide ") \
                and "label" not in canon[-1].lower():
            self.also = self.needs(canon)
            pre = ["select the ligand"] if antecedent else []
            answer = self.hidden(canon, pre)
            if answer:
                return answer[0], answer[1], "hide"
        if REPORT.match(canon[-1]):
            self.also = self.needs(canon)
            verdict, why = self.reported(canon)
            return verdict, why, "report"
        if FIGURE_TITLE.match(canon[-1]):
            self.also = self.needs(canon)
            verdict, why = self.title(said, canon)
            return verdict, why, "label"
        if LABEL_CLAUSE.match(canon[-1]):
            self.also = self.needs(canon)
            verdict, why = self.label(canon)
            return verdict, why, "label"
        # The LAST line names what the sentence is for: `ray trace and save
        # the image` is a decoration and then an export.
        self.also = self.needs(canon)
        verb = None
        for line in reversed(canon):
            verb = verb_of(line)
            if verb and VERBS[verb][0] != "resolve":
                break
        if verb is None or VERBS[verb][0] == "resolve":
            verb = verb_of(canon[0])
        if verb is None:
            return "cannot", "no verb this harness knows opens `%s`" % canon[0], "?"
        kind = VERBS[verb][0]
        picked = self.SELECTED_MEASURE.match(canon[-1])
        if picked:
            verdict, why = self.selected_measure(picked.group(1), canon)
            return verdict, why, "measure"
        pre = ["select the ligand"] if antecedent else []
        if verb == "unalign":
            # Nothing is aligned in a script that has just opened, and
            # `unalign` says so — correctly. Align it first, to the
            # structure the bench loaded.
            name = canon[-1].split(" ", 1)[-1].strip()
            pre = pre + ["align %s to %s" % (name, self.loaded)]
        if kind == "report":
            verdict, why = self.report(verb, pre + canon)
        elif kind == "camera":
            # **A WHOLE CIRCLE ENDS WHERE IT BEGAN.** `turn the view 360
            # degrees about y` is obeyed and leaves every pixel where it
            # was, which is what it asked for. A still figure cannot tell
            # that from a turn that never happened, so this check does not
            # pretend to.
            whole = re.search(r"\b(\d+(?:\.\d+)?) degrees\b", canon[-1])
            if verb == "turn" and whole and float(whole.group(1)) % 360 == 0:
                verdict, why = "cannot", ("a turn of a whole circle ends "
                                          "where it began, and a still "
                                          "figure cannot show it")
            else:
                verdict, why = self.camera(canon, pre)
        elif kind == "use":
            verdict, why = self.use(canon)
        elif kind == "save":
            verdict, why = self.save(canon)
        elif kind == "spin":
            verdict, why = self.spin(canon)
        elif kind == "file":
            verdict, why = self.file(canon, pre)
        elif kind == "binding":
            verdict, why = self.binding(canon)
        elif kind == "objects":
            verdict, why = self.objects(verb, canon)
        elif kind == "renaming":
            verdict, why = self.renaming(verb, canon)
        else:
            # A selection verb whose object is not atoms — the ground, an
            # overlay, a decoration, another structure by name.
            verdict, why = self.scene(canon, pre)
        # **OFFLINE IS NOT DEAD.** `load the AlphaFold model for P69905`
        # names nothing on this disk; R7 forbids the fetch that would
        # answer it, so the harness cannot ask and says so.
        #
        # **ONLY WHEN IT NAMES SOMETHING A DATABASE HOLDS.** The first
        # version asked only that the load found nothing and named no file,
        # and so believed `load the area of the ligand` — which is `get
        # the area of the ligand`, misread — and `load the session`. An
        # accession is what cannot be asked offline; anything else that
        # was not found was simply not found.
        if verb == "load" and verdict == "declined" and "NOT FOUND" in why \
                and not re.search(r"\.\w{2,4}\b", canon[-1]) \
                and ACCESSION.search(canon[-1]):
            verdict, why = "cannot", ("it names something to fetch, and "
                                      "this harness is offline (R7)")
        return verdict, why, verb
