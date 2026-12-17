import Testing
import Foundation
@testable import GAWPData

/// **φ, ψ, ω AND χ — THE NUMBERS, BEFORE ANY GRAMMAR IS WIRED TO THEM.**
///
/// `V1_3.md` §3 left the dihedral as a language decision and recorded that
/// the arithmetic existed. It also recorded how the measuring script's own
/// torsions were caught being sign-flipped: *"by asking it for an α-helix's
/// φ and ψ and getting +60/+43 where the answer is −57/−47."* So that is the
/// first thing asked here, and every number below is one a crystallographer
/// knows by heart rather than one this file defines.
@Suite("a torsion measured by name")
struct TorsionTests {

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    /// Ubiquitin's α-helix runs 23–34. Every residue inside it must have φ
    /// and ψ in the helical region — negative, and near −57/−47.
    @Test("an alpha helix has the phi and psi an alpha helix has")
    func theHelixIsHelical() throws {
        let s = try Self.structure("1ubq")
        var tested = 0
        for r in 0..<s.residueCount {
            let res = s.residues[r]
            guard let n = res.authSeqID, (25...32).contains(n) else { continue }
            let phi = try Torsion.measure(s, residue: r, kind: .phi)
            let psi = try Torsion.measure(s, residue: r, kind: .psi)
            #expect(phi.degrees > -90 && phi.degrees < -30,
                    "phi of \(phi.residue) is \(phi.degrees), not helical")
            #expect(psi.degrees > -80 && psi.degrees < -5,
                    "psi of \(psi.residue) is \(psi.degrees), not helical")
            tested += 1
        }
        #expect(tested >= 6, "only \(tested) helix residues were measured")
    }

    /// **ω IS PLANAR, which is the other thing a protein cannot get wrong.**
    /// A trans peptide bond is 180° either way round.
    @Test("the peptide bond is planar")
    func omegaIsPlanar() throws {
        let s = try Self.structure("1ubq")
        var measured = 0
        var trans = 0
        for r in 0..<s.residueCount {
            guard let o = try? Torsion.measure(s, residue: r, kind: .omega)
            else { continue }
            measured += 1
            if abs(abs(o.degrees) - 180) < 30 { trans += 1 }
        }
        #expect(measured > 60, "only \(measured) omegas were measurable")
        // Ubiquitin has no cis-proline; every bond should be trans.
        #expect(trans == measured,
                "\(measured - trans) of \(measured) peptide bonds are not trans")
    }

    /// **χ1 COMES FROM THE REPOSITORY'S OWN TABLE.** `AminoAcidGeometry`
    /// records which atoms each χ is of, measured from the 66,847 residues
    /// in the committed files, and `Mutation` rotates about those same
    /// bonds. A hand-written χ table here would be a second definition and
    /// the plausible-looking answer R2 forbids.
    @Test("chi 1 is of the four atoms the geometry table names")
    func chiComesFromTheTable() throws {
        let s = try Self.structure("1ubq")
        // Ubiquitin's Lys48 — the chain-forming lysine, which is why anyone
        // opens this file.
        let r = try #require((0..<s.residueCount).first {
            s.residues[$0].authSeqID == 48
                && s.residues[$0].compID.uppercased() == "LYS"
        }, "1UBQ has no LYS48")
        let chi1 = try Torsion.measure(s, residue: r, kind: .chi1)
        #expect(chi1.atoms == ["N", "CA", "CB", "CG"],
                "chi 1 was measured of \(chi1.atoms)")
        #expect(chi1.degrees > -180 && chi1.degrees <= 180,
                "\(chi1.degrees) is not an angle")
        // A lysine has four: χ1–χ4, and χ4 is of the last rotatable bond.
        let chi4 = try Torsion.measure(s, residue: r, kind: .chi4)
        #expect(chi4.atoms.count == 4, "\(chi4.atoms)")
        #expect(chi4.atoms.last == "NZ",
                "chi 4 of a lysine ends at NZ, not \(chi4.atoms.last ?? "nothing")")
    }

    /// **A RESIDUE WITH NO χ SAYS SO, AND NAMES ITSELF.** Glycine has no
    /// sidechain at all and alanine's is a single rigid CB.
    @Test("glycine and alanine have no chi, and the refusal says why")
    func noChiIsSaidOutLoud() throws {
        let s = try Self.structure("1ubq")
        for (code, label) in [("GLY", "glycine"), ("ALA", "alanine")] {
            guard let r = (0..<s.residueCount).first(where: {
                s.residues[$0].compID.uppercased() == code
            }) else { continue }
            do {
                let got = try Torsion.measure(s, residue: r, kind: .chi1)
                Issue.record("\(label) answered \(got.degrees)")
            } catch let e as Torsion.Absent {
                #expect(e.reason.contains(code),
                        "the refusal does not name the residue: \(e.reason)")
                #expect(e.reason.contains("χ"),
                        "the refusal does not mention chi: \(e.reason)")
            }
        }
    }

    /// **A TERMINUS HAS NO φ AND NO ψ**, because those reach into the
    /// residue before and after. Answering 0 would be a number for a thing
    /// that does not exist.
    @Test("the first residue has no phi and the last no psi")
    func terminiHaveNone() throws {
        let s = try Self.structure("1ubq")
        let first = try #require((0..<s.residueCount).first {
            !s.residues[$0].atoms.isEmpty
        })
        do {
            let got = try Torsion.measure(s, residue: first, kind: .phi)
            Issue.record("the N terminus answered phi = \(got.degrees)")
        } catch let e as Torsion.Absent {
            #expect(e.reason.contains("end of its chain"), "\(e.reason)")
        }
        // And ψ of the same residue is fine, because it reaches forward.
        #expect(throws: Never.self) {
            _ = try Torsion.measure(s, residue: first, kind: .psi)
        }
    }

    /// **AND IT AGREES WITH THE RAMACHANDRAN PASS**, which computes φ and ψ
    /// by its own route for the plot. Two readers of one fact must not
    /// disagree.
    @Test("phi and psi agree with the Ramachandran analysis")
    func agreesWithRamachandran() throws {
        let s = try Self.structure("1ubq")
        let analysed = Ramachandran.analyse(s)
        var compared = 0
        for point in analysed.prefix(20) {
            // `RamachandranPoint` carries the residue INDEX, which is the
            // same index this measurer takes — so there is nothing to look
            // up and no chance of comparing two different residues.
            let r = point.residueIndex
            let phi = try Torsion.measure(s, residue: r, kind: .phi)
            let psi = try Torsion.measure(s, residue: r, kind: .psi)
            #expect(abs(phi.degrees - point.phi) < 0.1,
                    "phi \(phi.degrees) vs Ramachandran's \(point.phi)")
            #expect(abs(psi.degrees - point.psi) < 0.1,
                    "psi \(psi.degrees) vs Ramachandran's \(point.psi)")
            compared += 1
        }
        #expect(compared >= 10, "only \(compared) residues were compared")
    }
}

