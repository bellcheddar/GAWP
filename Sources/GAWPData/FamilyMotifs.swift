import Foundation

/// **THE TWO FAMILIES WHOSE MOTIFS ARE IN THE SEQUENCE, NOT IN A DATABASE.**
///
/// Marc, 2026-12-05, recorded as `source-strategy = bespoke` and
/// `which-families = gtpase, protease, nuclear, channel, epigenetic, e3,
/// antibody`: *"Keep klifs and GPCRdb, add all specialist ones"*, *"Do all
/// of them, find a way to cover CDRs"*.
///
/// Two of those seven can be answered without asking anything. The
/// 2026-12-05 coverage measurement found that the generic residue source
/// reaches neither:
///
/// - **Antibody Fv.** Measured: IGHG1 P01857 returns interfaces and a
///   receptor binding site and *never a CDR*, because the CDRs are
///   hypervariable and no HMM site annotation lands on them. No database
///   GAWP can reach will colour a CDR.
/// - **Small GTPases.** InterPro does return the G boxes, but only over the
///   network, and the G boxes are four short consensus patterns that the
///   sequence carries in plain sight.
///
/// So these two are computed, which makes them the only motif sources that
/// work with no network at all — the air-gap case `DATASOURCES.md` §1 calls
/// for, and the reason `gawp-cli select` can answer them.
///
/// **WHAT THIS DELIBERATELY DOES NOT DO.** It names only what an anchor
/// brackets. Where a boundary would have to be counted rather than found,
/// the region is left out and `unplaceable` says so by name. A CDR drawn in
/// the wrong place is worse than a CDR not drawn: R2's plausible wrong
/// answer, in a figure somebody publishes.
/// Internal for the same reason as `MotifNames`: every caller is a reader
/// in this module, and the result travels out as `Structure.motifs`.
enum FamilyMotifs {

    /// One named stretch of one chain, in residue indices.
    struct Region: Sendable, Equatable {
        let name: String
        let residues: ClosedRange<Int>
        let family: String
    }

    /// **REGIONS THIS STRUCTURE'S SEQUENCE DETERMINES.**
    ///
    /// Per chain, because a motif cannot span a chain boundary and a Fab's
    /// heavy and light chains are two separate domains with the same
    /// anchors.
    static func regions(in s: Structure) -> [Region] {
        var out: [Region] = []
        for (ci, chain) in s.chains.enumerated() {
            var letters = ""
            var index: [Int] = []
            for r in chain.residues {
                guard r >= 0, r < s.residues.count,
                      let one = Aligner.oneLetter(s.residues[r].compID)
                else { continue }
                letters.append(one)
                index.append(r)
            }
            guard letters.count >= 40 else { continue }
            _ = ci
            out += gDomain(letters, index)
            out += fvDomains(letters, index)
        }
        return out
    }

    /// The assignment `Structure.motifs` is keyed in, and the family name
    /// for the legend's title.
    static func assignment(in s: Structure) -> (String, [Int: String])? {
        let found = regions(in: s)
        guard !found.isEmpty else { return nil }
        var map: [Int: String] = [:]
        for region in found {
            for r in region.residues { map[r] = region.name }
        }
        let families = Set(found.map(\.family)).sorted()
        return (families.joined(separator: " + "), map)
    }

    // MARK: - Small GTPases

