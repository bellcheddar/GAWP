import Testing
import Foundation
import simd
@testable import GAWPData

/// **THE MOTIFS MARC ASKED FOR ON 2026-12-23**, building the KRAS and
/// antibody examples: *"switch I, switch II and other motifs should be
/// highlighted"* and *"let's make sure the CDRs are annotated"*.
@Suite("switch I, and all six CDRs")
struct BuildEightySevenMotifTests {

    static func read(_ id: String) throws -> Structure {
        let url = URL(fileURLWithPath: "fixtures/cif/\(id).cif")
        return try MMCIFReader().read(try Data(contentsOf: url), id: id)
    }

    /// Residues of one named motif on one chain, as letters and as the
    /// author numbering a reader would quote.
    static func region(_ s: Structure, _ name: String, chain: Int = 0)
        -> (letters: String, first: Int, last: Int) {
        let rs = (s.motifs ?? [:])
            .filter { $0.value == name && s.residues[$0.key].chainIndex == chain }
            .keys.sorted()
        let letters = String(rs.compactMap {
            Aligner.oneLetter(s.residues[$0].compID)
        })
        let nums = rs.compactMap { s.residues[$0].authSeqID }
        return (letters, nums.first ?? -1, nums.last ?? -1)
    }

    /// **SWITCH I WAS IN THE SPEC AND NOT IN THE CODE.**
    ///
    /// ANNOTATION.md names the P-loop NTPase regions as "P-loop (G1),
    /// switch I (G2), switch II/DxxG (G3), NKxD (G4), SAK (G5)" and four
    /// of the five were found. Asserted at the published Ras numbering, on
    /// two unrelated KRAS entries, so it is a fact about Ras and not about
    /// one file.
    @Test("switch I is the effector loop, at Ras numbering, on both KRAS entries")
    func switchOne() throws {
        for id in ["7rpz", "6oim"] {
            let s = try Self.read(id)
            let r = Self.region(s, "switch I")
            let wrong = "\(id) puts switch I at \(r.first)-\(r.last)"
                + " (\(r.letters)); Ras's effector loop is residues 30-38"
            #expect(r.first == 30 && r.last == 37, "\(wrong)")
            // The G2 box proper is the invariant Thr35, and it must be in
            // there or this is some other loop.
            let noThr = "switch I on \(id) is \(r.letters), which does not"
                + " contain the Asp-Pro-Thr the G2 box is defined on"
            #expect(r.letters.contains("DPT"), "\(noThr)")
        }
    }

    /// **AND THE FOUR BOXES IT SITS BETWEEN ARE WHERE THEY WERE**, so a
    /// region added between G1 and G3 cannot have shifted them.
    @Test("switch I did not move the other four boxes")
    func theOtherBoxes() throws {
        let s = try Self.read("7rpz")
        for (name, lo, hi) in [("G1 box", 10, 17), ("switch II", 57, 60),
                               ("G4 box", 116, 119), ("G5 box", 145, 147)] {
            let r = Self.region(s, name)
            let moved = "\(name) is at \(r.first)-\(r.last) on 7RPZ and the"
                + " published Ras box is \(lo)-\(hi)"
            #expect(r.first == lo && r.last == hi, "\(moved)")
        }
    }

    /// **ALL SIX CDRs, AGAINST PUBLISHED IMGT ASSIGNMENTS.**
    ///
    /// 1N8Z is the trastuzumab Fab. Every one of these six is the published
    /// IMGT CDR of trastuzumab; CDR2 was refused by name until today.
    @Test("trastuzumab's six CDRs are the published IMGT six")
    func trastuzumab() throws {
        let s = try Self.read("1n8z")
        for (chain, name, expected) in [
            (1, "CDR-H1", "GFNIKDTY"), (1, "CDR-H2", "IYPTNGYT"),
            (1, "CDR-H3", "SRWGGDGFYAMDY"),
            (0, "CDR-L1", "QDVNTA"), (0, "CDR-L2", "SAS"),
            (0, "CDR-L3", "QQHYTTPPT"),
        ] {
            let got = Self.region(s, name, chain: chain).letters
            let wrong = "trastuzumab's \(name) reads \(got) and IMGT"
                + " publishes \(expected)"
            #expect(got == expected, "\(wrong)")
        }
    }

