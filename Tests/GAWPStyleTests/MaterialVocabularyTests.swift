import Testing
import Foundation
@testable import GAWPGrammar
@testable import GAWPStyle

/// **The grammar keeps a second copy of `Material.allCases`, and it drifted.**
///
/// `GAWPGrammar` sits below `GAWPStyle` and cannot import it, so
/// `Vocab.materials` is a hand-written list of the same names. Adding
/// `frosted` to the enum left that list at seven: the material existed in the
/// renderer, the enum was right, the parser was right, and
/// `show the protein as surface in frosted white` would not parse. A feature
/// present at both ends of the pipe and unreachable from the language.
///
/// This test target is the only place that imports both modules, so it is the
/// only place the two lists can be compared at all.
@Suite("Every material the renderer has is a word the grammar knows")
struct MaterialVocabularyTests {

    @Test("the grammar's material list matches the enum")
    func materialsAgree() {
        let fromEnum = Set(Material.allCases.map(\.rawValue))
        let fromGrammar = Set(Vocab.materials)
        let missing = fromEnum.subtracting(fromGrammar).sorted()
        let extra = fromGrammar.subtracting(fromEnum).sorted()
        let why = "the grammar cannot say \(missing); "
                + "it accepts \(extra) that no material answers to"
        #expect(missing.isEmpty && extra.isEmpty, "\(why)")
    }

    /// And each one must survive a round trip, not merely be in a list.
    @Test("every material parses in a statement")
    func everyMaterialParses() throws {
        for material in Material.allCases {
            let line = "show the protein as cartoon in \(material.rawValue) deep blue"
            let parsed = try Canon.parse(line)
            #expect(parsed.render() == line, "\(line) did not round-trip")
        }
    }

    /// **`frosted` must not be reachable by the other seven.**
    ///
    /// A material that is another material under a new name is a word with no
    /// meaning behind it — the kind of addition that makes a style list look
    /// longer without making a figure look different.
    @Test("frosted differs from glass and from waxy")
    func frostedIsItsOwnMaterial() {
        let frosted = Material.frosted
        #expect(frosted.transmission > 0,
                "frosted transmits nothing, so it is matte with a new name")
        #expect(frosted.transmission < Material.glass.transmission,
                "frosted transmits as much as glass, so it is glass")
        #expect(frosted.roughness > Material.glass.roughness,
                "frosted is as sharp as glass")
        let sheen = "frosted specular \(frosted.specular), waxy \(Material.waxy.specular)"
        #expect(frosted.specular < Material.waxy.specular, "\(sheen)")
    }
}

/// **Syntax the app volunteers must parse.**
///
/// The rail's `measure` tool has no gesture behind it and says what to type
/// instead — and the first version said `measure the distance from … to …`,
/// which the grammar refuses: the form is `between … and …`. The one place
/// the app offers a statement was the one place it was wrong, and a tester
/// following it would have concluded `measure` does not work.
///
/// The same error was in `TESTING.md`, written minutes earlier from the same
/// wrong memory. Prose and code agreeing is not evidence when one was copied
/// from the other.
@Suite("Statements the interface suggests are statements that parse")
struct SuggestedSyntaxTests {

    static func sources() throws -> [(String, String)] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try ["Sources/GAWPApp/GAWPApp.swift", "TESTING.md"].map {
            ($0, try String(contentsOf: root.appendingPathComponent($0),
                            encoding: .utf8))
        }
    }

    /// Every backticked statement that starts with a verb must canonicalise.
    @Test("backticked statements in the app and the tester guide parse")
    func suggestedStatementsParse() throws {
        let verbs = ["measure ", "show ", "colour ", "load ", "hide ",
                     "select ", "label ", "use "]
        var checked = 0
        for (file, text) in try Self.sources() {
            for chunk in text.components(separatedBy: "`").enumerated()
            where chunk.offset % 2 == 1 {
                let line = chunk.element
                guard verbs.contains(where: { line.hasPrefix($0) }) else {
                    continue
                }
                // A Swift interpolation is not a statement; `load \(first)`
                // becomes one only once the app has run. And a backtick pair
                // that spans a line break is a doc comment wrapping, not a
                // statement — matching it compares the grammar against the
                // comment's line wrapping, which is nobody's intent.
                guard !line.contains("\\(") , !line.contains("\n") else {
                    continue
                }
                // Ellipses stand for a noun the user supplies; fill them with
                // one that resolves nowhere but parses everywhere.
                //
                // **AND `____` IS A BLANK, which is now a feature and not
                // a typo.** Proposal 5's fill-in templates put a
                // half-written line in the command bar with the cursor in
                // the gap, so a comment explaining one quotes a statement
                // that cannot parse as it stands. What must hold is what
                // `MenuTreeTests.everyTemplateCompletes` holds the real
                // templates to: filling the blank makes a sentence. Left
                // unhandled, this test said the app suggests a line that
                // does not parse, which was true and not the point.
                // **ONE FILLER FOR EVERY BLANK WAS ONLY EVER ENOUGH
                // BECAUSE THE PROPERTY SLOT ACCEPTED ANYTHING.**
                //
                // `…` stood for "whatever goes here" and was always filled
                // with `ATP`, which made `colour the protein by …` into
                // `colour the protein by ATP` — a sentence that parsed and
                // coloured nothing. When the slot closed on 2026-12-18 this
                // test went red, correctly: it had been green because of
                // the defect, not in spite of it.
                //
                // A blank means different things in different templates, so
                // try the handful of kinds the app's own suggestions use and
                // require that ONE works — the same shape
                // `MenuCatalogueTests.everyTemplateCompletes` uses for its
                // numeric blanks. Requiring a PARTICULAR filler to work
                // would be asserting which template this is, which the scan
                // does not know.
                let fillings = ["ATP", "chain", "30"]
                checked += 1
                let why = "\(file) suggests `\(line)`, which does not parse"
                let ok = fillings.contains { f in
                    let filled = line
                        .replacingOccurrences(of: "…", with: f)
                        .replacingOccurrences(of: "____", with: f)
                        .trimmingCharacters(in: .whitespaces)
                    return (try? Canon.parse(filled)) != nil
                }
                #expect(ok, "\(why)")
            }
        }
        #expect(checked >= 6, "\(checked) suggested statements found")
    }
}
