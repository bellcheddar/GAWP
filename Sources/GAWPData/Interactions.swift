import Foundation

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

        // **AND THE TWO THAT ARE NOT COMPUTED**, named rather than left out.
        kinds.append(Kind(
            name: "π-stacking", count: nil,
            criteria: "ring centroids ≤ 5.5 Å",
            note: "needs ring perception over the ligand, which GAWP infers "
                + "rather than reads"))
        kinds.append(Kind(
            name: "π-cation", count: nil,
            criteria: "cation to ring centroid ≤ 6.0 Å",
            note: "the same ring perception"))
        return kinds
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

    static func label(_ s: Structure, residue r: Int) -> String? {
        guard r >= 0, r < s.residues.count else { return nil }
        let res = s.residues[r]
        guard let n = res.authSeqID else { return nil }
        let chain = s.chains[Int(res.chainIndex)].authAsymID
        return "residue \(n) of chain \(chain)"
    }

    /// The distinct residues a set of atoms belongs to, in order.
    static func residueLabels(_ s: Structure, _ atoms: [Int]) -> [String] {
        var seen = Set<Int>()
        var out: [String] = []
        for a in atoms {
            let r = Int(s.atoms.residueIndex[a])
            guard seen.insert(r).inserted, let l = label(s, residue: r)
            else { continue }
            out.append(l)
        }
        return out
    }
}
