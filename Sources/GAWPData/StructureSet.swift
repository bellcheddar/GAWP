// A session's structures, and the comparisons between them (`GRAMMAR.md` §9.2).
//
// `GRAMMAR.md` §9.1 is categorical: cross-structure equivalence only ever goes
// through a frozen alignment. So this type refuses to answer a comparison
// between two structures that have not been aligned, rather than falling back
// on matching residue numbers. Falling back is the tempting behaviour and it is
// precisely the bug — two constructs at different numbering offsets would
// compare residue 238 to residue 238 and produce a confident wrong answer.
//
// §9.2 also fixes the shape of the comparisons: no sticky "current comparison",
// every filter takes its complement explicitly. So nothing here is stateful
// beyond holding the structures and the alignments between them.

import Foundation
import GAWPGrammar

public struct StructureSet: Sendable {
    /// Keyed by lowercased name, since the grammar is case-insensitive on names
    /// but echoes what the user typed.
    private var members: [String: PlacedStructure] = [:]
    private var displayNames: [String: String] = [:]
    /// Keyed "mobile|reference".
    private var alignments: [String: Alignment] = [:]

    public init() {}

    public mutating func add(_ s: Structure, as name: String) {
        let k = name.lowercased()
        members[k] = PlacedStructure(s)
        displayNames[k] = name
    }

    public var names: [String] { displayNames.values.sorted() }

    /// **RSCC ONTO EVERY MEMBER, as one call on the collection.**
    ///
    /// The app sets `volumeMap` in three places — an opened file, a fetched
    /// map, a re-sharpened one — and loads structures in a fourth. Four
    /// sites each walking the members and each able to walk them slightly
    /// differently is this project's commonest defect written out in
    /// advance, so the walk lives with the collection and the sites call it.
    ///
    /// Idempotent: a member already scored against this map name is left
    /// alone, so calling it on every load costs nothing after the first.
    /// Returns the members it scored, for the caller's own report.
    @discardableResult
    public mutating func annotateRSCC(from map: VolumeMap,
                                      named mapName: String) -> [String] {
        let computed = rsccSnapshot(from: map, named: mapName)
        return applyRSCC(computed, named: mapName)
    }

    /// **THE EXPENSIVE HALF, WITH NOTHING MUTATED — so it can run off the
    /// main actor.**
    ///
    /// RSCC samples a 0.5 Å lattice over every residue's envelope, which is
    /// of the order of a million points for a few thousand atoms. The app
    /// loads a map on the main actor, and a correlation computed there is a
    /// frozen window for as long as it takes. `StructureSet` is `Sendable`
    /// and this method mutates nothing, so the work goes to a detached task
    /// and only the DICTIONARIES come back.
    ///
    /// Skips a member already scored against this map name, so calling it
    /// on every load costs nothing after the first.
    public func rsccSnapshot(from map: VolumeMap,
                             named mapName: String) -> [String: [Int: Float]] {
        var out: [String: [Int: Float]] = [:]
        for (k, m) in members where m.structure.rsccSource != mapName {
            let r = CalculatedDensity.rsccByResidue(structure: m.structure,
                                                    observed: map)
            if !r.isEmpty { out[k] = r }
        }
        return out
    }

    /// **AND THE CHEAP HALF, which is the only part that touches state.**
    ///
    /// A member whose residue count no longer matches the dictionary is
    /// SKIPPED: the structure under that name was replaced while the
    /// correlation was being computed, and applying residue indices from
    /// one structure to another would colour the wrong residues — a figure
    /// that is wrong and looks right, which is the whole class of defect R2
    /// is about.
    @discardableResult
    public mutating func applyRSCC(_ byMember: [String: [Int: Float]],
                                   named mapName: String) -> [String] {
        var scored: [String] = []
        for (k, r) in byMember {
            guard var m = members[k] else { continue }
            guard r.keys.allSatisfy({ $0 >= 0
                                      && $0 < m.structure.residues.count })
            else { continue }
            m.structure.rsccByResidue = r
            m.structure.rsccSource = mapName
            members[k] = m
            scored.append(displayNames[k] ?? k)
        }
        return scored
    }

