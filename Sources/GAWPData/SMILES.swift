import Foundation
import CRDKitShim

/// **A SMILES STRING, READ BY RDKIT AND HANDED BACK AS A COMPONENT.**
///
/// GAWP already knows how to draw a `ChemComponent`: the ligand card lays it
/// out, the viewport builds spheres and sticks from its ideal coordinates,
/// and the selection grammar names its atoms. So a typed molecule becomes
/// one of those and every path downstream is the path that already works.
/// Nothing here is a second way of drawing a molecule.
///
/// **WHY RDKIT AND NOT A PARSER HERE.** SMILES is small enough to parse in
/// an afternoon and the parse is the easy half: what a figure needs is
/// coordinates, and getting a ring system, a stereocentre and a conformer
/// right is years of other people's work. The decision and its measurements
/// are in `Vendor/rdkit/README.md`.
///
/// It is worth being plain about what RDKit did NOT fix, since it was
/// chosen partly on that hope: the crowding on the ligand card. RDKit's own
/// depiction puts ATP's closest pair at 0.73 bond lengths, pyrophosphate's
/// at 0.73 and NAD's at 0.73 — the same numbers GAWP's own placer gives,
/// each a pair of oxygens four bonds apart on adjacent phosphorus atoms.
/// That is what a flat drawing of a polyphosphate looks like.
public enum SMILES {

    /// **THE MOLECULES THE SPLASH OFFERS, HERE SO THEY CAN BE TESTED.**
    ///
    /// The same reason the splash reads its accession chips from the
    /// bundle rather than hard-coding four: a chip that does not work is a
    /// false promise made at first contact. These are strings rather than
    /// files, so nothing can be missing — but a typo in one is the same
    /// broken door, and `SMILESTests` builds every one of them.
    ///
    /// Glucose is there to exercise a stereocentre, which is the part of
    /// SMILES a hand-written parser gets wrong and the reason RDKit is
    /// vendored at all.
    public static let examples: [(name: String, smiles: String)] = [
        ("aspirin", "CC(=O)Oc1ccccc1C(=O)O"),
        ("caffeine", "CN1C=NC2=C1C(=O)N(C)C(=O)N2C"),
        ("benzene", "c1ccccc1"),
        ("glucose", "OC[C@H]1OC(O)[C@H](O)[C@@H](O)[C@@H]1O"),
    ]

    /// What went wrong, in words a reader who typed the string can act on.
    /// RDKit's own message is carried through rather than replaced: it says
    /// which character it stopped at, which is the useful part.
    public struct Refusal: Error, Sendable, Equatable {
        public let smiles: String
        public let reason: String
        public var localizedDescription: String {
            "\(smiles) is not a molecule GAWP can build: \(reason)"
        }
    }

    /// The RDKit this build links, for the about box and for provenance: a
    /// drawing made by another version is another drawing.
    public static var engineVersion: String {
        String(cString: gawp_rdkit_version())
    }

