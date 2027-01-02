import Foundation

/// **A CHAIN CALLED SOMETHING ELSE, AND RESIDUES NUMBERED FROM SOMEWHERE
/// ELSE**, 2027-01-01.
///
/// `rename chain I to chain P` and `renumber chain I from 1`: what every
/// other viewer does by rewriting a field of each atom. The names are what
/// a reader types, what a label prints, what a key says and what an
/// exported file carries, and all of those follow.
///
/// **WHAT DOES NOT FOLLOW IS WHAT THE FILE IS KNOWN BY ELSEWHERE.** SIFTS
/// maps "chain I of 1ATP" to a UniProt entry; KLIFS numbers a kinase's
/// pocket in the author's numbers; a SITE record lists residues by the
/// chain and number deposited. None of them hears about a script's
/// renaming. So the structure keeps the file's names beside the new ones
/// (`fileChainIDs`, `fileSeqIDs`), and a lookup against a database asks
/// for those. The annotations the structure already carries are keyed by
/// residue INDEX, which a renaming does not touch.
///
/// Nothing moves and no atom is added or removed: indices, coordinates,
/// entities and label (dictionary) numbering are as they were.
public enum Renaming {

    public struct Refusal: Error, Equatable, CustomStringConvertible {
        public let reason: String
        public var description: String { reason }
    }

