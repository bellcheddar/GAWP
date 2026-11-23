import Testing
@testable import GAWPGrammar

/// **"Surely compare 'with' and compare 'to' should be the same?"**
///
/// Marc, 2026-11-23: *"I want GAWP to be aware of subtle language changes
/// like this so it is flexible. This was the idea behind using the LLM in
/// the first place."*
///
/// `compare 1ubi with 1ubq` was refused -- the app answered "nothing to
/// compare it with" -- while `compare 1ubi to 1ubq` reported an RMSD. Two
/// spellings of one English sentence, one of them a dead end, and the dead
/// one is what most people would type.
///
/// THE GRAMMAR IS NOT WIDENED BY THIS. §4's closed verb set is unchanged and
/// the canonical rendering is unchanged: `compare A with B` RENDERS as
/// `compare A to B`, exactly as `5A` renders as `5 Å` and `color` as
/// `colour`. Several spellings in, one form out, so a script stays
/// deterministic and a diff stays readable.
///
/// It is per-verb on purpose, which the second suite below is about.
@Suite("synonymous prepositions canonicalise")
struct PrepositionSynonymTests {

    static func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    @Test("every spelling of compare's target renders as `to`")
    func compareSynonyms() throws {
        for spelling in ["to", "with", "against", "versus", "vs"] {
            let r = try Self.render("compare 1ubi \(spelling) 1ubq")
            #expect(r == "compare 1ubi to 1ubq",
                    "`compare 1ubi \(spelling) 1ubq` rendered as \(r)")
        }
    }

    @Test("every spelling of align's target renders as `to`")
    func alignSynonyms() throws {
        for spelling in ["to", "with", "onto", "against"] {
            let r = try Self.render("align 1ubi \(spelling) 1ubq")
            #expect(r == "align 1ubi to 1ubq",
                    "`align 1ubi \(spelling) 1ubq` rendered as \(r)")
        }
    }

    /// **The preposition must end the OBJECT, not be swallowed into it.**
    ///
    /// The first version of this only remapped the modifier head, and
    /// `consumeName` -- which stops at `to` because `modifierHead()` claims
    /// it -- had no reason to stop at `against`. So `compare 1ubi against
    /// 1ubq` parsed with the object "1ubi against 1ubq" and ONE structure,
    /// rendering back as itself. It looked like it worked.
    @Test("the second structure is a target, not part of the first's name")
    func targetIsSeparate() throws {
        let st = try Canon.parse("compare 1ubi against 1ubq")
        #expect(st.object?.text == "1ubi",
                "the object is \(String(describing: st.object?.text))")
        let target = st.modifiers.first { $0.kind == .toTarget }?.operands.first
        #expect(target == "1ubq",
                "the target is \(String(describing: target))")
    }
}

/// **`with` means three different things, and only one of them is a target.**
///
/// A blanket rename would have broken the other two. This suite is the
/// control for the one above: if these ever start canonicalising, the
/// synonym table has stopped being per-verb.
@Suite("with keeps its other meanings")
struct PrepositionContextTests {

    static func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    @Test("with still introduces a decoration")
    func decoration() throws {
        let r = try Self.render("show the protein as cartoon with shadows")
        #expect(r == "show the protein as cartoon with shadows", "rendered: \(r)")
    }

    @Test("with still introduces a label property")
    func labelProperty() throws {
        let r = try Self.render("label the protein with residue name")
        #expect(r == "label the protein with residue name", "rendered: \(r)")
    }

    @Test("with still introduces a filter")
    func filter() throws {
        let r = try Self.render("show residues with B-factor above 40 as sticks")
        #expect(r.contains("with B-factor above 40"), "rendered: \(r)")
    }

    /// A verb that does NOT take a target must leave these words alone.
    @Test("a non-target verb does not canonicalise them")
    func onlyTargetVerbs() throws {
        #expect(Vocab.takesTarget == [.align, .compare],
                "the set of target-taking verbs changed: \(Vocab.takesTarget)")
    }
}