    /// **A COMPONENT ID FROM THE STRING ITSELF.**
    ///
    /// The dictionary's ids are three characters and taken; a typed molecule
    /// needs one that cannot collide with ATP or HOH and that is the same
    /// every time the same string is typed, so a script replays to the same
    /// figure. `SMI` and eight hex digits of the canonical form does both.
    static func identifier(for canonical: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in canonical.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x0000_0100_0000_01b3
        }
        return "SMI" + String(format: "%08X", UInt32(truncatingIfNeeded: hash))
    }

    /// Reads `smiles` and returns it as a component, with three-dimensional
    /// coordinates in `ideal` when `embed` is true.
    ///
    /// **THE SEED IS FIXED AND THAT IS THE POINT.** ETKDG starts from random
    /// distances, so the same string embeds differently every call unless it
    /// is told not to. A figure that is rebuilt from its script must come
    /// back the same, so the seed is derived from the string and from
    /// nothing else.
    public static func component(_ smiles: String,
                                 embed: Bool = true) throws -> ChemComponent {
        let trimmed = smiles.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw Refusal(smiles: smiles,
                          reason: "there is no string here to read")
        }
        var seed: UInt32 = 2_166_136_261
        for byte in trimmed.utf8 {
            seed ^= UInt32(byte)
            seed &*= 16_777_619
        }
        guard let handle = gawp_mol_from_smiles(trimmed, embed ? 1 : 0, seed)
        else {
            throw Refusal(smiles: trimmed,
                          reason: "there was not enough memory to build it")
        }
        defer { gawp_mol_free(handle) }
        let mol = handle.pointee
        if let error = mol.error {
            throw Refusal(smiles: trimmed, reason: String(cString: error))
        }
        let count = Int(mol.atomCount)
        guard count > 0 else {
            throw Refusal(smiles: trimmed,
                          reason: "RDKit read it and found no atoms in it")
        }

        // **NAMED C1, N2, O3 — THE ELEMENT AND THE INDEX.** The dictionary
        // names atoms and the selection grammar selects by those names, so a
        // typed molecule needs them too. Numbering runs over the whole
        // molecule rather than per element, so `atom 7` in a sentence and
        // the seventh atom of the string are the same atom.
        var atoms: [ChemComponent.Atom] = []
        atoms.reserveCapacity(count)
        for i in 0..<count {
            let z = mol.elementZ[i]
            let symbol = Element.symbol(z) ?? "X"
            let ideal: SIMD3<Float>? = (embed && mol.x3 != nil)
                ? SIMD3(mol.x3[i], mol.y3[i], mol.z3[i]) : nil
            atoms.append(ChemComponent.Atom(
                id: "\(symbol.uppercased())\(i + 1)",
                elementZ: z,
                element: symbol.uppercased(),
                charge: Int(mol.charge[i]),
                isAromatic: mol.aromatic[i] == 1,
                ideal: ideal))
        }
        var bonds: [ChemComponent.Bond] = []
        bonds.reserveCapacity(Int(mol.bondCount))
        for i in 0..<Int(mol.bondCount) {
            bonds.append(ChemComponent.Bond(
                a: Int(mol.bondA[i]),
                b: Int(mol.bondB[i]),
                order: order(mol.bondOrder[i]),
                isAromatic: mol.bondAromatic[i] == 1))
        }
        let canonical = mol.canonicalSmiles.map { String(cString: $0) }
            ?? trimmed
        return ChemComponent(
            id: identifier(for: canonical),
            // The name a reader sees on the card is the string they typed,
            // canonicalised — which is also what tells them RDKit read it
            // the way they meant.
            name: canonical,
            formula: mol.formula.map { String(cString: $0) },
            formulaWeight: mol.weight > 0 ? mol.weight : nil,
            type: "non-polymer",
            atoms: atoms,
            bonds: bonds)
    }

    static func order(_ raw: GawpBondOrder) -> ChemComponent.BondOrder {
        switch raw {
        case 2: return .double
        case 3: return .triple
        case 4: return .aromatic
        default: return .single
        }
    }
}

public extension SMILES {

    /// **A TYPED MOLECULE, AS A STRUCTURE.**
    ///
    /// Written out as mmCIF and read back through `MMCIFReader` rather than
    /// assembled field by field. Nothing in GAWP builds a `Structure`
    /// directly — every one of them has come through a reader — and a
    /// second way of making one is a second set of invariants to get wrong:
    /// the atom ranges a residue owns, the residue ranges a chain owns, the
    /// entity map, the het flags. The reader already knows all of it, is
    /// exercised by every fixture in the suite, and costs under a
    /// millisecond on a molecule this size.
    ///
    /// The id is the component's — `SMI` and eight hex digits of the
    /// canonical form — so the same string typed twice is the same
    /// structure, and two spellings of one molecule are one structure.
    static func structure(_ smiles: String) throws -> Structure {
        let component = try component(smiles, embed: true)
        var cif = "data_\(component.id)\n#\n"
        cif += "_struct.title '\(component.name ?? smiles)'\n#\n"
        cif += """
            loop_
            _atom_site.group_PDB
            _atom_site.id
            _atom_site.type_symbol
            _atom_site.label_atom_id
            _atom_site.label_comp_id
            _atom_site.label_asym_id
            _atom_site.label_entity_id
            _atom_site.label_seq_id
            _atom_site.auth_seq_id
            _atom_site.auth_asym_id
            _atom_site.Cartn_x
            _atom_site.Cartn_y
            _atom_site.Cartn_z
            _atom_site.occupancy
            _atom_site.B_iso_or_equiv
            _atom_site.pdbx_PDB_model_num

            """
        for (i, atom) in component.atoms.enumerated() {
            let p = atom.ideal ?? SIMD3<Float>(0, 0, 0)
            // **HETATM, because it is not part of a polymer.** A reader who
            // asks GAWP to hide the water or show the protein should not
            // find a typed molecule among either.
            cif += "HETATM \(i + 1) \(atom.element) \(atom.id) "
                + "\(component.id) A 1 . 1 A "
                + String(format: "%.3f %.3f %.3f 1.00 0.00 1\n",
                         p.x, p.y, p.z)
        }
        cif += "#\n"
        guard let data = cif.data(using: .utf8) else {
            throw Refusal(smiles: smiles,
                          reason: "the molecule could not be written out")
        }
        var built = try MMCIFReader().read(data, id: component.id)
        // **IT SAYS WHERE THE COORDINATES CAME FROM.**
        //
        // The first version of this left `method` alone, so the status bar
        // read "method not stated" — which is what GAWP says about a file
        // whose header omitted it. These coordinates are not an experiment
        // that forgot to say so: they are a conformer a distance-geometry
        // embedding produced from a string, and a reader looking at a bond
        // angle needs to know that before they measure it. `.predicted` is
        // the case the rest of the app already renders as "predicted".
        built.method = .predicted
        return built
    }
}
