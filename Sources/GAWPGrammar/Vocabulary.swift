/// GRAMMAR.md §4, §5 — the closed vocabulary. Every multi-word terminal is listed
/// here and matched longest-first by the parser.
enum Vocab {

    // MARK: Verbs (GRAMMAR.md §4 — exactly 16)

    static let verbPhrases: [(String, Verb)] = [
        ("re-resolve", .reResolve), ("look at", .lookAt),
        ("call that", .call), ("call those", .call),
        ("load", .load), ("show", .show), ("hide", .hide), ("colour", .colour),
        ("select", .select), ("measure", .measure), ("align", .align),
        ("unalign", .unalign), ("compare", .compare), ("label", .label),
        ("spin", .spin), ("compute", .compute), ("export", .export),
        // SYMMETRY_MAPS.md §2.3, "Further verbs": `sharpen the map by −50 Å²`
        // and `slice the map through ATP`. GRAMMAR.md §4's prose says "16
        // verbs"; these make 18, and the count is corrected in its decision
        // log rather than the spec's own examples being left unparseable (R1).
        ("sharpen", .sharpen), ("slice", .slice),
        // ANNOTATION.md §2 layer ④. 19 verbs now; the count lives in
        // GRAMMAR.md's decision log rather than the spec's examples being
        // left unparseable (R1).
        ("annotate", .annotate),
        // STYLE.md §10: `use the Elora style`. 20 verbs now, counted in
        // GRAMMAR.md's decision log for the same reason as the last two.
        ("use", .use),
    ]

    /// Input-only abbreviations and legacy synonyms (GRAMMAR.md §2).
    static let verbSynonyms: [String: String] = [
        "h": "hide", "s": "show", "sel": "select", "col": "colour",
        "c": "colour", "m": "measure", "l": "label", "exp": "export",
        "fetch": "load", "open": "load", "orient": "look at",
        "center": "look at", "centre": "look at", "zoom": "look at",
        "ray": "export", "png": "export", "super": "align", "cealign": "align",
        "reresolve": "re-resolve",
        // `note` is what a user reaches for first; it means annotate.
        "note": "annotate", "assert": "annotate",
    ]

    // MARK: Entities (GRAMMAR.md §5)

    static let entityPhrases: [(String, Entity)] = [
        ("the protein", .protein), ("the ligand", .ligand),
        // Longest-first matching matters here: "the nucleic acid" must be
        // tried before "the nucleic", and "the DNA" is a synonym rather than
        // a separate entity because a figure's caption says DNA while the
        // grammar keeps one canonical form.
        ("the nucleic acid", .nucleicAcid), ("the nucleic acids", .nucleicAcid),
        ("the dna", .nucleicAcid), ("the rna", .nucleicAcid),
        ("the interface", .interface), ("the pocket", .pocket),
        ("ball and stick", .atoms),  // guarded: only after `as`
        ("sidechains", .sidechains), ("side chains", .sidechains),
        ("backbone", .backbone), ("hydrogens", .hydrogens),
        ("residues", .residues), ("residue", .residues),
        ("atoms", .atoms), ("atom", .atoms),
        ("chains", .chains), ("chain", .chains),
        ("water", .water), ("waters", .water),
        ("metals", .metals), ("metal", .metals),
        ("helices", .helices), ("helix", .helices),
        ("sheets", .sheets), ("sheet", .sheets),
        ("loops", .loops), ("loop", .loops),
        ("structures", .structures), ("structure", .structures),
        ("predictions", .predictions), ("prediction", .predictions),
        ("models", .models), ("model", .models),
        ("frames", .frames), ("frame", .frames),
        ("seeds", .seeds), ("classes", .classes),
        ("both", .both),
        // SYMMETRY_MAPS.md §2.3's own examples: `show the map as mesh`,
        // `show the map within 2 Å of ATP`, `colour the map by local
        // resolution`. "the difference map" is the same entity — the
        // difference is detected from the data (§2.2 decision 2), not asserted
        // by the user, so it is a modifier on the noun rather than a noun of
        // its own.
        // Listed WITHOUT the article as well: `parseNounPhrase` strips
        // articles before matching, so "the map" alone would never match —
        // which is why every other entity here is also listed bare.
        ("the map", .map), ("the difference map", .map),
        ("difference map", .map), ("map", .map), ("maps", .map),
        // Bare as well as articled, for the reason stated above.
        ("the ramachandran", .ramachandran), ("ramachandran", .ramachandran),
        ("the ramachandran plot", .ramachandran),
        ("ramachandran plot", .ramachandran),
    ]

