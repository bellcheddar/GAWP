// Generator ②: PDB-grounded instantiation (`LLM.md` §4②, task 3.3).
//
// The acceptance criterion is "all chain/residue/ligand identifiers real", and
// the reason is a specific failure mode: a model trained on invented
// identifiers learns the SHAPE of a residue number without learning that it
// refers to something. It then confidently emits `show chain Q` for a structure
// with chains A and B, or `colour residue 804` in a 76-residue protein — and
// because the statement is grammatically perfect, nothing downstream catches it.
// `LLM.md` §6's "0% silent wrong-residue" gate exists for exactly this.
//
// So generator ② picks a real structure first and then draws every identifier
// from that structure's own contents. A statement mentioning 2RH1 and chain B
// is a statement about a chain 2RH1 actually has.

import Foundation
import GAWPGrammar
import GAWPData

/// Everything one real structure can supply to a template.
public struct GroundedStructure: Sendable {
    public let accession: String
    /// Author chain ids, which is what a user types (`GRAMMAR.md` §9.1).
    public let chains: [String]
    /// Ligand and other non-polymer component ids actually present.
    public let ligands: [String]
    /// Observed author residue numbers per chain, so a range is real at both
    /// ends and the residues between them exist.
    public let residueNumbers: [String: [Int]]
    /// Standard residue names present, for `named` filters.
    public let residueTypes: [String]
    public let hasWater: Bool
    public let residueCount: Int

    /// A real author-numbered range inside one chain.
    public func range(in chain: String,
                      using generator: inout some RandomNumberGenerator)
        -> (lo: Int, hi: Int)? {
        guard let numbers = residueNumbers[chain], numbers.count >= 4 else {
            return nil
        }
        // Distinct and sorted HERE too, not only at construction. `range`
        // promises a real two-ended range, and a promise that holds only when
        // the caller built the input correctly is not one — a
        // `GroundedStructure` can be made directly, and the test suite does
        // exactly that.
        let sorted = Array(Set(numbers)).sorted()
        guard sorted.count >= 4 else { return nil }
        let i = Int.random(in: 0..<(sorted.count - 2), using: &generator)
        let j = Int.random(in: (i + 1)..<sorted.count, using: &generator)
        let (lo, hi) = (sorted[i], sorted[j])
        // Distinct values at distinct indices of a deduplicated sorted array,
        // so this cannot fire — asserted rather than assumed, because the
        // degenerate case is silent and produces an uncanonical label far
        // downstream.
        guard lo < hi else { return nil }
        return (lo, hi)
    }

    /// Whether a claim about this structure is true. Used by the test suite to
    /// check the generator rather than trusting it.
    public func contains(chain: String) -> Bool { chains.contains(chain) }
    public func contains(ligand: String) -> Bool { ligands.contains(ligand) }
    public func contains(residue n: Int, inChain chain: String) -> Bool {
        residueNumbers[chain]?.contains(n) ?? false
    }
}

public enum Grounding {

    /// Non-polymer components that are crystallisation chemistry rather than
    /// ligands of interest. Same list the selection engine uses, and for the
    /// same reason: a training corpus full of `show the ligand` meaning
    /// glycerol teaches the model that glycerol is what people care about.
    static let additives: Set<String> = [
        "HOH", "DOD", "WAT", "GOL", "EDO", "PEG", "PG4", "PGE", "SO4", "PO4",
        "ACT", "ACY", "DMS", "MPD", "TRS", "EPE", "IMD", "CIT", "MES", "FMT",
        "NO3", "BU1", "BU2", "ACM", "MOH", "IPA", "TLA", "CL", "BR", "IOD",
        "NA", "K", "MG", "CA", "ZN", "UNX", "UNL",
    ]

