import Foundation

/// **TOPOLOGICAL POLAR SURFACE AREA, by Ertl's published table.**
///
/// Ertl, Rohde and Selzer, *Fast Calculation of Molecular Polar Surface
/// Area as a Sum of Fragment-Based Contributions and Its Application to
/// the Prediction of Drug Transport Properties*, J. Med. Chem. 2000, 43,
/// 3714–3717. Every number below is from that paper's table, and none of
/// it is fitted here.
///
/// Marc, 2026-12-02, having asked for the card's `TPSA 107` and then:
/// *"Implement the published method"*.
///
/// **NITROGEN AND OXYGEN IS THE FIGURE; SULFUR AND PHOSPHORUS IS A
/// VARIANT, and the difference is the whole of a confusion worth writing
/// down.** The classic TPSA — what the literature means by the term, what
/// Lipinski-style filters use, and what Ertl's own abstract reports — sums
/// nitrogen and oxygen only. PubChem publishes the S- and P-inclusive
/// figure. On dasatinib the two are 106.5 and 134.75, and quoting one
/// while naming the other is how a reader concludes a tool is broken:
/// I did exactly that to Marc before working it through by hand.
///
/// So `value` is N and O, `includingSulfurAndPhosphorus` is the other, and
/// `method` names which is which so a card can print it beside the number.
///
/// **IT NEEDS A CONNECTION TABLE, which is why this takes a
/// `ChemComponent` and not a `Structure`.** Every contribution below is
/// keyed on an atom's bonds, its hydrogens and its charge, and a crystal
/// structure states none of the three for a ligand.
public enum PolarSurfaceArea {

    public struct Result: Sendable, Equatable {
        /// Å², nitrogen and oxygen only. The number a medicinal chemist
        /// means by TPSA.
        public let value: Double
        /// Å², with sulfur and phosphorus added. What PubChem publishes.
        public let includingSulfurAndPhosphorus: Double
        /// Atoms whose environment is not in Ertl's table at all.
        ///
        /// **R2: THESE ARE NAMED, NOT SKIPPED.** The table does not cover
        /// every environment a dictionary entry can contain, and silently
        /// contributing zero for one would understate the polar surface of
        /// exactly the unusual molecules somebody is looking a number up
        /// for. A card showing a TPSA with unmatched atoms must say so.
        public let unmatched: [String]
        /// The citation, for printing beside the figure.
        public var method: String {
            "Ertl 2000, N and O"
        }
    }

