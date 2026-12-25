import Testing
import Foundation
@testable import GAWPData
@testable import GAWPGrammar

/// **AN ARTICLE MUST NOT TURN A FILTER INTO THE WHOLE STRUCTURE.**
///
/// `select residues with a B-factor above 50` selected every atom of
/// 1ATP — 3,070 of them — while `select residues with B-factor above 50`
/// selected 643. The article made `consumeProperty` return "a" as the
/// property name, the comparator check then failed, and the
/// statement-level `with` clause caught the sentence as a DECORATION. A
/// decoration on `select` narrows nothing and says nothing, so the
/// selection stayed the unfiltered noun.
///
/// **This is a filter failing OPEN.** A reader seeing the whole protein
/// highlighted concludes every residue is above 50.
struct PropertyFilterArticleTests {

    static func fixture(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/\(name).cif"))
    }

    static func count(_ sentence: String, in s: Structure) -> Int {
        guard let st = try? Canon.parse(sentence), let o = st.object,
              let sel = try? SelectionEngine(structure: s).resolve(o)
        else { return -1 }
        return sel.count
    }

    /// **A THRESHOLD PER PROPERTY, and not every property can be used
    /// here.** Occupancy is 1.0 for every atom in 1ATP, so `above 0.5`
    /// is CORRECTLY the whole structure and cannot tell a working filter
    /// from a broken one -- the guard below rejected it, which is the
    /// guard doing its job. B-factor and SASA both narrow on this
    /// fixture, so those are the cases.
    @Test("an article does not widen a property filter",
          arguments: [("B-factor", "50"), ("SASA", "50")])
    func articleKeepsTheFilter(_ property: String, _ cut: String) throws {
        let s = try Self.fixture("1atp")
        let whole = Self.count("select all the atoms", in: s)
        let bare = Self.count(
            "select residues with \(property) above \(cut)", in: s)
        let article = Self.count(
            "select residues with a \(property) above \(cut)", in: s)
        let ran = "`\(property)` does not filter at all even without an"
            + " article (\(bare) of \(whole)), so this test would compare"
            + " two broken answers"
        #expect(bare > 0 && bare < whole, "\(ran)")
        let said = "`with a \(property) above \(cut)` selects \(article)"
            + " and `with \(property) above \(cut)` selects \(bare); the"
            + " whole structure is \(whole)"
        #expect(article == bare, "\(said)")
    }

    /// **THE CONTROL THAT FOUND IT.** An absurd threshold must change the
    /// answer. It did not — `above 10000` returned the same 3,070 as
    /// `above 1.5` — and a number that does not move when its cause moves
    /// is measuring something else.
    @Test("an impossible threshold selects nothing")
    func thresholdMoves() throws {
        let s = try Self.fixture("1atp")
        let high = Self.count(
            "select residues with a B-factor above 10000", in: s)
        let said = "a B-factor above 10000 selected \(high) atoms; no atom"
            + " in any structure has one, so the filter is not being read"
        #expect(high == 0, "\(said)")
    }

    /// `with a label` is a DECORATION and must stay one: the article skip
    /// applies only where a comparator follows the property.
    @Test("a decoration with an article is still a decoration")
    func decorationUnharmed() throws {
        let st = try Canon.parse("show the ligand with a label")
        let kinds = st.modifiers.map { "\($0.kind)" }
        let said = "`with a label` parsed as \(kinds); it is a decoration,"
            + " not a property filter, and the article skip must not have"
            + " taken it"
        #expect(kinds.contains("withDecoration"), "\(said)")
    }
}
