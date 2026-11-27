import Foundation
import simd

/// **WHAT A CLICK HIT, WHEN THE ID BUFFER CANNOT SAY.**
///
/// Picking in GAWP reads the ID buffer the frame already wrote, which is the
/// whole design and answers for everything drawn as an atom: spheres, sticks
/// and the cartoon, whose ribbon writes each residue's first atom index.
///
/// **A SURFACE CANNOT ANSWER THAT WAY.** `SurfaceRaymarch` writes
/// `bondSentinel` into the ID buffer, "drawn, but not a selectable atom",
/// and its own comment has said since it was written that resolving to the
/// nearest atom "would be better still and is not what this fixes". Marc
/// asked for it on 2026-11-27: *"When I click on a residue of a cartoon or
/// surface, I want the full residue structure to appear"*. Half of that is a
/// surface click, and a surface click has nothing to resolve without a ray.
///
/// So this is the fallback, and only the fallback: the ID buffer is asked
/// first, because it is the picture's own answer and cannot disagree with
/// what is on screen.
public enum RayPick {

    /// The atom a ray hits, or nil.
    ///
    /// **NEAREST ALONG THE RAY, not nearest to it.** A ray through a protein
    /// passes within an angstrom of dozens of atoms; the one the user
    /// clicked is the first one the ray reaches. Choosing the closest to the
    /// line instead picks an atom somewhere in the middle of the molecule,
    /// which is the wrong answer in a way that looks arbitrary rather than
    /// broken.
    ///
    /// An atom is HIT when the ray passes within its van der Waals radius,
    /// which is the same surface the raymarcher drew: clicking what looks
    /// like the surface of a residue picks that residue.
    ///
    /// `among` restricts the search, so a hidden atom is never picked by a
    /// click on something in front of it. Nil means every atom.
    public static func atom(_ s: Structure,
                            origin: SIMD3<Float>,
                            direction: SIMD3<Float>,
                            among: Selection? = nil,
                            tolerance: Float = 0) -> Int? {
        let d = simd_normalize(direction)
        var best: (atom: Int, along: Float)?
        for a in 0..<s.atomCount {
            if let among, !among.contains(a) { continue }
            // Hydrogens are never the subject of a click: they sit inside
            // their parent's radius and would shadow it.
            if s.atoms.elementZ[a] == 1 { continue }
            let p = SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
            let toAtom = p - origin
            let along = simd_dot(toAtom, d)
            // Behind the eye.
            guard along > 0 else { continue }
            let perpendicular = simd_length(toAtom - d * along)
            let r = Element.radius(z: s.atoms.elementZ[a]) + tolerance
            guard perpendicular <= r else { continue }
            // The ray enters the sphere before it reaches the centre, so the
            // entry point is what orders two overlapping atoms correctly.
            let halfChord = (r * r - perpendicular * perpendicular)
                .squareRoot()
            let entry = along - halfChord
            if best == nil || entry < best!.along {
                best = (a, entry)
            }
        }
        return best?.atom
    }
}
