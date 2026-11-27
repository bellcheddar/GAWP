import Testing
import Foundation
@testable import GAWPGrammar

/// **TWO SHAPES EVERY VIEWER HAS AND GAWP REFUSED.** Fable's E.3 #8 and #11,
/// twelve corpus sentences between them.
///
/// `save` in GAWP means save the VIEW, so every sentence about writing a
/// picture was answered *Expected "the view", found "an"*. And `load 1ubq
/// from the PDB` — the way a person says where an accession comes from —
/// was *Expected end of statement, found "from"*.
@Suite("saving a picture, and where a structure came from")
struct SaveAndSourceTests {

    private func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    @Test("a picture is an export, however it is asked for")
    func pictures() throws {
        for line in ["save an image", "save a picture", "save the figure",
                     "take a screenshot", "take a picture",
                     "render the image", "save a snapshot"] {
            #expect(try render(line) == "export the figure",
                    "`\(line)` did not become an export")
        }
    }

    /// A filename carries the format, which is the one case where the
    /// sentence says more than "write a picture".
    @Test("a filename decides the format")
    func filename() throws {
        #expect(try render("save figure.png") == "export the figure as png")
        #expect(try render("save paper.pdf") == "export the figure as pdf")
    }

    /// **`save the view` IS UNTOUCHED**, and it is the reason this is a rule
    /// rather than `save` becoming a synonym for `export`: one verb, two
    /// objects, two entirely different meanings.
    @Test("saving the view still saves the view")
    func theViewIsNotAPicture() throws {
        #expect(try render("save the view as closed")
                == "save the view as closed")
    }

    /// **`draw` DISPATCHES ON ITS OBJECT**, which fable warned about
    /// explicitly: PyMOL's `draw` writes an image, and "draw the protein as
    /// ribbons" is a show. A table line would have had to pick one.
    @Test("draw is an export for a picture and a show for a structure")
    func drawGoesBothWays() throws {
        #expect(try render("draw the image") == "export the figure")
        #expect(try render("draw the protein as ribbons")
                == "show the protein as ribbon")
    }

    /// The source after an accession is parsed and DROPPED. GAWP's fetcher
    /// resolves an accession through its own audited path with an egress
    /// ledger and does not take a mirror from the sentence; keeping the
    /// words would imply a choice the program does not offer.
    @Test("where it came from is understood and dropped")
    func theSource() throws {
        for line in ["load 1ubq from the PDB", "get 1ubq from RCSB",
                     "fetch 1ubq from the PDBe", "download 1ubq from the wwPDB",
                     "load 1ubq from alphafold"] {
            #expect(try render(line) == "load 1ubq",
                    "`\(line)` did not reduce to `load 1ubq`")
        }
    }

    /// **AND ONLY A SOURCE GAWP KNOWS.** `from disk` is not one of them, and
    /// swallowing an arbitrary trailing phrase would turn every typo after
    /// an accession into silence.
    @Test("an unknown source is still refused")
    func anUnknownSourceIsRefused() {
        #expect((try? Canon.parse("load 1ubq from disk")) == nil,
                "`from disk` was swallowed as though GAWP understood it")
        #expect((try? Canon.parse("load 1ubq from my laptop")) == nil,
                "an arbitrary trailing phrase was swallowed")
    }
}
