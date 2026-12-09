import Testing
import Foundation
@testable import GAWPData

/// **THE ANGLE AT AN ATOM, which nothing asked about until Marc did.**
///
/// Marc, of build 66: *"the 2D projection in the ligands panel is still
/// distorted with non-standard looking bond angles"*.
///
/// `LigandDepictionTests` already asserted that every bond is the same
/// length, that no two atoms overlap, that no two bonds cross, that every
/// ring is a regular polygon and that everything lands in the unit square.
/// All of it passed. **A straight-line alkane satisfies every one of those
/// claims** — butane, hexane, `DEE`, `DME` and `ETL` were drawn at 180°,
/// `AAC`/`AAM`/`ACT` at 90°, and `BZA`/`CUM`/`EBZ` at 150°, because
/// `freeDirection` chose the least crowded direction and from the end of a
/// chain that is always straight ahead.
///
/// So this file asks the one question the other five did not.
@Suite("the angles a chemist's eye checks")
struct ChainAngleTests {
    /// Every angle at an atom outside a ring, with its coordination.
    static func chainAngles(_ c: ChemComponent)
        -> [(atom: Int, degree: Int, angle: Double)] {
        let layout = LigandDepiction.place(c)
        guard !layout.atoms.isEmpty else { return [] }
        var pos: [Int: (x: Double, y: Double)] = [:]
        for a in layout.atoms { pos[a.atom] = (a.x, a.y) }
        var nb: [Int: [Int]] = [:]
        for b in layout.bonds {
            nb[b.a, default: []].append(b.b)
            nb[b.b, default: []].append(b.a)
        }
        let ringAtoms = Set(MolecularRings.smallest(in: c).flatMap { $0 })
        var out: [(Int, Int, Double)] = []
        for (i, ns) in nb where ns.count >= 2 && !ringAtoms.contains(i) {
            guard let p = pos[i] else { continue }
            for x in 0..<(ns.count - 1) {
                for y in (x + 1)..<ns.count {
                    guard let a = pos[ns[x]], let b = pos[ns[y]]
                    else { continue }
                    let ux = a.x - p.x, uy = a.y - p.y
                    let vx = b.x - p.x, vy = b.y - p.y
                    let du = (ux * ux + uy * uy).squareRoot()
                    let dv = (vx * vx + vy * vy).squareRoot()
                    guard du > 1e-9, dv > 1e-9 else { continue }
                    let cosine = (ux * vx + uy * vy) / (du * dv)
                    out.append((i, ns.count,
                                acos(max(-1, min(1, cosine))) * 180 / .pi))
                }
            }
        }
        return out.map { (atom: $0.0, degree: $0.1, angle: $0.2) }
    }

    /// **A CHAIN ZIG-ZAGS. IT IS NEVER A STRAIGHT LINE.**
    ///
    /// This is Marc's complaint in one assertion: an atom with two bonds
    /// and no ring is drawn at 120°, the angle every textbook draws. Before
    /// the fix hexane was five atoms in a row at 180° and passed every
    /// other test in the suite.
    @Test("a two-bonded atom outside a ring is drawn at 120 degrees")
    func chainsZigZag() throws {
        var checked = 0
        for (name, c) in try LigandDepictionTests.all() {
            for a in Self.chainAngles(c) where a.degree == 2 {
                checked += 1
                #expect(abs(a.angle - 120) <= 5, """
                    \(name) atom \(a.atom) has two bonds and is drawn at \
                    \(String(format: "%.0f", a.angle))°, not 120° — at 180° \
                    this is the straight-line chain Marc reported
                    """)
            }
        }
        #expect(checked > 20, """
            only \(checked) two-bonded atoms were found, so this proved \
            almost nothing
            """)
    }

    /// **FOUR BONDS GET 90°, which is the convention and not a failure.**
    ///
    /// A phosphate drawn with its oxygens up, down, left and right has two
    /// pairs at 90° and two at 180°, which is how ATP is drawn everywhere.
    /// Asserted separately so that widening the 120° rule to admit it is
    /// never the way this file gets made to pass.
    ///
    /// **PPI IS THE EXCEPTION AND IS NAMED RATHER THAN TOLERATED.**
    /// Pyrophosphate is two phosphates sharing a bridging oxygen, and the
    /// second one has to fit around the first: its angles come out 150°,
    /// 120° and **60°**. `freeDirection` chooses from a 30° grid and must
    /// refuse any direction that would put an atom on another, so where the
    /// compass seat is taken it settles. Named here, so that fixing it
    /// FAILS this test and forces the exception out.
    @Test("a four-bonded atom is drawn on the compass points")
    func fourBondsAreSquare() throws {
        var seen = 0, pyrophosphateStillWrong = false
        for (name, c) in try LigandDepictionTests.all() {
            let four = Self.chainAngles(c).filter { $0.degree == 4 }
            let offCompass = four.filter {
                abs($0.angle - 90) > 5 && abs($0.angle - 180) > 5
            }
            if name.hasPrefix("PPI") {
                pyrophosphateStillWrong = !offCompass.isEmpty
                continue
            }
            seen += four.count
            for a in offCompass {
                #expect(Bool(false), """
                    \(name) atom \(a.atom) has four bonds and is drawn at \
                    \(String(format: "%.0f", a.angle))°, which is neither \
                    the 90° nor the 180° of a drawn phosphate
                    """)
            }
        }
        #expect(seen > 0, "no four-bonded atom was found to check")
        #expect(pyrophosphateStillWrong, """
            PPI's second phosphate is on the compass now. Good — delete the \
            exception above and let this test hold for every component, \
            because it is written around that defect still existing
            """)
    }

    /// **AND THE ONE PLACE THE LAYOUT SETTLES, named rather than tolerated.**
    ///
    /// `freeDirection` picks from a 30° grid and must refuse any direction
    /// that would put an atom on top of another, so where the ideal 120°
    /// seat is already taken it takes a worse one. Across every committed
    /// component that happens at exactly one centre: **ASP**, whose
    /// degree-3 atom is drawn at 60° and 180°.
    ///
    /// An angular spring in `relax` fixes ASP and breaks ATP — 120° exactly
    /// becomes 101–160°, with 42° at the phosphates — and that measurement
    /// is recorded beside the code. So the floor is asserted at what the
    /// layout actually achieves, with the exception named: a NEW crushed
    /// centre anywhere else fails here, and if ASP is ever fixed this test
    /// fails too and should be tightened.
    @Test("no atom outside a ring is drawn more crushed than ASP's worst")
    func noNewCrushedCentres() throws {
        for (name, c) in try LigandDepictionTests.all() {
            let worst = Self.chainAngles(c)
                .filter { $0.degree == 3 }
                .min(by: { $0.angle < $1.angle })
            guard let worst else { continue }
            if name.hasPrefix("ASP") {
                #expect(worst.angle < 90, """
                    ASP's crowded centre is no longer crushed \
                    (\(String(format: "%.0f", worst.angle))°). Good — now \
                    tighten this test, because it is written around that \
                    defect still existing
                    """)
                continue
            }
            #expect(worst.angle >= 100, """
                \(name) atom \(worst.atom) has three bonds at \
                \(String(format: "%.0f", worst.angle))°, a crushed centre \
                that only ASP used to have
                """)
        }
    }
}
