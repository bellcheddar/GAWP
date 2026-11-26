import Testing
import Foundation
@testable import GAWPData

/// **GAWP CLAIMED TO READ `.pdb` AND COULD NOT.**
///
/// Marc: *"this is currently the standard alongside the new mmCIF, so make
/// sure it is fully supported throughout."* The PDB has served mmCIF as its
/// primary format since 2014, and every crystallographer's working directory
/// is still full of `.pdb`.
///
/// **VALIDATED AGAINST 112 REAL PDB FILES**, drawn from ten of Marc's other
/// projects — AlphaFold models, crystallographic depositions, NMR ensembles
/// and tool output, written by different producers over many years. Every
/// atom count matched an independent Python parse, exactly. They are not
/// committed (they belong to other projects), so what is asserted below runs
/// on the fixture; this note records that the reader has seen real files and
/// what happened, because a reader tested only on a fixture derived from
/// mmCIF has only ever seen its own assumptions.
///
/// Two things that sweep settled, both of which looked like defects first:
///
/// - Six files disagreed by an exact multiple — 10x, 21x, 25x. They are
///   MULTI-MODEL NMR ensembles, and GAWP reads every model into one
///   structure with a per-atom model number, as it does for mmCIF. My
///   comparison was counting the first model only.
/// - `show the ligand` selected nothing in 1ZVH. Its 208 HETATM records are
///   all water, so nothing is the right answer. In 4KRL, whose HETATMs are
///   NAG, MES, iodide and water, it selects the 56 NAG atoms and excludes
///   the buffer, the ion and the water.
///
/// THE FIXTURE IS DERIVED FROM THE mmCIF OF THE SAME ENTRY, by
/// `scripts/make-pdb-fixture.py`, which is what makes these tests possible:
/// the two files describe the same 660 atoms, so the PDB reader can be
/// checked against a reader that was already right rather than against my
/// expectations of it. A fixture with nothing to compare against proves only
/// that the reader does not crash.
@Suite("the PDB reader")
struct PDBReaderTests {

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    static func pdb() throws -> Structure {
        try PDBReader.read(contentsOf:
            root.appendingPathComponent("fixtures/pdb/1ubq.pdb"))
    }

    static func cif() throws -> Structure {
        try MMCIFReader().read(contentsOf:
            root.appendingPathComponent("fixtures/cif/1ubq.cif"))
    }

