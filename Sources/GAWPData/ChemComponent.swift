import Foundation

/// **A LIGAND'S CHEMISTRY, which a coordinate file does not carry.**
///
/// Marc, 2026-12-02, on the margin panel's ligand card: an annotated 2-D
/// depiction with *"calculated MW, TPSA, cLogP"*. The weight comes from the
/// entry's own `_chem_comp.formula` and needs nothing fetched — see
/// `ChemicalFormula`. **Everything else needs a connection table**, and an
/// mmCIF of a structure states none for a ligand: it gives atoms and
/// coordinates, no bond orders, no aromaticity, and for an X-ray entry no
/// hydrogens at all. GAWP infers bonds from distance (`BondInference`),
/// which is enough to draw sticks and not enough to type an atom.
///
/// The Chemical Component Dictionary has all of it, keyed by the same
/// three-letter code the file already names. `Connectors.ccd` has pointed
/// at it since the connector list was written, as an **accession** egress
/// class — `DATASOURCES.md` §1.2's "lookups by accession are a different
/// egress class from posting a sequence" — and nothing had ever read what
/// it returns.
///
/// **WHAT IT IS NOT.** This is the dictionary's idealised component, not
/// the copy in the file in front of you: the dictionary has every hydrogen
/// and the entry may have none, and the dictionary's conformer is not the
/// bound pose. For geometry, use the structure. For chemistry — what is
/// bonded to what, with what order — use this.
public struct ChemComponent: Sendable, Equatable {

    public struct Atom: Sendable, Equatable {
        /// `PG`, `O1G`, `C5'` — the name the structure's own atoms carry,
        /// so a dictionary atom can be matched to a modelled one.
        public let id: String
        /// Atomic number, through `Element.number`. 0 when the dictionary
        /// names an element this build does not know, which is loud by
        /// being zero rather than silently carbon.
        public let elementZ: UInt8
        public let element: String
        public let charge: Int
        public let isAromatic: Bool
        /// The dictionary's idealised conformer, in ångströms. Nil where
        /// the entry states none, which happens for a handful of entries.
        public let ideal: SIMD3<Float>?

        public init(id: String, elementZ: UInt8, element: String,
                    charge: Int, isAromatic: Bool, ideal: SIMD3<Float>?) {
            self.id = id
            self.elementZ = elementZ
            self.element = element
            self.charge = charge
            self.isAromatic = isAromatic
            self.ideal = ideal
        }
    }

    public enum BondOrder: String, Sendable, Equatable {
        case single, double, triple, aromatic
        /// The dictionary's spelling: `SING`, `DOUB`, `TRIP`, `AROM`.
        /// An order it does not recognise is nil rather than assumed
        /// single — a bond order guessed wrong changes an atom's type and
        /// therefore every property computed from it.
        init?(cif: String?) {
            switch cif?.uppercased() {
            case "SING": self = .single
            case "DOUB": self = .double
            case "TRIP": self = .triple
            case "AROM": self = .aromatic
            default: return nil
            }
        }
        /// For counting valence: aromatic counts as one and a half, which
        /// is what makes a pyridine nitrogen's hydrogen count come out
        /// right without perceiving Kekulé structures.
        public var valence: Double {
            switch self {
            case .single: 1
            case .double: 2
            case .triple: 3
            case .aromatic: 1.5
            }
        }
    }

    public struct Bond: Sendable, Equatable {
        /// Indices into `atoms`.
        public let a: Int
        public let b: Int
        public let order: BondOrder
        public let isAromatic: Bool

        public init(a: Int, b: Int, order: BondOrder, isAromatic: Bool) {
            self.a = a
            self.b = b
            self.order = order
            self.isAromatic = isAromatic
        }
    }

    public let id: String
    public let name: String?
    public let formula: String?
    /// `_chem_comp.formula_weight`, the dictionary's own figure.
    public let formulaWeight: Double?
    public let type: String?
    public let atoms: [Atom]
    public let bonds: [Bond]

    public init(id: String, name: String?, formula: String?,
                formulaWeight: Double?, type: String?,
                atoms: [Atom], bonds: [Bond]) {
        self.id = id
        self.name = name
        self.formula = formula
        self.formulaWeight = formulaWeight
        self.type = type
        self.atoms = atoms
        self.bonds = bonds
    }

    /// Atom index by its dictionary name.
    public var index: [String: Int] {
        var out: [String: Int] = [:]
        for (i, a) in atoms.enumerated() { out[a.id] = i }
        return out
    }

    /// The bonds at each atom, by atom index. Computed once by a caller
    /// that needs it rather than stored, because every consumer wants it
    /// in a different shape.
    public func neighbours() -> [[Bond]] {
        var out = [[Bond]](repeating: [], count: atoms.count)
        for b in bonds {
            guard b.a < out.count, b.b < out.count else { continue }
            out[b.a].append(b)
            out[b.b].append(b)
        }
        return out
    }

