import Testing
import Foundation
@testable import GAWPData
@testable import GAWPGrammar
@testable import GAWPStyle
@testable import GAWPRender

/// **EVERY LEGEND ROW MUST SELECT SOMETHING.**
///
/// Marc, 2026-12-25: *"Let's brainstorm ways to make all legends (motifs,
/// domains, hydrophobicity, etc etc.) interactive with structure on the
/// canvas … click a legend to select range on structure"*, and then
/// *"Decision made, combine all concepts"*.
///
/// A row now carries an object phrase. **The whole feature is worth
/// nothing if that phrase parses but resolves to no atoms** — which is
/// precisely how `look at the selection` was dead for months while a gate
/// proved the sentence was being written. So this does not check that a
/// phrase exists, nor that it parses: it RESOLVES each one against the
/// structure the legend was built from and counts atoms.
struct LegendSelectionTests {

    static func fixture(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/\(name).cif"))
    }

    /// Returns (rows that carry a phrase, rows whose phrase selects atoms,
    /// the names of those that select nothing).
    static func resolve(_ legend: Legend?, in s: Structure)
        -> (withPhrase: Int, selecting: Int, dead: [String]) {
        guard let legend else { return (0, 0, []) }
        var engine = SelectionEngine(structure: s)
        var withPhrase = 0, selecting = 0
        var dead: [String] = []
        for e in legend.entries {
            guard let phrase = e.selection else { continue }
            withPhrase += 1
            guard let st = try? Canon.parse("select \(phrase)"),
                  let object = st.object,
                  let sel = try? engine.resolve(object), sel.count > 0 else {
                dead.append("\(e.label) → `\(phrase)`")
                continue
            }
            selecting += 1
        }
        return (withPhrase, selecting, dead)
    }

    /// **1ATP IS NOT THE FIXTURE FOR THIS, AND FINDING THAT OUT IS HALF
    /// THE TEST.** `ColourScheme.motifLegend` on a fixture-loaded 1ATP
    /// returns nil: `s.motifs` is nil and `motifSource` is nil, because
    /// `FamilyMotifs` assigns nothing to it offline and the KLIFS motifs
    /// the app shows for a kinase arrive from a fetch. A motif test
    /// written on 1ATP would have passed its own guard vacuously. These
    /// three DO get motifs from the reader with no network: KRAS's G
    /// boxes and switches, an antibody's CDRs, and a channel's
    /// selectivity filter.
    @Test("every motif row selects residues", arguments: [
        "7rpz", "1igt", "1bl8",
    ])
    func motifRowsSelect(_ name: String) throws {
        let s = try Self.fixture(name)
        let r = Self.resolve(ColourScheme.motifLegend(s), in: s)
        let none = "\(name)'s motif legend has no row carrying a phrase,"
            + " so this test would pass on a legend that is not wired"
        #expect(r.withPhrase > 0, "\(none)")
        let said = "\(name): \(r.withPhrase - r.selecting) of"
            + " \(r.withPhrase) motif rows select nothing:"
            + " \(r.dead.joined(separator: ", "))"
        #expect(r.selecting == r.withPhrase, "\(said)")
    }

    @Test("every chain row selects residues")
    func chainRowsSelect() throws {
        for name in ["1bna", "1atp"] {
            let s = try Self.fixture(name)
            let r = Self.resolve(ColourScheme.chainLegend(s), in: s)
            let none = "\(name)'s chain legend has no row carrying a phrase"
            #expect(r.withPhrase > 0, "\(none)")
            let said = "\(name): \(r.withPhrase - r.selecting) of"
                + " \(r.withPhrase) chain rows select nothing:"
                + " \(r.dead.joined(separator: ", "))"
            #expect(r.selecting == r.withPhrase, "\(said)")
        }
    }

    /// **THE POSITIVE CONTROL.** A phrase that names nothing must be
    /// reported as dead, or the check above is measuring nothing — the
    /// same trap as a crease meter that scores a 4-sided prism like a
    /// 48-sided one.
    @Test("a nonsense phrase is reported dead")
    func nonsenseIsDead() throws {
        let s = try Self.fixture("1atp")
        let fake = Legend(
            title: "fake",
            entries: [.init(label: "nowhere", colour: Palette.white,
                            selection: "the kryptonite domain")],
            note: nil)
        let r = Self.resolve(fake, in: s)
        let said = "a phrase naming nothing resolved anyway:"
            + " withPhrase \(r.withPhrase), selecting \(r.selecting)"
        #expect(r.withPhrase == 1 && r.selecting == 0, "\(said)")
    }
}