    static let entitySynonyms: [String: String] = [
        "wat": "water", "h2o": "water", "hoh": "water",
        "hydro": "hydrogens", "hydrogen": "hydrogens", "h": "hydrogens",
        "lig": "the ligand", "ligand": "the ligand",
        "prot": "the protein", "protein": "the protein", "polymer": "the protein",
        "dna": "the nucleic acid", "rna": "the nucleic acid",
        "nucleic": "the nucleic acid", "nucleic acid": "the nucleic acid",
        "sc": "sidechains", "bb": "backbone",
        "res": "residues", "resi": "residues", "resn": "residues",
        // `everything` AND `all` ARE `atoms` BY ANOTHER NAME.
        //
        // Both were absent, so `colour everything by charge` reported
        // *"nothing in this structure is called 'everything'"* — false in the
        // same way §6's vague-term errors were, and about a word every PyMOL
        // user types without thinking: §12.1's own migration example opens
        // with `hide everything`. The converter handled it, so a MIGRATED
        // script worked while the same word typed by hand did not.
        //
        // SYNONYMS, not entity phrases. In the phrase table the parser sets
        // `wrotePlural = (name == entity.canonical)`, so "everything" came
        // back as the SINGULAR `colour atom by charge` — ungrammatical, and
        // not §5's spelling. A synonym renders the canonical form, which is
        // `atoms`. Recorded in GRAMMAR.md §5 and §14.
        "everything": "atoms", "all": "atoms",
    ]

    // MARK: Filters (GRAMMAR.md §5.1) — all keyword-led

    /// Flag filters take no operand.
    static let flagFilters: Set<String> = [
        "buried", "exposed", "charged", "polar", "hydrophobic", "aromatic",
        "conserved", "variable", "flexible", "rigid", "clashing", "mutated",
        "moved", "observed", "glycosylated", "phosphorylated", "engineered",
    ]

    /// MULTI-WORD flags, from `ANNOTATION.md` §7's own list of new filter
    /// terms. Matched longest-first, before the single-word set.
    ///
    /// `well supported by density` is the one §2.4 of SYMMETRY_MAPS.md turns
    /// into the whole point of the density-support layer — "select residues
    /// not well supported by density" is quoted there as the thing that must
    /// work — and it did not parse. `a crystal contact` is from the same list.
    /// Both read as adjectival phrases rather than clauses, so they belong
    /// with the flags and not with the filter heads.
    static let multiWordFlags: [String] = [
        "well supported by density", "not well supported by density",
        "a crystal contact", "a biological interface",
    ].sorted { $0.count > $1.count }

    /// Multi-word filter heads, matched longest-first.
    static let filterHeads: [String] = [
        "that moved more than", "that moved", "mutated from", "present in",
        "missing from", "the equivalent", "more than", "within", "touching",
        "named", "with", "of", "in", "from", "at frame", "at model",
        "at seed", "at class", "at", "when", "by",
    ]

