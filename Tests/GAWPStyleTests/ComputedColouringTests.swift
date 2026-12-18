import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData
@testable import GAWPStyle

/// **TWO OF THE FOUR COLOURINGS MARC ORDERED ON 2026-12-18**, and the two
/// words that left the vocabulary the same day.
///
/// `depth` and `flexibility` both parsed before today, both wrote themselves
/// into a figure's script, and both then answered *"NOT DRAWN in v1 — is not
/// a colouring GAWP knows"*. The ruling was `build-four-drop-two`.
///
/// **THE TESTS THAT MATTER HERE ARE THE POSITIVE CONTROLS**, not the
/// not-nil ones. A depth function that returned the atom index would be
/// non-nil, have a range, and ramp beautifully; what it would not do is
/// agree with an independent measure of burial. So depth is checked against
/// SASA — computed by a different algorithm, over a different quantity —
/// and flexibility against the B-factor column, which is what it claims to
/// predict. Either check fails if the function is returning a plausible
/// number for the wrong reason.
@Suite("depth and flexibility, and the two words that went")
struct ComputedColouringTests {

    private func cif(_ name: String) throws -> Structure {
        try StructureFile.read(contentsOf: URL(fileURLWithPath:
            FileManager.default.currentDirectoryPath + "/fixtures/cif/" + name))
    }

    private func pearson(_ a: [Float], _ b: [Float]) -> Float {
        let n = min(a.count, b.count)
        guard n > 2 else { return 0 }
        let ma = a.prefix(n).reduce(0, +) / Float(n)
        let mb = b.prefix(n).reduce(0, +) / Float(n)
        var sab: Float = 0, saa: Float = 0, sbb: Float = 0
        for i in 0..<n {
            let da = a[i] - ma, db = b[i] - mb
            sab += da * db; saa += da * da; sbb += db * db
        }
        guard saa > 0, sbb > 0 else { return 0 }
        return sab / (saa * sbb).squareRoot()
    }

