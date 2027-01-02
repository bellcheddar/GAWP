/// **THE PROPERTIES A FIGURE CAN BE COLOURED BY, named once.**
///
/// `MissingInput.known` in `GAWPStyle` held this list, and the parser needs
/// it too: `colour rainbow` has to be told apart from `colour <a selection
/// called rainbow>`. `GAWPStyle` depends on `GAWPGrammar`, so the list lives
/// here and `known` reads it from here. A second copy in the parser is the
/// drift this project has paid for repeatedly.
///
/// Public because `GAWPStyle` reads it; the rest of `Vocab` is internal.
public enum ColourProperty {
    public static let names = [
        "chain", "element", "B-factor", "occupancy", "charge", "rainbow",
        "hydrophobicity", "secondary structure", "pLDDT", "RMSF",
        "PAE", "conservation", "electrostatics", "local resolution",
        // **ADDED LATE AND MISSING FROM HERE UNTIL 2026-12-04.**
        //
        // Both work -- `chemistry` arrived with the sequence ruler's
        // buttons and `motif` with the KLIFS colouring -- and both were
        // absent from this list, which is what `known` prints when it
        // does not recognise a property. So `colour the protein by
        // motif` on a structure KLIFS has never heard of answered "is
        // not a colouring GAWP knows" and then listed fourteen
        // properties that did not include the two it had just been
        // asked for.
        "chemistry", "motif",
        // **AND `domain`, 2026-12-11.** Marc asked for a Domains button
        // beside Motifs. It goes here for the reason the two above it
        // do: `known` is what a refusal prints, so a property missing
        // from this list is a working feature the tool denies having.
        // `colour the protein by domain` PARSED without it — an unknown
        // word after `by` is taken as the property and written down —
        // and then answered "is not a colouring GAWP knows".
        "domain",
        // **AND TWO OF MARC'S FOUR, 2026-12-18.** `props:
        // build-four-drop-two`. Both were accepted after `by` and in
        // neither this list nor `ColourScheme.indices`, which is the exact
        // shape of the three entries above: a word the grammar takes, the
        // renderer cannot draw, and the refusal then denies knowing.
        "depth", "flexibility",
        // **AND THE OTHER TWO, the same day.** RSCC and RMSD complete
        // `build-four`. They differ from the pair above in needing a
        // SECOND INPUT — an observed map, an alignment — which is why
        // `MissingInput.reason` has an entry for each: a figure with no
        // map loaded should be told to load one, not told the word is
        // unknown.
        "RSCC", "RMSD",
            "heteroatom",
    ]

    /// Longest first, so `secondary structure` is matched before any single
    /// word of it could be.
    static let byLength = names.sorted {
        $0.split(separator: " ").count > $1.split(separator: " ").count
    }

    /// **THE OTHER WORDS PEOPLE USE FOR THOSE FOURTEEN, INPUT ONLY.**
    ///
    /// 2026-12-01, from the vocabulary matrix. `colour by <property>` took
    /// ANY single word as the property and wrote it down: `colour atoms by
    /// spectrum`, `by bfactors`, `by confidence`, `by Rainbow` all parsed,
    /// all became script lines, and all then answered *"NOT DRAWN in v1 — is
    /// not a colouring GAWP knows"*. Each is one of the fourteen under
    /// another name, so the honest reading is the canonical one and the
    /// script should say it.
    ///
    /// Every value is a member of `names`; `ColourPropertyTests` holds that.
    /// Nothing here is ever WRITTEN — these widen what may be typed, and
    /// `canonical(_:)` is the only reader.
    ///
    /// Left out on purpose: `sequence`, `position` and `index` (a reader
    /// could mean residue TYPE by the first and nobody can say which the
    /// other two count), `conserved` (it is a filter word), `beta` (a strand
    /// as often as a B-factor) and `heteroatom` (ChimeraX's `byhetero`
    /// leaves the carbons alone, which `by element` does not).
    static let synonyms: [String: String] = [
        "bfactor": "B-factor", "bfactors": "B-factor", "b-factors": "B-factor",
        "b factor": "B-factor", "b factors": "B-factor", "b": "B-factor",
        "bfac": "B-factor", "b value": "B-factor", "b values": "B-factor",
        "b-value": "B-factor", "b-values": "B-factor",
        "temperature factor": "B-factor", "temperature factors": "B-factor",
        "temperature": "B-factor", "tempfactor": "B-factor",
        "temp factor": "B-factor", "thermal factor": "B-factor",
        "ss": "secondary structure", "sse": "secondary structure",
        "dssp": "secondary structure", "secondary": "secondary structure",
        "secondary structures": "secondary structure",
        // The plural, and the two words a structural biologist is as
        // likely to type. `fold` is left out deliberately: a fold is a
        // CATH or SCOP claim about shape and Pfam's domains are a claim
        // about sequence family, so answering one with the other would
        // put a different database's boundaries under the same word.
        // **`colour by heteroatom`**, Marc's ruling of 2026-12-18. It is a real
        // PyMOL and ChimeraX idiom that GAWP parsed and then ignored, which
        // is why it showed up as a coverage LIE rather than a gap.
        "heteroatoms": "heteroatom", "hetatm": "heteroatom",
        "hetatms": "heteroatom", "hetatom": "heteroatom",
        "hetatoms": "heteroatom", "het": "heteroatom",
        "hets": "heteroatom", "hetero": "heteroatom",
        "het atom": "heteroatom", "het atoms": "heteroatom",
        "hetero atom": "heteroatom", "hetero atoms": "heteroatom",
        // ChimeraX spells the scheme itself this way.
        "byhet": "heteroatom", "byhetero": "heteroatom",
        "domains": "domain", "pfam": "domain", "family": "domain",
        "families": "domain", "pfam domain": "domain",
        "pfam domains": "domain",
        "chains": "chain", "chain id": "chain", "chainid": "chain",
        "chain identifier": "chain",
        "elements": "element", "atom type": "element",
        "atom types": "element", "atom": "element", "cpk": "element",
        "element type": "element",
        "occupancies": "occupancy", "occ": "occupancy", "q": "occupancy",
        "charges": "charge", "formal charge": "charge",
        "formal charges": "charge",
        "spectrum": "rainbow", "rainbows": "rainbow", "n to c": "rainbow",
        "n-to-c": "rainbow", "residue number": "rainbow",
        "residue index": "rainbow", "sequence position": "rainbow",
        "hydrophobic": "hydrophobicity", "hydropathy": "hydrophobicity",
        "hydrophobicities": "hydrophobicity",
        "kyte-doolittle": "hydrophobicity",
        "plddts": "pLDDT", "confidence": "pLDDT",
        "model confidence": "pLDDT",
        "fluctuation": "RMSF", "fluctuations": "RMSF",
        "predicted aligned error": "PAE",
        "sequence conservation": "conservation",
        "electrostatic": "electrostatics",
        "electrostatic potential": "electrostatics",
        "potential": "electrostatics", "coulombic": "electrostatics",
        "esp": "electrostatics",
        "resolution": "local resolution", "locres": "local resolution",
    ]

    /// The one of the fourteen a word means, or nil when it means none.
    ///
    /// Case-blind, because the list is closed: `Rainbow` and `PLDDT` are the
    /// same two properties, and before this the script recorded whichever
    /// capitals had been typed.
    public static func canonical(_ said: String) -> String? {
        let key = said.lowercased()
        if let exact = names.first(where: { $0.lowercased() == key }) {
            return exact
        }
        return synonyms[key]
    }

    /// Every spelling `canonical` accepts, longest first, as lowercase word
    /// lists — what a rewrite needs to find one at the end of a sentence.
    /// **IS THIS THE FIRST WORDS OF A COLOURING, BUT NOT YET ALL OF THEM?**
    ///
    /// `local` is the start of `local resolution` and `secondary` of
    /// `secondary structure`, and `temperature` of `temperature factor`.
    /// The constrained decoder asks the parser whether a prefix is still
    /// alive, so a refusal that says "not a colouring" must say
    /// `.viablePrefix` for these and `.dead` only for a word no colouring
    /// begins with. Marking them all dead would make every multi-word
    /// colouring unreachable to the model — the guard would silently take
    /// away three of the list it was written to protect.
    public static func beginsAColouring(_ said: String) -> Bool {
        let k = said.lowercased()
        return spellingsByLength.contains {
            $0.count > 1 && $0.first == k
        }
    }

