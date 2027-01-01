import Testing
import Foundation
import GAWPData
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

private func oneATP() throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/cif/1atp.cif"))
}

private func said(_ sentence: String) throws -> Statement {
    if let foreign = try ForeignCommand.read(sentence),
       let last = foreign.sentences.last {
        return try Canon.parse(last)
    }
    return try Canon.parse(sentence)
}

/// **AN `export` OF ATOMS WRITES ATOMS**, 2026-12-31. In a script run by
/// `gawp-cli`, `export chain I as pdb` wrote a PNG of the whole figure and
/// no coordinates: the executor's branch asked whether the object
/// contained the word “structure”. `CoordinateExport` is the one reading
/// the executor, the implied-figure rule and the app now share.
@Suite("an export of atoms is read as one")
struct CoordinateExportAskTests {

    @Test("what is asked for", arguments: [
        ("export chain I as pdb", "pdb", "chain I", nil),
        ("export the structure as cif", "cif", nil, nil),
        ("export the structure as mmcif", "cif", nil, nil),
        ("export the water to wat.pdb", "pdb", "the water", "wat.pdb"),
        ("export chain E as fasta", "fasta", "chain E", nil),
        ("save the selection as a PDB file", "pdb", "selection", nil),
        ("save the sequence of chain E as FASTA", "fasta", "chain E", nil),
        ("save just the waters to a file", "pdb", "the water", nil),
        ("save only the ligand as cif", "cif", "the ligand", nil),
        ("save 1atp.pdb", "pdb", nil, nil),
        ("save the molecule", "pdb", nil, nil),
        ("save the selection", "pdb", "selection", nil),
        ("save the selected atoms to a file", "pdb", "selection", nil),
        ("export the structure", "pdb", nil, nil),
        ("export the sequence", "fasta", nil, nil),
        ("save wat.pdb, resn HOH", "pdb", "the water", "wat.pdb"),
    ] as [(String, String, String?, String?)])
    func asks(_ sentence: String, _ format: String, _ object: String?,
              _ path: String?) throws {
        let st = try said(sentence)
        let ask = try #require(CoordinateExport.ask(st),
                               "`\(sentence)` read as `\(st.render())`")
        #expect(ask.format.rawValue == format)
        #expect(ask.object == object, "read as `\(st.render())`")
        #expect(ask.path == path)
    }

    @Test("a picture is not an export of atoms", arguments: [
        "export at 1200x900", "export the figure as png",
        "save figure.png", "export as a poster", "save the view as side",
        "save the session as kinase", "export the ligand",
    ])
    func pictures(_ sentence: String) throws {
        #expect(CoordinateExport.ask(try said(sentence)) == nil)
    }

    /// The rule that decides whether a script “asks for a figure”, and so
    /// whether one is rendered and a page demanded.
    @Test("and a script that asks only for atoms asks for no figure")
    func noFigure() throws {
        let atoms = try Script.parse("load 1atp.cif\nexport chain I as pdb\n")
        #expect(ImpliedExport.path(for: atoms, scriptAt: "/x/p.gawp") == nil)
        let both = try Script.parse(
            "load 1atp.cif\nexport chain I as pdb\nexport at 320x240\n")
        #expect(ImpliedExport.path(for: both, scriptAt: "/x/p.gawp") == "/x/p.png")
    }

    @Test("a file named and no `as`: the clause reads the name")
    func clauseReadsTheName() throws {
        #expect(ExportClause.read(["export the water to wat.pdb"]).format == "pdb")
        #expect(ExportClause.read(["export the water to wat.png"]).format == "png")
    }

    @Test("a figure is not atoms, and saying so is the answer")
    func figureIsNotAtoms() throws {
        let why = try #require(CoordinateExport.refusal(
            for: try Canon.parse("export the figure as pdb")))
        #expect(why.contains("is not atoms"), "it said: \(why)")
        #expect(CoordinateExport.refusal(
            for: try Canon.parse("export chain I as pdb")) == nil)
    }

    /// The atoms are the ones the phrase means WHERE THE STATEMENT
    /// STANDS: the selection, and what the hides have left.
    @Test("the object is resolved where the statement stands")
    func resolvedInPlace() throws {
        let s = try oneATP()
        func count(_ script: [String], _ export: String) throws -> Int {
            let ask = try #require(CoordinateExport.ask(try Canon.parse(export)))
            return try CoordinateExport.atoms(
                ask, after: try script.map { try Canon.parse($0) }, in: s).count
        }
        #expect(try count([], "export the structure as pdb") == s.atomCount)
        #expect(try count([], "export chain I as pdb") == 171)
        #expect(try count(["select the ligand"],
                          "export the selection as pdb") == 31)
        #expect(try count(["select the ligand"], "export it as cif") == 31)
        let shown = try count(["hide chain E"], "export the visible atoms as pdb")
        #expect(shown > 0 && shown < 200, "\(shown) atoms on show")
    }
}

/// **THE SEQUENCE**, 2026-12-31: `export chain E as fasta`.
///
/// Checked against `_entity_poly_seq` of the file, read by a script that
/// shares no code with the reader: 350 residues for chain E, of which 14
/// have no atoms, and 20 for chain I. BENCHMARKS.md has the command.
@Suite("a sequence is written from the entry, not from the atoms")
struct FASTAExportTests {

    private func fasta(_ phrase: String?, in s: Structure) throws -> [String] {
        let sel: Selection
        if let phrase {
            let o = try #require(try Canon.parse("select \(phrase)").object)
            sel = try SelectionEngine(structure: s).resolve(o)
        } else {
            sel = Selection.all(universe: s.atomCount)
        }
        return try CoordinateWriter.text(s, selection: sel, as: .fasta)
            .split(separator: "\n").map(String.init)
    }

    @Test("a whole chain is the declared sequence, unobserved residues and all")
    func wholeChain() throws {
        let s = try oneATP()
        let lines = try fasta("chain E", in: s)
        #expect(lines.first == ">1ATP_E chain E, 350 residues, "
                    + "14 not observed in the structure")
        let letters = lines.dropFirst().joined()
        #expect(letters.count == 350)
        #expect(letters.hasPrefix("GNAAAAKKGSEQESVKEFLAKAKEDFLKKWE"))
        // No line longer than sixty, which is what a FASTA reader expects.
        #expect(lines.dropFirst().allSatisfy { $0.count <= 60 })
        // Water, ATP and the manganese ions are in chain E and not in it.
        #expect(!letters.contains("X"))
    }

    @Test("every chain, one record each, in the file's order")
    func everyChain() throws {
        let lines = try fasta(nil, in: try oneATP())
        let headers = lines.filter { $0.hasPrefix(">") }
        #expect(headers.count == 2)
        #expect(headers.last == ">1ATP_I chain I, 20 residues")
        #expect(lines.filter { !$0.hasPrefix(">") }.joined().count == 370)
    }

    @Test("a part of a chain is the part, and the header says which")
    func part() throws {
        let lines = try fasta("residues 50 to 59 in chain E", in: try oneATP())
        #expect(lines.count == 2)
        #expect(lines[0] == ">1ATP_E chain E, residues 50-59, 10 of 350")
        #expect(lines[1].count == 10)
    }

    @Test("what has no sequence is refused, not written empty")
    func nothing() throws {
        let s = try oneATP()
        #expect(throws: CoordinateWriter.Refusal.self) {
            _ = try self.fasta("the water", in: s)
        }
        #expect(CoordinateWriter.sequenceLength(
            s, selection: Selection(universe: s.atomCount)) == nil)
    }
}