    /// **AND THE BUILT-IN ANTIBODY GETS ALL SIX ON EVERY CHAIN.**
    ///
    /// 1IGT is an intact IgG: two heavy chains and two light. Its light
    /// chains carry a tryptophan INSIDE CDR-L1 —
    /// `ITITC HASQNINV W LS W YQQKPG` — and the Trp41 anchor took the
    /// first one, so CDR-L1 came out as the three residues `QNI` instead
    /// of six and CDR-L2 landed on `LIY`, which is framework 2. Both were
    /// wrong before CDR2 existed; adding CDR2 is what made it visible.
    @Test("1IGT's four chains each carry their three CDRs")
    func theBuiltInAntibody() throws {
        let s = try Self.read("1igt")
        for chain in [0, 2] {
            for (name, expected) in [("CDR-L1", "QNINVW"), ("CDR-L2", "KAS"),
                                     ("CDR-L3", "QQGQSYPLT")] {
                let got = Self.region(s, name, chain: chain).letters
                let wrong = "1IGT chain \(chain) \(name) reads \(got), not"
                    + " \(expected) — the Trp41 anchor is on the wrong"
                    + " tryptophan again"
                #expect(got == expected, "\(wrong)")
            }
        }
        for chain in [1, 3] {
            for (name, expected) in [("CDR-H1", "GFTFSDYY"),
                                     ("CDR-H2", "ISNGGGST"),
                                     ("CDR-H3", "ARHGGYYAMDY")] {
                let got = Self.region(s, name, chain: chain).letters
                let wrong = "1IGT chain \(chain) \(name) reads \(got), not"
                    + " \(expected)"
                #expect(got == expected, "\(wrong)")
            }
        }
    }

    /// **AND THE SAME OF THE ONE THAT REPLACED IT — 2026-12-29.**
    ///
    /// 5DK3 is pembrolizumab, a full-length IgG4, and it became the
    /// built-in antibody because 1IGT has no deposited structure factors
    /// and so can never show its own density. The Y and the CDRs are what
    /// Marc asked the antibody example for, so both are checked here
    /// rather than assumed to carry over from a different isotype.
    ///
    /// **THE COUNT AND THE PLACEMENT, NOT A REMEMBERED SEQUENCE.** 1IGT's
    /// test above pins six letter strings because they were checked
    /// against IMGT's published assignment. Pinning whatever this code
    /// currently emits for 5DK3 would assert nothing except that it has
    /// not changed, so what is asserted is the thing that would actually
    /// be wrong: three CDRs on each of the four chains of the two Fvs, and
    /// each one a plausible loop rather than an empty region.
    @Test("5DK3's four chains each carry their three CDRs")
    func theNewBuiltInAntibody() throws {
        let s = try Self.read("5dk3")
        let source = try #require(s.motifSource,
                                  "5DK3 carries no motif source at all")
        #expect(source.contains("Fv (IMGT)"),
                "5DK3 is pembrolizumab and its source reads \(source)")
        var perChain: [Int: Set<String>] = [:]
        let motifs = s.motifs ?? [:]
        for (i, name) in motifs where name.hasPrefix("CDR-") {
            guard s.residues.indices.contains(i) else { continue }
            perChain[s.residues[i].chainIndex, default: []].insert(name)
        }
        let carrying = perChain.filter { $0.value.count == 3 }
        let tally = perChain
            .sorted { $0.key < $1.key }
            .map { "chain \($0.key): \($0.value.sorted().joined(separator: " "))" }
            .joined(separator: ", ")
        #expect(carrying.count == 4,
                """
                5DK3 is an intact IgG — two Fvs, so four chains with three \
                CDRs each. Found \(carrying.count) such chains: \(tally)
                """)
        for (chain, names) in perChain {
            let light = names.allSatisfy { $0.hasPrefix("CDR-L") }
            let heavy = names.allSatisfy { $0.hasPrefix("CDR-H") }
            #expect(light || heavy,
                    """
                    5DK3 chain \(chain) carries \(names.sorted()), which \
                    mixes heavy and light CDRs on one chain
                    """)
        }
    }

    /// **CDR2 IS NO LONGER REFUSED BY NAME.** The refusal table answered
    /// `select CDR-H2` with a paragraph about why GAWP would not guess it.
    /// A name that is now computed must not still be refused, or the
    /// structure would carry a motif the selection denies exists.
    @Test("asking for CDR-H2 on an antibody no longer refuses")
    func noLongerRefused() throws {
        let s = try Self.read("1n8z")
        let named = Set((s.motifs ?? [:]).values)
        let absent = "CDR-H2 is not among \(named.sorted()) on the"
            + " trastuzumab Fab"
        #expect(named.contains("CDR-H2"), "\(absent)")
        #expect(named.contains("CDR-L2"), "\(absent)")
    }
}

/// **AN ANTIBODY STANDS IN A Y.**
///
/// Marc, 2026-12-23: *"the structure is oriented in the classic 'Y' shape"*.
@Suite("which way up an antibody loads")
struct AntibodyOrientationTests {

    static func read(_ id: String) throws -> Structure {
        let url = URL(fileURLWithPath: "fixtures/cif/\(id).cif")
        return try MMCIFReader().read(try Data(contentsOf: url), id: id)
    }