    static let spellingsByLength: [[String]] = (names.map { $0.lowercased() }
        + Array(synonyms.keys))
        .map { $0.split(separator: " ").map(String.init) }
        .sorted { $0.count > $1.count }
}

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
        // **THE CAMERA, which had no verb of its own.** Marc ruled on
        // 2026-11-25. Measured before asking: `view from the front`, `set
        // the view to front` and `orbit the view by 30 degrees` were all
        // refused, so a script recorded every part of a figure except the
        // orientation. 22 verbs now; the count lives in GRAMMAR.md's
        // decision log, as it has for the last four.
        //
        // `look along` is listed here too and is NOT a verb: it is a second
        // phrase for `look at`, the way `call those` is a second phrase for
        // `call that`. Longest-first matching puts it before `look at`
        // without either shadowing the other, since neither is a prefix of
        // the other.
        ("turn", .turn), ("save", .save), ("look along", .lookAt),
        // Separate objects, Marc's decision of 2027-01-01. See `Verb.split`.
        ("split", .split), ("tile", .tile), ("combine", .combine),
        // **THE CAMERA'S CENTRE AND SCALE, 2026-11-26.** `pan the view to
        // X Y Z` and `zoom the view to N angstroms`. 24 verbs now.
        //
        // `zoom` is ALSO a synonym for `look at` — `zoom ATP` means frame
        // ATP, which is what every other viewer's `zoom` does — and that
        // synonym is expanded before the verb table is consulted. The
        // parser keeps the word unexpanded only when `the view` follows it,
        // so the two spellings coexist: `zoom ATP` frames an object, `zoom
        // the view to 19.8 angstroms` sets the distance.
        ("pan", .pan), ("zoom", .zoom),
        // **A QUESTION ABOUT THE FIGURE, 2026-11-27.** `count the waters`.
        // 25 verbs now; the count lives in GRAMMAR.md's decision log, as it
        // has for the last five. See `Verb.count` for why it is not written
        // into the script.
        ("count", .count),
        // **THE ONE VERB THAT CHANGES COORDINATES, 2026-11-27.** `mutate
        // residue 45 of chain A to alanine`. 26 verbs now; see `Verb.mutate`
        // for why a coordinate change is allowed to have a sentence.
        ("mutate", .mutate),
        // **NAMES AND NUMBERS, 2027-01-01.** `rename chain I to chain P`
        // and `renumber chain I from 1`. 32 verbs now. See `Verb.rename`.
        ("rename", .rename), ("renumber", .renumber),
        // **THE DEPTH SLAB, 2026-12-17 — the clipping Marc asked for.**
        // `clip the view to 12 angstroms`. 27 verbs now; the count lives in
        // GRAMMAR.md's decision log, as it has for the last six.
        //
        // His first item of the day named four things — *"translation, zoom,
        // clipping, and better navigation overall"* — and clipping was the
        // one of the four with no state behind it, let alone a sentence.
        //
        // The shape is `zoom`'s exactly, down to reusing `consumeViewDistance`:
        // a verb, `the view`, `to`, and one length in ångströms. The unit is
        // written for `zoom`'s reason, which applies here with more force —
        // a bare number after `to` would read as a factor, and a slab is a
        // thickness, not a multiple of one.
        ("clip", .clip),
    ]

    /// Input-only abbreviations and legacy synonyms (GRAMMAR.md §2).
    static let verbSynonyms: [String: String] = [
        "h": "hide", "s": "show", "sel": "select", "col": "colour",
        "c": "colour", "m": "measure", "l": "label", "exp": "export",
        "fetch": "load", "open": "load", "get": "load", "download": "load",
        // **SAFE SYNONYMS, 2026-11-26.** Marc: *"between the grammar rules
        // and the foundation model, I want GAWP to be able to cope with
        // most obvious sentences it is given"*, with the rail gone and
        // typing the only way in.
        //
        // Fable read PyMOL's `keywords.py` (319 commands), ChimeraX's
        // command index (144) and Mol*'s query language and proposed these
        // as collision-free. Each is a FIRST WORD and nothing else in the
        // language claims it.
        //
        // Marc's own examples, judged rather than taken: `get` is safe and
        // is here. `display` is safe and overdue — the training corpus has
        // had it since 18 November and the parser never did. `make` and
        // `generate` are NOT here: of seven `make` sentences fable
        // collected, one means show-as-a-style, two mean colour, one
        // transparency, one "build me a surface" and two are taste. A word
        // that means five things needs a rule, not a table line, and a
        // wrong guess is worse than a refusal.
        "display": "show", "paint": "colour",
        // **`render` IS NOT HERE, AND THE REASON IS WORTH THE LINES.** It
        // was, for an hour, and `SaveAndSourceTests` caught it: `render the
        // image` is an EXPORT — `rewriteSaveAnImage` has handled that since
        // the `draw` discrimination was written, and its own comment says
        // *"`render NOUN` is a show … the word only becomes `export` in
        // front of a picture word"*. A flat synonym here made `render the
        // image` a show of a thing called "the image".
        //
        // So the word already had two meanings and the rule that knew both
        // only applied one of them: its else branch converted `draw` to
        // `show` and left `render` alone, which is why `render the ligand
        // as sticks` reached the verb table and was refused. The fix is one
        // word in THAT rule, not a line in this table.
        //
        // I checked this word for a prior claim before adding it and still
        // missed one: the grep found it in two show-verb rules and not in
        // the picture rewrite, which matches on a SET rather than a literal.
        // `around` was caught by a comment, this by a test.
        // **`add` AND `contour`, Marc 2026-12-12.** *"All show synonyms
        // should work ('display', 'fetch', 'add', 'draw'), and all
        // density synonyms."* Both were refused by name as not one of the
        // 26 verbs — which is true and unhelpful, since `display` is not
        // one of the 26 either. A synonym is not a verb; it is a spelling
        // of one, and the verb count in `GRAMMAR.md` §4 is unchanged.
        //
        // **`add` IS NOT HERE, AND I PUT IT HERE FIRST.** I argued it meant
        // one thing — put this in the figure — and the tests answered in
        // one run: `add hydrogens` means *compute* them, and the token
        // rewrite that says so never saw the word, because this table is
        // read first. That is the second time `add` has been written into
        // this table and taken back out; see `rewriteAddHydrogens`, which
        // records the first. It is narrow in `Parser.rewriteAddDensity`
        // instead, where it cannot reach a sentence that means something
        // else.
        //
        // `contour` means one thing in crystallography and is the word
        // for it: `contour the map at 1.5 sigma` is `show the map at 1.5
        // sigma`, and the σ modifier the sentence carries is already
        // parsed. It is also the word a Coot refugee reaches for first,
        // which is the whole audience §2.2 decision 4 was written for.
        "contour": "show",
        // **`remove` AND `delete` MEAN HIDE**, on Marc's ruling of
        // 2026-11-26. GAWP never destroys atoms — there is no sentence
        // that can, by design, because a figure's script has to regenerate
        // the figure from the file it names — so the nearest true thing to
        // "delete the waters" is to stop drawing them, and the script
        // records `hide water`, which is what actually happened.
        //
        // The alternative was to refuse both words and say GAWP only
        // hides. With the tool rail gone, `delete water` is a sentence
        // somebody types in their first minute, and a refusal that is
        // technically correct teaches them nothing.
        // **`close` JOINS THEM, 2026-12-19.** `close 1ubq` and `close
        // everything` are what a person types to be rid of a structure, and
        // the ruling above settles what that can mean: GAWP has no unload,
        // because a script must regenerate its figure from the file it
        // names. Hiding is the nearest true thing, and `hide 1ubq` is what
        // the script records — the same answer `delete 1ubq` has given since
        // that ruling, now reachable by the word a person closing a window
        // reaches for.
        //
        // **`start over` IS NOT HERE**, and that is the same ruling read the
        // other way: §14 says the statements ARE the session, so starting
        // over means emptying the script, which is an editor action and not
        // a statement a script can hold. A sentence that cannot be written
        // down is refused, and the model can say what to do instead.
        "remove": "hide", "delete": "hide", "close": "hide",
        "superpose": "align", "superimpose": "align", "overlay": "align",
        "pick": "select", "highlight": "select", "deselect": "select nothing",
        "calculate": "compute", "orient": "look at",
        "center": "look at", "centre": "look at", "zoom": "look at",
        // **`view X` IS `look at X`**, which is what the word means in
        // every other viewer and what `orient`, `center` and `zoom` already
        // map to on the line above.
        //
        // The word is ALSO the camera noun — `turn the view 90 degrees`,
        // `zoom the view to 19.8 angstroms`, `restore the view` — and this
        // table is consulted at VERB POSITION only, so the noun is
        // untouched. Asserted both ways rather than reasoned about, because
        // `around` is what reasoning about a claimed word cost.
        "view": "look at",
        "ray": "export", "png": "export", "super": "align", "cealign": "align",
        "reresolve": "re-resolve",
        // `note` is what a user reaches for first; it means annotate.
        "note": "annotate", "assert": "annotate",
        // `rotate` is what every other viewer calls `turn`.
        "rotate": "turn",
        // **`name that X` IS `call that X`.** One of Fable's eleven test
        // sentences, and the only one of the seven refusals that needed no
        // new idea at all: the construction was already there under another
        // word. `call that the active site` has always parsed; `name that
        // the active site` came back *"name" is not one of the 20 verbs*,
        // which is true and useless.
        "name": "call",
        // **`set the background to white` IS `colour the background in
        // white`.** GRAMMAR.md's open item of 2026-11-24 asked for a ruling
        // between `export on black` and "a `set` verb §4 does not have".
        // Neither: the ground is a colour and the language has a verb for
        // colours, so `set` joins the synonym table and §4's list does not
        // grow for it. See `Entity.background`, and the `to`→`in` line in
        // `prepositionSynonyms` that lets the preposition follow.
        "set": "colour",
        // **THE REST OF FABLE'S COLLISION-FREE LIST, 2026-11-27.**
        //
        // Each was checked against the whole vocabulary before it went in,
        // because the three that were NOT collision-free taught that lesson
        // the hard way: `around` broke the spin axis and the carve
        // decoration, `make` means five things, and `find` is the app's own
        // search field. These claim nothing.
        //
        // The judgement in each case is fable's reading of PyMOL's
        // `keywords.py`, ChimeraX's command index and Mol*'s MolViewSpec
        // node names; the mapping to a GAWP verb is its proposal and the
        // reason is recorded where it is not obvious.
        "grab": "load", "parse": "load",
        // **`give` IS NOT IN THIS TABLE**, and the attempt is worth
        // recording: `"give": "make"` does nothing, because `make` is not
        // a verb either — it is rewritten by `rewriteMakeIntoItsMeaning`,
        // which runs BEFORE this table is consulted. A synonym can only
        // point at a word the parser accepts. `give` is handled in the
        // rewrite itself, alongside `make`.
        // **`present` IS NOT HERE, and it was for one test run.** Fable
        // proposed it for `show`, and GAWP already claims the word: the
        // filter `present in` compares one structure's residues against
        // another's. Taking it for a verb made `present` an opening the
        // automaton cannot express, and the sync test said so — which is
        // the third word this session that a table line could not safely
        // have, after `around` and `make`.
        "tint": "colour", "recolor": "colour",
        "recolour": "colour", "choose": "select", "indicate": "select",
        // ChimeraX's `matchmaker` and PyMOL's `fit`/`pair_fit`/`alignto`.
        // `fit` in ChimeraX means fit-in-map, which GAWP cannot do at all,
        // so there is nothing for the word to collide WITH.
        "fit": "align", "match": "align", "matchmaker": "align",
        "alignto": "align", "pairfit": "align", "usalign": "align",
        "unsuperpose": "unalign", "matrix_reset": "unalign",
        // PyMOL's `rock` and ChimeraX's `roll`/`wobble` are all a spin
        // about an axis, which is what `spin` is.
        "rock": "spin", "roll": "spin", "wobble": "spin",
        // PyMOL's `move` and `translate`; ChimeraX's `move`.
        "move": "pan", "shift": "pan", "translate": "pan",
        // `focus` is Mol*'s own word for framing something.
        "focus": "look at", "cofr": "look at", "origin": "look at",
        // **`reset` IS `look at everything`, not `look at`.** PyMOL's and
        // ChimeraX's `reset` frames the whole structure, and mapping the
        // bare word to the bare verb produced `look at`, which this very
        // session's new reporter answers with "that statement selects
        // nothing". `look at everything` frames all 660 atoms of ubiquitin,
        // which is what the word means everywhere else. The object is
        // supplied here rather than left for the user to guess.
        "reset": "look at everything",
        // **`dss` AND `dssp` ARE NOT HERE**, and they were for one build.
        // Both compute secondary structure, so the mapping to `compute`
        // looks obvious — but `compute`'s object names a KIND (`the
        // secondary structure`), not a thing, so `dssp the protein` became
        // `compute the protein`: a statement that parses, resolves, and
        // means nothing. Exactly the dead end measured at 21.4% of
        // sentences. `dssp X` needs a rule that supplies the kind —
        // `compute the secondary structure of X` — which is E.3 work, not
        // a table line.
        // ChimeraX's `snapshot`, PyMOL's `mpng`. `draw` and `render` are
        // NOT here: PyMOL's `draw` means export and "draw the protein as
        // ribbons" means show, so the word needs the object to decide and
        // that is a rule, not a line.
        "snapshot": "export", "screenshot": "export", "mpng": "export",
        // STYLE.md's own word for applying a sheet is `use`; `apply` is
        // what a person says.
        "apply": "use",
        // **`restore the front view` — THE OTHER HALF OF A ROUND TRIP THAT
        // ALREADY WORKED.** `save the view as front` has recorded a named
        // camera since `ViewStatements` was written, and `use the front
        // view` brings it back: measured on 1ATP, turning 90° about y moves
        // 16.92% of the pixels and restoring returns the figure to 0.33% of
        // the original. The capability was complete and only the word a
        // person reaches for was missing — you could save a view and, in
        // the vocabulary most users have, never get it back.
        //
        // `recall` for the same reason. Neither word was claimed by
        // anything else in the language, which is what `near`'s log entry
        // says to check before adding a table line rather than a rule.
        "restore": "use",
        "recall": "use",
        // `tag` for `label`, which PyMOL and ChimeraX both spell `label`
        // and nobody spells `tag` — it is here because a user might.
        "tag": "label",
        // **THREE OF FABLE'S PROPOSALS ARE NOT IN THIS TABLE, and each was
        // tried and withdrawn within the minute by a test.** They are
        // listed here so nobody adds them again:
        //
        //   `around`  — names the axis in `spin the protein around x` and
        //               an operand in `with carve 2 Å around the ligand`.
        //   `present` — the filter `present in` compares one structure's
        //               residues against another's; taking the word for a
        //               verb made it an opening the automaton cannot form.
        //   `dss`, `dssp` — map to `compute`, whose object names a KIND, so
        //               `dssp the protein` became `compute the protein`:
        //               parses, resolves, means nothing.
        //
        // The pattern is the one fable stated: a word another part of the
        // language already claims, or one whose verb needs an argument the
        // word does not supply, needs a RULE and not a line.
    ]

    // MARK: Entities (GRAMMAR.md §5)

    static let entityPhrases: [(String, Entity)] = [
        ("the protein", .protein), ("the ligand", .ligand),
        // **THE COFACTOR IS A PHRASE HERE, not only a synonym.**
        //
        // The synonym table routes `cofactor` and `co-factor` to this
        // phrase, which made the word WORK while leaving it out of
        // everything generated from this list: the exported automaton's
        // entity vocabulary, and the on-device model's prompt. So the
        // parser understood a word the model had never been told about and
        // could not suggest — the exact failure fable put second on its
        // list, found here by diffing `Entity.allCases` against this table
        // and now guarded by a test that does the same.
        ("the cofactor", .cofactor), ("the co-factor", .cofactor),
        // **THE CRYSTAL COPIES** — `SYMMETRY_MAPS.md` §1.3. Added here and
        // not only to the parser, for the reason the comment above gives:
        // this list is what the exported automaton and the on-device
        // model's prompt are generated from, so a noun missing from it is a
        // noun the model can never suggest. `EntityVocabularyTests` diffs
        // `Entity.allCases` against this table and would have said so.
        //
        // `the symmetry mate` singular too: somebody asking about ONE
        // contact says it that way, and the answer is the same list.
        // Every spelling, not only the canonical one: the singulariser maps
        // `crystal contact` here, and a phrase it maps TO that this table
        // does not list parses as a literal name instead — which is what
        // `SynonymRoutingTests` said, by name, on the first run.
        ("the symmetry mates", .symmetryMates),
        ("the symmetry mate", .symmetryMates),
        ("symmetry mates", .symmetryMates),
        ("symmetry mate", .symmetryMates),
        ("the crystal contacts", .symmetryMates),
        ("the crystal contact", .symmetryMates),
        ("crystal contacts", .symmetryMates),
        ("crystal contact", .symmetryMates),
        // **FABLE'S NOUN TABLE, 2026-11-27.** Each of these was PARSING as
        // a literal name and selecting nothing, which is the dead end that
        // now reports itself — so they were found by reading the report and
        // confirmed by running them.
        //
        // `the solvent` is what a crystallographer calls the water.
        ("the solvent", .water), ("solvent", .water),
        // `ions` and `metal ions`: PyMOL's `metals`, said the way people
        // say it. Longest-first matching puts the two-word forms first.
        ("the metal ions", .metals), ("metal ions", .metals),
        ("the ions", .metals), ("ions", .metals), ("ion", .metals),
        // `strands` and `beta sheets` are the same secondary structure as
        // `sheets`; a β-strand IS a sheet's strand, and no viewer
        // distinguishes them in a style command.
        ("the beta sheets", .sheets), ("beta sheets", .sheets),
        ("beta sheet", .sheets), ("the strands", .sheets),
        ("strands", .sheets), ("strand", .sheets),
        ("β sheets", .sheets), ("β strands", .sheets),
        // **THE SMALL MOLECULES**, 2026-11-29. Longest-first matching puts
        // these before `the small` would ever be tried as a name.
        ("the small molecules", .smallMolecules),
        ("small molecules", .smallMolecules),
        ("the small molecule", .smallMolecules),
        ("small molecule", .smallMolecules),
        // Every HETATM record, which nothing could say before.
        ("heteroatoms", .heteroatoms), ("heteroatom", .heteroatoms),
        ("hetero atoms", .heteroatoms), ("het atoms", .heteroatoms),
        ("hetatms", .heteroatoms), ("hetatm", .heteroatoms),
        // **DISULPHIDES AND THE CHAIN ENDS**, 2026-11-27. Each parsed as a
        // literal name before today and selected nothing.
        ("the donors", .donors), ("donors", .donors),
        ("the hydrogen bond donors", .donors),
        ("hydrogen bond donors", .donors),
        ("the hydrogen-bond donors", .donors),
        ("hydrogen-bond donors", .donors),
        ("the h-bond donors", .donors), ("h-bond donors", .donors),
        ("the acceptors", .acceptors), ("acceptors", .acceptors),
        ("the hydrogen bond acceptors", .acceptors),
        ("hydrogen bond acceptors", .acceptors),
        ("the hydrogen-bond acceptors", .acceptors),
        ("hydrogen-bond acceptors", .acceptors),
        ("the h-bond acceptors", .acceptors), ("h-bond acceptors", .acceptors),
        ("the carboxylates", .carboxylates), ("carboxylates", .carboxylates),
        ("the carboxylate groups", .carboxylates),
        ("carboxylate groups", .carboxylates),
        ("the carboxyl groups", .carboxylates),
        ("carboxyl groups", .carboxylates),
        // And each in the singular: `PluralCoverageTests`. A noun that
        // answers to one number only is a sentence somebody types and
        // is told names nothing.
        ("the donor", .donors), ("donor", .donors),
        ("the hydrogen bond donor", .donors),
        ("hydrogen bond donor", .donors),
        ("the hydrogen-bond donor", .donors),
        ("hydrogen-bond donor", .donors),
        ("the h-bond donor", .donors), ("h-bond donor", .donors),
        ("the acceptor", .acceptors), ("acceptor", .acceptors),
        ("the hydrogen bond acceptor", .acceptors),
        ("hydrogen bond acceptor", .acceptors),
        ("the hydrogen-bond acceptor", .acceptors),
        ("hydrogen-bond acceptor", .acceptors),
        ("the h-bond acceptor", .acceptors), ("h-bond acceptor", .acceptors),
        ("the carboxylate", .carboxylates), ("carboxylate", .carboxylates),
        ("the carboxylate group", .carboxylates),
        ("carboxylate group", .carboxylates),
        ("the carboxyl group", .carboxylates),
        ("carboxyl group", .carboxylates),
        ("the disulfides", .disulfides), ("disulfides", .disulfides),
        ("the disulphides", .disulfides), ("disulphides", .disulfides),
        ("the disulfide bridges", .disulfides),
        ("the disulphide bridges", .disulfides),
        ("disulfide bridges", .disulfides), ("disulfide bonds", .disulfides),
        ("the ss bonds", .disulfides), ("ss bonds", .disulfides),
        ("the n terminus", .nTerminus), ("n terminus", .nTerminus),
        ("the n-terminus", .nTerminus), ("n-terminus", .nTerminus),
        ("the amino terminus", .nTerminus),
        // **`c terminus` WITHOUT ITS ARTICLE IS NOT A PHRASE HERE**, and
        // the automaton sync test found out why within the run: `c` is the
        // abbreviation for `colour`, so a bare `c terminus` opens a
        // statement as *colour a thing called "terminus"*. The articled and
        // hyphenated spellings carry no such collision, and `n terminus` is
        // unaffected because `n` is not a verb.
        ("the c terminus", .cTerminus),
        ("the c-terminus", .cTerminus), ("c-terminus", .cTerminus),
        ("the carboxy terminus", .cTerminus),
        // `the electron density` is the map. The word `density` used to be
        // a PyMOL HUE in this grammar, so `show the electron density`
        // parsed as `show the electron in dark indigo`; the hue is gone.
        ("the electron density", .map), ("electron density", .map),
        // **`the density map` IS THE DENSITY MAP**, and it answered
        // *Expected end of statement, found "map"* — "the density" matched,
        // then the noun the user had actually written was left over. Listed
        // before the shorter spellings because this table is matched
        // longest-first, which the `nucleic acid` note below states as the
        // rule.
        ("the density map", .map), ("density map", .map),
        ("density maps", .map), ("the density maps", .map),
        ("the electron density map", .map), ("electron density map", .map),
        ("electron density maps", .map), ("the electron density maps", .map),
        ("the density", .map), ("density", .map),
        // Longest-first matching matters here: "the nucleic acid" must be
        // tried before "the nucleic", and "the DNA" is a synonym rather than
        // a separate entity because a figure's caption says DNA while the
        // grammar keeps one canonical form.
        ("the nucleic acid", .nucleicAcid), ("the nucleic acids", .nucleicAcid),
        ("the dna", .nucleicAcid), ("the rna", .nucleicAcid),
        // **`sidechain atoms` IS `the sidechains`, 2026-11-28.** A noun
        // with "atoms" after it: PyMOL's `sidechain` selector spelled the
        // way a person types it. Answered "nothing in this structure is
        // called 'sidechain atoms'".
        ("sidechain atoms", .sidechains), ("side chain atoms", .sidechains),
        ("the sidechain atoms", .sidechains),
        ("backbone atoms", .backbone), ("the backbone atoms", .backbone),
        ("mainchain atoms", .backbone), ("main chain atoms", .backbone),
        ("the interface", .interface), ("the pocket", .pocket),
        // Closed hollows, 2027-01-01. Not "pockets": a pocket opens to
        // the outside and `the pocket` is the one round what is bound.
        ("the cavities", .cavities), ("the internal cavities", .cavities),
        ("the voids", .cavities),
        // **THE WORDS A BIOLOGIST USES FOR THE POCKET, 2026-11-27.** Four
        // of fable's 323 and the first thing anybody asks a viewer for:
        // `show the active site` parsed as a THING CALLED "the active
        // site" and answered "nothing in this structure is called 'the
        // active site'". They are the same noun, so they canonicalise to
        // the same word and the script says which one GAWP understood.
        ("the active site", .pocket), ("the active-site", .pocket),
        ("active site", .pocket), ("the binding site", .pocket),
        ("binding site", .pocket), ("the binding pocket", .pocket),
        ("binding pocket", .pocket), ("the ligand binding site", .pocket),
        ("the binding site residues", .pocket),
        ("the active site residues", .pocket),
        ("ball and stick", .atoms),  // guarded: only after `as`
        ("sidechains", .sidechains), ("side chains", .sidechains),
        ("backbone", .backbone), ("hydrogens", .hydrogens),
        ("residues", .residues), ("residue", .residues),
        ("atoms", .atoms), ("atom", .atoms),
        ("chains", .chains), ("chain", .chains),
        // **THE ARTICLED FORMS ARE PUBLISHED, 2026-12-18.** `SynonymRouting`
        // asserts that every entity's CANONICAL spelling appears in the
        // published list, because that list is what the model is shown — and
        // the day `water` became `the water`, the canonical form was a
        // spelling the automaton could not suggest. The bare form is what
        // MATCHES here (the article is stripped before this table is read);
        // these entries exist so the published vocabulary names what GAWP
        // writes.
        ("water", .water), ("waters", .water), ("the water", .water),
        ("the backbone", .backbone),
        // **THE FOUR NOUNS OF 2026-12-18.** Listed in the BARE form, not as
        // `the bases`: `skipArticles()` has already run by the time this
        // table is matched, and the article is re-stripped only for names
        // with a space or a hyphen in them — deliberately, so that `call
        // that the pocket` stays a user-defined name. A single-word entity
        // listed with its article is unreachable, which is the shape of the
        // `the active-site` defect of 2026-11-27.
        ("the bases", .bases), ("the sugars", .sugars),
        ("the glycans", .glycans), ("the lipids", .lipids),
        ("bases", .bases), ("base", .bases),
        ("nucleobases", .bases), ("nucleobase", .bases),
        ("sugars", .sugars), ("sugar", .sugars),
        ("riboses", .sugars), ("ribose", .sugars),
        ("glycans", .glycans), ("glycan", .glycans),
        ("carbohydrates", .glycans), ("carbohydrate", .glycans),
        ("lipids", .lipids), ("lipid", .lipids),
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
        // resolution`.
        //
        // **THE DIFFERENCE MAP IS ITS OWN ENTITY, 2026-12-12.** It used to
        // be listed here as `.map`, which DROPPED the word: `show the
        // difference map` canonicalised to `show the map` and the user got
        // the 2mFo-DFc map without being told. See `Entity.differenceMap`
        // for why the §2.2 decision cited in the old comment does not say
        // what it was read as saying — that section's own example is
        // `show the difference map at 3 sigma`.
        //
        // Listed WITHOUT the article as well: `parseNounPhrase` strips
        // articles before matching, so "the map" alone would never match —
        // which is why every other entity here is also listed bare.
        //
        // **THE COEFFICIENT NAMES ARE THE POINT.** A crystallographer types
        // `2fo-fc` and `mfo-dfc`, not "the map"; all of these parsed as a
        // THING CALLED that and answered "nothing in this structure is
        // called 'the 2mfo-dfc map'". Longest-first matching means the
        // two-letter-prefixed forms must precede the bare ones.
        ("the 2mfo-dfc map", .map), ("2mfo-dfc map", .map),
        ("the 2fo-fc map", .map), ("2fo-fc map", .map),
        ("2mfo-dfc", .map), ("2fo-fc", .map),
        ("the electron density map", .map), ("electron density map", .map),
        ("the mfo-dfc map", .differenceMap),
        ("mfo-dfc map", .differenceMap),
        ("the fo-fc map", .differenceMap), ("fo-fc map", .differenceMap),
        ("mfo-dfc", .differenceMap), ("fo-fc", .differenceMap),
        ("the difference density", .differenceMap),
        ("difference density", .differenceMap),
        // Omit and polder maps ARE mFo-DFc maps, computed with the ligand
        // left out of the model. Same entity, because the difference
        // between them is how the coefficients were made and not what the
        // user is looking at; GAWP cannot make either and says so rather
        // than pretending a fetched difference map is an omit map.
        ("the omit map", .differenceMap), ("omit map", .differenceMap),
        ("the polder map", .differenceMap), ("polder map", .differenceMap),
        ("the difference map", .differenceMap),
        ("difference map", .differenceMap),
        ("the map", .map), ("map", .map), ("maps", .map),
        // Bare as well as articled, for the reason stated above.
        ("the ramachandran", .ramachandran), ("ramachandran", .ramachandran),
        ("the unit cell", .unitCell), ("unit cell", .unitCell),
        // **THE BARE FORM IS THE ONE THAT IS LOOKED UP.** The article is
        // stripped before the table is consulted, so `("the cell", …)`
        // without `("cell", …)` is an entry no sentence can reach —
        // `select the cell` parsed to a NAME and selected nothing. Every
        // other noun here is paired the same way; this one was not, and
        // `VocabularyMatrixTests` is what said so.
        ("the cell", .unitCell), ("cell", .unitCell),
        ("the ramachandran plot", .ramachandran),
        ("ramachandran plot", .ramachandran),
        // Bare as well as articled, for the reason stated above.
        ("the view", .view), ("view", .view),
        ("the background", .background), ("background", .background),
        // **PyMOL's OWN SPELLINGS, 2026-11-27.** `set bgColor white` and
        // `bg_color white` are what a decade of PyMOL users type, and
        // `set the background to white` already canonicalises to `colour
        // the background in white` — so the word was the only thing
        // missing. Measured: three of fable's 323 are a background
        // sentence, and `set bgColor white` became `colour bgColor in
        // white`, hunting for a residue called bgColor.
        ("bgcolor", .background), ("bg_color", .background),
        ("bg", .background), ("the bgcolor", .background),
        // **`the session`, 2026-11-27.** `save the session as yesterday`.
        // Articled only: a bare `session` is not a word anybody types as a
        // noun phrase on its own, and `the view` is articled-and-bare only
        // because `turn view 90 degrees` is how the camera gets typed in a
        // hurry. See `Entity.session`.
        ("the session", .session),

        // **BOTH NUMBERS OF EVERY NOUN, Marc's ruling of 2026-12-18:**
        // *"make sure plurals work for this and all other grammar objects,
        // eg hetatom, carbons, ligands, chains, waters etc"*.
        //
        // The table had been grown a spelling at a time, and whoever added
        // one rarely added its other number. Measured before anything was
        // written: of 133 counterparts implied by the spellings already
        // here, 101 did not resolve — including `ligands`, which is a word
        // people type constantly while `the ligand` worked.
        //
        // **THESE ARE CURATED, NOT GENERATED.** Toggling a trailing `s`
        // mechanically would have produced `densitys`, `2fo-fcs`, `boths`,
        // `helixs` and `c-terminu`, so each entry below was read. What
        // keeps the list honest is `pluralExempt` beside it and the test
        // that pairs the two: every spelling must either have a resolving
        // counterpart or be named as having none, so the next noun added
        // one-sided fails rather than joining the backlog.
        //
        // `GrammarVocabulary.entity(named:)` already tries a phrase with and
        // without `the`, so only the bare form is needed here.
        ("ligands", .ligand), ("ligs", .ligand),
        ("proteins", .protein), ("polymers", .protein), ("prots", .protein),
        ("disulfide", .disulfides), ("disulphide", .disulfides),
        ("disulfide bond", .disulfides), ("disulfide bridge", .disulfides),
        ("disulphide bridge", .disulfides), ("ss bond", .disulfides),
        // Marc named `hetatom` specifically. `hetatm` is the PDB record and
        // was already here; the spelling with the vowel was not, nor were
        // the short forms PyMOL takes.
        ("hetatom", .heteroatoms), ("hetatoms", .heteroatoms),
        ("het atom", .heteroatoms), ("hetero atom", .heteroatoms),
        ("het", .heteroatoms), ("hets", .heteroatoms),
        ("hetero", .heteroatoms),
        ("binding pockets", .pocket), ("binding sites", .pocket),
        ("active sites", .pocket),
        ("difference maps", .differenceMap), ("omit maps", .differenceMap),
        ("polder maps", .differenceMap),
        ("sidechain", .sidechains), ("side chain", .sidechains),
        ("sidechain atom", .sidechains), ("side chain atom", .sidechains),
        ("backbones", .backbone), ("backbone atom", .backbone),
        ("main chain atom", .backbone), ("mainchain atom", .backbone),
        ("\u{03B2} sheet", .sheets), ("\u{03B2} strand", .sheets),
        ("unit cells", .unitCell), ("cells", .unitCell),
        ("views", .view), ("interfaces", .interface),
        ("cavities", .cavities), ("cavity", .cavities),
        ("internal cavities", .cavities), ("voids", .cavities),
        ("internal cavity", .cavities), ("void", .cavities),
        ("sessions", .session), ("seed", .seeds),
        // **THE IRREGULAR ONE.** A chain has two ends and a complex has
        // many, so `termini` is said at least as often as `terminus` — and
        // it is the plural no `s` rule reaches, which is why a generated
        // table would have missed it and produced `terminu` instead.
        ("n termini", .nTerminus), ("amino termini", .nTerminus),
        ("c termini", .cTerminus), ("carboxy termini", .cTerminus),
        // The second pass, found by running the guard rather than by
        // reading the table again: a sweep finds what a reading misses.
        ("metal ion", .metals), ("pockets", .pocket),
        ("active-sites", .pocket), ("ligand binding sites", .pocket),
        ("binding site residue", .pocket), ("active site residue", .pocket),
        ("electron density maps", .map),
        ("ramachandran plots", .ramachandran),
    ]

    /// **SPELLINGS WHOSE OTHER NUMBER IS NOT A WORD**, with the reason.
    ///
    /// `PluralCoverageTests` requires every entry in `entityPhrases` to
    /// have a counterpart that resolves to the same entity, OR to be named
    /// here. That is the whole mechanism: the exemption is the curation,
    /// written down where it can be argued with, rather than a gap nobody
    /// recorded.
    static let pluralExempt: Set<String> = [
        // Quantifiers. There is no `boths`.
        "all", "everything", "both",
        // `-y` to `-ies`: both numbers are listed by hand, and the
        // toggles would be `cavitie` and `cavitys`.
        "cavity", "cavities", "internal cavity", "internal cavities",
        // Mass nouns: density is not counted.
        "density", "electron density", "difference density",
        // Map names carrying coefficients. `2fo-fcs` is not a spelling.
        "2fo-fc", "2fo-fc map", "2mfo-dfc", "2mfo-dfc map",
        "fo-fc", "fo-fc map", "mfo-dfc", "mfo-dfc map",
        // Latin plural, handled explicitly above as `termini`; the `s`
        // forms would be `terminu`, which is nothing.
        "c-terminus", "n-terminus", "c terminus", "n terminus",
        "amino terminus", "carboxy terminus",
        "n termini", "amino termini", "c termini", "carboxy termini",
        // Latin plural again: `helices` is already here beside `helix`,
        // and the toggles would be `helixs` and `helice`.
        "helix", "helices",
        // Already plural; `classe` is nothing.
        "classes",
        // The figure's background, of which there is one.
        "background", "bg", "bgcolor", "bg_color",
        // A Ramachandran plot, one per figure.
        "ramachandran",
        // Abbreviations nobody pluralises.
        "nucleic", "dna", "rna", "hydro", "wat", "hoh", "h2o",
        "resi", "resn", "sc", "bb",
        // A crystallographer's mass noun for the water.
        "solvent",
        // PyMOL's representation name, not a count of things.
        "ball and stick",
        // The bare prefix, taken as a spelling of the heteroatoms because
        // people type it. `heteros` is not a word anybody writes.
        "hetero",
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
        // **`the co-factor` IS ITS OWN TERM, resolved against PDBe's
        // list.** It meant `the ligand` for one day. Marc ruled on
        // 2026-11-26 that the resolver was worth building, and the reason
        // is that the synonym was right in a one-ligand figure and wrong in
        // exactly the structures anyone says the word about: on a kinase
        // with ATP bound it selected the ATP, and PDBe does not call ATP a
        // cofactor. No viewer defines the word at all — PyMOL, ChimeraX and
        // Mol* were all checked — so there was no convention to inherit.
        //
        // The table and its provenance are in `Cofactors.swift`; the
        // resolve-one-or-propose rule is in `SelectionEngine`.
        "cofactor": "the cofactor", "co-factor": "the cofactor",
        "cofactors": "the cofactor", "co-factors": "the cofactor",
        // The canonical spelling is the PLURAL here, because a crystal has
        // several and §1.3 writes it that way.
        "symmetry mate": "the symmetry mates",
        "symmetry mates": "the symmetry mates",
        "crystal contact": "the symmetry mates",
        "crystal contacts": "the symmetry mates",
    ]

    // MARK: Filters (GRAMMAR.md §5.1) — all keyword-led

    /// Flag filters take no operand.
    static let flagFilters: Set<String> = [
        "buried", "exposed", "charged", "polar", "hydrophobic", "aromatic",
        // Marc, 2026-11-26: `select all acidic residues`. The sets existed
        // in `ResidueChemistry` as `negative` and `positive` and had no
        // word; these are the words.
        "acidic", "basic",
        // The rest of the classes, 2026-11-26, after Marc said the six
        // sentences he gave were examples and not a list.
        //
        // **`surface` IS NOT HERE, AND THAT IS DELIBERATE.** It is a
        // spelling of `exposed`, but the word is also the last token of
        // `compute the solvent accessible surface` — a measure kind — and
        // putting it in this table broke that statement the moment it went
        // in. It is recognised as an adjective only in front of a noun,
        // where `the solvent accessible surface` never puts it.
        "positive", "negative", "aliphatic", "small", "tiny", "neutral",
        "nonpolar", "non-polar", "apolar",
        // Hyphenated, so the lexer hands them over as ONE token and the
        // single-word path takes them. They are in `multiWordFlags` too,
        // for a user who writes the space.
        "sulfur-containing", "sulphur-containing",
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
        // **`at a crystal contact` IS THE SPELLING `SYMMETRY_MAPS.md`
        // §1.5 ITSELF USES** — "is my ligand on a special position or at a
        // crystal contact?" — and it did not parse: `residues at a crystal
        // contact` died on *Expected end of statement, found "crystal"*
        // while `residues a crystal contact`, which nobody says out loud,
        // worked. Added as an INPUT spelling beside the canonical one, the
        // way `sulphur-containing` sits beside `sulfur-containing`: both
        // reach the same `case` in the engine and neither rewrites the
        // user's words, because changing a canonical spelling is a spec
        // change with retraining behind it (`V1_4.md` §3b) and adding a
        // second way to say the same thing is not.
        "a crystal contact", "at a crystal contact",
        "a biological interface", "at a biological interface",
        // **THE BARE WORD, DEFAULTED** — Marc, 2026-12-18. Unlike the two
        // input spellings above, this one is REWRITTEN to the biological
        // form rather than kept, because it is a default rather than a
        // second way of saying the same thing. `the interface` on its own
        // is still the derived ENTITY (`show the interface as surface`),
        // which has meant the biological one all along; this is the filter.
        "at the interface",
        // 2026-11-26: the two-word charge classes, and the sulfur one a
        // crystallographer asks for by name when they are phasing.
        "positively charged", "negatively charged",
        "sulfur-containing", "sulphur-containing",
    ].sorted { $0.count > $1.count }

    /// Multi-word filter heads, matched longest-first.
    static let filterHeads: [String] = [
        // **`in contact with` IS `touching`**, and it is listed FIRST so
        // longest-first matching takes it before the bare `in` below —
        // otherwise `residues in contact with ATP` scopes to a structure
        // called "contact". Marc asked for the phrase by name on
        // 2026-11-26; fable checked what the other tools mean by it and
        // GAWP's `touching` is the same idea: ChimeraX's `contacts` allows
        // an overlap of −0.4 Å and GAWP's shell is +0.5 Å, both over all
        // atoms, while PyMOL has no contact definition at all.
        "in contact with", "contacting",
        "that moved more than", "that moved", "mutated from", "present in",
        "missing from", "the equivalent", "more than", "within", "touching",
        "named", "with", "of", "in", "from", "at frame", "at model",
        "at seed", "at class", "at", "when", "by",
    ]

    /// The words that mean "nearer" and "further" after a step verb.
    ///
    /// **ONE SET, READ BY THREE THINGS.** `Parser.rewriteCameraLeniency`
    /// turns them into a factor, `Continuations.vocabulary` puts them in the
    /// decoder's candidate universe, and `CommandLayer.relativeZoom`
    /// resolves them against a live camera. They were a local `Set` inside
    /// the parser for an hour, and the consequence was immediate and exactly
    /// the PLIP-kinds defect: `zoom in` parsed, and `gawp-cli allowed zoom`
    /// offered none of `out`, `closer` or `further`, because a word the
    /// candidate list has never heard of cannot be proposed. Found by
    /// asking what the published surface offers, not by a test.
    static let zoomCloser: Set<String> = ["in", "closer", "nearer"]
    static let zoomFurther: Set<String> = ["out", "further", "farther",
                                           "back", "away"]
    /// The verbs that take a bare step. `zoom` takes the direction words
    /// outright; `move` and `get` take only the comparatives, because `move
    /// in` is a pan nobody has given a step to.
    static let stepVerbs: Set<String> = ["zoom", "move", "get"]

    /// **HOW FAR `zoom in` GOES: a fifth closer.** Marc chose it on
    /// 2026-11-27.
    ///
    /// **OUT IS THE EXACT INVERSE OF IN, NOT 20% THE OTHER WAY.** Taken
    /// literally, out would be ×1.2, and in-then-out would leave you at
    /// 0.96 of where you started: a figure that drifts every time somebody
    /// changes their mind. ×1.25 is the inverse of ×0.8, so in and out
    /// cancel exactly. The difference between 1.2 and 1.25 is invisible; a
    /// camera that does not return is not.
    ///
    /// **IT LIVES HERE, NOT IN `CommandLayer`, SINCE 2026-12-19.** It was a
    /// `GAWPStyle` constant while only the command bar resolved `zoom in`.
    /// The parser now writes `zoom the view by 0.8` for a FILE, and
    /// `GAWPGrammar` cannot import `GAWPStyle` — so the choice was one
    /// constant here or the same number written in two modules, which is
    /// the defect `gawp-two-script-sources` is about. `CommandLayer.zoomStep`
    /// forwards to this.
    static let zoomStep = ZoomSteps.zoomStep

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
    /// **THIS SET AND `prepositionSynonyms` MUST AGREE, AND ON 2026-12-20
    /// THEY DID NOT.** This one decides which words are RECOGNISED as a
    /// target head; that one decides what each is rewritten to. A word in the
    /// second but not the first is never reached, because the parser never
    /// offers it for translation — the statement parses, the modifier is
    /// simply not there, and the run is silent.
    ///
    /// `on` was missing from both. Adding it to `prepositionSynonyms` alone
    /// changed nothing at all, which is how the second table was found. Only
    /// `.align` and `.compare` are in `takesTarget`, so a word added here
    /// reaches those two verbs and nothing else.
    static let targetSynonyms: Set<String> = [
        "with", "against", "onto", "on", "versus", "vs", "v",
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
        //
        // **`on` WAS MISSING, AND ITS ABSENCE WAS SILENT — 2026-12-20.**
        // `onto` was here and `on` was not, so `superpose 1crn onto 1ubq`
        // computed an alignment and `superpose 1crn on 1ubq` did NOTHING: the
        // statement parsed, the verb resolved to `align`, and the run printed
        // no alignment line and no refusal. Measured by pixel diff — a figure
        // with that line and one without differ by **0 pixels of 1,104,250**,
        // where two renders of one binary differ by 1.
        //
        // That is the worst of the three outcomes. A refusal tells the user
        // to rephrase; silence tells them it worked. And `superpose this on
        // that` is how the operation is said out loud — Marc wrote exactly
        // that phrasing when he asked for a second structure to be
        // superposed by default, which is how this was found.
        .compare: ["with": "to", "against": "to", "onto": "to", "on": "to",
                   "versus": "to", "vs": "to", "v": "to"],
        .align:   ["with": "to", "against": "to", "onto": "to", "on": "to",
                   "versus": "to", "vs": "to", "v": "to"],
        // §4: `label NOUN with PROPERTY`. `by` is what `colour` uses for the
        // same idea, so a user who has just typed `colour the protein by
        // chain` reaches for it here too.
        .label:   ["by": "with"],
        // **`colour X to Y` IS `colour X in Y`**, which is what makes Fable's
        // `set the background to white` work: `set` expands to `colour` in
        // `verbSynonyms`, leaving `to white` where §4 wants `in white`.
        //
        // The widening is real and is the point: `colour the protein to red`
        // now parses too, and renders as `colour the protein in red`. One
        // form out, as everywhere else in this table.
        .colour:  ["to": "in"],
    ]

    /// The verbs whose canonical target preposition is `to`.
    ///
    /// `align NOUN to NOUN` and `compare STRUCT to STRUCT`, per §4's table.
    static let takesTarget: Set<Verb> = [.align, .compare]

    /// **THE ATOMS A SUPERPOSITION IS COMPUTED OVER — §9's `by their ATOMS`.**
    ///
    /// Maps every spelling to one of `AtomSelector`'s three raw values.
    /// `GAWPData` owns the selector and cannot be imported here, so the
    /// strings are the contract between the two; `AtomSelectorSpellingTests`
    /// holds that every value here is a case of that enum.
    ///
    /// **WHY THIS TABLE EXISTS AT ALL, 2026-12-22.** The clause parsed, the
    /// canonical form recorded it, and NOTHING READ IT. `align 1crn to 1ubq`,
    /// `… by their CA atoms`, `… by their backbone atoms` and `… by their side
    /// chain atoms` all reported *RMSD 12.58 Å over 46 atoms* — the identical
    /// number, because `StructureSet.align` and `ExecuteScript` both took the
    /// `by selector: AtomSelector = .caAtoms` default and the modifier was
    /// never looked at. `Aligner` has honoured a selector since task 1.11 and
    /// `AlignmentTests` has exercised `.backboneAtoms` directly the whole
    /// time: built, tested, and wired to nothing the user can type.
    ///
    /// Worse than a refusal, because §9's echo NAMES the atom count. A figure
    /// captioned "RMSD over backbone atoms" carrying a CA number is the R2
    /// substitution the spec exists to forbid — and the sentence it happens
    /// for is `align the mutant to wild type by their CA atoms`, which is
    /// GRAMMAR.md §9's own example and the one `gawp-cli grammar` publishes
    /// as the verb's working form.
    ///
    /// Found by sweeping every verb against every preposition after Marc's
    /// `superpose … on …` note: `.byAtoms` and `.overFrames` were the two
    /// modifier kinds in the whole grammar that no executor mentions once.
    static let atomSetSynonyms: [String: String] = [
        "ca atoms": "CA atoms", "ca": "CA atoms",
        "c alpha atoms": "CA atoms", "calpha atoms": "CA atoms",
        "cα atoms": "CA atoms", "cα": "CA atoms",
        "alpha carbons": "CA atoms", "α carbons": "CA atoms",
        "c-alpha atoms": "CA atoms", "alpha carbon atoms": "CA atoms",
        "backbone atoms": "backbone atoms", "backbone": "backbone atoms",
        "main chain atoms": "backbone atoms",
        "mainchain atoms": "backbone atoms",
        "main chain": "backbone atoms", "mainchain": "backbone atoms",
        "all atoms": "all atoms", "every atom": "all atoms",
        // `heavy atoms` is deliberately NOT here. It means "all atoms except
        // hydrogens", which is a FOURTH subset `AtomSelector` does not have;
        // mapping it to `all atoms` would answer a question with a different
        // question's answer, and mapping it to CA would be worse. The
        // refusal names the three that work, which is the §6 shape.
    ]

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
        // **FABLE'S STYLE TABLE, 2026-11-27.** Spellings from PyMOL's
        // `keywords.py` and ChimeraX's style documentation that GAWP
        // refused outright — `show the protein as spacefill` came back
        // *Expected a style, found "spacefill"*, which is a true sentence
        // about a word every structural biologist has typed for thirty
        // years.
        "spacefill": "spheres", "space filling": "spheres",
        "space-fill": "spheres", "balls": "spheres",
        "licorice": "sticks", "liquorice": "sticks",
        "stick figure": "sticks",
        // **`bonds` IS NOT A STYLE, and it was for one measurement.** PyMOL
        // draws bonds as sticks, so the mapping looked free. The coverage
        // harness showed what it cost: `show hydrogen bonds` became `show
        // hydrogens as sticks` — a sentence about hydrogen bonding turned
        // into one about hydrogen ATOMS — and `show disulfide bonds` became
        // `show disulfide as sticks`, destroying the noun this same session
        // added. Both parse, both resolve, both are wrong, which is the
        // worst of the four outcomes. `hydrogen bonds` is a measure kind
        // and `disulfide bonds` is a noun; the word belongs to them.
        "ball & stick": "ball and stick", "ballandstick": "ball and stick",
        "b&s": "ball and stick",
        "tubes": "tube", "worms": "worm", "traces": "trace",
        "backbone trace": "trace", "c alpha trace": "trace",
        "secondary structure": "cartoon", "ss": "cartoon",
        "molecular surface": "surface", "sas": "surface",
        "solvent accessible surface": "surface", "surfaces": "surface",
        "meshes": "mesh", "wireframe": "mesh", "chickenwire": "mesh",
        "wires": "lines",
    ]

    // MARK: Colour (STYLE.md §1 — 12 hues x 5 steps)

    static let hues: [String] = [
        "red", "orange", "yellow", "lime", "green", "teal",
        "cyan", "blue", "indigo", "violet", "magenta", "pink",
    ]
    static let steps: [String] = ["pale", "light", "deep", "dark"]

    /// **A HUE UNDER ITS EVERYDAY NAME, INPUT ONLY.** `purple` is what most
    /// people call the hue STYLE.md §1 names `violet`. It is a synonym for
    /// the HUE rather than an entry in `legacyColours` so that it composes
    /// with a step — `dark purple` is `dark violet` — which a table entry
    /// for one fixed colour cannot do.
    static let hueSynonyms: [String: String] = ["purple": "violet"]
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

    /// **The three coordinate axes, which are NOT six more directions.**
    ///
    /// `look at ATP from the front` turns the camera relative to what it is
    /// already showing — the 2026-11-20 decision is explicit that "the top"
    /// means the top of what the user is looking at, not +Y in the
    /// depositors' frame. `look along the x axis` is the opposite: an
    /// ABSOLUTE orientation in the coordinates' own frame, which is what a
    /// reader who wants the view down a helix or a crystallographic
    /// direction is asking for.
    ///
    /// Kept to the three axes. A symmetry axis (`look along the two-fold`)
    /// still needs an axis the statement does not name, and that is the
    /// decision the 2026-11-20 entry deliberately left open; it is left open
    /// here too rather than guessed.
    static let axes: [String] = ["x", "y", "z"]

    /// The axes a ROTATION may name, negatives included. Marc's ruling of
    /// 2026-12-18, `negative-named`.
    ///
    /// `look along` keeps `axes` above: looking down −y and looking down y
    /// show the same two faces in the same orientation, so a negated name
    /// buys nothing there. A TURN is different — the sign is the direction
    /// of the turn, and without it half of every drag wrote `337.1 degrees`
    /// where it meant `22.9` the other way.
    static let turnAxes: [String] = ["x", "y", "z", "-x", "-y", "-z"]

    /// Legacy PyMOL/ChimeraX names, canonicalised (STYLE.md §1).
    static let legacyColours: [String: String] = [
        "deepsalmon": "deep pink", "salmon": "light pink", "smudge": "pale lime",
        "palecyan": "pale cyan", "paleyellow": "pale yellow",
        "lightblue": "light blue", "lightpink": "light pink",
        "slate": "light indigo", "firebrick": "dark red",
        "brightorange": "orange", "wheat": "pale orange",
        "tv_blue": "blue", "tv_red": "red", "tv_green": "green",
        "tv_yellow": "yellow", "tv_orange": "orange",
        "marine": "deep blue", "olive": "dark lime",
        // **THE REST OF PYMOL'S NAMED COLOURS, AND THE EVERYDAY ONES,
        // 2026-12-01.** STYLE.md §1 promises that legacy names are accepted
        // on input, and this table held twenty-six of them: `purple`,
        // `brown`, `forest`, `skyblue`, `gold` and `navy` were all refused,
        // and `colour the protein in purple` was worse than refused — `in
        // purple` read as a scope and answered *nothing in this structure
        // is called 'purple'*.
        //
        // **EACH VALUE IS THE NEAREST PALETTE ENTRY, COMPUTED.** The name's
        // sRGB (PyMOL's table, or CSS's for the everyday words) against all
        // sixty stepped hues, by distance in OKLab — the space the palette
        // is defined in. Chosen by eye, a table like this is somebody's
        // taste; chosen by distance it is a measurement anyone can redo.
        //
        // Three kinds of name are NOT here. A joined step-and-hue
        // (`darkred`, `lightgreen`) is read by `matchColour` as the two
        // words it is. `purple` is a hue synonym, below, so that `dark
        // purple` composes. And PyMOL's `carbon`, `nitrogen`, `oxygen`,
        // `hydrogen`, `sulfur` and `density` stay out for the reason the
        // paragraph below this one records: each is already a noun.
        "brown": "deep orange", "forest": "deep green", "hotpink": "pink",
        "ruby": "dark red", "chocolate": "dark red", "raspberry": "deep pink",
        "skyblue": "deep blue", "aquamarine": "pale teal",
        "greencyan": "light teal", "limegreen": "light green",
        "limon": "light lime", "chartreuse": "light green",
        "splitpea": "lime", "sand": "yellow", "dirtyviolet": "red",
        "violetpurple": "deep magenta", "purpleblue": "deep violet",
        "warmpink": "deep pink", "darksalmon": "red",
        "yelloworange": "light yellow", "bluewhite": "pale violet",
        "gold": "light yellow", "navy": "dark blue", "tan": "light orange",
        "turquoise": "light teal", "maroon": "dark red",
        "beige": "pale yellow", "crimson": "deep red", "coral": "red",
        "lavender": "pale indigo", "khaki": "pale yellow",
        "plum": "light magenta", "fuchsia": "magenta", "aqua": "light teal",
        "scarlet": "red", "amber": "light yellow", "lilac": "light magenta",
        "mauve": "light violet", "burgundy": "dark red",
        "mint": "light green", "peach": "pale yellow", "rose": "pink",
        "cornflowerblue": "blue", "dodgerblue": "blue",
        "steelblue": "deep cyan", "royalblue": "deep blue",
        "seagreen": "deep green", "orangered": "red", "goldenrod": "yellow",
        "indianred": "deep red", "tomato": "red", "orchid": "magenta",
        "sienna": "deep orange",
        // **`density` IS NOT A COLOUR HERE, 2026-11-27.** PyMOL ships a hue
        // called `density` — a dark navy — and it was in this table because
        // the table's job is to accept PyMOL's names. The cost was found by
        // measurement rather than argument: `show the electron density`
        // parsed as `show the electron in dark indigo`, a show-with-colour
        // of a thing called "the electron". A sentence about a map became a
        // sentence about a colour, silently, and then resolved to nothing.
        //
        // Fable flagged the collision and offered two ways out: drop the
        // hue, or prefer the map after `the`/`electron`. The hue goes. It is
        // one colour out of 150-odd, nobody reaches for it by that name, and
        // `dark indigo` and `deep blue` both still spell it — against a
        // word that is one of the commonest nouns in crystallography.
        "gray80": "grey 80%", "grey80": "grey 80%",
        "gray70": "grey 70%", "grey70": "grey 70%",
        "gray50": "grey 50%", "grey50": "grey 50%",
        "gray20": "grey 20%", "grey20": "grey 20%",
    ]

    /// `export [as FORMAT]` — GRAMMAR.md §4. See the §14 decision log.
    /// **COORDINATES ARE A FORMAT TOO, 2026-11-27.** `export the ligand as
    /// pdb`. Marc picked it off fable's E.7 list: GAWP could write pictures
    /// and scripts and not a single coordinate, so the one thing a
    /// structural biologist does fifty times a week — pull a ligand and its
    /// pocket out and send it to a chemist — could not be done at all.
    ///
    /// Under `export` rather than a new verb, because the sentence already
    /// means "write this out" and the FORMAT already decides what comes out.
    /// `mmcif` is a spelling of `cif`; both are accepted and the canonical
    /// one is `cif`, which is what the file extension is.
    static let formats: Set<String> = ["png", "pdf", "svg", "tiff",
                                       "pdb", "cif", "mmcif", "fasta"]

    // MARK: Properties for `colour by` / `with <property>`

    /// **`iptm` AND `ptm` LEFT THIS LIST ON 2026-12-18**, on Marc's ruling
    /// `props: build-four-drop-two`.
    ///
    /// They parsed after `by`, were written into the script, and then
    /// answered *"is not a colouring GAWP knows"* — and unlike the other
    /// four that did the same, no amount of work would change that. **They
    /// are whole-model scores.** ipTM and pTM are one number for an entire
    /// prediction, so there is nothing per-atom to ramp: drawing them would
    /// mean a flat fill with the score in the key, which is a figure that
    /// looks like a colouring and is not one. The promise is the thing
    /// worth withdrawing.
    ///
    /// They remain REAL and remain reported — the prediction panel shows
    /// them — and `the top 5 predictions by ipTM` is §12.3's own example,
    /// which is a RANKING and not a colouring. This list is the one the
    /// colour clause reads.
    static let properties: [String] = [
        "b-factor", "bfactor", "occupancy", "plddt", "pae",
        "conservation", "charge", "electrostatics", "rmsf", "rmsd",
        "chain", "element", "secondary structure", "depth", "rscc",
        "local resolution", "flexibility", "hydrophobicity",
    ]

    /// Canonical capitalisation for properties that are acronyms or hyphenated.
    static let propertyDisplay: [String: String] = [
        "b-factor": "B-factor", "bfactor": "B-factor", "plddt": "pLDDT",
        "pae": "PAE", "rmsf": "RMSF",
        "rmsd": "RMSD", "rscc": "RSCC",
    ]

    // MARK: Decorations (STYLE.md §3)

    static let decorationHeads: [String] = [
        "yellow carbons", "cyan carbons", "carbons", "outlines", "shadows",
        "ambient occlusion",
        // The four §11 named and gave no production to. In the HEADS list
        // as well as the parser's, because `AutomatonSyncTests` asserts
        // every decoration the parser takes is one the model can say —
        // `with hatching` was typable and unsuggestable from the day it
        // shipped, and that guard is why this one did not repeat it.
        "rim lighting", "dramatic lighting", "flat lighting",
        "three point lighting",
        "carve", "probe", "hydrogens", "sidechains",
        "labels", "arrows", "flat sheets", "their names", "names",
        // **THE TWO STYLISATION PASSES, which were in `decorations` and not
        // here for as long as they have existed.**
        //
        // This list feeds the DECODING AUTOMATON and the command bar's
        // completions; `decorations` feeds the parser. So `with hatching`
        // shipped in 1.35, was used by the `Ink` style sheet, and could be
        // typed by a user, never suggested to one, and never produced by the
        // model: `ml/eval/constrained.py` masks logits with
        // `automaton.json`, which had transitions for `outlines` and `flat
        // sheets` and none for `hatching`. `GrammarVocabularyTests` now
        // requires every decoration the parser accepts to be here.
        "hatching", "halftone", "flat colour", "wash",
        "filled bases", "base blocks", "base slabs", "base ladder",
        "base stubs", "ladder rungs", "ring fill", "bases",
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
        // **`with ambient occlusion`, which three places already knew
        // about and this set did not.** `Decoration.ambientOcclusion`
        // carries it, `Style.canonical` renders it, the completions offer
        // it — and because it was missing HERE it was refused as "neither
        // a decoration GAWP draws nor a filter it computes". A phrase the
        // app suggests and the parser rejects is worse than one it has
        // never heard of.
        //
        // It asks for `Lighting.ambientOnly`: shape read by occlusion
        // alone, with no key light. That mode existed, worked, and could
        // be reached only by a command-line flag — so the app, which has
        // no flags, could never ask for it at all.
        "ambient occlusion",
        // **AND THE OTHER FOUR LIGHTING PRESETS.** §11 defines
        // `lighting := "three point" | flat | rim | dramatic | "ambient
        // only"` and then NO PRODUCTION REFERENCES IT: the vocabulary was
        // specified and the sentence was not. All five modes work in the
        // renderer and four could be reached only by a command-line flag,
        // so the app — which has no flags — could not ask for them.
        //
        // The noun is `lighting`, which is how `with rim lighting` and
        // `with dramatic lighting` end. `ambient only` keeps its own
        // spelling above, because `with ambient occlusion` is what §6
        // pairs with `clay` and what a reader of figures would say.
        "rim lighting", "dramatic lighting", "flat lighting",
        "three point lighting",
        // v1.1 scope item 5. `with outlines` is the precedent: a decoration
        // that names a screen-space pass rather than a thing in the scene.
        // Two idioms for one thing — the tone the renderer computed — and a
        // figure may carry either, or both, because each re-expresses the
        // shading rather than the other's ink.
        "hatching", "halftone", "flat colour", "wash",
        // THE NUCLEIC-ACID BASE OPTIONS, one per shape the three reference
        // packages draw. `bases` on its own is for the negative form,
        // `without bases` — §3's `without arrows` is the precedent for a
        // decoration spelled as a removal.
        "bases", "filled bases", "base blocks", "base slabs",
        "base ladder", "base stubs", "ladder rungs", "ring fill",
    ]

    static let measureKinds: [String] = [
        "hydrogen bonds", "buried area", "radius of gyration", "centre of mass",
        "contacts", "clashes", "distance", "angle", "dihedral", "rmsd",
        // **THE EIGHT PLIP KINDS, WHICH THIS LIST DID NOT KNOW ABOUT FOR
        // SIX DAYS.** `MeasureKind` has implemented them since Marc asked
        // on 2026-12-12 — *"displays all PLIP interactions with the
        // ligand"* — and `measure salt bridges between X and Y` has parsed
        // and drawn the whole time. **This list is what the GRAMMAR tells
        // everyone else**, and it drives three surfaces:
        // `OnDeviceTranslator`'s prompt, `Continuations` (autocomplete) and
        // the decoding `Automaton`.
        //
        // So the kinds existed and nothing could lead a user to them:
        // `gawp-cli allowed measure` offered 440 continuations and not one
        // of `interactions`, `salt bridges`, `water bridges`, `halogen
        // bonds` or `metal coordination`. The model was never told they
        // exist, the mask could not emit them, and the completion menu did
        // not list them. Two tables that had to agree, and the one with the
        // implementation in it was not the one anybody reads.
        //
        // `hydrophobic interactions` carries its noun, because the bare
        // adjective is already a RESIDUE CLASS — `apolar`, `aromatic`,
        // `hydrophobic` — and `measure the hydrophobic interactions` is the
        // spelling `MeasureDispatch`'s own table comments name.
        "interactions", "salt bridges", "metal coordination",
        "halogen bonds", "water bridges", "hydrophobic interactions",
        "π-stacking", "π-cation",
        // **THE TORSIONS BY NAME, 2026-11-28.** `V1_3.md` §3 left the
        // dihedral as a language decision: a dihedral needs four atoms and
        // §5's `between X and Y` names two, so the choice was a four-way
        // `between` — a shape no other measurement needs — or *"the form a
        // structural biologist actually says: `measure chi 1 of residue 45
        // of chain A`, or `measure phi of residue 45`"*. Marc's "complete
        // the list" chose the second.
        //
        // Longest first, because `matchPhrase` takes the first match and
        // `chi1` must be tried before `chi`.
        "phi", "psi", "omega", "chi1", "chi2", "chi3", "chi4",
    ]

    /// Measurement kinds whose canonical form carries the definite article.
    ///
    /// Per-kind English, taken from `SYMMETRY_MAPS.md` §3's own examples: it
    /// writes "measure **the** radius of gyration of the protein" and "measure
    /// **the** buried area between …", but "measure hydrogen bonds between …"
    /// and "measure clashes in …" with no article. Singular noun measurements
    /// take it; plural and acronym ones do not.
    /// `chi1` is matched as one token and WRITTEN as two, because `chi 1`
    /// is how it is said and how §3's own examples read. The parser joins
    /// the two tokens before matching; this puts the space back.
    static let torsionDisplay: [String: String] = [
        "chi1": "chi 1", "chi2": "chi 2", "chi3": "chi 3", "chi4": "chi 4",
    ]

    static let articledMeasureKinds: Set<String> = [
        "buried area", "radius of gyration", "centre of mass",
        "distance", "angle", "dihedral",
    ]

    static let pronouns: Set<String> = ["it", "that", "them", "those", "these"]

    /// **`the selection` IS NOT A PRONOUN, AND SAYING SO WAS A DEFECT.**
    ///
    /// Until 2026-12-24 the parser rewrote the words `the selection` into
    /// `that`, so the phrase resolved through the ANTECEDENT — the last
    /// thing mentioned by any of `show`, `colour`, `hide` or `select`. With
    /// nothing selected, `colour the selection in red` straight after
    /// loading 1CRN coloured the whole protein, 327 atoms, and reported
    /// "ok", because the opening script's `colour the protein by rainbow`
    /// was the last thing mentioned.
    ///
    /// It collapses to this word instead, which binds to what `select` set
    /// and refuses when nothing is selected. §14's entry carries the
    /// measurements and Marc's ruling of 2026-12-24.
    static let selectionNoun = "selection"

    /// Every word that refers back rather than describing atoms. The parser
    /// accepts these in the same positions; what they MEAN differs, and is
    /// decided where they are bound, not where they are parsed.
    static let referents: Set<String> = pronouns.union([selectionNoun])

    static let articles: Set<String> = ["the", "a", "an"]

    static let units: [String: String] = [
        "a": "Å", "å": "Å", "ang": "Å", "angstrom": "Å", "angstroms": "Å",
        "degree": "°", "degrees": "°", "deg": "°",
        // **`90°` AS ONE CHUNK.** The standalone `°` is handled in the
        // lexer's own early branch, but the SUFFIX path reads its unit from
        // this table, so `turn the view 90° about y` — the spelling Fable
        // wrote and the one a user copies out of a paper — came back
        // *Expected an angle in degrees, found "90°"* while `90 degrees`
        // worked.
        "°": "°",
    ]
}

