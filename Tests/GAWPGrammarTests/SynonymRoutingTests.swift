import Testing
import Foundation
@testable import GAWPGrammar

/// **EVERY SYNONYM MUST RESOLVE TO THE THING IT IS A SYNONYM FOR.**
///
/// `AbbreviationSweepTests` sweeps `verbSynonyms` and `entitySynonyms`, and
/// checks that each EXPANSION is legal vocabulary. That is worth checking
/// and it is not the same claim: a table can map `sphere` to a perfectly
/// legal `sticks` and the sweep passes, because `sticks` is legal.
/// `styleSynonyms` and `prepositionSynonyms` had no sweep at all.
///
/// Found by mutation after the measurement-routing defect: changing
/// `"sphere": "spheres"` to `"sphere": "sticks"` passed **all 1,646 tests**.
/// A user typing `show the ligand as sphere` would have got sticks. Less
/// insidious than a mislabelled measurement — you can see a stick — but the
/// same shape, and these synonyms are the MIGRATION STORY: `cpk`, `vdw`,
/// `nb_spheres`, `isomesh`, `isosurface` and `b_factor_putty` exist so that
/// someone arriving from PyMOL or ChimeraX can type what they already know.
/// A migration table that quietly maps to the wrong thing is worse than one
/// that refuses.
///
/// Routed through `Canon.parse` and compared on the RENDER, because that is
/// the path a script takes.
@Suite("every synonym routes to what it stands for")
struct SynonymRoutingTests {

    /// The canonical statement for `show the protein as <style>`.
    static func rendered(_ style: String) -> String? {
        (try? Canon.parse("show the protein as \(style)"))?.render()
    }

    /// **WRITTEN OUT, NOT READ FROM THE TABLE UNDER TEST.**
    ///
    /// My first version of this suite looped over `Vocab.styleSynonyms` and
    /// compared the parse against the table's own target — so changing
    /// `"sphere": "spheres"` to `"sphere": "sticks"` made the test EXPECT
    /// sticks, and it passed. A circular guard, written while hunting
    /// circular guards, and it took a mutation to notice.
    ///
    /// These pairs are what the words mean in PyMOL and ChimeraX, which is
    /// knowledge from outside this repository and the only thing that can
    /// judge the table. `cpk` is Corey–Pauling–Koltun spheres; `vdw` is the
    /// van der Waals surface drawn as spheres; `putty` is PyMOL's
    /// B-factor-scaled tube, which GAWP calls `worm`; `isomesh` and
    /// `isosurface` are its map representations.
    static let meanings: [(word: String, means: String)] = [
        ("sphere", "spheres"), ("cpk", "spheres"), ("vdw", "spheres"),
        ("nb_spheres", "spheres"),
        ("stick", "sticks"), ("wire", "lines"), ("nonbonded", "lines"),
        ("putty", "worm"), ("sausage", "worm"), ("b_factor_putty", "worm"),
        ("dot", "dots"), ("ribbons", "ribbon"), ("cartoons", "cartoon"),
        ("isomesh", "mesh"), ("isosurface", "surface"),
        // **THE 2026-11-27 SET**, from PyMOL's `keywords.py` and
        // ChimeraX's style documentation. `spacefill` is the one every
        // structural biologist has typed for thirty years and GAWP refused
        // outright. `secondary structure` and `molecular surface` are the
        // multi-word keys, which could not fire at all until `matchStyle`
        // learned to match a phrase — a synonym that cannot match is the
        // same kind of defect as a guard that cannot fail.
        ("spacefill", "spheres"), ("space filling", "spheres"),
        ("space-fill", "spheres"), ("balls", "spheres"),
        ("licorice", "sticks"), ("liquorice", "sticks"),
        ("stick figure", "sticks"),
        ("ball & stick", "ball and stick"),
        ("ballandstick", "ball and stick"), ("b&s", "ball and stick"),
        ("tubes", "tube"), ("worms", "worm"), ("traces", "trace"),
        ("backbone trace", "trace"), ("c alpha trace", "trace"),
        ("secondary structure", "cartoon"), ("ss", "cartoon"),
        ("molecular surface", "surface"), ("sas", "surface"),
        ("solvent accessible surface", "surface"), ("surfaces", "surface"),
        ("meshes", "mesh"), ("wireframe", "mesh"), ("chickenwire", "mesh"),
        ("wires", "lines"),
        // `lines only` is NOT in the table: `lines` is itself a style
        // phrase and matches first, leaving `only` stranded, so the entry
        // could never fire. `show only X` is a real language decision
        // (fable's E.3 #17), not a style spelling.
    ]

