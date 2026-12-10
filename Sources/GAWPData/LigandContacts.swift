import Foundation

/// **WHICH ATOMS OF THE DRAWN LIGAND TOUCH THE PROTEIN, AND WHAT THEY
/// TOUCH.**
///
/// Marc, 2026-12-10: *"on the ligand panel highlight the atoms in contact
/// with the protein using a subtle neon halo, label each halo with the
/// protein residue it contacts, give the label a hover over/tooltip with
/// more details on the interaction including type and distance"*.
///
/// **THIS IS IN `GAWPData` AND NOT IN THE CARD** for the reason the rest of
/// this project keeps relearning: `LigandCard` is a view in an executable
/// target that no test bundle can import, and a halo drawn against the
/// wrong atom looks exactly like a halo drawn against the right one. The
/// arithmetic — which dictionary atom is which modelled atom, which residue
/// is on the other end, which contact is nearest — is all here, where a
/// test can read it.
///
/// **THE JOIN IS THE ATOM NAME, and that is not an implementation detail.**
/// The depiction is drawn from the chemical component dictionary; the
/// contacts are indices into the structure. The two meet because the
/// dictionary and the file give an atom the same name — `PG`, `O1G`, `C5'`
/// — which is the same join `LigandClick` makes in the other direction. An
/// atom the experiment could not place has no index and simply gets no
/// halo, which is correct: there is no contact to draw.
public enum LigandContacts {

    /// One drawn atom that touches the protein.
    public struct Halo: Sendable, Equatable, Identifiable {
        public var id: String { atomName }
        /// The dictionary atom's name — what the card draws.
        public let atomName: String
        /// The nearest partner's residue, as a reader says it: `LYS 72`.
        /// This is the halo's LABEL, so it is the shortest true thing.
        public let label: String
        /// Every contact this atom makes, nearest first.
        public let contacts: [Detail]
        /// The nearest contact's distance, which decides the ordering and
        /// how bright the halo is drawn.
        public var nearest: Float { contacts.first?.distance ?? .infinity }

        /// The tooltip: one line per interaction, with everything that was
        /// computed about it.
        public var tooltip: String {
            let head = contacts.count == 1
                ? "\(atomName) — 1 interaction"
                : "\(atomName) — \(contacts.count) interactions"
            return ([head] + contacts.map(\.line)).joined(separator: "\n")
        }
    }

    /// One interaction, flattened for display.
    public struct Detail: Sendable, Equatable {
        public let kind: String
        public let residue: String
        public let partnerAtom: String
        public let distance: Float
        /// Whatever else the geometry settled — `parallel`, `T-shaped`,
        /// the water a bridge runs through. Carried verbatim rather than
        /// re-derived, because `Interactions` is where that was decided.
        public let note: String?

        /// `hydrogen bond to LYS 72 NZ · 2.84 Å`, plus the note when there
        /// is one. Marc asked for "type and distance (and anything else we
        /// have computed)", and the note IS the anything else.
        public var line: String {
            var s = "\(kind) to \(residue)"
            if !partnerAtom.isEmpty { s += " \(partnerAtom)" }
            s += String(format: " · %.2f Å", distance)
            if let note, !note.isEmpty { s += " · \(note)" }
            return s
        }
    }

    /// Halos for one ligand, keyed by the dictionary atom name.
    ///
    /// `contacts` is the profile already computed for this ligand, so
    /// nothing is measured again here — a second geometry pass would be a
    /// second answer, and the panel and the interactions list must agree.
    public static func halos(residue number: Int, chain: String,
                             contacts: [Interactions.Contact],
                             in s: Structure) -> [Halo] {
        // The ligand's own atoms, by index, so a contact can be read from
        // either end: `subjectAtoms` is normally the ligand, but a profile
        // built the other way round would otherwise silently draw nothing.
        var ligandAtoms: Set<Int> = []
        for r in s.residues where r.authSeqID == number {
            let chainName = r.chainIndex < s.chains.count
                ? s.chains[r.chainIndex].authAsymID : ""
            guard chain.isEmpty || chainName == chain else { continue }
            ligandAtoms.formUnion(r.atoms)
        }
        guard !ligandAtoms.isEmpty else { return [] }

        var byAtom: [String: [Detail]] = [:]
        for contact in contacts {
            // Whichever side is the ligand's is the side that gets haloed.
            let mine = contact.subjectAtoms.filter(ligandAtoms.contains)
            let theirs = contact.environmentAtoms.filter {
                !ligandAtoms.contains($0)
            }
            let (ligandSide, proteinSide) = mine.isEmpty
                ? (contact.environmentAtoms.filter(ligandAtoms.contains),
                   contact.subjectAtoms.filter { !ligandAtoms.contains($0) })
                : (mine, theirs)
            guard !ligandSide.isEmpty else { continue }

            let partner = proteinSide.first
            let residueLabel = partner.flatMap { label(ofAtom: $0, in: s) }
                ?? "the environment"
            let partnerAtom = partner.map { s.atomName($0) } ?? ""
            for i in ligandSide {
                let name = s.atomName(i)
                guard !name.isEmpty else { continue }
                byAtom[name, default: []].append(
                    Detail(kind: contact.kind, residue: residueLabel,
                           partnerAtom: partnerAtom,
                           distance: contact.distance,
                           note: contact.detail))
            }
        }

        return byAtom.map { name, details in
            let sorted = details.sorted { $0.distance < $1.distance }
            // **THE LABEL PREFERS A PROTEIN RESIDUE TO A WATER.**
            //
            // `computeInteractions` puts the waters in the environment on
            // purpose, so that a water bridge has something to bridge
            // through — which means the nearest contact to a phosphate is
            // quite often `HOH 635`. Marc asked for the halo to be
            // labelled with "the protein residue it contacts", and a card
            // labelled HOH three times answers a question nobody asked.
            // The water is still in the tooltip, where the bridge is the
            // whole point.
            let visible = sorted.first { !isWater($0.residue) } ?? sorted.first
            return Halo(atomName: name,
                        label: visible?.residue ?? "",
                        contacts: sorted)
        }
        // Nearest first, then by name, so the order is stable between
        // rebuilds — the card keys its hover on it.
        .sorted { $0.nearest == $1.nearest
                    ? $0.atomName < $1.atomName
                    : $0.nearest < $1.nearest }
    }

    /// The residue names that are a water, as `computeInteractions` lists
    /// them. Matched on the label's own first word so that this reads the
    /// same string the card draws.
    static func isWater(_ label: String) -> Bool {
        let comp = label.split(separator: " ").first.map(String.init) ?? ""
        return ["HOH", "DOD", "WAT"].contains(comp.uppercased())
    }

    /// `LYS 72`, or `LYS 72 B` when the structure has more than one chain
    /// — a residue number with no chain is ambiguous in a dimer, and this
    /// label is the only thing the halo shows without a hover.
    static func label(ofAtom i: Int, in s: Structure) -> String? {
        guard i >= 0, i < s.atomCount else { return nil }
        let r = s.residue(ofAtom: i)
        guard let number = r.authSeqID else { return nil }
        let chainName = r.chainIndex < s.chains.count
            ? s.chains[r.chainIndex].authAsymID : ""
        if s.chains.count > 1 && !chainName.isEmpty {
            return "\(r.compID) \(number) \(chainName)"
        }
        return "\(r.compID) \(number)"
    }
}