extension Vocab {

    /// **RESIDUES BY NAME, IN ENGLISH.** `show all cysteines`.
    ///
    /// Marc asked for that sentence by name on 2026-11-26. The selection
    /// behind it has always worked — `select residues named CYS` resolves,
    /// and `CYS` alone resolves as a component id — so what was missing was
    /// the English: the word people actually type.
    ///
    /// The three-letter code, the full name and its plural, for the twenty
    /// standard amino acids. **NOT the one-letter codes**: `C` is cysteine,
    /// carbon and chain C, and a grammar that guesses between those will be
    /// wrong in a way nobody notices until the figure is published. Fable
    /// recommended against them after reading how PyMOL and ChimeraX spell
    /// residue selections, and this follows that.
    ///
    /// Lowercase keys because the parser compares lowercased words;
    /// `Structure.compID` is uppercase, which is what the value carries.
    static let residueNameWords: [String: String] = {
        let names: [(String, String)] = [
            ("ALA", "alanine"), ("ARG", "arginine"), ("ASN", "asparagine"),
            ("ASP", "aspartate"), ("CYS", "cysteine"), ("GLN", "glutamine"),
            ("GLU", "glutamate"), ("GLY", "glycine"), ("HIS", "histidine"),
            ("ILE", "isoleucine"), ("LEU", "leucine"), ("LYS", "lysine"),
            ("MET", "methionine"), ("PHE", "phenylalanine"),
            ("PRO", "proline"), ("SER", "serine"), ("THR", "threonine"),
            ("TRP", "tryptophan"), ("TYR", "tyrosine"), ("VAL", "valine"),
        ]
        var out: [String: String] = [:]
        for (code, name) in names {
            out[code.lowercased()] = code
            out[name] = code
            out[name + "s"] = code
            // ONE TOKEN ONLY. `aspartic acid` is what half the field says
            // and it cannot live in this table: the lookup reads a single
            // word, so a two-word key would sit here looking supported and
            // never match. `aspartate` and `aspartic` both do.
            if code == "ASP" { out["aspartate"] = code; out["aspartic"] = code }
            if code == "GLU" { out["glutamate"] = code; out["glutamic"] = code }
        }
        out["aspartates"] = "ASP"
        out["glutamates"] = "GLU"
        return out
    }()
}

