import Testing
import Foundation
@testable import GAWPData

/// **THE ENTRY'S OWN ACCOUNT OF ITSELF, which GAWP read none of.**
///
/// Marc, 2026-12-02: the new margin panel's fourth tab is *"PDB header text
/// formatted nicely"*, and its chatbot has to answer *"Who is the author of
/// this protein?"*. Neither was possible: `Structure` carried the id, the
/// title, the method and the cell, and walked past the depositors, the
/// deposition date, the resolution, the keywords and the citation.
///
/// Asserted against committed fixtures with the values read out of the
/// files by hand, so a parser that silently returns nil fails rather than
/// passing with an empty header.
@Suite("the entry's header")
struct PDBHeaderTests {

    static func structure(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// 1ATP's header, every field checked against the file.
    @Test("a crystal structure's header is read whole")
    func kinaseHeader() throws {
        let s = try Self.structure("1atp")
        let h = try #require(s.header)
        #expect(h.entryID == "1ATP")
        #expect(h.classification == "TRANSFERASE(PHOSPHOTRANSFERASE)",
                "the classification is \(h.classification ?? "nil")")
        #expect(h.method == "X-RAY DIFFRACTION",
                "the method is \(h.method ?? "nil")")
        #expect(h.resolution == 2.2,
                "the resolution is \(String(describing: h.resolution))")
        #expect(h.depositionDate == "1993-01-08",
                "the deposition date is \(h.depositionDate ?? "nil")")
        #expect(!h.isEmpty)
    }

    /// **THE DEPOSITORS, IN THE FILE'S OWN ORDER.** A list in the wrong
    /// order names the wrong first author, which is the one thing anybody
    /// reads a depositor list for.
    @Test("the depositors are in ordinal order")
    func depositors() throws {
        let s = try Self.structure("1atp")
        let h = try #require(s.header)
        #expect(h.depositors.count == 7,
                "1ATP has 7 audit authors; this read \(h.depositors.count)")
        #expect(h.depositors.first == "Zheng, J.",
                "the first depositor is \(h.depositors.first ?? "nil")")
        #expect(h.depositors.last == "Sowadski, J.M.",
                "the last depositor is \(h.depositors.last ?? "nil")")
    }

    /// The primary citation, with its own author list.
    @Test("the primary citation is the one about this entry")
    func citation() throws {
        let s = try Self.structure("1atp")
        let h = try #require(s.header)
        let c = try #require(h.citation)
        #expect(c.title != nil, "the citation has no title")
        #expect(c.journal != nil, "the citation has no journal")
        #expect(!c.authors.isEmpty, "the citation has no authors")
        // The reference line is assembled from what the file states and
        // carries no placeholder for what it does not.
        let ref = try #require(c.reference)
        #expect(!ref.contains("nil") && !ref.contains("()"),
                "the reference line is `\(ref)`")
    }

    /// **A TITLE IS ONE LINE.** mmCIF's `;`-delimited text fields keep their
    /// newlines and their indentation, and a title broken across three
    /// ragged lines is what the panel would otherwise print.
    @Test("a multi-line title is collapsed")
    func titleIsOneLine() throws {
        for name in ["1atp", "1ubq"] {
            let s = try Self.structure(name)
            let h = try #require(s.header)
            guard let t = h.title else { continue }
            #expect(!t.contains("\n"), "\(name)'s title still has a newline")
            #expect(!t.contains("  "), "\(name)'s title has a double space")
            #expect(t == t.trimmingCharacters(in: .whitespaces),
                    "\(name)'s title has edge whitespace")
        }
    }

    /// **NIL MEANS THE FILE DID NOT SAY.** R2: a header that invented a
    /// resolution or a deposition date for a predicted model would be the
    /// plausible wrong answer in the one panel a reader goes to for
    /// provenance — and a prediction has neither, by definition.
    @Test("a predicted model states no crystallography")
    func predictedHasNoResolution() throws {
        let s = try Self.structure("synth-pred")
        // The premise: this fixture is the predicted one. A test that
        // passed because the file had turned into something else would
        // prove nothing about headers.
        try #require(s.method != .xray,
                     "synth-pred.cif is being read as a crystal structure")
        let h = try #require(s.header)
        #expect(h.resolution == nil,
                "a prediction reported a resolution of \(String(describing: h.resolution))")
        #expect(h.rFree == nil, "a prediction reported an R-free")
        #expect(h.depositionDate == nil,
                "a prediction reported a deposition date of \(h.depositionDate ?? "nil")")
        #expect(h.depositors.isEmpty,
                "a prediction reported \(h.depositors.count) depositor(s)")
    }

    /// **AND A HEADER THAT SAYS NOTHING SAYS SO.** `isEmpty` is what lets
    /// the panel tell "this file carries no header" from "the header is
    /// there and I did not read it" — the two look identical in a table.
    @Test("a file with no header is empty rather than blank")
    func emptyIsStated() throws {
        let crystal = try #require(try Self.structure("1atp").header)
        #expect(!crystal.isEmpty, "1ATP's header reads as empty")
        // A block stating nothing at all. Built here rather than looked for
        // among the fixtures, because every committed file states at least
        // a title — the synthetic prediction included, which is why it is
        // NOT empty and reporting it as empty would be the wrong answer.
        let nothing = PDBHeader.read(CIFDataBlock(name: "x", categories: [:]))
        #expect(nothing.isEmpty, "a header built from nothing reads as populated")
        #expect(nothing.depositors.isEmpty)
        #expect(nothing.citation == nil)
        let predicted = try #require(try Self.structure("synth-pred").header)
        #expect(!predicted.isEmpty,
                "the prediction states a title, so its header is not empty")
        #expect(predicted.title != nil)
    }
}