    /// `GRAMMAR.md` §5 specifies `above` and `below`. "at least" and "at most"
    /// were in this list but the filter parser consumes a single token, so they
    /// could never match — and mapping them onto above/below would be wrong,
    /// since those are exclusive and "at least" is inclusive. Removed rather
    /// than half-supported (GRAMMAR.md §14, 2026-11-17).
    /// **PREPOSITIONS THAT MEAN THE SAME THING, per verb.**
    ///
    /// Marc, 2026-11-23: *"Surely compare 'with' and compare 'to' should be
    /// the same? I want GAWP to be aware of subtle language changes like
    /// this so it is flexible."*
    ///
    /// He is right, and it is the point of the project: `compare 1ubi with
    /// 1ubq` was refused with "nothing to compare it with" because the
    /// parser produced a decoration modifier instead of a target, while
    /// `compare 1ubi to 1ubq` worked. Two spellings of one English sentence,
    /// one of them a dead end.
    ///
    /// THIS IS NOT LOOSENING THE GRAMMAR. §4's closed verb set is unchanged
    /// and the canonical rendering is unchanged -- `compare A with B`
    /// renders as `compare A to B`, exactly as `5A` renders as `5 Å` and
    /// `color` as `colour`. Several spellings in, ONE form out, so a script
    /// is still deterministic and still diffable.
    ///
    /// Kept per-verb on purpose. `with` means a DECORATION in `show the
    /// protein as cartoon with shadows` and a PROPERTY in `label the protein
    /// with residue name`; a blanket rename would break both. Only verbs
    /// whose canonical form takes `to` accept these.
    static let targetSynonyms: Set<String> = [
        "with", "against", "onto", "versus", "vs", "v",
    ]

    /// **Prepositions a verb accepts in place of its canonical one.**
    ///
    /// ONE TABLE, so adding flexibility is a line here rather than a new
    /// special case in the parser. Keyed by verb because the same word means
    /// different things elsewhere: `with` is a target for `compare`, a
    /// DECORATION in `show … with shadows`, a PROPERTY in `label … with
    /// residue name` and a FILTER in `residues with B-factor above 40`.
    ///
    /// The value is the canonical head the clause parser dispatches on, and
    /// the statement renders in the canonical spelling, so several ways in
    /// still give one form out.
    static let prepositionSynonyms: [Verb: [String: String]] = [
        // §4: `compare STRUCT to STRUCT`, `align NOUN to NOUN`.
        .compare: ["with": "to", "against": "to", "onto": "to",
                   "versus": "to", "vs": "to", "v": "to"],
        .align:   ["with": "to", "against": "to", "onto": "to",
                   "versus": "to", "vs": "to", "v": "to"],
        // §4: `label NOUN with PROPERTY`. `by` is what `colour` uses for the
        // same idea, so a user who has just typed `colour the protein by
        // chain` reaches for it here too.
        .label:   ["by": "with"],
    ]

    /// The verbs whose canonical target preposition is `to`.
    ///
    /// `align NOUN to NOUN` and `compare STRUCT to STRUCT`, per §4's table.
    static let takesTarget: Set<Verb> = [.align, .compare]

    static let comparators: [String] = ["above", "below"]

    // MARK: Styles (STYLE.md §2 — fourteen)

    static let stylePhrases: [String] = [
        "ball and stick", "lines", "sticks", "spheres", "dots",
        "cartoon", "ribbon", "tube", "worm", "trace",
        "surface", "mesh", "volume", "slice",
    ]
    static let styleSynonyms: [String: String] = [
        "putty": "worm", "sausage": "worm", "b_factor_putty": "worm",
        "nonbonded": "lines", "wire": "lines", "stick": "sticks",
        "sphere": "spheres", "cpk": "spheres", "vdw": "spheres",
        "nb_spheres": "spheres", "dot": "dots", "ribbons": "ribbon",
        "cartoons": "cartoon", "isomesh": "mesh", "isosurface": "surface",
    ]

    // MARK: Colour (STYLE.md §1 — 12 hues x 5 steps)

    static let hues: [String] = [
        "red", "orange", "yellow", "lime", "green", "teal",
        "cyan", "blue", "indigo", "violet", "magenta", "pink",
    ]
    static let steps: [String] = ["pale", "light", "deep", "dark"]
    static let neutrals: [String] = ["white", "black", "grey"]

