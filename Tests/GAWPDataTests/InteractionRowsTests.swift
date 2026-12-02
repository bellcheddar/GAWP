import Testing
import Foundation
@testable import GAWPData

/// **THE INTERACTIONS THEMSELVES, not only how many there are.**
///
/// Marc, 2026-12-02, specifying the sixth tab of the new margin panel:
/// *"Full PLIP table with interaction types, atoms, distances, etc.; this
/// should be clickable and interactive with the structure"*.
///
/// The geometry has always found the pairs. `Interactions.profile` reduced
/// each kind to a count and a residue list and dropped them, so the panel
/// could say "hydrogen bonds 29" and could not say which atoms, how far
/// apart, or which test produced each one.
///
/// **The number changed too, and that is the point of the first test
/// below.** `contacts` deduplicated by environment atom, so "hydrophobic
/// 13" meant thirteen protein-side atoms had been touched — a different
/// quantity from thirteen interactions, and not what PLIP reports.
@Suite("every interaction is a row, with its atoms and its distance")
struct InteractionRowsTests {

    /// The kinase's ATP against its protein. Built from the component ids
    /// rather than through the grammar, so this suite depends on the
    /// geometry and not on the parser.
    static func kinase() throws -> (Structure, Selection, Selection) {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        let s = try MMCIFReader().read(contentsOf: url)
        var ligand = Selection(universe: s.atomCount)
        var rest = Selection(universe: s.atomCount)
        for a in 0..<s.atomCount {
            let r = s.residues[Int(s.atoms.residueIndex[a])]
            if r.compID == "ATP" { ligand.insert(a) }
            else if s.entities[r.entityID]?.type == .polymer { rest.insert(a) }
        }
        return (s, ligand, rest)
    }

    /// **THE COUNT AND THE ROWS CANNOT DISAGREE.** A panel reporting 13
    /// above a table of 40 rows is the contradiction R2 exists to stop, and
    /// it is what deriving one from the other prevents by construction.
    @Test("a kind's count is the number of rows it carries")
    func countsMatchRows() throws {
        let (s, ligand, rest) = try Self.kinase()
        let kinds = Interactions.profile(s, subject: ligand,
                                         environment: rest)
        try #require(!kinds.isEmpty)
        var checked = 0
        for k in kinds {
            guard let count = k.count, count > 0 else { continue }
            checked += 1
            #expect(k.contacts.count == count,
                    "\(k.name) reports \(count) and carries \(k.contacts.count) row(s)")
        }
        #expect(checked >= 4,
                "only \(checked) kind(s) found anything on 1ATP's ATP, so this proves little")
    }

    /// Every row names atoms that exist, on the right sides, at a distance
    /// inside the criteria the kind states.
    @Test("a row's atoms are real and its distance is inside the cutoff")
    func rowsAreWellFormed() throws {
        let (s, ligand, rest) = try Self.kinase()
        let kinds = Interactions.profile(s, subject: ligand,
                                         environment: rest)
        let limits: [String: Float] = [
            "hydrophobic": Interactions.hydrophobicMax,
            "salt bridges": Interactions.saltBridgeMax,
            "metal coordination": Interactions.metalMax,
            "halogen bonds": Interactions.halogenMax,
        ]
        for k in kinds {
            for row in k.contacts {
                #expect(row.kind == k.name,
                        "a \(k.name) row is labelled \(row.kind)")
                #expect(!row.subjectAtoms.isEmpty
                        && !row.environmentAtoms.isEmpty,
                        "a \(k.name) row names no atoms on one side")
                for a in row.subjectAtoms + row.environmentAtoms {
                    #expect(a >= 0 && a < s.atomCount,
                            "a \(k.name) row names atom \(a) of \(s.atomCount)")
                }
                #expect(row.distance > 0,
                        "a \(k.name) row reports a distance of \(row.distance)")
                if let limit = limits[k.name] {
                    #expect(row.distance <= limit + 0.001,
                            "a \(k.name) row is \(row.distance) Å, past its own \(limit) Å cutoff")
                }
            }
        }
    }

    /// **PLIP'S COLLAPSING RULE, which is why the hydrophobic count is not
    /// the raw pair count.** A leucine lying along a ligand makes a dozen
    /// carbon contacts under 4 Å; PLIP reports the shortest per residue
    /// pair, and a table that listed all twelve would bury every other
    /// interaction under one residue.
    @Test("hydrophobic contacts are one row per residue pair")
    func hydrophobicCollapses() throws {
        let (s, ligand, rest) = try Self.kinase()
        let kinds = Interactions.profile(s, subject: ligand,
                                         environment: rest)
        let phobic = try #require(kinds.first { $0.name == "hydrophobic" })
        try #require(!phobic.contacts.isEmpty,
                     "1ATP's ATP makes no hydrophobic contact, so this proves nothing")
        var seen = Set<String>()
        for row in phobic.contacts {
            let a = s.atoms.residueIndex[row.subjectAtoms[0]]
            let b = s.atoms.residueIndex[row.environmentAtoms[0]]
            let key = "\(a)-\(b)"
            #expect(seen.insert(key).inserted,
                    "residue pair \(key) appears in more than one hydrophobic row")
        }
        // And the row kept is the shortest: re-running the raw search must
        // find nothing closer for a pair than the row reports.
        let raw = Interactions.contacts(
            s, kind: "hydrophobic", subject: ligand, environment: rest,
            within: Interactions.hydrophobicMax,
            subjectAtom: { s.atoms.elementZ[$0] == 6 },
            otherAtom: { s.atoms.elementZ[$0] == 6 })
        #expect(raw.count >= phobic.contacts.count,
                "collapsing produced more rows than the raw search found")
        for row in phobic.contacts {
            let a = s.atoms.residueIndex[row.subjectAtoms[0]]
            let b = s.atoms.residueIndex[row.environmentAtoms[0]]
            let shortest = raw.filter {
                s.atoms.residueIndex[$0.subjectAtoms[0]] == a
                    && s.atoms.residueIndex[$0.environmentAtoms[0]] == b
            }.map(\.distance).min()
            #expect(shortest.map { abs($0 - row.distance) < 0.001 } == true,
                    "the kept row for \(a)-\(b) is \(row.distance) Å, not the shortest")
        }
    }

    /// **A RING IS NOT AN ATOM.** A stack's distance is centroid to
    /// centroid, and a table that mixed that with atom-to-atom distances
    /// without saying so would invite exactly that comparison.
    @Test("a ring interaction carries its whole ring and says what its distance is")
    func ringRowsSayWhatTheyAre() throws {
        let (s, ligand, rest) = try Self.kinase()
        let kinds = Interactions.profile(s, subject: ligand,
                                         environment: rest)
        var checked = 0
        for k in kinds where k.name.hasPrefix("π") {
            for row in k.contacts {
                checked += 1
                #expect(row.detail?.contains("centroid") == true,
                        "a \(k.name) row says `\(row.detail ?? "nothing")` about its distance")
                #expect(row.subjectAtoms.count >= 3
                        || row.environmentAtoms.count >= 3,
                        "a \(k.name) row carries no ring: \(row.subjectAtoms.count) and \(row.environmentAtoms.count) atoms")
            }
        }
        if checked == 0 {
            // Not a failure: 1ATP's ATP may make none. Said rather than
            // passed in silence, because a test that checks nothing and
            // reports success is the shape this project keeps finding.
            #expect(kinds.contains { $0.name.hasPrefix("π") },
                    "no π kind was reported at all")
        }
    }
}
