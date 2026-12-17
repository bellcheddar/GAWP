// SiteOverlayTests.swift — what the file says about itself, on the file.
import Testing
import Foundation
import simd
@testable import GAWPRender
import GAWPData
import GAWPGrammar

/// **THE GAP MARC FOUND TWICE.**
///
/// First: *"add more onscreen annotations for motifs and annotated residues
/// automatically when a structure loaded, all annotations should be
/// interactive with the structure"*. That was built — into the margin's
/// "what is here" list and the sequence panel's sites row, both of which
/// are BESIDE the figure.
///
/// Then, five days later: *"the annotation wiring … I am still not seeing
/// these on the structure itself"*. He was right, and the gap was one
/// argument wide. `DerivedAnnotations.all` ran on every load and its result
/// reached two panels and no overlay; the overlay that looks like it should
/// have drawn them draws `AssertedAnnotation`, which is layer ④ — the
/// user's own claims — and is a different type entirely.
///
/// **WHAT THIS TESTS IS THE JOIN**, because that is what was missing. The
/// placer is tested elsewhere and the derivation is tested elsewhere; what
/// nothing asserted was that the output of one is accepted by the other,
/// which is the shape of every "built but not wired" defect in this project.
@Suite("derived sites can be placed on the figure")
struct SiteOverlayTests {

    static func structure(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif")
        return try StructureFile.read(contentsOf: url)
    }

    /// A camera framing the whole structure, as the app's does on load.
    static func camera(for s: Structure) -> Camera {
        var c = Camera(target: .zero, distance: 50)
        var points: [SIMD4<Float>] = []
        for i in 0..<s.atomCount {
            points.append(SIMD4(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i], 1.8))
        }
        c.orient(points.map { SIMD3($0.x, $0.y, $0.z) })
        c.frame(points: points, aspect: 4.0 / 3.0)
        return c
    }

    /// **A STRUCTURE WITH SITES PRODUCES MARKERS THAT LAND ON SCREEN.**
    ///
    /// 1ATP is the kinase–ATP complex: it has a ligand site, metal sites and
    /// chain breaks, which is three of the six kinds at once. If the derived
    /// annotations carried residue identifiers the placer could not use —
    /// author numbers rather than indices, say — this is where it shows,
    /// and nothing anywhere else would notice.
    @Test("a structure with sites places markers inside the viewport")
    func placesMarkers() throws {
        let s = try Self.structure("1atp")
        let sites = DerivedAnnotations.all(in: s)
        #expect(!sites.isEmpty, "1ATP derives no annotations at all")
        let groups = sites.enumerated().map {
            (text: String($0.offset), residues: $0.element.residues)
        }
        let placed = ViewportLabels.placeAnnotations(
            groups, in: s, camera: Self.camera(for: s), aspect: 4.0 / 3.0)
        #expect(!placed.isEmpty,
                "\(sites.count) derived sites and not one of them could be placed on screen; the overlay would draw nothing on a structure whose panels list its sites")
        // Everything placed is on screen. `placeAnnotations` drops what is
        // not, so a placed marker outside the frame would mean the filter
        // had stopped working and pills would pin to the window edge.
        for p in placed {
            #expect(p.x > -0.05 && p.x < 1.05 && p.y > -0.05 && p.y < 1.05,
                    "a marker was placed at \(p.x), \(p.y), outside the viewport")
        }
    }

    /// **AND EVERY MARKER CAN SAY WHAT IT SELECTS**, or it is inert rather
    /// than wrong. A marker that writes a phrase meaning something else is
    /// worse than one that does nothing, which is why `phrase(in:)` returns
    /// nil across chains instead of guessing.
    @Test("a placeable site either has a sentence or is inert")
    func everyMarkerIsHonest() throws {
        for name in ["1atp", "1crn", "1hho"] {
            let s = try Self.structure(name)
            for site in DerivedAnnotations.all(in: s) {
                guard let phrase = site.phrase(in: s) else { continue }
                // The sentence it would submit must parse and resolve.
                let line = "select \(phrase)"
                guard let st = try? Canon.parse(line) else {
                    Issue.record("\(name): `\(line)` does not parse")
                    continue
                }
                guard let object = st.object,
                      let sel = try? SelectionEngine(structure: s)
                        .resolve(object) else {
                    Issue.record("\(name): `\(line)` resolves to nothing")
                    continue
                }
                #expect(sel.count > 0,
                        "\(name): clicking \(site.label) would select no atoms")
            }
        }
    }

    /// A structure with no sites draws no markers, rather than an empty
    /// layer that still costs a projection every frame.
    @Test("a structure with nothing to say draws nothing")
    func quietWhenEmpty() throws {
        let s = try Self.structure("1ubq")
        let sites = DerivedAnnotations.all(in: s)
        // Ubiquitin has no disulphides, no metals and no ligand. If this
        // ever starts deriving a dozen, the viewport gains a dozen markers
        // and someone should have decided that on purpose.
        #expect(sites.count < 5,
                "1UBQ now derives \(sites.count) annotations: \(sites.map(\.label))")
    }
}