/// **The rest of the flexibility pass**, found by typing the statements a
/// structural biologist would actually type and seeing which were refused.
@Suite("natural phrasings parse and canonicalise")
struct NaturalPhrasingTests {

    static func render(_ s: String) throws -> String { try Canon.parse(s).render() }

    /// **`show the protein in cartoon` WAS A SILENT WRONG ANSWER**, not a
    /// refusal. It parsed as the filter `inScope in cartoon` -- "the protein
    /// inside a structure called cartoon" -- which selects nothing and draws
    /// nothing, while rendering back unchanged so it looked accepted.
    @Test("in <style> is a style, not a scope")
    func inStyle() throws {
        for style in ["cartoon", "sticks", "spheres", "surface"] {
            let r = try Self.render("show the protein in \(style)")
            #expect(r == "show the protein as \(style)", "rendered: \(r)")
        }
    }

    /// A multi-word style after `in`. A single-token lookahead missed this
    /// and `and` was read as a conjunction: "Nested boolean logic is not
    /// permitted".
    @Test("in <multi-word style> works too")
    func inMultiWordStyle() throws {
        let r = try Self.render("show the ligand in ball and stick")
        #expect(r == "show the ligand as ball and stick", "rendered: \(r)")
    }

    /// `in red` must still be a COLOUR and `in chain A` still a scope.
    @Test("in keeps its other meanings")
    func inStillColourAndScope() throws {
        #expect(try Self.render("show the protein in red")
                == "show the protein in red")
        #expect(try Self.render("show residues in chain A as sticks")
                == "show residues in chain A as sticks")
    }

    /// `spin around y` worked only BY ACCIDENT -- "around y" became the
    /// object, which `Spin.axis` did not recognise as `nothing`, so it fell
    /// through to the default y axis. `spin the protein around y` was
    /// refused outright.
    @Test("around is about")
    func aroundIsAbout() throws {
        #expect(try Self.render("spin around y") == "spin about y")
        #expect(try Self.render("spin the protein around x")
                == "spin the protein about x")
    }

    /// **`around` BELONGS TO `carve` TOO, and I took it globally.**
    ///
    /// The first version of the `around`→`about` mapping claimed the word
    /// for every verb, which broke `show the protein as surface with 6 Å
    /// carve around the ligand` -- `STYLE.md` §3's "most common surface
    /// idiom in med-chem figures". It came back "Expected end of statement,
    /// found ligand".
    ///
    /// Caught by the Phase 4 ACCEPTANCE SUITE and by no unit test, which is
    /// the lesson: I applied the per-verb discipline carefully to `with` and
    /// `from`, then took a word globally two edits later. The guard belongs
    /// where the mistake is cheap to make.
    @Test("carve keeps around")
    func carveKeepsAround() throws {
        let r = try Self.render(
            "show the protein as surface with 6 Å carve around the ligand")
        #expect(r == "show the protein as surface with 6 Å carve around the ligand",
                "rendered: \(r)")
    }

    @Test("label by is label with")
    func labelBy() throws {
        let r = try Self.render("label the protein by residue name")
        #expect(r == "label the protein with residue name", "rendered: \(r)")
    }

    /// `measure the distance from A to B` is how most people say it. §4's
    /// canonical form is `between A and B`, and this was refused outright.
    @Test("measure from A to B is between A and B")
    func measureFromTo() throws {
        let r = try Self.render(
            "measure the distance from residue 10 of chain A to residue 20 of chain A")
        #expect(r == "measure the distance between residue 10 of chain A "
                   + "and residue 20 of chain A", "rendered: \(r)")
    }

    /// **THE CONTROLS for `from`**, which means three other things. If any
    /// of these start canonicalising, the claim has stopped being scoped to
    /// `measure`.
    @Test("from keeps its other meanings")
    func fromStillWorks() throws {
        #expect(try Self.render("look at the protein from the front")
                == "look at the protein from the front")
        #expect(try Self.render("colour the predictions by PAE from 0 to 30")
                == "colour the predictions by PAE from 0 to 30")
        #expect(try Self.render("show residues more than 5 Å from the ligand as sticks")
                .contains("more than 5 Å from the ligand"))
    }
}
