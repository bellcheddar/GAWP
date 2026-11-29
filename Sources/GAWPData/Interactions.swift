import Foundation
import simd

/// **WHAT THE LIGAND IS DOING, computed from the atoms in front of us.**
///
/// Marc, 2026-11-29: *"add a 4th panel for PLIP interaction data"*, with the
/// ruling that nothing freezes and that what cannot be fetched is computed
/// locally where it can be.
///
/// **LOCAL, AND DELIBERATELY SO.** PLIP is a web service, and asking it means
/// posting the coordinates — the one class of data this tool must not send
/// anywhere without the user naming the destination. Every interaction below
/// is a geometric test over atoms already in memory, so the panel works
/// offline, costs no round trip, and leaks nothing. The criteria are stated
/// beside each count rather than hidden, because a contact count without its
/// cutoff is not a measurement.
///
/// **WHAT IS NOT HERE IS SAID, NOT OMITTED.** π-stacking and π-cation need
/// ring perception over the ligand — the protein's aromatics are known by
/// name, a ligand's rings are not without bond orders GAWP infers rather than
/// reads — so they are reported as not computed, with that reason. R2: a
/// missing interaction type must be loud, and a panel silently listing six of
/// eight would read as a structure with no stacking in it.
public enum Interactions {

    /// One kind of interaction, with its count and the rule that produced it.
    public struct Kind: Sendable, Equatable, Identifiable {
        public var id: String { name }
        public let name: String
        /// Nil when this kind was not computed at all; see `note`.
        public let count: Int?
        /// The criteria, verbatim, so a count can be reproduced or disputed.
        public let criteria: String
        /// Why it was not computed, when it was not.
        public let note: String?
        /// The residues involved, for the sentence a chip writes.
        public let residues: [String]

        public init(name: String, count: Int?, criteria: String,
                    note: String? = nil, residues: [String] = []) {
            self.name = name
            self.count = count
            self.criteria = criteria
            self.note = note
            self.residues = residues
        }
    }

    // MARK: criteria

    /// PLIP's own hydrophobic cutoff: carbon to carbon, 4.0 Å.
    public static let hydrophobicMax: Float = 4.0
    /// Charged nitrogen/oxygen to its counter-charge, 5.5 Å between centres
    /// of charge. Measured atom to atom here, which is the conservative
    /// reading: a pair of centroids can be within 5.5 Å while no two atoms
    /// are, and counting that as a salt bridge overstates the contact.
    public static let saltBridgeMax: Float = 5.5
    /// A metal and its coordinating N, O or S.
    public static let metalMax: Float = 2.8
    /// A halogen's σ-hole to an acceptor.
    public static let halogenMax: Float = 4.0

    /// Atom names that carry formal charge in the standard residues, by
    /// residue. The side chains only: a backbone amine and carboxylate are
    /// charged at the termini and tied up in the chain everywhere else, and
    /// counting them would make every surface residue a salt bridge.
    static let positive: [String: Set<String>] = [
        "ARG": ["NE", "NH1", "NH2"], "LYS": ["NZ"],
        "HIS": ["ND1", "NE2"],
    ]
    static let negative: [String: Set<String>] = [
        "ASP": ["OD1", "OD2"], "GLU": ["OE1", "OE2"],
    ]
    /// Z for the metals a structure usually coordinates.
    static let metals: Set<UInt8> = [11, 12, 19, 20, 25, 26, 27, 28, 29, 30,
                                     42, 47, 48, 55, 56, 80]
    /// Cl, Br, I. Fluorine is excluded: it makes a σ-hole too weak to call a
    /// halogen bond, which is PLIP's own rule and not a simplification.
    static let halogens: Set<UInt8> = [17, 35, 53]

    // MARK: the profile

