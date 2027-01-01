// Non-destructive alignment (task 1.11, `GRAMMAR.md` §9).
//
// PyMOL's `align` moves coordinates and gives you no way to tell afterwards
// whether what you are looking at is original. That is a silent reproducibility
// hole: a figure made from an aligned session cannot be audited.
//
// GAWP records a transform and never touches a coordinate. The correspondence
// is frozen alongside it, because `GRAMMAR.md` §9.1 makes every cross-structure
// claim — "the equivalent residue of wild type" — go through a named alignment
// rather than through numbering luck. Two constructs at different offsets are
// the normal case in a real programme, and that one rule kills a whole class of
// silent figure errors.

import Foundation

public enum AlignError: Error, CustomStringConvertible, Equatable {
    case noPolymerChains(structure: String)
    case noCorrespondence(mobile: String, reference: String)
    case tooFewPairs(found: Int)

    public var description: String {
        switch self {
        case .noPolymerChains(let s): "\(s) has no polymer chain to align"
        case .noCorrespondence(let m, let r):
            "no chain of \(m) corresponds to a chain of \(r): nothing to superpose"
        case .tooFewPairs(let n):
            "only \(n) atom pair(s) in correspondence; three are needed to define a rotation"
        }
    }
}

/// Which atoms carry the superposition.
public enum AtomSelector: String, Sendable, Equatable {
    case caAtoms = "CA atoms"
    case backboneAtoms = "backbone atoms"
    case allAtoms = "all atoms"

    func names(for compID: String) -> Set<String>? {
        switch self {
        case .caAtoms: ["CA"]
        case .backboneAtoms: ResidueChemistry.backboneAtoms
        case .allAtoms: nil          // nil means "every name present in both"
        }
    }
}

/// One frozen chain correspondence.
public struct ChainPair: Sendable, Equatable {
    public let mobile: String        // author asym id
    public let reference: String
    public let identity: Float       // fraction of aligned columns that match
    public let alignedResidues: Int
}

/// A frozen residue correspondence, in residue indices into each structure.
public struct ResiduePair: Sendable, Equatable {
    public let mobile: Int32
    public let reference: Int32
}

/// **An unambiguous spelling for callers that import SwiftUI.**
///
/// SwiftUI declares its own `Alignment`, and the module cannot be used to
/// disambiguate because `GAWPData` is also the name of an enum inside it —
/// `GAWPData.Alignment` resolves to a member of that enum. The app therefore
/// has no way to name this type at all without an alias, which is the same
/// collision `GAWPStyle.Material` already carries.
public typealias StructureAlignment = Alignment

public struct Alignment: Sendable, Equatable {
    public let mobileID: String
    public let referenceID: String
    public let transform: Transform
    public let chainPairs: [ChainPair]
    /// The full residue correspondence. Kept, not recomputed on demand, because
    /// `GRAMMAR.md` §9.1's "equivalent residue" must give the same answer in ten
    /// years as it does today, and a recomputed alignment can drift when the
    /// scoring changes.
    public let residuePairs: [ResiduePair]
    public let atomPairCount: Int
    public let rmsd: Float
    /// **THE SAME PAIRS, WHERE THE TWO FILES HAVE THEM**, 2027-01-01: the
    /// RMSD with no superposition at all. `rmsd` above is after the best
    /// fit, and “measure the RMSD without fitting” was answered with it —
    /// 0.09 Å for two structures that might be 40 Å apart as loaded. A
    /// comparison reports both, and each says which it is.
    public let rmsdAsLoaded: Float
    public let selector: AtomSelector
    public let frozen: String

    /// **HOW MANY ATOMS, AND WHICH — one phrase, read by all three echoes.**
    ///
    /// §9's echo is where a figure's caption gets its RMSD, so it has to
    /// carry the basis of the number as well as the number. Two faults were
    /// hiding in the three copies of this line until 2026-12-22:
    ///
    /// 1. None named the subset, so CA, backbone and all-atom superpositions
    ///    printed the same sentence. `by their ATOMS` was unread anyway, so
    ///    they also printed the same NUMBER — fixing one without the other
    ///    would have left the caption still unable to say what it measured.
    /// 2. `ExecuteScript` counted `residuePairs.count` and called them
    ///    atoms. For the CA default those are equal — one CA per residue —
    ///    which is why a residue count labelled "atoms" read correctly for
    ///    as long as the selector was never honoured, and would have started
    ///    lying the moment it was.
    ///
    /// `all atoms` prints as plain "atoms": "over 327 all atoms" is not
    /// English, and with no qualifier the count already means every atom in
    /// correspondence, which is what the spec's own `over 243 atoms` says.
    /// The clause a comparison adds to its report, one wording for both
    /// binaries.
    public var asLoadedClause: String {
        String(format: "as loaded, without fitting: %.2f Å", rmsdAsLoaded)
    }

