import Testing
import Foundation
@testable import GAWPData

/// **UNIPROT'S FEATURES, PLACED ON A REAL MODEL, OFFLINE.**
///
/// The whole chain runs against committed files: `sifts.mappings.2rh1.json`
/// maps 2RH1 chain A to P07550, `uniprot.entry.P07550.json` carries that
/// entry's features, and 2RH1's own coordinates say which of them were
/// modelled. R7 is satisfied and so is the thing R7 is for — this is the path
/// the app takes, not a rehearsal of it.
@Suite("UniProt features on this model's residues")
struct UniProtFeaturesTests {

    static func root() -> URL {
        var dir = URL(fileURLWithPath: #filePath)
        dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
        dir.deleteLastPathComponent()
        return dir
    }

    static func entry() throws -> UniProtEntry {
        try UniProtFeatures.parse(Data(contentsOf: root()
            .appendingPathComponent("fixtures/recorded/uniprot.entry.P07550.json")))
    }

    static func mapping() throws -> SiftsMapping {
        try SiftsMapping.parse(
            Data(contentsOf: root().appendingPathComponent(
                "fixtures/recorded/sifts.mappings.2rh1.json")),
            pdbID: "2rh1", sourceVersion: "test", accessed: "2026-11-29")
    }

    static func structure() throws -> Structure {
        try MMCIFReader().read(contentsOf: root()
            .appendingPathComponent("fixtures/cif/2rh1.cif"))
    }

    /// **THE FIELD NAMES ARE THE SERVICE'S OWN.** This fixture is a trim of a
    /// real response, not a shape written from memory — if the parser read the
    /// wrong keys it would find nothing here.
    @Test("the entry parses, with its accession, name and features")
    func parses() throws {
        let e = try Self.entry()
        #expect(e.accession == "P07550")
        #expect(e.name == "ADRB2_HUMAN", "name came back '\(e.name)'")
        #expect(e.proteinName == "Beta-2 adrenergic receptor", "protein name came back '\(e.proteinName ?? "nil")'")
        #expect(e.length == 413, "canonical length came back \(e.length.map(String.init) ?? "nil")")
        // **100, BECAUSE THE FIXTURE IS NOW THE RESPONSE.** It used to be
        // 20: the committed file had been trimmed, so five features in six
        // never reached the reader and the filter below was being judged
        // on a hand-picked set. The response is kept whole now.
        #expect(e.features.count == 100, "parsed \(e.features.count) features, not 100")
        #expect(e.features.contains { $0.ligand == "(R)-adrenaline" }, "the binding site's ligand name was lost")
    }

    /// **WHAT THE READER USED TO THROW AWAY AT THE DOOR.**
    ///
    /// Marc, 2026-12-02, listing the chat tab's questions: *"What is the
    /// function of this protein?"*. The answer has been arriving in every
    /// UniProt fetch GAWP has ever made, in `comments`, and been dropped
    /// — along with the organism, the gene and the keywords — because the
    /// reader kept only what the sequence ruler needed. The trimmed
    /// fixture had no `comments` block at all, so no test could have seen
    /// it go.
    @Test("the entry carries the function, organism, gene and keywords")
    func factsForTheChatTab() throws {
        let e = try Self.entry()
        #expect(e.organism == "Homo sapiens",
                "the organism reads '\(e.organism ?? "nothing")'")
        #expect(e.gene == "ADRB2", "the gene reads '\(e.gene ?? "nothing")'")
        let function = try #require(e.function,
                                    "UniProt's FUNCTION comment was dropped")
        #expect(function.hasPrefix("G protein-coupled receptor for catecholamines"),
                "the function begins '\(function.prefix(60))'")
        #expect(!e.keywords.isEmpty, "the keywords were dropped")
        #expect(e.keywords.contains("G protein-coupled receptor"),
                "the keywords read \(e.keywords.prefix(4))")
    }

    /// **UNIPROT'S CITATIONS ARE EVIDENCE, NOT PROSE**, and a chat panel
    /// reading "(PubMed:2831218, PubMed:7915137)" aloud is reading the
    /// database's bookkeeping. They are the ONLY edit made to UniProt's
    /// wording: a paraphrase of a curated description would be a new
    /// claim with nobody's name on it.
    @Test("evidence tags are stripped and real parentheses are kept")
    func evidenceStripping() throws {
        let e = try Self.entry()
        let function = try #require(e.function)
        #expect(!function.contains("PubMed:"),
                "a citation survived: \(function.prefix(160))")
        #expect(!function.contains("ECO:"), "an ECO code survived")
        // **"(Epi)" IS NOT A CITATION.** A blunt "delete everything in
        // brackets" would take the abbreviations the sentence then uses,
        // leaving prose that refers to a definition it has removed.
        #expect(function.contains("(Epi)"),
                "the abbreviation UniProt defines and then uses was deleted")
        #expect(UniProtFeatures.stripEvidence(
            "binds adrenaline (By similarity).") == "binds adrenaline.",
                "a bare evidence note survived")
        #expect(UniProtFeatures.stripEvidence(
            "the (R)-enantiomer binds (PubMed:123).")
            == "the (R)-enantiomer binds.",
                "stripping took a stereodescriptor with it")
    }

    /// **A SECOND SECONDARY-STRUCTURE OPINION IS NOT DRAWN.** UniProt's
    /// helices are its record of some other crystal; GAWP runs DSSP on this
    /// one. They are counted, not shown, so nothing is silently lost.
    @Test("secondary structure and the whole chain are withheld, and counted")
    func withheld() throws {
        let e = try Self.entry()
        let shown = e.features.filter { UniProtFeatures.shownTypes.contains($0.type) }
        let held = UniProtFeatures.withheld(e.features)
        #expect(shown.count + held == e.features.count, "\(shown.count) shown + \(held) withheld != \(e.features.count) parsed")
        #expect(held > 0, "nothing was withheld, so the filter is not running")
        for t in ["Helix", "Beta strand", "Turn", "Chain", "Sequence conflict"] {
            #expect(!UniProtFeatures.shownTypes.contains(t), "'\(t)' would be drawn over GAWP's own answer")
        }
    }

    /// **THE NUMBERS ARE IN A DIFFERENT FRAME.** A UniProt position is not an
    /// author residue number, and 2RH1 is the structure that proves it: a
    /// fusion construct that renumbers what it keeps.
    @Test("a feature lands on the residue UniProt meant, not on its own number")
    func theHopIsReal() throws {
        let s = try Self.structure()
        let m = try Self.mapping()
        let e = try Self.entry()
        // The palmitoylation site, UniProt 341.
        guard let lipid = e.features.first(where: { $0.type == "Lipidation" })
        else { Issue.record("the fixture has no Lipidation feature"); return }
        let at = UniProtFeatures.residues(of: lipid, accession: "P07550",
                                          mapping: m, in: s, authorChain: "A")
        for r in at {
            #expect(r >= 0 && r < s.residues.count, "placed outside the residue table")
            // Whatever it landed on, it is a CYS: palmitoylation is on
            // cysteine, so a wrong hop shows up as a wrong residue type.
            #expect(s.residues[r].compID == "CYS", "UniProt 341 is a palmitoylated cysteine; the hop landed on \(s.residues[r].compID)\(s.residues[r].authSeqID.map(String.init) ?? "?")")
        }
    }

    /// **A DISULPHIDE IS TWO RESIDUES, NOT EIGHTY-SIX.** UniProt writes a
    /// bond as start and end, in the same shape as a domain written as first
    /// and last. Walking the range would select everything between the two
    /// cysteines and call it a bond.
    @Test("a disulphide places its two cysteines and nothing between them")
    func disulphideIsAPair() throws {
        let s = try Self.structure()
        let m = try Self.mapping()
        let e = try Self.entry()
        let bonds = e.features.filter { $0.type == "Disulfide bond" }
        #expect(!bonds.isEmpty, "the fixture has no disulphides")
        for bond in bonds {
            let at = UniProtFeatures.residues(of: bond, accession: "P07550",
                                              mapping: m, in: s, authorChain: "A")
            #expect(at.count <= 2, "\(bond.label) placed \(at.count) residues; a bond is two")
            for r in at {
                #expect(s.residues[r].compID == "CYS", "a disulphide landed on \(s.residues[r].compID), not CYS")
            }
        }
    }

    /// **A FEATURE CAN LAND ON A RESIDUE THAT HAS NO ATOMS**, and the hop is
    /// right to place it there.
    ///
    /// I expected this to place nothing and it placed residues 12 and 21.
    /// SIFTS maps UniProt numbering onto the LABEL frame, and the label frame
    /// counts every residue the sequence declares, modelled or not — so
    /// β2AR's N-glycosylation sequons at UniProt 6 and 15 are real rows in
    /// `Structure.residues` with `isObserved` false. The hop found exactly
    /// what it should.
    ///
    /// The filtering belongs one layer up, where `ResiduePhrase.observed`
    /// already does it for every other source, and the chip then reads
    /// `(not modelled)`. Asserted here end to end, because "the feature is
    /// placed" and "the chip can show it" are different facts and the panel
    /// depends on the second.
    @Test("an unmodelled feature is placed, and then has nothing to show")
    func unmodelledIsPlacedButNotShowable() throws {
        let s = try Self.structure()
        let m = try Self.mapping()
        let e = try Self.entry()
        let early = e.features.filter { $0.type == "Glycosylation" && $0.start < 29 }
        #expect(!early.isEmpty, "the fixture's glycosylation is all inside the construct, so this test proves nothing")
        for f in early {
            let at = UniProtFeatures.residues(of: f, accession: "P07550",
                                              mapping: m, in: s, authorChain: "A")
            #expect(!at.isEmpty, "\(f.label) placed nothing; SIFTS maps it into the label frame, which includes unmodelled residues")
            for r in at {
                #expect(!s.residues[r].isObserved, "\(f.label) landed on \(s.residues[r].compID), which IS modelled — the construct starts at 29")
            }
            #expect(ResiduePhrase.observed(at, in: s).isEmpty, "\(f.label) offered residues with no atoms to click")
        }
    }

    /// **THE STRONGEST CHECK ON THE HOP: two independent sources naming the
    /// same residues.**
    ///
    /// `DerivedAnnotations` finds disulphides by GEOMETRY — a pair of
    /// cysteine sulphurs close enough to be bonded, in author numbering,
    /// computed from these coordinates and nothing else. UniProt's
    /// `Disulfide bond` features are a curated record in a different
    /// numbering frame entirely, mapped across by SIFTS.
    ///
    /// They must name the same pairs. If the mapping were out by even one
    /// residue the sets would differ, and no amount of "it landed on a
    /// cysteine" would catch a shift of one along a chain with several of
    /// them. Seen first in the real window on 1CRN, where the panel drew
    /// `disulphide 3–40` from the atoms directly above `Disulfide bond 3–40`
    /// from the database; this asserts it offline, on 2RH1, where the
    /// construct's renumbering makes the agreement non-trivial.
    @Test("UniProt's disulphides are the same pairs the geometry finds")
    func twoSourcesAgree() throws {
        let s = try Self.structure()
        let m = try Self.mapping()
        let e = try Self.entry()

        func number(_ r: Int) -> Int? { s.residues[r].authSeqID }

        var fromUniProt = Set<Set<Int>>()
        for f in e.features where f.type == "Disulfide bond" {
            let at = UniProtFeatures.residues(of: f, accession: "P07550",
                                              mapping: m, in: s, authorChain: "A")
            guard at.count == 2 else { continue }
            fromUniProt.insert(Set(at.compactMap(number)))
        }
        var fromGeometry = Set<Set<Int>>()
        for a in DerivedAnnotations.all(in: s) where a.kind == .disulphide {
            fromGeometry.insert(Set(a.residues.compactMap(number)))
        }
        #expect(!fromUniProt.isEmpty, "the fixture's disulphides placed no pairs")
        #expect(!fromGeometry.isEmpty, "2RH1's geometry found no disulphides")
        // Every pair the database states and the model contains must be one
        // the atoms agree about. The converse is not required: a structure
        // can carry a disulphide UniProt has not recorded.
        #expect(fromUniProt.isSubset(of: fromGeometry), "UniProt says \(fromUniProt.map { $0.sorted() }.sorted { ($0.first ?? 0) < ($1.first ?? 0) }) and the coordinates say \(fromGeometry.map { $0.sorted() }.sorted { ($0.first ?? 0) < ($1.first ?? 0) }) — the numbering hop is out")
    }

    /// A position UniProt is not sure of is not a position.
    @Test("a non-EXACT location is not placed")
    func inexactIsRefused() throws {
        let json = """
        {"primaryAccession":"P00000","uniProtkbId":"TEST","features":[
          {"type":"Binding site","location":{"start":{"value":10,"modifier":"UNKNOWN"},"end":{"value":10,"modifier":"EXACT"}},"description":""},
          {"type":"Binding site","location":{"start":{"value":20,"modifier":"EXACT"},"end":{"value":20,"modifier":"EXACT"}},"description":""}]}
        """
        let e = try UniProtFeatures.parse(Data(json.utf8))
        #expect(e.features.count == 1, "parsed \(e.features.count) features; the UNKNOWN one must be dropped")
        #expect(e.features.first?.start == 20)
    }
}
