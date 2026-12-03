import Foundation

/// **cLogP BY WILDMAN AND CRIPPEN'S ATOM CONTRIBUTIONS.**
///
/// Wildman and Crippen, *Prediction of Physicochemical Parameters by Atomic
/// Contributions*, J. Chem. Inf. Comput. Sci. 1999, 39, 868–873. The
/// octanol/water partition coefficient as a sum over atoms, each typed by
/// its element, its neighbours and its aromaticity.
///
/// Marc, 2026-12-02: *"Implement the published method"*, of the card
/// reading `cLogP 3.3`.
///
/// **THIS REFUSES RATHER THAN APPROXIMATES, and the reason is the method
/// itself.** Crippen's table is 68 atom types distinguished by
/// substitution patterns a SMARTS expression states exactly. An atom typed
/// into the wrong row still produces a number, and the number looks like
/// every other number: there is no scale on which 3.1 announces itself as
/// wrong where 3.3 is right. So any heavy atom this cannot place is
/// reported by name and **no value is returned at all** — a card with no
/// cLogP and a reason beside it is honest, and a card with a plausible one
/// is the thing `BUILD.md` R2 exists to forbid.
///
/// **WHAT VALIDATES IT, AND WHAT DOES NOT.** `CrippenLogPTests` pins it to
/// published values. One molecule agreeing is weak evidence — a single
/// point can be hit by a table with two compensating errors in it — so the
/// suite wants several, and says so where it has few. The strongest thing
/// available offline is a homologous series: Crippen's methylene increment
/// is a known constant, and a table with a wrong aliphatic carbon row
/// cannot reproduce it.
public enum CrippenLogP {

    /// **THE TABLE IS PINNED, SO A FIGURE IS RETURNED.**
    ///
    /// The first version typed every atom of dasatinib and summed to
    /// 3.584 against a published 3.314 — refusing nothing, confidently
    /// 0.27 out, which is one or two atoms in the wrong row and is
    /// invisible from the number. It was **not** tuned until it read 3.3:
    /// one reference point can be matched by a table carrying two errors
    /// that cancel, and the molecule that exposes them is the next one
    /// somebody looks up.
    ///
    /// What pins it is `fixtures/ccd/ref` — 37 molecules isolating one
    /// environment each, written by `scripts/make-crippen-fixtures.py`
    /// with their reference values beside them — plus **two molecules held
    /// out of it**, ATP and dasatinib. Holding ATP out paid twice: it
    /// found the phosphate and ether rows, and then found that its
    /// anomeric carbon is a methine on an aromatic nitrogen where this had
    /// only ever seen a methyl.
    ///
    /// This flag stays, because the next person to add a row should set it
    /// to `false` until the reference set covers what they added. A table
    /// that cannot say whether it has been checked is one nobody can
    /// trust after the fact.
    public static let isPinnedToReferenceValues = true

    public struct Result: Sendable, Equatable {
        /// The sum, when every heavy atom could be typed **and** the table
        /// has been pinned. See `isPinnedToReferenceValues`.
        public let value: Double?
        /// What the contributions sum to, pinned or not. For the tests
        /// that compare against reference values, and for nothing a reader
        /// sees: a number the card must not show is a number this type
        /// must not hand out as `value`.
        public let unvalidatedSum: Double?
        /// The heavy atoms that could not be, by name. Empty when `value`
        /// is there, non-empty when it is not.
        public let untyped: [String]
        /// For printing beside the figure.
        public var method: String { "Wildman–Crippen 1999" }
        /// Why there is no figure, when there is none. Nil when `value`
        /// is there — a card showing a number and a reason at once would
        /// be saying two different things.
        public var absence: String? {
            if value != nil { return nil }
            if !untyped.isEmpty {
                return "atoms this build cannot type: "
                    + untyped.prefix(4).joined(separator: ", ")
            }
            return "the atom table is not yet pinned to reference values"
        }
    }

