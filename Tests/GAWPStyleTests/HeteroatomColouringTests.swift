import Testing
import Foundation
import GAWPGrammar
import GAWPData
@testable import GAWPStyle

/// **`colour by heteroatom`** — Marc's ruling of 2026-12-18, after the
/// property slot closed and the coverage report named `color by heteroatom`
/// as the one sentence that moved from understood to refused.
///
/// It had been PARSING and colouring nothing, so it was being counted as
/// understood while the figure ignored it. Rather than leave it refused, it
/// became a colouring — which is what both viewers it comes from already
/// mean by the words.
@Suite("Colouring by heteroatom")
struct HeteroatomColouringTests {

    static func ubiquitin() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// **IT IS THE ELEMENT COLOURS, so the indices must BE the element
    /// indices.** The carbon half is the renderer's job — this function
    /// returns one index per atom and has no way to say "leave this one" —
    /// so the two halves are tested separately and the comment in
    /// `ColourScheme` says which is which.
    @Test("the scheme hands back the element colours")
    func itIsTheElementColours() throws {
        let s = try Self.ubiquitin()
        let het = try #require(ColourScheme.indices(for: "heteroatom", in: s))
        let elem = try #require(ColourScheme.indices(for: "element", in: s))
        #expect(het == elem,
                "by heteroatom is the element convention; the indices differ")
    }

    /// Every spelling Marc asked for, and the two ChimeraX uses, reaching
    /// the same canonical name. `hetatm` is the PDB record, `hetatom` is
    /// the one he named, and `byhet` is what a ChimeraX session says.
    @Test("every spelling of it canonicalises")
    func everySpellingCanonicalises() throws {
        for w in ["heteroatom", "heteroatoms", "hetatm", "hetatms",
                  "hetatom", "hetatoms", "het", "hets", "hetero",
                  "het atom", "het atoms", "hetero atom", "hetero atoms",
                  "byhet", "byhetero"] {
            #expect(ColourProperty.canonical(w) == "heteroatom",
                    "`colour by \(w)` does not reach the heteroatom colouring")
        }
    }

    /// **AND IT IS NOT A SECOND NAME FOR `by element`** — which nothing
    /// in THIS file can show, because the two schemes return identical
    /// indices by design and the difference lives in the renderer's carbon
    /// skip. The first version of this test asserted that carbons are
    /// carbons, which is true of any fixture and proves nothing about the
    /// colouring. The real claim — that a carbon keeps the colour it had
    /// while its oxygens turn red — is
    /// `HeteroatomRenderTests.carbonsKeepTheirColour`, which reads the
    /// per-atom indices out of a built scene.

    /// `heteroatom` is categorical, like `element` and `chain`: there is no
    /// scale to report. The first version of the change left it out of that
    /// list and the figure announced "4 distinct over 26 atoms auto-scaled"
    /// — a normalisation that does not exist, which is the same false claim
    /// STYLE.md §4 rule ② is about.
    @Test("it is listed as a drawable scheme")
    func itIsSupported() throws {
        #expect(ColourScheme.supported.contains("heteroatom"),
                "the scheme is not in the supported list, so it is not offered")
    }
}