    public var countedAtoms: String {
        let basis = selector == .allAtoms ? "atoms" : selector.rawValue
        return "\(atomPairCount) \(basis)"
    }

    /// The echo `GRAMMAR.md` §9 specifies, verbatim in shape.
    ///
    /// **THIS ONE DOES NOT NAME THE SUBSET, AND THAT IS DELIBERATE.** §9's
    /// example is `RMSD 1.24 Å over 243 atoms` under a sentence that says
    /// `by their CA atoms`, so the spec's own echo leaves the basis to the
    /// statement printed beside it — and `gawp-cli align` prints `align X to
    /// Y by their <selector>` on the line above this one. Where the number
    /// travels ALONE it carries `countedAtoms` instead: the frozen binding,
    /// which is what a caption reads, and the app's note. Changing the shape
    /// here would amend a documented canonical form to say what its
    /// neighbour already says, and `AlignmentTests` pins it to the spec.
    public var report: String {
        var lines = [String]()
        lines.append(String(format: "   -> RMSD %.2f Å over %d atoms", rmsd, atomPairCount))
        let chains = chainPairs.map { "\($0.mobile)→\($0.reference)" }.joined(separator: ", ")
        if !chains.isEmpty { lines.append("   -> chains \(chains)") }
        lines.append("   -> transform recorded                      [frozen \(frozen)]")
        return lines.joined(separator: "\n")
    }

    /// The reference-structure residue equivalent to a mobile residue, or nil
    /// when the alignment put it in a gap. nil is the honest answer: an
    /// unaligned residue has no equivalent, and inventing the nearest one is
    /// how cross-construct figures go quietly wrong.
    public func equivalent(ofMobileResidue i: Int) -> Int? {
        residuePairs.first { Int($0.mobile) == i }.map { Int($0.reference) }
    }
    public func equivalent(ofReferenceResidue i: Int) -> Int? {
        residuePairs.first { Int($0.reference) == i }.map { Int($0.mobile) }
    }
}

public enum Aligner {

    /// Superposes `mobile` onto `reference` without touching either.
    public static func align(mobile: Structure, named mobileName: String? = nil,
                             to reference: Structure, named referenceName: String? = nil,
                             by selector: AtomSelector = .caAtoms,
                             mobileResidues: Set<Int>? = nil,
                             referenceResidues: Set<Int>? = nil,
                             frozen: String = Aligner.today()) throws -> Alignment {
        let mName = mobileName ?? mobile.id
        let rName = referenceName ?? reference.id

        // **A PART OF A STRUCTURE, 2026-12-31.** `align chain I to chain E`
        // is one structure on both sides. The residue sets say which part
        // of each side takes part: a chain with no residue in its set is
        // not a candidate, and a residue outside it is not in the sequence.
        func has(_ s: Structure, _ chain: Int, _ only: Set<Int>?) -> Bool {
            guard let only else { return true }
            return s.chains[chain].residues.contains { only.contains($0) }
        }
        let mChains = polymerChains(mobile).filter { has(mobile, $0, mobileResidues) }
        let rChains = polymerChains(reference).filter { has(reference, $0, referenceResidues) }
        guard !mChains.isEmpty else { throw AlignError.noPolymerChains(structure: mName) }
        guard !rChains.isEmpty else { throw AlignError.noPolymerChains(structure: rName) }

        // Pair chains by sequence identity, best first. A Hungarian assignment
        // would be optimal; greedy is deterministic, and for the case this is
        // for — the same protein in two crystals — they agree.
        struct Candidate { let m: Int; let r: Int; let score: Float; let pairs: [ResiduePair] }
        var candidates: [Candidate] = []
        for mi in mChains {
            for ri in rChains {
                let (pairs, identity) = correspondence(
                    mobile: mobile, mobileChain: mi,
                    reference: reference, referenceChain: ri,
                    mobileOnly: mobileResidues,
                    referenceOnly: referenceResidues)
                guard !pairs.isEmpty else { continue }
                candidates.append(Candidate(m: mi, r: ri, score: identity, pairs: pairs))
            }
        }
        // Deterministic ordering: score, then chain ids, so the frozen record is
        // reproducible rather than dependent on dictionary order.
        candidates.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            if mobile.chains[$0.m].authAsymID != mobile.chains[$1.m].authAsymID {
                return mobile.chains[$0.m].authAsymID < mobile.chains[$1.m].authAsymID
            }
            return reference.chains[$0.r].authAsymID < reference.chains[$1.r].authAsymID
        }

