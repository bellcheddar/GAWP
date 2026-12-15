import Testing
import Foundation
import simd
@testable import GAWPRender
@testable import GAWPData

/// **THE `M` DISC AND THE ION'S OWN LABEL MUST AGREE.**
///
/// Marc, 2026-12-14: *"the metal label on K 403 on the built in example for
/// 1BL8 is displaced and not on the metal"*. The label was right; the site
/// marker was the one that had wandered.
@Suite("a site with a subject is marked on its subject")
struct SubjectAnchorTests {

    static func kcsa() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1bl8.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    static func camera(_ s: Structure) -> Camera {
        var c = Camera()
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = -lo
        for i in 0..<s.atomCount {
            let p = SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
            lo = simd_min(lo, p); hi = simd_max(hi, p)
        }
        c.frame(centre: (lo + hi) / 2, radius: simd_length(hi - lo) / 2)
        return c
    }

    @Test("every metal site's mark lands on its own metal")
    func metalMarks() throws {
        let s = try Self.kcsa()
        let sites = DerivedAnnotations.metalSites(in: s)
        let none = "1BL8 has three potassium sites and the fixture "
            + "produced none, so this test measures nothing"
        #expect(!sites.isEmpty, "\(none)")
        let cam = Self.camera(s)
        for site in sites {
            guard let metal = site.residues.first else { continue }
            let mark = ViewportLabels.placeAnnotations(
                [(text: "0", residues: site.residues,
                  anchor: site.subject == nil ? nil : metal)],
                in: s, camera: cam, aspect: 1.6)
            let own = ViewportLabels.place(
                residues: [metal], in: s, camera: cam, aspect: 1.6)
            guard let m = mark.first, let o = own.first else {
                Issue.record("\(site.label) placed nothing"); continue
            }
            let dx = m.x - o.x, dy = m.y - o.y
            let off = (dx * dx + dy * dy).squareRoot()
            let why = "\(site.label)'s mark is \(String(format: "%.3f", off))"
                + " of the viewport from the metal it names — the ion's own"
                + " label is drawn at the metal, so any gap is the two"
                + " surfaces disagreeing about where the site is"
            #expect(off < 0.002, "\(why)")
        }
    }

    /// **AND THE OLD RULE REALLY DID MISS.** Without this, the test above
    /// could pass because the centroid happened to land on the metal all
    /// along, and the fix would be measuring nothing. The nearest-the-mean
    /// rule is still reachable by passing no anchor, so the gap it leaves
    /// can be stated as a number.
    @Test("the centroid rule puts the mark off the metal")
    func centroidMisses() throws {
        let s = try Self.kcsa()
        let cam = Self.camera(s)
        var worst = 0.0
        for site in DerivedAnnotations.metalSites(in: s) {
            guard let metal = site.residues.first else { continue }
            let old = ViewportLabels.placeAnnotations(
                [(text: "0", residues: site.residues)],
                in: s, camera: cam, aspect: 1.6)
            let own = ViewportLabels.place(
                residues: [metal], in: s, camera: cam, aspect: 1.6)
            guard let a = old.first, let b = own.first else { continue }
            let dx = a.x - b.x, dy = a.y - b.y
            worst = max(worst, (dx * dx + dy * dy).squareRoot())
        }
        let why = "the nearest-the-mean rule put every 1BL8 metal mark "
            + "within \(String(format: "%.4f", worst)) of its own metal, "
            + "so there was nothing for the subject anchor to fix and the "
            + "test above proves nothing"
        #expect(worst > 0.01, "\(why)")
    }

    /// **THE CONTROL.** Anchoring everything on `residues[0]` would pass
    /// the test above and break every site that has no single subject. A
    /// patch of residues must still be marked at its middle, not at
    /// whichever residue happens to be listed first.
    @Test("a subjectless group is still marked at its middle")
    func patchKeepsCentroid() throws {
        let s = try Self.kcsa()
        let cam = Self.camera(s)
        let run = Array(20..<40)
        let placed = ViewportLabels.placeAnnotations(
            [(text: "0", residues: run)],
            in: s, camera: cam, aspect: 1.6)
        let first = ViewportLabels.place(
            residues: [run[0]], in: s, camera: cam, aspect: 1.6)
        guard let p = placed.first, let f = first.first else {
            Issue.record("nothing placed"); return
        }
        let dx = p.x - f.x, dy = p.y - f.y
        let off = (dx * dx + dy * dy).squareRoot()
        let why = "a twenty-residue run was marked on its FIRST residue "
            + "(\(String(format: "%.4f", off)) away), which means the "
            + "subject rule leaked into groups that have no subject"
        #expect(off > 0.002, "\(why)")
    }
}