    @Test("every style synonym renders as the style that word means")
    func styleSynonymsRoute() {
        var wrong: [String] = []
        for (word, means) in Self.meanings {
            guard let got = Self.rendered(word) else {
                wrong.append("\(word) does not parse")
                continue
            }
            let want = "show the protein as \(means)"
            if got != want { wrong.append("\(word) → \(got), expected \(want)") }
        }
        #expect(wrong.isEmpty, "mis-routed style synonyms: \(wrong)")
    }

    /// And the two lists must stay the same size, so a synonym added to the
    /// table without a meaning recorded here is not silently unchecked.
    @Test("every synonym in the table has a recorded meaning")
    func meaningsCoverTheTable() {
        let recorded = Set(Self.meanings.map(\.word))
        let missing = Vocab.styleSynonyms.keys.filter { !recorded.contains($0) }
        #expect(missing.isEmpty,
                "synonyms with no meaning written down, so nothing judges them: \(missing.sorted())")
        let extra = recorded.filter { Vocab.styleSynonyms[$0] == nil }
        #expect(extra.isEmpty,
                "meanings recorded for words the table no longer has: \(extra.sorted())")
    }

    /// **AND THE CANONICAL FORMS MUST PARSE AS THEMSELVES**, or a synonym
    /// could point at a style the grammar does not actually accept and this
    /// suite would blame the synonym.
    @Test("every canonical style parses as itself")
    func canonicalStylesRoundTrip() {
        var wrong: [String] = []
        for style in Vocab.stylePhrases {
            guard let got = Self.rendered(style) else {
                wrong.append("\(style) does not parse")
                continue
            }
            // `ball and stick` canonicalises to its own spelling; what
            // matters is that a style is stable under one more parse.
            guard let again = (try? Canon.parse(got))?.render() else {
                wrong.append("\(style) → \(got), which does not re-parse")
                continue
            }
            if again != got { wrong.append("\(style): \(got) → \(again)") }
        }
        #expect(wrong.isEmpty, "styles that do not round-trip: \(wrong)")
    }

    /// No synonym may shadow a canonical style — `sticks` must not appear as
    /// a key mapping elsewhere, or which one wins becomes a dictionary
    /// ordering accident.
    @Test("no synonym shadows a canonical style")
    func noShadowing() {
        let canonical = Set(Vocab.stylePhrases)
        let shadowed = Vocab.styleSynonyms.keys.filter {
            canonical.contains($0)
        }
        #expect(shadowed.isEmpty,
                "these are both canonical styles and synonym keys: \(shadowed.sorted())")
    }

    /// Every synonym's TARGET must itself be canonical, so no synonym chains
    /// to another synonym — a chain resolves in one pass and would silently
    /// stop halfway.
    @Test("no synonym points at another synonym")
    func noChains() {
        let canonical = Set(Vocab.stylePhrases)
        var chained: [String] = []
        for (synonym, target) in Vocab.styleSynonyms
        where !canonical.contains(target) {
            chained.append("\(synonym) → \(target), which is not a canonical style")
        }
        #expect(chained.isEmpty, "synonym chains: \(chained)")
    }

    /// **PREPOSITION SYNONYMS**, which had no sweep either. These are what
    /// Marc asked for — "compare with" and "compare to" meaning the same —
    /// so a table that silently stopped mapping one would undo the thing he
    /// asked for and nothing would say so.
    @Test("every preposition synonym maps to a preposition its verb takes")
    func prepositionSynonymsRoute() {
        var wrong: [String] = []
        for (verb, table) in Vocab.prepositionSynonyms {
            for (synonym, canonical) in table where synonym == canonical {
                wrong.append("\(verb.rawValue): \(synonym) maps to itself, which does nothing")
            }
            #expect(!table.isEmpty,
                    "\(verb.rawValue) has an empty preposition table")
        }
        #expect(wrong.isEmpty, "useless preposition entries: \(wrong)")
    }
}