    /// Named materials (STYLE.md §6). They may prefix a colour, as in
    /// `in waxy deep blue`, so the colour matcher has to know them.
    ///
    /// **A SECOND COPY OF `Material.allCases`, and it has already drifted
    /// once.** `GAWPGrammar` sits below `GAWPStyle` and cannot import it, so
    /// the list is duplicated by necessity rather than by choice — and adding
    /// `frosted` to the enum left this list at seven, so the material existed
    /// in the renderer and `in frosted white` would not parse. The enum was
    /// right, the grammar was right, and the figure was unreachable.
    ///
    /// `MaterialVocabularyTests` now compares the two, which is the only
    /// thing that can: a guard in the one test target that imports both.
    static let materials: [String] = [
        "matte", "glossy", "metallic", "glass", "waxy", "clay", "toon",
        "frosted",
    ]

    /// §4's `look at NOUN [from DIRECTION]`.
    ///
    /// **`DIRECTION` is a non-terminal §5 never defines**, which is why this
    /// sat recorded as an open item: `Modifier.Kind.fromDirection` has
    /// existed since Phase 1, no clause produced it, and §4's own example
    /// `look at ATP from the front` did not parse — an R1 violation, since
    /// the spec's examples win.
    ///
    /// The vocabulary is the six faces of a box, closed. It is the choice
    /// most consistent with the specs rather than a free invention: §4's
    /// example names `the front`, so `front` has to be in it, and the
    /// natural closure of one face is the other five. It is also what every
    /// viewer in the field offers under exactly these words.
    ///
    /// Deliberately NOT included: `down the two-fold` and other
    /// symmetry-relative views. Those need a symmetry axis the statement
    /// does not name, and inventing a syntax for them here would be the
    /// language decision this entry was waiting on. Six faces is the subset
    /// that needs no new idea.
    static let directions: [String] = [
        "front", "back", "left", "right", "top", "bottom",
    ]

    /// Legacy PyMOL/ChimeraX names, canonicalised (STYLE.md §1).
    static let legacyColours: [String: String] = [
        "deepsalmon": "deep pink", "salmon": "light pink", "smudge": "pale lime",
        "palecyan": "pale cyan", "paleyellow": "pale yellow",
        "lightblue": "light blue", "lightpink": "light pink",
        "slate": "light indigo", "firebrick": "dark red",
        "brightorange": "orange", "wheat": "pale orange",
        "tv_blue": "blue", "tv_red": "red", "tv_green": "green",
        "tv_yellow": "yellow", "tv_orange": "orange",
        "marine": "deep blue", "olive": "dark lime", "density": "dark indigo",
        "gray80": "grey 80%", "grey80": "grey 80%",
        "gray70": "grey 70%", "grey70": "grey 70%",
        "gray50": "grey 50%", "grey50": "grey 50%",
        "gray20": "grey 20%", "grey20": "grey 20%",
    ]

    /// `export [as FORMAT]` — GRAMMAR.md §4. See the §14 decision log.
    static let formats: Set<String> = ["png", "pdf", "svg", "tiff"]

    // MARK: Properties for `colour by` / `with <property>`

    static let properties: [String] = [
        "b-factor", "bfactor", "occupancy", "plddt", "pae", "iptm", "ptm",
        "conservation", "charge", "electrostatics", "rmsf", "rmsd",
        "chain", "element", "secondary structure", "depth", "rscc",
        "local resolution", "flexibility", "hydrophobicity",
    ]

    /// Canonical capitalisation for properties that are acronyms or hyphenated.
    static let propertyDisplay: [String: String] = [
        "b-factor": "B-factor", "bfactor": "B-factor", "plddt": "pLDDT",
        "pae": "PAE", "iptm": "ipTM", "ptm": "pTM", "rmsf": "RMSF",
        "rmsd": "RMSD", "rscc": "RSCC",
    ]

    // MARK: Decorations (STYLE.md §3)

