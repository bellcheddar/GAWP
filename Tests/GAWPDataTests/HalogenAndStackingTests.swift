import Testing
import Foundation
@testable import GAWPData

/// **THE TWO KINDS THAT HAD ONLY EVER RETURNED ZERO.**
///
/// On 2026-12-16 every interaction kind was re-measured on 1ATP and four
/// came back 0. Two of those found controls at once — metal coordination
/// against the metals rather than the ligand, π-cation from a manganese
/// over a ring. These two did not, and a kind that has only ever returned
/// zero is indistinguishable from a kind that is not wired.
@Suite("π-stacking and halogen bonds, proved rather than assumed")
struct HalogenAndStackingTests {
    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        // `synth-halogen` lives in `fixtures/synthetic/`, not `fixtures/cif/`:
        // the app lists everything in the latter as a sample a user picks
        // from, and the App Store description states that count. A two-residue
        // test fixture does not belong in a shipped menu.
        let dir = name.hasPrefix("synth-halogen") ? "synthetic" : "cif"
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(dir)/\(name).cif"))
    }

    /// Everything in a structure, as one selection.
    static func all(_ s: Structure) -> Selection {
        var sel = Selection(universe: s.atomCount)
        for a in 0..<s.atomCount { sel.insert(a) }
        return sel
    }

    static func byChain(_ s: Structure, _ id: String) -> Selection {
        var sel = Selection(universe: s.atomCount)
        for a in 0..<s.atomCount {
            let r = s.residues[Int(s.atoms.residueIndex[a])]
            if s.chains[r.chainIndex].authAsymID == id { sel.insert(a) }
        }
        return sel
    }

    static func byComp(_ s: Structure, _ comp: String) -> Selection {
        var sel = Selection(universe: s.atomCount)
        for a in 0..<s.atomCount {
            if s.residues[Int(s.atoms.residueIndex[a])].compID == comp {
                sel.insert(a)
            }
        }
        return sel
    }

    /// **A NUCLEIC ACID STACKS BY CONSTRUCTION**, which is why the control
    /// is 1BNA and not a protein: the Drew–Dickerson dodecamer's bases sit
    /// 3.4 Å apart down each strand, and if the detector cannot see those
    /// it cannot see any.
    ///
    /// The negative is in the same structure and is chemistry, not a
    /// different file: B-DNA stacks WITHIN a strand, so A against B is 0.
    /// A rule that answered "stacking" to any two nearby rings would score
    /// the base pairs across the helix and fail this.
    @Test("stacking is found down a strand and not across the helix")
    func stackingInDNA() throws {
        let s = try Self.structure("1bna")
        let whole = Self.all(s)
        let within = try #require(Measure.interaction(
            s, named: .piStacking, between: whole, and: whole))
        #expect(within.pairs.count >= 40, "\(within.report)")
        let a = Self.byChain(s, "A"), b = Self.byChain(s, "B")
        try #require(a.count > 100 && b.count > 100,
                     "1BNA's strands are \(a.count) and \(b.count) atoms")
        let across = try #require(Measure.interaction(
            s, named: .piStacking, between: a, and: b))
        #expect(across.pairs.isEmpty, "\(across.report)")
    }

    /// tRNA, as a second structure rather than a second query on the first.
    @Test("stacking is found in tRNA too")
    func stackingInRNA() throws {
        let s = try Self.structure("1ehz")
        let whole = Self.all(s)
        let r = try #require(Measure.interaction(
            s, named: .piStacking, between: whole, and: whole))
        #expect(r.pairs.count >= 100, "\(r.report)")
    }

    /// **A FREE CHLORIDE IS NOT A HALOGEN BOND, and it was counted as one.**
    ///
    /// A σ-hole is the positive cap a covalent bond leaves on a halogen's
    /// far side. An unbonded chloride has no bond and no cap — it is an
    /// anion, which near an N or O is the opposite interaction with the
    /// charge the other way round. 3ERD holds one, and the distance-only
    /// rule reported `1 halogen bonds` for it with the criteria attached,
    /// which is what made it convincing.
    @Test("3ERD's chloride ion is not a halogen bond")
    func freeChlorideIsNotABond() throws {
        let s = try Self.structure("3erd")
        let cl = Self.byComp(s, "CL")
        try #require(cl.count == 1, "3ERD's chloride is \(cl.count) atom(s)")
        var protein = Selection(universe: s.atomCount)
        for a in 0..<s.atomCount {
            let r = s.residues[Int(s.atoms.residueIndex[a])]
            if s.entities[r.entityID]?.type == .polymer { protein.insert(a) }
        }
        let r = try #require(Measure.interaction(
            s, named: .halogenBonds, between: cl, and: protein))
        #expect(r.pairs.isEmpty, "\(r.report)")
        // NON-VACUOUS: the chloride really is close enough to have passed
        // the distance test, so this is the bonded-to-carbon rule firing
        // and not the ion being far from everything.
        let near = try #require(Measure.contacts(s, between: cl,
                                                 and: protein).pairs.count)
        #expect(near > 0, "3ERD's chloride touches nothing — \(near)")
    }

    /// The positive control the correction needed, and the reason
    /// `fixtures/cif/synth-halogen.cif` exists: no committed structure can
    /// produce a halogen bond, and R7 forbids fetching one. A rule that
    /// only ever removes results is as untested as one that only ever
    /// returns zero.
    @Test("a C–Cl pointed at a carbonyl IS a halogen bond")
    func bondedChlorineIsABond() throws {
        let s = try Self.structure("synth-halogen")
        let lig = Self.byComp(s, "LIG")
        let ala = Self.byComp(s, "ALA")
        try #require(lig.count == 3 && ala.count == 10,
                     "the fixture is \(lig.count) and \(ala.count) atoms")
        let r = try #require(Measure.interaction(
            s, named: .halogenBonds, between: lig, and: ala))
        #expect(r.pairs.count == 1, "\(r.report)")
        // The distance is the geometry the script authored, so a fixture
        // edited without reading it fails here rather than silently
        // measuring something else.
        let d = try #require(r.pairs.first?.value)
        #expect(abs(d - 3.10) < 0.02, "CL···O is \(d) Å, authored as 3.10")
    }
}
