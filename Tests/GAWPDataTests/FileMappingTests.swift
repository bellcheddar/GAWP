import Testing
import Foundation
@testable import GAWPData

/// **THE SIFTS HOP, FOR DATA THAT WAS ALREADY ON DISK.**
///
/// `DomainAnnotations`' header table says Pfam *"needs the SIFTS hop"*, and
/// it does: Pfam answers in UniProt positions and a figure is drawn in
/// residues. What the table does not say is that the hop was usually a
/// request for something the coordinate file already carried —
/// `_struct_ref` names the database entry and `_struct_ref_seq` aligns this
/// chain's residues to that entry's positions.
///
/// Neither category appeared anywhere in `Sources/` until 2026-12-15. This
/// suite is the measurement of what reading them buys, and it is a TEST
/// rather than a table in `BUILD.md` for the reason §4 of that file now
/// gives about itself: a table is a snapshot of the day it was typed, and a
/// fixture added next month would never appear in it.
///
/// Every number below is computed from `fixtures/cif/` on the run, so the
/// suite cannot drift from the corpus. R7 is satisfied by construction:
/// nothing here touches the network, which is the entire point.
@Suite("the UniProt mapping the file already carries")
struct FileMappingTests {

    static func root() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    static func fixtures() throws -> [(name: String, url: URL)] {
        let dir = root().appendingPathComponent("fixtures/cif")
        return try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasSuffix(".cif") }
            .sorted()
            .map { (String($0.dropLast(4)), dir.appendingPathComponent($0)) }
    }

    static func load(_ url: URL) throws -> Structure {
        try MMCIFReader().read(contentsOf: url)
    }

    /// **THE COVERAGE, REGENERATED.** How much of the committed corpus can
    /// answer "which UniProt entry, and which positions" with no network.
    ///
    /// The assertion is a FLOOR, not the measured number: a fixture added
    /// later should not fail this, and a fixture that stops being read
    /// should. When it was written the corpus gave 26 of 30 files and 50
    /// segments, so twenty files and forty segments is a floor with room
    /// under it and well clear of zero — which is what the reader returned
    /// the day before.
    @Test("most of the corpus maps to UniProt with no network at all")
    func coverageOverTheCorpus() throws {
        var withMapping = 0, segments = 0, total = 0
        var without: [String] = []
        for (name, url) in try Self.fixtures() {
            total += 1
            let s = try Self.load(url)
            if let m = s.fileMapping, !m.segments.isEmpty {
                withMapping += 1
                segments += m.segments.count
            } else {
                without.append(name)
            }
        }
        let why = "\(withMapping) of \(total) fixtures carry a UniProt "
            + "mapping in the file, \(segments) segments; the ones without "
            + "are \(without)"
        #expect(withMapping >= 20, "\(why)")
        #expect(segments >= 40, "\(why)")

        // **AND THE ONES WITHOUT, NAMED.** A count alone would hide a
        // regression that lost a protein entry and gained a nucleic one.
        // Both state no UniProt reference at all, and both are
        // nucleic-acid entries.
        //
        // `synth-pred` was a third until 2026-12-16, when Marc ruled the
        // synthetic fixtures out of the sample menu and they moved to
        // `fixtures/synthetic/`. This suite reads `fixtures/cif`, which is
        // the shipped corpus, so a fixture that is no longer shipped is no
        // longer one of its entries -- and the predicted model was the
        // only reason this list ever mentioned one. The comment above it
        // said "these four" while the list held three, which is how long
        // prose survives a change to the thing it describes.
        for name in ["1bna", "1ehz"] {
            let missing = "\(name) is expected to carry no UniProt "
                + "reference; the ones without are \(without)"
            #expect(without.contains(name), "\(missing)")
        }
    }

    /// **THE EIGHTEEN THAT WOULD BE MISPLACED, which is the whole reason
    /// the hop exists.**
    ///
    /// A domain comes back from Pfam in UniProt positions. Where a chain's
    /// author numbering and its UniProt numbering agree, reading one as the
    /// other is wrong and invisible. Where they do not, it puts the chip on
    /// a different part of the protein — and still looks perfectly
    /// reasonable, which is why it has to be measured rather than noticed.
    ///
    /// These offsets are read off the deposited files, so they are facts
    /// about the corpus and not about this code. 6lu7 is the sharpest: it
    /// is a cleavage product of a polyprotein, so residue 1 of the chain is
    /// position 3264 of the entry.
    @Test("the frames differ on the chains where a figure would be wrong")
    func framesThatDiffer() throws {
        // fixture → (chain, accession, author start, UniProt start)
        let known: [String: (String, String, Int, Int)] = [
            "1d3z": ("A", "P62988", 1, 136),
            "1hvr": ("A", "P04585", 1, 57),
            "1ppn": ("A", "P00784", 1, 134),
            "1sup": ("A", "P00782", 1, 108),
            "2f6j": ("A", "Q7Z7D6", 6, 2583),
            "6lu7": ("A", "P0DTD1", 1, 3264),
        ]
        for (name, want) in known.sorted(by: { $0.key < $1.key }) {
            let url = Self.root()
                .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif")
            let s = try Self.load(url)
            guard let m = s.fileMapping else {
                Issue.record("\(name) has no file mapping at all")
                continue
            }
            let seg = m.segments.first {
                $0.authorChainID == want.0 && $0.uniprot == want.1
            }
            guard let seg else {
                let got = m.segments.map { "\($0.authorChainID)/\($0.uniprot)" }
                let none = "\(name) has no \(want.0)/\(want.1) segment; "
                    + "it has \(got)"
                Issue.record("\(none)")
                continue
            }
            let why = "\(name) chain \(want.0): author "
                + "\(seg.authorStart ?? -1) = UniProt \(seg.uniprotStart), "
                + "expected author \(want.2) = UniProt \(want.3)"
            #expect(seg.authorStart == want.2, "\(why)")
            #expect(seg.uniprotStart == want.3, "\(why)")
            let differs = "\(name) is in this list because its frames "
                + "DIFFER; if they now agree the list is wrong, not the file"
            #expect(seg.uniprotStart != seg.authorStart, "\(differs)")
        }
    }

    /// **ONE AUTHOR CHAIN, TWO PROTEINS.** 2rh1 is β2AR with T4 lysozyme
    /// spliced into the third intracellular loop, and the file puts both in
    /// chain A. A viewer that takes one chain to be one protein annotates
    /// the tag as the target, which is the failure `SiftsMapping.accessions`
    /// was written against — this proves the file-derived mapping reaches
    /// the same answer as a fetched one.
    @Test("a fusion construct keeps both of its proteins")
    func theFusion() throws {
        let s = try Self.load(Self.root()
            .appendingPathComponent("fixtures/cif/2rh1.cif"))
        guard let m = s.fileMapping else {
            Issue.record("2rh1 has no file mapping")
            return
        }
        let accs = m.accessions(authorChain: "A")
        #expect(accs.count == 2,
                "chain A of 2rh1 is a fusion; got \(accs)")
        #expect(accs.contains("P07550"), "the receptor, got \(accs)")
        #expect(accs.contains("P00720"), "the lysozyme, got \(accs)")
    }

    /// **WHAT THE FILE DOES NOT STATE IS NIL, NOT ZERO.**
    ///
    /// `identity` and `coverage` were non-optional and defaulted to 0 for a
    /// missing value. A file-derived segment would then have reported "0%
    /// identity" — which reads as a failed alignment rather than as
    /// silence, and `EntityResolver.report` printed exactly that string.
    @Test("a file-derived segment does not claim 0% identity")
    func silenceIsNotZero() throws {
        let s = try Self.load(Self.root()
            .appendingPathComponent("fixtures/cif/1hvr.cif"))
        guard let seg = s.fileMapping?.segments.first else {
            Issue.record("1hvr has no file mapping")
            return
        }
        #expect(seg.source == .structRef,
                "a mapping out of the file is not labelled as from SIFTS")
        let noID = "_struct_ref_seq states no identity; got "
            + String(describing: seg.identity)
        #expect(seg.identity == nil, "\(noID)")
        let noCov = "_struct_ref_seq states no coverage; got "
            + String(describing: seg.coverage)
        #expect(seg.coverage == nil, "\(noCov)")
    }

    /// **THE TRANSLATION ITSELF, both ways, on a chain whose frames
    /// differ.** The mapping is only useful if it round-trips: a UniProt
    /// position becomes a label residue and comes back the same number.
    @Test("the mapping translates and round-trips")
    func translation() throws {
        let s = try Self.load(Self.root()
            .appendingPathComponent("fixtures/cif/1hvr.cif"))
        guard let m = s.fileMapping else {
            Issue.record("1hvr has no file mapping")
            return
        }
        // 1hvr chain A: label 1 is UniProt 57, so UniProt 82 is label 26.
        guard let up = m.uniprotNumber(labelSeq: 26, authorChain: "A") else {
            Issue.record("label 26 of chain A maps to no UniProt position")
            return
        }
        #expect(up.accession == "P04585", "got \(up.accession)")
        #expect(up.number == 82, "label 26 → UniProt \(up.number), want 82")
        let back = m.labelSeq(uniprotNumber: up.number,
                              accession: up.accession, authorChain: "A")
        #expect(back == 26, "UniProt 82 → label \(back ?? -1), want 26")

        // **AND IT REFUSES WHAT IT DOES NOT COVER.** A position past the
        // segment must come back nil rather than extrapolate: an
        // out-of-range answer is how a domain gets drawn on residues the
        // entry does not have.
        let farOut = m.labelSeq(uniprotNumber: 5000, accession: "P04585",
                                authorChain: "A")
        #expect(farOut == nil,
                "a UniProt position outside the segment was extrapolated")
        #expect(m.uniprotNumber(labelSeq: 9999, authorChain: "A") == nil,
                "a label residue outside the segment was extrapolated")
    }

    /// **THE WHOLE PATH, OFFLINE: a Pfam domain landing on residues.**
    ///
    /// The mapping is only worth having if `DomainAnnotations.assign` —
    /// the function the Domains button's colours come from — accepts it.
    /// It takes a `SiftsMapping` and does not care which source built it,
    /// so this drives the real function with a real fixture and a domain
    /// in real UniProt positions, with nothing stubbed but the Pfam reply
    /// that would have come over the network.
    ///
    /// 1hvr is HIV-1 protease: chain A residue 1 is UniProt position 57,
    /// so the protease domain at UniProt 69–145 must land on residues
    /// 13–89 and NOT on 69–145. Getting that wrong is the failure
    /// `DomainAnnotations`' header table was written to prevent, and
    /// before this suite nothing exercised it with a mapping out of a file.
    @Test("a Pfam domain reaches the right residues with no network")
    func domainsLandOnResidues() throws {
        let s = try Self.load(Self.root()
            .appendingPathComponent("fixtures/cif/1hvr.cif"))
        guard let m = s.fileMapping else {
            Issue.record("1hvr has no file mapping")
            return
        }
        let domain = PfamDomain(accession: "PF00077", name: "Retroviral "
                               + "aspartyl protease", type: "domain",
                               integrated: nil, fragments: [69...145])
        let assigned = DomainAnnotations.assign([domain], to: s, using: m)
        #expect(!assigned.isEmpty,
                "the domain reached no residue at all")

        // Which residues got it, by their AUTHOR numbers, which is what a
        // reader sees in the sequence ruler.
        var authors: [Int] = []
        for (index, label) in assigned where label == domain.label {
            if let n = s.residues[index].authSeqID { authors.append(n) }
        }
        authors.sort()
        let got = "author residues \(authors.first ?? -1)–"
            + "\(authors.last ?? -1), \(authors.count) of them"
        #expect(authors.first == 13, "\(got)")
        #expect(authors.last == 89, "\(got)")

        // **THE CONTROL, which is the whole point.** Had the UniProt
        // positions been read as residue numbers — the mistake the SIFTS
        // hop exists to prevent — the domain would start at 69. It must
        // not, and 69 is inside the structure so the check is real rather
        // than vacuous.
        let has69 = s.residues.contains { $0.authSeqID == 69 }
        let vacuous = "1hvr has no residue 69, so this control proves "
            + "nothing; pick another"
        #expect(has69, "\(vacuous)")
        let untranslated = "the domain starts where the UNIPROT range "
            + "starts, so the positions were never translated"
        #expect(authors.first != 69, "\(untranslated)")
    }

    /// **A REFERENCE TO A DATABASE THAT IS NOT UNIPROT IS NOT A UNIPROT
    /// ACCESSION.** `db_name` is `PDB`, `NOR`, `GB` and others as well as
    /// `UNP`, and taking those accessions as UniProt would key an InterPro
    /// request on a PDB id. Driven through the constructor rather than a
    /// fixture, because the corpus may not contain the case and a check
    /// that depends on that is a check that can quietly stop running.
    @Test("only UniProt references become UniProt segments")
    func onlyUniProt() {
        let refs: [(id: String, db: String?, code: String?,
                    accession: String?, entity: String?)] = [
            ("1", "PDB", "1ABC", "1ABC", "1"),
            ("2", "NOR", "NOR00001", "NOR00001", "1"),
            ("3", "UNP", "UBC_HUMAN", "P0CG48", "1"),
        ]
        let segs: [(refID: String?, chain: String?,
                    labelStart: Int?, labelEnd: Int?,
                    authorStart: Int?, authorEnd: Int?,
                    dbStart: Int?, dbEnd: Int?)] = [
            ("1", "A", 1, 10, 1, 10, 1, 10),
            ("2", "A", 11, 20, 11, 20, 1, 10),
            ("3", "A", 21, 96, 21, 96, 609, 684),
        ]
        let m = SiftsMapping.fromStructRef(refs: refs, segs: segs,
                                           pdbID: "test")
        guard let m else {
            Issue.record("the UniProt row alone should still give a mapping")
            return
        }
        let only = m.segments.map(\.uniprot)
        #expect(m.segments.count == 1, "got \(only)")
        #expect(m.segments.first?.uniprot == "P0CG48")

        // And with no UniProt row at all there is no mapping, rather than an
        // empty one that reads as "this chain maps to nothing".
        let nonUNP = SiftsMapping.fromStructRef(
            refs: Array(refs.prefix(2)), segs: Array(segs.prefix(2)),
            pdbID: "test")
        #expect(nonUNP == nil,
                "a file with no UNP reference produced a mapping anyway")
    }

    /// **AND A ROW THE FILE LEAVES BLANK IS SKIPPED, NOT GUESSED.** mmCIF
    /// writes `?` for "not stated" and `.` for "not applicable", and both
    /// are values rather than names: a segment built from them would carry
    /// a chain called "?" and ranges of zero.
    @Test("an unstated row is skipped rather than invented")
    func unstatedRows() {
        let refs: [(id: String, db: String?, code: String?,
                    accession: String?, entity: String?)] = [
            ("1", "UNP", "A_HUMAN", "P00001", "1"),
            ("2", "UNP", "B_HUMAN", "?", "1"),
        ]
        let segs: [(refID: String?, chain: String?,
                    labelStart: Int?, labelEnd: Int?,
                    authorStart: Int?, authorEnd: Int?,
                    dbStart: Int?, dbEnd: Int?)] = [
            ("1", "A", 1, 50, 1, 50, 1, 50),
            ("1", "?", 1, 50, 1, 50, 1, 50),       // no chain
            ("1", "B", nil, nil, 1, 50, 1, 50),    // no label range
            ("2", "C", 1, 50, 1, 50, 1, 50),       // accession was `?`
        ]
        let m = SiftsMapping.fromStructRef(refs: refs, segs: segs,
                                           pdbID: "test")
        guard let m else {
            Issue.record("the one complete row should still give a mapping")
            return
        }
        let shown = m.segments.map { "\($0.authorChainID)/\($0.uniprot)" }
        #expect(m.segments.count == 1, "got \(shown)")
        #expect(m.segments.first?.authorChainID == "A")
    }
}