    static let decorationHeads: [String] = [
        "yellow carbons", "cyan carbons", "carbons", "outlines", "shadows",
        "ambient occlusion", "carve", "probe", "hydrogens", "sidechains",
        "labels", "arrows", "flat sheets", "their names", "names",
        "filled bases", "base blocks", "base slabs", "base ladder",
        "ladder rungs", "ring fill", "bases",
        "hydrogen bonds", "contacts", "clashes",
    ]

    // MARK: Pronouns (GRAMMAR.md §5.3)

    /// SYMMETRY_MAPS.md §3.1 — measurement kinds, matched longest-first.
    /// Decorations that take a colour in front of them (STYLE.md §11).
    /// `with yellow carbons` — not `with yellow outlines`, which the spec does
    /// not give a colour, so the list is only what is specified as colourable.
    static let colourableDecorations: Set<String> = ["carbons", "hydrogens"]

    /// Decorations GAWP RECOGNISES, as opposed to the ones it draws.
    ///
    /// `with X` parses any name at all, so `show residues with clashes as
    /// sticks` became a decoration nobody applied — and the sticks went on
    /// **all 660 atoms**, a figure of the whole protein captioned as a
    /// subset. The note said "with clashes: not applied in v1", which a user
    /// reads as a skipped flourish rather than as *your selection was
    /// ignored*.
    ///
    /// Recognised is not the same as drawn: `with arrows` is recognised and
    /// explained ("strand arrows are drawn by the cartoon itself"). The list
    /// exists so an UNrecognised word can be refused instead of becoming a
    /// silent no-op, and it lives here rather than in the executor because
    /// it is a fact about the language.
    /// STYLE.md §8's shipping set, spelled as §8 spells it.
    ///
    /// Held here rather than read from `ExportPreset`, because GAWPGrammar
    /// must not depend on GAWPStyle — and asserted equal to that enum by a
    /// test, so the two cannot drift. A preset the grammar can say but the
    /// exporter cannot honour would be worse than one it cannot say.
    static let journalPresets: [String] = [
        "Nature single column", "Nature double column",
        "Science single column", "Cell single column",
        "Cell double column", "PNAS single column",
        "eLife single column", "ACS single column",
        "IUCr single column", "slide", "poster", "thesis",
    ]

    static let decorations: Set<String> = [
        "outlines", "hydrogens", "labels", "arrows", "sidechains",
        "shadows", "carve", "carbons", "probe",
        // v1.1 scope item 5. `with outlines` is the precedent: a decoration
        // that names a screen-space pass rather than a thing in the scene.
        "hatching",
        // THE NUCLEIC-ACID BASE OPTIONS, one per shape the three reference
        // packages draw. `bases` on its own is for the negative form,
        // `without bases` — §3's `without arrows` is the precedent for a
        // decoration spelled as a removal.
        "bases", "filled bases", "base blocks", "base slabs",
        "base ladder", "ladder rungs", "ring fill",
    ]

    static let measureKinds: [String] = [
        "hydrogen bonds", "buried area", "radius of gyration", "centre of mass",
        "contacts", "clashes", "distance", "angle", "dihedral", "rmsd",
    ]

    /// Measurement kinds whose canonical form carries the definite article.
    ///
    /// Per-kind English, taken from `SYMMETRY_MAPS.md` §3's own examples: it
    /// writes "measure **the** radius of gyration of the protein" and "measure
    /// **the** buried area between …", but "measure hydrogen bonds between …"
    /// and "measure clashes in …" with no article. Singular noun measurements
    /// take it; plural and acronym ones do not.
    static let articledMeasureKinds: Set<String> = [
        "buried area", "radius of gyration", "centre of mass",
        "distance", "angle", "dihedral",
    ]

    static let pronouns: Set<String> = ["it", "that", "them", "those", "these"]

    static let articles: Set<String> = ["the", "a", "an"]

    static let units: [String: String] = [
        "a": "Å", "å": "Å", "ang": "Å", "angstrom": "Å", "angstroms": "Å",
        "degree": "°", "degrees": "°", "deg": "°",
    ]
}
