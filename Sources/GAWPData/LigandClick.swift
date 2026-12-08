import Foundation

/// **WHAT A CLICK ON THE LIGAND DEPICTION DOES.**
///
/// Marc asked for the 2-D depiction to be clickable, and chose what a click
/// should do: *"Both: select and highlight"* — the atom selected in the
/// figure, and the interactions it makes highlighted with it.
///
/// §1 allows no change to the figure without a script line, so a click has
/// to write a sentence. Until 2026-12-08 there was no sentence for one atom
/// of one residue, and `ContactTable.phrases` says so in its own comment:
/// *"It names the two residues rather than the atoms, because the grammar
/// has a noun for a residue and none for an atom."* The resolver now reads
/// `of residue 355 of chain E`, so there is one.
///
/// This lives in `GAWPData` and not in the card because a view cannot be
/// asserted against: the thing worth checking is that a click on the PG of
/// an ATP names THAT phosphate and the residues it touches, which is a
/// question about a structure and a contact list.
public enum LigandClick {

    /// What one click resolved to.
    public struct Target: Sendable, Equatable {
        /// The atom's own name in the file — `PG`, `O1G`, `C5'`.
        public let atomName: String
        /// **THE ATOM, THEN ITS PARTNERS.** The order matters: the first
        /// phrase is what the reader clicked, and `openFromPanel` frames
        /// the whole list, so the atom leading it is what the view
        /// centres on.
        public let phrases: [String]
        /// The sentence the journal records.
        public let statement: String
        /// How many contacts touch this atom. Zero is a FACT and not a
        /// failure — most atoms of a bound ligand make no interaction at
        /// all, and a click on one of those selects the atom and says so
        /// by highlighting nothing.
        public let interactions: Int
    }

    /// The phrase for one named atom of one numbered residue.
    public static func phrase(atomNamed name: String, residue number: Int,
                              chain: String) -> String {
        let atom = "atoms named \(name)"
        if chain.isEmpty { return "\(atom) of residue \(number)" }
        return "\(atom) of residue \(number) of chain \(chain)"
    }

    /// The residue phrase for an atom index, as `ContactTable` writes it.
    static func residuePhrase(ofAtom i: Int, in s: Structure) -> String? {
        guard i >= 0, i < s.atomCount else { return nil }
        let r = s.residue(ofAtom: i)
        guard let number = r.authSeqID else { return nil }
        let chain = r.chainIndex < s.chains.count
            ? s.chains[r.chainIndex].authAsymID : ""
        return chain.isEmpty
            ? "residue \(number)"
            : "residue \(number) of chain \(chain)"
    }

    /// **THE ATOM IN THE FILE THAT THE DICTIONARY ATOM IS.**
    ///
    /// The depiction is drawn from the chemical component dictionary, whose
    /// atoms carry the same names as the modelled ones — that is what makes
    /// the match possible at all. A dictionary atom with no counterpart in
    /// the file is normal: hydrogens are usually absent, and so is any atom
    /// the experiment could not place.
    public static func atomIndex(named name: String, residue number: Int,
                                 chain: String, in s: Structure) -> Int? {
        for r in s.residues {
            guard r.authSeqID == number else { continue }
            if !chain.isEmpty {
                guard r.chainIndex < s.chains.count,
                      s.chains[r.chainIndex].authAsymID == chain
                else { continue }
            }
            for i in r.atoms where s.atomName(i) == name { return i }
        }
        return nil
    }

    /// What a click on one depiction atom selects and highlights.
    ///
    /// Returns nil only when the clicked atom is not in the file, which is
    /// the one case where there is nothing truthful to select — and the
    /// caller says so rather than selecting the ligand instead.
    public static func target(atomNamed name: String, residue number: Int,
                              chain: String, in s: Structure,
                              contacts: [Interactions.Contact]) -> Target? {
        guard let i = atomIndex(named: name, residue: number,
                                chain: chain, in: s) else { return nil }
        var phrases = [phrase(atomNamed: name, residue: number, chain: chain)]
        var touching = 0
        for c in contacts {
            // **EITHER SIDE.** The ligand is normally the subject, but the
            // profile is run in both directions for a structure with two
            // ligands, and an interaction is not less real for having been
            // found from the other end.
            let onSubject = c.subjectAtoms.contains(i)
            let onEnvironment = c.environmentAtoms.contains(i)
            guard onSubject || onEnvironment else { continue }
            touching += 1
            for j in onSubject ? c.environmentAtoms : c.subjectAtoms {
                guard let p = residuePhrase(ofAtom: j, in: s) else { continue }
                if !phrases.contains(p) { phrases.append(p) }
            }
        }
        return Target(atomName: name, phrases: phrases,
                      statement: "select " + phrases.joined(separator: " and "),
                      interactions: touching)
    }
}