    /// A chain name a file can carry: one to four letters or digits.
    /// mmCIF allows more; PDB allows one, and the writer says so when
    /// asked for a PDB file.
    public static func isChainName(_ s: String) -> Bool {
        (1...4).contains(s.count)
            && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    /// Every chain the file calls — or a script has already renamed to —
    /// `from`, called `to`.
    public static func chain(_ from: String, to: String,
                             in s: Structure) throws -> (Structure, String) {
        guard isChainName(to) else {
            throw Refusal(reason: "`\(to)` is not a chain name: one to "
                + "four letters or digits")
        }
        let named = s.chains.indices.filter { s.chains[$0].authAsymID == from }
        guard !named.isEmpty else {
            let have = orderedNames(s).joined(separator: ", ")
            throw Refusal(reason: "there is no chain \(from) here; the "
                + "chains are \(have)")
        }
        guard from != to else {
            throw Refusal(reason: "chain \(from) is already called that")
        }
        // Two chains under one name could not be told apart by anything
        // that reads a name, which is every sentence.
        guard !s.chains.contains(where: { $0.authAsymID == to }) else {
            throw Refusal(reason: "there is already a chain \(to), and two "
                + "chains with one name could not be told apart. Rename "
                + "that one first")
        }
        var out = s
        if out.fileChainIDs == nil {
            out.fileChainIDs = s.chains.map(\.authAsymID)
        }
        for i in named {
            let c = s.chains[i]
            out.chains[i] = Chain(authAsymID: to, labelAsymID: c.labelAsymID,
                                  entityID: c.entityID, residues: c.residues)
        }
        let residues = named.reduce(0) { $0 + s.chains[$1].residues.count }
        return (out, "chain \(from) is chain \(to): \(residues) "
            + "residue\(residues == 1 ? "" : "s"). The file's own name is "
            + "kept for what is looked up by it")
    }

    /// The residues at `indices`, shifted so that the lowest-numbered of
    /// them is `start` and each keeps its distance from it: a gap in the
    /// model stays a gap, and an insertion code stays where it was.
    public static func residues(_ indices: Set<Int>, from start: Int,
                                in s: Structure) throws -> (Structure, String) {
        let numbered = indices.filter { s.residues[$0].authSeqID != nil }
        guard let lowest = numbered.compactMap({ s.residues[$0].authSeqID })
            .min() else {
            throw Refusal(reason: "nothing named there has a residue number")
        }
        let shift = start - lowest
        guard shift != 0 else {
            throw Refusal(reason: "those residues already start at \(start)")
        }
        // A shifted residue must not land on one that is staying: chain,
        // number and insertion code are how a residue is named.
        func key(_ i: Int, _ n: Int) -> String {
            let r = s.residues[i]
            // Per model: an ensemble repeats every number once a model.
            let model = r.atoms.isEmpty ? 0
                : Int(s.atoms.modelNumber[r.atoms.lowerBound])
            return "\(model)|\(s.chains[r.chainIndex].authAsymID)|\(n)|"
                + (r.insCode ?? "")
        }
        var taken = Set<String>()
        for (i, r) in s.residues.enumerated() where !numbered.contains(i) {
            if let n = r.authSeqID { taken.insert(key(i, n)) }
        }
        // In file order, so the residue named in a refusal is the first
        // that collides and the same one every run.
        for i in numbered.sorted() {
            let n = s.residues[i].authSeqID! + shift
            guard !taken.contains(key(i, n)) else {
                let c = s.chains[s.residues[i].chainIndex].authAsymID
                throw Refusal(reason: "residue \(s.residues[i].authSeqID!) "
                    + "of chain \(c) would become \(n), and chain \(c) "
                    + "already has a residue \(n) that was not named. "
                    + "Renumber the whole chain, or from a number that is "
                    + "free")
            }
        }
        var out = s
        if out.fileSeqIDs == nil {
            out.fileSeqIDs = s.residues.map(\.authSeqID)
        }
        for i in numbered {
            let r = s.residues[i]
            out.residues[i] = Residue(
                compID: r.compID, authSeqID: r.authSeqID! + shift,
                labelSeqID: r.labelSeqID, insCode: r.insCode,
                chainIndex: r.chainIndex, entityID: r.entityID,
                isObserved: r.isObserved, atoms: r.atoms)
        }
        let highest = numbered.compactMap { s.residues[$0].authSeqID }.max()!
        let chains = Set(numbered.map {
            s.chains[s.residues[$0].chainIndex].authAsymID
        }).sorted()
        let whose = chains.count == 1 ? "chain \(chains[0])"
            : "chains \(chains.joined(separator: ", "))"
        return (out, "\(numbered.count) residue"
            + "\(numbered.count == 1 ? "" : "s") of \(whose): "
            + "\(lowest) to \(highest) are \(lowest + shift) to "
            + "\(highest + shift), each moved by "
            + "\(shift > 0 ? "+" : "")\(shift), so a gap in the model is "
            + "still a gap")
    }

    static func orderedNames(_ s: Structure) -> [String] {
        var seen = Set<String>()
        return s.chains.map(\.authAsymID).filter { seen.insert($0).inserted }
    }
}

extension Structure {
    /// What the FILE calls the chain at `chainIndex`. The name to give a
    /// database; `chains[i].authAsymID` is the name to give a reader.
    public func fileChainID(_ chainIndex: Int) -> String {
        fileChainIDs?[chainIndex] ?? chains[chainIndex].authAsymID
    }

    /// The FILE's author number of the residue at `residueIndex`.
    public func fileSeqID(_ residueIndex: Int) -> Int? {
        if let fileSeqIDs { return fileSeqIDs[residueIndex] }
        return residues[residueIndex].authSeqID
    }

    /// What the FILE calls the chain a reader calls `name`: the name to
    /// hand a database when what is in hand is the name a sentence used.
    public func fileChainName(said name: String) -> String {
        guard let fileChainIDs,
              let i = chains.firstIndex(where: { $0.authAsymID == name })
        else { return name }
        return fileChainIDs[i]
    }

    /// What a chain the file calls `name` is called now, when a script
    /// has renamed it and no chain has that name any more.
    public func renamed(fileChain name: String) -> String? {
        guard let fileChainIDs,
              !chains.contains(where: { $0.authAsymID == name }),
              let i = fileChainIDs.firstIndex(of: name) else { return nil }
        return chains[i].authAsymID
    }
}