        var usedM = Set<Int>(), usedR = Set<Int>()
        var chainPairs: [ChainPair] = []
        var residuePairs: [ResiduePair] = []
        for c in candidates {
            guard !usedM.contains(c.m), !usedR.contains(c.r) else { continue }
            usedM.insert(c.m); usedR.insert(c.r)
            chainPairs.append(ChainPair(
                mobile: mobile.chains[c.m].authAsymID,
                reference: reference.chains[c.r].authAsymID,
                identity: c.score, alignedResidues: c.pairs.count))
            residuePairs.append(contentsOf: c.pairs)
        }
        guard !chainPairs.isEmpty else {
            throw AlignError.noCorrespondence(mobile: mName, reference: rName)
        }

        // Atom pairs from the residue correspondence.
        var mPts: [(x: Float, y: Float, z: Float)] = []
        var rPts: [(x: Float, y: Float, z: Float)] = []
        for p in residuePairs {
            let mr = mobile.residues[Int(p.mobile)]
            let rr = reference.residues[Int(p.reference)]
            let wanted = selector.names(for: mr.compID)
            // Index the reference residue's atoms by name once.
            var rByName: [String: Int] = [:]
            for a in rr.atoms { rByName[reference.atomName(a)] = a }
            for a in mr.atoms {
                let name = mobile.atomName(a)
                if let wanted, !wanted.contains(name) { continue }
                guard let b = rByName[name] else { continue }
                // Altlocs would double-count; take only the primary conformer.
                guard mobile.atoms.altLoc[a] == 0 || mobile.atoms.altLoc[a] == UInt8(ascii: "A"),
                      reference.atoms.altLoc[b] == 0 || reference.atoms.altLoc[b] == UInt8(ascii: "A")
                else { continue }
                mPts.append((mobile.atoms.x[a], mobile.atoms.y[a], mobile.atoms.z[a]))
                rPts.append((reference.atoms.x[b], reference.atoms.y[b], reference.atoms.z[b]))
            }
        }
        guard mPts.count >= 3, let sup = Superpose.horn(mobile: mPts, reference: rPts) else {
            throw AlignError.tooFewPairs(found: mPts.count)
        }

        var squared = 0.0
        for (m, r) in zip(mPts, rPts) {
            let dx = Double(m.x - r.x), dy = Double(m.y - r.y)
            let dz = Double(m.z - r.z)
            squared += dx * dx + dy * dy + dz * dz
        }
        let asLoaded = Float((squared / Double(mPts.count)).squareRoot())

