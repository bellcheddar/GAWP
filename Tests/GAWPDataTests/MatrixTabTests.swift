import Testing
import Foundation
@testable import GAWPData

/// **THE MARGIN PANEL'S THIRD TAB, FROM BOTH OF ITS SOURCES.**
///
/// Marc, 2026-12-02: *"Matrix: Aligned residue vs Scored residue matrix plot
/// from alphafold.com for modeled structures, for experimental structures,
/// this will display RSRZ vs residue"*. Two different files from two
/// different hosts, so two readers and one tab.
///
/// Both fixtures were fetched through GAWP's own audited path, under the
/// accession egress class, and committed — R7: no test here reaches the
/// network.
@Suite("the matrix tab's two sources")
struct MatrixTabTests {

    static func fixture(_ path: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(path)
        return try Data(contentsOf: url)
    }

    // MARK: - PAE

    /// **THE DIAGONAL IS THE PROOF THE MATRIX WAS READ CORRECTLY.**
    ///
    /// Aligning the structure on a residue and then scoring that same
    /// residue is zero by construction. A transposed read, a ragged row,
    /// or an off-by-one in the row-major indexing all survive a count of
    /// values and all break the diagonal. Measured on P69905: every
    /// diagonal entry is exactly 0.
    @Test("the PAE diagonal is zero, which a transposed read would not be")
    func paeDiagonal() throws {
        let pae = try PredictedAlignedError.read(
            try Self.fixture("fixtures/pae/AF-P69905-F1-pae.json"))
        #expect(pae.count == 142,
                "haemoglobin alpha is 142 residues, read \(pae.count)")
        #expect(pae.values.count == 142 * 142,
                "a \(pae.count)-residue matrix holds \(pae.values.count) values")
        for i in 0..<pae.count {
            // `String.init` on an optional Float is ambiguous and makes
            // the type checker give up rather than diagnose; describing it
            // is the form that compiles.
            let d = pae.value(aligned: i, scored: i)
            let shown = d.map { String(describing: $0) } ?? "nothing"
            #expect(d == 0, "residue \(i) against itself reads \(shown)")
        }
    }

    /// **THE MATRIX IS NOT SYMMETRIC, and a reader that symmetrised it
    /// would be wrong in a way no count could see.** Aligning on the first
    /// residue and scoring the last is a different question from the
    /// reverse. Measured: 17.0 Å one way, 10.0 Å the other.
    @Test("PAE is asymmetric, so which residue is aligned matters")
    func paeAsymmetric() throws {
        let pae = try PredictedAlignedError.read(
            try Self.fixture("fixtures/pae/AF-P69905-F1-pae.json"))
        let last = pae.count - 1
        let forward = try #require(pae.value(aligned: 0, scored: last))
        let backward = try #require(pae.value(aligned: last, scored: 0))
        #expect(forward != backward,
                "both directions read \(forward), so the matrix was symmetrised")
        #expect(pae.maximum == 31.75,
                "the file states its own ceiling; read \(pae.maximum)")
        #expect(pae.worst <= pae.maximum,
                "a value of \(pae.worst) exceeds the file's stated \(pae.maximum)")
    }

    /// Out of range asks a question the matrix cannot answer, and gets nil
    /// rather than a neighbour's value or a crash.
    @Test("an index outside the matrix returns nothing")
    func paeBounds() throws {
        let pae = try PredictedAlignedError.read(
            try Self.fixture("fixtures/pae/AF-P69905-F1-pae.json"))
        #expect(pae.value(aligned: -1, scored: 0) == nil)
        #expect(pae.value(aligned: 0, scored: pae.count) == nil)
        #expect(pae.value(aligned: pae.count, scored: 0) == nil)
    }

    /// **THE OLDER FILE LAYOUT still reads**, because a model downloaded
    /// two years ago is still a model and refusing it would look like a
    /// defect in the panel rather than in the file.
    @Test("the older residue1/residue2/distance layout reads too")
    func paeOldLayout() throws {
        let json = """
        [{"residue1": [1,1,2,2], "residue2": [1,2,1,2],
          "distance": [0, 5.5, 3.25, 0],
          "max_predicted_aligned_error": 31.75}]
        """
        let pae = try PredictedAlignedError.read(Data(json.utf8))
        #expect(pae.count == 2, "read \(pae.count) residues from a 2x2")
        #expect(pae.value(aligned: 0, scored: 1) == 5.5)
        #expect(pae.value(aligned: 1, scored: 0) == 3.25,
                "the older layout was symmetrised on the way in")
        #expect(pae.value(aligned: 0, scored: 0) == 0)
    }

    /// **R2: A FILE THAT IS NOT A MATRIX SAYS SO**, rather than drawing an
    /// empty grid that looks like a confident prediction.
    @Test("a JSON file with no matrix refuses and names the reason")
    func paeRefuses() throws {
        #expect(throws: PredictedAlignedError.Failure.noMatrix) {
            _ = try PredictedAlignedError.read(Data("{\"hello\": 1}".utf8))
        }
        #expect(throws: PredictedAlignedError.Failure.notJSON) {
            _ = try PredictedAlignedError.read(Data("not json".utf8))
        }
        let ragged = """
        [{"predicted_aligned_error": [[0, 1, 2], [3, 4]]}]
        """
        #expect(throws: PredictedAlignedError.Failure.ragged(expected: 2, got: 3)) {
            _ = try PredictedAlignedError.read(Data(ragged.utf8))
        }
    }

    // MARK: - RSRZ

    /// **VALUES, NOT FLAGS.** PDBe's `residuewise_outlier_summary` says
    /// which residues are RSRZ outliers and not what any residue's RSRZ
    /// is; a plot built from it is a scatter of ticks. The report carries
    /// the number: 354 residues on 1ATP, running −1.556 to 2.592.
    @Test("the validation report carries an RSRZ value per residue")
    func rsrzValues() throws {
        let report = try ValidationReport.read(
            try Self.fixture("fixtures/validation/1atp_validation.xml"))
        #expect(report.entryID == "1ATP",
                "read entry \(report.entryID ?? "none")")
        #expect(report.residues.count == 462,
                "read \(report.residues.count) modelled residues")
        let trace = report.rsrzTrace
        #expect(trace.count == 354,
                "\(trace.count) residues carry an RSRZ")
        let values = trace.compactMap(\.rsrz)
        let low = try #require(values.min()), high = try #require(values.max())
        #expect(low < -1.5 && low > -1.6, "the lowest RSRZ reads \(low)")
        #expect(high > 2.5 && high < 2.7, "the highest RSRZ reads \(high)")
    }

    /// **A NIL RSRZ AND A ZERO RSRZ ARE DIFFERENT FACTS.** 108 of 1ATP's
    /// residues carry no RSRZ at all, and a reader that defaulted them to
    /// zero would draw 108 points sitting on the ideal line — the most
    /// flattering possible lie about a structure's fit to its density.
    @Test("a residue with no RSRZ is nil and not zero")
    func rsrzAbsence() throws {
        let report = try ValidationReport.read(
            try Self.fixture("fixtures/validation/1atp_validation.xml"))
        let missing = report.residues.filter { $0.rsrz == nil }
        #expect(missing.count == 462 - 354,
                "\(missing.count) residues lack an RSRZ")
        #expect(!missing.isEmpty,
                "every residue carried one, so nil is never exercised")
        let zeroes = report.residues.filter { $0.rsrz == 0 }
        // One interpolated literal: a `+` chain is not a `Comment`.
        #expect(zeroes.count < missing.count,
                "\(zeroes.count) residues read exactly 0, which is what defaulting the \(missing.count) absent ones would produce")
    }

    /// The wwPDB's own threshold, counted the way the entry's PDB page
    /// counts it. 1ATP has exactly one residue above 2.
    @Test("outliers are counted at the wwPDB's own threshold")
    func outliers() throws {
        let report = try ValidationReport.read(
            try Self.fixture("fixtures/validation/1atp_validation.xml"))
        #expect(ValidationReport.rsrzOutlier == 2)
        #expect(report.outlierCount == 1,
                "1ATP has \(report.outlierCount) residues above RSRZ 2")
        let worst = try #require(
            report.rsrzTrace.max { ($0.rsrz ?? 0) < ($1.rsrz ?? 0) })
        #expect(worst.name == "GLU" && worst.number == 334
                && worst.chain == "E",
                "the worst residue reads \(worst.name) \(worst.number) of chain \(worst.chain)")
    }

    /// **RSCC COMES FREE WITH THE SAME FETCH**, and `STYLE.md` lists it as
    /// a colour property that nothing could supply from a coordinate file.
    @Test("the report also carries RSCC, which no coordinate file holds")
    func rscc() throws {
        let report = try ValidationReport.read(
            try Self.fixture("fixtures/validation/1atp_validation.xml"))
        let values = report.residues.compactMap(\.rscc)
        #expect(values.count == 462, "\(values.count) residues carry RSCC")
        let mean = values.reduce(0, +) / Float(values.count)
        #expect(mean > 0.9 && mean < 0.93, "the mean RSCC reads \(mean)")
        for r in report.residues {
            if let c = r.rscc {
                #expect(c >= -1 && c <= 1,
                        "\(r.name) \(r.number) has an RSCC of \(c), which is not a correlation")
            }
        }
    }

    /// **LOOKED UP THE WAY GAWP NAMES A RESIDUE**, by author chain and
    /// number, which is what `residue 334 of chain E` means everywhere
    /// else and what the panel will click with.
    @Test("a residue is found by author chain and number")
    func lookup() throws {
        let report = try ValidationReport.read(
            try Self.fixture("fixtures/validation/1atp_validation.xml"))
        let r = try #require(report.residue(chain: "E", number: 334))
        #expect(r.name == "GLU", "residue 334 of chain E reads \(r.name)")
        #expect(report.residue(chain: "Z", number: 1) == nil,
                "a chain the entry does not have was found anyway")
    }

    /// **R2 again:** a report with no modelled residue says so, because an
    /// empty plot and a plot of a structure with no density look the same.
    @Test("a report with no residues refuses rather than drawing nothing")
    func refusesEmpty() throws {
        let xml = "<wwPDB-validation-information><Entry pdbid=\"9xyz\"/>"
            + "</wwPDB-validation-information>"
        #expect(throws: ValidationReport.Failure.noResidues) {
            _ = try ValidationReport.read(Data(xml.utf8))
        }
    }

    /// **MODEL 1 ONLY.** An NMR ensemble repeats every residue once per
    /// model; a trace that plotted all of them would draw twenty
    /// overlapping curves and call it one.
    @Test("only the first model's residues are read")
    func firstModelOnly() throws {
        let xml = """
        <wwPDB-validation-information>
        <Entry pdbid="test"/>
        <ModelledSubgroup model="1" chain="A" resnum="1" resname="ALA" rsrz="0.5"/>
        <ModelledSubgroup model="2" chain="A" resnum="1" resname="ALA" rsrz="0.9"/>
        <ModelledSubgroup model="3" chain="A" resnum="1" resname="ALA" rsrz="1.3"/>
        </wwPDB-validation-information>
        """
        let report = try ValidationReport.read(Data(xml.utf8))
        #expect(report.residues.count == 1,
                "read \(report.residues.count) copies of one residue")
        #expect(report.residues.first?.rsrz == 0.5,
                "read model \(report.residues.first?.rsrz ?? -1)'s value")
    }

    /// **PDBe'S ENTRY-FILES PATH IS CASE-SENSITIVE, AND GAWP NORMALISES
    /// THE OTHER WAY.**
    ///
    /// `/pdbe/entry-files/download/1atp_validation.xml` is 162 kB;
    /// `/…/1ATP_validation.xml` is a 404. GAWP normalises a PDB accession
    /// to UPPER case everywhere, because that is how everyone writes one
    /// and how RCSB serves it — so the matrix tab asked for the
    /// upper-case name and the panel said "no matrix: HTTP 404" about an
    /// entry whose report exists.
    ///
    /// **THAT IS R2'S PLAUSIBLE WRONG ANSWER.** A 404 reads as "this
    /// entry has no validation report", so a reader concludes something
    /// about the structure when the only fact is that the question was
    /// spelled wrong. The requirement is declared on the endpoint rather
    /// than applied at the call site, so the next caller does not
    /// rediscover it.
    @Test("the validation report is asked for in the case its host wants")
    func validationIsLowercase() throws {
        let pdbe = try #require(
            Connectors.all.first { $0.id == "pdbe-validation" })
        let report = try #require(pdbe.endpoints.first { $0.id == "report" })
        #expect(report.lowercaseAccession,
                "the report endpoint does not ask for lower case")
        let url = try #require(pdbe.url(report, accession: "1ATP"))
        #expect(url.absoluteString.contains("1atp_validation.xml"),
                "an upper-case accession built \(url.absoluteString)")
        #expect(!url.absoluteString.contains("1ATP"),
                "the upper-case name survived into \(url.absoluteString)")
        // And the endpoints that do NOT declare it are untouched: RCSB
        // serves the upper-case name and lowercasing everything would
        // break them.
        let rcsb = try #require(Connectors.all.first { $0.id == "rcsb" })
        for endpoint in rcsb.endpoints where endpoint.path.contains("{accession}") {
            let built = try #require(rcsb.url(endpoint, accession: "1ATP"))
            #expect(built.absoluteString.contains("1ATP"),
                    "\(endpoint.id) lowercased an accession it should not: \(built.absoluteString)")
        }
    }

    /// **BOTH ENDPOINTS DECLARE THE ACCESSION EGRESS CLASS.** A four-letter
    /// entry id and a UniProt accession carry none of the user's data; a
    /// coordinate upload would be a different class entirely, and the
    /// declaration is what the ledger audits against.
    @Test("the two new endpoints send an accession and nothing else")
    func egress() throws {
        let afdb = try #require(
            Connectors.all.first { $0.id == "afdb" })
        let pae = try #require(afdb.endpoints.first { $0.id == "pae" })
        #expect(pae.egress == .accession,
                "the PAE endpoint declares \(pae.egress)")
        let pdbe = try #require(
            Connectors.all.first { $0.id == "pdbe-validation" })
        #expect(pdbe.host == "www.ebi.ac.uk",
                "it points at \(pdbe.host)")
        for e in pdbe.endpoints {
            #expect(e.egress == .accession,
                    "\(e.id) declares \(e.egress)")
            #expect(e.path.contains("{accession}"),
                    "\(e.id)'s path is \(e.path), which substitutes nothing")
        }
    }
}
