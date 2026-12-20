import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle
@testable import GAWPData

/// **A MEASUREMENT THAT NAMES NOTHING — Marc, 2026-12-19:** *"Unless an
/// object is specified shouldn't it default to everything? ... a default is
/// better than a refusal, with a note telling the user that a specific
/// object was not named."*
///
/// Two defects met in `show the radius of gyration`. The grammar's
/// show-to-measure rewrite routed only the kinds `Canon.twoSidedMeasure`
/// accepts, so this one fell through to the noun-phrase parse and came back
/// **`show the radius of THE gyration`** — split at `of`, with the tail
/// canonicalised as an object, a figure instruction about a thing called
/// "gyration". And once routed, the dispatch refused it with the catch-all,
/// which blamed the phrasing for needing two selections and advised
/// `between X and Y` — for a quantity that takes one, with advice naming
/// clashes, contacts and hydrogen bonds.
@MainActor
@Suite("A measurement that names nothing measures everything")
struct WholeStructureMeasureTests {

    static func ubiquitin() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// Both standalone kinds, both spellings of the American one.
    @Test("show routes the standalone measures")
    func showRoutes() throws {
        for (said, want) in [
            ("show the radius of gyration", "measure the radius of gyration"),
            ("show the centre of mass", "measure the centre of mass"),
            ("show the center of mass", "measure the centre of mass"),
            ("display the radius of gyration", "measure the radius of gyration"),
        ] {
            let got = try Canon.parse(said).render()
            #expect(got == want, "`\(said)` became `\(got)`, wanted `\(want)`")
        }
    }

    /// **THE DEFECT ITSELF**, pinned by the phrase it produced.
    @Test("the stray article is gone")
    func noStrayArticle() throws {
        let got = try Canon.parse("show the radius of gyration").render()
        #expect(!got.contains("of the gyration"),
                "`\(got)` names a thing called 'gyration'")
    }

    /// **AND A DISTANCE STILL REFUSES.** A distance from everything to
    /// everything is not a smaller version of the right answer; `measure the
    /// distance` must not quietly become a number.
    @Test("a kind that needs operands is not defaulted")
    func distanceIsNotDefaulted() throws {
        let got = try Canon.parse("show the distance").render()
        #expect(!got.hasPrefix("measure"),
                "`\(got)` routed a measurement that needs two operands")
        let s = try Self.ubiquitin()
        let st = try Canon.parse("measure the distance")
        let r = LoadDefaults.evaluate(st, in: s, antecedent: nil)
        #expect(r == nil, "a distance with no operands produced a result")
    }

    /// The number, and the note that says what it was measured over.
    @Test("the default measures, and says it defaulted")
    func defaultMeasuresAndSaysSo() throws {
        let s = try Self.ubiquitin()
        let st = try Canon.parse("measure the radius of gyration")
        let r = LoadDefaults.evaluate(st, in: s, antecedent: nil)
        #expect(r != nil, "the radius of gyration did not resolve at all")
        guard let r else { return }
        #expect(r.value != nil, "no number")
        #expect(r.criteria.contains("no object was named"),
                "the criteria do not say it defaulted: `\(r.criteria)`")
        #expect(r.criteria.contains("mass-weighted"),
                "the note replaced the terms: `\(r.criteria)`")
    }

    /// **THE POSITIVE CONTROL.** A default that silently measured the same
    /// atoms as `of the protein` would pass every check above. 1UBQ carries
    /// 58 waters, so every atom loaded is a WIDER set than the protein and
    /// the two numbers must differ.
    @Test("defaulting to everything is wider than the protein")
    func everythingIsWiderThanTheProtein() throws {
        let s = try Self.ubiquitin()
        let all = LoadDefaults.evaluate(
            try Canon.parse("measure the radius of gyration"),
            in: s, antecedent: nil)
        let prot = LoadDefaults.evaluate(
            try Canon.parse("measure the radius of gyration of the protein"),
            in: s, antecedent: nil)
        guard let a = all?.value, let p = prot?.value else {
            Issue.record("one of the two did not resolve"); return
        }
        #expect(a != p,
                "both measured \(a) Å; the default is not wider")
        #expect(a > p,
                "all atoms \(a) Å should exceed protein \(p) Å")
        #expect(prot?.criteria.contains("no object was named") == false,
                "the named form claims it defaulted: `\(prot?.criteria ?? "")`")
    }

    /// The centre of mass takes the same route and must carry the same note.
    @Test("the centre of mass defaults too")
    func centreOfMassDefaults() throws {
        let s = try Self.ubiquitin()
        let r = LoadDefaults.evaluate(
            try Canon.parse("measure the centre of mass"),
            in: s, antecedent: nil)
        #expect(r != nil, "the centre of mass did not resolve")
        #expect(r?.criteria.contains("no object was named") == true,
                "no note: `\(r?.criteria ?? "")`")
    }
}
