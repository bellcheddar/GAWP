import Testing
import Foundation
@testable import GAWPGrammar

@Suite("export [at WxH] [as FORMAT]")
struct ExportFormatTests {

    /// **§4 specified the clause and nothing parsed it.**
    ///
    /// `as` always introduced a style, so `export as png` failed with
    /// *Expected a style, found "png"* — a verb's own documented syntax
    /// rejected by its own parser. It survived because `FORMAT` is defined
    /// nowhere in `GRAMMAR.md`: there was no production to implement, so
    /// nobody implemented one.
    @Test("the documented export forms parse")
    func exportFormsParse() throws {
        for line in ["export", "export at 1200x900", "export as png",
                     "export at 1200x900 as pdf", "export as svg",
                     "export as tiff"] {
            let parsed = try Canon.parse(line)
            #expect(parsed.render() == line, "\(line) → \(parsed.render())")
        }
    }

    /// **JPEG is deliberately absent.** A lossy codec on a figure that encodes
    /// scientific claims is a corruption the reader cannot see — ringing
    /// around a ribbon edge looks like rendering, not like compression.
    @Test("lossy formats are refused")
    func lossyFormatsRefused() {
        for bad in ["jpeg", "jpg", "webp", "gif"] {
            #expect(throws: (any Error).self) {
                try Canon.parse("export as \(bad)")
            }
        }
    }

    /// The change must not have made `as` mean something new elsewhere. A
    /// style is still a style, and `load … as NAME` still names a structure.
    @Test("as still introduces a style and a name")
    func asClauseUnchanged() throws {
        #expect(try Canon.parse("show the protein as cartoon").render()
                == "show the protein as cartoon")
        #expect(try Canon.parse("show the ligand as sticks").render()
                == "show the ligand as sticks")
        // A format word is NOT a style: `show … as png` must still fail, or
        // the vocabularies have leaked into each other.
        #expect(throws: (any Error).self) {
            try Canon.parse("show the protein as png")
        }
    }

    /// The error names what it wanted. "Expected a style" on an export line
    /// sent the reader looking for a style list that could never contain the
    /// answer.
    @Test("the error says format, not style")
    func errorNamesFormat() {
        do {
            _ = try Canon.parse("export as wibble")
            Issue.record("an invalid format parsed")
        } catch {
            let text = "\(error)"
            #expect(text.contains("format"),
                    "the error still says style: \(text)")
        }
    }
}
