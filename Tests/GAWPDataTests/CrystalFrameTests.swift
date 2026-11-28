import Testing
import simd
@testable import GAWPData

/// **THE CELL IS THE MATRIX BETWEEN TWO FRAMES**, and getting it wrong is
/// invisible for the common case. A space group's operators act on
/// FRACTIONAL coordinates; atoms are stored in angstroms; so a mate is
/// Cartesian → fractional → operator → fractional → Cartesian.
///
/// For an orthogonal cell the matrix is diagonal and almost any mistake
/// still looks plausible. 1CRN is monoclinic (β = 90.77°), which is why it
/// carries most of the checking here.
///
/// Two checks need no second implementation to compare against: the
/// determinant of the matrix must equal the volume computed from the
/// analytic formula, and a position taken to fractional and back must
/// return where it started.
@Suite("the crystal frame")
struct CrystalFrameTests {

    private func frame(_ id: String) throws -> CrystalFrame {
        let s = try VagueTermTests.structure(id)
        let cell = try #require(s.cell, "\(id) states no cell")
        return try #require(CrystalFrame(cell: cell), "\(id) gave no frame")
    }

    /// **THE DETERMINANT IS THE VOLUME**, computed two different ways.
    @Test("the matrix determinant is the analytic cell volume")
    func determinantIsVolume() throws {
        for id in ["1atp", "1crn", "1ubq", "1bna"] {
            let f = try frame(id)
            let det = f.toCartesian.determinant
            let rel = abs(det - f.volume) / f.volume
            #expect(rel < 1e-9,
                    "\(id): determinant \(det) against volume \(f.volume)")
        }
    }

    @Test("an orthorhombic cell gives a diagonal matrix")
    func orthorhombicIsDiagonal() throws {
        let f = try frame("1atp")
        #expect(abs(f.toCartesian[1][0]) < 1e-9, "b leaks into x")
        #expect(abs(f.toCartesian[2][0]) < 1e-9, "c leaks into x")
        #expect(abs(f.toCartesian[2][1]) < 1e-9, "c leaks into y")
        #expect(abs(f.toCartesian[0][0] - 73.580) < 1e-3)
    }

    /// **AND THE MONOCLINIC ONE IS NOT.** If this were diagonal the frame
    /// would be ignoring β, which is the error an orthogonal-only test
    /// cannot see.
    @Test("a monoclinic cell is not diagonal")
    func monoclinicIsNot() throws {
        let f = try frame("1crn")
        #expect(abs(f.toCartesian[2][0]) > 0.1,
                "β = 90.77° produced no x component in c: \(f.toCartesian[2][0])")
    }

    @Test("Cartesian to fractional and back returns the same point")
    func roundTrip() throws {
        for id in ["1atp", "1crn"] {
            let s = try VagueTermTests.structure(id)
            let f = try frame(id)
            for i in stride(from: 0, to: s.atoms.count, by: 97) {
                let p = SIMD3<Double>(Double(s.atoms.x[i]),
                                      Double(s.atoms.y[i]),
                                      Double(s.atoms.z[i]))
                let back = f.cartesian(f.fractional(p))
                #expect(simd_distance(p, back) < 1e-6,
                        "\(id) atom \(i) moved \(simd_distance(p, back)) Å")
            }
        }
    }

    /// **THE IDENTITY OPERATOR MUST BE THE IDENTITY IN BOTH FRAMES.** If the
    /// rotation were transposed on the way through, a 2-fold would look
    /// right and a screw axis would not — so the identity is the cheapest
    /// place to catch it.
    @Test("the identity operator is a Cartesian identity")
    func identityStaysIdentity() throws {
        let f = try frame("1crn")
        let t = f.cartesianTransform(of: try Symop.parse("x,y,z"))
        #expect(t.isIdentity, "the identity became \(t.rotation)")
    }

    /// **AND AN OPERATOR MUST MOVE AN ATOM TO WHERE FRACTIONAL MATHS SAYS.**
    /// This is the composition checked against doing it the long way, which
    /// is the check that catches a transposed rotation on a screw axis.
    @Test("a screw operator agrees with the fractional calculation")
    func screwAgreesWithFractions() throws {
        let s = try VagueTermTests.structure("1atp")
        let f = try frame("1atp")
        let op = try Symop.parse("-x+1/2,-y,z+1/2")
        let t = f.cartesianTransform(of: op)
        for i in stride(from: 0, to: s.atoms.count, by: 211) {
            let p = SIMD3<Double>(Double(s.atoms.x[i]), Double(s.atoms.y[i]),
                                  Double(s.atoms.z[i]))
            // The long way round.
            let expected = f.cartesian(op.apply(fractional: f.fractional(p)))
            let got = t.apply(x: Float(p.x), y: Float(p.y), z: Float(p.z))
            let d = simd_distance(expected, SIMD3<Double>(Double(got.x),
                                                          Double(got.y),
                                                          Double(got.z)))
            #expect(d < 1e-3, "atom \(i) differs by \(d) Å")
        }
    }
}

