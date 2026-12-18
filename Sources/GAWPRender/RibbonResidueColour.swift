import Foundation

/// Which atom's colour a residue's ribbon carries.
///
/// **THE RIBBON TOOK ITS COLOUR FROM THE BACKBONE NITROGEN.**
///
/// `SceneRenderer` built this table with "first atom of the residue wins; a
/// residue is one colour". The first half is true of the file order, and the
/// first atom of an amino acid is N. That is harmless until something
/// colours by element — and `show X as sticks` does so implicitly. The scene
/// report says it in as many words:
///
///     element   residues within 5 Å of the ligand as sticks
///               → 140 non-carbon atom(s) by element, carbons unchanged
///
/// So every residue named by a `show … as sticks` handed the ribbon CPK
/// blue, the nitrogen's colour — while the sticks themselves stayed the
/// colour the script asked for, because sticks are mostly carbon and
/// carbons are the one thing that pass leaves alone.
///
/// The figure that found it, on 1HVR: `colour the protein in yellow` then
/// `show residues within 5 Å of the ligand as sticks` drew yellow sticks
/// threaded through BLUE β-strands. No `colour` statement could shift them,
/// because the element pass runs after the colour pass and overwrites the
/// non-carbons; and the blue outlived `hide atoms`, because `show` puts
/// those atoms back in the figure. A cartoon immune to both `hide` and
/// `colour`, explained by no legend, is three of this project's own rules
/// broken at once — and the cause was one atom's index.
///
/// **TAKE THE COLOUR OF THE ATOM THE RIBBON ACTUALLY FOLLOWS.** `Ribbon`
/// traces Cα for a peptide and P — or C4' at a terminal residue with no
/// phosphate — for a nucleotide. Those are the atoms the curve is drawing,
/// so theirs is the colour it should carry, and a residue is still exactly
/// one colour. File order stays the fallback for anything with no guide
/// atom at all, which is what a ligand or an ion has.
public enum RibbonResidueColour {

    /// Higher wins. The order is `Ribbon`'s own preference, so this table
    /// and the curve agree about which atom the residue is.
    public static func rank(ofAtomNamed name: String) -> Int {
        switch name {
        case "CA": 3
        case "P": 2
        case "C4'", "C4*": 1
        default: 0
        }
    }

    /// One palette slot per residue, chosen by guide atom.
    ///
    /// `colours` is the per-atom palette slot the colour statements left
    /// behind. Slot 0 means "the style's default", so at equal rank the old
    /// rule still applies — keep looking while the colour is 0 — and a
    /// residue whose first atoms carry no colour is no longer stuck with
    /// slot 0 the way it was.
    public static func table(residueCount: Int,
                             residueIndex: [Int32],
                             nameID: [Int32],
                             atomNames: [String],
                             colours: [UInt8]) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: residueCount)
        guard residueCount > 0 else { return out }
        var rankForName: [Int32: Int] = [:]
        for (n, name) in atomNames.enumerated() {
            let r = rank(ofAtomNamed: name)
            if r > 0 { rankForName[Int32(n)] = r }
        }
        var best = [Int](repeating: -1, count: residueCount)
        let total = min(residueIndex.count, min(nameID.count, colours.count))
        for i in 0..<total {
            let r = Int(residueIndex[i])
            guard r >= 0, r < residueCount else { continue }
            let rank = rankForName[nameID[i]] ?? 0
            if rank > best[r] || (rank == best[r] && out[r] == 0) {
                best[r] = rank
                out[r] = colours[i]
            }
        }
        return out
    }
}