    /// **DEPTH AGREES WITH AN INDEPENDENT MEASURE OF BURIAL.**
    ///
    /// Shrake–Rupley rolls a probe over the surface; this walks distances to
    /// the exposed shell. They are different computations of different
    /// quantities, so agreement between them is evidence and not arithmetic.
    @Test("the deepest atoms are the ones SASA calls buried")
    func depthAgreesWithSASA() throws {
        let s = try cif("1ubq.cif")
        let depth = try #require(BurialDepth.perAtom(s),
                                 "depth returned nil for ubiquitin")
        try #require(depth.count == s.atomCount,
                     "depth has \(depth.count) values for \(s.atomCount) atoms")
        let hi = depth.max() ?? 0
        #expect(hi > 2 && hi < 20,
                "ubiquitin's deepest atom is \(hi) Å from the surface, which is not a protein-sized number")

        // The deepest tenth, against SASA's own verdict on their residues.
        let sasa = ShrakeRupley.compute(s)
        let order = (0..<s.atomCount).sorted { depth[$0] > depth[$1] }
        let deepest = order.prefix(max(10, s.atomCount / 10))
        var buried = 0, judged = 0
        for a in deepest {
            let r = Int(s.atoms.residueIndex[a])
            guard let verdict = sasa.isBuried(residue: r) else { continue }
            judged += 1
            if verdict { buried += 1 }
        }
        try #require(judged > 0,
                     "SASA would not judge any of the deepest atoms' residues: this asserted NOTHING")
        let fraction = Double(buried) / Double(judged)
        #expect(fraction > 0.8,
                "only \(buried) of \(judged) of the deepest atoms are in residues SASA calls buried")
    }

    /// An exposed atom is at the surface by definition, and that definition
    /// is worth pinning: get the shell threshold wrong and every surface
    /// residue reads as a few ångströms deep.
    @Test("an exposed atom has zero depth")
    func surfaceIsZero() throws {
        let s = try cif("1ubq.cif")
        let depth = try #require(BurialDepth.perAtom(s), "depth returned nil")
        let sasa = ShrakeRupley.compute(s)
        let exposed = (0..<s.atomCount).filter {
            sasa.perAtom[$0] > BurialDepth.exposedAbove
        }
        try #require(!exposed.isEmpty, "no atom of ubiquitin is exposed")
        #expect(exposed.allSatisfy { depth[$0] == 0 },
                "\(exposed.filter { depth[$0] != 0 }.count) exposed atom(s) were given a non-zero depth")
    }

    /// **FLEXIBILITY PREDICTS WHAT IT CLAIMS TO PREDICT.**
    ///
    /// The docstring says contact number correlates with crystallographic
    /// B-factor. This is that sentence, measured, on a 1.8 Å structure whose
    /// B-factors are real.
    @Test("flexibility correlates with the B-factor column")
    func flexibilityPredictsBFactor() throws {
        let s = try cif("1ubq.cif")
        let flex = try #require(Flexibility.perAtom(s),
                                "flexibility returned nil for ubiquitin")
        let r = pearson(flex, s.atoms.bFactor)
        #expect(r > 0.3,
                "flexibility correlates with B-factor at r = \(r), which is not the agreement the method claims")
    }

    /// **UBIQUITIN'S TAIL IS THE CLASSIC FLEXIBLE PIECE** — the last four
    /// residues are what conjugates to a substrate, and they are the most
    /// mobile part of every ubiquitin structure ever solved.
    @Test("the C-terminal tail scores more flexible than the core")
    func theTail() throws {
        let s = try cif("1ubq.cif")
        let flex = try #require(Flexibility.perAtom(s), "flexibility returned nil")
        var tail: [Float] = [], rest: [Float] = []
        for a in 0..<s.atomCount {
            let r = s.residue(ofAtom: a)
            guard let seq = r.authSeqID else { continue }
            if seq >= 73 { tail.append(flex[a]) } else { rest.append(flex[a]) }
        }
        try #require(!tail.isEmpty && !rest.isEmpty,
                     "1UBQ should have residues on both sides of 73; tail=\(tail.count) rest=\(rest.count)")
        let mt = tail.reduce(0, +) / Float(tail.count)
        let mr = rest.reduce(0, +) / Float(rest.count)
        #expect(mt > mr,
                "the tail scores \(mt) and the rest scores \(mr) — the prediction has the sign backwards")
    }

    /// **BOTH DRAW, AND THE KEY STATES THE FIGURE'S OWN RANGE.**
    ///
    /// A legend built from a declared domain while the figure auto-scales is
    /// a legend lying about its own figure, which `effectiveRange`'s header
    /// says in so many words. Both halves are checked here because the
    /// colouring and the key were added in the same edit for exactly that
    /// reason.
    @Test("depth and flexibility both ramp and both name a range")
    func theyDraw() throws {
        let s = try cif("1ubq.cif")
        for property in ["depth", "flexibility"] {
            let idx = try #require(ColourScheme.indices(for: property, in: s),
                                   "`colour by \(property)` drew nothing")
            #expect(Set(idx).count > 4,
                    "`by \(property)` gave \(Set(idx).count) distinct slots over \(s.atomCount) atoms, which is not a ramp")
            let range = try #require(
                ColourScheme.effectiveRange(for: property, in: s, range: nil),
                "`by \(property)` has no range for its key to state")
            #expect(range.upperBound > range.lowerBound,
                    "`by \(property)`'s key range is \(range), which has no span")
            #expect(ColourScheme.supported.contains(property),
                    "`\(property)` draws and is missing from `supported`")
            #expect(ColourProperty.names.contains(property),
                    "`\(property)` draws and is missing from the list a refusal prints")
        }
    }

    /// **THE KEY AND THE PICTURE MUST AGREE ABOUT THE SCALE, 2026-12-18.**
    ///
    /// This test exists because a negative control came back GREEN. Reverting
    /// `Flexibility.perAtom` to the raw contact number — the defect that made
    /// a 1UBQ figure read `range 0–26` — broke nothing: `theyDraw` still saw
    /// nine slots and a spanning range, because `indices` and
    /// `effectiveRange` both auto-scale to whatever the data happens to be.
    /// So the guard I thought covered the normalisation covered the DOMAIN
    /// fix that shipped in the same edit, and the normalisation had no guard
    /// at all.
    ///
    /// The invariant that was actually missing: a property whose ramp
    /// declares a domain has TWO sources for its scale — the domain, which
    /// `legend()` draws, and the data span, which `effectiveRange` reports
    /// into the caption. A figure whose key says 0–1 over a picture spanning
    /// 0–26 is a key that lies, and nothing in the suite compared them.
    @Test("a declared domain and the auto range agree")
    func theKeyAgreesWithThePicture() throws {
        let s = try cif("1ubq.cif")
        for property in ["depth", "flexibility", "b-factor"] {
            guard let ramp = Ramps.default(for: property),
                  let domain = ramp.domain else { continue }
            let auto = try #require(
                ColourScheme.effectiveRange(for: property, in: s, range: nil),
                "`by \(property)` has no range for its key to state")
            // The data need not fill the domain — a small protein is not
            // 15 Å deep anywhere — but it must not LEAVE it, or the key is
            // describing a different figure.
            #expect(auto.lowerBound >= domain.min - 1e-3
                    && auto.upperBound <= domain.max + 1e-3,
                    "`by \(property)` spans \(auto) while its key is drawn over \(domain.min)…\(domain.max): the legend and the caption describe different figures")
        }
    }

    /// **FLEXIBILITY HAS ITS OWN KEY, which is the defect this would
    /// otherwise have shipped with.** `Ramps.default(for: "flexibility")`
    /// returned the RMSF ramp before today — titled RMSF, measured in
    /// ångströms — and the day flexibility started drawing, that key would
    /// have claimed an ensemble measurement over a single structure.
    @Test("the flexibility key does not claim to be RMSF")
    func itsOwnKey() throws {
        let ramp = try #require(Ramps.default(for: "flexibility"),
                                "flexibility draws and names no ramp")
        #expect(ramp.name != Ramps.rmsf.name,
                "the flexibility key is titled `\(ramp.name)`, which is the RMSF ramp")
        #expect(ramp.units == nil,
                "flexibility is a unitless prediction and its key states units of \(ramp.units ?? "")")
        let depth = try #require(Ramps.default(for: "depth"),
                                 "depth draws and names no ramp")
        #expect(depth.units == "Å",
                "depth is a distance and its key states units of \(depth.units ?? "none")")
    }

    /// **THE PROMISE THAT WAS WITHDRAWN.** ipTM and pTM are whole-model
    /// scores, so no per-atom colouring of them exists to build; the ruling
    /// took them out of the list the grammar advertises rather than
    /// inventing a flat fill.
    @Test("ipTM and pTM are no longer advertised as colourings")
    func theTwoThatWent() {
        let advertised = GrammarVocabulary.properties.map { $0.lowercased() }
        #expect(!advertised.contains("iptm"),
                "ipTM is still advertised among \(advertised.count) properties")
        #expect(!advertised.contains("ptm"),
                "pTM is still advertised among \(advertised.count) properties")
        // And they were not quietly replaced by nothing: the four that CAN
        // be built are still named.
        for kept in ["depth", "rscc", "rmsd", "flexibility"] {
            #expect(advertised.contains(kept),
                    "`\(kept)` should still be a property the grammar takes, and \(advertised) does not list it")
        }
    }
}