    /// **AND DROPS IT WHEN THE MAP GOES.** A figure coloured by RSCC after
    /// the map was closed would be showing a correlation against something
    /// no longer loaded — a stale measurement that still looks like one,
    /// which is what `re-resolve` exists to prevent for frozen terms.
    public mutating func clearRSCC() {
        for k in members.keys {
            members[k]?.structure.rsccByResidue = nil
            members[k]?.structure.rsccSource = nil
        }
    }

    /// Looks a member up by the name a script used for it.
    ///
    /// **TOLERANT OF THE ARTICLE AND OF CASE**, because `wild type`, `the
    /// mutant` and `1UBQ` are all how one script refers to its structures,
    /// and A NAME THAT WORKS IN `load … as X` MUST WORK IN `align … to X`.
    ///
    /// That sentence was already written, in `gawp-cli/ExecuteScript.swift`,
    /// above a private `member(_:in:)` doing exactly this — in a file no
    /// other target can import. So the CLI resolved `the mutant` to the
    /// member named `mutant` and the app did not, and this script
    ///
    ///     load 1ubq
    ///     call that wild type
    ///     load 1ubq as mutant
    ///     align the mutant to wild type by their CA atoms
    ///     compare the mutant to wild type by RMSD
    ///
    /// answered, in the app only, "both must be loaded first" — about two
    /// structures it had just finished loading, and said so, two lines
    /// earlier, in its own report.
    ///
    /// The rule lives here now, with the collection it is a rule about, so
    /// both binaries get it from one place.
    public func structure(_ name: String) -> PlacedStructure? {
        let n = name.lowercased()
        if let m = members[n] { return m }
        if n.hasPrefix("the "), let m = members[String(n.dropFirst(4))] {
            return m
        }
        return members["the " + n]
    }

    /// The key `structure(_:)` matched, for callers that must then address
    /// the member by name — `align`, `record` and `unalign` all key on it,
    /// and would otherwise re-derive the rule and get it subtly different.
    public func canonicalName(_ name: String) -> String? {
        let n = name.lowercased()
        if members[n] != nil { return n }
        if n.hasPrefix("the "), members[String(n.dropFirst(4))] != nil {
            return String(n.dropFirst(4))
        }
        if members["the " + n] != nil { return "the " + n }
        return nil
    }
    public func displayName(_ name: String) -> String {
        displayNames[name.lowercased()] ?? name
    }

    /// Records an alignment. Coordinates are not touched: the mobile member
    /// gains a transform, which `unalign` later drops.
    public mutating func record(_ a: Alignment, mobile: String, reference: String) {
        let mk = mobile.lowercased()
        alignments["\(mk)|\(reference.lowercased())"] = a
        members[mk]?.align(to: a)
        // **AND THE PER-RESIDUE DEVIATION, 2026-12-18.** `colour the mutant
        // by RMSD` reads it off the structure, because `ColourScheme` is
        // handed a `Structure` and never an alignment. Computed HERE rather
        // than in `align(_:to:)` above, because `record` is what both the
        // alignment path and a replayed script go through — putting it one
        // level up would have left a reloaded session with a transform and
        // no deviation, which is this project's usual defect exactly.
        // Copied out and put back, because `members[mk]?.structure.annotate…`
        // reads `members` while `structure(reference)` also reads it — two
        // overlapping accesses to one dictionary, which Swift refuses.
        if let r = structure(reference), var m = members[mk] {
            m.structure.annotateRMSD(from: a, against: r.structure,
                                     named: displayName(reference))
            members[mk] = m
        }
    }

    @discardableResult
    public mutating func align(_ mobile: String, to reference: String,
                               by selector: AtomSelector = .caAtoms,
                               frozen: String = Aligner.today()) throws -> Alignment {
        guard let m = structure(mobile),
              let mobile = canonicalName(mobile) else {
            throw CompareError.noSuchStructure(mobile)
        }
        guard let r = structure(reference),
              let reference = canonicalName(reference) else {
            throw CompareError.noSuchStructure(reference)
        }
        let a = try Aligner.align(mobile: m.structure, named: displayName(mobile),
                                  to: r.structure, named: displayName(reference),
                                  by: selector, frozen: frozen)
        record(a, mobile: mobile, reference: reference)
        return a
    }