/// **THE MATES THEMSELVES.**
///
/// `SYMMETRY_MAPS.md` §1.2: instances are an orthogonal axis, so a mate is a
/// transform and a label, never a new structure — which is why these go into
/// the same `AssemblyInstance` list the renderer already draws.
@Suite("crystallographic mates")
struct SymmetryMateTests {

    @Test("1ATP has mates, and the identity is first")
    func atpHasMates() throws {
        let s = try VagueTermTests.structure("1atp")
        let m = try SymmetryExpander.mates(of: s, within: 5)
        #expect(m.first?.isIdentity == true, "the identity is not first")
        #expect(m.count > 1, "no mates at all for a P 21 21 21 crystal")
        // Every mate names its operator and, when it has one, its lattice
        // shift — §1.2's per-instance provenance.
        for mate in m.dropFirst() {
            #expect(mate.provenance.hasPrefix("symop "),
                    "a mate with no provenance: \(mate.provenance)")
        }
    }

    /// **NO MATE MAY LAND ON THE ASYMMETRIC UNIT.** This is the check that
    /// needs no external table: a wrong operator puts a copy on top of the
    /// original, and a viewer that draws it shows a monomer as a dimer.
    @Test("no mate's atoms clash with the asymmetric unit")
    func noMateClashes() throws {
        for id in ["1atp", "1crn", "1ubq"] {
            let s = try VagueTermTests.structure(id)
            let mates = try SymmetryExpander.mates(of: s, within: 5)
            var points: [SIMD3<Double>] = []
            for i in stride(from: 0, to: s.atoms.count, by: 7) {
                points.append(SIMD3(Double(s.atoms.x[i]),
                                    Double(s.atoms.y[i]),
                                    Double(s.atoms.z[i])))
            }
            for mate in mates.dropFirst() {
                var worst = Double.greatestFiniteMagnitude
                for p in points {
                    let m = mate.transform.apply(x: Float(p.x), y: Float(p.y),
                                                 z: Float(p.z))
                    let q = SIMD3<Double>(Double(m.x), Double(m.y), Double(m.z))
                    for other in points {
                        worst = min(worst, simd_distance(q, other))
                    }
                }
                // 1.8 Å is shorter than any real contact between molecules;
                // a copy closer than that is in the same place as the
                // original, which means the operator is wrong.
                #expect(worst > 1.8,
                        "\(id) \(mate.provenance) puts an atom \(worst) Å from the ASU")
            }
        }
    }

    /// A predicted model has no cell, so it has no mates and must not
    /// pretend otherwise.
    @Test("a prediction has no mates")
    func predictionHasNone() throws {
        let s = try VagueTermTests.structure("synth-pred")
        #expect(try SymmetryExpander.mates(of: s).isEmpty)
    }
}

/// **"WITHIN 5 Å" MUST MEAN ATOMS, NOT BOUNDING BOXES.**
///
/// The first version counted a mate as near when its bounding BOX came
/// within the radius, and reported "16 mate(s) within 5 Å". A box can be
/// within 5 Å while no pair of atoms is, so that was a claim about the
/// crystal the measurement did not support — the same class of error as
/// every message corrected on 2026-11-28, in a number rather than a
/// sentence.
///
/// The box is a prefilter now and the atoms decide. The counts halved:
/// 1ATP 16 → 8, 1CRN 16 → 10, 1UBQ 18 → 10, which is also the textbook
/// range for contacting neighbours in a protein crystal — the honest number
/// turned out to be the plausible one.
@Suite("a mate is near when its atoms are near")
struct MateRadiusTests {