extension Vocab {

    /// **ELEMENTS, IN ENGLISH.** `select the carbons`, `show sulfur atoms`.
    ///
    /// Marc, 2026-11-26: *"The examples I gave were not all inclusive, so
    /// include all"*. An atom can be asked for by its NAME in the residue
    /// (`CB atoms`) and by its ELEMENT, and the second had no spelling at
    /// all — `colour by element` has existed since Phase 1 and there was no
    /// way to select one.
    ///
    /// Both spellings of sulfur, because the field writes both and a
    /// grammar that takes sides on that is a grammar that refuses half its
    /// users. `hydrogens` and `metals` are absent deliberately: they are
    /// ENTITIES already, with meanings of their own that are not "every
    /// atom of element H".
    static let elementWords: [String: String] = {
        let table: [(String, [String])] = [
            ("C", ["carbon", "carbons"]),
            ("N", ["nitrogen", "nitrogens"]),
            ("O", ["oxygen", "oxygens"]),
            ("S", ["sulfur", "sulfurs", "sulphur", "sulphurs"]),
            ("P", ["phosphorus", "phosphorous"]),
            ("SE", ["selenium"]),
            ("FE", ["iron", "irons"]),
            ("ZN", ["zinc", "zincs"]),
            ("MG", ["magnesium"]),
            ("MN", ["manganese"]),
            ("CA", ["calcium"]),
            ("NA", ["sodium"]),
            ("K", ["potassium"]),
            ("CL", ["chlorine", "chloride", "chlorides"]),
            ("CU", ["copper"]),
            ("NI", ["nickel"]),
            ("CO", ["cobalt"]),
            ("MO", ["molybdenum"]),
            ("F", ["fluorine", "fluoride"]),
            ("BR", ["bromine", "bromide"]),
            ("I", ["iodine", "iodide"]),
        ]
        var out: [String: String] = [:]
        for (symbol, words) in table {
            for w in words { out[w] = symbol }
        }
        return out
    }()