    /// EVERY KEYED OPERATION RESOLVES THE SAME WAY. `unalign` keyed on the
    /// raw lowercased name while `structure(_:)` tolerated the article, so
    /// `unalign the mutant` found nothing to undo for a member it could
    /// perfectly well look up — the same split, one method along.
    public mutating func unalign(_ name: String) {
        let k = canonicalName(name) ?? name.lowercased()
        members[k]?.unalign()
        for key in alignments.keys where key.hasPrefix("\(k)|") {
            alignments.removeValue(forKey: key)
        }
    }

    /// The alignment relating two members, in either direction.
    /// `inverted` is true when the stored alignment runs the other way and its
    /// transform must be inverted to bring `a` into `b`'s frame.
    public func relation(_ a: String, _ b: String)
        -> (alignment: Alignment, inverted: Bool)? {
        let ka = canonicalName(a) ?? a.lowercased()
        let kb = canonicalName(b) ?? b.lowercased()
        if let al = alignments["\(ka)|\(kb)"] { return (al, false) }
        if let al = alignments["\(kb)|\(ka)"] { return (al, true) }
        return nil
    }
}

public enum CompareError: Error, CustomStringConvertible, Equatable {
    case noSuchStructure(String)
    case notAligned(String, String)
    case noContext(String)

    public var description: String {
        switch self {
        case .noSuchStructure(let n): "nothing in this session is called '\(n)'"
        case .notAligned(let a, let b):
            // The remedy is named, because this refusal is the point, not a
            // limitation: GRAMMAR.md §9.1 routes every cross-structure claim
            // through a frozen alignment.
            "\(a) and \(b) have not been aligned, so GAWP will not compare them. "
            + "Run `align \(a) to \(b) by their CA atoms` first."
        case .noContext(let f):
            "the filter '\(f)' compares structures, but only one structure is loaded"
        }
    }
}

/// Resolves the §9.2 comparison filters for one member against another.
struct Comparator {
    let set: StructureSet
    let selfName: String
    let selfStructure: Structure

    /// Residue-index pairs between self and `other`, from the frozen alignment.
    /// Non-polymer residues are not in a sequence alignment, so they are paired
    /// spatially instead — which is what a crystallographer means by "the same
    /// water": the one that sits in the same place after superposition.
    private func correspondence(to other: String) throws
        -> (peer: Structure, toPeerFrame: Transform, residueMap: [Int: Int]) {
        guard let peer = set.structure(other) else {
            throw CompareError.noSuchStructure(other)
        }
        guard let rel = set.relation(selfName, other) else {
            throw CompareError.notAligned(set.displayName(selfName),
                                          set.displayName(other))
        }
        // Bring self into the peer's frame.
        let t = rel.inverted ? rel.alignment.transform.inverted() : rel.alignment.transform
        var map: [Int: Int] = [:]
        for p in rel.alignment.residuePairs {
            if rel.inverted { map[Int(p.reference)] = Int(p.mobile) }
            else { map[Int(p.mobile)] = Int(p.reference) }
        }
        return (peer.structure, t, map)
    }

    /// Spatial partner for a residue with no sequence equivalence (a water, an
    /// ion, a ligand copy). Cutoff is deliberately tight: a water 1.5 Å away is
    /// a different water.
    private func spatialPartner(_ residueIndex: Int, in peer: Structure,
                                frame t: Transform, cutoff: Float = 1.2) -> Int? {
        let r = selfStructure.residues[residueIndex]
        guard let a = r.atoms.first else { return nil }
        let p = t.apply(x: selfStructure.atoms.x[a], y: selfStructure.atoms.y[a],
                        z: selfStructure.atoms.z[a])
        var best: (Int, Float)? = nil
        for (j, pr) in peer.residues.enumerated() where pr.compID == r.compID {
            guard let b = pr.atoms.first else { continue }
            let dx = peer.atoms.x[b] - p.x
            let dy = peer.atoms.y[b] - p.y
            let dz = peer.atoms.z[b] - p.z
            let d2 = dx*dx + dy*dy + dz*dz
            if d2 <= cutoff * cutoff, best == nil || d2 < best!.1 { best = (j, d2) }
        }
        return best?.0
    }

