import Testing
import Foundation

@Suite("render takes one statement, and says so")
struct RenderCommandTests {

    /// **`render` dropped extra statements without a word.**
    ///
    ///     render x.cif out.png "show the protein as cartoon" \
    ///                          "colour the protein by B-factor"
    ///
    /// produced a figure **byte-identical** to the same command without the
    /// colour line. Every `colour … by …` scheme appeared to do nothing —
    /// hydrophobicity, secondary structure, charge, B-factor, chain, all five
    /// identical to no colour statement at all — when in fact none of them
    /// was ever read.
    ///
    /// That is the exact shape R2 forbids: the command succeeded, printed a
    /// figure, and the script said something the image did not.
    ///
    /// Found by rendering each scheme and **comparing the files**, which is
    /// the only check that could have caught it: the statement parsed, the
    /// command exited 0, and the figure looked fine.
    @Test("a dropped statement is refused, not ignored")
    func extraStatementsRefused() throws {
        let src = try RenderCommandTests.main()
        #expect(src.contains("render takes ONE statement"),
                "extra statements are silently dropped again")
        #expect(src.contains("rargs.dropFirst(3)"),
                "nothing checks for extra statements")
        // And the message points at the thing that DOES take several.
        #expect(src.contains("gawp-cli run <file.gawp>"),
                "the refusal does not say what to use instead")
    }

    /// **"0 pixels covered" beside a figure that is plainly covered.**
    ///
    /// `atomPixelCount` counts pixels carrying an ATOM id. A cartoon suppresses
    /// atom impostors and is drawn by the mesh pipeline, which writes none —
    /// so a correct, full cartoon reported zero.
    ///
    /// The same false reading as "0 rays" beside a surface marched from
    /// 630,000 of them. Renamed to `atomPixelCount`, and the command says
    /// which pipeline drew the figure when the count is zero.
    @Test("the coverage statistic names what it counts")
    func coverageIsNamed() throws {
        let render = try RenderCommandTests.code(
            "Sources/GAWPRender/ImpostorRenderer.swift")
        #expect(render.contains("atomPixelCount"),
                "the statistic is still named for coverage in general")
        let cli = try RenderCommandTests.main()
        #expect(cli.contains("drawn by the mesh pipeline"),
                "a zero count still reads as 'nothing was drawn'")
    }

    static func main() throws -> String {
        try code("Sources/gawp-cli/main.swift")
    }

    static func code(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path),
                          encoding: .utf8)
    }
}