    /// **THE FOUR G BOXES, AND THE SPACING THAT MAKES THEM A G DOMAIN.**
    ///
    /// Each pattern on its own is far too common to name a family: `D..G`
    /// alone matches somewhere in most proteins of any length. What
    /// identifies a G domain is the four boxes **in order, at G-domain
    /// spacing**, so the test is on the combination and never on a hit.
    ///
    /// Verified 2026-12-06 against 6OIM (human KRAS G12C + AMG 510), whose
    /// sequence carries a 15-residue expression tag: the patterns land on
    /// KRAS 10-17 `GACGVGKS`, 57-60 `DTAG`, 116-119 `NKSD` and 145-147
    /// `SAK`, which are the published G1, G3, G4 and G5 boxes of Ras.
    /// `NK.D` rather than `NKCD` because this construct carries C118S and
    /// the box is defined on N, K and D.
    static func gDomain(_ letters: String, _ index: [Int]) -> [Region] {
        // G1 is the discriminating one: the P-loop consensus is eight
        // residues with two fixed anchors, and it is what makes this a
        // P-loop NTPase rather than anything else with an aspartate.
        guard let g1 = firstMatch("[AG].{4}GK[ST]", letters) else { return [] }
        // Ordered, and each searched only after the one before it ends, so
        // a `D..G` earlier in the chain cannot be mistaken for G3.
        guard let g3 = firstMatch("D..G", letters, from: g1.upperBound + 30,
                                  before: g1.upperBound + 80),
              let g4 = firstMatch("NK.D", letters, from: g3.upperBound + 40,
                                  before: g3.upperBound + 90)
        else { return [] }
        let family = ComputedFamilies.gDomain
        var out = [
            Region(name: "G1 box", residues: span(g1, index),
                   family: family),
            // `ANNOTATION.md` §2: `select switch II  # P-loop NTPase G3
            // motif`. The spec names this region `switch II`, so that is
            // the stored name; `G3 box` and `DxxG` reach it as aliases.
            Region(name: "switch II", residues: span(g3, index),
                   family: family),
            Region(name: "G4 box", residues: span(g4, index),
                   family: family),
        ]
        // G5 is three residues and the weakest of the four, so it is
        // optional: a G domain without a recognisable SAK is still a G
        // domain, and refusing the whole assignment over it would lose G1,
        // switch II and G4 as well.
        if let g5 = firstMatch("[ST]AK", letters, from: g4.upperBound + 15,
                               before: g4.upperBound + 45) {
            out.append(Region(name: "G5 box", residues: span(g5, index),
                              family: family))
        }
        return out
    }

    // MARK: - Antibody Fv

    /// **CDR1 AND CDR3, BRACKETED BY THE ANCHORS IMGT NUMBERS THEM FROM.**
    ///
    /// IMGT puts Cys23, Trp41, Cys104 and the J-region Trp118 (heavy) or
    /// Phe118 (light) at fixed positions, and the CDRs between them. That
    /// makes CDR1 and CDR3 **length-adaptive without an alignment**: every
    /// insertion or deletion in a CDR shows up as a longer or shorter gap
    /// between two anchors that are themselves conserved.
    ///
    ///     CDR1 = Cys23 + 4  …  Trp41 - 3
    ///     CDR3 = Cys104 + 1 …  118 - 1
    ///
    /// Verified 2026-12-06 against the published IMGT assignments of two
    /// unrelated antibodies, both chains, CDR lengths 6 to 14 — eight
    /// assignments, eight exact:
    ///
    ///     trastuzumab VH  GFNIKDTY        SRWGGDGFYAMDY
    ///     adalimumab  VH  GFTFDDYA        AKVSYLSTASSLDY
    ///     trastuzumab VL  QDVNTA          QQHYTTPPT
    ///     adalimumab  VL  QGIRNY          QRYNRAPYT
    ///
    /// **AND THE J MOTIF ALONE IS NOT AN ANTIBODY.** `[WF]G.G` matches the
    /// HER2 ectodomain in the same file at position 498. HER2 is rejected
    /// here because no cysteine sits at Fv spacing before it — which is
    /// exactly why the anchors are required as a set and not as a hit.
    static func fvDomains(_ letters: String, _ index: [Int]) -> [Region] {
        var out: [Region] = []
        let ns = letters as NSString
        guard let rx = try? NSRegularExpression(pattern: "[WF]G.G") else { return [] }
        for m in rx.matches(in: letters,
                            range: NSRange(location: 0, length: ns.length)) {
            let j = m.range.location
            // Cys104: the last cysteine close enough in front of 118 to be
            // the one CDR3 hangs off. CDR3 lengths run to about 25.
            guard let c104 = lastIndex(of: "C", in: letters,
                                       from: max(0, j - 25), before: j - 3)
            else { continue }
            // Cys23, with its Trp41: the pair must both be there, at the
            // spacing a CDR1 of 5 to 12 residues allows.
            var anchors: (Int, Int)?
            var i = max(0, c104 - 95)
            while i < max(0, c104 - 60) {
                if char(letters, i) == "C",
                   let w = firstIndex(of: "W", in: letters,
                                      from: i + 9, before: min(ns.length, i + 23)) {
                    anchors = (i, w)
                }
                i += 1
            }
            guard let (c23, w41) = anchors else { continue }
            // Heavy chains end FR3 at Trp118 and light chains at Phe118.
            // That single letter is the only thing in the sequence that
            // says which chain this is, and the CDR names depend on it.
            let heavy = m.range.length > 0
                && ns.substring(with: NSRange(location: j, length: 1)) == "W"
            let tag = heavy ? "H" : "L"
            guard c23 + 4 <= w41 - 3, c104 + 1 <= j - 1 else { continue }
            out.append(Region(name: "CDR-\(tag)1",
                              residues: span(c23 + 4 ... w41 - 3, index),
                              family: ComputedFamilies.fv))
            out.append(Region(name: "CDR-\(tag)3",
                              residues: span(c104 + 1 ... j - 1, index),
                              family: ComputedFamilies.fv))
        }
        return out
    }