    /// **THE TABLE, verbatim.** Keyed by the fingerprint `key` builds
    /// below: element, hydrogen count, formal charge, aromaticity and the
    /// counts of single, double and triple bonds to heavy atoms.
    ///
    /// Three-membered-ring nitrogens and oxygens have their own rows in
    /// the paper (3.01 and 12.53 against 3.24 and 9.23); they are keyed on
    /// `ring3` below, which is the one piece of topology the fingerprint
    /// carries beyond an atom's immediate bonds.
    static let table: [Key: Double] = [
        // --- nitrogen, neutral, not aromatic
        Key(z: 7, h: 0, charge: 0, aromatic: false, single: 3, double: 0, triple: 0): 3.24,
        Key(z: 7, h: 0, charge: 0, aromatic: false, single: 1, double: 1, triple: 0): 12.36,
        Key(z: 7, h: 0, charge: 0, aromatic: false, single: 0, double: 0, triple: 1): 23.79,
        Key(z: 7, h: 0, charge: 0, aromatic: false, single: 1, double: 2, triple: 0): 11.68,
        Key(z: 7, h: 0, charge: 0, aromatic: false, single: 0, double: 1, triple: 1): 13.60,
        Key(z: 7, h: 0, charge: 0, aromatic: false, single: 3, double: 0, triple: 0, ring3: true): 3.01,
        Key(z: 7, h: 1, charge: 0, aromatic: false, single: 2, double: 0, triple: 0): 12.03,
        Key(z: 7, h: 1, charge: 0, aromatic: false, single: 2, double: 0, triple: 0, ring3: true): 21.94,
        Key(z: 7, h: 1, charge: 0, aromatic: false, single: 0, double: 1, triple: 0): 23.85,
        Key(z: 7, h: 2, charge: 0, aromatic: false, single: 1, double: 0, triple: 0): 26.02,
        // --- nitrogen, cationic
        Key(z: 7, h: 0, charge: 1, aromatic: false, single: 4, double: 0, triple: 0): 0.00,
        Key(z: 7, h: 0, charge: 1, aromatic: false, single: 2, double: 1, triple: 0): 3.01,
        Key(z: 7, h: 0, charge: 1, aromatic: false, single: 1, double: 0, triple: 1): 4.36,
        Key(z: 7, h: 1, charge: 1, aromatic: false, single: 3, double: 0, triple: 0): 4.44,
        Key(z: 7, h: 1, charge: 1, aromatic: false, single: 1, double: 1, triple: 0): 13.97,
        Key(z: 7, h: 2, charge: 1, aromatic: false, single: 2, double: 0, triple: 0): 16.61,
        Key(z: 7, h: 2, charge: 1, aromatic: false, single: 0, double: 1, triple: 0): 25.59,
        Key(z: 7, h: 3, charge: 1, aromatic: false, single: 1, double: 0, triple: 0): 27.64,
        // --- nitrogen, aromatic
        Key(z: 7, h: 0, charge: 0, aromatic: true, single: 0, double: 0, triple: 0, aromaticBonds: 2): 12.89,
        Key(z: 7, h: 0, charge: 0, aromatic: true, single: 0, double: 0, triple: 0, aromaticBonds: 3): 4.41,
        Key(z: 7, h: 0, charge: 0, aromatic: true, single: 1, double: 0, triple: 0, aromaticBonds: 2): 4.93,
        Key(z: 7, h: 0, charge: 0, aromatic: true, single: 0, double: 1, triple: 0, aromaticBonds: 2): 8.39,
        Key(z: 7, h: 1, charge: 0, aromatic: true, single: 0, double: 0, triple: 0, aromaticBonds: 2): 15.79,
        Key(z: 7, h: 0, charge: 1, aromatic: true, single: 0, double: 0, triple: 0, aromaticBonds: 3): 4.10,
        Key(z: 7, h: 1, charge: 1, aromatic: true, single: 0, double: 0, triple: 0, aromaticBonds: 2): 14.14,
        // --- oxygen
        Key(z: 8, h: 0, charge: 0, aromatic: false, single: 2, double: 0, triple: 0): 9.23,
        Key(z: 8, h: 0, charge: 0, aromatic: false, single: 2, double: 0, triple: 0, ring3: true): 12.53,
        Key(z: 8, h: 0, charge: 0, aromatic: false, single: 0, double: 1, triple: 0): 17.07,
        Key(z: 8, h: 1, charge: 0, aromatic: false, single: 1, double: 0, triple: 0): 20.23,
        Key(z: 8, h: 0, charge: -1, aromatic: false, single: 1, double: 0, triple: 0): 23.06,
        Key(z: 8, h: 0, charge: 0, aromatic: true, single: 0, double: 0, triple: 0, aromaticBonds: 2): 13.14,
        // --- sulfur, the extended set
        Key(z: 16, h: 0, charge: 0, aromatic: false, single: 2, double: 0, triple: 0): 25.30,
        Key(z: 16, h: 0, charge: 0, aromatic: false, single: 0, double: 1, triple: 0): 32.09,
        Key(z: 16, h: 0, charge: 0, aromatic: false, single: 2, double: 1, triple: 0): 19.21,
        Key(z: 16, h: 0, charge: 0, aromatic: false, single: 2, double: 2, triple: 0): 8.38,
        Key(z: 16, h: 1, charge: 0, aromatic: false, single: 1, double: 0, triple: 0): 38.80,
        Key(z: 16, h: 0, charge: 0, aromatic: true, single: 0, double: 0, triple: 0, aromaticBonds: 2): 28.24,
        Key(z: 16, h: 0, charge: 0, aromatic: true, single: 0, double: 1, triple: 0, aromaticBonds: 2): 21.70,
        // --- phosphorus, the extended set
        Key(z: 15, h: 0, charge: 0, aromatic: false, single: 3, double: 0, triple: 0): 13.59,
        Key(z: 15, h: 1, charge: 0, aromatic: false, single: 2, double: 1, triple: 0): 23.47,
        Key(z: 15, h: 0, charge: 0, aromatic: false, single: 3, double: 1, triple: 0): 9.81,
        Key(z: 15, h: 0, charge: 0, aromatic: false, single: 1, double: 1, triple: 0): 34.14,
    ]

    /// An atom's environment, as the table keys it.
    struct Key: Hashable, Sendable {
        let z: UInt8
        let h: Int
        let charge: Int
        let aromatic: Bool
        let single: Int
        let double: Int
        let triple: Int
        var aromaticBonds: Int = 0
        /// In a three-membered ring, which the paper gives its own rows.
        var ring3: Bool = false
    }

