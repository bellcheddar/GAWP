import Testing
import Foundation
@testable import GAWPData
import GAWPGrammar

/// **THE TWO SCOPE RULINGS OF 2026-12-18**, which closed the same asymmetry
/// from two ends.
///
/// Ten of the entities accepted `in chain X` and `of <structure>`. The two
/// DERIVED ones — `the pocket` and `the interface`, computed from the
/// structure rather than read out of it — accepted neither, and neither did
/// a bare component code:
///
///     colour the pocket of 1ubq in red          error: found "of"
///     show the interface in chain A as surface  error: found "in"
///     show CAU of 2rh1 as sticks                error: found "of"
///     show the ligand of 2rh1 as sticks         (fine, always was)
///
/// Marc ruled `compute-then-filter` on the first and `literal-filters` on
/// the second. Both were language decisions rather than repairs: the first
/// was blocked by §6 — a frozen pocket under a filter had no defined
/// meaning — and the second by §5's own production, `noun-phrase := [count]
/// entity list? filter*`, which attaches filters to noun phrases and makes
/// no provision for a name.
///
/// **THE ORDER IS THE RULING, so the order is what is tested.** `the pocket
/// in chain E` is the pocket DETECTED on the whole structure and then
/// narrowed, not a pocket detected inside one chain — those are different
/// answers on a real structure, and `pocketIsComputedWholeThenNarrowed`
/// holds the difference.
@Suite("a derived entity and a bare name both take a scope")
struct ScopedSelectionTests {

    private func cif(_ name: String) throws -> Structure {
        try StructureFile.read(contentsOf: URL(fileURLWithPath:
            FileManager.default.currentDirectoryPath + "/fixtures/"
            + fixtureSubdirectory(name) + "/" + name))
    }

    private func select(_ sentence: String, _ s: Structure,
                        named: String? = nil) throws -> Selection {
        let st = try Canon.parse(sentence)
        let engine = SelectionEngine(structure: s, selfName: named)
        return try engine.resolve(st.object!)
    }

    /// The four sentences the decision sheet quoted, and what they now say.
    @Test("the sentences that were syntax errors now canonicalise")
    func theyParse() throws {
        let pairs = [
            ("colour the pocket of 1ubq in red", "colour the pocket of 1ubq in red"),
            ("show the interface in chain A as surface",
             "show the interface in chain A as surface"),
            ("show CAU of 2rh1 as sticks", "show CAU of 2rh1 as sticks"),
            ("show the ligand of 2rh1 as sticks", "show the ligand of 2rh1 as sticks"),
            ("select the active site in chain E", "select the pocket in chain E"),
        ]
        for (typed, expected) in pairs {
            let out = try Canon.parse(typed).render()
            #expect(out == expected,
                    "`\(typed)` canonicalised to `\(out)`, not `\(expected)`")
        }
    }

    /// **A SCOPED POCKET IS A SUBSET OF THE WHOLE ONE.** That is what
    /// `compute, then filter` means, and the other reading — restrict the
    /// detector's input — would not guarantee it.
    @Test("the pocket is computed whole and then narrowed")
    func pocketIsComputedWholeThenNarrowed() throws {
        let s = try cif("1atp.cif")
        let whole = try select("select the pocket", s)
        try #require(whole.count > 0,
                     "1ATP's pocket is empty: this test asserted NOTHING")
        let chainE = try select("select chain E", s)
        try #require(chainE.count > 0, "1ATP has no chain E")

        let scoped = try select("select the pocket in chain E", s)
        #expect(scoped.count > 0,
                "the pocket of 1ATP lies in chain E and the scoped form selected nothing")
        #expect(scoped == whole.intersection(chainE),
                "`the pocket in chain E` should be the pocket narrowed to chain E — it has \(scoped.count) atoms and the intersection has \(whole.intersection(chainE).count)")
        #expect(scoped.count <= whole.count,
                "a scoped pocket cannot be larger than the pocket: \(scoped.count) against \(whole.count)")
    }

    /// The same, for the other derived entity, and on a structure that has
    /// an interface to narrow.
    @Test("the interface takes a chain scope")
    func interfaceTakesAScope() throws {
        let s = try cif("1hho.cif")
        let whole = try select("select the interface", s)
        try #require(whole.count > 0,
                     "1HHO has no interface: this test asserted NOTHING")
        let chainA = try select("select chain A", s)
        let scoped = try select("select the interface in chain A", s)
        #expect(scoped == whole.intersection(chainA),
                "`the interface in chain A` has \(scoped.count) atoms and the intersection has \(whole.intersection(chainA).count)")
        #expect(scoped.count < whole.count,
                "an interface spans at least two chains, so one chain's share should be smaller than all of it: \(scoped.count) against \(whole.count)")
    }

    /// **A BARE COMPONENT CODE, WITH ITS SCOPE.** The sentence from the
    /// decision sheet, resolved rather than merely parsed.
    @Test("a bare name takes a scope")
    func literalTakesAScope() throws {
        let s = try cif("2rh1.cif")
        let bare = try select("select CAU", s, named: "2rh1")
        try #require(bare.count > 0,
                     "2RH1 carries CAU and the bare name selected nothing")
        let scoped = try select("select CAU of 2rh1", s, named: "2rh1")
        #expect(scoped == bare,
                "naming the structure the atoms are in should change nothing: \(scoped.count) atoms against \(bare.count)")
    }

    /// **AND THE FILTERS THAT ARE NOT SCOPES STILL ARE NOT.** `in` before a
    /// colour is a modifier and `from` before a direction is a direction;
    /// `parseFilters` declines both, and the literal path uses that same
    /// function rather than a narrower copy of it — which is the whole
    /// reason it is safe to let a name take filters at all.
    @Test("a colour after a name is still a colour")
    func colourIsNotAScope() throws {
        let pairs = [
            ("colour my pocket in red", "colour my pocket in red"),
            ("colour the rim in pale blue", "colour the rim in pale blue"),
            ("look at CAU from the front", "look at CAU from the front"),
        ]
        for (typed, expected) in pairs {
            let out = try Canon.parse(typed).render()
            #expect(out == expected,
                    "`\(typed)` canonicalised to `\(out)`, not `\(expected)` — a filter claimed a word that is not one")
        }
    }

    /// **THE FREEZE FOLLOWS THE SCOPE, which is the defect this ruling could
    /// have introduced.**
    ///
    /// §6 records what a vague term resolved to. `frozenPocket` read the
    /// WHOLE lining, which was exactly right while the pocket could take no
    /// filter — and the moment it could, a scoped statement would have been
    /// recorded as the unscoped set: a figure drawn on one chain and a
    /// frozen binding naming both, so replay would change the picture.
    @Test("a scoped pocket freezes the atoms it actually selected")
    func freezeFollowsTheScope() throws {
        let s = try cif("1atp.cif")
        let engine = SelectionEngine(structure: s)
        let whole = engine.frozenPocket(of: try Canon.parse("colour the pocket in red"))
        let scoped = engine.frozenPocket(
            of: try Canon.parse("colour the pocket in chain E in red"))
        try #require(whole != nil && scoped != nil,
                     "1ATP should freeze a pocket both ways; it froze whole=\(whole == nil ? "nil" : "a record") scoped=\(scoped == nil ? "nil" : "a record")")
        #expect(whole != scoped,
                "the scoped and unscoped pockets of 1ATP recorded the same residues, so the freeze is not reading the filter: \(scoped ?? "")")
    }
}
