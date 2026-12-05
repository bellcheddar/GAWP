import Foundation

/// **WHAT GETS A COLOUR, AND WHAT GETS A MARKER.**
///
/// Marc, 2026-12-05, recorded as `what-gets-a-colour = regions-only`:
/// *"A run of three or more consecutive residues is a motif and gets a
/// colour in the figure and a legend row. Scattered sites — ATP contacts,
/// metal ligands, the catalytic triad — get a marker on those residues and
/// a chip, so they are findable without pretending to be a segment."*
///
/// KLIFS and GPCRdb both answer in segments, so until now every assignment
/// that reached `Structure.motifs` was a run of the chain and colouring it
/// as one said something true. The generic residue sources do not: measured
/// 2026-12-05 against InterPro's `?residues`, EGFR P00533 returns five CDD
/// sites of which exactly **one** is contiguous —
///
///     activation loop (A-loop)   854-879          26 consecutive
///     ATP binding site           718,719,726,…    13 separated
///     active site                718,719,722,…    18 separated
///     polypeptide substrate      876,877,878,…     7 separated
///     dimer interface            715,716,717,…    13 separated
///
/// — and colouring thirteen separated ATP contacts as though they were a
/// segment of the chain is not a cosmetic mistake. It draws a stripe where
/// the fold has none, and the reader has no way to tell it from the A-loop,
/// which is a real one.
///
/// So the split happens ONCE, here, before anything is coloured, and both
/// halves keep the name the database gave them.
public enum MotifRegions {

    /// **THREE.** Two consecutive residues are a pair of contacts as often
    /// as they are a motif, and a two-residue stripe is not readable as a
    /// segment at any zoom the figure uses. Three is the shortest run that
    /// draws as a piece of chain rather than as a dot.
    ///
    /// Written down here rather than inline at the one call site, because a
    /// threshold that lives in an `if` is a threshold no test can name.
    public static let shortestRun = 3

    /// One contiguous stretch of chain carrying one name.
    public struct Run: Sendable, Equatable {
        /// The motif name, as the database gave it.
        public let name: String
        /// Residue INDICES, not author numbers: the frame
        /// `Structure.motifs` is keyed in.
        public let residues: ClosedRange<Int>
        /// The chain it lies in. A run never spans two.
        public let chainIndex: Int

        public init(name: String, residues: ClosedRange<Int>, chainIndex: Int) {
            self.name = name
            self.residues = residues
            self.chainIndex = chainIndex
        }

        public var length: Int { residues.count }
    }

    /// The two halves of one assignment.
    public struct Split: Sendable, Equatable {
        /// Residues in a run of `shortestRun` or more. These colour the
        /// figure and earn a legend row.
        public var regions: [Int: String]
        /// Residues the same source named that are NOT in such a run.
        /// These get a marker and a chip and never a stripe.
        public var sites: [Int: String]
        /// The runs themselves, longest first then by position, so a
        /// legend can say `activation loop (A-loop) · 26 residues`.
        public var runs: [Run]

        public var isEmpty: Bool { regions.isEmpty && sites.isEmpty }
    }

    /// **SPLIT AN ASSIGNMENT INTO RUNS AND SCATTER.**
    ///
    /// Contiguity is judged in the chain, not in the index space alone: two
    /// residues with adjacent indices can be the last residue of one chain
    /// and the first of the next, and a run across that boundary would
    /// draw a stripe through a gap of forty ångströms. `chainIndex` is
    /// compared for every step for that reason.
    ///
    /// An index outside the structure is dropped rather than trusted. The
    /// callers map author numbers and UniProt positions into this frame,
    /// and a mapping that silently fails is the defect this project has
    /// made twice; a residue index of 20000 arriving here means the mapping
    /// is wrong, and carrying it would hide that.
    public static func split(_ assignment: [Int: String],
                             in s: Structure) -> Split {
        guard !assignment.isEmpty else {
            return Split(regions: [:], sites: [:], runs: [])
        }
        // Group by name, then walk each name's residues in order. Sorted
        // so the answer does not depend on dictionary order: a figure that
        // differs between two runs of the same load is not reproducible,
        // and §1 makes the script the state.
        var byName: [String: [Int]] = [:]
        for (index, name) in assignment {
            guard index >= 0, index < s.residues.count else { continue }
            byName[name, default: []].append(index)
        }

        var regions: [Int: String] = [:]
        var sites: [Int: String] = [:]
        var runs: [Run] = []

        for name in byName.keys.sorted() {
            let indices = byName[name]!.sorted()
            var start = 0
            while start < indices.count {
                var end = start
                while end + 1 < indices.count,
                      indices[end + 1] == indices[end] + 1,
                      s.residues[indices[end + 1]].chainIndex
                        == s.residues[indices[end]].chainIndex {
                    end += 1
                }
                let length = end - start + 1
                if length >= shortestRun {
                    for i in start...end { regions[indices[i]] = name }
                    runs.append(Run(name: name,
                                    residues: indices[start]...indices[end],
                                    chainIndex: s.residues[indices[start]]
                                        .chainIndex))
                } else {
                    for i in start...end { sites[indices[i]] = name }
                }
                start = end + 1
            }
        }

        // Longest first: the legend reads top-down from the motif that
        // covers most of the chain, which is the one a reader looking at
        // the figure is most likely asking about.
        runs.sort {
            if $0.length != $1.length { return $0.length > $1.length }
            if $0.residues.lowerBound != $1.residues.lowerBound {
                return $0.residues.lowerBound < $1.residues.lowerBound
            }
            return $0.name < $1.name
        }
        return Split(regions: regions, sites: sites, runs: runs)
    }
}