/// **EVERY SENTENCE A LEGEND ROW CAN WRITE MUST BE LIVE.**
///
/// A row now carries five verbs. `look at the selection` was dead for
/// months behind a gate that proved the sentence was WRITTEN, so this
/// does not check that a control exists: it takes the exact list the row
/// builds its gestures from and puts every sentence through the parser,
/// on a real phrase from a real legend.
struct LegendStatementTests {

    /// The same list `ViewportLegendOverlay.statements(for:)` builds, kept
    /// here rather than imported because `GAWPApp` is an executable target
    /// a test bundle cannot link. **`LegendControlParityTests` below reads
    /// the app's source and fails if the two drift**, which is the only
    /// honest way to hold a copy.
    static func statements(for phrase: String) -> [String] {
        ["select \(phrase)", "hide \(phrase)", "look at \(phrase)",
         "hide everything except \(phrase)"]
        + ["red", "blue", "green", "yellow", "orange", "violet",
           "grey", "white"].map { "colour \(phrase) in \($0)" }
    }

    @Test("every sentence a row writes parses and selects",
          arguments: ["7rpz", "1igt", "1bl8"])
    func rowSentencesAreLive(_ name: String) throws {
        let s = try LegendSelectionTests.fixture(name)
        guard let legend = ColourScheme.motifLegend(s),
              let phrase = legend.entries.compactMap(\.selection).first
        else {
            let none = "\(name) has no motif row carrying a phrase"
            Issue.record("\(none)")
            return
        }
        var dead: [String] = []
        for sentence in Self.statements(for: phrase) {
            guard let st = try? Canon.parse(sentence) else {
                dead.append("\(sentence) → will not parse")
                continue
            }
            // The object must resolve too, or the control writes a
            // sentence that runs and changes nothing.
            if let object = st.object {
                var engine = SelectionEngine(structure: s)
                if (try? engine.resolve(object))?.count ?? 0 == 0 {
                    dead.append("\(sentence) → selects nothing")
                }
            }
        }
        let said = "\(name): \(dead.count) of"
            + " \(Self.statements(for: phrase).count) legend sentences are"
            + " dead: \(dead.joined(separator: ", "))"
        #expect(dead.isEmpty, "\(said)")
    }

    /// **THE COPY ABOVE MUST MATCH THE APP.** A verb added to a row and
    /// not to the test is a control nothing checks; a colour removed from
    /// the app and left here is a test asserting about a menu that no
    /// longer offers it. Both are the shape of defect this project finds
    /// most often, so the source is read rather than trusted.
    @Test("the app's row verbs match the list tested here")
    func controlParity() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let src = try String(contentsOf: root.appendingPathComponent(
            "Sources/GAWPApp/GAWPApp.swift"), encoding: .utf8)
        // **SCOPED TO THE OVERLAY, not the file.** Searching 19,900 lines
        // for `"red"` passes whatever the legend's menu offers — the hit
        // comes from some unrelated colour table — so the check would go
        // on being green after the menu lost every colour in it. Read the
        // struct, then look inside it.
        guard let from = src.range(of: "struct ViewportLegendOverlay: View {")
        else {
            let gone = "ViewportLegendOverlay is gone; this test now"
                + " describes a view that does not exist"
            Issue.record("\(gone)")
            return
        }
        let rest = src[from.upperBound...]
        let to = rest.range(of: "\nstruct ")?.lowerBound ?? rest.endIndex
        let body = String(rest[..<to])

        for verb in ["select \\(phrase)", "hide \\(phrase)",
                     "look at \\(phrase)",
                     "hide everything except \\(phrase)",
                     "colour \\(phrase) in \\(name)"] {
            let said = "the legend row no longer writes `\(verb)`, so the"
                + " sentences tested above are not the ones it writes"
            #expect(body.contains(verb), "\(said)")
        }

        // The colour list, read out of its own declaration rather than
        // looked for anywhere in the struct.
        guard let decl = body.range(of: "static let colourNames = ["),
              let close = body[decl.upperBound...].firstIndex(of: "]")
        else {
            let gone = "colourNames is gone from ViewportLegendOverlay"
            Issue.record("\(gone)")
            return
        }
        let listed = body[decl.upperBound..<close]
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines)
                     .trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
            .filter { !$0.isEmpty }
        let tested = ["red", "blue", "green", "yellow", "orange",
                      "violet", "grey", "white"]
        let said = "the menu offers \(listed) and this test covers"
            + " \(tested); every colour the menu writes must be parsed here"
        #expect(listed == tested, "\(said)")
    }
}