    /// Reads a structure into the pools a template can draw on.
    public static func describe(_ s: Structure) -> GroundedStructure {
        var chains = Set<String>()
        var ligands = Set<String>()
        var numbers: [String: [Int]] = [:]
        var types = Set<String>()
        var water = false
        var observedCount = 0

        for (i, r) in s.residues.enumerated() {
            let chain = s.chains[r.chainIndex].authAsymID
            guard !chain.isEmpty else { continue }
            if ["HOH", "DOD", "WAT"].contains(r.compID) { water = true }

            if Aligner.oneLetter(r.compID) != nil {
                // A polymer residue: its chain and number are things a user
                // can refer to, but only if it was actually observed.
                if r.isObserved {
                    observedCount += 1
                    chains.insert(chain)
                    if let n = r.authSeqID { numbers[chain, default: []].append(n) }
                    types.insert(r.compID)
                }
            } else if !additives.contains(r.compID) {
                // A real ligand: present, not bench chemistry.
                let atoms = r.atoms.count
                // One- or two-atom components are ions, not ligands.
                if atoms >= 6 { ligands.insert(r.compID) }
            }
            _ = i
        }
        // DISTINCT numbers, sorted. Author numbering is not unique: an
        // insertion code gives two observed residues the same `authSeqID`
        // (14 and 14A both read as 14), so appending without dedup let
        // `range` draw `sorted[i] == sorted[j]` at two different indices and
        // emit `from 14 to 14` — which is not canonical, because the parser
        // normalises a one-residue range to `residues 14`.
        //
        // The four original fixtures never showed this: all had long
        // contiguous chains and no insertion codes. It appeared on the first
        // corpus build over the 106 new entries, in an antibody chain — which
        // is where immunoglobulin numbering uses insertion codes most heavily.
        // The generator's own guard caught it and REFUSED to write the corpus
        // rather than emitting a bad label, which is the behaviour task 3.2
        // built that guard for.
        let distinct = numbers.mapValues { Array(Set($0)).sorted() }
        return GroundedStructure(
            accession: s.id.lowercased(),
            chains: chains.sorted(),
            ligands: ligands.sorted(),
            residueNumbers: distinct,
            residueTypes: types.sorted(),
            hasWater: water,
            residueCount: observedCount)
    }

    /// Loads the committed fixtures. Offline by construction (BUILD.md R7).
    /// Reads every fixture directory and unions the result.
    ///
    /// Task 3.3 asks for ~200k grounded pairs with "all chain/residue/ligand
    /// identifiers real". Four single-chain fixtures cannot supply that — the
    /// generator exhausted at ~51.6k because there were only so many real
    /// identifiers to draw from, and the shortfall was a CORPUS limit, not a
    /// generator bug. `fixtures/pdb` holds 106 further public entries spanning
    /// enzymes, kinases, GPCRs, nucleic acids, membrane proteins,
    /// metalloproteins and PETases, which is what makes the target reachable.
    ///
    /// A structure that fails to parse is skipped rather than fatal: a fixture
    /// set is a convenience, and one unreadable file should not stop a corpus
    /// build.
    public static func fromFixtures(directories: [URL]) throws
        -> [GroundedStructure] {
        var out: [GroundedStructure] = []
        var seen = Set<String>()
        for d in directories {
            for s in try fromFixtures(directory: d) {
                // Dedup by identity, since `fixtures/cif` and `fixtures/pdb`
                // may hold the same entry and a duplicated structure would
                // silently weight its identifiers twice.
                let key = s.accession.lowercased()
                if seen.insert(key).inserted { out.append(s) }
            }
        }
        return out
    }

    public static func fromFixtures(directory: URL) throws -> [GroundedStructure] {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: directory.path)) ?? []
        var out: [GroundedStructure] = []
        for name in names.sorted() where name.hasSuffix(".cif") {
            let url = directory.appendingPathComponent(name)
            guard let s = try? MMCIFReader().read(contentsOf: url) else { continue }
            let described = describe(s)
            // A structure with no chains cannot ground anything.
            if !described.chains.isEmpty { out.append(described) }
        }
        return out
    }
}

/// Generator ②. Picks a structure, then draws every identifier from it.
public struct GroundedGenerator {
    public let structures: [GroundedStructure]
    /// Seeded, so the corpus is reproducible. `SystemRandomNumberGenerator`
    /// made the SPLIT auditable while leaving the POOL that was split
    /// unauditable — two runs produced different pools, so the recorded
    /// leakage result belonged to a corpus that could not be rebuilt. For a
    /// project whose grammar freezes bindings to get byte-reproducible figures,
    /// an unreproducible training set is the wrong default.
    private var rng: SeededRNG