    private func isPolymer(_ i: Int) -> Bool {
        let r = selfStructure.residues[i]
        if let e = selfStructure.entities[r.entityID] { return e.type == .polymer }
        return ComponentRef.standard.contains(r.compID)
    }

    /// Residues of self whose equivalent in `other` sits more than `threshold`
    /// away, measured in the common frame.
    func moved(threshold: Float, from other: String) throws -> Selection {
        let (peer, t, map) = try correspondence(to: other)
        var out = Selection(universe: selfStructure.atomCount)
        for (i, r) in selfStructure.residues.enumerated() where r.isObserved {
            guard let j = map[i] ?? (isPolymer(i) ? nil
                                     : spatialPartner(i, in: peer, frame: t)) else { continue }
            // Compare the CA where there is one, else the first atom: a
            // sidechain flip should not read as a backbone shift.
            guard let a = r.atoms.first(where: { selfStructure.atomName($0) == "CA" })
                    ?? r.atoms.first,
                  let b = peer.residues[j].atoms.first(where: { peer.atomName($0) == "CA" })
                    ?? peer.residues[j].atoms.first else { continue }
            let p = t.apply(x: selfStructure.atoms.x[a], y: selfStructure.atoms.y[a],
                            z: selfStructure.atoms.z[a])
            let dx = p.x - peer.atoms.x[b], dy = p.y - peer.atoms.y[b]
            let dz = p.z - peer.atoms.z[b]
            if (dx*dx + dy*dy + dz*dz).squareRoot() > threshold {
                for at in r.atoms { out.insert(at) }
            }
        }
        return out
    }

    /// Residues of self whose equivalent in `other` is a different component.
    func mutated(from other: String) throws -> Selection {
        let (peer, _, map) = try correspondence(to: other)
        var out = Selection(universe: selfStructure.atomCount)
        for (i, r) in selfStructure.residues.enumerated() {
            guard let j = map[i] else { continue }
            if peer.residues[j].compID != r.compID {
                for at in r.atoms { out.insert(at) }
            }
        }
        return out
    }

    /// Residues of self that have (or lack) an equivalent in `other`.
    /// §5.1's `"the equivalent" entity "of" structure-ref`.
    ///
    /// **The one filter §5.1 lists that nothing implemented.** `Filter.Kind`
    /// has carried `.equivalent` since Phase 1 and `"the equivalent"` has
    /// been in the keyword table just as long; no clause read either, so §9's
    /// cross-structure example — *"Cross-structure equivalence only ever goes
    /// through a frozen alignment"* — had no phrase that worked.
    ///
    /// It returns the peer's residues, in the PEER's own atom indices, which
    /// is why the caller has to know it is changing structures. §9's rule is
    /// the whole point: this goes through `correspondence`, which throws
    /// `notAligned` when there is no frozen alignment rather than guessing an
    /// equivalence from residue numbers that two structures need not share.
    func equivalent(of mine: Selection, in other: String) throws
        -> (selection: Selection, peer: String, paired: Int) {
        let (peer, _, map) = try correspondence(to: other)
        var out = Selection(universe: peer.atomCount)
        var paired = 0
        for (i, r) in selfStructure.residues.enumerated() {
            // Any atom of the residue being in the input is enough: a
            // selection of CA atoms still names its residues.
            guard r.atoms.contains(where: { mine.contains($0) }) else {
                continue
            }
            guard let j = map[i], j < peer.residues.count else { continue }
            for at in peer.residues[j].atoms { out.insert(at) }
            paired += 1
        }
        return (out, set.displayName(other), paired)
    }

    func shared(with other: String, present: Bool) throws -> Selection {
        let (peer, t, map) = try correspondence(to: other)
        var out = Selection(universe: selfStructure.atomCount)
        for (i, r) in selfStructure.residues.enumerated() {
            let has: Bool
            if let j = map[i] {
                // Aligned to a gap counts as absent: an unobserved partner is
                // not a present one.
                has = peer.residues[j].isObserved
            } else if !isPolymer(i) {
                has = spatialPartner(i, in: peer, frame: t) != nil
            } else {
                has = false
            }
            if has == present {
                for at in r.atoms { out.insert(at) }
            }
        }
        return out
    }
}
