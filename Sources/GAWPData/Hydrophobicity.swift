import Foundation

/// **KYTE–DOOLITTLE, IN `GAWPData` SO THE SELECTION ENGINE CAN READ IT.**
///
/// It lived in `GAWPStyle.ColourScheme`, which is where the *colouring*
/// needs it — and `GAWPStyle` depends on `GAWPData`, not the other way
/// round, so `SelectionEngine` could not see it at all. The consequence
/// was visible in the language: `colour the protein by hydrophobicity`
/// worked, and `select residues with hydrophobicity above 1.5` answered
/// *"hydrophobicity is not loaded"*. One property, two answers, decided
/// by which module happened to hold a table.
///
/// Moved rather than copied, on purpose. Two tables of the same twenty
/// numbers is one table that gets corrected and one that does not — the
/// defect this project finds most often in its own scripts. `ColourScheme`
/// now reads this one.
///
/// Values are Kyte & Doolittle (1982), *J. Mol. Biol.* 157:105–132, the
/// scale every structural biologist means by "hydrophobicity" unless they
/// say otherwise, and the one GAWP's own legend names.
public enum Hydrophobicity {

    /// The twenty standard residues. A residue not in this table has no
    /// Kyte–Doolittle value — not a value of zero, which would place
    /// every ligand, nucleotide and modified residue in the middle of the
    /// scale and let them be selected as "neutral".
    public static let kyteDoolittle: [String: Float] = [
        "ILE": 4.5, "VAL": 4.2, "LEU": 3.8, "PHE": 2.8, "CYS": 2.5,
        "MET": 1.9, "ALA": 1.8, "GLY": -0.4, "THR": -0.7, "SER": -0.8,
        "TRP": -0.9, "TYR": -1.3, "PRO": -1.6, "HIS": -3.2, "GLU": -3.5,
        "GLN": -3.5, "ASP": -3.5, "ASN": -3.5, "LYS": -3.9, "ARG": -4.5,
    ]

    /// The scale's own limits, which the legend's bands are cut from.
    public static let range: ClosedRange<Float> = -4.5...4.5

    /// Per-ATOM values, which is the shape every other property filter
    /// works in.
    ///
    /// **An atom whose residue has no value is `nil`, not zero.** A
    /// filter asking for "above 1.5" must not be answered for a
    /// phosphate, and one asking for "below −1.5" must not sweep up every
    /// water in the file. `SelectionEngine` drops the nils rather than
    /// defaulting them.
    public static func perAtom(_ s: Structure) -> [Float?] {
        var out = [Float?](repeating: nil, count: s.atomCount)
        for i in 0..<s.atomCount {
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, r < s.residues.count else { continue }
            out[i] = kyteDoolittle[s.residues[r].compID]
        }
        return out
    }
}