    public init(structures: [GroundedStructure],
                seed: UInt64 = 20_261_118) {
        self.structures = structures
        self.rng = SeededRNG(seed: seed)
    }

    /// Statement shapes that mention a structure AND one of its identifiers, so
    /// the pairing is what is being learned. A shape that mentions only a chain
    /// teaches nothing about which structure has that chain.
    public enum Shape: String, Sendable, CaseIterable {
        case loadThenChain, waterOfAccession, chainOfAccession
        case residueRange, residueNamed, ligandSticks
        case nearLigand, beyondLigand, waterNearLigand
        case chainInterface, measureLigandChain, alignChains
        // Added once 110 grounded structures were available. The first run
        // over them produced 137,898 of the 200,000 §4 asks for, and the
        // shortfall was NOT fixture count: 27× the structures had given only
        // 2.7× the pairs, so the pool was saturating on SHAPE diversity.
        // `waterOfAccession` has one target per structure however many
        // structures there are, while these shapes MULTIPLY — a range by a
        // style, a residue type by a chain, a chain by an accession — so each
        // scales with the fixture set instead of adding a flat count.
        case residueRangeStyled, residueRangeColoured, residueRangeOfAccession
        case residueNamedInChain, residueNamedStyled
        case hideChainOfAccession, chainWithinChain, measureResidues
    }

    /// `missBudget` is how many consecutive failed draws to tolerate before
    /// concluding the pool is dry.
    ///
    /// 20,000 is right for a real corpus, where a miss means two paraphrases
    /// collided and the next draw will probably succeed. It is badly wrong for
    /// a SMALL pool: 1CRN drains in under a second and then the loop spends
    /// 20,000 further draws — about 2.6 ms each — proving what it already
    /// knows. That was **52 seconds, the single slowest test in the suite and
    /// the critical path for `swift test`.**
    ///
    /// So it is a parameter with the production default unchanged. A test that
    /// asserts "generation terminates rather than hanging" proves that at any
    /// budget; the budget is not part of the claim.
    public mutating func generate(count: Int,
                                  missBudget: Int = 20_000) throws -> [Pair] {
        var out: [Pair] = []
        var seen = Set<String>()
        guard !structures.isEmpty else { return [] }

        // CONSECUTIVE misses, not total attempts. The first version used
        // `count * 50`, which for a large request meant tens of millions of
        // iterations before giving up — asking four single-chain fixtures for
        // 500,000 pairs hung the test suite rather than terminating. The pool
        // is what is exhausted, so the bound has to be absolute.
        // Round-robin over shapes with a per-shape cap, NOT uniform random
        // choice. Uniform choice let one shape swamp the corpus: 2RH1 has ~440
        // observed residues, so `residueRange` alone offers ~10^5 distinct
        // targets and took about nine tenths of a 400k run, while
        // `waterOfAccession` contributed three. A corpus that is mostly one
        // sentence shape trains mostly one sentence shape.
        // No shape may take more than a quarter of the corpus. A strict equal
        // share is NOT achievable and asking for one stalls: `waterOfAccession`
        // has exactly one target per structure with solvent, so three in all,
        // while `residueRange` offers ~10^5. The first attempt capped every
        // shape at count/12 and waited for all twelve to reach it, which the
        // small shapes never could — a 200k request returned 18k. A ceiling on
        // domination is the achievable version of the same intent.
        let shapes = Shape.allCases
        let cap = max(1, count / 4)
        var perShape: [Shape: Int] = [:]
        /// Shapes whose pool is spent, so they stop holding up the round robin.
        var exhausted = Set<Shape>()
        var dry: [Shape: Int] = [:]
        var cursor = 0
        var misses = 0
        while out.count < count {
            if misses > missBudget { break }
            if exhausted.count == shapes.count { break }

            let s = structures.randomElement(using: &rng)!
            let shape = shapes[cursor % shapes.count]
            cursor += 1
            if exhausted.contains(shape) { continue }
            if (perShape[shape] ?? 0) >= cap { misses += 1; continue }
            guard let target = try statement(shape, from: s) else {
                misses += 1
                // A shape this structure cannot satisfy is not exhausted — the
                // next structure may satisfy it.
                dry[shape, default: 0] += 1
                if dry[shape]! > 400 { exhausted.insert(shape) }
                continue
            }

            var inputs = Generator.paraphrases(of: target)
            if Double.random(in: 0..<1, using: &rng) < 0.2 { inputs.append(target) }
            var added = false
            for input in inputs {
                let key = "\(input)\u{1}\(target)"
                guard seen.insert(key).inserted else { continue }
                out.append(Pair(input: input, target: target,
                                templateID: "grounded.\(shape.rawValue)"))
                added = true
                perShape[shape, default: 0] += 1
                if out.count >= count { return out }
            }
            if added {
                misses = 0
                dry[shape] = 0
            } else {
                misses += 1
                // 400 consecutive fruitless draws from one shape means its pool
                // is spent; slot values are random, so anything left would have
                // come up by now.
                dry[shape, default: 0] += 1
                if dry[shape]! > 400 { exhausted.insert(shape) }
            }
        }
        return out
    }