/// **WHICH SOURCE OWNS THE FIGURE'S COLOURING.**
///
/// Marc, 2026-12-05, recorded as `who-wins = specialist-wins`:
/// *"Where KLIFS or GPCRdb answered, the figure is theirs… CDD and PIRSR
/// sites still arrive in the annotations panel for those entries."*
///
/// **THE RULE EXISTS BECAUSE IT WAS NOT WRITTEN DOWN.** `fetchUniProtAnnotations`
/// calls `klifsChips` and then `gpcrdbChips`, and each ends with
///
///     if !grouped.isEmpty { motifMap = grouped; motifSource = "KLIFS" }
///
/// so the winner today is whichever function was called last and happened
/// to answer. That is harmless while nothing is both a kinase and a GPCR.
/// With a generic source that answers for almost everything — measured
/// 2026-12-05: 30 of 32 accessions across ten families — the last writer
/// would win every time, and EGFR would be coloured `activation loop`
/// while KLIFS's `DFG motif` was fetched, parsed and thrown away. A reader
/// would be told something true and less useful, with nothing on screen to
/// say a better answer had been discarded. That is R2's plausible wrong
/// answer wearing a different hat.
public enum MotifPrecedence {

    /// One source's answer.
    public struct Answer: Sendable, Equatable {
        /// The database's own name, as it appears in the legend title.
        public let source: String
        /// Residue index → motif name.
        public let assignment: [Int: String]

        public init(source: String, assignment: [Int: String]) {
            self.source = source
            self.assignment = assignment
        }
    }

    /// **SPECIALIST FIRST, GENERIC LAST.**
    ///
    /// The order is by how specifically the source was built for the family
    /// in front of it: KLIFS knows an 85-position kinase pocket and GPCRdb
    /// knows Ballesteros–Weinstein, neither of which can be derived from a
    /// general site annotation. `InterPro` is last because it answers for
    /// nearly everything, which is exactly why it must not outrank a source
    /// that answers only when it is sure.
    ///
    /// A source not named here ranks after every source that is, and ahead
    /// of nothing at all — a new connector contributes rather than being
    /// silently ignored, and the gap shows up as a legend title rather than
    /// as a missing figure.
    public static let order: [String] = [
        "KLIFS", "GPCRdb", "MEROPS", "SAbDab", "NucleaRDB", "InterPro",
    ]

    /// Where a source sits. Lower wins.
    public static func rank(_ source: String) -> Int {
        order.firstIndex(of: source) ?? order.count
    }

    /// The answer that colours the figure, or nil when nobody answered.
    ///
    /// Empty assignments are not answers: KLIFS returns an empty list for
    /// everything that is not a kinase, and treating that as a win would
    /// give the figure a legend with no rows.
    public static func best(_ answers: [Answer]) -> Answer? {
        answers
            .filter { !$0.assignment.isEmpty }
            // Deterministic all the way down: rank, then the number of
            // residues covered, then the name. Two sources at the same
            // rank must not swap between loads.
            .min {
                let (a, b) = (rank($0.source), rank($1.source))
                if a != b { return a < b }
                if $0.assignment.count != $1.assignment.count {
                    return $0.assignment.count > $1.assignment.count
                }
                return $0.source < $1.source
            }
    }
}