/// **THE SENTENCE, AND THE UNIT THE NUMBER CARRIES.**
///
/// `V1_3.md` §3's language decision, taken on Marc's *"complete the list"*:
/// `measure chi 1 of residue 45 of chain A`, the form a structural biologist
/// says, rather than a four-way `between` that no other measurement needs.
@Suite("a torsion as a measurement")
struct TorsionMeasurementTests {

    /// **IT PRINTED −65.49 Å FOR AN ANGLE.** `frozenRecord` formatted the
    /// single number as `"%.2f Å"` while `report` chose between Å, Å² and
    /// degrees — two formatters, and the first was wrong about every angle.
    /// It was unreachable until φ got a sentence: `.angle` has no case in
    /// `MeasureDispatch` and `.dihedral` was refused by name, so no angular
    /// measurement had ever produced a result to format.
    @Test("an angle is reported in degrees, in both formatters")
    func theUnitIsDegrees() throws {
        let s = try TorsionTests.structure("1ubq")
        let r = try #require((0..<s.residueCount).first {
            s.residues[$0].authSeqID == 25
        })
        let m = Measure.torsion(s, residue: r, kind: .phi)
        #expect(m.frozenRecord.contains("°"),
                "the frozen record: \(m.frozenRecord)")
        #expect(!m.frozenRecord.contains(" Å"),
                "the frozen record calls an angle a length: \(m.frozenRecord)")
        #expect(m.report.contains("°"), "the report: \(m.report)")
        // And the kinds that ARE lengths still say so.
        #expect(MeasureKind.distance.unit == " Å")
        #expect(MeasureKind.buriedArea.unit == " Å²")
        #expect(MeasureKind.dihedral.unit == "°")
    }

    /// **THE CRITERIA NAME THE FOUR ATOMS.** χ2 of a leucine and χ2 of a
    /// tryptophan are different atoms; a number without them is not
    /// reproducible, which is §3's whole argument.
    @Test("the frozen record names the residue and the four atoms")
    func theRecordNamesTheAtoms() throws {
        let s = try TorsionTests.structure("1ubq")
        let r = try #require((0..<s.residueCount).first {
            s.residues[$0].authSeqID == 48
        })
        let m = Measure.torsion(s, residue: r, kind: .chi1)
        #expect(m.criteria.contains("LYS48"), "\(m.criteria)")
        #expect(m.criteria.contains("N–CA–CB–CG"), "\(m.criteria)")
    }

    /// A refusal carries no number, and says why in the user's terms.
    @Test("a residue with no such torsion has no value")
    func noValueWhenAbsent() throws {
        let s = try TorsionTests.structure("1ubq")
        let gly = try #require((0..<s.residueCount).first {
            s.residues[$0].compID.uppercased() == "GLY"
        })
        let m = Measure.torsion(s, residue: gly, kind: .chi1)
        #expect(m.value == nil, "glycine answered \(m.value ?? 0)")
        #expect(m.criteria.contains("GLY"), "\(m.criteria)")
    }
}