    /// Distances, hoisted out of the switch. An inline array literal inside a
    /// large interpolation-heavy switch is enough to stall Swift's type
    /// checker — this file would not compile in seven minutes until the
    /// literals moved out here and the switch was split up.
    static let distances = ["3 Å", "3.5 Å", "4 Å", "4.5 Å", "5 Å", "6 Å", "8 Å"]

    private mutating func pickChain(_ s: GroundedStructure) -> String? {
        s.chains.randomElement(using: &rng)
    }
    private mutating func pickLigand(_ s: GroundedStructure) -> String? {
        s.ligands.randomElement(using: &rng)
    }
    private mutating func pickStyle() -> String {
        GrammarVocabulary.styles.randomElement(using: &rng) ?? "cartoon"
    }
    private mutating func pickHue() -> String {
        GrammarVocabulary.hues.randomElement(using: &rng) ?? "blue"
    }
    private mutating func pickDistance() -> String {
        Self.distances.randomElement(using: &rng) ?? "5 Å"
    }

    /// Builds one statement, or nil when this structure cannot supply it.
    ///
    /// Every identifier comes from `s`, and the result is validated before it
    /// is returned — the same refusal discipline as generator ①.
    mutating func statement(_ shape: Shape, from s: GroundedStructure)
        throws -> String? {
        guard let target = compose(shape, from: s) else { return nil }
        let canonical = try Canon.parse(target).render()
        guard canonical == target else {
            throw GeneratorError.invalidTarget(
                template: "grounded." + shape.rawValue, target: target,
                reason: "not canonical — parses as \"" + canonical + "\"")
        }
        return target
    }

