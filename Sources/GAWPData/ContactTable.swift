import Foundation

/// **THE CONTACT TABLE, which the data for has been in the margin all
/// along.**
///
/// Marc, 2026-12-02, on the sixth margin tab: *"PLIP: Full PLIP table with
/// interaction types, atoms, distances, etc.; this should be clickable and
/// interactive with the structure"*.
///
/// `Interactions.Kind` has carried `contacts: [Contact]` since the panel
/// beside it was built, and the panel draws only `kind.count`. So the atoms
/// and the distances of every hydrogen bond, salt bridge and π-stack in the
/// structure have been computed, passed into the view, and thrown away at
/// the point of drawing — GAWP's commonest defect, in a shape that compiles
/// and renders and looks finished.
///
/// This turns them into rows a table can draw and a click can act on.
/// **FORMATTING LIVES HERE AND NOT IN THE VIEW** so the naming can be
/// tested without a window: what a row says about a residue is the same
/// claim the readout and the sequence ruler make, and three places saying
/// it three ways is how they come to disagree.
public enum ContactTable {

    /// One line of the table.
    public struct Row: Sendable, Equatable, Identifiable {
        public let id: String
        /// `hydrogen bond`, `salt bridge`, `π-stacking` — the kind's own
        /// name, unchanged, so the table and the counts above it cannot
        /// drift apart.
        public let kind: String
        /// The ligand side, named as the readout names it: `ATP O2'`.
        public let subject: String
        /// The protein side: `GLU 170 A`.
        public let environment: String
        /// Ångströms, to two places, which is the precision the geometry
        /// supports and more than a reader needs.
        public let distance: Float
        /// Whatever else the geometry settled — `parallel`, the bridging
        /// water — or nil.
        public let detail: String?
        /// **WHAT A CLICK SELECTS.** Every atom on both sides, so the
        /// table can hand the figure a selection rather than the view
        /// re-deriving one from the text it just formatted.
        public let atoms: [Int]
        /// The statement a click writes. §1: nothing changes the figure
        /// without a script line, and that holds for a table row exactly
        /// as it holds for a chip.
        public let statement: String
        /// **THE RESIDUE PHRASES, for the ruler's own path.**
        ///
        /// Marc, 2026-12-02: *"clicking on a residue should zoom and
        /// center on that residue … use 'look at' specs"*, and the panel
        /// rows *"clickable and interactive with the structure"*. A bare
        /// `select` highlights without going there, so a click on a
        /// contact row lit a residue somewhere off screen — true to the
        /// letter of §1 and useless. These go to `openFromPanel`, which
        /// runs the same three lines a sequence-ruler click runs: sticks,
        /// selection, and `look at`.
        public let phrases: [String]

        public init(id: String, kind: String, subject: String,
                    environment: String, distance: Float, detail: String?,
                    atoms: [Int], statement: String,
                    phrases: [String] = []) {
            self.id = id
            self.kind = kind
            self.subject = subject
            self.environment = environment
            self.distance = distance
            self.detail = detail
            self.atoms = atoms
            self.statement = statement
            self.phrases = phrases
        }
    }

    /// Rows for every contact in every kind, in the order the kinds were
    /// found — which is PLIP's own order, and the order the counts above
    /// the table are listed in.
    public static func rows(of kinds: [Interactions.Kind],
                            in s: Structure) -> [Row] {
        var out: [Row] = []
        for kind in kinds {
            for c in kind.contacts {
                // **THE LIGAND IS ALWAYS THE FIRST COLUMN, AND IT WAS
                // NOT.**
                //
                // `Contact.subjectAtoms` is named for the selection it was
                // computed from, but the geometry fills it with whichever
                // side the test cares about: `Measure.hydrogenBonds`
                // returns DONOR and ACCEPTOR. So the first version's table
                // read "SER 53 E N / ATP 355 E O1G" on one line and
                // "ATP 355 E N6 / GLU 121 E O" on the next — the same
                // table disagreeing with itself about which column is
                // which, which is the exact thing the comment here claimed
                // it prevented. Found by printing it and reading down the
                // column.
                //
                // Which side is the ligand is decided from the structure,
                // not from the field name: a residue of a polymer entity
                // or a water belongs to the environment.
                let aIsLigand = isLigand(c.subjectAtoms, in: s)
                let bIsLigand = isLigand(c.environmentAtoms, in: s)
                let ligandAtoms: [Int], proteinAtoms: [Int]
                if aIsLigand == bIsLigand {
                    // Neither side is a ligand, or both are: keep the
                    // geometry's own order rather than inventing one.
                    ligandAtoms = c.subjectAtoms
                    proteinAtoms = c.environmentAtoms
                } else if aIsLigand {
                    ligandAtoms = c.subjectAtoms
                    proteinAtoms = c.environmentAtoms
                } else {
                    ligandAtoms = c.environmentAtoms
                    proteinAtoms = c.subjectAtoms
                }
                let subject = label(ligandAtoms, in: s)
                let environment = label(proteinAtoms, in: s)
                guard !subject.isEmpty, !environment.isEmpty else { continue }
                out.append(Row(
                    id: c.id,
                    kind: kind.name,
                    subject: subject,
                    environment: environment,
                    distance: c.distance,
                    detail: c.detail,
                    atoms: ligandAtoms + proteinAtoms,
                    statement: statement(for: c, in: s),
                    phrases: phrases(for: c, in: s)))
            }
        }
        return out
    }

