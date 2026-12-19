import Testing
import Foundation
@testable import GAWPGrammar

/// **MARC'S FIVE LANGUAGE RULINGS · 2026-12-18**
///
/// Answered on a decision sheet at 02:54, recommended option on all five.
/// Four are here; the zoom step size is its own unit of work because it
/// needs a camera factor the executor does not yet have.
@Suite("the five rulings, and the words each one did not take")
struct LanguageRulingsTests {

    // MARK: 1 — `bound to X` is `touching X`, always

    @Test("bound to is contact, whatever the target", arguments: [
        "the metal", "the ligand", "ATP",
    ])
    func boundToIsTouching(_ target: String) throws {
        let a = try Canon.parse("select residues bound to \(target)")
        let b = try Canon.parse("select residues touching \(target)")
        #expect(a.render() == b.render(),
                "one meaning, two renders: \(a.render()) / \(b.render())")
    }

    /// The ruling's own reason: a reading that varied with the target would
    /// make ONE sentence canonicalise two ways depending on the file.
    @Test("bound to does not become the coordination shell")
    func boundToIsNotCoordination() throws {
        let st = try Canon.parse("select residues bound to the metal")
        #expect(!st.render().contains("2.8"),
                "bound to took the coordination distance: \(st.render())")
        let coord = try Canon.parse("select residues coordinating the metal")
        #expect(coord.render().contains("2.8 Å"),
                "the tighter shell stopped being sayable: \(coord.render())")
    }

    /// **THE WORD WAS NOT TAKEN FROM THE ADJECTIVE.** `bound water` is a
    /// crystallographer's phrase and `bound` is only a filter head before
    /// `to`.
    @Test("bound stays an adjective elsewhere")
    func boundIsStillAnAdjective() throws {
        let st = try Canon.parse("select bound water")
        #expect(st.render() == "select bound water",
                "bound was taken from the adjective: \(st.render())")
    }

    // MARK: 2 — `at the interface` is the biological one

    @Test("the bare interface filter defaults to biological")
    func interfaceDefaults() throws {
        let st = try Canon.parse("select residues at the interface")
        #expect(st.render() == "select residues at a biological interface",
                "the default was not in the canonical form: \(st.render())")
        #expect(st.supplied.count == 1,
                "the user was not told what was assumed: \(st.supplied)")
    }

    /// Both longer spellings are untouched, and the one that was TYPED
    /// carries no note — someone who said `a biological interface` was not
    /// guessing and must not be told they were.
    @Test("the explicit spellings are unchanged and unnoted", arguments: [
        "select residues at a biological interface",
        "select residues at a crystal contact",
    ])
    func explicitInterfacesUntouched(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == said, "\(said) → \(st.render())")
        #expect(st.supplied.isEmpty,
                "a sentence that said it outright was noted: \(st.supplied)")
    }

    /// `the interface` is ALSO a derived entity, and that sense is the one
    /// the filter now agrees with rather than the one it broke.
    @Test("the interface entity still parses")
    func interfaceEntitySurvives() throws {
        let st = try Canon.parse("show the interface as surface")
        #expect(st.render() == "show the interface as surface",
                "the filter took the entity's word: \(st.render())")
    }

    // MARK: 4 — `turn the protein blue` colours it

    @Test("turn with a colour is a colouring", arguments: [
        ("turn the protein blue", "colour the protein in blue"),
        ("turn the ligand deep red", "colour the ligand in deep red"),
    ])
    func turnColours(_ said: String, _ want: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == want, "\(said) → \(st.render())")
    }

    /// **THE CONTROL THE `around` REVERT PAID FOR.** A positional rule on a
    /// word the language already claims is what turned `spin the protein
    /// around x` into nonsense that parsed. Every rotation shape is
    /// asserted here, so the colour rule cannot quietly eat one.
    @Test("every rotation is untouched", arguments: [
        ("turn the view 90 degrees about y", "turn the view 90 degrees about y"),
        ("turn the view 180 degrees around y", "turn the view 180 degrees about y"),
        ("rotate 180 degrees", "turn the view 180 degrees about y"),
        ("spin the protein around x", "spin the protein about x"),
    ])
    func rotationsSurvive(_ said: String, _ want: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == want, "\(said) → \(st.render())")
    }

    // MARK: 5 — `publication quality` names a preset

    @Test("publication quality maps to a preset and says so", arguments: [
        "make it publication quality",
        "make it publication-quality",
        "make a publication ready figure",
    ])
    func publicationQuality(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == "export at nature-single",
                "\(said) → \(st.render())")
        #expect(st.supplied.count == 1,
                "the user was not told which preset: \(st.supplied)")
    }

    /// `make` still means what it meant: the rewrite must not have claimed
    /// every sentence beginning with the word.
    @Test("make still means its other things", arguments: [
        ("make the protein blue", "colour the protein in blue"),
        ("make a surface", "show atoms as surface"),
        ("make the ligand sticks", "show the ligand as sticks"),
    ])
    func makeSurvives(_ said: String, _ want: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == want, "\(said) → \(st.render())")
    }

    // MARK: the second side of a two-sided measurement

    /// **THE SENTENCE MARC ASKED FOR BY NAME ON 2026-12-12** — *"displays
    /// all PLIP interactions with the ligand"* — did not work: it reached
    /// the dispatch's catch-all and printed *NOT MEASURED*. The capability
    /// was complete the whole time.
    @Test("one named side measures against everything else", arguments: [
        "measure interactions with the ligand",
        "measure hydrogen bonds to the ligand",
        "measure contacts with the ligand",
    ])
    func secondSideDefaults(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render().contains("and atoms not in the ligand"),
                "the far side was not supplied: \(st.render())")
        #expect(st.supplied.count == 1,
                "the user was not told: \(st.supplied)")
    }

    /// The complement, not `atoms` — `between the ligand and atoms` would
    /// count the ligand's own internal bonds. Measured on 1ATP the
    /// complement gives 49 interactions against 38 for `the protein`, and
    /// the extra eleven are the waters and the metal.
    @Test("the far side excludes the near one")
    func farSideIsTheComplement() throws {
        let st = try Canon.parse("measure interactions with the ligand")
        #expect(!st.render().hasSuffix("and atoms"),
                "the ligand would be measured against itself: \(st.render())")
    }

    /// Two-sided sentences that NAMED both sides, and the point
    /// measurements that take atoms rather than selections, are untouched.
    @Test("the explicit and the point measurements are unchanged", arguments: [
        "measure interactions between the ligand and the protein",
        "measure the distance between residue 45 and residue 184",
        "measure the centre of mass of the ligand",
        "measure hydrogen bonds in the protein",
    ])
    func measurementsUntouched(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == said, "\(said) → \(st.render())")
        #expect(st.supplied.isEmpty,
                "a complete sentence was told it guessed: \(st.supplied)")
    }

    /// A `with` clause that names a real decoration is still a decoration.
    /// `Vocab.decorations` is public precisely so an unrecognised `with`
    /// can be told from a recognised one, and that is the set this uses.
    @Test("with shadows is still a decoration")
    func decorationsSurvive() throws {
        let st = try Canon.parse("show the protein as cartoon with shadows")
        #expect(st.render() == "show the protein as cartoon with shadows",
                "a decoration was read as a measurement target: \(st.render())")
    }
}