    /// **CDR2 IS NOT IN HERE, AND THIS IS WHERE IT SAYS SO.**
    ///
    /// IMGT numbers CDR2 as positions 56-65 and FR3 begins at 66 with no
    /// conserved residue to find, so CDR2 has an anchored start and **no
    /// anchored end**. Its length can only be assumed, and the assumption
    /// is wrong in both directions on real antibodies: calibrating the
    /// window on trastuzumab's 10-residue CDR-H2 `RIYPTNGYTR` placed
    /// adalimumab's 8-residue `ITWNSGHI` two residues long, and on a kappa
    /// light chain, whose CDR-L2 is the three residues `SAS`, the same
    /// window returned ten — `YSASFLYSGV`, which is most of framework 3.
    ///
    /// So CDR2 is refused by name rather than placed. A user who asks for
    /// it gets this sentence; a user who asks for CDR-H3 gets the right
    /// thirteen residues.
    static let unplaceable: [String: String] = [
        MotifNames.normalise("CDR-H2"):
            "CDR2 has no conserved residue at its far end — IMGT's framework "
            + "3 begins at position 66 with nothing to find — so its length "
            + "cannot be read off the sequence. GAWP will not guess it: "
            + "measured on two antibodies, a window calibrated on one was "
            + "wrong on the other by two residues on the heavy chain and by "
            + "seven on the light. CDR1 and CDR3 are bracketed by anchors "
            + "and are exact.",
        MotifNames.normalise("CDR-L2"):
            "CDR2 has no conserved residue at its far end — IMGT's framework "
            + "3 begins at position 66 with nothing to find — so its length "
            + "cannot be read off the sequence. GAWP will not guess it: "
            + "measured on two antibodies, a window calibrated on one was "
            + "wrong on the other by two residues on the heavy chain and by "
            + "seven on the light. CDR1 and CDR3 are bracketed by anchors "
            + "and are exact.",
    ]

    // MARK: - Sequence helpers

    static func char(_ s: String, _ i: Int) -> String? {
        let ns = s as NSString
        guard i >= 0, i < ns.length else { return nil }
        return ns.substring(with: NSRange(location: i, length: 1))
    }

    static func firstIndex(of needle: String, in s: String,
                           from: Int, before: Int) -> Int? {
        var i = max(0, from)
        while i < before { if char(s, i) == needle { return i }; i += 1 }
        return nil
    }

    static func lastIndex(of needle: String, in s: String,
                          from: Int, before: Int) -> Int? {
        var found: Int?
        var i = max(0, from)
        while i < before { if char(s, i) == needle { found = i }; i += 1 }
        return found
    }

    static func firstMatch(_ pattern: String, _ s: String,
                           from: Int = 0, before: Int = .max)
    -> ClosedRange<Int>? {
        let ns = s as NSString
        guard let rx = try? NSRegularExpression(pattern: pattern) else { return nil }
        let lo = max(0, from)
        guard lo < ns.length else { return nil }
        let m = rx.firstMatch(in: s, range:
                                NSRange(location: lo, length: ns.length - lo))
        guard let m, m.range.location + m.range.length - 1 < min(before, ns.length)
        else { return nil }
        return m.range.location ... (m.range.location + m.range.length - 1)
    }

    /// Letter positions to residue indices. A region never spans a chain,
    /// because `letters` was built from one.
    static func span(_ r: ClosedRange<Int>, _ index: [Int]) -> ClosedRange<Int> {
        let lo = min(max(0, r.lowerBound), index.count - 1)
        let hi = min(max(0, r.upperBound), index.count - 1)
        return index[lo] ... index[hi]
    }
}