    /// Whether these atoms are a ligand: not a polymer residue, and not a
    /// water. The same rule `computeInteractions` uses to build the two
    /// selections in the first place, so the table cannot disagree with
    /// the counts above it about what a ligand is.
    static func isLigand(_ atoms: [Int], in s: Structure) -> Bool {
        for i in atoms {
            guard i >= 0, i < s.atomCount else { continue }
            let r = s.residue(ofAtom: i)
            if s.entities[r.entityID]?.type == .polymer { return false }
            if ["HOH", "DOD", "WAT"].contains(r.compID.uppercased()) {
                return false
            }
        }
        return !atoms.isEmpty
    }

    /// **A RESIDUE, NAMED THE WAY EVERY OTHER SURFACE NAMES IT.**
    ///
    /// `GLU 170 A` — compound, author number, author chain. A ring
    /// contact has several atoms in one residue and is named once; a
    /// contact spanning two residues names both, because collapsing it to
    /// the first would lose the half a reader is looking for.
    static func label(_ atoms: [Int], in s: Structure) -> String {
        var seen: [String] = []
        var atomNames: [String: [String]] = [:]
        for i in atoms {
            guard i >= 0, i < s.atomCount else { continue }
            let r = s.residue(ofAtom: i)
            let number = r.authSeqID.map(String.init) ?? ""
            let chain = r.chainIndex < s.chains.count
                ? s.chains[r.chainIndex].authAsymID : ""
            var name = r.compID
            if !number.isEmpty { name += " " + number }
            if !chain.isEmpty { name += " " + chain }
            if !seen.contains(name) { seen.append(name) }
            if i < s.atoms.nameID.count {
                let slot = Int(s.atoms.nameID[i])
                if slot >= 0, slot < s.atomNames.count {
                    atomNames[name, default: []].append(s.atomNames[slot])
                }
            }
        }
        // **ONE ATOM IS NAMED; SEVERAL ARE NOT.** A single atom is the
        // useful fact — which oxygen made the bond — and six atom names
        // after a residue is a ring written out longhand.
        return seen.map { residue -> String in
            let names = atomNames[residue] ?? []
            return names.count == 1 ? "\(residue) \(names[0])" : residue
        }.joined(separator: " + ")
    }

    /// **THE SENTENCE A CLICK WRITES.** §1 allows no state change without
    /// a script line, and a table row is not an exception to that. It
    /// names the two residues rather than the atoms, because the grammar
    /// has a noun for a residue and none for an atom.
    /// The residue phrases a click opens, for `openFromPanel`.
    static func phrases(for c: Interactions.Contact,
                        in s: Structure) -> [String] {
        var out: [String] = []
        for i in c.subjectAtoms + c.environmentAtoms {
            guard i >= 0, i < s.atomCount else { continue }
            let r = s.residue(ofAtom: i)
            guard let number = r.authSeqID else { continue }
            let chain = r.chainIndex < s.chains.count
                ? s.chains[r.chainIndex].authAsymID : ""
            let phrase = chain.isEmpty
                ? "residue \(number)"
                : "residue \(number) of chain \(chain)"
            if !out.contains(phrase) { out.append(phrase) }
        }
        return out
    }

    static func statement(for c: Interactions.Contact,
                          in s: Structure) -> String {
        var phrases: [String] = []
        for i in c.subjectAtoms + c.environmentAtoms {
            guard i >= 0, i < s.atomCount else { continue }
            let r = s.residue(ofAtom: i)
            guard let number = r.authSeqID else { continue }
            let chain = r.chainIndex < s.chains.count
                ? s.chains[r.chainIndex].authAsymID : ""
            let phrase = chain.isEmpty
                ? "residue \(number)"
                : "residue \(number) of chain \(chain)"
            if !phrases.contains(phrase) { phrases.append(phrase) }
        }
        guard !phrases.isEmpty else { return "" }
        return "select " + phrases.joined(separator: " and ")
    }
}
