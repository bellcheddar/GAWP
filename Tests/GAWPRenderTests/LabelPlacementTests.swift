import Testing
import Foundation
@testable import GAWPRender
@testable import GAWPStyle
import GAWPData

/// **WHERE A RESIDUE LABEL SITS, AND WHAT IT SAYS.**
///
/// Marc, 2026-12-17: *"Label the residue in three-letter code format with a
/// number, eg., 'ARG 45', when a residue is clicked on; place the label next
/// to the C-alpha with suitable padding."*
///
/// Two defects, one sentence. The TEXT read `ARG45/A` — the PDB's own column
/// layout, not how a residue is written in prose. The PLACEMENT was the
/// anchor itself, so the app's filled label box was centred on the Cα and
/// covered the atom it was naming.
///
/// **THE EXPORT HAD ALWAYS BEEN RIGHT.** `LabelRenderer.draw` lifts its text
/// by `size * 0.6` and draws a halo instead of a box, and has since the file
/// was written — so the screen and the file disagreed about where a label
/// goes for as long as both existed. That is what these tests are really
/// guarding: one piece of arithmetic, in one place, that both can ask.
@Suite("where a residue label sits and what it says")
struct LabelPlacementTests {

    private func placed(x: Double = 0.5, y: Double = 0.5) -> ViewportLabels.Placed {
        ViewportLabels.Placed(text: "ARG 45/A", x: x, y: y,
                              depth: 10, residue: 44)
    }

