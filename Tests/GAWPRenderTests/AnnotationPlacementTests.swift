import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPRender

/// **Annotations are drawn on the molecule, and the rule is testable.**
///
/// `annotate residues 44 to 50 of chain A as the hydrophobic patch` froze an
/// assertion, added a lane to the sequence ribbon, and drew NOTHING in the
/// viewport — the user's own claim about the structure appeared only as a
/// stripe a thousand pixels away from the thing it names.
@Suite("annotations placed on the molecule")
struct AnnotationPlacementTests {

    static func ubiquitin() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    static func camera(_ s: Structure) -> Camera {
        var c = Camera()
        _ = c.frame(on: Array(0..<s.atomCount), in: s)
        return c
    }

    /// ONE LABEL PER ANNOTATION, not one per residue. Seven copies of the
    /// same phrase stacked on each other is the overlapping clutter the whole
    /// v1.2 interface pass exists to remove.
    @Test("a seven-residue annotation is one label")
    func oneLabelPerAnnotation() throws {
        let s = try Self.ubiquitin()
        let placed = ViewportLabels.placeAnnotations(
            [(text: "the hydrophobic patch", residues: Array(43..<50))],
            in: s, camera: Self.camera(s), aspect: 1)
        #expect(placed.count == 1, "placed \(placed.count) labels for one annotation")
        #expect(placed.first?.text == "the hydrophobic patch",
                "text: \(String(describing: placed.first?.text))")
    }

    /// THE ANCHOR IS A RESIDUE, not the mean position. A mean floats off a
    /// curved patch into the solvent in front of it, and a label there names
    /// nothing the reader can see.
    @Test("the anchor is one of the annotated residues")
    func anchorIsAResidue() throws {
        let s = try Self.ubiquitin()
        let group = Array(43..<50)
        let placed = ViewportLabels.placeAnnotations(
            [(text: "patch", residues: group)],
            in: s, camera: Self.camera(s), aspect: 1)
        let anchor = try #require(placed.first?.residue)
        #expect(group.contains(anchor), "anchor \(anchor) is outside \(group)")
    }

    /// It lands INSIDE the viewport for a camera framed on the structure.
    @Test("the label projects into the frame")
    func insideTheFrame() throws {
        let s = try Self.ubiquitin()
        let placed = ViewportLabels.placeAnnotations(
            [(text: "patch", residues: Array(43..<50))],
            in: s, camera: Self.camera(s), aspect: 1)
        let p = try #require(placed.first)
        #expect(p.x > 0 && p.x < 1, "x off screen: \(p.x)")
        #expect(p.y > 0 && p.y < 1, "y off screen: \(p.y)")
    }

    /// An annotation whose residues are all out of range places nothing,
    /// rather than placing an empty pill at the origin.
    @Test("an annotation that resolves to nothing is not drawn")
    func nothingResolved() throws {
        let s = try Self.ubiquitin()
        let placed = ViewportLabels.placeAnnotations(
            [(text: "ghost", residues: [99_999])],
            in: s, camera: Self.camera(s), aspect: 1)
        #expect(placed.isEmpty, "placed a label for an unresolvable annotation")
    }

    /// Two annotations give two labels, nearest last so the nearer one draws
    /// over the farther.
    @Test("two annotations are two labels, sorted by depth")
    func twoAnnotations() throws {
        let s = try Self.ubiquitin()
        let placed = ViewportLabels.placeAnnotations(
            [(text: "patch", residues: Array(43..<50)),
             (text: "C-terminus", residues: [75])],
            in: s, camera: Self.camera(s), aspect: 1)
        #expect(placed.count == 2, "placed \(placed.count)")
        if placed.count == 2 {
            #expect(placed[0].depth >= placed[1].depth,
                    "not sorted far-to-near: \(placed.map(\.depth))")
        }
    }
}

/// **From a FROZEN annotation, which is what the app actually holds.**
///
/// The suite above passes residue indices straight in, which skips
/// `residueIndices(in:)` — the step between what `annotate` records (chain
/// and author number) and what the viewport can project (an index). A test
/// that skips it cannot tell a placement bug from a resolution bug, and the
/// app only ever takes the longer road.
@Suite("a frozen annotation reaches the viewport")
struct FrozenAnnotationPlacementTests {

    @Test("annotate … as … resolves and places")
    func endToEnd() throws {
        let s = try AnnotationPlacementTests.ubiquitin()
        let engine = SelectionEngine(structure: s)
        let object = try #require(
            try? Canon.parse("show residues from 44 to 50 of chain A").object)
        let selection = try #require(try? engine.resolve(object))
        #expect(selection.count > 0, "the selection resolved to nothing")

        let frozen = AssertedAnnotation.freeze(
            selection: selection, text: "the hydrophobic patch",
            in: s, structureID: "1UBQ")
        #expect(!frozen.annotation.residues.isEmpty,
                "the annotation froze no residues")

        // THE STEP THE OTHER SUITE SKIPS.
        let indices = frozen.annotation.residueIndices(in: s)
        #expect(!indices.isEmpty,
                "a frozen annotation resolved back to no residue indices")

        let placed = ViewportLabels.placeAnnotations(
            [(text: frozen.annotation.text, residues: Array(indices))],
            in: s, camera: AnnotationPlacementTests.camera(s), aspect: 1)
        #expect(placed.count == 1,
                "a frozen annotation placed \(placed.count) labels")
        #expect(placed.first?.text == "the hydrophobic patch",
                "text: \(String(describing: placed.first?.text))")
    }
}

/// **Off-screen annotations are not drawn.**
///
/// Seen for real: an annotation placed at y = -0.72, a pill pinned above the
/// top of the viewport naming a residue the reader cannot see. An annotation
/// is a claim ABOUT something visible; parked at the window edge it is a
/// caption with no subject.
@Suite("annotations outside the frame are culled")
struct AnnotationCullingTests {

    @Test("an anchor behind the camera is not placed")
    func behindTheCamera() throws {
        let s = try AnnotationPlacementTests.ubiquitin()
        var cam = AnnotationPlacementTests.camera(s)
        // Aim the camera at a point far from the molecule, so the patch
        // falls well outside the frame.
        cam.target = SIMD3<Float>(10_000, 10_000, 0)
        let placed = ViewportLabels.placeAnnotations(
            [(text: "patch", residues: Array(43..<50))],
            in: s, camera: cam, aspect: 1)
        #expect(placed.isEmpty,
                "an annotation off the far side of the camera was still placed at \(placed.map { ($0.x, $0.y) })")
    }

    /// POSITIVE CONTROL: the same annotation, a camera that can see it.
    @Test("the control is placed, so the cull is not simply deleting everything")
    func controlIsPlaced() throws {
        let s = try AnnotationPlacementTests.ubiquitin()
        let placed = ViewportLabels.placeAnnotations(
            [(text: "patch", residues: Array(43..<50))],
            in: s, camera: AnnotationPlacementTests.camera(s), aspect: 1)
        #expect(placed.count == 1, "the control placed \(placed.count)")
    }
}
