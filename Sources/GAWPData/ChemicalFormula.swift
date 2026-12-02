import Foundation

/// **WHAT A COMPONENT WEIGHS, from the formula the file already states.**
///
/// Marc, 2026-12-02, specifying the margin panel's ligand card: *"Include
/// calculated MW, TPSA, cLogP, and any other useful information that is
/// easy to calculate or precomputed in the PDB via API"*, beside a card
/// from his own BoltzMaker reading `MW 488 · cLogP 3.3 · TPSA 107`.
///
/// **THE WEIGHT NEEDS NOTHING FETCHED.** `_chem_comp.formula` is in every
/// mmCIF that mentions a component — `C10 H16 N5 O13 P3` for ATP — and
/// `ComponentRef.formula` has carried it since the reader was written.
/// **Nothing ever read it**, which is this project's commonest defect and
/// the second one this panel has turned up: the field was parsed, stored,
/// and consumed by no one.
///
/// TPSA and cLogP are different in kind. Both need a connection table —
/// which atom is bonded to which, with orders and hydrogen counts — and a
/// coordinate file states none of that for a ligand. They come from the
/// Chemical Component Dictionary, and they live elsewhere; this file is
/// the part that is honest offline.
public struct ChemicalFormula: Sendable, Equatable {

    /// The counts by element symbol, as written — `["C": 10, "H": 16, …]`.
    /// Symbols keep the file's capitalisation rules (`Cl`, not `CL`), so a
    /// reader comparing this with the formula string sees the same thing.
    public let counts: [String: Int]

    /// The formula as the file wrote it, for showing beside the number.
    public let text: String

    public init?(_ text: String) {
        guard let counts = Self.parse(text), !counts.isEmpty else {
            return nil
        }
        self.counts = counts
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Total atoms, hydrogens included.
    public var atomCount: Int { counts.values.reduce(0, +) }

    /// Atoms other than hydrogen — the count a medicinal chemist means by
    /// "heavy atom count", and one of the numbers worth putting on the card.
    public var heavyAtomCount: Int {
        counts.reduce(0) { $0 + ($1.key.uppercased() == "H" ? 0 : $1.value) }
    }

    /// **THE MONOISOTOPIC-FREE ANSWER: standard atomic weights.**
    ///
    /// The number on a PDB component page and the one a chemist quotes is
    /// the average over natural isotope abundance, not the monoisotopic
    /// mass — ATP is 507.18, not 506.996. Those differ by half a unit on a
    /// small molecule and by a great deal on a protein, so which one this
    /// is has to be stated rather than left to the reader.
    ///
    /// Nil when the formula names an element this table does not carry:
    /// a weight of zero for an unknown element would quietly understate
    /// the mass, which is the plausible wrong answer R2 forbids in a
    /// number people compare against a database.
    public var molecularWeight: Double? {
        var total = 0.0
        for (symbol, n) in counts {
            guard let w = Self.weights[symbol.uppercased()] else { return nil }
            total += w * Double(n)
        }
        return total
    }

    /// The element this formula names that has no standard weight here, if
    /// any — so a refusal can say WHICH element rather than only that it
    /// failed.
    public var unweighable: String? {
        counts.keys.first { Self.weights[$0.uppercased()] == nil }
    }

    // MARK: - parsing

    /// **THE mmCIF SPELLING, which is spaced and not Hill-compressed.**
    ///
    /// `_chem_comp.formula` is written `C10 H16 N5 O13 P3`: element symbol,
    /// optional count, separated by spaces. A count of one is written as a
    /// bare symbol (`C5 H5 N5 O`). A charge follows as a standalone number,
    /// with the sign **optional**: arginine is `C6 H15 N4 O2 1` and a
    /// manganese ion is `Mn 2`. Those are not atoms, and reading the `1` as
    /// an element count would add an atom of nothing to a quarter of the
    /// standard residues.
    ///
    /// Parsed without assuming the spaces, because a few entries run the
    /// symbols together, and the tokenizer that handles the spaced form
    /// handles the compressed one for free.
    static func parse(_ text: String) -> [String: Int]? {
        var counts: [String: Int] = [:]
        let chars = Array(text.trimmingCharacters(
            in: .whitespacesAndNewlines))
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == " " || c == "\t" { i += 1; continue }
            // A trailing charge: `1+`, `2-`, `+`, `-`. Not an element, and
            // not an error either — an entry may legitimately carry one.
            if c == "+" || c == "-" { i += 1; continue }
            if c.isNumber {
                // **A STANDALONE NUMBER IS THE CHARGE, AND THE SIGN IS
                // OPTIONAL.** The dictionary writes arginine as
                // `C6 H15 N4 O2 1` and a manganese ion as `Mn 2`, with no
                // `+` anywhere. Four components of 1ATP alone are written
                // this way, which is how the fixture test found it.
                //
                // It cannot be confused with a count: a count is adjacent
                // to its symbol (`C10`) and is consumed with it below, so
                // any number reached HERE was preceded by whitespace and
                // has no element in front of it.
                while i < chars.count, chars[i].isNumber { i += 1 }
                if i < chars.count, chars[i] == "+" || chars[i] == "-" {
                    i += 1
                }
                continue
            }
            guard c.isLetter else { return nil }
            // One capital, then any lower-case letters: `C`, `Cl`, `Fe`.
            var symbol = String(c)
            i += 1
            while i < chars.count, chars[i].isLowercase {
                symbol.append(chars[i])
                i += 1
            }
            var digits = ""
            while i < chars.count, chars[i].isNumber {
                digits.append(chars[i])
                i += 1
            }
            // **A BARE SYMBOL IS ONE ATOM**, which is how every formula in
            // the dictionary writes a single oxygen.
            let n = digits.isEmpty ? 1 : (Int(digits) ?? 0)
            guard n > 0 else { return nil }
            counts[symbol, default: 0] += n
        }
        return counts
    }