    /// Split from `statement` and written with explicit concatenation rather
    /// than interpolation, for the compile-time reason above.
    private mutating func compose(_ shape: Shape,
                                  from s: GroundedStructure) -> String? {
        switch shape {
        case .loadThenChain:
            guard let c = pickChain(s) else { return nil }
            return "show chain " + c + " of " + s.accession + " as " + pickStyle()
        case .waterOfAccession:
            // **THE NOTE THIS COMMENT CARRIED IS NO LONGER TRUE, 2026-12-18.**
            // It read: "`show CAU of 2rh1 as sticks` does NOT parse, and that
            // is correct: the `of <structure>` scope attaches to a noun
            // phrase, never to a bare literal ligand code". Marc's ruling
            // `scope: literal-filters` gives a literal its filters, so the
            // bare code takes the scope too and `ObjectPhrase.literal`
            // carries a filter list. The shape here is unchanged — a noun
            // phrase was always the specified form — but a comment that
            // states a limit the grammar no longer has would send the next
            // reader to work around something that works.
            //
            // The ARTICLE is what changed for this line: `the water` is the
            // canonical spelling as of the same day, and a grounded target
            // that is not canonical is a bad label. The generator refused
            // the whole corpus until it was, which is the guard working.
            guard s.hasWater else { return nil }
            return "show the water of " + s.accession + " as spheres"
        case .chainOfAccession:
            guard let c = pickChain(s) else { return nil }
            return "colour chain " + c + " of " + s.accession + " in " + pickHue()
        case .residueRange:
            guard let c = pickChain(s), let r = s.range(in: c, using: &rng)
            else { return nil }
            return "select residues from " + String(r.lo) + " to " + String(r.hi)
                 + " in chain " + c
        case .residueNamed:
            guard let t = s.residueTypes.randomElement(using: &rng) else { return nil }
            return "select residues named " + t

        // The multiplying shapes. Every identifier is still drawn from the
        // structure, which is task 3.3's actual acceptance criterion: "all
        // chain/residue/ligand identifiers real".
        case .residueRangeStyled:
            guard let c = pickChain(s), let r = s.range(in: c, using: &rng)
            else { return nil }
            return "show residues from " + String(r.lo) + " to " + String(r.hi)
                 + " in chain " + c + " as " + pickStyle()
        case .residueRangeColoured:
            guard let c = pickChain(s), let r = s.range(in: c, using: &rng)
            else { return nil }
            return "colour residues from " + String(r.lo) + " to " + String(r.hi)
                 + " in chain " + c + " in " + pickHue()
        case .residueRangeOfAccession:
            guard let c = pickChain(s), let r = s.range(in: c, using: &rng)
            else { return nil }
            return "colour residues from " + String(r.lo) + " to " + String(r.hi)
                 + " in chain " + c + " of " + s.accession + " in " + pickHue()
        case .residueNamedInChain:
            guard let c = pickChain(s),
                  let t = s.residueTypes.randomElement(using: &rng)
            else { return nil }
            return "select residues named " + t + " in chain " + c
        case .residueNamedStyled:
            guard let c = pickChain(s),
                  let t = s.residueTypes.randomElement(using: &rng)
            else { return nil }
            return "show residues named " + t + " in chain " + c
                 + " as " + pickStyle()
        case .hideChainOfAccession:
            guard let c = pickChain(s) else { return nil }
            return "hide chain " + c + " of " + s.accession
        case .chainWithinChain:
            // Needs two DISTINCT chains, so a monomer yields nothing — which
            // is why the fixture set deliberately includes multimers.
            guard s.chains.count >= 2,
                  let a = pickChain(s), let b = pickChain(s), a != b,
                  let d = Self.distances.randomElement(using: &rng)
            else { return nil }
            return "select chain " + a + " within " + d + " of chain " + b
        case .measureResidues:
            guard let c = pickChain(s), let r = s.range(in: c, using: &rng)
            else { return nil }
            return "measure the distance between residue " + String(r.lo)
                 + " in chain " + c + " and residue " + String(r.hi)
                 + " in chain " + c
        case .ligandSticks:
            guard let l = pickLigand(s) else { return nil }
            return "show " + l + " as sticks with " + pickHue() + " carbons"
        case .nearLigand:
            guard let l = pickLigand(s) else { return nil }
            return "select residues within " + pickDistance() + " of " + l
        case .beyondLigand:
            guard let l = pickLigand(s), s.hasWater else { return nil }
            // `the water` since 2026-12-18 (Marc, `article: articled`): a
            // grounded label is a TARGET and must be what the canonicaliser
            // writes, or the corpus teaches a form GAWP rewrites.
            return "hide the water more than " + pickDistance() + " from " + l
        case .waterNearLigand:
            guard let l = pickLigand(s), s.hasWater else { return nil }
            return "show the water within " + pickDistance() + " of " + l
                 + " as spheres"
        case .chainInterface:
            guard s.chains.count >= 2 else { return nil }
            let cs = s.chains.shuffled(using: &rng)
            return "select residues of chain " + cs[0] + " touching chain " + cs[1]
        case .measureLigandChain:
            guard let l = pickLigand(s), let c = pickChain(s) else { return nil }
            return "measure hydrogen bonds between " + l + " and chain " + c
        case .alignChains:
            guard s.chains.count >= 2 else { return nil }
            let cs = s.chains.shuffled(using: &rng)
            return "measure contacts between chain " + cs[0]
                 + " and chain " + cs[1]
        }
    }
}
