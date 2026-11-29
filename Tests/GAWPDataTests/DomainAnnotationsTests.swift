import Testing
import Foundation
@testable import GAWPData

/// **PFAM, KLIFS AND GPCRDB, against responses the services actually sent.**
///
/// Each fixture is a recording made on 2026-11-29 with Marc's per-action
/// consent, not a shape written from memory — see
/// `fixtures/recorded/README.md`. The point of that distinction is this
/// suite: if a field name were guessed wrong, these tests would pass against
/// my own mistake and the panels would be empty against the live services.
@Suite("the three database sources")
struct DomainAnnotationsTests {

    static func data(_ name: String) throws -> Data {
        var dir = URL(fileURLWithPath: #filePath)
        dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
        dir.deleteLastPathComponent()
        return try Data(contentsOf: dir
            .appendingPathComponent("fixtures/recorded/\(name)"))
    }

    // MARK: Pfam

    @Test("the β2AR's Pfam domain is read, with its range")
    func pfam() throws {
        let domains = try Pfam.parse(Self.data("pfam.entries.P07550.json"))
        #expect(domains.count == 1, "parsed \(domains.count) domains")
        let d = try #require(domains.first)
        #expect(d.accession == "PF00001")
        #expect(d.name == "7 transmembrane receptor (rhodopsin family)", "name came back '\(d.name)'")
        #expect(d.type == "domain", "type came back '\(d.type)'")
        #expect(d.integrated == "IPR000276", "integrated came back '\(d.integrated ?? "nil")'")
        #expect(d.fragments == [50...326], "fragments came back \(d.fragments)")
    }

    /// **A DISCONTINUOUS DOMAIN IS ONE ENTRY WITH SEVERAL FRAGMENTS**, and
    /// reading only the first would silently shorten it. P07550's domain is
    /// continuous, so this is the synthetic case — the shape is InterPro's,
    /// the split is made up, and that is the honest way round.
    @Test("a split domain keeps both of its fragments")
    func pfamDiscontinuous() throws {
        let json = """
        {"results":[{"metadata":{"accession":"PF99999","name":"Split",
          "source_database":"pfam","type":"domain","integrated":null},
          "proteins":[{"accession":"p00000","entry_protein_locations":[
            {"fragments":[{"start":10,"end":40,"dc-status":"N_TERMINAL_DISC"},
                          {"start":80,"end":120,"dc-status":"C_TERMINAL_DISC"}]}]}]}]}
        """
        let domains = try Pfam.parse(Data(json.utf8))
        #expect(domains.first?.fragments == [10...40, 80...120], "fragments came back \(domains.first?.fragments ?? [])")
    }

    // MARK: KLIFS

    @Test("1ATP is PKACa, DFG-in, aC-in, on chain E")
    func klifsStructure() throws {
        let rows = try Klifs.parseStructures(Self.data("klifs.structures.1atp.json"))
        let s = try #require(rows.first)
        #expect(s.structureID == 5902, "structure_ID came back \(s.structureID)")
        #expect(s.kinase == "PKACa", "kinase came back '\(s.kinase)'")
        #expect(s.chain == "E", "chain came back '\(s.chain)' — 1ATP's kinase is E, not A")
        #expect(s.dfg == "in" && s.alphaCHelix == "in", "DFG \(s.dfg ?? "nil"), aC \(s.alphaCHelix ?? "nil")")
        #expect(s.ligand == "ATP", "ligand came back '\(s.ligand ?? "nil")'")
        #expect(s.summary == "PKACa · DFG-in · αC-in", "summary reads '\(s.summary)'")
    }

    /// **EIGHTY-FIVE POSITIONS, AND THEY ARE AUTHOR NUMBERS.** This is the
    /// one source that needs no SIFTS hop; translating it would be a second
    /// translation of an already-translated number.
    @Test("the pocket is 85 positions in author numbering")
    func klifsPocket() throws {
        let pocket = try Klifs.parsePocket(Self.data("klifs.residues.5902.json"))
        #expect(pocket.count == 85, "parsed \(pocket.count) positions, not 85")
        #expect(pocket.first?.label == "I.1" && pocket.first?.residue == 47,
                "the first position is \(pocket.first?.label ?? "nil") at \(pocket.first?.residue.map(String.init) ?? "nil")")
        // 1ATP's kinase domain runs from the 40s; a UniProt position would
        // not. The numbers landing in the model's own range is the check
        // that no hop is wanted.
        let numbers = pocket.compactMap(\.residue)
        #expect(numbers.allSatisfy { $0 > 40 && $0 < 350 }, "positions run \(numbers.min() ?? 0)–\(numbers.max() ?? 0), which is not 1ATP's author numbering")
        // And they group into the subpockets a kinase person names.
        let regions = Set(pocket.map(\.region))
        #expect(regions.contains("g.l"), "no glycine-rich loop among \(regions.sorted())")
        #expect(regions.count > 5, "only \(regions.count) subpockets")
    }

    /// **`Xray_position` IS A STRING AND CAN BE `_`.** A position the model
    /// does not contain must come back nil, not zero and not dropped:
    /// dropping would shift every position after it.
    @Test("a missing pocket position is nil, not a number and not dropped")
    func klifsGaps() throws {
        let json = """
        [{"index":1,"Xray_position":"47","KLIFS_position":"I.1"},
         {"index":2,"Xray_position":"_","KLIFS_position":"I.2"},
         {"index":3,"Xray_position":"49","KLIFS_position":"I.3"}]
        """
        let pocket = try Klifs.parsePocket(Data(json.utf8))
        #expect(pocket.count == 3, "a gap was dropped: \(pocket.count) positions")
        #expect(pocket[1].residue == nil, "the gap came back \(pocket[1].residue.map(String.init) ?? "nil")")
        #expect(pocket[2].residue == 49, "the position after the gap shifted")
    }

    // MARK: GPCRdb

    /// Keyed by the UniProt ENTRY NAME lowercased, not the accession — which
    /// is the easy mistake and gives a 404.
    @Test("the protein name is the entry name lowercased")
    func gpcrdbName() {
        #expect(GPCRdb.proteinName(uniprotEntryName: "ADRB2_HUMAN") == "adrb2_human")
    }

    @Test("the generic numbering and the segments are read")
    func gpcrdb() throws {
        let residues = try GPCRdb.parse(Self.data("gpcrdb.residues.adrb2_human.json"))
        #expect(!residues.isEmpty, "parsed nothing")
        let tm3 = residues.filter { $0.segment == "TM3" }
        #expect(tm3.count == 36, "TM3 came back \(tm3.count) residues, not 36")
        #expect(tm3.first?.sequenceNumber == 102, "TM3 starts at \(tm3.first?.sequenceNumber ?? 0)")
        #expect(tm3.first?.genericNumber == "3.21x21", "the first TM3 generic number is '\(tm3.first?.genericNumber ?? "nil")'")
        // Outside the helices there is no generic number, and nil is the
        // right answer rather than an invented one.
        #expect(residues.contains { $0.segment == "N-term" && $0.genericNumber == nil },
                "every residue carried a generic number, including the N-terminus")
        let segments = GPCRdb.segments(residues)
        #expect(segments.map(\.name).prefix(2) == ["N-term", "TM1"], "segments came back \(segments.map(\.name))")
        #expect(segments.contains { $0.name == "H8" }, "no helix 8 among \(segments.map(\.name))")
    }
}