    /// Profiles `subject` — normally the ligand — against `environment`.
    ///
    /// Both selections are given rather than derived here, because what
    /// counts as "the ligand" is a question `SelectionEngine` already
    /// answers and a second opinion about it would be a second answer.
    public static func profile(_ s: Structure,
                               subject: Selection,
                               environment: Selection) -> [Kind] {
        guard subject.count > 0 else { return [] }
        var kinds: [Kind] = []

        // HYDROGEN BONDS — the existing test, angles and all, rather than a
        // distance cutoff of its own. `Measure.hydrogenBonds` uses a real
        // hydrogen where the file has one and the heavy-atom fallback where
        // it does not, and says which.
        let hb = Measure.hydrogenBonds(s, between: subject, and: environment)
        kinds.append(Kind(name: "hydrogen bonds", count: hb.count,
                          criteria: hb.criteria,
                          residues: residueLabels(s, hb.pairs.map(\.b))))

        // HYDROPHOBIC — carbon to carbon within 4 Å.
        let phobic = contacts(s, subject: subject, environment: environment,
                              within: hydrophobicMax,
                              subjectAtom: { s.atoms.elementZ[$0] == 6 },
                              otherAtom: { s.atoms.elementZ[$0] == 6 })
        kinds.append(Kind(
            name: "hydrophobic", count: phobic.count,
            criteria: "C···C ≤ \(hydrophobicMax) Å",
            residues: residueLabels(s, phobic)))

        // SALT BRIDGES — a charged side-chain group against its opposite.
        let salt = charged(s, subject: subject, environment: environment)
        kinds.append(Kind(
            name: "salt bridges", count: salt.count,
            criteria: "charged N/O ≤ \(saltBridgeMax) Å, side chains only",
            residues: residueLabels(s, salt)))

        // METAL COORDINATION — the metal may be on either side, because a
        // ligand can carry one and so can the protein.
        let metal = contacts(s, subject: subject, environment: environment,
                             within: metalMax,
                             subjectAtom: { isCoordinating(s, $0) },
                             otherAtom: { isCoordinating(s, $0) },
                             requireMetal: true)
        kinds.append(Kind(
            name: "metal coordination", count: metal.count,
            criteria: "metal···N/O/S ≤ \(metalMax) Å",
            residues: residueLabels(s, metal)))

        // HALOGEN BONDS — Cl, Br or I against an N or O acceptor.
        let halogen = contacts(
            s, subject: subject, environment: environment,
            within: halogenMax,
            subjectAtom: { halogens.contains(s.atoms.elementZ[$0]) },
            otherAtom: { s.atoms.elementZ[$0] == 7 || s.atoms.elementZ[$0] == 8 })
        kinds.append(Kind(
            name: "halogen bonds", count: halogen.count,
            criteria: "Cl/Br/I···N/O ≤ \(halogenMax) Å",
            residues: residueLabels(s, halogen)))

        // WATER BRIDGES — a water that hydrogen-bonds to BOTH sides. Exact,
        // because it is the same hydrogen-bond test run twice and then
        // intersected by water residue, not a distance heuristic.
        kinds.append(waterBridges(s, subject: subject,
                                  environment: environment))

        // **AND THE TWO THAT USED TO SAY "not computed".**
        //
        // They needed to know where the rings are, and `Rings` now finds
        // them from the inferred bonds. The criteria say PLANAR rather than
        // aromatic, because flatness is what the coordinates can settle and
        // aromaticity is not — see `Rings`.
        let bonds = BondInference.infer(s)
        let subjectRings = Rings.planar(in: s, bonds: bonds, atoms: subject)
        let environmentRings = Rings.planar(in: s, bonds: bonds,
                                            atoms: environment)
        kinds.append(piStacking(s, subjectRings, environmentRings))
        kinds.append(piCation(s, subjectRings: subjectRings,
                              environmentRings: environmentRings,
                              subject: subject, environment: environment))
        return kinds
    }

    /// PLIP's cutoffs: centroids within 5.5 Å, offset within 2.0 Å, and the
    /// planes either roughly parallel or roughly perpendicular. The band
    /// between 30° and 50° is neither a sandwich nor a T and is not counted.
    public static let stackingMax: Float = 5.5
    public static let stackingOffsetMax: Float = 2.0

    static func piStacking(_ s: Structure, _ a: [PlanarRing],
                           _ b: [PlanarRing]) -> Kind {
        let criteria = "planar 5- or 6-rings, centroids ≤ \(stackingMax) Å, "
            + "offset ≤ \(stackingOffsetMax) Å, planes ≤ 30° (parallel) "
            + "or ≥ 50° (T-shaped)"
        guard !a.isEmpty, !b.isEmpty else {
            // **NO RINGS IS NOT ZERO STACKING.** It is a different fact, and
            // reporting it as a count of nought would read as "GAWP looked
            // and there is none" when the right reading is "there is nothing
            // here that could stack".
            return Kind(name: "π-stacking", count: nil, criteria: criteria,
                        note: a.isEmpty
                            ? "no planar ring in the subject"
                            : "no planar ring in the environment")
        }
        var residues: [Int] = []
        var count = 0
        for ringA in a {
            for ringB in b {
                // A ring is not stacked with itself, nor with a ring it
                // shares atoms with: a fused system is one π system.
                guard Set(ringA.atoms).isDisjoint(with: Set(ringB.atoms))
                else { continue }
                let gap = simd_length(ringB.centroid - ringA.centroid)
                guard gap <= stackingMax else { continue }
                guard Rings.offset(ringA, ringB) <= stackingOffsetMax
                else { continue }
                let angle = Rings.planeAngle(ringA, ringB)
                guard angle <= 30 || angle >= 50 else { continue }
                count += 1
                for atom in ringA.atoms + ringB.atoms {
                    let r = Int(s.atoms.residueIndex[atom])
                    if !residues.contains(r) { residues.append(r) }
                }
            }
        }
        return Kind(name: "π-stacking", count: count, criteria: criteria,
                    residues: residues.compactMap { ResiduePhrase.of($0, in: s) })
    }