    /// **THE GREEK LETTERS, WHICH IS HOW PEOPLE SAY ATOM NAMES OUT LOUD.**
    ///
    /// `alpha carbons` is `CA`, and Marc's own example was spelled `cb`.
    /// Both reach the same place. Only the carbons are listed: nobody says
    /// "delta nitrogens" when `ND1` is shorter, while "alpha carbon" is
    /// what the whole field calls the backbone atom.
    static let greekAtomWords: [String: String] = [
        "alpha carbon": "CA", "alpha carbons": "CA",
        "beta carbon": "CB", "beta carbons": "CB",
        "gamma carbon": "CG", "gamma carbons": "CG",
        "delta carbon": "CD", "delta carbons": "CD",
        "epsilon carbon": "CE", "epsilon carbons": "CE",
        "zeta carbon": "CZ", "zeta carbons": "CZ",
    ]
}

/// The camera constants the language itself fixes, public because
/// `GAWPStyle` resolves `zoom in` against a live camera and must use the
/// same number the parser writes into a file. `Vocab` is internal, so a
/// `GAWPStyle` reference to it does not compile — which is what caught
/// this: the alternative was the same 0.8 written in two modules.
public enum ZoomSteps: Sendable {
    /// A fifth closer, Marc's choice of 2026-11-27. See `Vocab.zoomStep`
    /// for why out is ×1.25 rather than ×1.2.
    public static let zoomStep = 0.8

