import Testing
import Foundation
import simd
@testable import GAWPData

/// **A DOUBLE HELIX STANDS ON ITS OWN AXIS.**
///
/// Marc, 2026-12-23: *"The built-in 1bna structure should be vertically
/// aligned with the DNA helical axis … do this when loading all
/// DNA-containing structures"*.
@Suite("which way up a duplex loads")
struct NucleicOrientationTests {

    static func read(_ id: String) throws -> Structure {
        let url = URL(fileURLWithPath: "fixtures/cif/\(id).cif")
        return try MMCIFReader().read(try Data(contentsOf: url), id: id)
    }

    /// **THE AXIS IS THE ONE THE PHOSPHATES ARE STRUNG ALONG.**
    ///
    /// Measured against the two directions perpendicular to it rather than
    /// against a remembered number, because the first version of this test
    /// asserted "every phosphate within 12 Å" and failed at 12.93 — and
    /// 12.93 was the RIGHT axis. The Dickerson dodecamer is bent, and its
    /// two 5' residues carry no P at all, so the real spread about the real
    /// axis is wider than a textbook 9 Å radius suggests. An absolute
    /// threshold there was my guess about B-DNA, not a fact about 1BNA, and
    /// relaxing it to fit would have left a number that measured nothing.
    ///
    /// What is a fact about 1BNA, and about every duplex: it is far longer
    /// along its helix than across it, and the phosphates hug that line
    /// more closely than any other. Both comparisons fail outright if the
    /// axis returned is one of the other two.
    @Test("1BNA's axis is the long one, and the phosphates hug it")
    func theAxisIsTheHelix() throws {
        let s = try Self.read("1bna")
        let axis = try #require(LoadOrientation.nucleicAxis(s))
        var p: [SIMD3<Float>] = []
        for i in 0..<s.residues.count
        where LoadOrientation.isNucleotide(s.residues[i], in: s) {
            if let at = LoadOrientation.atom(named: "P", of: i, in: s) {
                p.append(at)
            }
        }
        // 24 nucleotides, two of them 5'-terminal and so without a P.
        let enough = "1BNA is a 12-mer duplex and only \(p.count) phosphates"
            + " were found, so the axis was measured on the wrong atoms"
        #expect(p.count >= 20, "\(enough)")
        var centroid = SIMD3<Float>()
        for q in p { centroid += q }
        centroid /= Float(p.count)
        func worst(_ u: SIMD3<Float>) -> Float {
            var w: Float = 0
            for q in p {
                let d = q - centroid
                w = max(w, simd_length(d - u * simd_dot(d, u)))
            }
            return w
        }
        func spread(_ u: SIMD3<Float>) -> Float {
            var lo = Float.infinity, hi = -Float.infinity
            for q in p {
                let t = simd_dot(q - centroid, u)
                lo = min(lo, t); hi = max(hi, t)
            }
            return hi - lo
        }
        var e1 = simd_cross(axis, SIMD3<Float>(0, 0, 1))
        if simd_length(e1) < 0.1 {
            e1 = simd_cross(axis, SIMD3<Float>(0, 1, 0))
        }
        e1 = simd_normalize(e1)
        let e2 = simd_normalize(simd_cross(axis, e1))
        // 12 base pairs at 3.4 Å of rise is 37 Å of helix against 20 Å of
        // B-DNA diameter, and that is what these measure: 37.1, 19.7, 21.5.
        let flat = "1BNA measures \(spread(axis)) Å along the axis returned"
            + " and \(spread(e1))/\(spread(e2)) Å across it. A 12-mer duplex"
            + " is 37 Å long and 20 Å wide, so this axis is not the helix"
        #expect(spread(axis) > 1.5 * max(spread(e1), spread(e2)), "\(flat)")
        // 12.9 Å against 20.6 and 20.2: the phosphates wind about THIS line
        // and not about either of the others.
        let loose = "the furthest phosphate is \(worst(axis)) Å off the axis"
            + " returned but only \(worst(e1))/\(worst(e2)) Å off the two"
            + " perpendicular to it, so the helix winds about one of those"
        #expect(worst(axis) < 0.8 * min(worst(e1), worst(e2)), "\(loose)")
    }

    /// **AND THE SIGN IS STABLE**, which is what stops the dodecamer
    /// loading one way up on one run and the other way on the next. An
    /// eigenvector's sign is arbitrary; the first strand read 5' to 3' is
    /// not.
    @Test("the same duplex points the same way every time")
    func theSignIsStable() throws {
        let s = try Self.read("1bna")
        let first = try #require(LoadOrientation.nucleicAxis(s))
        for _ in 0..<5 {
            let again = try #require(LoadOrientation.nucleicAxis(s))
            let flipped = "the axis flipped between two runs on the same"
                + " structure, so the duplex loads upside down at random"
            #expect(simd_dot(first, again) > 0.999, "\(flipped)")
        }
    }

    /// **AND IT KEEPS ITS HANDS OFF EVERYTHING ELSE.** The rule runs ahead
    /// of the motif guard, so a protein that it wrongly claimed would be
    /// turned by a measurement instead of by its annotation — which is the
    /// failure the file's own opening paragraph forbids.
    @Test("a protein is left to its annotation")
    func proteinsAreUntouched() throws {
        for id in ["1atp", "1crn", "1ubq"] {
            let s = try Self.read(id)
            let claimed = "\(id) has no nucleic acid and the duplex rule"
                + " returned an axis for it, so it would be turned by a"
                + " measurement no annotation supports"
            #expect(LoadOrientation.nucleicAxis(s) == nil, "\(claimed)")
        }
    }

    /// **THE WHOLE POINT, AT THE LEVEL THE LOADER USES.** The two tests
    /// above exercise `nucleicAxis` directly; this one asks the question
    /// the app asks, and would have failed before today because
    /// `upDirection` returned nil on an empty motif table before reaching
    /// any of it.
    @Test("the loader itself now has an opinion about 1BNA")
    func theLoaderAsksAndGetsAnAnswer() throws {
        let s = try Self.read("1bna")
        let none = "the loader still has no opinion about which way up the"
            + " Dickerson dodecamer goes, which is the report itself"
        #expect(LoadOrientation.upDirection(s) != nil, "\(none)")
    }
}