        return Alignment(
            mobileID: mName, referenceID: rName, transform: sup.transform,
            chainPairs: chainPairs, residuePairs: residuePairs,
            atomPairCount: sup.pairCount, rmsd: sup.rmsd,
            rmsdAsLoaded: asLoaded,
            selector: selector, frozen: frozen)
    }

    public static func today() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date())
    }

    // MARK: - chains and sequences

    static func polymerChains(_ s: Structure) -> [Int] {
        (0..<s.chains.count).filter { i in
            if let e = s.entities[s.chains[i].entityID] { return e.type == .polymer }
            // No entity record: fall back to whether it looks like a polymer.
            return s.residues[s.chains[i].residues]
                .contains { ComponentRef.standard.contains($0.compID) }
        }
    }

    /// Residue correspondence for one chain pair, by global sequence alignment.
    ///
    /// Scoring is identity-based (match/mismatch/gap), not BLOSUM. The case this
    /// serves is the same protein in two forms — mutant against wild type, apo
    /// against holo — where identity scoring is exact and a substitution matrix
    /// buys nothing. Distant homologues need a structural aligner, which is a
    /// different tool and a later task.
    static func correspondence(mobile: Structure, mobileChain: Int,
                               reference: Structure, referenceChain: Int,
                               mobileOnly: Set<Int>? = nil,
                               referenceOnly: Set<Int>? = nil)
        -> ([ResiduePair], Float) {
        // Only observed residues can be superposed; an unobserved one has no
        // coordinates, so it is excluded from the sequence here rather than
        // silently contributing a zero.
        let mIdx = mobile.residues[mobile.chains[mobileChain].residues].indices.filter {
            mobile.residues[$0].isObserved && oneLetter(mobile.residues[$0].compID) != nil
                && (mobileOnly?.contains($0) ?? true)
        }
        let rIdx = reference.residues[reference.chains[referenceChain].residues].indices.filter {
            reference.residues[$0].isObserved && oneLetter(reference.residues[$0].compID) != nil
                && (referenceOnly?.contains($0) ?? true)
        }
        guard !mIdx.isEmpty, !rIdx.isEmpty else { return ([], 0) }

        let a = mIdx.map { oneLetter(mobile.residues[$0].compID)! }
        let b = rIdx.map { oneLetter(reference.residues[$0].compID)! }
        let columns = needlemanWunsch(a, b)

        var pairs: [ResiduePair] = []
        var matches = 0
        for (i, j) in columns {
            pairs.append(ResiduePair(mobile: Int32(mIdx[i]), reference: Int32(rIdx[j])))
            if a[i] == b[j] { matches += 1 }
        }
        let identity = pairs.isEmpty ? 0 : Float(matches) / Float(pairs.count)
        return (pairs, identity)
    }

    /// Global alignment, returning the aligned (i, j) column pairs only.
    /// Linear gap penalty: the sequences here are the same protein, so gaps are
    /// short termini and loops rather than long indels, and affine gaps would
    /// add a parameter without changing the answer.
    static func needlemanWunsch(_ a: [Character], _ b: [Character]) -> [(Int, Int)] {
        // **THE SHORTER SEQUENCE IS PLACED INSIDE THE LONGER, 2026-12-31.**
        //
        // This was global at both ends: every residue of the longer one
        // that the shorter does not reach was a gap, and each gap cost the
        // same wherever it fell. So half a chain against the whole of an
        // identical chain scored the same laid end to end as scattered
        // along it, the traceback took the scattered one, and `align
        // residues 1 to 50 of chain B to chain A` in the HIV protease
        // dimer — a fit of a protein onto itself — reported 5.12 Å. It is
        // 0.3 Å.
        //
        // The residues of the longer sequence before the shorter begins
        // and after it ends are free. Gaps inside are charged as before,
        // and the shorter is still aligned whole, so two sequences of one
        // length align exactly as they did.
        if a.count > b.count {
            return needlemanWunsch(b, a).map { ($0.1, $0.0) }
        }
        let n = a.count, m = b.count
        let match: Int32 = 2, mismatch: Int32 = -1, gap: Int32 = -2
        var score = [Int32](repeating: 0, count: (n + 1) * (m + 1))
        // 0 = diagonal, 1 = up (gap in b), 2 = left (gap in a)
        var trace = [UInt8](repeating: 0, count: (n + 1) * (m + 1))

        for i in 1...max(n, 1) where n > 0 {
            score[i * (m + 1)] = Int32(i) * gap
            trace[i * (m + 1)] = 1
        }
        // The first row stays at zero: the longer sequence's leading
        // residues cost nothing.
        for j in 1...max(m, 1) where m > 0 { trace[j] = 2 }
        guard n > 0, m > 0 else { return [] }

        for i in 1...n {
            for j in 1...m {
                let diag = score[(i - 1) * (m + 1) + (j - 1)]
                    + (a[i - 1] == b[j - 1] ? match : mismatch)
                let up = score[(i - 1) * (m + 1) + j] + gap
                let left = score[i * (m + 1) + (j - 1)] + gap
                var best = diag, dir: UInt8 = 0
                if up > best { best = up; dir = 1 }
                if left > best { best = left; dir = 2 }
                score[i * (m + 1) + j] = best
                trace[i * (m + 1) + j] = dir
            }
        }

        // And its trailing ones: the alignment ends wherever on the last
        // row it scores best. Searched from the corner, taking only a
        // strictly better cell, so equal lengths end at the corner and the
        // answer does not depend on anything but the two sequences.
        var end = m
        for j in stride(from: m - 1, through: 1, by: -1)
        where score[n * (m + 1) + j] > score[n * (m + 1) + end] { end = j }

        var out: [(Int, Int)] = []
        var i = n, j = end
        while i > 0 && j > 0 {
            switch trace[i * (m + 1) + j] {
            case 0: out.append((i - 1, j - 1)); i -= 1; j -= 1
            case 1: i -= 1
            default: j -= 1
            }
        }
        return out.reversed()
    }

    /// Three-letter to one-letter. Returns nil for anything that is not a
    /// standard polymer residue, which is how ligands and waters are kept out
    /// of a sequence alignment.
    public static func oneLetter(_ comp: String) -> Character? { oneLetterTable[comp] }

    static let oneLetterTable: [String: Character] = [
        "ALA":"A","ARG":"R","ASN":"N","ASP":"D","CYS":"C","GLN":"Q","GLU":"E",
        "GLY":"G","HIS":"H","ILE":"I","LEU":"L","LYS":"K","MET":"M","PHE":"F",
        "PRO":"P","SER":"S","THR":"T","TRP":"W","TYR":"Y","VAL":"V",
        // Common modified residues, mapped to their parent so a selenomethionine
        // structure still aligns against its native counterpart.
        "MSE":"M","SEC":"U","PYL":"O","HYP":"P","CSO":"C","CME":"C","PTR":"Y",
        "SEP":"S","TPO":"T","KCX":"K","MLY":"K","M3L":"K","ALY":"K",
        // Nucleotides.
        "A":"A","C":"C","G":"G","U":"U","DA":"A","DC":"C","DG":"G","DT":"T","DU":"U",
    ]
}

