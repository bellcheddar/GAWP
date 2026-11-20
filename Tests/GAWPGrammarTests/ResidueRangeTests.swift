import Testing
import Foundation
@testable import GAWPGrammar

@Suite("A residue range is a range")
struct ResidueRangeTests {

    /// **`residues 10 to 20` selected residue 10.**
    ///
    /// The bare number made a 10–10 range and stopped, so `to 20` was taken
    /// as the TARGET modifier that `align X to Y` uses. The statement
    /// round-tripped perfectly and selected **one residue where the user
    /// asked for eleven** — a plausible wrong answer about the most ordinary
    /// selection there is. §6's own worked example writes a binding site as
    /// `A/45-49`.
    @Test("the bare form closes its range")
    func bareFormClosesTheRange() throws {
        let s = try Canon.parse("select residues 10 to 20")
        let object = try #require(s.object)
        guard case .noun(let np) = object else {
            Issue.record("not a noun phrase"); return
        }
        let range = try #require(np.filters.first { $0.kind == .range })
        #expect(range.operands == ["10", "20"], "\(range.operands)")
        // And `to 20` is no longer a target modifier.
        #expect(!s.modifiers.contains { $0.kind == .toTarget },
                "`to 20` is still being read as an alignment target")
    }

    /// Both spellings mean the same thing, and canonicalise to one of them —
    /// §6's reason for having a single representation of a range.
    @Test("both spellings canonicalise to one")
    func bothSpellingsAgree() throws {
        let bare = try Canon.parse("select residues 10 to 20")
        let full = try Canon.parse("select residues from 10 to 20")
        #expect(bare.render() == full.render(),
                "\(bare.render()) vs \(full.render())")
        // Idempotent, per task 1.6.
        let once = bare.render()
        #expect(try Canon.parse(once).render() == once, "\(once)")
    }

    /// A single residue is still a single residue: `residue 10` must not
    /// swallow a following word as an upper bound.
    @Test("a lone residue stays alone")
    func loneResidueIsUnchanged() throws {
        let s = try Canon.parse("select residue 10")
        // `#require` proves the object is non-nil; it says NOTHING about the
        // case, so `else { return }` passed silently whenever the parser
        // returned anything other than a noun phrase. The other thirteen
        // `guard case`s in the suite all record an issue — this was the one
        // that did not.
        let object = try #require(s.object)
        guard case .noun(let np) = object else {
            Issue.record("object is \(object), not a noun phrase")
            return
        }
        let range = try #require(np.filters.first { $0.kind == .range })
        #expect(range.operands == ["10", "10"], "\(range.operands)")
    }

    /// **`to` after a residue number can only close a range**, but `to`
    /// elsewhere must still be an alignment target — the whole reason the
    /// bare form was left half-parsed.
    @Test("align still takes a target")
    func alignStillTakesATarget() throws {
        let s = try Canon.parse("align the mutant to wild type")
        #expect(s.modifiers.contains { $0.kind == .toTarget },
                "align lost its target")
    }

    /// And `to` followed by something that is not a number is not a range:
    /// `residues 10 to the end` has no upper bound GAWP can resolve, so the
    /// number must not be consumed.
    @Test("to must be followed by a number to close a range")
    func toNeedsANumber() throws {
        // Parses as residue 10 with whatever follows handled elsewhere, or
        // fails — either is acceptable; silently inventing a bound is not.
        if let s = try? Canon.parse("select residues 10 to the end"),
           case .noun(let np) = s.object,
           let range = np.filters.first(where: { $0.kind == .range }) {
            #expect(range.operands == ["10", "10"], "\(range.operands)")
        }
    }
}