    /// **THE MEASUREMENT IS WHAT THE WORD SAYS.** Every mate reported must
    /// have an atom pair within the radius, checked here the slow, direct
    /// way rather than by the grid the expander uses.
    @Test("every reported mate really has an atom within the radius")
    func everyMateIsGenuinelyClose() throws {
        for id in ["1atp", "1crn", "1ubq"] {
            let s = try VagueTermTests.structure(id)
            let mates = try SymmetryExpander.mates(of: s, within: 5)
            var points: [SIMD3<Double>] = []
            for i in 0..<s.atoms.count {
                points.append(SIMD3(Double(s.atoms.x[i]),
                                    Double(s.atoms.y[i]),
                                    Double(s.atoms.z[i])))
            }
            for mate in mates.dropFirst() {
                var closest = Double.greatestFiniteMagnitude
                for p in points {
                    let m = mate.transform.apply(x: Float(p.x),
                                                 y: Float(p.y),
                                                 z: Float(p.z))
                    let q = SIMD3<Double>(Double(m.x), Double(m.y),
                                          Double(m.z))
                    for other in points {
                        closest = min(closest, simd_distance(q, other))
                        if closest <= 5 { break }
                    }
                    if closest <= 5 { break }
                }
                #expect(closest <= 5.0 + 1e-3,
                        "\(id) \(mate.provenance) is \(closest) Å away and was reported as within 5")
            }
        }
    }

    /// **AND A SMALLER RADIUS FINDS NO MORE.** A monotonic count is the
    /// cheapest check that the radius is being used at all: the box version
    /// would have returned the same list for 2 Å and 5 Å in many cases,
    /// because the boxes overlap either way.
    @Test("a smaller radius finds no more mates")
    func monotonic() throws {
        let s = try VagueTermTests.structure("1atp")
        let near = try SymmetryExpander.mates(of: s, within: 2).count
        let far = try SymmetryExpander.mates(of: s, within: 5).count
        #expect(near <= far, "2 Å found \(near) and 5 Å found \(far)")
        #expect(far > near,
                "the radius changes nothing between 2 Å and 5 Å, so it is probably unused")
    }
}

/// **THE FROZEN RECORD** — `SYMMETRY_MAPS.md` §1.3: *"`symmetry mates
/// within 5 Å` resolves to a specific operator-and-translation set, and that
/// freezes."*
///
/// Deterministic from the file, so why freeze? Because the ATOMS can move:
/// `mutate` is the one verb that changes coordinates, and a figure published
/// with eight neighbours must not come back with seven because a sidechain
/// was replaced. The set is a claim about the structure as it was.
@Suite("the mates freeze into the script")
struct MateFreezeTests {

    @Test("the record names the count, the operators and the translations")
    func recordShape() throws {
        let s = try VagueTermTests.structure("1atp")
        let r = try #require(SymmetryExpander.frozenRecord(of: s, within: 5))
        #expect(r.contains("8 mates"), "\(r)")
        #expect(r.contains("symops "), "\(r)")
        #expect(r.contains("translations "), "\(r)")
    }

    /// **THE IDENTITY IS NOT A MATE OF ITSELF**, so operator 1 must not be
    /// in the record — a record claiming the structure is its own neighbour
    /// would be wrong in the provenance of every crystal figure.
    @Test("the identity operator is not in the record")
    func identityExcluded() throws {
        let s = try VagueTermTests.structure("1atp")
        let r = try #require(SymmetryExpander.frozenRecord(of: s, within: 5))
        let ops = r.components(separatedBy: "symops ")[1]
            .components(separatedBy: " ·")[0]
        #expect(!ops.components(separatedBy: ",").contains("1"),
                "operator 1 is the identity and is in the record: \(ops)")
    }

    /// A smaller radius freezes a smaller set — the record is a measurement,
    /// not a constant.
    @Test("the record follows the radius")
    func recordFollowsRadius() throws {
        let s = try VagueTermTests.structure("1atp")
        let near = SymmetryExpander.frozenRecord(of: s, within: 2)
        let far = try #require(SymmetryExpander.frozenRecord(of: s, within: 5))
        #expect(near != far, "2 Å and 5 Å froze the same record: \(far)")
    }

    /// **A FILE WITH NO CELL FREEZES NOTHING**, rather than freezing a
    /// claim of zero mates — which would put "0 mates" in the provenance of
    /// every predicted model.
    @Test("a prediction has no record")
    func predictionHasNoRecord() throws {
        let s = try VagueTermTests.structure("synth-pred")
        #expect(SymmetryExpander.frozenRecord(of: s, within: 5) == nil)
    }
}