    /// **THE CDRs END UP ABOVE THE Fc, which is what a Y is.**
    ///
    /// Measured rather than asserted against a remembered vector: project
    /// every CA onto the axis and check that the CDRs sit at the far end
    /// of that spread. An axis pointing any other way puts them in the
    /// middle or at the bottom.
    @Test("1IGT's axis puts the CDRs at the top")
    func theYStandsUp() throws {
        let s = try Self.read("1igt")
        let axis = try #require(LoadOrientation.upDirection(s))
        var cdr: [Float] = [], all: [Float] = []
        let motifs = s.motifs ?? [:]
        for i in 0..<s.residues.count {
            guard let ca = LoadOrientation.alphaCarbon(of: i, in: s)
            else { continue }
            let t = simd_dot(ca, axis)
            all.append(t)
            if motifs[i]?.hasPrefix("CDR-") == true { cdr.append(t) }
        }
        let lo = all.min() ?? 0, hi = all.max() ?? 1
        let mean = cdr.reduce(0, +) / Float(cdr.count)
        // Where the CDRs sit along the molecule, 0 at the Fc end and 1 at
        // the top. An IgG's CDRs are at the tips of both arms.
        let where_ = (mean - lo) / max(hi - lo, 1e-6)
        let upsideDown = "1IGT's CDRs sit \(where_) of the way up the axis"
            + " this returned; in a Y they are at the top, so the antibody"
            + " loads on its side or upside down"
        #expect(where_ > 0.7, "\(upsideDown)")
    }

    /// **AND IT DOES NOT TURN A RECEPTOR TO SUIT ITS Fab.**
    ///
    /// 6XOX is a GPCR complex with a Fab in it, and GAWP annotates that
    /// Fab — the entry's computed family reads `Fv (IMGT) + charge-relay
    /// triad`. Standing that structure on its antibody would be a rule
    /// turning the subject to suit an accessory.
    /// **THE SAME MEASUREMENT ON THE ANTIBODY THAT SHIPS — 2026-12-29.**
    ///
    /// Identical in method to the 1IGT test above, and deliberately not
    /// merged with it: when the built-in changed, the question "does the
    /// Y still stand up" had to be answered for the new entry rather than
    /// inherited from the old one's green test.
    @Test("5DK3's axis puts the CDRs at the top")
    func theNewYStandsUp() throws {
        let s = try Self.read("5dk3")
        let axis = try #require(LoadOrientation.upDirection(s),
                                "5DK3 got no up direction at all")
        var cdr: [Float] = [], all: [Float] = []
        let motifs = s.motifs ?? [:]
        for i in 0..<s.residues.count {
            guard let ca = LoadOrientation.alphaCarbon(of: i, in: s)
            else { continue }
            let t = simd_dot(ca, axis)
            all.append(t)
            if motifs[i]?.hasPrefix("CDR-") == true { cdr.append(t) }
        }
        #expect(!cdr.isEmpty, "5DK3's axis test found no CDRs to place")
        let lo = all.min() ?? 0, hi = all.max() ?? 1
        let mean = cdr.reduce(0, +) / Float(max(cdr.count, 1))
        let where_ = (mean - lo) / max(hi - lo, 1e-6)
        #expect(where_ > 0.7,
                """
                5DK3's CDRs sit \(where_) of the way up the axis this \
                returned; in a Y they are at the top, so pembrolizumab \
                loads on its side or upside down
                """)
    }

    /// **THE GPCR BUILT-IN IS ONLY A GPCR, which is the whole reason it
    /// is 4AMJ and not one of the better-known entries.**
    ///
    /// Marc, 2026-12-29: *"a GPCR with drug bound that is GPCR only?"*
    /// Nearly every crystallised receptor carries a fusion partner spliced
    /// into the chain to make it crystallise, and the entity NAME does not
    /// say so — 2RH1 is listed as "Beta-2 adrenergic receptor" and is 500
    /// residues, because T4 lysozyme is inside that one chain. 4DKL lists
    /// "Endolysin" first and is the same trick. The count is what gives it
    /// away, so the count is what this asserts: a class A receptor is
    /// ~300 residues, and anything approaching 450 has a lysozyme or a
    /// BRIL in it that will draw as a second domain hanging off the
    /// receptor in every figure.
    @Test("the GPCR built-in has no fusion partner in its chain")
    func theReceptorIsAlone() throws {
        let s = try Self.read("4amj")
        var perChain: [Int: Int] = [:]
        for r in s.residues
        where ComponentRef.aminoAcids.contains(r.compID) {
            perChain[r.chainIndex, default: 0] += 1
        }
        let longest = perChain.values.max() ?? 0
        #expect(longest > 250,
                """
                4AMJ's longest polymer chain is \(longest) residues, which \
                is too short to be a seven-transmembrane receptor
                """)
        #expect(longest < 400,
                """
                4AMJ's longest polymer chain is \(longest) residues. A \
                thermostabilised β1AR is about 315; at this length there \
                is a fusion partner in the chain, which draws as a second \
                domain beside the receptor
                """)
    }

    @Test("a GPCR with a Fab bound is not stood up as an antibody")
    func theAccessoryDoesNotWin() throws {
        let s = try Self.read("6xox")
        let claimed = "6XOX is a GPCR complex and the antibody rule claimed"
            + " it, so the receptor would be turned to stand its Fab up"
        #expect(LoadOrientation.fvAxis(s, motifs: s.motifs ?? [:]) == nil,
                "\(claimed)")
    }
}