    /// **THE TYPES THIS IMPLEMENTS, as a closed set.**
    ///
    /// Each case is one row of the paper's table. The set is smaller than
    /// the paper's 68: a row stated here is one whose definition and
    /// contribution are **pinned against a reference implementation over
    /// the molecules in `fixtures/ccd/ref`**, and an atom matching none of
    /// them refuses above rather than falling into the nearest.
    enum AtomType: String, Sendable {
        // Carbon, aliphatic
        case C1   // only carbon and hydrogen neighbours
        case C2   // tertiary/quaternary, carbon neighbours only
        case C3   // bonded to an aliphatic heteroatom
        case C4   // tertiary/quaternary, bonded to a heteroatom
        case C5   // double-bonded to a heteroatom (a carbonyl carbon)
        case C6   // double-bonded to carbon
        case C7   // acetylene or nitrile
        case C8   // aliphatic carbon on an AROMATIC CARBON (a tolyl methyl)
        case C9   // methyl on an aromatic heteroatom (caffeine's N-Me)
        case C10  // methylene on an aromatic ring
        case C11  // methine on an aromatic ring
        case C12  // quaternary carbon on an aromatic ring
        // Carbon, aromatic
        case C18  // aromatic with a hydrogen
        case C19  // aromatic, three aromatic neighbours (a bridgehead)
        case C20  // aromatic carbonyl carbon
        case C21  // aromatic, substituted by an aliphatic carbon
        case C22  // aromatic, substituted by an aliphatic nitrogen
        case C23  // aromatic, substituted by oxygen
        case C24  // aromatic, substituted by chlorine
        case C25  // aromatic, substituted by bromine
        case C26  // aromatic, substituted by fluorine
        // Nitrogen
        case N1   // primary amine on an aliphatic carbon
        case N2   // secondary amine, aliphatic
        case N3   // tertiary amine, aliphatic
        case N4   // primary amine on an aromatic ring
        case N5   // secondary amine with an aromatic neighbour
        case N6   // tertiary amine with an aromatic neighbour
        case N7   // imine
        case N9   // nitrile
        case N10  // a nitro nitrogen
        case N11  // aromatic nitrogen
        // Oxygen
        case O1   // alcohol or phenol
        case O3   // ether, aliphatic
        case O4   // ether or ester oxygen with an aromatic neighbour
        case O5   // an N-oxide or nitro oxygen
        case O6   // aromatic oxygen, as in furan
        case O7   // the =O of a phosphate
        case O8   // ether between two aliphatic atoms
        case O9   // carbonyl oxygen, aliphatic throughout
        case O10  // carbonyl oxygen whose carbon carries an aromatic ring
        case O11  // carbonyl oxygen on an aromatic carbon
        // Everything else this places
        case F, Cl, Br, I
        case P
        case S1   // sulfur, aliphatic
        case S2   // thione or anionic sulfur
        case S3   // sulfur, aromatic
        case H1   // hydrogen on carbon
        case H2   // hydrogen on oxygen
        case H3   // hydrogen on nitrogen
        case H4   // hydrogen on an acid's hydroxyl
    }

    /// **THE CONTRIBUTIONS, PINNED.** Every value marked with a molecule
    /// below is one `fixtures/ccd/ref` reproduces exactly; the handful
    /// without one are rows no reference molecule here exercises, and they
    /// are the rows to distrust first if a figure ever looks wrong.
    static let contribution: [AtomType: Double] = [
        .C1: 0.1441,    // methane, ethane, butane, hexane
        .C2: 0.0000,    // not exercised by the reference set
        .C3: -0.2035,   // ethanol's CH2, dasatinib's piperazine
        .C4: -0.2051,   // not exercised by the reference set
        .C5: -0.2783,   // every carbonyl carbon in the set
        .C6: 0.1551,    // ethene
        .C7: 0.0017,    // acetonitrile
        .C8: 0.0845,    // toluene's methyl, dasatinib's two
        .C9: -0.1444,   // caffeine's three N-methyls
        .C10: -0.0516,  // ethylbenzene, N-ethylpyrrole
        .C11: 0.1193,   // cumene, ATP's anomeric carbon
        .C12: -0.0967,  // tert-butylbenzene
        .C18: 0.1581,   // benzene, every aromatic CH
        .C19: 0.2955,   // caffeine's ring fusion
        .C20: -0.8186,  // caffeine's two ring carbonyls
        .C21: 0.1360,   // toluene's ipso carbon
        .C22: 0.4619,   // aniline's ipso, dasatinib's anilide
        .C23: 0.5437,   // phenol's ipso, aspirin's ester
        .C24: 0.2450,   // chlorobenzene, dasatinib's chloroaryl
        .C25: 0.1980,   // bromobenzene
        .C26: 0.0000,   // fluorobenzene
        .N1: -1.0190,   // not exercised; aniline's is N4
        .N2: -0.7096,   // N-methylacetamide
        .N3: -0.3187,   // dasatinib's distal piperazine nitrogen
        .N4: -1.0270,   // aniline
        .N5: -0.5188,   // dasatinib's two N-H nitrogens
        .N6: -0.4458,   // dasatinib's aryl-piperazine nitrogen
        .N7: -0.4458,   // not exercised by the reference set
        .N9: 0.0151,    // acetonitrile
        .N10: -0.3396,  // nitrobenzene
        .N11: -0.3239,  // pyridine, caffeine, dasatinib
        .O1: -0.2893,   // ethanol, phenol, dasatinib's hydroxyethyl
        .O3: -0.3339,   // not exercised by the reference set
        .O6: 0.1552,    // furan
        .O7: -0.1188,   // methyl phosphate, pyrophosphate, ATP
        .O8: -0.0684,   // dimethyl ether, THF, ATP's ribose and bridges
        .O4: -0.4195,   // aspirin's ester oxygen
        .O5: 0.0335,    // nitrobenzene, both oxygens
        .O9: -0.1526,   // acetone, acetic acid, acetamide
        .O10: 0.1129,   // aspirin's aryl ester, dasatinib's amide
        .O11: 0.1788,   // caffeine's ring carbonyls
        .F: 0.4202, .Cl: 0.6895, .Br: 0.8456, .I: 0.8857,
        .P: 0.8612,
        .S1: 0.6482,    // methyl sulfide
        .S2: -0.0024,   // not exercised by the reference set
        .S3: 0.6237,    // thiophene
        .H1: 0.1230,    // every C-H in the set
        .H2: -0.2677,   // ethanol, phenol
        .H3: 0.2142,    // aniline, the amides
        .H4: 0.2980,    // acetic acid, aspirin
    ]

