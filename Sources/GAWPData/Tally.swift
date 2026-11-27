import Foundation
import GAWPGrammar

/// **THE ANSWER TO `count the waters`.**
///
/// Marc picked `count` off fable's E.7 list on 2026-11-27: *"the kind of
/// thing you ask a viewer twenty times a day"*. Until then the only way to
/// get a number out of GAWP was to select something and read the halo's
/// count off the margin — which means changing the figure in order to ask a
/// question about it.
///
/// **THE UNIT COMES FROM THE NOUN, NOT FROM THE ATOMS.** "How many waters"
/// is not a question about atoms: a water is one oxygen in most structures
/// and three atoms in a neutron one, so answering 138 for one file and 414
/// for the other would be arithmetically correct and useless. `count the
/// waters` counts WATERS; `count the chains` counts chains; `count the
/// atoms` counts atoms. The other numbers are given in brackets, because
/// the one you did not ask for is often the one you wanted.
public struct Tally: Sendable, Equatable {

    /// What the noun was about, which is what the first number counts.
    public enum Unit: String, Sendable, Equatable {
        case atoms, residues, chains
    }

    public let unit: Unit
    public let atoms: Int
    public let residues: Int
    public let chains: Int
    /// **HOW MANY MODELS THE COUNT IS PER.**
    ///
    /// 1 for a crystal structure, and 10 for an NMR ensemble — where the
    /// numbers above are per MODEL and the sentence says so.
    ///
    /// Found by asking what `count` does to 1D3Z, a committed fixture:
    /// `count the residues` answered **760 residues in 10 chains**, which
    /// is arithmetically correct and reads as a decamer. Ubiquitin is 76
    /// residues in one chain, modelled ten times. The same question that
    /// found `mutate` changing one model of ten.
    public let models: Int

    public init(unit: Unit, atoms: Int, residues: Int, chains: Int,
                models: Int = 1) {
        self.unit = unit
        self.atoms = atoms
        self.residues = residues
        self.chains = chains
        self.models = models
    }

    /// The count in the unit asked about.
    public var answer: Int {
        switch unit {
        case .atoms: return atoms
        case .residues: return residues
        case .chains: return chains
        }
    }

    /// **THE SENTENCE A PERSON READS**, with the numbers they did not ask
    /// for in brackets and nothing they already know.
    ///
    ///     count the waters      → 138 waters (138 atoms)
    ///     count the chains      → 2 chains (3914 atoms in 656 residues)
    ///     count the atoms       → 5072 atoms
    ///     count the protein     → 656 residues in 2 chains (3914 atoms)
    ///
    /// A plural noun for the unit, and the singular when the answer is one:
    /// "1 chains" is the tell of a program that does not read its own
    /// output.
    public func sentence(noun: String? = nil) -> String {
        let (value, criteria) = parts(noun: noun)
        return criteria.isEmpty ? value : "\(value) (\(criteria))"
    }

    /// **THE ANSWER AND ITS CRITERIA, SEPARATELY**, because that is the
    /// shape the app's answer line takes: a measurement shows its value
    /// large and the criteria it was taken under beside it, and a count is
    /// the same kind of thing. Splitting a formatted sentence back apart on
    /// its bracket would be a second format read by a string search.
    public func parts(noun: String? = nil) -> (value: String,
                                               criteria: String) {
        let n = answer
        let head = "\(n) \(Self.name(noun ?? unit.rawValue, n))"
        var extras: [String] = []
        if unit != .chains, chains > 1 {
            extras.append("in \(chains) chains")
        }
        // **NOT `residues != n`, WHICH WAS A COINCIDENCE TEST.** It was
        // there to stop "138 waters (138 residues, 138 atoms)" repeating
        // itself, and it suppressed the residue count whenever the two
        // numbers happened to match — so a one-residue chain read "1 chain
        // (31 atoms)" and lost the fact it was one residue. The unit is
        // what decides whether a number is already said, not its value.
        if unit != .residues {
            extras.append("\(residues) \(Self.name("residues", residues))")
        }
        if unit != .atoms {
            extras.append("\(atoms) \(Self.name("atoms", atoms))")
        }
        // **AND WHETHER THAT IS PER MODEL.** It goes in the VALUE and not
        // the criteria, because a reader who misses it misreads the number
        // by a factor of ten. Measured on 1D3Z: `76 residues in each of 10
        // models (1231 atoms)` — no "in 1 chain", because the chain count
        // is of ONE model and a single chain is not worth a clause.
        let perModel = models > 1 ? " in each of \(models) models" : ""
        guard !extras.isEmpty else { return (head + perModel, "") }
        // `in 2 chains` reads as part of the VALUE, not as a criterion:
        // "103 waters in 2 chains" is one fact about what was counted.
        if extras.first?.hasPrefix("in ") == true {
            let first = extras.removeFirst()
            return ("\(head) \(first)\(perModel)",
                    extras.joined(separator: ", "))
        }
        return (head + perModel, extras.joined(separator: ", "))
    }

