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

        /// **THE INTERACTIONS THEMSELVES, not only how many.**
        ///
        /// Marc, 2026-12-02, specifying the panel's sixth tab: *"Full PLIP
        /// table with interaction types, atoms, distances, etc.; this
        /// should be clickable and interactive with the structure"*. The
        /// geometry below has always found these; `profile` reduced each
        /// one to a count and a residue list and threw the pairs away.
        ///
        /// `count` is `contacts.count` wherever these exist, so the number
        /// at the top of the panel and the rows under it cannot disagree.
        /// Empty for a kind that was not computed, which `count == nil`
        /// already says.
        public let contacts: [Contact]

        public init(name: String, count: Int?, criteria: String,
                    note: String? = nil, residues: [String] = [],
                    contacts: [Contact] = []) {
            self.name = name
            self.count = count
            self.criteria = criteria
            self.note = note
            self.residues = residues
            self.contacts = contacts
        }
    }

    /// **ONE INTERACTION, with the atoms that make it and how far apart.**
    ///
    /// Atom LISTS rather than a pair, because not every interaction is one:
    /// a π-stack is two rings and its distance is between their centroids.
    /// A hydrogen bond is one atom each side and the lists have one element.
    /// The panel selects what a row names, so the list is what it needs.
    public struct Contact: Sendable, Equatable, Identifiable {
        /// Stable across a rebuild, because the panel's selection is keyed
        /// on it: the kind and the atoms, in the order they were found.
        public var id: String {
            kind + "|" + subjectAtoms.map(String.init).joined(separator: ",")
                + "|" + environmentAtoms.map(String.init).joined(separator: ",")
        }
        /// Matches the `Kind.name` this belongs to.
        public let kind: String
        /// Atom indices on the subject's side — normally the ligand.
        public let subjectAtoms: [Int]
        /// Atom indices on the environment's side — normally the protein.
        public let environmentAtoms: [Int]
        /// Ångströms. Atom to atom for a pair, centroid to centroid for
        /// two rings — which `detail` says, so a reader is never left to
        /// assume which number they are looking at.
        public let distance: Float
        /// What else the geometry settled: `parallel`, `T-shaped`, the
        /// water a bridge goes through. Nil when there is nothing to add.
        public let detail: String?

        public init(kind: String, subjectAtoms: [Int],
                    environmentAtoms: [Int], distance: Float,
                    detail: String? = nil) {
            self.kind = kind
            self.subjectAtoms = subjectAtoms
            self.environmentAtoms = environmentAtoms
            self.distance = distance
            self.detail = detail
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
    static let metals = Element.coordinatingMetals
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
        let hbRows = hb.pairs.map {
            Contact(kind: "hydrogen bonds", subjectAtoms: [$0.a],
                    environmentAtoms: [$0.b], distance: $0.value,
                    // Which test produced it: a real hydrogen or the
                    // heavy-atom fallback. `Measure` has always known; the
                    // table is the first surface that can show it per bond.
                    detail: $0.usedHydrogen ? nil : "heavy-atom fallback")
        }
        kinds.append(Kind(name: "hydrogen bonds", count: hbRows.count,
                          criteria: hb.criteria,
                          residues: residueLabels(s, hb.pairs.map(\.b)),
                          contacts: hbRows))

        // HYDROPHOBIC — carbon to carbon within 4 Å.
        let phobic = contacts(s, kind: "hydrophobic",
                              subject: subject, environment: environment,
                              within: hydrophobicMax,
                              subjectAtom: { s.atoms.elementZ[$0] == 6 },
                              otherAtom: { s.atoms.elementZ[$0] == 6 },
                              closestPerResiduePair: true)
        kinds.append(Kind(
            name: "hydrophobic", count: phobic.count,
            criteria: "C···C ≤ \(hydrophobicMax) Å, closest per residue pair",
            residues: residueLabels(s, phobic.flatMap(\.environmentAtoms)),
            contacts: phobic))

        // SALT BRIDGES — a charged side-chain group against its opposite.
        let salt = charged(s, subject: subject, environment: environment)
        kinds.append(Kind(
            name: "salt bridges", count: salt.count,
            criteria: "charged N/O ≤ \(saltBridgeMax) Å, side chains only, "
                + "closest per residue pair",
            residues: residueLabels(s, salt.flatMap(\.environmentAtoms)),
            contacts: salt))

        // METAL COORDINATION — the metal may be on either side, because a
        // ligand can carry one and so can the protein.
        let metal = contacts(s, kind: "metal coordination",
                             subject: subject, environment: environment,
                             within: metalMax,
                             subjectAtom: { isCoordinating(s, $0) },
                             otherAtom: { isCoordinating(s, $0) },
                             requireMetal: true)
        kinds.append(Kind(
            name: "metal coordination", count: metal.count,
            criteria: "metal···N/O/S ≤ \(metalMax) Å",
            residues: residueLabels(s, metal.flatMap(\.environmentAtoms)),
            contacts: metal))

        // HALOGEN BONDS — Cl, Br or I against an N or O acceptor, **and the
        // halogen has to be bonded to a carbon.**
        //
        // A σ-hole is the positive cap that appears on a halogen BECAUSE a
        // covalent bond pulls electron density off its far side. A free
        // chloride ion has no such bond and no such cap: it is an anion, and
        // an anion near an N or O is an ionic contact or a hydrogen-bond
        // acceptor — the opposite interaction, with the charge the other way
        // round.
        //
        // Without this, the test was distance alone, and 3ERD — oestrogen
        // receptor with a chloride in the file — reported **1 halogen bond**
        // between its chloride and the protein. The criteria line read
        // `Cl/Br/I···N/O ≤ 4.0 Å`, which is exactly what had been done, so
        // the number looked checked. The NAME was the wrong answer, and a
        // named interaction is what a figure caption quotes.
        //
        // Measured 2026-12-16, after scanning every fixture for a halogen:
        // 3ERD's ion and 6OIM's two fluorines were all there was, and
        // fluorine is excluded by `halogens` already. So the correction had
        // no positive control until `fixtures/synthetic/synth-halogen.cif` was
        // authored for it — see `scripts/make-halogen-fixture.py`. A rule
        // that only ever removes results is as untested as one that only
        // ever returns zero.
        let bonds = BondInference.infer(s)
        var bondedToCarbon = [Bool](repeating: false, count: s.atomCount)
        for b in bonds.bonds {
            let (i, j) = (Int(b.a), Int(b.b))
            guard i >= 0, j >= 0, i < s.atomCount, j < s.atomCount else {
                continue
            }
            if s.atoms.elementZ[j] == 6 { bondedToCarbon[i] = true }
            if s.atoms.elementZ[i] == 6 { bondedToCarbon[j] = true }
        }
        let halogen = contacts(
            s, kind: "halogen bonds",
            subject: subject, environment: environment,
            within: halogenMax,
            subjectAtom: { halogens.contains(s.atoms.elementZ[$0])
                           && bondedToCarbon[$0] },
            otherAtom: { s.atoms.elementZ[$0] == 7 || s.atoms.elementZ[$0] == 8 })
        kinds.append(Kind(
            name: "halogen bonds", count: halogen.count,
            criteria: "C-bonded Cl/Br/I···N/O ≤ \(halogenMax) Å",
            residues: residueLabels(s, halogen.flatMap(\.environmentAtoms)),
            contacts: halogen))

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
        // `bonds` is the one above: inferring them twice is the same work
        // done twice and two chances to disagree.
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
        var rows: [Contact] = []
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
                // **THE WHOLE RING ON EACH SIDE, and the centroid gap.**
                // A stack is two rings, not two atoms, so the row carries
                // every atom of both — which is also what the panel has to
                // select when the row is clicked. `detail` says which
                // number the distance is, because centroid-to-centroid and
                // atom-to-atom are not comparable and a table that mixed
                // them without saying so would invite exactly that.
                rows.append(Contact(
                    kind: "π-stacking",
                    subjectAtoms: ringA.atoms,
                    environmentAtoms: ringB.atoms,
                    distance: gap,
                    detail: angle <= 30 ? "parallel, centroids"
                                        : "T-shaped, centroids"))
                for atom in ringA.atoms + ringB.atoms {
                    let r = Int(s.atoms.residueIndex[atom])
                    if !residues.contains(r) { residues.append(r) }
                }
            }
        }
        return Kind(name: "π-stacking", count: count, criteria: criteria,
                    residues: residues.compactMap { ResiduePhrase.of($0, in: s) },
                    contacts: rows)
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
        var rows: [Contact] = []
        var count = 0
        // **WHICH SIDE IS WHICH, kept straight through the cross pairing.**
        // The first pairing is the subject's ring against the
        // environment's cation; the second is the other way round, and
        // writing both as "subject, environment" would put a protein ring
        // in the ligand column of the table.
        for (which, (rings, these)) in pairs.enumerated() {
          for ring in rings {
            let ringAtoms = Set(ring.atoms)
            for a in these where !ringAtoms.contains(a) {
                let p = SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
                let gap = simd_length(p - ring.centroid)
                guard gap <= cationMax,
                      Rings.offset(ring, to: p) <= cationOffsetMax
                else { continue }
                count += 1
                let ringIsSubject = which == 0
                rows.append(Contact(
                    kind: "π-cation",
                    subjectAtoms: ringIsSubject ? ring.atoms : [a],
                    environmentAtoms: ringIsSubject ? [a] : ring.atoms,
                    distance: gap,
                    detail: ringIsSubject
                        ? "ring on the subject, centroid to cation"
                        : "cation on the subject, centroid to cation"))
                for atom in ring.atoms + [a] {
                    let r = Int(s.atoms.residueIndex[atom])
                    if !residues.contains(r) { residues.append(r) }
                }
            }
          }
        }
        return Kind(name: "π-cation", count: count, criteria: criteria,
                    residues: residues.compactMap { ResiduePhrase.of($0, in: s) },
                    contacts: rows)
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
    /// **EVERY QUALIFYING PAIR, with how far apart it is.**
    ///
    /// This returned the distinct ENVIRONMENT atoms and nothing else: no
    /// subject atom, no distance. So "hydrophobic 13" meant thirteen
    /// protein-side atoms were touched, which is a different quantity from
    /// the thirteen interactions a reader assumes, and the panel's sixth
    /// tab — a table of types, atoms and distances — had nothing to put in
    /// its rows. The geometry found all of it and dropped it on the floor.
    ///
    /// **`closestPerResiduePair` IS PLIP'S OWN COLLAPSING RULE, not a
    /// convenience.** A leucine lying along a ligand makes a dozen carbon
    /// contacts under 4 Å, and listing twelve rows for one residue buries
    /// the other interactions. PLIP reports the shortest contact for each
    /// residue pair; so does this, where the kind is about residues
    /// touching rather than about specific atoms. A hydrogen bond, a salt
    /// bridge, a metal and a halogen bond are atom-specific by nature and
    /// keep every row.
    static func contacts(_ s: Structure,
                         kind: String,
                         subject: Selection,
                         environment: Selection,
                         within radius: Float,
                         subjectAtom: (Int) -> Bool,
                         otherAtom: (Int) -> Bool,
                         requireMetal: Bool = false,
                         closestPerResiduePair: Bool = false) -> [Contact] {
        let grid = NeighbourGrid(x: s.atoms.x, y: s.atoms.y, z: s.atoms.z,
                                 atoms: environment.atomIndices,
                                 cellSize: radius)
        var found: [Contact] = []
        /// The shortest row so far for a residue pair, by its index in
        /// `found`. Only consulted when the rule above applies.
        var best: [Int64: Int] = [:]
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
                let row = Contact(kind: kind, subjectAtoms: [i],
                                  environmentAtoms: [j], distance: d)
                guard closestPerResiduePair else { found.append(row); continue }
                let key = Int64(s.atoms.residueIndex[i]) << 32
                    | Int64(s.atoms.residueIndex[j])
                if let at = best[key] {
                    if d < found[at].distance { found[at] = row }
                } else {
                    best[key] = found.count
                    found.append(row)
                }
            }
        }
        return found
    }

    static func charged(_ s: Structure, subject: Selection,
                        environment: Selection) -> [Contact] {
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
        // **ONE BRIDGE PER PAIR OF CHARGED GROUPS, which is PLIP's own
        // reading and not a tidy-up.**
        //
        // A guanidinium has three nitrogens and a phosphate four oxygens,
        // so one arginine against one phosphate is up to twelve atom pairs
        // inside 5.5 Å — and it is ONE salt bridge. Measured on 1ATP's ATP
        // against its protein: the atom pairs come to 17 and the bridges
        // to 3. Reporting 17
        // would not be a stricter count, it would be a different quantity
        // wearing the name of this one.
        var found: [Contact] = []
        var best: [Int64: Int] = [:]
        for i in subject.atomIndices {
            let qi = charge(i)
            guard qi != 0 else { continue }
            for j in grid.neighbours(ofX: s.atoms.x[i], s.atoms.y[i],
                                     s.atoms.z[i], radius: saltBridgeMax) {
                guard charge(j) == -qi else { continue }
                let d = distance(s, i, j)
                guard d <= saltBridgeMax else { continue }
                let row = Contact(
                    kind: "salt bridges", subjectAtoms: [i],
                    environmentAtoms: [j], distance: d,
                    detail: qi > 0 ? "ligand cation" : "ligand anion")
                let key = Int64(s.atoms.residueIndex[i]) << 32
                    | Int64(s.atoms.residueIndex[j])
                if let at = best[key] {
                    if d < found[at].distance { found[at] = row }
                } else {
                    best[key] = found.count
                    found.append(row)
                }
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
        // **ONE ROW PER BRIDGING WATER**, carrying the two bonds that make
        // it a bridge. The distance reported is the LONGER of the two,
        // because that is the one that limits the bridge — a reader
        // comparing bridges wants the weak link, and quoting the short
        // bond would flatter every one of them.
        var rows: [Contact] = []
        for water in both.sorted() {
            let toLigand = toSubject.pairs.filter {
                Int(s.atoms.residueIndex[$0.a]) == water
            }
            let toProtein = toEnvironment.pairs.filter {
                Int(s.atoms.residueIndex[$0.a]) == water
            }
            guard let near = toLigand.min(by: { $0.value < $1.value }),
                  let far = toProtein.min(by: { $0.value < $1.value })
            else { continue }
            rows.append(Contact(
                kind: "water bridges",
                subjectAtoms: [near.b],
                environmentAtoms: [far.b],
                distance: max(near.value, far.value),
                detail: label(s, residue: water).map { "via \($0)" }
                    ?? "via a water"))
        }
        return Kind(name: "water bridges", count: both.count,
                    criteria: "a water hydrogen-bonded to both sides",
                    residues: both.sorted().compactMap { label(s, residue: $0) },
                    contacts: rows)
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