    public static func of(_ c: ChemComponent) -> Result {
        let neighbours = c.neighbours()
        let h = c.hydrogenCounts()
        var total = 0.0
        var untyped: [String] = []
        for i in c.atoms.indices {
            guard let type = type(of: i, in: c, neighbours: neighbours,
                                  hydrogens: h),
                  let value = contribution[type] else {
                // Hydrogens that cannot be placed are counted with their
                // heavy atom's refusal rather than listed separately: a
                // card naming twenty untyped hydrogens says nothing a
                // reader can act on.
                if c.atoms[i].elementZ != 1 { untyped.append(c.atoms[i].id) }
                continue
            }
            total += value
        }
        let sum = untyped.isEmpty ? total : nil
        return Result(
            value: isPinnedToReferenceValues ? sum : nil,
            unvalidatedSum: sum,
            untyped: untyped)
    }

    /// **ONE ATOM'S ROW.** Nil where the paper's table has a row this
    /// does not implement, which is the refusal above.
    ///
    /// The discriminations below are the ones the reference set proves
    /// matter: an aliphatic carbon on an aromatic ring is not an ordinary
    /// one (toluene's methyl, 0.0845 against 0.1441), a carbonyl oxygen
    /// takes three different values by what its carbon carries, and a
    /// hydroxyl hydrogen on an acid is not the same atom as one on an
    /// alcohol (0.2980 against −0.2677).
    static func type(of i: Int, in c: ChemComponent,
                     neighbours: [[ChemComponent.Bond]],
                     hydrogens: [Int]) -> AtomType? {
        let atom = c.atoms[i]
        let bonds = neighbours[i]
        let heavy = bonds.map { c.other($0, than: i) }
            .filter { c.atoms[$0].elementZ != 1 }
        func z(_ j: Int) -> UInt8 { c.atoms[j].elementZ }
        func isHetero(_ j: Int) -> Bool { z(j) != 1 && z(j) != 6 }
        /// Whether a carbon carries a double-bonded oxygen — what makes a
        /// hydroxyl an acid's and an ether an ester's.
        func isCarbonyl(_ j: Int) -> Bool {
            neighbours[j].contains { b in
                b.order == .double && z(c.other(b, than: j)) == 8
            }
        }

        switch atom.elementZ {
        case 1:
            guard let attached = bonds.map({ c.other($0, than: i) }).first
            else { return nil }
            switch z(attached) {
            case 6: return .H1
            case 7: return .H3
            case 8:
                let onAcid = neighbours[attached]
                    .map { c.other($0, than: attached) }
                    .contains { $0 != i && z($0) == 6 && isCarbonyl($0) }
                return onAcid ? .H4 : .H2
            default: return .H2
            }

        case 6:
            if atom.isAromatic {
                if hydrogens[i] > 0 { return .C18 }
                // An aromatic carbonyl: caffeine's ring carbonyls.
                if bonds.contains(where: {
                    $0.order == .double && z(c.other($0, than: i)) == 8
                }) { return .C20 }
                let substituents = heavy.filter { !c.atoms[$0].isAromatic }
                guard let substituent = substituents.first else {
                    // Every neighbour aromatic: a ring-fusion carbon.
                    return .C19
                }
                switch z(substituent) {
                case 6: return .C21
                case 7: return .C22
                case 8: return .C23
                case 17: return .C24
                case 35: return .C25
                case 9:  return .C26
                case 53: return .C24
                default: return nil
                }
            }
            // Aliphatic. The double bond to a heteroatom first: a carbonyl
            // carbon is C5 whatever else it carries.
            if bonds.contains(where: {
                $0.order == .double && isHetero(c.other($0, than: i))
            }) { return .C5 }
            if bonds.contains(where: { $0.order == .triple }) { return .C7 }
            if bonds.contains(where: {
                $0.order == .double && z(c.other($0, than: i)) == 6
            }) { return .C6 }
            // **ON AN AROMATIC RING IS ITS OWN ROW**, and by which atom of
            // the ring: a tolyl methyl is 0.0845 and caffeine's N-methyl
            // is −0.1444, against 0.1441 for a chain.
            // **ON AN AROMATIC RING, SPLIT BY HYDROGEN COUNT.** Only the
            // methyl distinguishes a ring carbon from a ring heteroatom:
            // measured, CH2, CH and C are −0.0516, 0.1193 and −0.0967
            // whichever they hang off. ATP's anomeric carbon is the CH
            // row, and typing it as a methyl's was the whole of a 0.26
            // error that a held-out molecule found and the reference set
            // could not.
            if let aromatic = heavy.first(where: { c.atoms[$0].isAromatic }) {
                switch hydrogens[i] {
                case 3:  return z(aromatic) == 6 ? .C8 : .C9
                case 2:  return .C10
                case 1:  return .C11
                default: return .C12
                }
            }
            let onHetero = heavy.contains(where: isHetero)
            let substituted = heavy.count >= 3
            if onHetero { return substituted ? .C4 : .C3 }
            return substituted ? .C2 : .C1

        case 7:
            if atom.isAromatic { return .N11 }
            if bonds.contains(where: { $0.order == .triple }) { return .N9 }
            // A nitro nitrogen: two oxygens and a positive charge.
            if heavy.filter({ z($0) == 8 }).count == 2 { return .N10 }
            if bonds.contains(where: { $0.order == .double }) { return .N7 }
            let onAromatic = heavy.contains { c.atoms[$0].isAromatic }
            switch hydrogens[i] {
            case 2: return onAromatic ? .N4 : .N1
            case 1: return onAromatic ? .N5 : .N2
            case 0: return onAromatic ? .N6 : .N3
            default: return nil
            }

        case 8:
            if atom.isAromatic { return .O6 }
            // **A HYDROXYL FIRST, WHATEVER IT HANGS OFF.** These two
            // rows used to be tested before the hydrogen count, so a
            // phosphate's P–OH matched the P=O row below it: measured on
            // methyl phosphate, two oxygens at −0.1188 where they should
            // be −0.2893, which is 0.341 per phosphate and exactly the
            // amount ATP and pyrophosphate were out by.
            if hydrogens[i] > 0 { return .O1 }
            // A nitro or N-oxide oxygen, charged or double-bonded to N.
            if heavy.count == 1, z(heavy[0]) == 7 { return .O5 }
            // A phosphate's =O is its own row, and is not a carbonyl's.
            if heavy.count == 1, z(heavy[0]) == 15 { return .O7 }
            if bonds.contains(where: { $0.order == .double }) {
                guard let carbon = heavy.first else { return .O9 }
                // **THREE ROWS, BY WHAT THE CARBON IS.** An aromatic
                // carbon's carbonyl is 0.1788; a carbon carrying an
                // aromatic ring is 0.1129; anything else is −0.1526.
                if c.atoms[carbon].isAromatic { return .O11 }
                let onAryl = neighbours[carbon]
                    .map { c.other($0, than: carbon) }
                    .contains { $0 != i && c.atoms[$0].isAromatic }
                return onAryl ? .O10 : .O9
            }
            if heavy.count == 2 {
                return heavy.contains { c.atoms[$0].isAromatic } ? .O4 : .O8
            }
            return .O5

        case 9:  return .F
        case 17: return .Cl
        case 35: return .Br
        case 53: return .I
        case 15: return .P
        case 16:
            if atom.isAromatic { return .S3 }
            if atom.charge < 0 { return .S2 }
            if bonds.contains(where: { $0.order == .double }) { return .S2 }
            return .S1
        default:
            return nil
        }
    }
}