    /// A cation within 6 Å of a ring's face. The offset test matters more
    /// here than for stacking: a lysine beside a ring edge is 6 Å from its
    /// centroid and is not interacting with the π system.
    public static let cationMax: Float = 6.0
    public static let cationOffsetMax: Float = 2.0

    /// **BETWEEN THE TWO SETS, never inside one.**
    ///
    /// The first version took every ring and every cation from the union, so
    /// on 1ATP it reported **seven** — and ATP has no cation at all. It was
    /// counting lysines against aromatic side chains elsewhere in the
    /// kinase: true interactions, and not what this panel is about. The
    /// panel answers "what is the ligand doing", and a count inflated with
    /// the protein's own internal chemistry is the same shape of error as
    /// the salt-bridge artefact of 2026-11-29, where a charge rule meant for
    /// ligands was applied to the backbone.
    ///
    /// So: the subject's rings against the environment's cations, and the
    /// environment's rings against the subject's. Nothing within a set.
    static func piCation(_ s: Structure, subjectRings: [PlanarRing],
                         environmentRings: [PlanarRing],
                         subject: Selection, environment: Selection) -> Kind {
        let criteria = "cation to ring centroid ≤ \(cationMax) Å, "
            + "offset ≤ \(cationOffsetMax) Å"
        guard !subjectRings.isEmpty || !environmentRings.isEmpty else {
            return Kind(name: "π-cation", count: nil, criteria: criteria,
                        note: "no planar ring here")
        }
        // **WHAT COUNTS AS A CATION**, and it is named rather than guessed:
        // a lysine's NZ, an arginine's guanidinium carbon, and a metal ion.
        // A histidine is left out because whether it carries a charge
        // depends on a pH the file does not state.
        func cations(of selection: Selection) -> [Int] {
            var out: [Int] = []
            for a in selection.atomIndices {
                guard a < s.atoms.count else { continue }
                if metals.contains(s.atoms.elementZ[a]) { out.append(a); continue }
                let r = s.residues[Int(s.atoms.residueIndex[a])]
                // See `Rings.closesOntoTheBackbone`: the atom indexes INTO
                // the name table, it is not an index of it.
                let name = s.atomName(a)
                if r.compID == "LYS", name == "NZ" { out.append(a) }
                if r.compID == "ARG", name == "CZ" { out.append(a) }
            }
            return out
        }
        let subjectCations = cations(of: subject)
        let environmentCations = cations(of: environment)
        guard !subjectCations.isEmpty || !environmentCations.isEmpty else {
            return Kind(name: "π-cation", count: nil, criteria: criteria,
                        note: "no lysine, arginine or metal cation here")
        }
        // The two cross pairings, and neither of the two within-set ones.
        let pairs: [([PlanarRing], [Int])] =
            [(subjectRings, environmentCations),
             (environmentRings, subjectCations)]
        var residues: [Int] = []
        var count = 0
        for (rings, these) in pairs {
          for ring in rings {
            let ringAtoms = Set(ring.atoms)
            for a in these where !ringAtoms.contains(a) {
                let p = SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
                guard simd_length(p - ring.centroid) <= cationMax,
                      Rings.offset(ring, to: p) <= cationOffsetMax
                else { continue }
                count += 1
                for atom in ring.atoms + [a] {
                    let r = Int(s.atoms.residueIndex[atom])
                    if !residues.contains(r) { residues.append(r) }
                }
            }
          }
        }
        return Kind(name: "π-cation", count: count, criteria: criteria,
                    residues: residues.compactMap { ResiduePhrase.of($0, in: s) })
    }

    // MARK: the tests

    static func isCoordinating(_ s: Structure, _ i: Int) -> Bool {
        let z = s.atoms.elementZ[i]
        return metals.contains(z) || z == 7 || z == 8 || z == 16
    }

    /// Pairs within `radius` whose two ends pass their own predicates.
    ///
    /// Returns the ENVIRONMENT atom of each pair, because that is what names
    /// the residue a reader wants: "this ligand is against Leu173", not
    /// "atom 4412 of the ligand is involved".
    static func contacts(_ s: Structure,
                         subject: Selection,
                         environment: Selection,
                         within radius: Float,
                         subjectAtom: (Int) -> Bool,
                         otherAtom: (Int) -> Bool,
                         requireMetal: Bool = false) -> [Int] {
        let grid = NeighbourGrid(x: s.atoms.x, y: s.atoms.y, z: s.atoms.z,
                                 atoms: environment.atomIndices,
                                 cellSize: radius)
        var found: [Int] = []
        var seen = Set<Int>()
        for i in subject.atomIndices where subjectAtom(i) {
            for j in grid.neighbours(ofX: s.atoms.x[i], s.atoms.y[i],
                                     s.atoms.z[i], radius: radius)
            where otherAtom(j) {
                // Exactly one end must be the metal, or two coordinating
                // nitrogens three ångström apart would count as coordination
                // with no metal anywhere near them.
                if requireMetal {
                    let a = metals.contains(s.atoms.elementZ[i])
                    let b = metals.contains(s.atoms.elementZ[j])
                    guard a != b else { continue }
                }
                let d = distance(s, i, j)
                guard d <= radius else { continue }
                if seen.insert(j).inserted { found.append(j) }
            }
        }
        return found
    }