    /// The factor for the opposite direction: the EXACT inverse, so `zoom
    /// in` then `zoom out` returns the camera to where it started rather
    /// than to 0.96 of it.
    public static let zoomStepOut = 1 / zoomStep

    /// **`zoom in a bit` IS A TENTH, NOT A FIFTH.**
    ///
    /// Marc's ruling of 2026-12-18 says so in as many words — *"`a bit` is
    /// a smaller definite factor, not a vague one"* — and I built it as the
    /// SAME factor first, with a comment arguing that a second step size was
    /// a decision nobody had made. He had made it; the row recording his
    /// answer was already in `GRAMMAR.md` when I wrote that comment, and
    /// reading the row is what caught it.
    ///
    /// A tenth is the choice, which the ruling left to me: it is the next
    /// round number down from a fifth, and two step sizes an order apart are
    /// distinguishable on screen where 0.8 and 0.85 would not be.
    public static let zoomSmallStep = 0.9

    /// Its exact inverse, for the same reason the fifth has one.
    ///
    /// **1/0.9 IS NOT A TWO-DECIMAL NUMBER**, which is why factors render to
    /// four. 0.8 and 1.25 are an exact pair in two decimals and nothing
    /// smaller is; rounding this to 1.11 would reintroduce the drift that
    /// choosing 1.25 over 1.2 was about, at a tenth of the size.
    public static let zoomSmallStepOut = 1 / zoomSmallStep
}