    /// The atom at the other end of a bond from `atom`.
    public func other(_ bond: Bond, than atom: Int) -> Int {
        bond.a == atom ? bond.b : bond.a
    }

    /// **HOW MANY HYDROGENS EACH HEAVY ATOM CARRIES**, counted from the
    /// dictionary's own explicit hydrogens.
    ///
    /// This is the number TPSA and the atom typing need, and the reason
    /// they cannot be computed from a structure file: an X-ray entry has
    /// no hydrogens, so every nitrogen would look like it had none and
    /// every polar surface would come out wrong in the same direction.
    ///
    /// Counted rather than inferred from valence: the dictionary states
    /// them, and inferring is where an implementation starts disagreeing
    /// with the database it is quoting.
    public func hydrogenCounts() -> [Int] {
        var out = [Int](repeating: 0, count: atoms.count)
        for bond in bonds {
            guard bond.a < atoms.count, bond.b < atoms.count else { continue }
            if atoms[bond.a].elementZ == 1 { out[bond.b] += 1 }
            if atoms[bond.b].elementZ == 1 { out[bond.a] += 1 }
        }
        return out
    }

    /// The heavy atoms' indices, in the dictionary's order.
    public var heavyAtoms: [Int] {
        atoms.indices.filter { atoms[$0].elementZ != 1 }
    }

    // MARK: - reading

    /// Reads a component from the dictionary's own mmCIF.
    ///
    /// Nil when the block carries no `_chem_comp_atom` loop, which is what
    /// an error page or a truncated download looks like — and is a
    /// different thing from a component with no atoms, which does not
    /// exist.
    /// The dictionary writes its flags as `Y` and `N`.
    private static func isY(_ flag: String?) -> Bool {
        flag?.uppercased() == "Y"
    }

    public static func read(_ block: CIFDataBlock) -> ChemComponent? {
        guard let atomRows = block["chem_comp_atom"], atomRows.rowCount > 0
        else { return nil }
        let header = block["chem_comp"]
        var atoms: [Atom] = []
        var byName: [String: Int] = [:]
        for r in 0..<atomRows.rowCount {
            guard let id = atomRows.string("atom_id", r) else { continue }
            let symbol = atomRows.string("type_symbol", r)
            // **THE IDEAL CONFORMER, NOT THE MODEL ONE.** `model_Cartn_*`
            // is one deposited copy of the component and carries whatever
            // pose that entry had; `pdbx_model_Cartn_*_ideal` is the
            // dictionary's own clean geometry, which is what a depiction
            // and a bond-length sanity check want.
            let x = atomRows.float("pdbx_model_Cartn_x_ideal", r)
            let y = atomRows.float("pdbx_model_Cartn_y_ideal", r)
            let z = atomRows.float("pdbx_model_Cartn_z_ideal", r)
            let ideal: SIMD3<Float>? = (x != nil && y != nil && z != nil)
                ? SIMD3(x!, y!, z!) : nil
            byName[id] = atoms.count
            atoms.append(Atom(
                id: id,
                elementZ: Element.number(symbol),
                element: symbol ?? "",
                charge: atomRows.int("charge", r) ?? 0,
                isAromatic: isY(atomRows.string("pdbx_aromatic_flag", r)),
                ideal: ideal))
        }
        var bonds: [Bond] = []
        if let bondRows = block["chem_comp_bond"] {
            for r in 0..<bondRows.rowCount {
                guard let n1 = bondRows.string("atom_id_1", r),
                      let n2 = bondRows.string("atom_id_2", r),
                      let a = byName[n1], let b = byName[n2],
                      // **AN UNRECOGNISED ORDER IS DROPPED, NOT GUESSED.**
                      // Assuming single would change the atom type at both
                      // ends and every property computed from it. A bond
                      // missing from the table is visible; a bond with the
                      // wrong order is not.
                      let order = BondOrder(
                        cif: bondRows.string("value_order", r))
                else { continue }
                bonds.append(Bond(
                    a: a, b: b, order: order,
                    isAromatic: isY(
                        bondRows.string("pdbx_aromatic_flag", r))))
            }
        }
        return ChemComponent(
            id: header?.string("id", 0) ?? block.name,
            name: header?.string("name", 0),
            formula: header?.string("formula", 0),
            formulaWeight: header?.value("formula_weight", 0)?.double,
            type: header?.string("type", 0),
            atoms: atoms, bonds: bonds)
    }

    public static func read(text: String) throws -> ChemComponent? {
        read(try CIFDocument.parse(text).first)
    }
}