    static func charged(_ s: Structure, subject: Selection,
                        environment: Selection) -> [Int] {
        func charge(_ i: Int) -> Int {
            let r = s.residue(ofAtom: i)
            let name = s.atomName(i)
            if positive[r.compID.uppercased()]?.contains(name) == true {
                return 1
            }
            if negative[r.compID.uppercased()]?.contains(name) == true {
                return -1
            }
            // **THE ELEMENT FALLBACK IS FOR LIGANDS ONLY, and leaving that
            // out gave 1ATP twenty-seven salt bridges.**
            //
            // A ligand's formal charge is not in the file, so its groups
            // are read by element — a nitrogen as the cation, a phosphate
            // or carboxylate oxygen as the anion. Applied to a POLYMER as
            // well, that makes every backbone amide nitrogen and every
            // carbonyl oxygen charged, so ATP's phosphates "salt-bridged"
            // to the whole backbone around them: twenty-seven of them over
            // twenty-three residues, a number that looks like a result and
            // is an artefact of the rule.
            //
            // A standard residue's charge is the side-chain table above and
            // nothing else. Measured before and after on 1ATP: 27 → 4.
            guard s.entities[r.entityID]?.type != .polymer else { return 0 }
            let z = s.atoms.elementZ[i]
            if z == 7 { return 1 }
            if z == 8 { return -1 }
            return 0
        }
        let grid = NeighbourGrid(x: s.atoms.x, y: s.atoms.y, z: s.atoms.z,
                                 atoms: environment.atomIndices,
                                 cellSize: saltBridgeMax)
        var found: [Int] = []
        var seen = Set<Int>()
        for i in subject.atomIndices {
            let qi = charge(i)
            guard qi != 0 else { continue }
            for j in grid.neighbours(ofX: s.atoms.x[i], s.atoms.y[i],
                                     s.atoms.z[i], radius: saltBridgeMax) {
                guard charge(j) == -qi else { continue }
                guard distance(s, i, j) <= saltBridgeMax else { continue }
                if seen.insert(j).inserted { found.append(j) }
            }
        }
        return found
    }

    static func waterBridges(_ s: Structure, subject: Selection,
                             environment: Selection) -> Kind {
        var waters = Selection(universe: s.atomCount)
        for i in 0..<s.atomCount {
            let c = s.residue(ofAtom: i).compID.uppercased()
            if c == "HOH" || c == "DOD" || c == "WAT" { waters.insert(i) }
        }
        guard waters.count > 0 else {
            return Kind(name: "water bridges", count: 0,
                        criteria: "no water in this model")
        }
        let toSubject = Measure.hydrogenBonds(s, between: waters,
                                              and: subject)
        let toEnvironment = Measure.hydrogenBonds(s, between: waters,
                                                  and: environment)
        func waterResidues(_ r: MeasureResult) -> Set<Int> {
            Set(r.pairs.map { Int(s.atoms.residueIndex[$0.a]) })
        }
        let both = waterResidues(toSubject)
            .intersection(waterResidues(toEnvironment))
        return Kind(name: "water bridges", count: both.count,
                    criteria: "a water hydrogen-bonded to both sides",
                    residues: both.sorted().compactMap { label(s, residue: $0) })
    }

    // MARK: helpers

    static func distance(_ s: Structure, _ i: Int, _ j: Int) -> Float {
        let dx = s.atoms.x[i] - s.atoms.x[j]
        let dy = s.atoms.y[i] - s.atoms.y[j]
        let dz = s.atoms.z[i] - s.atoms.z[j]
        return (dx * dx + dy * dy + dz * dz).squareRoot()
    }

    /// **THE SAME SENTENCE THE RULER WRITES.** `ResiduePhrase` holds the one
    /// spelling; this used to be a second copy of it, and two copies of a
    /// phrase that has to match exactly is one copy too many.
    static func label(_ s: Structure, residue r: Int) -> String? {
        ResiduePhrase.of(r, in: s)
    }

    /// The distinct residues a set of atoms belongs to, in order.
    static func residueLabels(_ s: Structure, _ atoms: [Int]) -> [String] {
        ResiduePhrase.ofAtoms(atoms, in: s)
    }
}
