import Testing
import Foundation
@testable import GAWPData

/// **THE INTERACTION PANEL'S NUMBERS, against a structure whose chemistry is
/// in every kinase paper written since 1991.**
///
/// 1ATP is the catalytic subunit of PKA with ATP and two manganese ions in
/// the site. If a profiler finds no metal coordination there, it is not
/// measuring anything — which is the failure a count with no test cannot be
/// distinguished from.
@Suite("the ligand's interactions are computed from the atoms")
struct InteractionsTests {

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    /// The ligand against everything else.
    static func profile(_ s: Structure) -> [Interactions.Kind] {
        var ligand = Selection(universe: s.atomCount)
        var environment = Selection(universe: s.atomCount)
        for i in 0..<s.atomCount {
            let r = s.residue(ofAtom: i)
            let poly = s.entities[r.entityID]?.type == .polymer
            let water = ["HOH", "DOD", "WAT"].contains(r.compID.uppercased())
            if poly || water { environment.insert(i) } else { ligand.insert(i) }
        }
        return Interactions.profile(s, subject: ligand,
                                    environment: environment)
    }

    @Test("ATP and the manganese are found in contact with the kinase")
    func kinaseSiteIsProfiled() throws {
        let s = try Self.structure("1atp")
        let kinds = Self.profile(s)
        func count(_ name: String) -> Int? {
            kinds.first { $0.name == name }?.count
        }
        #expect((count("hydrogen bonds") ?? 0) > 0,
                "no hydrogen bonds between ATP and PKA, which is not a thing that is true of 1ATP")
        #expect((count("hydrophobic") ?? 0) > 0,
                "no hydrophobic contact with the adenine, which sits in a hydrophobic pocket")
        #expect((count("metal coordination") ?? 0) > 0,
                "the two manganese ions coordinate nothing, so the test is not reaching the metals")
        // **AND A NUMBER THAT IS NOT ABSURD.** The first version of the
        // charge rule applied its element fallback to the protein as well as
        // the ligand, so every backbone amide nitrogen and carbonyl oxygen
        // counted as charged and ATP's phosphates "salt-bridged" to the
        // whole backbone around them: 27 bridges over 23 residues, a figure
        // that looks like a result. It is 5 over 3 with the rule corrected.
        // A floor and a ceiling, because this is the shape of error a
        // greater-than-zero assertion cannot see.
        let salt = count("salt bridges") ?? 0
        #expect(salt > 0 && salt < 12,
                "1ATP reports \(salt) salt bridges to its ligands, which is the artefact a charge rule applied to the backbone produces")
    }

    /// **BOTH ARE COMPUTED NOW**, and this test turned over when they were.
    ///
    /// It used to assert the opposite — that π-stacking and π-cation report
    /// no count and say why — and that was right while the rings were not
    /// perceived. `Rings` finds them from the inferred bonds, so the honest
    /// assertion is the other one: a count, or a NAMED reason there cannot
    /// be one. "Not computed" with no reason remains the thing R2 forbids,
    /// and that is what is still checked.
    @Test("the two π kinds report a count, or a stated reason there is none")
    func piKindsAreComputed() throws {
        let s = try Self.structure("1atp")
        let kinds = Self.profile(s)
        for name in ["π-stacking", "π-cation"] {
            let k = try #require(kinds.first { $0.name == name },
                                 "\(name) is missing from the profile entirely")
            #expect(k.count != nil || k.note != nil, "\(name) reports neither a count nor a reason")
            if k.count == nil {
                #expect(!(k.note ?? "").isEmpty, "\(name) is absent with an empty reason")
            }
            // The criteria are stated either way: a reader must be able to
            // dispute the rule whether or not it found anything.
            #expect(!k.criteria.isEmpty, "\(name) states no criteria")
        }
    }

    /// Every kind states the rule that produced its number, because a
    /// contact count without its cutoff is not a measurement.
    @Test("every kind carries its criteria")
    func everyKindStatesItsCriteria() throws {
        let s = try Self.structure("1atp")
        for k in Self.profile(s) {
            #expect(!k.criteria.isEmpty, "\(k.name) reports a bare number")
        }
    }

    /// A structure with no non-polymer at all profiles to nothing rather
    /// than to zeroes: there is no subject, so there is no claim.
    @Test("a ligand-free structure yields no profile")
    func noLigandNoProfile() throws {
        let s = try Self.structure("1crn")
        let empty = Selection(universe: s.atomCount)
        var all = Selection(universe: s.atomCount)
        for i in 0..<s.atomCount { all.insert(i) }
        #expect(Interactions.profile(s, subject: empty,
                                     environment: all).isEmpty,
                "a profile was produced for a subject with no atoms in it")
    }
}