    /// Singular when there is one of it. English plurals only where the
    /// nouns this is called with need them, which is a closed set: the
    /// entity names in `GRAMMAR.md` §5 plus the three units.
    static func name(_ noun: String, _ n: Int) -> String {
        guard n == 1 else {
            // Already plural, as every entity name in the table is.
            if noun.hasSuffix("s") || noun.hasSuffix("x") { return noun }
            return noun + "s"
        }
        if noun.hasSuffix("ies") { return String(noun.dropLast(3)) + "y" }
        if noun.hasSuffix("ches") || noun.hasSuffix("xes") {
            return String(noun.dropLast(2))
        }
        if noun.hasSuffix("s"), !noun.hasSuffix("ss") {
            return String(noun.dropLast())
        }
        return noun
    }
}

public extension Structure {

    /// Count a resolved selection in the unit the noun asked about.
    ///
    /// **HYDROGENS ARE COUNTED WHEN THEY WERE ASKED FOR AND NOT OTHERWISE.**
    /// `count the atoms` on a structure with riding hydrogens would
    /// otherwise answer a number no crystallographer means by "how many
    /// atoms", and `count the hydrogens` has to count them or it is not an
    /// answer. The selection already decides this: `the hydrogens` resolves
    /// to hydrogens, so counting whatever is IN the selection is right in
    /// both cases, and this is a note rather than a rule.
    func tally(_ selection: Selection, as unit: Tally.Unit) -> Tally {
        // **ONE MODEL, AND THE SENTENCE SAYS HOW MANY THERE ARE.**
        //
        // An NMR ensemble carries each residue once per model, so counting
        // across the selection answers ten times the truth: 1D3Z reported
        // `760 residues in 10 chains` for a 76-residue protein modelled ten
        // times, which reads as a decamer. Counting within the lowest model
        // present and saying "in each of 10 models" is the answer to the
        // question that was asked.
        var models = Set<Int32>()
        for a in selection.atomIndices { models.insert(atoms.modelNumber[a]) }
        let only = models.min()
        var residues = Set<Int32>()
        var chains = Set<Int>()
        var atoms = 0
        for a in selection.atomIndices {
            if models.count > 1, self.atoms.modelNumber[a] != only { continue }
            atoms += 1
            let r = atoms_residueIndex(a)
            residues.insert(r)
            chains.insert(Int(self.residues[Int(r)].chainIndex))
        }
        return Tally(unit: unit, atoms: atoms,
                     residues: residues.count, chains: chains.count,
                     models: max(1, models.count))
    }

    private func atoms_residueIndex(_ a: Int) -> Int32 {
        atoms.residueIndex[a]
    }
}

public extension Tally {

    /// **WHICH UNIT A NOUN IS ABOUT.**
    ///
    /// Written out rather than derived, because the derivation anybody
    /// reaches for first — "does the word end in `s`" — gets `the protein`
    /// wrong, and `the protein` is the commonest thing anyone counts.
    static func unit(for entity: Entity) -> Unit {
        switch entity {
        case .atoms, .hydrogens, .metals, .heteroatoms:
            return .atoms
        case .chains:
            return .chains
        default:
            return .residues
        }
    }

    /// The word to put after the number, from the noun the user typed.
    ///
    /// `count the waters` answers in waters, not in residues: the question's
    /// own noun is the honest unit name, and the entity enum's raw value is
    /// that noun. Entities whose name is not a countable noun — `the
    /// protein`, `the backbone` — fall back to the unit, so `count the
    /// protein` answers "656 residues" rather than "656 proteins".
    static func noun(for entity: Entity) -> String? {
        switch entity {
        case .water: return "waters"
        case .residues: return "residues"
        case .chains: return "chains"
        case .atoms: return "atoms"
        case .hydrogens: return "hydrogens"
        case .metals: return "metal atoms"
        case .helices: return "helices"
        case .sheets: return "strands"
        case .loops: return "loops"
        case .sidechains: return "sidechains"
        case .disulfides: return "cysteines in disulphides"
        case .heteroatoms: return "heteroatoms"
        default: return nil
        }
    }
}
