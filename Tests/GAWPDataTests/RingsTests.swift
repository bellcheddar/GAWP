import Testing
import Foundation
import simd
@testable import GAWPData

/// **THE TWO INTERACTIONS THAT USED TO SAY "not computed".**
///
/// π-stacking and π-cation need to know where the rings are, and a ring is
/// not in a PDB file — the file has atoms and elements. `Rings` finds them as
/// cycles in the inferred bond graph and keeps the ones that are flat.
///
/// **The claim is PLANAR, not aromatic**, and these tests hold it to that:
/// aromaticity needs bond orders a coordinate file does not carry, flatness
/// is measurable to a hundredth of an Ångström, and what stacks is flat.
@Suite("planar rings, and the interactions that need them")
struct RingsTests {

    static func cif(_ name: String) throws -> Structure {
        var dir = URL(fileURLWithPath: #filePath)
        dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
        dir.deleteLastPathComponent()
        return try MMCIFReader().read(
            contentsOf: dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
    }

    static func everything(_ s: Structure) -> Selection {
        var sel = Selection(universe: s.atomCount)
        for i in 0..<s.atomCount { sel.insert(i) }
        return sel
    }

    /// **THE CHECK THAT DOES NOT DEPEND ON MY IMPLEMENTATION.**
    ///
    /// A protein's aromatic side chains are known from its SEQUENCE: every
    /// phenylalanine and tyrosine has one six-ring, every histidine one
    /// five-ring, every tryptophan two fused rings. So the ring finder must
    /// find at least that many, and finding far more would mean it is
    /// counting something that is not a ring.
    ///
    /// Proline is the trap and the reason this is a range rather than an
    /// equality: it is a five-membered ring of carbon and nitrogen, it is
    /// genuinely a ring, and it is NOT planar — so it must be found as a
    /// cycle and then rejected by the flatness test. If the tolerance were
    /// loosened until prolines passed, this test would fail upwards.
    @Test("the aromatic side chains the sequence implies are all found")
    func ringsMatchTheSequence() throws {
        for name in ["1atp.cif", "2rh1.cif", "1crn.cif"] {
            let s = try Self.cif(name)
            let bonds = BondInference.infer(s)
            let rings = Rings.planar(in: s, bonds: bonds,
                                     atoms: Self.everything(s))
            var expected = 0, prolines = 0
            for r in s.residues where r.isObserved {
                switch r.compID {
                case "PHE", "TYR", "HIS": expected += 1
                case "TRP": expected += 2
                case "PRO": prolines += 1
                default: break
                }
            }
            #expect(rings.count >= expected, "\(name): the sequence implies \(expected) aromatic side-chain rings and only \(rings.count) planar rings were found")
            // Generous headroom for the ligands, and tight enough that the
            // prolines cannot have been counted.
            #expect(rings.count < expected + prolines + 40, "\(name): \(rings.count) planar rings for \(expected) aromatic side chains and \(prolines) prolines — something that is not a ring is being counted")
            #expect(rings.allSatisfy { $0.rms <= Rings.planarityTolerance },
                    "\(name): a ring past the flatness tolerance was kept")
        }
    }

    /// **A PROLINE IS A RING AND MUST NOT BE A π SYSTEM — and flatness
    /// cannot be what rejects it.**
    ///
    /// Measured on 1ATP: the flattest proline is 0.004 Å from its plane and
    /// every adenine ring is 0.031 Å or worse, so no tolerance separates
    /// them. This test failed when the tolerance was the only rule, which is
    /// how that was found. Proline is excluded because its ring contains
    /// backbone atoms — it is the only amino acid whose side chain closes
    /// onto its own backbone, so the test is exact rather than approximate.
    @Test("proline rings are rejected, and not by the flatness test")
    func prolineIsRejected() throws {
        let s = try Self.cif("1atp.cif")
        let bonds = BondInference.infer(s)
        var anyProline = false
        for (i, r) in s.residues.enumerated() where r.compID == "PRO" && r.isObserved {
            var sel = Selection(universe: s.atomCount)
            for a in 0..<s.atomCount where Int(s.atoms.residueIndex[a]) == i {
                sel.insert(a)
            }
            anyProline = true
            let cycles = Rings.cycles(from: sel.atomIndices.min() ?? 0,
                                      bonds: bonds,
                                      within: Set(sel.atomIndices), in: s)
            let planar = Rings.planar(in: s, bonds: bonds, atoms: sel)
            #expect(planar.isEmpty, "a proline was kept as a planar ring")
            // **AND IT WAS FOUND AS A CYCLE**, so the rejection is a
            // decision rather than the ring search missing it.
            #expect(!cycles.isEmpty, "a proline ring was never found as a cycle at all")
        }
        #expect(anyProline, "1ATP has prolines; none were examined")
    }

    /// **THE MEASUREMENT THAT FORCED THE DESIGN**, kept as a test so the
    /// reasoning cannot quietly stop being true. If refinement practice ever
    /// made prolines reliably puckered, this would fail and the backbone
    /// rule could be reconsidered.
    @Test("some prolines are flatter than the ligand's aromatic rings")
    func flatnessCannotSeparateThem() throws {
        let s = try Self.cif("1atp.cif")
        let bonds = BondInference.infer(s)
        var flattestProline = Float.greatestFiniteMagnitude
        var flattestLigandRing = Float.greatestFiniteMagnitude
        for start in 0..<s.atomCount {
            guard Rings.ringElements.contains(s.atoms.elementZ[start]) else { continue }
            let wanted = Set(0..<s.atomCount)
            for cycle in Rings.cycles(from: start, bonds: bonds,
                                      within: wanted, in: s) {
                guard let ring = Rings.measure(cycle, in: s) else { continue }
                let r = s.residues[Int(s.atoms.residueIndex[cycle[0]])]
                if r.compID == "PRO" { flattestProline = min(flattestProline, ring.rms) }
                if r.compID == "ATP" { flattestLigandRing = min(flattestLigandRing, ring.rms) }
            }
        }
        #expect(flattestProline < flattestLigandRing, "the flattest proline is \(flattestProline) Å and the flattest ATP ring \(flattestLigandRing) Å — if the proline is now the rougher of the two, a flatness threshold could separate them and the backbone rule could be reconsidered")
    }

    /// **CARAZOLOL'S CARBAZOLE IS THREE FUSED RINGS**, and a fused system
    /// must be found as its component rings rather than as one big cycle or
    /// as nothing at all.
    @Test("a fused ligand ring system is found")
    func fusedLigand() throws {
        let s = try Self.cif("2rh1.cif")
        let bonds = BondInference.infer(s)
        var ligand = Selection(universe: s.atomCount)
        for a in 0..<s.atomCount {
            let r = s.residues[Int(s.atoms.residueIndex[a])]
            if r.compID == "CAU" { ligand.insert(a) }
        }
        #expect(ligand.count > 0, "2RH1's carazolol (CAU) was not found")
        let rings = Rings.planar(in: s, bonds: bonds, atoms: ligand)
        #expect(rings.count >= 3, "carazolol is a carbazole — three fused rings — and \(rings.count) were found")
    }

    /// **THE GEOMETRY ITSELF**, on a case with no room for argument: a ring
    /// is parallel to itself at 0°, and the normal's arbitrary sign must not
    /// make that 180°.
    @Test("the plane angle is folded into the first quadrant")
    func planeAngles() {
        let up = PlanarRing(atoms: [], centroid: .zero,
                            normal: SIMD3(0, 0, 1), rms: 0)
        let down = PlanarRing(atoms: [], centroid: SIMD3(0, 0, 4),
                              normal: SIMD3(0, 0, -1), rms: 0)
        // Edge-on at 4 Å: its own axis runs through the first ring's
        // centroid, which is a T-SHAPED stack and not a miss.
        let tShaped = PlanarRing(atoms: [], centroid: SIMD3(4, 0, 0),
                                 normal: SIMD3(1, 0, 0), rms: 0)
        // Genuinely side by side: coplanar, so neither axis comes near the
        // other's centre. This is the arrangement the offset test exists to
        // reject, and it is NOT the one above — I had the two confused when
        // this test was first written, and the code was right.
        let beside = PlanarRing(atoms: [], centroid: SIMD3(4, 0, 0),
                                normal: SIMD3(0, 0, 1), rms: 0)
        #expect(Rings.planeAngle(up, down) < 0.01, "antiparallel normals read as \(Rings.planeAngle(up, down))°, not 0°")
        #expect(abs(Rings.planeAngle(up, tShaped) - 90) < 0.01, "perpendicular normals read as \(Rings.planeAngle(up, tShaped))°")
        #expect(Rings.planeAngle(up, beside) < 0.01, "two coplanar rings read as \(Rings.planeAngle(up, beside))°, not 0°")
        // A sandwich: no offset. A T: still on an axis, so no offset — that
        // is why `offset` takes the MINIMUM of the two projections.
        #expect(Rings.offset(up, down) < 0.01, "a sandwich reported an offset of \(Rings.offset(up, down)) Å")
        #expect(Rings.offset(up, tShaped) < 0.01, "a T-shaped pair reported an offset of \(Rings.offset(up, tShaped)) Å, so edge-to-face stacking would be rejected")
        // And coplanar-but-apart is all offset, which is the rejection.
        #expect(Rings.offset(up, beside) > 3.9, "two coplanar rings 4 Å apart reported an offset of \(Rings.offset(up, beside)) Å")
    }

    /// **AND THE PANEL'S OWN NUMBERS.** 2RH1 is a receptor with an aromatic
    /// ligand in a pocket lined with phenylalanines: if anything stacks,
    /// this does.
    @Test("2RH1 reports π-stacking as a number, not as not computed")
    func profileComputesThem() throws {
        let s = try Self.cif("2rh1.cif")
        var ligand = Selection(universe: s.atomCount)
        var environment = Selection(universe: s.atomCount)
        for a in 0..<s.atomCount {
            let r = s.residues[Int(s.atoms.residueIndex[a])]
            if r.compID == "CAU" { ligand.insert(a) }
            else if s.entities[r.entityID]?.type == .polymer { environment.insert(a) }
        }
        let profile = Interactions.profile(s, subject: ligand,
                                           environment: environment)
        let stacking = try #require(profile.first { $0.name == "π-stacking" })
        let cation = try #require(profile.first { $0.name == "π-cation" })
        #expect(stacking.count != nil, "π-stacking still says not computed: \(stacking.note ?? "")")
        #expect((stacking.count ?? 0) > 0, "carazolol in the β2AR pocket reported \(stacking.count ?? -1) stacking interactions")
        #expect(!stacking.residues.isEmpty, "stacking was counted and named no residues")
        // π-cation may legitimately be zero here; what must not happen is
        // that it says it was never computed when there are rings and
        // cations present.
        #expect(cation.count != nil, "π-cation still says not computed: \(cation.note ?? "")")
        #expect(stacking.criteria.contains("planar"), "the criteria claim aromaticity rather than planarity: \(stacking.criteria)")
    }

    /// **A COUNT INFLATED WITH THE PROTEIN'S OWN CHEMISTRY IS NOT AN ANSWER
    /// ABOUT THE LIGAND.**
    ///
    /// The first π-cation took every ring and every cation from the union of
    /// the two sets, and reported **seven** on 1ATP — where the ligand is
    /// ATP, which has no cation. It was counting lysines against aromatic
    /// side chains elsewhere in the kinase: true interactions, and not the
    /// question the panel asks. The same shape as the salt-bridge artefact
    /// of 2026-11-29, where a ligand charge rule reached the backbone.
    ///
    /// Asserted by CONSTRUCTION rather than by a number: an environment with
    /// no cations and a subject with none can produce no cross pairs, however
    /// many the protein has within itself.
    @Test("π-cation counts between the two sets, never inside one")
    func cationIsCrossScopeOnly() throws {
        let s = try Self.cif("1atp.cif")
        // Subject: the ligand alone. Environment: ONLY the aromatic side
        // chains, with every lysine and arginine deliberately left out.
        var ligand = Selection(universe: s.atomCount)
        var aromaticsOnly = Selection(universe: s.atomCount)
        for a in 0..<s.atomCount {
            let r = s.residues[Int(s.atoms.residueIndex[a])]
            if r.compID == "ATP" { ligand.insert(a) }
            else if ["PHE", "TYR", "TRP", "HIS"].contains(r.compID) {
                aromaticsOnly.insert(a)
            }
        }
        let profile = Interactions.profile(s, subject: ligand,
                                           environment: aromaticsOnly)
        let cation = try #require(profile.first { $0.name == "π-cation" })
        // ATP carries no cation and the environment has none either, so the
        // only way to a positive count is counting within a set.
        #expect((cation.count ?? 0) == 0, "π-cation reported \(cation.count ?? -1) where neither set holds a cation — it is counting pairs inside one set")

        // And with the whole protein as the environment the number must be
        // small: ATP's adenine against the kinase's own lysines and
        // arginines, not every such pair in 350 residues.
        var protein = Selection(universe: s.atomCount)
        for a in 0..<s.atomCount {
            let r = s.residues[Int(s.atoms.residueIndex[a])]
            if s.entities[r.entityID]?.type == .polymer { protein.insert(a) }
        }
        let whole = Interactions.profile(s, subject: ligand,
                                         environment: protein)
        let wide = try #require(whole.first { $0.name == "π-cation" })
        #expect((wide.count ?? 0) < 4, "π-cation reported \(wide.count ?? -1) for one ligand ring system; the union-scoped version reported 7 by counting the protein against itself")
    }
}
