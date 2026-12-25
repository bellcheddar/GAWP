import Testing
import Foundation
@testable import GAWPData
@testable import GAWPGrammar
@testable import GAWPStyle

/// **THE OTHER THREE KEYS — chemistry, secondary structure and
/// hydrophobicity — 2026-12-25.**
///
/// Marc asked for *"all legends (motifs, domains, hydrophobicity, etc
/// etc.)"* to act on the structure. Motifs, domains and chains landed
/// first; these are the rest.
///
/// Hydrophobicity is the one that needed work rather than wiring. Its
/// rows are Kyte–Doolittle BANDS, so the only honest phrase for a row is
/// the band, and the band needed a property the engine did not have and a
/// spelling the parser mis-read.
struct LegendBandTests {

    static func fixture(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/\(name).cif"))
    }

    static func atoms(_ phrase: String, in s: Structure) -> Set<Int> {
        guard let st = try? Canon.parse("select \(phrase)"),
              let o = st.object,
              let sel = try? SelectionEngine(structure: s).resolve(o)
        else { return [] }
        return Set(sel.atomIndices)
    }

    @Test("every chemistry row selects residues")
    func chemistryRows() throws {
        let s = try Self.fixture("1atp")
        let legend = ColourScheme.chemistryLegend()
        var dead: [String] = []
        var withPhrase = 0
        for e in legend.entries {
            guard let p = e.selection else { continue }
            withPhrase += 1
            if Self.atoms(p, in: s).isEmpty { dead.append("\(e.label) → \(p)") }
        }
        let none = "no chemistry row carries a phrase"
        #expect(withPhrase >= 5, "\(none)")
        let said = "\(dead.count) chemistry rows select nothing:"
            + " \(dead.joined(separator: ", "))"
        #expect(dead.isEmpty, "\(said)")
        // `other` is the class a residue falls into by not being in the
        // others, and GAWP has no noun for it. It must carry NO phrase
        // rather than a phrase that selects nothing.
        let other = legend.entries.first { $0.label == "other" }
        let saidOther = "the `other` row carries"
            + " \(other?.selection ?? "nil"); it has no noun in the"
            + " language and must offer no gesture"
        #expect(other?.selection == nil, "\(saidOther)")
    }

    @Test("every secondary-structure row selects residues")
    func secondaryRows() throws {
        let s = try Self.fixture("1atp")
        var dead: [String] = []
        for e in ColourScheme.secondaryStructureLegend().entries {
            guard let p = e.selection else { continue }
            if Self.atoms(p, in: s).isEmpty { dead.append("\(e.label) → \(p)") }
        }
        let said = "\(dead.count) secondary-structure rows select nothing:"
            + " \(dead.joined(separator: ", "))"
        #expect(dead.isEmpty, "\(said)")
    }

    /// **THE BANDS MUST BE DISJOINT, AND NEITHER MAY BE EVERYTHING.**
    ///
    /// This is the check that proves the row means its own cut-off. A row
    /// given the CHEMISTRY class instead would still be non-empty and
    /// would still look fine here — so the test compares the two bands
    /// against each other and against the whole structure, which only a
    /// real threshold can satisfy.
    @Test("the hydrophobicity bands are real and disjoint")
    func hydrophobicityBands() throws {
        let s = try Self.fixture("1atp")
        let legend = ColourScheme.hydrophobicityLegend()
        let greasyRow = legend.entries.first { $0.label.hasPrefix("greasy") }
        let polarRow = legend.entries.first { $0.label.hasPrefix("polar") }
        let neutralRow = legend.entries.first { $0.label == "neutral" }

        // **THE NEUTRAL ROW HAS A PHRASE NOW.** It is the band BETWEEN
        // the two cuts; this morning the language could not say that and
        // the row carried nothing. `between <lo> and <hi>` was added the
        // same day -- for the B-factor key, whose rows have the same
        // shape -- and this was the first row it revived. It must select
        // SOMETHING and not everything, which is what the band checks
        // below already assert for its two neighbours.
        let saidNeutral = "the neutral row carries"
            + " \(neutralRow?.selection ?? "nil")"
        #expect(neutralRow?.selection != nil, "\(saidNeutral)")
        if let np = neutralRow?.selection {
            let mid = Self.atoms(np, in: s)
            let all = Self.atoms("all the atoms", in: s)
            let saidMid = "the neutral band selects \(mid.count) of"
                + " \(all.count) atoms"
            #expect(!mid.isEmpty && mid.count < all.count, "\(saidMid)")
        }

        guard let gp = greasyRow?.selection, let pp = polarRow?.selection
        else {
            let gone = "the greasy or polar row carries no phrase"
            Issue.record("\(gone)")
            return
        }
        let whole = Self.atoms("all the atoms", in: s)
        let greasy = Self.atoms(gp, in: s)
        let polar = Self.atoms(pp, in: s)

        let saidEmpty = "greasy selects \(greasy.count), polar"
            + " \(polar.count); neither may be empty"
        #expect(!greasy.isEmpty && !polar.isEmpty, "\(saidEmpty)")

        let saidWhole = "greasy selects \(greasy.count) of"
            + " \(whole.count) atoms and polar \(polar.count); a band that"
            + " is the whole structure is a filter that failed open"
        #expect(greasy.count < whole.count && polar.count < whole.count,
                "\(saidWhole)")

        let overlap = greasy.intersection(polar)
        let saidOverlap = "\(overlap.count) atoms are in BOTH the greasy"
            + " and polar bands; the cuts are +1.5 and -1.5, so no residue"
            + " can be in both and the rows are not reading the threshold"
        #expect(overlap.isEmpty, "\(saidOverlap)")
    }

    /// **A RESIDUE OFF THE KYTE–DOOLITTLE SCALE IS IN NEITHER BAND.**
    ///
    /// Defaulting a missing value to zero would put every ligand,
    /// nucleotide, ion and water in the middle of the scale. 1ATP carries
    /// ATP, a manganese pair and waters, so the question is live.
    @Test("off-scale residues are in neither band")
    func offScaleExcluded() throws {
        let s = try Self.fixture("1atp")
        let greasy = Self.atoms(
            "residues with a hydrophobicity above 1.5", in: s)
        let polar = Self.atoms(
            "residues with a hydrophobicity below -1.5", in: s)
        var offScale = 0, caught = 0
        for i in 0..<s.atomCount {
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, r < s.residues.count,
                  Hydrophobicity.kyteDoolittle[s.residues[r].compID] == nil
            else { continue }
            offScale += 1
            if greasy.contains(i) || polar.contains(i) { caught += 1 }
        }
        let none = "1ATP has no off-scale atoms, so this test would pass"
            + " on any behaviour at all"
        #expect(offScale > 0, "\(none)")
        let said = "\(caught) of \(offScale) atoms with no Kyte–Doolittle"
            + " value were selected by a band; a missing value is being"
            + " treated as a number"
        #expect(caught == 0, "\(said)")
    }
}
