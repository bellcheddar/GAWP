import Foundation

/// **HOW GAWP NAMES ONE RESIDUE, in one place.**
///
/// `residue 45 of chain A` — a phrase §5 resolves, so anything that can name
/// a residue can hand the scene a sentence rather than an index.
///
/// Marc, 2026-11-29: *"all annotations and chips should be interactive with
/// the structure on the canvas like the sequence ruler is."* That parity is
/// only real if every surface says the residue the SAME way: the ruler opens
/// `residue 45 of chain A`, and a chip that opened `res 45:A` would write a
/// second sentence for the same atoms and the two would not close each other.
///
/// It was written twice before today — `CanvasWorkspace.residuePhrase` for
/// the ruler and the viewport, `Interactions.label` for the interaction
/// rows — character for character, in two modules. A rule written twice is a
/// rule that will be repaired once.
public enum ResiduePhrase {

    /// The phrase for a residue index, or nil when the file gives no author
    /// numbering to say it with.
    ///
    /// Nil rather than a guess: a residue with no `authSeqID` cannot be
    /// named in a sentence a reader could have typed, and inventing a number
    /// for it would put a line in the script that selects the wrong atoms on
    /// replay.
    public static func of(_ r: Int, in s: Structure) -> String? {
        guard r >= 0, r < s.residues.count else { return nil }
        let res = s.residues[r]
        guard let n = res.authSeqID else { return nil }
        let chain = s.chains[Int(res.chainIndex)].authAsymID
        return "residue \(n) of chain \(chain)"
    }

    /// **THE SAME RESIDUE, WRITTEN FOR A READER RATHER THAN FOR THE
    /// PARSER.** `Residue GLU 170 of chain E`.
    ///
    /// Marc, 2026-12-02: *"residue name in bottom panel should report the
    /// residue name for example, 'Residue GLU 170 of chain E 9 atoms' for
    /// 1atp"*. The one line showed the script's own phrase, `residue 170 of
    /// chain E`, which is what the grammar selects by and says nothing
    /// about WHICH residue it is — the fact a structural biologist reads
    /// first.
    ///
    /// Not a second spelling of `of(_:in:)`: this is never parsed and never
    /// written to a script. `GLU` is not in §5's noun for a residue, so a
    /// sentence carrying it would not round-trip, and the two are kept
    /// apart here so that cannot be got wrong by accident.
    ///
    /// Nil on the same terms as `of(_:in:)` — no author number, no phrase.
    public static func reading(_ r: Int, in s: Structure) -> String? {
        guard r >= 0, r < s.residues.count else { return nil }
        let res = s.residues[r]
        guard let n = res.authSeqID else { return nil }
        let chain = s.chains[Int(res.chainIndex)].authAsymID
        return "Residue \(res.compID) \(n) of chain \(chain)"
    }

    /// The distinct residues a set of ATOM indices belongs to, named, in the
    /// order the atoms arrived.
    public static func ofAtoms(_ atoms: [Int], in s: Structure) -> [String] {
        var seen = Set<Int>()
        var out: [String] = []
        for a in atoms where a >= 0 && a < s.atoms.count {
            let r = Int(s.atoms.residueIndex[a])
            guard seen.insert(r).inserted, let l = of(r, in: s) else { continue }
            out.append(l)
        }
        return out
    }

    /// **ONLY THE RESIDUES THAT HAVE ATOMS.**
    ///
    /// A residue the sequence declares and the coordinates never observed is
    /// real — `isObserved` is false and `ANNOTATION.md` draws it as a
    /// texture — but it cannot be shown as sticks and selecting it selects
    /// nothing. 2RH1 found this: β2AR's N-glycosylation sequons are at
    /// residues 6 and 15, the N-terminus is disordered and unmodelled, and
    /// a panel chip offered to show three residues that have no atoms.
    ///
    /// So anything that OFFERS residues to click filters here, and a set
    /// that empties is a set the panel must say is not modelled rather than
    /// draw live. R2: the absence is louder than the silence.
    public static func observed(_ residues: [Int], in s: Structure) -> [String] {
        ofResidues(residues.filter {
            $0 >= 0 && $0 < s.residues.count && s.residues[$0].isObserved
        }, in: s)
    }

    /// The distinct residues in a set of RESIDUE indices, named, in order.
    public static func ofResidues(_ residues: [Int], in s: Structure) -> [String] {
        var seen = Set<Int>()
        var out: [String] = []
        for r in residues {
            guard seen.insert(r).inserted, let l = of(r, in: s) else { continue }
            out.append(l)
        }
        return out
    }
}

extension ResiduePhrase {

    /// **MANY RESIDUES AS ONE PHRASE PER CHAIN, which is §5's `list`.**
    ///
    /// `residues 45 and 46 and 47 of chain A` rather than
    /// `residue 45 of chain A and residue 46 of chain A and …`. Both say the
    /// same thing and the grammar reads them very differently:
    ///
    ///   * the list is ONE noun phrase with a list inside it — flat, read in
    ///     a loop, 60 residues in 0.01 s;
    ///   * the conjunction is a noun phrase per residue, and the lookahead
    ///     that decides whether an `and` begins one recurses through the
    ///     whole tail. Sixty of them overflowed a test thread's stack
    ///     (SIGBUS) even after the cost per term was made linear.
    ///
    /// GAWP writes this sentence itself, from a ruler drag or a panel chip,
    /// so GAWP is the one that has to write it well. The conjunction is left
    /// for joining CHAINS, where the count is two or three and never
    /// hundreds.
    ///
    /// Falls back to the plain conjunction when any phrase is not one this
    /// type wrote — a rendering it cannot read is a rendering it must not
    /// reassemble, since guessing would put a line in the script that
    /// selects atoms nobody named.
    public static func listed(_ phrases: [String]) -> String {
        var order: [String] = []
        var numbers: [String: [String]] = [:]
        for phrase in phrases {
            guard let (n, chain) = parts(of: phrase) else {
                return phrases.joined(separator: " and ")
            }
            if numbers[chain] == nil { order.append(chain) }
            numbers[chain, default: []].append(n)
        }
        return order.map { chain -> String in
            let ns = numbers[chain] ?? []
            return ns.count == 1
                ? "residue \(ns[0]) of chain \(chain)"
                : "residues \(ns.joined(separator: " and ")) of chain \(chain)"
        }.joined(separator: " and ")
    }

    /// The number and chain inside a phrase this type wrote, or nil.
    ///
    /// Deliberately strict: it reads back exactly the shape `of` writes and
    /// nothing else.
    static func parts(of phrase: String) -> (number: String, chain: String)? {
        let words = phrase.split(separator: " ").map(String.init)
        guard words.count == 5, words[0] == "residue", words[2] == "of",
              words[3] == "chain" else { return nil }
        return (words[1], words[4])
    }
}
