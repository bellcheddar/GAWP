import Testing
import Foundation
import simd
@testable import GAWPRender
@testable import GAWPData

/// WHERE A LABEL GOES ON SCREEN.
///
/// `label residues 42 to 45 with their names` worked — in a PDF export, which
/// reported "4 of 4 residues named · all labels legible". The **live viewport
/// drew none of them**, so the one surface where a user judges whether a label
/// sits in the right place was the one surface that did not show it. The only
/// way to find out was to export the file and open it.
@Suite("A label lands where its residue is")
struct ViewportLabelTests {

    static func ubiquitin() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// A camera framing the whole molecule, as the app does on load.
    static func camera(for s: Structure) -> Camera {
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for i in 0..<s.atomCount {
            let p = SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
            lo = simd_min(lo, p); hi = simd_max(hi, p)
        }
        let centre = (lo + hi) / 2
        var c = Camera()
        c.frame(centre: centre, radius: simd_length(hi - lo) / 2,
                padding: 0.05)
        return c
    }

    /// Every labelled residue in view gets a placement inside the viewport.
    @Test("a framed structure puts its labels on screen")
    func labelsLandOnScreen() throws {
        let s = try Self.ubiquitin()
        let placed = ViewportLabels.place(residues: Array(20..<24), in: s,
                                          camera: Self.camera(for: s),
                                          aspect: 1.4)
        #expect(placed.count == 4, "placed \(placed.count) of 4")
        for p in placed {
            #expect(p.x >= 0 && p.x <= 1, "\(p.text) at x \(p.x)")
            #expect(p.y >= 0 && p.y <= 1, "\(p.text) at y \(p.y)")
            #expect(p.depth > 0, "\(p.text) is behind the camera")
        }
    }

    /// NEAREST LAST, so a nearer label draws over one further away.
    ///
    /// The opposite order puts a buried residue's label on top of the one in
    /// front of it, which reads as the wrong residue being named — a wrong
    /// answer that looks exactly like a right one.
    @Test("labels are ordered far to near")
    func farToNear() throws {
        let s = try Self.ubiquitin()
        let placed = ViewportLabels.place(residues: Array(0..<40), in: s,
                                          camera: Self.camera(for: s),
                                          aspect: 1.4)
        #expect(placed.count > 10, "only \(placed.count) placed")
        let depths = placed.map(\.depth)
        #expect(depths == depths.sorted(by: >),
                "labels are not ordered far to near")
    }

    /// A RESIDUE BEHIND THE CAMERA IS DROPPED, not mirrored onto the screen.
    ///
    /// `clip.w <= 0` projects to a point on the opposite side, so keeping it
    /// puts a label somewhere the residue visibly is not. A confident wrong
    /// answer is worse than a missing one.
    @Test("nothing behind the camera is placed")
    func behindIsDropped() throws {
        let s = try Self.ubiquitin()
        // Framed on a point far from the molecule, so the whole structure
        // falls behind the eye rather than in front of it.
        var c = Camera()
        c.frame(centre: SIMD3<Float>(0, 0, 5000), radius: 1, padding: 0.05)
        let placed = ViewportLabels.place(residues: Array(0..<76), in: s,
                                          camera: c, aspect: 1.4)
        for p in placed {
            #expect(p.depth > 0,
                    "\(p.text) placed at depth \(p.depth), behind the eye")
        }
    }

    /// AUTHOR NUMBERING, and it says so when there is none.
    ///
    /// §9.1 makes the frame load-bearing. A label is the one place a figure
    /// states a residue identity in words, so a label-sequence number put
    /// where a reader expects an author one is a caption citing the wrong
    /// residue, silently.
    @Test("a label names the residue under author numbering")
    func authorNumbering() throws {
        let s = try Self.ubiquitin()
        // 1UBQ is numbered 1…76 by the author, so residue index 0 is 1.
        let first = ViewportLabels.label(of: 0, in: s)
        #expect(first.contains("1/"), "first residue labelled \(first)")
        #expect(first.hasPrefix("MET"), "1UBQ starts at MET, got \(first)")
    }

    /// The anchor is the Cα, which is where the cartoon runs.
    ///
    /// A label anchored to the centroid of a long sidechain floats off the
    /// ribbon it is naming — visibly, for LYS and ARG.
    @Test("a label is anchored to the Cα, not the residue centroid")
    func anchoredAtCA() throws {
        let s = try Self.ubiquitin()
        let caID = s.atomNames.firstIndex(of: "CA").map { Int32($0) }
        #expect(caID != nil, "the fixture has no CA atoms at all")
        // Find a long sidechain, where the two anchors differ most.
        guard let lys = (0..<s.residueCount).first(where: {
            s.residues[$0].compID == "LYS"
        }) else {
            Issue.record("no lysine in the fixture")
            return
        }
        let anchor = ViewportLabels.anchor(of: lys, in: s, caID: caID)
        #expect(anchor != nil)
        // The Cα itself, to the float.
        var ca: SIMD3<Float>?
        for i in s.residues[lys].atoms where s.atoms.nameID[i] == caID {
            ca = SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
        }
        #expect(ca != nil, "the lysine has no CA")
        if let a = anchor, let c = ca {
            #expect(simd_length(a - c) < 1e-4,
                    "anchored \(simd_length(a - c)) Å from the Cα")
        }
    }
}
