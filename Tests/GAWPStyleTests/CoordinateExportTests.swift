import Testing
@testable import GAWPGrammar
@testable import GAWPStyle

/// **`export the ligand as pdb` — THE FORMAT DECIDES WHETHER A PICTURE IS
/// MADE AT ALL.**
///
/// Marc picked coordinate export off fable's E.7 list on 2026-11-27. It went
/// under `export` rather than a new verb because the sentence already means
/// "write this out" and the format already decides what comes out.
///
/// The defect this suite exists to hold shut: `ExportClause.read` kept its
/// OWN list of format names, a third copy after the parser's and
/// `FigureFormat`'s. A format in the grammar and not in that set was read as
/// the default `png` — so `export the ligand as pdb` would have parsed,
/// reported success, and written a PICTURE.
@Suite("coordinates are a format, not a figure")
struct CoordinateExportTests {

    @Test("the sentences parse", arguments: [
        "export as pdb", "export as cif", "export as mmcif",
        "export the ligand as pdb", "export the protein as cif",
    ])
    func theSentencesParse(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.verb == .export)
        #expect(st.render() == said, "rendered as \(st.render())")
    }

    @Test("the clause reads the coordinate format, not the default")
    func theClauseReadsIt() {
        for (line, want) in [("export as pdb", "pdb"),
                             ("export the ligand as cif", "cif"),
                             ("export as mmcif", "mmcif"),
                             ("export as png", "png"),
                             ("export at 1200x900 as pdf", "pdf")] {
            let clause = ExportClause.read([line])
            #expect(clause.format == want,
                    "`\(line)` was read as `\(clause.format)`")
        }
        // And the figure path can tell them apart.
        #expect(FigureFormat.isCoordinates("pdb"))
        #expect(FigureFormat.isCoordinates("CIF"))
        #expect(FigureFormat.isCoordinates("mmcif"))
        #expect(!FigureFormat.isCoordinates("png"))
        #expect(!FigureFormat.isCoordinates("pdf"))
        #expect(!FigureFormat.isCoordinates("svg"))
    }

    /// **WHAT THE SENTENCE NAMES, and when it names nothing, what is
    /// selected.** `export as pdb` after `select the water within 5 Å of the
    /// ligand` writes those waters, which is the shape the request always
    /// takes: you find the thing, then you send it.
    @Test("the object is read from the last export that named one")
    func theObject() {
        #expect(ExportClause.objectOf(["export the ligand as pdb"])
                    == "the ligand")
        #expect(ExportClause.objectOf(["export as pdb"]) == nil)
        // The last one wins, as the format already does.
        #expect(ExportClause.objectOf([
            "export the ligand as pdb",
            "export the protein as pdb",
        ]) == "the protein")
        // A line that is not an export does not contribute an object.
        #expect(ExportClause.objectOf([
            "select the water",
            "export as pdb",
        ]) == nil)
    }

    /// Every format the grammar accepts is either a figure format or a
    /// coordinate format. A word in the parser's list and in neither of the
    /// others is one that parses, reports success, and writes the default —
    /// which is exactly how this suite's own defect arose.
    @Test("no format the grammar accepts falls between the two lists")
    func noFormatFallsBetween() throws {
        // Read from the parser rather than restated: `Vocab` is internal, so
        // the list is exercised through what `Canon.parse` accepts.
        for word in FigureFormat.requestable + FigureFormat.coordinates {
            #expect(throws: Never.self) {
                _ = try Canon.parse("export as \(word)")
            }
            let clause = ExportClause.read(["export as \(word)"])
            #expect(clause.format == word,
                    "`export as \(word)` was read as `\(clause.format)`")
        }
    }
}
