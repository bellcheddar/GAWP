// SurfaceCoverage.swift — which atoms a surface statement surfaces.
import Foundation

/// **A SURFACE COVERS THE MACROMOLECULE, AND NEVER THE WATER IT SITS IN.**
///
/// Marc, 2026-12-01: *"surface should be protein only and should never
/// include the waters unless explicitly asked for"*.
///
/// `show a surface` canonicalises to `show atoms as surface`, and `atoms` is
/// every atom in the file. 1ATP has several hundred ordered waters, two
/// manganese ions and an ATP analogue, so the surface was built over all of
/// them: each water became a white blob of solvent-excluded surface of its
/// own, scattered evenly over the protein, and the ligand was sealed inside
/// the pocket a surface figure exists to show. Marc saw dozens of white
/// blotches and reasonably took them for a rendering fault. The mesh was
/// correct; the atom set was not.
///
/// The rule is by CLASS, most specific first, and it is decided by what the
/// selection contains rather than by looking for a word in the sentence —
/// the same way `fullSizeWater` in `RenderAttributes.swift` decides which
/// waters an explicit style named:
///
///   * a selection holding any POLYMER atom surfaces its polymer atoms and
///     leaves the waters, ions and small molecules it also holds alone;
///   * a selection with no polymer in it but something other than water —
///     `the ligand` — surfaces that, without the waters;
///   * a selection that is water and nothing else — `water` — surfaces the
///     water, because that is the explicit request.
///
/// So the explicit route always exists and is one statement: `show the
/// ligand as surface` and `show water as surface` each surface exactly what
/// they name, beside a protein surface or without one. What cannot happen
/// any more is a statement about the molecule quietly surfacing its solvent.
///
/// The caller reports what was left out. A rule that silently drops atoms
/// from a selection is the plausible wrong answer R2 forbids; one that says
/// which atoms and how to get them back is a default.
public enum SurfaceCoverage {

    public struct Result: Sendable, Equatable {
        /// The atoms the surface is built over, in ascending order.
        public let atoms: [Int]
        /// Waters the selection held and the surface leaves out.
        public let watersLeftOut: Int
        /// Ions and small molecules it held and the surface leaves out.
        public let othersLeftOut: Int
    }

    public static let waterNames: Set<String> = ["HOH", "DOD", "WAT"]

    public static func isWater(_ atom: Int, in s: Structure) -> Bool {
        waterNames.contains(s.residue(ofAtom: atom).compID)
    }

    /// Part of a protein or nucleic-acid chain. The file's own entity table
    /// decides when it has one, so a modified residue (1ATP's TPO 197 and
    /// SEP 338) is polymer and a free amino-acid ligand is not; without one
    /// the residue name decides, as `SelectionEngine` does for `the protein`.
    public static func isPolymer(_ atom: Int, in s: Structure) -> Bool {
        let r = s.residue(ofAtom: atom)
        if let e = s.entities[r.entityID] {
            guard e.type == .polymer else { return false }
            // A PDB file has no entity table, and its reader files every
            // non-water residue under one entity called "polymer" with no
            // kind. Only an entity that SAYS what polymer it is can vouch
            // for a residue the name tables do not know.
            if e.polymerKind != nil { return true }
        }
        return ComponentRef.aminoAcids.contains(r.compID)
            || ComponentRef.nucleotides.contains(r.compID)
    }

    public static func atoms(_ selected: [Int], in s: Structure) -> Result {
        let polymer = selected.filter { isPolymer($0, in: s) }
        let water = selected.filter { isWater($0, in: s) }
        if !polymer.isEmpty {
            return Result(atoms: polymer, watersLeftOut: water.count,
                          othersLeftOut: selected.count - polymer.count
                              - water.count)
        }
        if water.count < selected.count {
            let waters = Set(water)
            return Result(atoms: selected.filter { !waters.contains($0) },
                          watersLeftOut: water.count, othersLeftOut: 0)
        }
        return Result(atoms: selected, watersLeftOut: 0, othersLeftOut: 0)
    }
}
