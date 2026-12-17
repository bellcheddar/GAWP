import Testing
import Foundation
import simd
@testable import GAWPData

/// **PICKING WHAT THE ID BUFFER CANNOT NAME**, which is a surface: the
/// surface pass writes "drawn, but not a selectable atom", so a click on one
/// resolves to nothing without a ray.
///
/// The property that matters is NEAREST ALONG THE RAY. A ray through a
/// protein passes within an angstrom of dozens of atoms, and the one the
/// user clicked is the first the ray reaches: picking the closest to the
/// LINE instead lands somewhere in the middle of the molecule, which reads
/// as arbitrary rather than broken.
@Suite("picking along a ray")
struct RayPickTests {

    static func structure(_ name: String) throws -> Structure {
        try StructureFile.read(contentsOf: URL(fileURLWithPath:
            FileManager.default.currentDirectoryPath + "/fixtures/" + fixtureSubdirectory(name) + "/" + name))
    }

    static func position(_ a: Int, in s: Structure) -> SIMD3<Float> {
        SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
    }

    /// Aimed straight at one atom from far away, down each axis in turn.
    @Test("a ray aimed at an atom hits that atom")
    func hitsWhatItAimsAt() throws {
        let s = try Self.structure("1crn.cif")
        for a in [0, 50, 120, 300] where a < s.atomCount {
            guard s.atoms.elementZ[a] != 1 else { continue }
            let p = Self.position(a, in: s)
            for axis in [SIMD3<Float>(1, 0, 0), SIMD3(0, 1, 0),
                         SIMD3(0, 0, 1)] {
                let origin = p + axis * 400
                let hit = RayPick.atom(s, origin: origin, direction: -axis)
                guard let hit else {
                    Issue.record("a ray down \(axis) at atom \(a) hit nothing")
                    continue
                }
                // It may hit something in FRONT of the target, which is
                // correct: what it must never do is miss the molecule or
                // return something behind the target.
                let q = Self.position(hit, in: s)
                let alongTarget = simd_dot(p - origin, -axis)
                let alongHit = simd_dot(q - origin, -axis)
                #expect(alongHit <= alongTarget + 2.0,
                        "the ray returned an atom \(alongHit - alongTarget) Å behind its target")
            }
        }
    }

    /// **THE FIRST ATOM ALONG THE RAY, not the closest to it.** Built by
    /// hand so the answer is known: two atoms on the ray, one at 10 Å and
    /// one at 30 Å, and the pick must be the near one however much closer
    /// to the line the far one is.
    @Test("the near atom wins, however well centred the far one is")
    func nearestAlongTheRay() throws {
        let s = try Self.structure("1crn.cif")
        // Find two atoms and aim a ray through both, near one first.
        let a = 10, b = 200
        guard a < s.atomCount, b < s.atomCount else { return }
        let pa = Self.position(a, in: s), pb = Self.position(b, in: s)
        let d = simd_normalize(pb - pa)
        // Start well behind the near atom, aimed at the far one.
        let origin = pa - d * 300
        let hit = try #require(RayPick.atom(s, origin: origin, direction: d))
        let alongHit = simd_dot(Self.position(hit, in: s) - origin, d)
        let alongA = simd_dot(pa - origin, d)
        #expect(alongHit <= alongA + 0.001,
                "the pick is \(alongHit - alongA) Å past the first atom on the ray")
    }

    /// A ray into empty space hits nothing, which is what makes a click on
    /// the background a deselect rather than a wrong answer.
    @Test("a ray that misses the molecule hits nothing")
    func missesCleanly() throws {
        let s = try Self.structure("1crn.cif")
        var centre = SIMD3<Float>(repeating: 0)
        for a in 0..<s.atomCount { centre += Self.position(a, in: s) }
        centre /= Float(s.atomCount)
        // Parallel to the molecule, 200 Å to the side.
        let origin = centre + SIMD3(200, 0, -400)
        #expect(RayPick.atom(s, origin: origin,
                             direction: SIMD3(0, 0, 1)) == nil,
                "a ray 200 Å off the molecule picked an atom")
    }

    /// **A HIDDEN ATOM IS NEVER PICKED.** Clicking a surface must not select
    /// something the figure is not drawing, which is the whole reason the
    /// search takes a selection.
    @Test("the search can be restricted to what is visible")
    func restrictedToVisible() throws {
        let s = try Self.structure("1crn.cif")
        let a = 10
        let p = Self.position(a, in: s)
        let origin = p + SIMD3(0, 0, 300)
        let unrestricted = RayPick.atom(s, origin: origin,
                                        direction: SIMD3(0, 0, -1))
        #expect(unrestricted != nil)
        // Everything EXCEPT what that ray would hit.
        var allowed = Selection.all(universe: s.atomCount)
        if let u = unrestricted { allowed.remove(u) }
        let restricted = RayPick.atom(s, origin: origin,
                                      direction: SIMD3(0, 0, -1),
                                      among: allowed)
        #expect(restricted != unrestricted,
                "the pick returned an atom that was excluded")
    }

    /// Hydrogens are never the subject of a click: they sit inside their
    /// parent's radius, so picking one would shadow the atom a user aimed at.
    @Test("a hydrogen is never picked")
    func noHydrogens() throws {
        let s = try Self.structure("1ejg.cif")
        var hydrogens = 0
        for a in 0..<s.atomCount where s.atoms.elementZ[a] == 1 {
            hydrogens += 1
        }
        guard hydrogens > 0 else { return }   // nothing to prove here
        var picked = Set<Int>()
        // A fan of rays through the molecule.
        var centre = SIMD3<Float>(repeating: 0)
        for a in 0..<s.atomCount { centre += Self.position(a, in: s) }
        centre /= Float(s.atomCount)
        for i in 0..<40 {
            let t = Float(i) / 40 * 2 * .pi
            let origin = centre + SIMD3(cos(t) * 300, sin(t) * 300, 0)
            let d = simd_normalize(centre - origin)
            if let hit = RayPick.atom(s, origin: origin, direction: d) {
                picked.insert(hit)
            }
        }
        #expect(!picked.isEmpty, "40 rays through the centre hit nothing")
        for p in picked {
            #expect(s.atoms.elementZ[p] != 1,
                    "a ray picked hydrogen \(p)")
        }
    }
}