    /// **THE POLAR SURFACE OF A COMPONENT.**
    public static func of(_ c: ChemComponent) -> Result {
        let h = c.hydrogenCounts()
        let neighbours = c.neighbours()
        let small = threeMemberedRingAtoms(c, neighbours: neighbours)
        var nitrogenOxygen = 0.0
        var sulfurPhosphorus = 0.0
        var unmatched: [String] = []
        for i in c.atoms.indices {
            let atom = c.atoms[i]
            guard [7, 8, 15, 16].contains(atom.elementZ) else { continue }
            var single = 0, double = 0, triple = 0, aromatic = 0
            for bond in neighbours[i] {
                let other = c.other(bond, than: i)
                // Hydrogens are counted as hydrogens, not as single bonds:
                // the table keys them separately and counting both would
                // match no row.
                guard c.atoms[other].elementZ != 1 else { continue }
                // **THE FLAG, NOT THE ORDER.** The dictionary writes ring
                // bonds in KEKULÉ form — `N9 C8 SING Y`, `C8 N7 DOUB Y` —
                // so every aromatic nitrogen reaches here looking like an
                // ordinary single-and-double one and matches no aromatic
                // row at all. Measured before this line existed: ATP's N1,
                // N3, N7 and N9 and dasatinib's thiazole and pyrimidine
                // nitrogens all came back unmatched, and the two figures
                // were 235.53 and 67.84 against published 279 and 106.51.
                //
                // `pdbx_aromatic_flag` on the BOND is what says the bond is
                // in an aromatic ring, and it is the thing Ertl's `:` means.
                if bond.isAromatic {
                    aromatic += 1
                    continue
                }
                switch bond.order {
                case .single:   single += 1
                case .double:   double += 1
                case .triple:   triple += 1
                case .aromatic: aromatic += 1
                }
            }
            let key = Key(z: atom.elementZ, h: h[i], charge: atom.charge,
                          aromatic: atom.isAromatic || aromatic > 0,
                          single: single, double: double, triple: triple,
                          aromaticBonds: aromatic,
                          ring3: small.contains(i))
            guard let contribution = table[key] ?? table[withoutRing3(key)]
            else {
                unmatched.append(atom.id)
                continue
            }
            if atom.elementZ == 7 || atom.elementZ == 8 {
                nitrogenOxygen += contribution
            } else {
                sulfurPhosphorus += contribution
            }
        }
        return Result(value: nitrogenOxygen,
                      includingSulfurAndPhosphorus:
                        nitrogenOxygen + sulfurPhosphorus,
                      unmatched: unmatched)
    }

    /// The same environment outside a three-membered ring. Tried second,
    /// so an atom in a small ring whose exact row the paper does not give
    /// falls back to the ordinary contribution rather than going unmatched.
    private static func withoutRing3(_ k: Key) -> Key {
        var out = k
        out.ring3 = false
        return out
    }

    /// **WHICH ATOMS SIT IN A THREE-MEMBERED RING**, which is the only
    /// topology beyond an atom's own bonds that the table needs: an
    /// aziridine nitrogen contributes 3.01 where an ordinary tertiary
    /// amine contributes 3.24, and an epoxide oxygen 12.53 against an
    /// ether's 9.23.
    ///
    /// Found directly — two neighbours of an atom that are bonded to each
    /// other — rather than through a ring perception pass, because that is
    /// the entire question and a general ring finder would be a larger
    /// thing to get wrong.
    static func threeMemberedRingAtoms(
        _ c: ChemComponent, neighbours: [[ChemComponent.Bond]]) -> Set<Int> {
        var bonded = Set<Int64>()
        for b in c.bonds {
            bonded.insert(Int64(min(b.a, b.b)) << 32 | Int64(max(b.a, b.b)))
        }
        func isBonded(_ a: Int, _ b: Int) -> Bool {
            bonded.contains(Int64(min(a, b)) << 32 | Int64(max(a, b)))
        }
        var out = Set<Int>()
        for i in c.atoms.indices {
            let heavy = neighbours[i].map { c.other($0, than: i) }
                .filter { c.atoms[$0].elementZ != 1 }
            guard heavy.count >= 2 else { continue }
            for x in 0..<(heavy.count - 1) {
                for y in (x + 1)..<heavy.count where isBonded(heavy[x], heavy[y]) {
                    out.insert(i)
                    out.insert(heavy[x])
                    out.insert(heavy[y])
                }
            }
        }
        return out
    }
}
