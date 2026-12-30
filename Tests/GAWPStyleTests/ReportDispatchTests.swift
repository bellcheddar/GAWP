import Testing
import Foundation
import GAWPGrammar
import GAWPData
@testable import GAWPStyle

/// The answers, checked against what the structure's own file says and
/// not against the sentence that carries them.
@Suite("a report answers from the structure, the script and the camera")
struct ReportDispatchTests {

    static func load(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/\(name).cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    func answer(_ said: String, in s: Structure? = nil,
                views: [String] = [], matrix: [Float]? = nil)
        throws -> [String] {
        let st = try Canon.parse(said)
        return try #require(ReportDispatch.evaluate(
            st, in: s, savedViews: views, viewMatrix: matrix,
            program: "test 9.9")).lines
    }

    @Test("the version names the program and the language")
    func version() throws {
        let lines = try answer("show the version")
        #expect(lines == ["test 9.9, GAWP language \(GAWPGrammar.specVersion)"])
    }

    @Test("no saved views is an answer, and a saved view is listed")
    func views() throws {
        #expect(try answer("show the views").first?
                    .hasPrefix("no saved views") == true)
        let two = try answer("show the views", views: ["front", "pocket"])
        #expect(two == ["2 saved views: front, pocket"])
        #expect(try answer("show the views", views: ["front"])
                    == ["1 saved view: front"])
    }

    @Test("the matrix is sixteen numbers, row by row, or says why not")
    func matrix() throws {
        let m: [Float] = [1, 0, 0, 5,  0, 1, 0, 6,  0, 0, 1, -100,  0, 0, 0, 1]
        let lines = try answer("show the view matrix", matrix: m)
        #expect(lines.count == 5)
        #expect(lines[1].contains("5.0000"), "row 1 ends in its translation")
        #expect(lines[3].contains("-100.0000"))
        let none = try answer("show the view matrix")
        #expect(none.count == 1 && none[0].contains("no view"))
    }

    /// Every colour the report lists is one the grammar takes — the list
    /// is read from the palette, and this is what would notice if the
    /// palette and the lexer came apart.
    @Test("every colour listed is a colour that can be said")
    func colours() throws {
        let lines = try answer("show the colours")
        for hue in Palette.hues {
            #expect(lines[0].contains(hue))
            for step in ["", "pale ", "light ", "deep ", "dark "] {
                let said = "colour atoms in \(step)\(hue)"
                #expect(throws: Never.self, "\(said)") {
                    try Canon.parse(said)
                }
            }
        }
        #expect(lines[1].contains("\(Palette.hues.count * 5) colours"))
        for grey in ["light grey", "dark grey", "white", "black"] {
            #expect(throws: Never.self) {
                try Canon.parse("colour atoms in \(grey)")
            }
        }
    }

    @Test("alternate locations are counted from the atoms")
    func alternates() throws {
        let kinase = try Self.load("1atp")
        let none = try answer("show the alternate locations", in: kinase)
        #expect(none.count == 1)
        #expect(none[0].contains("no alternate locations"))
        #expect(none[0].contains("\(kinase.atoms.count) atoms"))
        // Counted here the long way, from the same table.
        for name in ["1ubq", "1crn", "4hhb", "1bna"] {
            guard let s = try? Self.load(name) else { continue }
            let expected = s.atoms.altLoc.filter {
                $0 != 0 && $0 != 32 && $0 != 46 && $0 != 63
            }.count
            let said = try answer("show the alternate locations", in: s)
            if expected == 0 {
                #expect(said[0].contains("no alternate locations"), "\(name)")
            } else {
                #expect(said[0].contains("\(expected) atoms"),
                        "\(name): \(said[0])")
            }
        }
        #expect(try answer("show the alternate locations")[0]
                    .contains("nothing is loaded"))
    }

    @Test("assemblies are the file's, with their chain counts")
    func assemblies() throws {
        let kinase = try Self.load("1atp")
        let lines = try answer("show the assemblies", in: kinase)
        #expect(lines.count == 1 + kinase.assemblies.count)
        // 1ATP's file: one assembly, dimeric, oligomeric_count 2.
        #expect(lines[1].hasPrefix("assembly 1 — 2 chains"), "\(lines)")
        #expect(try answer("show the assemblies")[0]
                    .contains("nothing is loaded"))
    }

    /// Not atoms, not unapplied, and not a style of anything.
    @Test("a report selects nothing and is not acted on by the scene")
    func notAtoms() throws {
        let s = try Self.load("1atp")
        for report in Report.allCases {
            let st = try Canon.parse(report.sentence)
            #expect(Report.kind(of: st) == report)
            #expect(throws: (any Error).self, "\(report)") {
                try SelectionEngine(structure: s).resolve(
                    try #require(st.object))
            }
        }
        var scene = SceneState()
        let before = scene.styles
        scene.apply(try Canon.parse("show the version"))
        #expect(scene.styles == before, "a question was given a style")
        // And a non-report is nil here, so a caller can fall through.
        #expect(ReportDispatch.evaluate(
            try Canon.parse("show the ligand"), in: s, savedViews: [],
            viewMatrix: nil, program: "x") == nil)
    }
}

@Suite("a name answers with or without its article")
struct BoundNameArticleTests {

    @Test("`call the selection kinase` is found as kinase and as the kinase")
    func article() throws {
        let s = try ReportDispatchTests.load("1atp")
        let ligand = try SelectionEngine(structure: s).resolve(
            try #require(Canon.parse("select the ligand").object))
        var e = SelectionEngine(structure: s)
        e.named["the widget"] = ligand
        e.named["gadget"] = ligand
        for said in ["select widget", "select the widget",
                     "select gadget", "select the gadget"] {
            let got = try e.resolve(try #require(Canon.parse(said).object))
            #expect(got.count == ligand.count, "\(said)")
        }
        #expect(e.bound("nothing-of-the-kind") == nil)
        // And the structure's information is the file's.
        let info = try #require(ReportDispatch.evaluate(
            try Canon.parse("show the structure information"), in: s,
            savedViews: [], viewMatrix: nil, program: "x")).lines
        #expect(info[0].hasPrefix("1ATP — "))
        #expect(info[1].hasPrefix("\(s.atoms.count) atoms in "
                    + "\(s.residues.count) residues and 2 chains: E, I"),
                "\(info[1])")
    }
}
