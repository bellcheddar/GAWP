import Testing
import Foundation
@testable import GAWPData

/// **PFAM'S DOMAINS, PUT ON A REAL MODEL'S RESIDUES, OFFLINE.**
///
/// Marc, 2026-12-11: *"Add a 'Domains' button … which colors the protein and
/// sequence according to domains. Use NCBI's Conserved Domain Database (CDD)
/// or similar available data."* The similar available data is Pfam through
/// InterPro, which GAWP has fetched on every load since 2026-11-29 for the
/// annotations panel's chips and never used to colour anything.
///
/// The whole chain runs against committed files, like its neighbour
/// `UniProtFeaturesTests`: `pfam.entries.P07550.json` is a real InterPro
/// response, `sifts.mappings.2rh1.json` maps 2RH1 chain A to P07550, and
/// 2RH1's own coordinates say which residues exist. This is the path the app
/// takes, not a rehearsal of it.
///
/// **THE ONE THING WORTH TESTING IS THE NUMBERING.** Pfam answers in UNIPROT
/// positions and the structure is in its own frames; `DomainAnnotations`'
/// own header table says the SIFTS hop is required for Pfam and forbidden
/// for KLIFS. Getting that wrong in either direction puts the domain on the
/// wrong residues while looking perfectly reasonable, which is why a test
/// that only counted assignments would pass on a figure that is silently
/// shifted.
@Suite("Pfam domains land on the right residues")
struct DomainAssignmentTests {

    static func root() -> URL {
        var dir = URL(fileURLWithPath: #filePath)
        dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
        dir.deleteLastPathComponent()
        return dir
    }

    static func domains() throws -> [PfamDomain] {
        try Pfam.parse(Data(contentsOf: root().appendingPathComponent(
            "fixtures/recorded/pfam.entries.P07550.json")))
    }

    static func mapping() throws -> SiftsMapping {
        try SiftsMapping.parse(
            Data(contentsOf: root().appendingPathComponent(
                "fixtures/recorded/sifts.mappings.2rh1.json")),
            pdbID: "2rh1", sourceVersion: "test", accessed: "2026-12-12")
    }

    static func structure() throws -> Structure {
        try MMCIFReader().read(contentsOf: root()
            .appendingPathComponent("fixtures/cif/2rh1.cif"))
    }

    /// Something is assigned, and not everything is: a domain that claimed
    /// the whole chain and a domain that claimed nothing look the same from
    /// a count alone, and both are wrong.
    @Test("the domains reach the residues, and not all of them")
    func assigns() throws {
        let s = try Self.structure()
        let map = DomainAnnotations.assign(try Self.domains(), to: s,
                                           using: try Self.mapping())
        #expect(!map.isEmpty, "no residue was given a domain")
        #expect(map.count < s.residues.count, """
            every one of \(s.residues.count) residues was given a domain, \
            which no Pfam entry claims: the N-terminus, the C-terminal tail \
            and the lysozyme fusion in 2RH1 are all outside it
            """)
    }

    /// **THE HOP IS CHECKED AGAINST THE ANSWER, NOT ASSUMED.**
    ///
    /// Every residue the assignment claims is looked back up through SIFTS
    /// and its UniProt number checked against the fragment it was said to be
    /// in. A mapping that was off by the SIFTS offset — the exact failure
    /// mapping twice produces — assigns a plausible number of residues in
    /// the wrong place, and only this comparison catches it.
    @Test("every assigned residue really is inside its domain's range")
    func theNumberingIsRight() throws {
        let s = try Self.structure()
        let pfam = try Self.domains()
        let mapping = try Self.mapping()
        let map = DomainAnnotations.assign(pfam, to: s, using: mapping)
        var checked = 0
        for (index, name) in map {
            let r = s.residues[index]
            guard let label = r.labelSeqID else {
                Issue.record("""
                    residue \(index) has no label number and was still \
                    assigned to \(name)
                    """)
                continue
            }
            let chain = s.chains[Int(r.chainIndex)].authAsymID
            guard let (_, number) = mapping.uniprotNumber(
                    labelSeq: label, authorChain: chain) else {
                Issue.record("""
                    residue \(index) maps to no UniProt number and was \
                    still assigned to \(name)
                    """)
                continue
            }
            guard let d = pfam.first(where: { $0.label == name }) else {
                Issue.record("\(name) is not one of the fetched domains")
                continue
            }
            #expect(d.fragments.contains { $0.contains(number) }, """
                residue \(index) was put in \(name), whose UniProt range is \
                \(d.fragments), and its UniProt number is \(number)
                """)
            checked += 1
        }
        #expect(checked > 0, "nothing was checked, so nothing was tested")
    }

    /// **"ASKED AND NOTHING IS HERE" IS NOT "NEVER ASKED".** An empty result
    /// is empty rather than nil-adjacent nonsense, and the caller leaves
    /// `Structure.domains` nil — which is what lets `colour the protein by
    /// domain` say GAWP has not asked instead of claiming the structure has
    /// no domains.
    @Test("no domains means an empty map, not a wrong one")
    func nothingToAssign() throws {
        let s = try Self.structure()
        let map = DomainAnnotations.assign([], to: s,
                                           using: try Self.mapping())
        #expect(map.isEmpty)
    }

    /// **A DISCONTINUOUS DOMAIN IS ONE DOMAIN, AND ALL OF IT.** Reading
    /// `fragments[0]` alone would silently shorten every split entry — the
    /// hazard `PfamDomain.fragments` is documented with — so a synthetic
    /// two-fragment entry is assigned and both halves must appear.
    @Test("both halves of a split domain are assigned")
    func splitDomains() throws {
        let s = try Self.structure()
        let mapping = try Self.mapping()
        // Two windows well inside P07550's modelled range, far enough apart
        // that one cannot be mistaken for the other.
        let split = PfamDomain(accession: "PFTEST", name: "split test",
                               type: "domain", integrated: nil,
                               fragments: [60...70, 200...210])
        let map = DomainAnnotations.assign([split], to: s, using: mapping)
        var low = 0, high = 0
        for index in map.keys {
            let r = s.residues[index]
            guard let label = r.labelSeqID else { continue }
            let chain = s.chains[Int(r.chainIndex)].authAsymID
            guard let (_, n) = mapping.uniprotNumber(labelSeq: label,
                                                     authorChain: chain)
            else { continue }
            if (60...70).contains(n) { low += 1 }
            if (200...210).contains(n) { high += 1 }
        }
        #expect(low > 0, "the first fragment was not assigned")
        #expect(high > 0, """
            the second fragment of a split domain was not assigned, so \
            every discontinuous domain is silently short
            """)
    }
}
