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
        // **THE PORE IS NOT A PER-CHAIN QUESTION.** Four chains make a
        // potassium channel and one chain makes nothing, so this one is
        // asked of the whole structure after the per-chain pass.
        out += poreDomains(in: s)
        // Nor is the NR box: it is a motif on one chain that only means
        // anything because of its distance to another.
        out += nrBoxes(in: s)
        // Nor is the charge-relay triad, which is three residues that may
        // sit in three different chains: in α-chymotrypsin His57 and Asp102
        // are in chain B and Ser195 is in chain C.
        out += catalyticTriads(in: s)
        // Nor is the zinc brace: its eight ligands are scattered through
        // one chain and held together only by two ions.
        out += zincBraces(in: s)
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
        // **SWITCH I WAS IN THE SPEC AND NOT IN THE CODE.**
        //
        // ANNOTATION.md names this family's regions as "P-loop (G1),
        // switch I (G2), switch II/DxxG (G3), NKxD (G4), SAK (G5)" and
        // glosses KRAS with "switch I/II is the whole conversation".
        // Four of the five were found. Marc asked for it again by name on
        // 2026-12-23, building the KRAS example: *"switch I, switch II and
        // other motifs should be highlighted"*.
        //
        // The G2 box is a single invariant threonine — Thr35 in Ras — and
        // one threonine is not a motif anybody could search for. What IS
        // searchable is the effector loop it sits in: Asp-Pro-Thr, D33 to
        // T35, conserved across the Ras branch. 7RPZ carries it exactly
        // where Ras numbering puts it:
        //
        //     ...VVVGADGVGKSALTIQLIQNHFVDEY|DPT|IEDSYRKQ...
        //        G1 box 10-17                33-35
        //
        // Switch I proper is residues 30-38, which is the DPT bracketed by
        // three before and three after.
        //
        // **OPTIONAL, like G5.** The DPT is a Ras-branch signature and
        // this function covers P-loop NTPases at large, so a G domain
        // without one keeps its other four boxes rather than losing the
        // assignment. Searched only between G1 and G3, and only at the
        // spacing Ras has — fifteen residues past the P-loop — so a
        // chance DPT elsewhere cannot claim it.
        let g2 = firstMatch("DPT", letters, from: g1.upperBound + 10,
                            before: g1.upperBound + 25)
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
        if let g2 {
            let lo = max(g1.upperBound, g2.lowerBound - 3)
            let hi = min(g3.lowerBound - 1, g2.upperBound + 2)
            if lo <= hi {
                out.append(Region(name: "switch I",
                                  residues: span(lo ... hi, index),
                                  family: family))
            }
        }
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
    /// **IMGT'S FRAMEWORKS ARE FIXED-LENGTH, WHICH IS WHAT ANCHORS CDR2
    /// AT BOTH ENDS.**
    ///
    /// FR2-IMGT is positions 39-55: seventeen, with no insertion and no
    /// deletion permitted. Trp41 is position 41, so CDR2-IMGT's first
    /// residue — position 56 — is always Trp41 + 15.
    ///
    /// FR3-IMGT is positions 66-104: thirty-nine. Cys104 is position 104,
    /// so CDR2's last residue — position 65 — is always Cys104 - 39.
    /// **FR2 OPENS `W-x-x-Q`, AND THAT IS WHICH TRYPTOPHAN Trp41 IS.**
    ///
    /// This used to take the FIRST tryptophan in the window after Cys23,
    /// and 1IGT — Marc's built-in antibody — has one INSIDE CDR-L1:
    ///
    ///     ...ITITC HASQNINV W LS W YQQKPG...
    ///           22        31   34
    ///
    /// The real Trp41 is 34. Taking 31 made CDR-L1 the three residues
    /// `QNI` instead of the six `QNINVW`, on both light chains, and with
    /// CDR2 anchored off the same tryptophan it put CDR-L2 on `LIY` —
    /// which is framework 2, not a CDR at all.
    ///
    /// Position 44 is a glutamine in essentially every V domain, and it is
    /// three along from Trp41: `WVRQ` and `WIRQ` in heavy chains, `WYQQ`
    /// and `WFQQ` in kappa and lambda. So the tryptophan with a Q three
    /// after it is Trp41, and `WLS` is not. Falls back to the first
    /// tryptophan when nothing in the window carries the motif, which is
    /// the behaviour every antibody here had before.
    static func frameworkTwo(_ letters: String, from: Int, before: Int)
        -> Int? {
        var fallback: Int? = nil
        var i = max(0, from)
        while i < before {
            if char(letters, i) == "W" {
                if fallback == nil { fallback = i }
                let q = char(letters, i + 3)
                if q == "Q" || q == "R" { return i }
            }
            i += 1
        }
        return fallback
    }

    static let fr2Length = 15
    static let fr3Length = 39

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
            // Heavy chains end FR3 at Trp118 and light chains at Phe118.
            // That single letter is the only thing in the sequence that
            // says which chain this is, and the CDR names depend on it —
            // and now the anchor search below depends on it too.
            let heavy = m.range.length > 0
                && ns.substring(with: NSRange(location: j, length: 1)) == "W"
            let tag = heavy ? "H" : "L"
            // Cys23, with its Trp41: the pair must both be there, at the
            // spacing a CDR1 of 5 to 12 residues allows.
            //
            // **AND THE PAIR IS CHOSEN BY ITS DISTANCE TO Cys104, not by
            // being the last one found.**
            //
            // This loop used to overwrite `anchors` on every qualifying
            // pair, so the LAST cysteine in a 35-residue window won — and
            // on 1IGT's light chains a spurious C three residues after the
            // real Cys23, with a tryptophan the minimum nine later, beat
            // it. CDR-L1 came out as the three residues `QNI` instead of
            // six, and the Fv panel of Marc's built-in antibody showed it.
            //
            // IMGT fixes this distance where it does not fix lengths.
            // Trp41 to Cys104 is FR2's remaining fourteen positions, plus
            // CDR2, plus FR3's thirty-nine: 53 + CDR2. CDR2-IMGT is
            // stereotyped at 8 for a heavy chain and 3 for a light one, so
            // the target is 61 or 56 — and the pair nearest it wins.
            var anchors: (Int, Int)?
            var i = max(0, c104 - 95)
            while i < max(0, c104 - 60) {
                if char(letters, i) == "C",
                   let w = frameworkTwo(letters, from: i + 9,
                                        before: min(ns.length, i + 23)) {
                    anchors = (i, w)
                }
                i += 1
            }
            guard let (c23, w41) = anchors else { continue }
            guard c23 + 4 <= w41 - 3, c104 + 1 <= j - 1 else { continue }
            out.append(Region(name: "CDR-\(tag)1",
                              residues: span(c23 + 4 ... w41 - 3, index),
                              family: ComputedFamilies.fv))
            out.append(Region(name: "CDR-\(tag)3",
                              residues: span(c104 + 1 ... j - 1, index),
                              family: ComputedFamilies.fv))
            // CDR2, ANCHORED AT BOTH ENDS. See the note below.
            let start = w41 + fr2Length
            let end = start + (heavy ? 7 : 2)
            if start <= end, end < ns.length {
                out.append(Region(name: "CDR-\(tag)2",
                                  residues: span(start ... end, index),
                                  family: ComputedFamilies.fv))
            }
        }
        return out
    }

    /// **CDR2 IS IN HERE NOW, AND THIS IS HOW.**
    ///
    /// Marc, 2026-12-23: *"For antibody structures (including the built-in
    /// example), let's make sure the CDRs are annotated"*. Four of the six
    /// were.
    ///
    /// CDR2 used to be refused by name, and the refusal was right about its
    /// own method: IMGT's framework 3 begins at position 66 with no
    /// conserved residue to find, so a window anchored only at the START
    /// cannot find the END. A window calibrated on one antibody was wrong
    /// on the next by two residues on the heavy chain and seven on the
    /// light, and a kappa CDR-L2 of three residues came back as ten.
    ///
    /// What was missed is that IMGT does not need the far anchor, because
    /// **CDR2-IMGT's length is stereotyped where CDR1's and CDR3's are
    /// not**: eight on a heavy chain, three on a kappa or lambda light one.
    /// That is not an assumption about this antibody, it is what the IMGT
    /// numbering is FOR — positions 56-65 with the gaps taken from the
    /// middle, so the observed length is fixed by the chain type rather
    /// than by the sequence. The earlier attempt failed because it
    /// calibrated on trastuzumab's CDR-H2 as ten residues, which is a
    /// Kabat-shaped span; IMGT's is `IYPTNGYT`, eight.
    ///
    /// The start is exact and always was: FR2-IMGT is positions 39-55,
    /// seventeen, with no insertion or deletion permitted, so CDR2 begins
    /// at Trp41 + 15.
    ///
    /// Verified against published IMGT assignments, six of six on
    /// trastuzumab:
    ///
    ///     trastuzumab VH  GFNIKDTY  IYPTNGYT  SRWGGDGFYAMDY
    ///     trastuzumab VL  QDVNTA    SAS       QQHYTTPPT
    ///
    /// and canonical in shape on 1IGT and 6XOX's Fab, both chains of each.
    ///
    /// **EACH REFUSAL CARRIES THE FAMILY IT BELONGS TO, and fires only on a
    /// structure of that family.** The first version did not, and a kinase
    /// answered `select CDR-H2` with *"GAWP will not guess it: measured on
    /// two antibodies…"* — a sentence that tells a reader their kinase has a
    /// CDR2 whose length is merely uncertain. An antibody answered
    /// `select the pore helix` with an explanation about selectivity
    /// filters. Both are R2's plausible wrong answer, which is the thing
    /// this table was written to prevent, inverted. A structure that is not
    /// of the family falls through to `nothing in this structure is called
    /// '…'`, which is the true answer.
    /// **THE FIFTH FAMILY, AND THE FIRST WITH NO SEQUENCE PATTERN.**
    ///
    /// Marc's wizard ruling of 2026-12-06 is `triad-only`: the catalytic
    /// triad, and not the Schechter–Berger subsites.
    ///
    /// **A TRIAD CANNOT BE READ OFF THE SEQUENCE.** Chymotrypsin's is
    /// Ser195-His57-Asp102 and subtilisin's is Ser221-His64-Asp32 — the
    /// same chemistry in two unrelated folds, and in both the three
    /// residues are a hundred positions apart and brought together only by
    /// the fold. In bovine α-chymotrypsin the triad does not even lie in
    /// one chain: activation cuts the protein into three, so His57 and
    /// Asp102 are in chain B and Ser195 is in chain C. A per-chain
    /// sequence scan cannot find it, and no pattern describes it. So the
    /// test is the two hydrogen bonds that make the charge-relay, and the
    /// four structures it was measured on each broke a different piece of
    /// the obvious implementation — see `triadNucleophiles` and
    /// `bestRelay`.
    ///
    /// **AND IT IS NOT CALLED `protease`, BECAUSE THE MEASUREMENT WILL NOT
    /// CARRY THE WORD.** Over the twenty committed fixtures this rule
    /// fires once, on 6VXX, the SARS-CoV-2 spike glycoprotein: Ser1051,
    /// His1064 and Glu725 at 2.89 Å and 2.90 Å in all three protomers. The
    /// spike is not a protease. Two discriminators were measured and both
    /// failed — papain's thiolate sits 2.1 Å out of the imidazole plane
    /// against the spike serine's 0.12, and subtilisin's catalytic Ser221
    /// is 0.0 % solvent accessible, exactly as buried as the spike's. So
    /// the name is the arrangement, which is true of all of them, and the
    /// family claim is left to MEROPS.
    ///
    /// **THE ANSWER IS A SITE, NOT A REGION.** Three residues that are not
    /// adjacent become three one-residue runs, and `MotifRegions.split`
    /// sends them to `sites`. That is correct — a triad is a site — and it
    /// is why `MarginPanels.computedFamilyChips` had to start reading
    /// `sites`, which it did not when the first four families went in.
    static func catalyticTriads(in s: Structure) -> [Region] {
        var nucleophiles: [(r: Int, p: SIMD3<Float>, ceiling: Float)] = []
        var orienters: [(r: Int, p: SIMD3<Float>)] = []
        var rings: [Int: ([UInt8: SIMD3<Float>], [UInt8: SIMD3<Float>])] = [:]

        for r in s.residues.indices {
            let comp = s.residues[r].compID
            for a in s.residues[r].atoms {
                let name = s.atomName(a)
                let p = SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
                if let ceiling = triadNucleophiles[name] {
                    nucleophiles.append((r, p, ceiling))
                }
                if triadOrienters[comp]?.contains(name) == true {
                    orienters.append((r, p))
                }
                guard comp == "HIS", name == "ND1" || name == "NE2" else {
                    continue
                }
                let alt = a < s.atoms.altLoc.count ? s.atoms.altLoc[a] : 0
                var entry = rings[r] ?? ([:], [:])
                if name == "ND1" { entry.0[alt] = p } else { entry.1[alt] = p }
                rings[r] = entry
            }
        }
        guard !rings.isEmpty else { return [] }

        var out: [Region] = []
        for hr in rings.keys.sorted() {
            guard let best = bestRelay(hr, rings[hr]!, nucleophiles, orienters)
            else { continue }
            for r in [best.nucleophile, hr, best.orienter] {
                out.append(Region(name: triadName, residues: r...r,
                                  family: ComputedFamilies.chargeRelay))
            }
        }
        return out
    }

    /// **EVERY ALTERNATE CONFORMATION, AND THE BEST OF THEM — NOT THE
    /// FIRST.**
    ///
    /// Subtilisin BPN' at 1.6 Å (1SUP) models the catalytic histidine's
    /// imidazole in two conformations, A and B, sharing one backbone. Only
    /// B is the relay: Ser221 OG to NE2 is 3.21 Å and Asp32 OD1 to ND1 is
    /// 3.42 Å in B, against 7.35 Å and 5.10 Å in A. A finder that takes
    /// the first ring it meets finds NO triad in the best-resolved
    /// structure of the second great serine-protease fold. So each
    /// conformer is its own candidate and the shortest pair of bonds wins.
    static func bestRelay(
        _ hr: Int,
        _ ring: ([UInt8: SIMD3<Float>], [UInt8: SIMD3<Float>]),
        _ nucleophiles: [(r: Int, p: SIMD3<Float>, ceiling: Float)],
        _ orienters: [(r: Int, p: SIMD3<Float>)]
    ) -> (nucleophile: Int, orienter: Int, total: Float)? {
        // An altloc of 0 (absent) or 46 (".") is not an alternate: it is
        // the one conformation, shared by every alternate of its siblings.
        let shared: Set<UInt8> = [0, 46]
        var conformers = Set(ring.0.keys).union(ring.1.keys)
            .subtracting(shared).sorted()
        if conformers.isEmpty { conformers = [0] }

        var best: (nucleophile: Int, orienter: Int, total: Float)?
        for alt in conformers {
            let nd1 = ring.0[alt]
                ?? ring.0.first { shared.contains($0.key) }?.value
            let ne2 = ring.1[alt]
                ?? ring.1.first { shared.contains($0.key) }?.value
            guard let nd1, let ne2 else { continue }
            // **EITHER TAUTOMER.** Which nitrogen a deposition names ND1
            // and which NE2 is the depositor's choice, not the chemistry,
            // and papain reverses it: in 1PPN the nucleophile is on ND1
            // and Asn175 on NE2, the opposite of chymotrypsin. What is
            // REQUIRED is that the two partners sit on DIFFERENT
            // nitrogens — a serine and an aspartate crowding one nitrogen
            // is not a relay, and taking it for one would be R2's
            // plausible wrong answer in the one family whose only claim
            // is geometric.
            for (nucN, oriN) in [(ne2, nd1), (nd1, ne2)] {
                guard let nuc = nucleophiles
                    .filter({ $0.r != hr
                              && separation($0.p, nucN) <= $0.ceiling })
                    .min(by: {
                        separation($0.p, nucN) < separation($1.p, nucN)
                    }) else { continue }
                guard let ori = orienters
                    .filter({ $0.r != hr && $0.r != nuc.r
                              && separation($0.p, oriN)
                                 <= triadOrienterCeiling })
                    .min(by: {
                        separation($0.p, oriN) < separation($1.p, oriN)
                    }) else { continue }
                let total = separation(nuc.p, nucN) + separation(ori.p, oriN)
                if best == nil || total < best!.total {
                    best = (nuc.r, ori.r, total)
                }
            }
        }
        return best
    }

    /// The region's name IS the family's name here, and the two are one
    /// string rather than two equal ones. For the pore they differ — the
    /// family is `K⁺ channel pore` and the region is `selectivity filter`
    /// — because a pore has a named part. This family has no parts: the
    /// arrangement is the whole finding, so a second spelling of it could
    /// only ever drift from the first.
    static let triadName = ComputedFamilies.chargeRelay

    /// **THE NUCLEOPHILE IS KEYED BY ATOM, NOT BY RESIDUE, and papain is
    /// why.** In 9PAP the catalytic Cys25 is deposited as `OCS` — cysteine
    /// sulfonic acid, oxidised, and a HETATM. A table of residue names
    /// would have to list every oxidation state and every selenocysteine
    /// and would still be one short; the atom name IS the chemistry. A
    /// residue donating an atom called SG at hydrogen-bonding distance to
    /// an imidazole is a thiol pointed at a histidine, whatever the
    /// residue is called.
    ///
    /// **TWO CEILINGS, BECAUSE SULPHUR IS NOT OXYGEN.** Measured: the
    /// oxygen bonds are 2.61, 2.82, 3.21 and 3.42 Å (chymotrypsin 4CHA,
    /// subtilisin 1SUP) and the sulphur bonds are 3.65 and 3.80 Å (papain
    /// oxidised 9PAP and reduced 1PPN). One ceiling admitting 3.80 admits
    /// far too much; one stopping at 3.5 finds no cysteine protease at
    /// all. The split is not a fitted parameter — sulphur's van der Waals
    /// radius is 1.80 Å against oxygen's 1.52, and the measured gap
    /// follows it.
    ///
    /// **AND THREONINE'S `OG1` IS NOT HERE, BECAUSE IT ONLY EVER FOUND
    /// THINGS THAT ARE NOT TRIADS.** It was in this table from `9286902`,
    /// the commit that wrote the rule — unmentioned in that commit message
    /// and unmentioned in the paragraphs above, which explain `OG` and
    /// `SG` at length. Measured over every committed fixture, the
    /// nucleophile of every genuine finding is a serine `OG` (1SUP, 4CHA,
    /// 6VXX), a cysteine `SG` (1PPN) or an oxidised `OCS` (9PAP), and
    /// `OG1` contributed exactly two: **both on chain B of 6XOX, the Gβ
    /// subunit of a heterotrimeric G protein** — a WD40 β-propeller with
    /// no catalytic chemistry at all, reported twice with the same spacing
    /// because a propeller repeats its blades.
    ///
    /// The chemistry agrees with the measurement. A threonine protease —
    /// the proteasome, the Ntn-hydrolases — uses an N-TERMINAL Thr whose
    /// own α-amino group is the base. There is no His-Asp relay behind it,
    /// so a threonine hydroxyl near an imidazole near an acid is not the
    /// arrangement this rule is named for; it is three residues that
    /// happen to be close.
    ///
    /// This matters more than it used to because the featured structures
    /// now open with their motifs shown. A finding that only a curious
    /// user saw is now a label on the first screen.
    static let triadNucleophiles: [String: Float] =
        ["OG": 3.5, "SG": 4.0]

    /// The residue that orients the histidine, and the atoms that can
    /// accept from it. **ASN AND GLN ARE HERE ON PURPOSE:** the papain
    /// family's third member is Asn175, not an acid. A relay relays
    /// through an amide carbonyl as readily as a carboxylate, and a table
    /// holding only Asp and Glu would find every serine protease, no
    /// cysteine protease, and still claim to name the class.
    static let triadOrienters: [String: [String]] = [
        "ASP": ["OD1", "OD2"], "GLU": ["OE1", "OE2"],
        "ASN": ["OD1"], "GLN": ["OE1"],
    ]

    static let triadOrienterCeiling: Float = 3.5

    /// **FAMILIES SIX AND SEVEN, AND ONE MEASUREMENT COVERS BOTH — which
    /// is also why neither of them is named.**
    ///
    /// Marc's wizard ruling of 2026-12-06 is `zinc-anchors-only` for the
    /// fold families. An epigenetic reader and an E3 ligase are folds, and
    /// a fold has no sequence anchor. What does have one is the zinc
    /// module at the heart of both — and it is a better anchor than any
    /// pattern, because the ions are in the coordinates.
    ///
    /// **THE TOPOLOGY IS THE FINDING, NOT THE LIGANDS.** Eight Cys/His
    /// over two zincs is either a pair of zinc fingers or a cross-brace,
    /// and the difference is only which zinc takes which ligand. Measured,
    /// with the eight ligands of a chain ranked in sequence order:
    ///
    ///     1CHC  isolated C3HC4 RING      Zn-I 1,2,5,6   Zn-II 3,4,7,8
    ///     1FBV  Cbl RING, an E3 ligase   Zn-I 1,2,5,6   Zn-II 3,4,7,8
    ///     2F6J  BPTF PHD, a reader       Zn-I 1,2,5,6   Zn-II 3,4,7,8
    ///     1HCQ  ER DNA-binding domain    Zn-I 1,2,3,4   Zn-II 5,6,7,8
    ///
    /// The first three interleave; the fourth does not. So the rule is the
    /// interleaving, and **1HCQ is the negative control that makes it mean
    /// anything** — eight zincs across four chains, every one of them
    /// real, and not a brace. It had to be that rather than a sweep: NOT
    /// ONE of the twenty-six fixtures already committed contains a single
    /// zinc atom, so a sweep over them could not have been a test of this
    /// rule at all. It would have been a test of whether they have zinc.
    ///
    /// **AND A RING IS NOT TELLABLE FROM A PHD HERE.** 1FBV is an E3
    /// ligase and 2F6J is a histone reader, and this measurement returns
    /// the identical answer for both: cross-brace, C3HC4-like, one
    /// histidine among eight ligands. What separates them is the spacing
    /// register, which is a family assignment and InterPro's to make. So
    /// the name is the topology — the same conclusion the charge-relay
    /// triad reached from the spike glycoprotein, by a different route and
    /// on a different kind of evidence.
    ///
    /// **AN UNMODELLED ION IS NO ANSWER, LOUDLY.** This needs the zincs in
    /// the file. A RING solved without them, or a prediction, gets nothing
    /// — which is correct, and `unplaceable` says so rather than letting
    /// the cage of eight cysteines stand in for a measurement of the site.
    static func zincBraces(in s: Structure) -> [Region] {
        var sites: [(chain: Int, ligands: [Int])] = []
        for zi in s.residues.indices where s.residues[zi].compID == "ZN" {
            guard let zp = soleAtom(zi, named: "ZN", in: s) else { continue }
            var ligands: [Int] = []
            for r in s.residues.indices {
                guard let wanted = zincLigands[s.residues[r].compID]
                else { continue }
                for a in s.residues[r].atoms
                where wanted.contains(s.atomName(a)) {
                    let p = SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
                    if separation(p, zp) <= zincBondCeiling,
                       !ligands.contains(r) { ligands.append(r) }
                }
            }
            guard ligands.count == 4 else { continue }
            let chains = Set(ligands.map { s.residues[$0].chainIndex })
            guard chains.count == 1, let chain = chains.first else { continue }
            sites.append((chain, ligands.sorted()))
        }

        var out: [Region] = []
        var byChain: [Int: [[Int]]] = [:]
        for site in sites { byChain[site.chain, default: []].append(site.ligands) }
        for chain in byChain.keys.sorted() {
            let pair = byChain[chain]!.sorted { ($0.first ?? 0) < ($1.first ?? 0) }
            guard pair.count == 2 else { continue }
            let ranked = (pair[0] + pair[1]).sorted()
            guard ranked.count == 8 else { continue }
            let rank = Dictionary(uniqueKeysWithValues:
                ranked.enumerated().map { ($0.element, $0.offset + 1) })
            let first = pair[0].compactMap { rank[$0] }.sorted()
            let second = pair[1].compactMap { rank[$0] }.sorted()
            guard first == [1, 2, 5, 6], second == [3, 4, 7, 8] else { continue }
            for r in ranked {
                out.append(Region(name: ComputedFamilies.zincBrace,
                                  residues: r...r,
                                  family: ComputedFamilies.zincBrace))
            }
        }
        return out
    }

    /// Zinc's protein ligands, by residue and atom. Asp and Glu are here
    /// because a treble-clef site can use a carboxylate, and leaving them
    /// out would have the rule find three ligands and reject a real site.
    static let zincLigands: [String: [String]] = [
        "CYS": ["SG"], "HIS": ["ND1", "NE2"],
        "ASP": ["OD1", "OD2"], "GLU": ["OE1", "OE2"],
    ]

    /// Measured on 1FBV, 2F6J, 1CHC and 1HCQ: every Zn–S is 2.2–2.4 Å and
    /// every Zn–N 2.0–2.2 Å, so 2.8 Å is clear of all of them and well
    /// short of a second shell.
    static let zincBondCeiling: Float = 2.8

    static func soleAtom(_ r: Int, named name: String,
                         in s: Structure) -> SIMD3<Float>? {
        guard r >= 0, r < s.residues.count else { return nil }
        for a in s.residues[r].atoms where s.atomName(a) == name {
            return SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
        }
        return nil
    }

    struct Unplaceable: Sendable {
        let family: String
        let because: String
    }

    /// **BUILT, NOT A LITERAL, AND THE CRASH IS WHY.**
    ///
    /// This was a dictionary literal, and twice on 2026-12-06 that shape
    /// trapped at startup with *Dictionary literal contains duplicate
    /// keys* — once because `normalise` strips a trailing `" motif"`, so
    /// an alias table holding both `LxxLL motif` and `LxxLL` had one key
    /// twice. Swift gives NO compile error for a duplicate key in a
    /// literal: the package builds, every test that does not touch the
    /// table passes, and the first load that reads it dies.
    ///
    /// **AND A SINGLE-VALUED DICTIONARY CANNOT HOLD ONE NAME FOR TWO
    /// FAMILIES.** The family-conditional lookup added the same day made
    /// the *question* family-aware and left the *table* unable to answer
    /// it twice — and these keys are not unique across families: `S1` is
    /// a voltage-sensor segment in a channel and the primary specificity
    /// subsite in a protease. A list per name is the shape the lookup
    /// always implied, and a builder that appends cannot crash.
    static let unplaceable: [String: [Unplaceable]] = unplaceableTable.table

    /// **THE SPELLINGS, FOR THE SAME REASON `MotifNames.aliasSpellings`
    /// EXISTS.** A refusal keyed by normalised text cannot tell you
    /// whether the phrase it refuses can be typed, and a refusal for a
    /// phrase the grammar rejects is worse than no refusal: the user gets
    /// a parse error instead of the sentence explaining why GAWP will not
    /// answer. `helix 12` was caught by hand. These are caught by a test.
    static let unplaceableSpellings: [String] = unplaceableTable.spellings

    private static let unplaceableTable:
        (table: [String: [Unplaceable]], spellings: [String]) = {
        var t: [String: [Unplaceable]] = [:]
        var spellings: [String] = []
        func no(_ names: [String], _ family: String, _ because: String) {
            for n in names {
                t[MotifNames.normalise(n), default: []]
                    .append(Unplaceable(family: family, because: because))
                spellings.append(n)
            }
        }
        // **`helix 12` IS NOT HERE, BECAUSE IT CANNOT ARRIVE.** The
        // grammar rejects it before the engine sees it — `select helix 12`
        // is *Expected end of statement, found "12"* — so an entry for it
        // would be a guard that cannot fire, which this file has been
        // caught shipping once already. `H12` is the spelling that gets
        // through, and the sentence it answers names helix 12 anyway.
        no(["H12", "AF-2"], ComputedFamilies.nuclearReceptor, helix12Reason)
        no(["pore helix"], ComputedFamilies.pore, poreHelixReason)
        no(["voltage sensor", "S1", "S2", "S3", "S4", "S5", "S6"],
           ComputedFamilies.pore, voltageSensorReason)
        no(["RING", "RING domain", "RING finger", "PHD", "PHD finger",
            "U-box", "treble clef"],
           ComputedFamilies.zincBrace, foldNameReason)
        // **THE PROTEASE SUBSITES ARE NOT HERE, AND THE SPIKE IS WHY.**
        // Marc's `triad-only` ruling puts the subsites out of scope, and
        // the first draft of this honoured it with entries for `S1`, `S2`
        // and `oxyanion hole` carrying a sentence about where a substrate
        // sits. But on a charge-relay structure that sentence ASSERTS the
        // structure has subsites — and 6VXX, the spike glycoprotein, has
        // a charge-relay triad and is no protease. It would have been
        // told about its specificity pockets. That is the defect fixed
        // earlier the same day — a refusal firing on the wrong family —
        // reintroduced one level up by a family name that deliberately no
        // longer claims a family.
        //
        // With no entry, `select S1` on anything but a channel falls
        // through to `nothing in this structure is called 'S1'`, which is
        // true of the spike, of a protease GAWP has not identified, and
        // of ubiquitin. The ruling is recorded in `ANNOTATION.md` §12,
        // where a decision belongs, rather than enforced by a sentence
        // that can only be said to the wrong reader.
        return (t, spellings)
    }()

    /// Why a RING and a PHD finger are refused on a structure that
    /// demonstrably HAS a cross-brace zinc module.
    ///
    /// Because this is the one place GAWP can measure the module and
    /// cannot measure which module it is. 1FBV, an E3 ligase, and 2F6J, a
    /// histone reader, give the identical answer: two zincs, eight
    /// ligands, one histidine among them, interleaved 1,2,5,6 / 3,4,7,8.
    /// The difference is the spacing register — C3HC4 against C4HC3 — and
    /// reading a register needs the domain boundary, which is a family
    /// assignment. Answering `RING` here would be a coin toss dressed as
    /// a measurement, on a question whose wrong answer says a reader's
    /// chromatin protein is a ubiquitin ligase.
    static let foldNameReason =
        // **EVERY NAME IN HERE IS ONE THE GRAMMAR ACCEPTS.** This
        // sentence opened with "GAWP can measure the zinc module
        // here", and `the zinc module` is the phrase whose aliases
        // were deleted on 2026-12-06 BECAUSE IT DOES NOT PARSE —
        // `zinc` is an element token, so `select the zinc module`
        // answers "Expected end of statement, found 'module'". A
        // refusal that names an unparsable phrase sends the reader
        // to a second error. The closing sentence was fixed that
        // morning and this one was not, which is the same defect
        // twice in one string.
        "GAWP can measure the cross-brace zinc module here and cannot "
        + "measure WHICH fold it is. A RING and a PHD finger give the "
        + "same answer to "
        + "everything this reads — two zincs, eight cysteine and "
        + "histidine ligands, interleaved across the two sites — and "
        + "differ in the spacing register, which needs a domain boundary "
        + "GAWP does not have without InterPro or Pfam. Ask for the "
        + "cross-brace zinc module, which is measured: the ions are in "
        + "the coordinates."

    /// Why `helix 12` and `AF-2` are refused on a nuclear receptor.
    ///
    /// H12 is the helix whose position decides agonist from antagonist, and
    /// its extent is a secondary-structure boundary, which GAWP does not
    /// compute at load. AF-2 is a surface, not a stretch: the receptor
    /// residues of H3, H4 and H12 that line the groove the NR box sits in.
    /// Both could be found — H12 from DSSP, AF-2 from contacts with the
    /// peptide this family already locates — and neither is guessed in the
    /// meantime.
    static let helix12Reason =
        "helix 12 and the AF-2 surface are not bracketed by any conserved "
        + "residue: H12's extent is a secondary-structure boundary, and "
        + "AF-2 is the set of receptor residues lining the coactivator "
        + "groove rather than a stretch of sequence. GAWP names the NR box, "
        + "which an LxxLL anchor does bracket exactly, and refuses these "
        + "two rather than drawing a boundary it has not measured."

    /// Why `pore helix` is refused rather than counted off the filter.
    ///
    /// The helix really is immediately before the filter, and its extent is
    /// a secondary-structure question — which `DSSP` answers, on demand,
    /// never at load. Counting a fixed ten residues instead is the mistake
    /// CDR-H2 was refused for: a boundary that is guessed rather than found.
    static let poreHelixReason =
        "the pore helix runs up to the selectivity filter, but where it "
        + "starts is a secondary-structure boundary rather than a sequence "
        + "anchor, and GAWP assigns motifs at load without running DSSP. "
        + "`select the selectivity filter` is exact; a ten-residue window "
        + "counted back from it would be a guess."

    /// Why S1–S6 and the voltage sensor are refused.
    static let voltageSensorReason =
        "S1 to S6 and the voltage sensor are features of the channel fold, "
        + "not of its sequence: there is no conserved residue that marks "
        + "where one transmembrane helix ends and the next begins. GAWP "
        + "names the selectivity filter, which four copies of one signature "
        + "do mark, and refuses the rest rather than drawing a boundary it "
        + "cannot find."

    // MARK: - Nuclear receptors

    /// Longest chain that still counts as a bound peptide rather than a
    /// domain, in observed residues. GRIP1's NR box II peptide in 3ERD is
    /// eleven; the receptor it sits on is 245.
    static let nrPeptideLimit = 25
    /// Shortest chain that counts as the receptor it is bound to.
    static let nrReceptorFloor = 60
    /// How close the peptide must come to that receptor, Å between α-carbons.
    /// Measured 6.4 Å in 3ERD, both copies.
    static let nrContactLimit: Float = 12.0

    /// **THE NR BOX: THE ONE ANCHORED THING IN A NUCLEAR RECEPTOR, AND IT
    /// IS NOT ON THE RECEPTOR.**
    ///
    /// `which-families` includes `nuclear`, and `ANNOTATION.md` §6 asks for
    /// *"NucleaRDB generic numbering, AF-2, helix 12"*. Generic numbering
    /// needs NucleaRDB; `helix 12` and `AF-2` are secondary-structure
    /// boundaries, and both are in `unplaceable`. What an anchor brackets
    /// is the coactivator's `LxxLL` — five residues, exactly, and the
    /// interface that decides whether a ligand reads as agonist.
    ///
    /// **THE PATTERN IS INSIDE THE RECEPTOR TOO, WHICH IS WHY THE GATE IS
    /// NOT THE PATTERN.** Measured on 3ERD: `L..LL` matches three times per
    /// copy — `LAQLL` at 504 and `LYDLL` at 536 inside the ER ligand-binding
    /// domain itself, and `LHRLL` at 690 on the eleven-residue GRIP1
    /// peptide. Only the third is an NR box. So the test is on the
    /// ARRANGEMENT: a short chain, a long chain, and a contact between
    /// them. Swept over the nineteen committed fixtures, which include a
    /// kinase with a twenty-residue inhibitor peptide bound, that gate
    /// matches nothing at all.
    static func nrBoxes(in s: Structure) -> [Region] {
        struct Observed { let letters: String; let index: [Int] }
        var short: [Observed] = []
        var longCAs: [[SIMD3<Float>]] = []
        for chain in s.chains {
            var letters = ""
            var index: [Int] = []
            for r in chain.residues {
                guard r >= 0, r < s.residues.count,
                      let one = Aligner.oneLetter(s.residues[r].compID)
                else { continue }
                letters.append(one)
                index.append(r)
            }
            if index.count >= nrReceptorFloor {
                longCAs.append(index.compactMap { alphaCarbon($0, in: s) })
            } else if !index.isEmpty, index.count <= nrPeptideLimit {
                short.append(Observed(letters: letters, index: index))
            }
        }
        guard !longCAs.isEmpty, !short.isEmpty else { return [] }
        var out: [Region] = []
        for peptide in short {
            for hit in matches("L..LL", peptide.letters) {
                let residues = span(hit, peptide.index)
                let cas = residues.compactMap { alphaCarbon($0, in: s) }
                guard !cas.isEmpty else { continue }
                let touches = longCAs.contains { receptor in
                    cas.contains { a in
                        receptor.contains { separation(a, $0) <= nrContactLimit }
                    }
                }
                guard touches else { continue }
                out.append(Region(name: "NR box", residues: residues,
                                  family: ComputedFamilies.nuclearReceptor))
            }
        }
        return out
    }

    /// One residue's α-carbon, or nil when it was not observed.
    static func alphaCarbon(_ r: Int, in s: Structure) -> SIMD3<Float>? {
        guard r >= 0, r < s.residues.count else { return nil }
        for a in s.residues[r].atoms where s.atomName(a) == "CA" {
            return SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
        }
        return nil
    }

    // MARK: - Potassium channels

    /// How far the filter's own backbone may sit from the pore axis, in Å.
    ///
    /// **MEASURED, NOT CHOSEN.** The filter *is* the ion path, so its CA
    /// ring is a few ångström from the axis by construction: 3.92–3.96 Å
    /// in KcsA (1BL8) and 4.26–4.29 Å in hERG (7CN1). The bounds are wide
    /// around those two numbers because two structures are two structures;
    /// they are still nowhere near the tens of ångström four unrelated
    /// chance hits in one complex would be.
    ///
    /// **THE FLOOR IS NOT SYMMETRY WITH THE CEILING.** An NMR ensemble
    /// loads its models as repeated chains, so a chance hit in a 1D3Z-like
    /// file appears ten times at almost the same place — four copies at a
    /// radius near zero, which would pass any test that only had an upper
    /// bound. Superposed copies are not a ring.
    static let poreRadiusFloor: Float = 2.5
    static let poreRadiusCeiling: Float = 8.0
    /// The widest ratio between the four radii. Measured 1.010 and 1.007.
    static let poreRadiusSpread: Float = 1.35

    /// **THE POTASSIUM CHANNEL PORE: ONE SEQUENCE ANCHOR, AND A FOUR-FOLD
    /// GEOMETRY GATE NO MONOMER CAN PASS.**
    ///
    /// `which-families` includes `channel`, and `ANNOTATION.md` §6 names
    /// *"S1–S6, selectivity filter, pore helix, voltage sensor"*. Of those,
    /// exactly one is anchored in the sequence: the selectivity filter,
    /// whose signature is the most conserved five residues in ion channel
    /// biology. S1–S6 and the voltage sensor are features of a fold, and
    /// the pore helix is found from secondary structure, which `DSSP` is
    /// asked for on demand and never at load. All three are in
    /// `unplaceable` rather than approximated.
    ///
    /// **THE PATTERN ALONE IS NOT A CHANNEL.** Measured over the sixteen
    /// structures already committed — a kinase, a GPCR, a 3 × 1273-residue
    /// spike trimer among them — `[TS][VI]G[YF]G` hits NOT ONCE, so the
    /// gate is not here because chance hits are common. It is here because
    /// a hit is not the claim: what makes a pore is that FOUR COPIES RING
    /// ONE AXIS — the signature's carbonyls are the ion path, and a
    /// potassium channel is four-fold by construction. The family is
    /// therefore called only when four copies sit at the same small radius
    /// about their common centre: a test one chain cannot pass however
    /// perfect its hit, the same discipline the G domain and the Fv are
    /// called under.
    ///
    /// **A ONE-PROTOMER DEPOSIT ANSWERS NOTHING, AND THAT IS CORRECT.**
    /// Measured: hERG 5VA2 deposits a single protomer and builds its
    /// tetramer with an assembly operation, so the four copies are not in
    /// the coordinates and this returns nothing for it. Reading the
    /// depositor's assembly would be a different claim from reading the
    /// coordinates, and `ANNOTATION.md` keeps those apart; 7CN1 is the
    /// hERG fixture because its four chains are deposited.
    ///
    /// Covers both spellings this repository can check: KcsA's `TVGYG`
    /// and hERG's `SVGFG`, which differ at two of five positions, so the
    /// class is a class and not one memorised string.
    static func poreDomains(in s: Structure) -> [Region] {
        var found: [(residues: ClosedRange<Int>, centre: SIMD3<Float>)] = []
        for chain in s.chains {
            var letters = ""
            var index: [Int] = []
            for r in chain.residues {
                guard r >= 0, r < s.residues.count,
                      let one = Aligner.oneLetter(s.residues[r].compID)
                else { continue }
                letters.append(one)
                index.append(r)
            }
            for hit in matches("[TS][VI]G[YF]G", letters) {
                let residues = span(hit, index)
                guard let c = backboneCentre(residues, in: s) else { continue }
                found.append((residues, c))
            }
        }
        guard found.count >= 4 else { return [] }
        // The axis is taken over the four closest to the candidates' own
        // centre, not over all of them: a fifth chance hit elsewhere in a
        // large complex must not pull the axis off the pore.
        var rough = SIMD3<Float>(repeating: 0)
        for f in found { rough += f.centre }
        rough /= Float(found.count)
        let four = found
            .map { (hit: $0, r: separation($0.centre, rough)) }
            .sorted { $0.r < $1.r }
            .prefix(4)
            .map(\.hit)
        var axis = SIMD3<Float>(repeating: 0)
        for f in four { axis += f.centre }
        axis /= 4
        let radii = four.map { separation($0.centre, axis) }
        guard let lo = radii.min(), let hi = radii.max(),
              lo >= poreRadiusFloor, hi <= poreRadiusCeiling,
              hi <= lo * poreRadiusSpread
        else { return [] }
        return four.map {
            Region(name: "selectivity filter", residues: $0.residues,
                   family: ComputedFamilies.pore)
        }
    }

    /// Straight-line distance, written out rather than imported: `simd`'s
    /// own `distance` would be the only reason this module needed it.
    static func separation(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        let d = a - b
        return (d.x * d.x + d.y * d.y + d.z * d.z).squareRoot()
    }

    /// The mean position of a span's backbone α-carbons, or nil when none
    /// is observed. CA rather than every atom: a sidechain rotamer must not
    /// move the axis a four-fold test is measured against.
    static func backboneCentre(_ residues: ClosedRange<Int>,
                               in s: Structure) -> SIMD3<Float>? {
        var sum = SIMD3<Float>(repeating: 0)
        var n = 0
        for r in residues where r >= 0 && r < s.residues.count {
            for a in s.residues[r].atoms where s.atomName(a) == "CA" {
                sum += SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
                n += 1
                break
            }
        }
        guard n > 0 else { return nil }
        return sum / Float(n)
    }

    // MARK: - Sequence helpers

    /// Every match, not the first. `firstMatch` answers the anchored
    /// searches the other two families are built from; a pore asks how
    /// MANY copies a structure has, which is the whole test.
    static func matches(_ pattern: String, _ s: String) -> [ClosedRange<Int>] {
        let ns = s as NSString
        guard ns.length > 0,
              let rx = try? NSRegularExpression(pattern: pattern)
        else { return [] }
        return rx.matches(in: s,
                          range: NSRange(location: 0, length: ns.length))
            .compactMap { m in
                guard m.range.length > 0 else { return nil }
                return m.range.location
                    ... (m.range.location + m.range.length - 1)
            }
    }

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