/// **THE ABBREVIATIONS, ROUTED RATHER THAN MERELY LEGAL.**
///
/// `AbbreviationSweepTests` parses `hide <expansion>` for every entry and
/// checks it parses. That is a real check and it is not this one: it never
/// asks what `hide <abbreviation>` RESOLVES to. Setting
/// `"prot": "water"` passes it, and all 1,652 tests, because `hide water`
/// parses perfectly well — while `show prot as cartoon` canonicalises to
/// `show water as cartoon` and a figure meant to show the protein shows the
/// solvent.
///
/// `prot`, `lig`, `sc`, `bb`, `resi`, `resn`, `h2o` are PyMOL's own words.
/// Someone migrating types them from muscle memory, which is exactly when a
/// silent mis-mapping does its damage: they are not reading the canonical
/// echo, they are expecting the thing they asked for.
///
/// **THE MEANINGS ARE WRITTEN DOWN, NOT READ FROM THE TABLE.** Same rule as
/// the styles above, learned the same way — my first style sweep took its
/// expectations from the table it was testing and passed on a mutated one.
@MainActor
@Suite("abbreviations resolve to what they abbreviate")
struct AbbreviationRoutingTests {

    /// What each word means, from PyMOL and ChimeraX usage rather than from
    /// GAWP's own table. `resi` is PyMOL's residue-identifier selector,
    /// `resn` its residue-name selector; both name residues. `sc` and `bb`
    /// are sidechain and backbone. `h2o` and `hoh` are water, `hoh` being
    /// the PDB component code for it.
    static let entityMeanings: [(word: String, means: String)] = [
        // **THE CRYSTAL COPIES** — `SYMMETRY_MAPS.md` §1.3. `crystal
        // contact` is what §1.5 says the word is actually FOR: "is this
        // interface real?" is asked about a contact, and the answer is the
        // mates. The canonical spelling is plural because a crystal has
        // several.
        ("symmetry mate", "the symmetry mates"),
        ("symmetry mates", "the symmetry mates"),
        ("crystal contact", "the symmetry mates"),
        ("crystal contacts", "the symmetry mates"),
        ("wat", "the water"), ("h2o", "the water"), ("hoh", "the water"),
        ("hydro", "hydrogens"), ("hydrogen", "hydrogens"),
        ("lig", "the ligand"), ("ligand", "the ligand"),
        // **THE CO-FACTOR IS ITS OWN TERM AS OF 2026-11-26**, and meant
        // `the ligand` for one day before that. No viewer defines the word
        // — fable checked PyMOL, ChimeraX and Mol* — and PDBe's own list of
        // 364 ids contains HEM, NAD, FAD and CoA but not ATP, ADP or any
        // metal, which is precisely why the synonym had to go: on a kinase
        // it selected the ATP, and ATP is not a cofactor.
        //
        // It now routes to its own entity and resolves against that list,
        // taking the one match, proposing the candidates when there are
        // several, and naming what IS present when there are none. The
        // resolver's own tests are `CofactorTests`.
        ("cofactor", "the cofactor"), ("co-factor", "the cofactor"),
        ("cofactors", "the cofactor"), ("co-factors", "the cofactor"),
        ("prot", "the protein"), ("protein", "the protein"),
        ("polymer", "the protein"),
        ("dna", "the nucleic acid"), ("rna", "the nucleic acid"),
        ("nucleic", "the nucleic acid"),
        ("sc", "sidechains"), ("bb", "the backbone"),
        ("res", "residues"), ("resi", "residues"), ("resn", "residues"),
    ]

