import Testing
import Foundation

@Suite("A surface is the colour that was asked for")
struct SurfaceColourTests {

    /// **`show the ligand as surface in orange` rendered grey.**
    ///
    /// The colour came from `colours.first` — the palette index of the first
    /// atom in the STRUCTURE, which for any selection that is not the whole
    /// molecule is an atom that was never surfaced and therefore never
    /// coloured. Asked for one colour, given another, with nothing to say so.
    ///
    /// In a figure this is the wrong answer nobody checks, because the shape
    /// is right and only the colour is a lie — and the colour is what the
    /// caption refers to.
    @Test("the surface colour comes from a surfaced atom")
    func colourComesFromTheSelection() throws {
        for path in ["Sources/gawp-cli/main.swift",
                     "Sources/GAWPApp/GAWPApp.swift"] {
            let src = try SurfaceColourTests.code(path)
            guard src.contains("SurfaceBuilder.mesh") else { continue }
            // The naive form: the first atom of the structure, selected or not.
            #expect(!src.contains("colours.first ?? 0"),
                    "\(path) colours the surface from atom zero")
            // Both front ends must pick an atom that actually carries a
            // colour, which for a surfaced selection means a surfaced atom.
            #expect(src.contains("{ colours[$0] != 0 }")
                    || src.contains("colours.first { $0 != 0 }"),
                    "\(path) does not take the colour from a coloured atom")
        }
    }

    /// Both front ends must agree. The app had the careful form and the CLI
    /// the naive one, so the same script produced different figures depending
    /// on which drew it — and the CLI is the one that writes the file that
    /// goes into the paper.
    @Test("the app and the CLI colour surfaces the same way")
    func frontEndsAgree() throws {
        let cli = try SurfaceColourTests.code("Sources/gawp-cli/main.swift")
        let app = try SurfaceColourTests.code("Sources/GAWPApp/GAWPApp.swift")
        let naive = "colours.first ?? 0"
        #expect(!cli.contains(naive) && !app.contains(naive),
                "one front end still colours from atom zero")
    }

    static func code(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path),
                          encoding: .utf8)
    }
}