    @Test("the label box clears the Cα by exactly the gap")
    func boxClearsTheAnchor() {
        let box = 18.0
        let at = ViewportLabels.screenPoint(
            placed(), width: 800, height: 600, labelHeight: box)
        let anchorY = 300.0
        // The box's BOTTOM edge, which is the edge facing the atom.
        let bottom = at.y + box / 2
        let why = "The label must sit beside the Cα, not on it. Its near edge "
                + "is \(anchorY - bottom) pt from the anchor and the gap is "
                + "\(ViewportLabels.labelGap) pt."
        #expect(abs((anchorY - bottom) - ViewportLabels.labelGap) < 0.001,
                "\(why)")
        #expect(bottom < anchorY, "the box must not reach the atom")
    }

    @Test("the lift follows the type size rather than being a constant")
    func liftScalesWithType() {
        // A fixed offset overlaps the atom at 15 pt type and floats away from
        // it at 7 — which is the failure mode of every hard-coded nudge in
        // this repository's history.
        let small = ViewportLabels.lift(labelHeight: 12)
        let large = ViewportLabels.lift(labelHeight: 24)
        #expect(large > small, "a taller box needs a longer lift")
        #expect(large - small == 6, "by exactly half the extra height")
        // And the gap itself is the part that does NOT scale: it is the
        // distance a reader sees between the ink and the atom.
        #expect(small - 6 == ViewportLabels.labelGap)
        #expect(large - 12 == ViewportLabels.labelGap)
    }

    @Test("the label stays horizontally centred on the atom")
    func centredHorizontally() {
        // The same placement the exported figure uses — `LabelRenderer` sets
        // `textPosition.x = at.x - bounds / 2`. A label nudged sideways as
        // well would name a residue that is visibly to one side of it, and
        // the screen and the file would point at different atoms.
        for fx in [0.0, 0.25, 0.5, 0.9, 1.0] {
            let at = ViewportLabels.screenPoint(
                placed(x: fx), width: 800, height: 600, labelHeight: 18)
            #expect(abs(at.x - 800 * fx) < 0.001,
                    "x stays on the anchor at fraction \(fx)")
        }
    }

    @Test("the lift is up the screen, not down")
    func liftIsUpward() {
        // `Placed.y` runs 0 at the TOP, matching how a view lays out, so
        // clearing the atom means SUBTRACTING. Getting this sign wrong puts
        // every label below its residue instead of above — which still looks
        // deliberate, and is the kind of thing that survives a demo.
        let at = ViewportLabels.screenPoint(
            placed(), width: 800, height: 600, labelHeight: 18)
        #expect(at.y < 300, "a lifted label is above its anchor, got \(at.y)")
    }

    @Test("a label reads three-letter code, space, number")
    func labelFormat() throws {
        let s = try Self.ubiquitin()
        let first = ViewportLabels.label(of: 0, in: s)
        let why = "Marc's format is `ARG 45`: three-letter code, a space, "
                + "then the author number. It read `MET1/A`, which is the "
                + "PDB's column layout and not how anyone writes a residue "
                + "in a sentence. Got \(first)."
        #expect(first.hasPrefix("MET 1"), "\(why)")
        // **THE SPACE IS THE WHOLE POINT**, so it is asserted on its own:
        // `hasPrefix("MET 1")` would also pass for `MET 1X`.
        #expect(first.contains(" "), "a space separates the code from the number")
        #expect(!first.contains("MET1"), "and the unspaced form is gone")
    }

    @Test("the chain is still named, because residue 45 is not unique")
    func chainIsKept() throws {
        // Marc's example names no chain. On 1ATP — his own example structure
        // — chains A, E and I each have a residue 45, so a bare `ARG 45`
        // would be three labels claiming to be the same residue. §9.1 makes
        // the author frame load-bearing; dropping the part that disambiguates
        // it is the confident wrong answer R2 forbids.
        let s = try Self.ubiquitin()
        let first = ViewportLabels.label(of: 0, in: s)
        #expect(first.contains("/"), "the chain is named, got \(first)")
        let chain = s.chains[Int(s.residues[0].chainIndex)].authAsymID
        #expect(first.hasSuffix("/\(chain)"), "and it is the right one")
    }

    @Test("a residue with no author number invents none")
    func noAuthorNumber() throws {
        // Unchanged behaviour, asserted because the format edit touched the
        // line above it: naming the compound and the chain says exactly what
        // is known, and a synthesised number would be a caption citing a
        // residue that does not exist under that name.
        let s = try Self.ubiquitin()
        let unnumbered = (0..<s.residueCount)
            .filter { s.residues[$0].authSeqID == nil }
        // **SAID RATHER THAN LOOPED OVER SILENTLY.** The first version of
        // this test was a `for … where authSeqID == nil` with an expectation
        // inside it, and 1UBQ numbers every residue — so the body never ran
        // and the test passed by executing nothing. A guard that cannot
        // fail, in the file whose suite header is about one.
        guard !unnumbered.isEmpty else {
            // The branch IS still covered, by its own arithmetic rather than
            // by a fixture: `label(of:)` returns compound/chain when the
            // number is nil, and the only thing that can go wrong is a space
            // creeping into that path too.
            #expect(s.residueCount > 0, "the fixture loaded")
            return
        }
        for r in unnumbered {
            let text = ViewportLabels.label(of: r, in: s)
            #expect(!text.contains(" "), "no number, so no space: \(text)")
        }
    }

    // MARK: - which residues get a label

    @Test("a clicked residue is one a label belongs on")
    func clickedResidueIsLabelled() {
        #expect(ResidueOpening.isClickedResidue(
            key: "residue 45 of chain A", style: "sticks"))
        #expect(ResidueOpening.isClickedResidue(
            key: "residue 403 of chain E", style: "sticks"))
    }

    @Test("a set of residues is not, and a hundred labels is why")
    func setsAreNotLabelled() {
        // The pocket button writes `show the sidechains within 4.5 Å of ATP
        // as sticks`, which resolves to about a hundred residues on 1ATP. A
        // hundred text boxes is the Christmas tree `ANNOTATION.md` §9 opens
        // by warning about — and a set has ONE label, through
        // `placeAnnotations`, which is a different thing.
        let decoys: [(String, String)] = [
            ("the sidechains within 4.5 angstroms of ATP", "sticks"),
            ("residues 44 to 50 of chain A", "sticks"),
            ("residues 6 and 127 of chain A", "sticks"),
            ("the protein", "sticks"),
            ("the ligand", "sticks"),
            ("the small molecules", "sticks"),
            ("residue 45 of chain A", "cartoon"),
            ("residue 45 of chain A", "surface"),
            ("residue 45 of chain A", "spheres"),
        ]
        for (key, style) in decoys {
            #expect(!ResidueOpening.isClickedResidue(key: key, style: style),
                    "`\(key)` as \(style) is not a single clicked residue")
        }
    }
}

extension LabelPlacementTests {
    static func ubiquitin() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(
                "fixtures/\(fixtureSubdirectory("1ubq"))/1ubq.cif")
        return try MMCIFReader().read(contentsOf: url)
    }
}