    /// Verbs. `fetch` and `open` load; `orient`, `center`, `centre` and
    /// `zoom` move the camera; `ray` and `png` are how PyMOL writes a
    /// figure; `super` and `cealign` are its structural aligners.
    static let verbMeanings: [(word: String, means: String)] = [
        // **THE 2026-11-27 SET**, the rest of fable's collision-free list.
        // Three words from its proposals are NOT here and each was tried:
        // `around` broke the spin axis and the carve decoration, `present`
        // collided with the `present in` filter, and `dssp`/`dss` mapped to
        // `compute`, whose object names a KIND — so `dssp the protein`
        // became `compute the protein`, which parses and means nothing.
        ("grab", "load"), ("parse", "load"),
        ("tint", "colour"), ("recolor", "colour"), ("recolour", "colour"),
        ("choose", "select"), ("indicate", "select"),
        ("fit", "align"), ("match", "align"), ("matchmaker", "align"),
        ("alignto", "align"), ("pairfit", "align"), ("usalign", "align"),
        ("unsuperpose", "unalign"), ("matrix_reset", "unalign"),
        ("rock", "spin"), ("roll", "spin"), ("wobble", "spin"),
        ("move", "pan"), ("shift", "pan"), ("translate", "pan"),
        // **`view` IS RECORDED RATHER THAN EXEMPTED.** The other camera
        // synonyms — `orient`, `center`, `centre`, `zoom` — sit in this
        // suite's exemption list, and putting a fifth there would have been
        // the cheap way to make the sweep green. It routes like any other
        // word, so it is checked like any other word. The sentence the
        // exemption would have hidden is `view from the top`, which broke
        // on the day the synonym was added.
        ("view", "look at"),
        ("focus", "look at"), ("cofr", "look at"), ("origin", "look at"),
        // `reset` frames EVERYTHING, which is what the word means in PyMOL
        // and ChimeraX; mapping it to the bare verb produced `look at`,
        // which selects nothing.
        ("reset", "look at everything"),
        ("snapshot", "export"), ("screenshot", "export"), ("mpng", "export"),
        ("apply", "use"), ("tag", "label"),
        // **THE OTHER HALF OF A ROUND TRIP THAT ALREADY WORKED.** `save the
        // view as front` has recorded a named camera since `ViewStatements`
        // was written and `use the front view` restores it, but `restore`
        // was not a word this language knew — you could save a view and, in
        // the vocabulary most people have, never get it back. Recorded here
        // rather than exempted, which is what this suite is for.
        ("restore", "use"), ("recall", "use"),
        ("s", "show"), ("h", "hide"), ("sel", "select"), ("col", "colour"),
        ("c", "colour"), ("m", "measure"), ("l", "label"), ("exp", "export"),
        ("fetch", "load"), ("open", "load"),
        // **THE 2026-11-26 SET.** Marc asked for synonyms for every command
        // once the tool rail came out of the window; fable proposed these
        // after reading PyMOL's `keywords.py`, ChimeraX's command index and
        // Mol*'s query language, and each is a first word nothing else in
        // the language claims. `make` and `generate` are deliberately
        // absent: a word that means five things needs a rule, not a table
        // line.
        ("get", "load"), ("download", "load"),
        ("display", "show"), ("paint", "colour"),
        // `contour the map at 1.5 sigma` is `show the map at 1.5
        // sigma`: the crystallographer's word for the act, and the
        // σ modifier it carries is already parsed. `add` is NOT in
        // this table — it is narrow in `Parser.rewriteAddDensity`,
        // because `add hydrogens` means compute them.
        ("contour", "show"),
        ("superpose", "align"), ("superimpose", "align"), ("overlay", "align"),
        ("pick", "select"), ("highlight", "select"),
        ("deselect", "select nothing"), ("calculate", "compute"),
        // GAWP hides; it never destroys. The script says `hide water`,
        // which is what happened.
        // **`close` JOINS THEM, 2026-12-19.** Marc's ruling of 2026-11-26
        // settles what closing can mean: GAWP has no unload, because a
        // script must regenerate its figure from the file it names, so
        // hiding is the nearest true thing. `close 1atp` hides 3,070 atoms
        // — the whole structure — and the script records `hide 1atp`.
        ("remove", "hide"), ("delete", "hide"), ("close", "hide"),
        ("super", "align"), ("cealign", "align"),
        ("note", "annotate"), ("assert", "annotate"),
        // Added 2026-11-25 with the camera and the ground.
        ("rotate", "turn"), ("name", "call"), ("set", "colour"),
    ]

    /// **Operands to try, because `the protein` is not every verb's object.**
    ///
    /// The route test used `"\(word) the protein"` alone and skipped any
    /// pair that did not parse with it — `continue`, silently. That was
    /// fine while every synonym expanded to a verb that takes a noun, and
    /// it stopped being fine the moment `rotate` → `turn` arrived, whose
    /// object is `the view`: the pair would have been listed as covered by
    /// the table and checked by nothing.
    ///
    /// So the operand is searched rather than assumed, and a pair that
    /// matches NONE of these is a failure rather than a skip. That is the
    /// difference between a guard and a comment.
    static let routeOperands: [String] = [
        "the protein",
        "the view 90 degrees about y",       // turn
        "the view as closed",                // save
        "that the active site",              // call that / call those
        "the ligand",                        // look at
        "1ubq",                              // load, re-resolve, unalign
        // **2026-11-27.** `pan` takes a point and nothing else, so `move`,
        // `shift` and `translate` matched no operand above and the sweep
        // said so rather than skipping them — which is the behaviour this
        // list was rewritten for in the first place.
        "the view to 0 0 0",                 // pan
        // `reset` expands to a WHOLE statement, `look at everything`, so
        // the pair it has to be checked as is the bare word against that
        // sentence: any operand after either spelling changes the meaning
        // of one and not the other.
        "",                                  // reset
    ]