// MARK: - applying a transform without mutating anything

/// A structure plus the transforms currently applied to it.
///
/// The structure is a value and is never written to. `unalign` drops a
/// transform rather than inverting coordinates, so the coordinates that come
/// back are the ones that were read from the file — bit for bit, not to within
/// rounding.
public struct PlacedStructure: Sendable {
    /// **VAR SINCE 2026-12-18, so an alignment can write per-residue RMSD
    /// back onto the member it belongs to.** It was `let`, which was right
    /// while a structure was only ever read — and `colour the mutant by
    /// RMSD` needs the deviation to travel with the structure, because
    /// `ColourScheme.indices` is handed a `Structure` and nothing else.
    public var structure: Structure
    public private(set) var alignment: Alignment?

    public init(_ structure: Structure, alignment: Alignment? = nil) {
        self.structure = structure
        self.alignment = alignment
    }

    public var transform: Transform { alignment?.transform ?? .identity }
    public var isAligned: Bool { alignment != nil }

    public mutating func align(to alignment: Alignment) { self.alignment = alignment }
    /// **UNALIGNING DROPS THE DEVIATION TOO.** It was measured against a
    /// superposition that no longer exists, and a figure coloured by RMSD
    /// after `unalign` would be showing distances to a structure it is no
    /// longer superposed on — a stale number that still looks like a
    /// measurement. The same reasoning as `re-resolve`'s.
    public mutating func unalign() {
        alignment = nil
        structure.rmsdByResidue = nil
        structure.rmsdSource = nil
    }

    /// Coordinates as the renderer should draw them. With no alignment this
    /// returns the file's own values untouched.
    public func position(ofAtom i: Int) -> SIMD3<Float> {
        let a = structure.atoms
        guard let t = alignment?.transform else {
            return SIMD3(a.x[i], a.y[i], a.z[i])
        }
        return t.apply(x: a.x[i], y: a.y[i], z: a.z[i])
    }

    /// Attribute arrays with the transform baked in, for upload. The source
    /// structure is still unmodified; this is a derived buffer.
    public func renderAttributes(visible: Selection? = nil,
                                 radiusScale: Float = 1.0) -> RenderAttributes {
        var attrs = structure.renderAttributes(visible: visible, radiusScale: radiusScale)
        guard let t = alignment?.transform, !t.isIdentity else { return attrs }
        var pr = attrs.positionRadius
        for i in 0..<pr.count {
            let p = t.apply(x: pr[i].x, y: pr[i].y, z: pr[i].z)
            pr[i] = PositionRadius(x: p.x, y: p.y, z: p.z, radius: pr[i].radius)
        }
        attrs = RenderAttributes(positionRadius: pr, colourIndex: attrs.colourIndex,
                                 visible: attrs.visible, ramp: attrs.ramp)
        return attrs
    }
}


// MARK: - one part of a structure onto another part of it

extension Structure {
    /// This structure with some of its atoms carried through a rigid
    /// transform, and everything else as it was.
    ///
    /// `PlacedStructure` moves a whole structure at draw time and leaves
    /// the coordinates alone, which is why `unalign` is exact. A part of a
    /// structure cannot be placed that way — there is one structure and
    /// one placement — so the atoms themselves move, and what restores
    /// them is replaying the script from the file without the statement
    /// (`MutationDispatch`), not an inverse applied to moved numbers.
    public func moving(_ which: Selection, by transform: Transform) -> Structure {
        var out = self
        for i in which.atomIndices {
            let p = transform.apply(x: atoms.x[i], y: atoms.y[i], z: atoms.z[i])
            out.atoms.x[i] = p.x
            out.atoms.y[i] = p.y
            out.atoms.z[i] = p.z
        }
        return out
    }
}