    /// Standard atomic weights, IUPAC 2021, for the elements that appear in
    /// the dictionary's components. Keyed upper-case to match
    /// `Element.z`'s own convention, so a lookup cannot miss on casing.
    ///
    /// Deliberately NOT derived from `Element.z`: that table is atomic
    /// numbers and a weight is not derivable from one. An element present
    /// there and absent here returns nil above rather than a guess.
    static let weights: [String: Double] = [
        "H": 1.008, "D": 2.014, "HE": 4.0026,
        "LI": 6.94, "BE": 9.0122, "B": 10.81, "C": 12.011, "N": 14.007,
        "O": 15.999, "F": 18.998, "NE": 20.180,
        "NA": 22.990, "MG": 24.305, "AL": 26.982, "SI": 28.085,
        "P": 30.974, "S": 32.06, "CL": 35.45, "AR": 39.948,
        "K": 39.098, "CA": 40.078, "SC": 44.956, "TI": 47.867,
        "V": 50.942, "CR": 51.996, "MN": 54.938, "FE": 55.845,
        "CO": 58.933, "NI": 58.693, "CU": 63.546, "ZN": 65.38,
        "GA": 69.723, "GE": 72.630, "AS": 74.922, "SE": 78.971,
        "BR": 79.904, "KR": 83.798,
        "RB": 85.468, "SR": 87.62, "Y": 88.906, "ZR": 91.224,
        "NB": 92.906, "MO": 95.95, "TC": 98.0, "RU": 101.07,
        "RH": 102.91, "PD": 106.42, "AG": 107.87, "CD": 112.41,
        "IN": 114.82, "SN": 118.71, "SB": 121.76, "TE": 127.60,
        "I": 126.90, "XE": 131.29,
        "CS": 132.91, "BA": 137.33, "LA": 138.91, "CE": 140.12,
        "PR": 140.91, "ND": 144.24, "SM": 150.36, "EU": 151.96,
        "GD": 157.25, "TB": 158.93, "DY": 162.50, "HO": 164.93,
        "ER": 167.26, "TM": 168.93, "YB": 173.05, "LU": 174.97,
        "HF": 178.49, "TA": 180.95, "W": 183.84, "RE": 186.21,
        "OS": 190.23, "IR": 192.22, "PT": 195.08, "AU": 196.97,
        "HG": 200.59, "TL": 204.38, "PB": 207.2, "BI": 208.98,
        "TH": 232.04, "PA": 231.04, "U": 238.03,
    ]
}