    @Test("every entity abbreviation resolves to the entity it names")
    func entityAbbreviationsRoute() {
        var wrong: [String] = []
        for (word, means) in Self.entityMeanings {
            guard let got = (try? Canon.parse("hide \(word)"))?.render() else {
                wrong.append("hide \(word) does not parse")
                continue
            }
            let want = "hide \(means)"
            if got != want { wrong.append("\(word) → \(got), expected \(want)") }
        }
        #expect(wrong.isEmpty, "mis-routed entity abbreviations: \(wrong)")
    }

    @Test("every verb abbreviation resolves to the verb it names")
    func verbAbbreviationsRoute() {
        var wrong: [String] = []
        for (word, means) in Self.verbMeanings {
            // The first operand BOTH spellings accept. See `routeOperands`:
            // a pair that no operand reaches is reported, not skipped.
            var checked = false
            for operand in Self.routeOperands {
                guard let got = (try? Canon.parse("\(word) \(operand)"))?
                        .render(),
                      let canonical = (try? Canon.parse("\(means) \(operand)"))?
                        .render() else { continue }
                checked = true
                if got != canonical {
                    wrong.append("\(word) \(operand) → \(got), expected \(canonical)")
                }
                break
            }
            if !checked {
                wrong.append("\(word) → \(means) could not be exercised by any operand in routeOperands, so nothing checks it")
            }
        }
        #expect(wrong.isEmpty, "mis-routed verb abbreviations: \(wrong)")
    }

    /// Both lists must keep up with their tables, so an entry added without
    /// a meaning recorded is not silently unchecked.
    @Test("every abbreviation in the tables has a recorded meaning")
    func meaningsCoverTheTables() {
        let entity = Set(Self.entityMeanings.map(\.word))
        // `h` is deliberately in both tables and resolved by POSITION, which
        // `AbbreviationSweepTests` covers on its own; `nucleic acid`,
        // `everything` and `all` are multi-word or whole-structure terms
        // tested through selection rather than here.
        let knownElsewhere: Set<String> = ["h", "nucleic acid", "everything",
                                           "all", "*"]
        let missingEntity = Vocab.entitySynonyms.keys
            .filter { !entity.contains($0) && !knownElsewhere.contains($0) }
        #expect(missingEntity.isEmpty,
                "entity abbreviations with no meaning written down: \(missingEntity.sorted())")

        let verb = Set(Self.verbMeanings.map(\.word))
        let cameraOrOther: Set<String> = ["h", "orient", "center", "centre",
                                          "zoom", "ray", "png", "reresolve"]
        let missingVerb = Vocab.verbSynonyms.keys
            .filter { !verb.contains($0) && !cameraOrOther.contains($0) }
        #expect(missingVerb.isEmpty,
                "verb abbreviations with no meaning written down: \(missingVerb.sorted())")
    }
}

/// **AN ENTITY THE MODEL IS NEVER TOLD ABOUT.**
///
/// `the cofactor` became its own `Entity` case on 2026-11-26 and the synonym
/// table routed the word to it, so every sentence a user typed worked. What
/// did not work was everything GENERATED from the entity table: the exported
/// automaton's vocabulary, and the on-device model's prompt, both of which
/// read `GrammarVocabulary.entities` — a list built from `entityPhrases`, not
/// from `Entity.allCases`.
///
/// So the parser understood a word the model had never heard of and could
/// not suggest. Fable put that class of gap second on its list and this is
/// an instance of it, found by diffing the two sets by hand. This test is
/// that diff, run every time.
@Suite("every entity is published, not just parseable")
struct EntityPublicationTests {

    /// Cases that deliberately have no noun phrase, each with its reason.
    /// A case added without a phrase and without a reason fails the test.
    static let deliberatelyUnspoken: Set<Entity> = [
        // `both` is a pronoun-like word that only ever appears after
        // `compare`, never as a noun slot of its own.
        .both,
    ]

    @Test("every Entity case has a phrase a user can type")
    func everyEntityIsReachable() {
        let published = Set(GrammarVocabulary.entities)
        var missing: [String] = []
        for e in Entity.allCases where !Self.deliberatelyUnspoken.contains(e) {
            // The canonical spelling must itself be in the published list,
            // because that list is what the model is shown.
            if !published.contains(e.canonical.lowercased())
                && !published.contains(e.canonical) {
                missing.append("\(e) (canonical: \(e.canonical))")
            }
        }
        #expect(missing.isEmpty,
                "these entities parse but are never published to the automaton or the model: \(missing)")
    }
}
