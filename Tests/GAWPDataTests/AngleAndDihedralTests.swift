import Testing
import Foundation
@testable import GAWPData
import GAWPGrammar

/// **AN ANGLE AND A DIHEDRAL, CHECKED AGAINST NUMBERS FROM ELSEWHERE.**
///
/// `Measure.angle` and `Measure.dihedral` were written on 2026-12-29 for a
/// grammar that had accepted both sentences since `measure` existed. A
/// test that calls the function and asserts what the function returned
/// would pin whatever was written; these compare with geometry that is
/// known without it — an ideal bond angle, and the φ that `Torsion`
/// computes by its own route.
@Suite("an angle and a dihedral")
struct AngleAndDihedralTests {

    static let kinase: Structure = {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        return try! MMCIFReader().read(contentsOf: url)
    }()

    static func atoms(_ phrase: String) throws -> Selection {
        let object = try #require(try Canon.parse("select " + phrase).object)
        return try SelectionEngine(structure: kinase).resolve(object)
    }

    /// N–Cα–C is 111° in every amino acid, give or take the refinement's
    /// restraints. Three single atoms, so this is an angle between atoms.
    @Test("the backbone angle at an alpha carbon is tetrahedral")
    func backboneAngle() throws {
        let n = try Self.atoms("atoms named N in residue 72 in chain E")
        let ca = try Self.atoms("atoms named CA in residue 72 in chain E")
        let c = try Self.atoms("atoms named C in residue 72 in chain E")
        #expect(n.count == 1 && ca.count == 1 && c.count == 1)
        let r = Measure.angle(Self.kinase, n, ca, c)
        let value = try #require(r.value)
        #expect(abs(value - 111) < 6, "N–CA–C came to \(value)°")
        #expect(r.kind == .angle && r.kind.unit == "°")
        #expect(r.criteria.contains("atom to atom"), "\(r.criteria)")
        #expect(r.endpoints.count == 3)
    }

    /// The vertex is the MIDDLE operand. With the same three atoms in
    /// another order the angle is a different angle.
    @Test("the angle is at the middle operand")
    func theMiddleIsTheVertex() throws {
        let n = try Self.atoms("atoms named N in residue 72 in chain E")
        let ca = try Self.atoms("atoms named CA in residue 72 in chain E")
        let c = try Self.atoms("atoms named C in residue 72 in chain E")
        let atCA = try #require(Measure.angle(Self.kinase, n, ca, c).value)
        let atN = try #require(Measure.angle(Self.kinase, ca, n, c).value)
        #expect(abs(atCA - atN) > 20, "at CA \(atCA)°, at N \(atN)°")
        // And it does not matter which end is named first.
        let reversed = try #require(Measure.angle(Self.kinase, c, ca, n).value)
        #expect(abs(atCA - reversed) < 0.001)
    }

    /// More than one atom is a centroid, and the criteria say so — the
    /// number means something else and must not look the same.
    @Test("residues are measured from their centroids, and it is said")
    func centroidsAreSaid() throws {
        let a = try Self.atoms("residue 45 in chain E")
        let b = try Self.atoms("residue 72 in chain E")
        let c = try Self.atoms("residue 184 in chain E")
        let r = Measure.angle(Self.kinase, a, b, c)
        #expect(r.value != nil)
        #expect(r.criteria.contains("centroid"), "\(r.criteria)")
    }

    @Test("an angle with two points in one place is not a number")
    func coincidentPoints() throws {
        let ca = try Self.atoms("atoms named CA in residue 72 in chain E")
        let c = try Self.atoms("atoms named C in residue 72 in chain E")
        let r = Measure.angle(Self.kinase, ca, ca, c)
        #expect(r.value == nil, "\(String(describing: r.value))")
        #expect(r.criteria.contains("coincide"), "\(r.criteria)")
    }

    /// **φ, BY TWO ROUTES.** C(i−1)–N–Cα–C about the N–Cα bond is φ, and
    /// `Torsion.measure` finds those four atoms itself from the residue.
    /// Here they are named one by one. The sign is the content of a
    /// torsion, so agreement in sign is the test.
    @Test("four named atoms give the phi Torsion gives")
    func dihedralIsPhi() throws {
        let cPrev = try Self.atoms("atoms named C in residue 71 in chain E")
        let n = try Self.atoms("atoms named N in residue 72 in chain E")
        let ca = try Self.atoms("atoms named CA in residue 72 in chain E")
        let c = try Self.atoms("atoms named C in residue 72 in chain E")
        let mine = try #require(
            Measure.dihedral(Self.kinase, cPrev, n, ca, c).value)
        let residue = Int(Self.kinase.atoms.residueIndex[ca.atomIndices[0]])
        let phi = try Torsion.measure(Self.kinase, residue: residue,
                                      kind: .phi).degrees
        #expect(abs(mine - phi) < 0.01, "named atoms \(mine)°, Torsion \(phi)°")
    }

    /// `the dihedral of residue 72` names no one torsion. All three of the
    /// backbone's are given, the value is φ, and the criteria say which.
    @Test("a residue's dihedral is its backbone's three, and says so")
    func backboneTorsions() throws {
        let ca = try Self.atoms("atoms named CA in residue 72 in chain E")
        let residue = Int(Self.kinase.atoms.residueIndex[ca.atomIndices[0]])
        let r = Measure.backboneTorsions(Self.kinase, residue: residue)
        let phi = try Torsion.measure(Self.kinase, residue: residue,
                                      kind: .phi).degrees
        #expect(r.value == phi)
        for name in ["phi", "psi", "omega"] {
            #expect(r.criteria.contains(name), "\(r.criteria)")
        }
        #expect(r.criteria.contains("chi 1"), "\(r.criteria)")
    }

    /// The nucleotide, where there is exactly one reading. 1ATP holds ATP
    /// and no nucleic acid; 1BNA is nothing but. Each used to refuse and
    /// name the single thing it could have meant.
    @Test("the nucleotide is the one thing it can be")
    func theNucleotide() throws {
        #expect(try Self.atoms("the nucleotide").count == 31)
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1bna.cif")
        let dna = try MMCIFReader().read(contentsOf: url)
        let object = try #require(try Canon.parse("select the nucleotide").object)
        #expect(try SelectionEngine(structure: dna).resolve(object).count > 400)
    }
}
