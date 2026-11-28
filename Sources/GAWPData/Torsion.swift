// Torsion.swift — φ, ψ, ω and χ, measured by name.
//
// **THE SENTENCE WAS THE MISSING PART, AND `V1_3.md` §3 SAID SO.**
//
// *"`measure the dihedral …` DOES parse, and `MeasureDispatch` refuses it by
// name… What is missing is the SENTENCE, and it is a language decision. A
// dihedral needs four atoms and §5's `between X and Y` names two. The two
// candidate shapes are a four-way `between`, which no other measurement
// needs, and the form a structural biologist actually says — `measure chi 1
// of residue 45 of chain A`, or `measure phi of residue 45` — which needs chi
// and φ/ψ as nouns. The second is better and is not mine to choose."*
//
// Marc's *"complete the list"* chose it. The second form, because a four-way
// `between` would add a shape to §5 for one measurement and would still make
// the user name four atoms GAWP can look up.
//
// **THE FOUR ATOMS COME FROM THE REPOSITORY, NOT FROM MEMORY.**
//
// `AminoAcidGeometry`'s table is built from the 66,847 residues in the
// committed structure files, and each atom in it records the three atoms it
// is placed from and which χ it belongs to. So the atoms of χ1 for a lysine
// are not a list typed here — they are that table's own answer, which is
// also what `Mutation` rotates about. A hand-written χ table would be the
// plausible-looking answer R2 forbids, in a quantity nobody checks by eye.
//
// φ, ψ and ω are the backbone's, and they need the NEIGHBOURING residue:
// φ reaches back to the previous C, ψ forward to the next N. A terminus has
// no such neighbour and the answer is that there is none, said out loud.
import Foundation

public enum Torsion {

    public enum Kind: String, Sendable, Equatable, CaseIterable {
        case phi, psi, omega
        case chi1, chi2, chi3, chi4

        /// How a script writes it: `chi 1`, with the space, because that is
        /// how it is said. The parser joins the two tokens before matching.
        public var canonical: String {
            switch self {
            case .phi: return "phi"
            case .psi: return "psi"
            case .omega: return "omega"
            case .chi1: return "chi 1"
            case .chi2: return "chi 2"
            case .chi3: return "chi 3"
            case .chi4: return "chi 4"
            }
        }

        /// Which χ this is, or nil for a backbone torsion.
        public var chi: Int? {
            switch self {
            case .chi1: return 1
            case .chi2: return 2
            case .chi3: return 3
            case .chi4: return 4
            default: return nil
            }
        }
    }

    /// One measured torsion: the number, and the four atoms it is of.
    public struct Measured: Sendable, Equatable {
        public let kind: Kind
        public let degrees: Float
        /// The four atom names in order, for the frozen record. A number
        /// without them is not reproducible: χ2 of a leucine and χ2 of a
        /// tryptophan are different atoms.
        public let atoms: [String]
        /// The residue, as a reader of the figure would name it.
        public let residue: String
    }

    /// Why a torsion has no answer, in the user's terms.
    public struct Absent: Error, Sendable {
        public let reason: String
    }

    /// **THE TORSION OF ONE RESIDUE.**
    ///
    /// `residue` is an index into `s.residues`. The caller resolves the
    /// sentence's noun phrase to exactly one residue first: a torsion of
    /// forty residues is forty numbers, and answering with the first would
    /// be the wrong kind of helpful.
    public static func measure(_ s: Structure, residue r: Int,
                               kind: Kind) throws -> Measured {
        guard r >= 0, r < s.residueCount else {
            throw Absent(reason: "there is no residue \(r) in \(s.id)")
        }
        let res = s.residues[r]
        let name = res.label(chainID: s.chains[res.chainIndex].authAsymID)

        if let n = kind.chi {
            guard let table = AminoAcidGeometry.build[res.compID.uppercased()]
            else {
                throw Absent(reason:
                    "\(name) is \(res.compID), and GAWP has no sidechain "
                    + "geometry for it — χ is defined by the atoms of a "
                    + "standard residue")
            }
            guard let atom = table.first(where: { $0.chi == n }) else {
                let most = table.map(\.chi).max() ?? 0
                throw Absent(reason: most == 0
                    ? "\(name) is \(res.compID), which has no rotatable "
                        + "sidechain bond, so it has no χ at all"
                    : "\(name) is \(res.compID), whose sidechain has χ1"
                        + (most > 1 ? "–χ\(most)" : "") + " and no χ\(n)")
            }
            // The torsion is a–b–c–this, which is exactly the four atoms
            // of this χ: the table's own definition, not a second one.
            let names = [atom.a, atom.b, atom.c, atom.name]
            let points = try names.map { n -> SIMD3<Float> in
                guard let p = position(s, residue: r, atom: n) else {
                    throw Absent(reason:
                        "\(name) has no \(n) atom in this file, so χ"
                        + "\(kind.chi ?? 0) cannot be measured — the "
                        + "sidechain is incomplete")
                }
                return p
            }
            return Measured(kind: kind,
                            degrees: Ramachandran.dihedral(points[0], points[1],
                                                           points[2], points[3]),
                            atoms: names, residue: name)
        }

        // **THE BACKBONE REACHES INTO THE NEIGHBOURING RESIDUE**, which is
        // what makes a terminus have no φ and no ψ. Neighbours are taken by
        // sequence position within the same chain, not by index alone: the
        // residue before the first of a chain belongs to another chain.
        let prev = neighbour(s, of: r, by: -1)
        let next = neighbour(s, of: r, by: +1)
        let needed: [(Int?, String)]
        switch kind {
        case .phi:   needed = [(prev, "C"), (r, "N"), (r, "CA"), (r, "C")]
        case .psi:   needed = [(r, "N"), (r, "CA"), (r, "C"), (next, "N")]
        case .omega: needed = [(prev, "CA"), (prev, "C"), (r, "N"), (r, "CA")]
        default:     needed = []
        }
        var points: [SIMD3<Float>] = []
        var names: [String] = []
        for (which, atom) in needed {
            guard let which else {
                throw Absent(reason:
                    "\(name) is at the end of its chain, and \(kind.rawValue) "
                    + "needs the residue "
                    + (kind == .psi ? "after" : "before") + " it")
            }
            guard let p = position(s, residue: which, atom: atom) else {
                throw Absent(reason:
                    "\(kind.rawValue) of \(name) needs the \(atom) atom of "
                    + "residue \(which + 1), which is not in this file")
            }
            points.append(p)
            names.append(which == r ? atom : "\(atom)(\(which < r ? "i−1" : "i+1"))")
        }
        return Measured(kind: kind,
                        degrees: Ramachandran.dihedral(points[0], points[1],
                                                       points[2], points[3]),
                        atoms: names, residue: name)
    }

    /// The residue `by` places along the same chain, or nil.
    private static func neighbour(_ s: Structure, of r: Int,
                                  by step: Int) -> Int? {
        let i = r + step
        guard i >= 0, i < s.residueCount else { return nil }
        guard s.residues[i].chainIndex == s.residues[r].chainIndex else {
            return nil
        }
        return i
    }

    private static func position(_ s: Structure, residue r: Int,
                                 atom name: String) -> SIMD3<Float>? {
        for a in s.residues[r].atoms where s.atomName(a) == name {
            return SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
        }
        return nil
    }
}