    @Test("it reads the same atoms as the mmCIF of the same entry")
    func matchesTheCIF() throws {
        let p = try Self.pdb(), c = try Self.cif()
        #expect(p.atomCount == c.atomCount,
                "pdb \(p.atomCount) atoms, cif \(c.atomCount)")
        #expect(p.residueCount == c.residueCount,
                "pdb \(p.residueCount) residues, cif \(c.residueCount)")
        #expect(p.id == c.id, "pdb id \(p.id), cif id \(c.id)")
    }

    /// **The coordinates, to the precision the format carries.** PDB writes
    /// three decimal places, so agreement is asserted to 0.001 Å rather than
    /// to the bit — a stricter test would fail on the format, not the reader.
    @Test("the coordinates agree")
    func coordinatesAgree() throws {
        let p = try Self.pdb(), c = try Self.cif()
        var worst: Float = 0
        for i in 0..<min(p.atomCount, c.atomCount) {
            worst = max(worst, abs(p.atoms.x[i] - c.atoms.x[i]))
            worst = max(worst, abs(p.atoms.y[i] - c.atoms.y[i]))
            worst = max(worst, abs(p.atoms.z[i] - c.atoms.z[i]))
        }
        #expect(worst <= 0.0011, "worst coordinate difference \(worst) Å")
    }

    @Test("B-factors and occupancies agree")
    func bFactorsAgree() throws {
        let p = try Self.pdb(), c = try Self.cif()
        var worstB: Float = 0, worstO: Float = 0
        for i in 0..<min(p.atomCount, c.atomCount) {
            worstB = max(worstB, abs(p.atoms.bFactor[i] - c.atoms.bFactor[i]))
            worstO = max(worstO, abs(p.atoms.occupancy[i] - c.atoms.occupancy[i]))
        }
        #expect(worstB <= 0.011, "worst B difference \(worstB)")
        #expect(worstO <= 0.011, "worst occupancy difference \(worstO)")
    }

    /// **Elements, which is where a column reader earns its keep.** `CA` is
    /// a carbon alpha in a residue and calcium as a metal, told apart by
    /// columns 77-78 and, when those are blank, by the name.
    @Test("elements agree with the mmCIF")
    func elementsAgree() throws {
        let p = try Self.pdb(), c = try Self.cif()
        var wrong = 0
        for i in 0..<min(p.atomCount, c.atomCount)
        where p.atoms.elementZ[i] != c.atoms.elementZ[i] { wrong += 1 }
        #expect(wrong == 0, "\(wrong) atoms have the wrong element")
    }

    @Test("waters are HETATM and the polymer is not")
    func hetatmFlag() throws {
        let p = try Self.pdb()
        let waters = p.residues.filter { $0.compID == "HOH" }
        #expect(waters.count == 58, "waters: \(waters.count)")
        for r in waters {
            #expect(p.atoms.isHetatm[r.atoms.lowerBound],
                    "a water is not flagged HETATM")
        }
        let first = try #require(p.residues.first)
        #expect(!p.atoms.isHetatm[first.atoms.lowerBound],
                "the first polymer atom is flagged HETATM")
    }

    @Test("the experimental method is read from EXPDTA")
    func method() throws {
        #expect(try Self.pdb().method == .xray,
                "EXPDTA X-RAY DIFFRACTION was not read")
    }

    /// **FIXED COLUMNS, NOT WHITESPACE.** The fields abut in real files, and
    /// a reader that splits on spaces loses the altLoc into the residue name
    /// and merges insertion codes. These are the lines that catch it.
    @Test("abutting fields are read by column")
    func fixedColumns() throws {
        let text = """
        ATOM   1234  CA AARG A 123A     11.111  22.222  33.333  0.50 25.00           C
        ATOM   1235  CA BARG A 123A     11.555  22.666  33.777  0.50 26.00           C
        """
        let s = try PDBReader.read(text)
        #expect(s.atomCount == 2, "atoms: \(s.atomCount)")
        #expect(s.residues.count == 1,
                "an altLoc pair became \(s.residues.count) residues")
        let r = try #require(s.residues.first)
        #expect(r.compID == "ARG", "compID read as \(r.compID)")
        #expect(r.authSeqID == 123, "seq read as \(String(describing: r.authSeqID))")
        #expect(r.insCode == "A", "insertion code \(String(describing: r.insCode))")
        #expect(s.atoms.altLoc[0] != s.atoms.altLoc[1],
                "both altLocs read the same")
        #expect(abs(s.atoms.x[0] - 11.111) < 0.001, "x: \(s.atoms.x[0])")
    }

    /// An insertion code distinguishes residues: `100` and `100A` are two
    /// residues, and a reader that drops the code merges them into one.
    @Test("an insertion code makes a separate residue")
    func insertionCodesSeparate() throws {
        let text = """
        ATOM      1  CA  GLY A 100       0.000   0.000   0.000  1.00  0.00           C
        ATOM      2  CA  GLY A 100A      1.000   0.000   0.000  1.00  0.00           C
        """
        let s = try PDBReader.read(text)
        #expect(s.residues.count == 2,
                "100 and 100A merged into \(s.residues.count) residue(s)")
    }

    @Test("a file with no coordinates is refused by name")
    func noAtoms() {
        #expect(throws: PDBReader.Failure.self) {
            try PDBReader.read("HEADER    NOTHING HERE\nEND\n")
        }
    }

    /// **THE LATIN-1 FALLBACK HAD NEVER RUN, and no test could have caught
    /// it by reading a fixture, because every fixture here is ASCII.**
    ///
    /// `try? String(…utf8) ?? String(…isoLatin1)` reads as "UTF-8, or
    /// Latin-1 if that fails" and is neither: `try?` claims the whole
    /// expression, so the `??` sees a non-optional left side and never
    /// evaluates the right one. The compiler says so, in a warning only the
    /// release build printed.
    ///
    /// A PDB file carrying a degree sign or an accented author name in a
    /// REMARK is valid Latin-1 and not valid UTF-8, and was refused as
    /// "not text GAWP can decode as a PDB entry" — a file the reader's own
    /// code was written to accept.
    @Test("a Latin-1 PDB file is read, not refused as unreadable")
    func latin1IsRead() throws {
        var bytes = try Data(contentsOf:
            Self.root.appendingPathComponent("fixtures/pdb/1ubq.pdb"))
        // 0xE9 is "é" in Latin-1 and an illegal lone continuation byte in
        // UTF-8, which is exactly the file this fallback exists for.
        bytes.insert(contentsOf: Array("REMARK   1 AUTHOR V".utf8) + [0xE9]
                     + Array("ZQUEZ\n".utf8), at: 0)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gawp-latin1-\(UUID().uuidString).pdb")
        try bytes.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        // The fixture is doing its job only if UTF-8 genuinely refuses it.
        #expect(String(data: bytes, encoding: .utf8) == nil,
                "the bytes decode as UTF-8, so the fallback is not reached")

        let s = try PDBReader.read(contentsOf: url)
        #expect(s.atomCount == 660, "atoms: \(s.atomCount)")
    }

    /// **The dispatch, not just the reader.** `StructureFile.read` is the one
    /// route; 12 call sites were doing their own extension check and would
    /// have kept refusing `.pdb` however good this reader was.
    @Test("StructureFile routes a pdb to this reader")
    func dispatchRoutesPDB() throws {
        let s = try StructureFile.read(contentsOf:
            Self.root.appendingPathComponent("fixtures/pdb/1ubq.pdb"))
        #expect(s.atomCount == 660, "atoms: \(s.atomCount)")
        #expect(StructureFile.readableExtensions.contains("pdb"),
                "pdb is not advertised as readable")
    }
}
