import Testing
import Foundation
@testable import GAWPData
import GAWPGrammar

/// **WRITING COORDINATES OUT, AND REFUSING WHAT PDB CANNOT HOLD.**
///
/// Marc picked this off fable's E.7 list on 2026-11-27: *"write what you have
/// selected out to a file you can open in PyMOL or send to someone"*. GAWP
/// could write pictures and scripts and not a single coordinate.
///
/// The check that matters is the ROUND TRIP: a file is only written correctly
/// if reading it back gives the same atoms in the same places. Counting lines
/// would pass on a file with every column shifted by one.
@Suite("coordinates out, and PDB's own limits")
struct CoordinateWriterTests {

    private func cif(_ name: String) throws -> Structure {
        try StructureFile.read(contentsOf: URL(fileURLWithPath:
            FileManager.default.currentDirectoryPath + "/fixtures/" + fixtureSubdirectory(name) + "/" + name))
    }

    private func select(_ phrase: String, _ s: Structure) throws -> Selection {
        let st = try Canon.parse("select " + phrase)
        return try SelectionEngine(structure: s).resolve(st.object!)
    }

    private func tmp(_ ext: String) -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("gawp-write-\(UUID().uuidString).\(ext)")
    }

    /// **READ BACK, NOT COUNTED.** Both formats, over a ligand and over a
    /// polymer chain, comparing every coordinate to three decimals — which
    /// is all a PDB file carries, and the reason the comparison is to 1 mÅ
    /// rather than to Float equality.
    @Test("what is written reads back as the same atoms", arguments: [
        ("the ligand", CoordinateWriter.Format.pdb),
        ("the ligand", .cif),
        ("the protein", .pdb),
        ("the protein", .cif),
        ("the water", .pdb),
    ])
    func roundTrip(_ phrase: String,
                   _ format: CoordinateWriter.Format) throws {
        let s = try cif("1atp.cif")
        let sel = try select(phrase, s)
        #expect(sel.count > 0)
        let url = tmp(format.rawValue)
        defer { try? FileManager.default.removeItem(at: url) }
        let text = try CoordinateWriter.text(s, selection: sel, as: format,
                                             title: s.id)
        try text.write(to: url, atomically: true, encoding: .utf8)

        let back = try StructureFile.read(contentsOf: url)
        #expect(back.atomCount == sel.count,
                "wrote \(sel.count) atoms, read back \(back.atomCount)")

        let wanted = sel.atomIndices.sorted()
        for (i, a) in wanted.enumerated() where i < back.atomCount {
            let dx = abs(back.atoms.x[i] - s.atoms.x[a])
            let dy = abs(back.atoms.y[i] - s.atoms.y[a])
            let dz = abs(back.atoms.z[i] - s.atoms.z[a])
            let moved = max(dx, max(dy, dz))
            #expect(moved < 0.0011,
                    "atom \(i) moved \(moved) Å through \(format.rawValue)")
            #expect(back.atomName(i) == s.atomName(a),
                    "atom \(i) is called \(back.atomName(i)), was \(s.atomName(a))")
            #expect(back.atoms.elementZ[i] == s.atoms.elementZ[a],
                    "atom \(i) changed element through \(format.rawValue)")
        }
    }

    /// **THE AUTHOR'S RESIDUE NUMBERING SURVIVES, which is the one thing
    /// that must.** A serial is an index into the file and means nothing
    /// outside it; `Lys72` is how a biologist refers to the protein, and a
    /// chemist told "Lys72" has to find Lys72 in the file they were sent.
    @Test("residue numbering and chain names come through")
    func numberingSurvives() throws {
        let s = try cif("1atp.cif")
        let sel = try select("the ligand", s)
        let url = tmp("pdb")
        defer { try? FileManager.default.removeItem(at: url) }
        try CoordinateWriter.text(s, selection: sel, as: .pdb, title: s.id)
            .write(to: url, atomically: true, encoding: .utf8)
        let back = try StructureFile.read(contentsOf: url)

        let wasFirst = s.residue(ofAtom: sel.atomIndices.sorted()[0])
        let isFirst = try #require(back.residues.first)
        #expect(isFirst.compID == wasFirst.compID)
        #expect(isFirst.authSeqID == wasFirst.authSeqID,
                "residue \(wasFirst.authSeqID ?? -1) came back as \(isFirst.authSeqID ?? -1)")
        #expect(back.chains.first?.authAsymID
                    == s.chains[wasFirst.chainIndex].authAsymID)
    }

    /// **A PDB RECORD IS FIXED-WIDTH, and every column here is a place
    /// another program reads a fixed slice from.**
    ///
    /// The atom NAME's alignment is the part everyone gets wrong: `CA` the
    /// calcium sits in columns 13-14 and `CA` the alpha carbon in 14-15, and
    /// a reader that treats them alike cannot tell an ion from a backbone
    /// atom. Checked by the columns rather than by reading the file back,
    /// because GAWP's own reader could be wrong in the same direction.
    @Test("the columns are where the format says")
    func theColumns() throws {
        let s = try cif("1atp.cif")
        let sel = try select("the protein", s)
        let text = try CoordinateWriter.text(s, selection: sel, as: .pdb)
        let records = text.split(separator: "\n").filter {
            $0.hasPrefix("ATOM  ") || $0.hasPrefix("HETATM")
        }
        #expect(records.count == sel.count)
        let wanted = sel.atomIndices.sorted()
        for (i, line) in records.enumerated() {
            let c = Array(line)
            #expect(c.count == 80, "a record is \(c.count) columns wide")
            // **EACH COLUMN AGAINST ITS OWN VALUE, NOT AGAINST "IS IT A
            // NUMBER".** The first version of this check asked only whether
            // columns 31-38 parsed as a Double — and a record shifted one
            // column to the left still does: ` 16.223` plus the first digit
            // of y reads as ` 16.2238`. Planting that shift passed this test
            // and the round trip both, because GAWP's own reader splits
            // generously where PyMOL reads a fixed slice. A check that
            // cannot fail for the defect it is named after.
            let a = wanted[i]
            for (start, want) in [(30, s.atoms.x[a]), (38, s.atoms.y[a]),
                                  (46, s.atoms.z[a])] {
                let field = String(c[start..<(start + 8)])
                    .trimmingCharacters(in: .whitespaces)
                guard let got = Double(field) else {
                    Issue.record("columns \(start + 1)-\(start + 8) read `\(field)`")
                    continue
                }
                #expect(abs(got - Double(want)) < 0.0011,
                        "columns \(start + 1)-\(start + 8) read \(got), the atom is at \(want)")
            }
            // Columns 55-60 and 61-66, the same way.
            for (start, want) in [(54, s.atoms.occupancy[a]),
                                  (60, s.atoms.bFactor[a])] {
                let field = String(c[start..<(start + 6)])
                    .trimmingCharacters(in: .whitespaces)
                #expect(Double(field).map { abs($0 - Double(want)) < 0.011 }
                            == true,
                        "columns \(start + 1)-\(start + 6) read `\(field)`, want \(want)")
            }
            // 77-78 is the element, and a file without it is one other
            // viewers guess their way through.
            let element = String(c[76..<78]).trimmingCharacters(in: .whitespaces)
            #expect(!element.isEmpty, "no element in columns 77-78")
            #expect(Element.number(element) > 0,
                    "columns 77-78 read `\(element)`, which is not an element")
        }
        // An alpha carbon starts in column 14; a two-letter element's atom
        // name starts in column 13.
        let ca = records.first { String(Array($0)[12..<16]) == " CA " }
        #expect(ca != nil, "no ` CA ` in columns 13-16 of any record")
    }

    /// **A TER BETWEEN CHAINS**, without which PyMOL draws a bond from the
    /// last atom of one chain to the first atom of the next — a figure with
    /// a covalent link that is not in the structure.
    @Test("chains are separated")
    func chainsAreSeparated() throws {
        let s = try cif("1atp.cif")
        let sel = try select("the protein", s)
        let text = try CoordinateWriter.text(s, selection: sel, as: .pdb)
        let ters = text.split(separator: "\n").filter { $0.hasPrefix("TER") }
        var chains = Set<Int>()
        for a in sel.atomIndices { chains.insert(s.residue(ofAtom: a).chainIndex) }
        #expect(ters.count == chains.count - 1,
                "\(chains.count) chains and \(ters.count) TER record(s)")
    }

    /// **WHAT PDB CANNOT HOLD IS REFUSED, NOT TRUNCATED.**
    ///
    /// Every other tool in the field wraps the serial round or renames the
    /// chain silently, and the file that comes out is readable and wrong.
    /// R2 and the rule against a plausible wrong answer say the same thing:
    /// a structure PDB cannot represent is a refusal that names `cif`.
    @Test("PDB's limits are refusals with somewhere to go")
    func theLimitsRefuse() throws {
        let s = try cif("1atp.cif")
        let sel = try select("the ligand", s)
        // 1ATP fits, so nothing is refused.
        #expect(CoordinateWriter.pdbRefusal(s, selection: sel) == nil)

        // **A SELECTION OF 100,000 ATOMS DOES NOT FIT FIVE COLUMNS.** Built
        // by hand rather than by finding a capsid fixture, because the
        // limit is about the count and not about any particular structure.
        var huge = Selection(universe: 100_001)
        for i in 0..<100_001 { huge.insert(i) }
        let refusal = CoordinateWriter.pdbRefusal(s, selection: huge)
        #expect(refusal != nil, "100,001 atoms were accepted as PDB")
        #expect(refusal?.reason.contains("cif") == true,
                "the refusal does not say what to do instead: \(refusal?.reason ?? "nothing")")
        // And `text` throws rather than writing it.
        #expect(throws: CoordinateWriter.Refusal.self) {
            _ = try CoordinateWriter.text(s, selection: huge, as: .pdb)
        }
        // cif has no such limit, so it must NOT refuse.
        #expect(throws: Never.self) {
            _ = try CoordinateWriter.text(s, selection: sel, as: .cif)
        }
    }

    /// The element symbol for an atomic number, which nothing could ask for
    /// until a writer needed one. Built from the same table the reader uses,
    /// so the two cannot disagree.
    @Test("every element reads back as itself")
    func elementsRoundTrip() {
        for symbol in ["H", "C", "N", "O", "S", "P", "MG", "ZN", "FE", "SE",
                       "CL", "CA", "NA", "K", "I", "W", "U"] {
            let z = Element.number(symbol)
            #expect(z > 0, "\(symbol) is not in the table")
            #expect(Element.symbol(z) == symbol,
                    "\(symbol) → \(z) → \(Element.symbol(z) ?? "nothing")")
        }
        // 0 is "the file did not say", and a writer must not invent carbon.
        #expect(Element.symbol(0) == nil)
    }
}
