import Testing
import Foundation
@testable import GAWPData
@testable import GAWPGrammar
@testable import GAWPStyle

/// **THE TEST THE DOMAIN LEGEND ROWS SHIPPED WITHOUT — 2026-12-25.**
///
/// Build 93 gave every legend row a selection phrase. The motif rows and
/// the chain rows got tests; the DOMAIN rows got none, and they shipped as
/// dead controls — clicking one wrote `select the <domain>`, and nothing
/// in `SelectionEngine` could resolve it, because `assignedMotifs` is
/// `motifs` merged with `sites` and a domain is in neither.
///
/// So the row wrote a correct-looking sentence that selected nothing, in
/// two shipped builds. The lesson is the one already in my notes and
/// ignored here: a feature wired on one path and not the others.
struct LegendDomainRowTests {

    /// A structure carrying a domain the way the app carries one: a named
    /// span of real residues, with a source beside it. Built from the
    /// fixture rather than fetched — `R7` forbids a network in a test, and
    /// the point here is the SELECTION path, not the download.
    static func withDomain() throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        var s = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1atp.cif"))
        let chain = s.residues.first?.chainIndex
        var inChain: [Int] = []
        for (i, r) in s.residues.enumerated() where r.chainIndex == chain {
            inChain.append(i)
        }
        // Over the middle, so residues lie outside it on both sides and a
        // selection that returns EVERYTHING is distinguishable from one
        // that returns the domain.
        let span = inChain[(inChain.count / 10)...(inChain.count * 9 / 10)]
        var domains: [Int: String] = [:]
        for i in span { domains[i] = "Protein kinase domain" }
        s.domains = domains
        s.domainSource = "Pfam"
        return s
    }

    /// **THREE OUTCOMES, NOT TWO.** A helper returning an empty set for
    /// "did not parse", "threw while resolving" and "parsed and matched
    /// nothing" is one message for three defects — the mistake that cost
    /// a round earlier today on the legend click test. Each is named.
    enum Outcome: Equatable {
        case unparsed(String)  // parse threw, or no object
        case refused(String)
        case atoms(Set<Int>)

        var count: Int { if case .atoms(let a) = self { return a.count }
                         return 0 }
        var said: String {
            switch self {
            case .unparsed(let p): return "DID NOT PARSE -- \(p)"
            case .refused(let why): return "REFUSED: \(why)"
            case .atoms(let a): return "\(a.count) atoms"
            }
        }
    }

    static func select(_ phrase: String, in s: Structure) -> Outcome {
        let st: Statement
        do { st = try Canon.parse("select \(phrase)") }
        catch { return .unparsed("threw: \(error)") }
        guard let o = st.object else {
            return .unparsed("parsed, but the statement has NO OBJECT")
        }
        do {
            return .atoms(Set(try SelectionEngine(structure: s)
                                  .resolve(o).atomIndices))
        } catch {
            return .refused("\(error)")
        }
    }

    static func atoms(_ phrase: String, in s: Structure) -> Set<Int> {
        if case .atoms(let a) = select(phrase, in: s) { return a }
        return []
    }

    @Test("every domain legend row selects its own domain")
    func domainRowsSelect() throws {
        let s = try Self.withDomain()
        guard let legend = ColourScheme.domainLegend(s) else {
            Issue.record("1ATP with a domain assigned produced no domain legend")
            return
        }
        let whole = Self.atoms("all the atoms", in: s)
        var dead: [String] = []
        var wide: [String] = []
        var rows = 0
        for e in legend.entries {
            guard let p = e.selection else { continue }
            rows += 1
            let hit = Self.atoms(p, in: s)
            if hit.isEmpty { dead.append("\(e.label) → \(p)") }
            // **AND NOT THE WHOLE STRUCTURE.** A filter that fails open is
            // the defect found earlier today: the row would look alive and
            // select everything.
            else if hit.count == whole.count { wide.append("\(e.label)") }
        }
        let none = "the domain legend offered no row with a phrase"
        #expect(rows > 0, "\(none)")
        let saidDead = "\(dead.count) domain row(s) select NOTHING:"
            + " \(dead.joined(separator: ", ")); the row is a dead control"
        #expect(dead.isEmpty, "\(saidDead)")
        let saidWide = "\(wide.count) domain row(s) select the whole"
            + " structure (\(whole.count) atoms): \(wide.joined(separator: ", "))"
        #expect(wide.isEmpty, "\(saidWide)")
    }

    /// **THE POSITIVE CONTROL.** Without this the test above passes on a
    /// structure that has no domains, because a legend with no rows has no
    /// dead rows.
    @Test("the domain actually bounds the selection")
    func domainIsBounded() throws {
        let s = try Self.withDomain()
        // **THE ROW'S OWN PHRASE, not one written here.** A test that
        // names the sentence itself passes while the shipped row writes a
        // different one -- which is how the dead rows survived two
        // builds. Taking it from the legend means this test breaks if the
        // row changes to something that does not work.
        guard let phrase = ColourScheme.domainLegend(s)?
                  .entries.compactMap({ $0.selection }).first else {
            Issue.record("the domain legend offered no phrase to test")
            return
        }
        let outcome = Self.select(phrase, in: s)
        let hit = Self.atoms(phrase, in: s)
        let whole = Self.atoms("all the atoms", in: s)
        let said = "`\(phrase)` -> \(outcome.said);"
            + " the structure has \(whole.count) atoms"
        #expect(!hit.isEmpty, "\(said)")
        #expect(hit.count < whole.count, "\(said) — it is not bounded")
        // Every atom it returns must belong to a residue the domain names.
        var stray = 0
        for a in hit {
            let r = Int(s.atoms.residueIndex[a])
            if s.domains?[r] == nil { stray += 1 }
        }
        let saidStray = "\(stray) selected atoms belong to residues outside"
            + " the domain"
        #expect(stray == 0, "\(saidStray)")
    }
}
