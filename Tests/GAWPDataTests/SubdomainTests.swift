import Testing
import Foundation
@testable import GAWPData

/// **THE SECOND LEVEL OF DOMAIN, MEASURED ON A REAL RECEPTOR AND A REAL
/// KINASE.**
///
/// Marc, 2026-12-12: *"kinases will have a C- and N-lobe, and GPCRs will
/// have ECD, TM and intracellular. This is not to reproduce or repeat the
/// motif, but just a finer drill down on the domain."*
///
/// 2RH1 is the β2 adrenergic receptor, so the membrane half of this is
/// tested on exactly the kind of structure the request names, against
/// `uniprot.entry.P07550.json` — a recorded response, not a shape written
/// from memory. The kinase half is built on 1ATP's real residues with a
/// synthetic hinge, because what the lobe split must get right is the
/// GEOMETRY of the split, not KLIFS's parsing, which has its own tests.
@Suite("domains drill down into bands and lobes")
struct SubdomainTests {

    static func root() -> URL {
        var dir = URL(fileURLWithPath: #filePath)
        dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
        dir.deleteLastPathComponent()
        return dir
    }

    static func receptor() throws -> (Structure, [UniProtFeature],
                                      SiftsMapping) {
        let s = try MMCIFReader().read(contentsOf: root()
            .appendingPathComponent("fixtures/cif/2rh1.cif"))
        let e = try UniProtFeatures.parse(Data(contentsOf: root()
            .appendingPathComponent(
                "fixtures/recorded/uniprot.entry.P07550.json")))
        let m = try SiftsMapping.parse(
            Data(contentsOf: root().appendingPathComponent(
                "fixtures/recorded/sifts.mappings.2rh1.json")),
            pdbID: "2rh1", sourceVersion: "test", accessed: "2026-12-12")
        return (s, e.features, m)
    }

    // MARK: - the words

    /// **UNIPROT'S OWN VOCABULARY, INCLUDING THE WORDS THAT ARE NOT
    /// "EXTRACELLULAR".** A bacterial transporter says `Periplasmic` and an
    /// ER protein says `Lumenal`; both mean the far side of the membrane
    /// from the cytoplasm, and reading only the obvious word would leave
    /// every one of those residues unassigned while the figure looked
    /// fine.
    @Test("the topology words map to the three bands")
    func theWords() {
        #expect(Subdomains.band(type: "Transmembrane",
                                description: "Helical; Name=1") == "membrane")
        #expect(Subdomains.band(type: "Intramembrane",
                                description: "Helical") == "membrane")
        #expect(Subdomains.band(type: "Topological domain",
                                description: "Extracellular")
                == "extracellular")
        #expect(Subdomains.band(type: "Topological domain",
                                description: "Periplasmic")
                == "extracellular")
        #expect(Subdomains.band(type: "Topological domain",
                                description: "Lumenal") == "extracellular")
        #expect(Subdomains.band(type: "Topological domain",
                                description: "Cytoplasmic") == "cytoplasmic")
        // **A WORD IT DOES NOT KNOW IS LEFT ALONE, NOT GUESSED.** Which
        // side of a membrane a residue faces is a claim, and an unassigned
        // residue is better than a wrong one.
        #expect(Subdomains.band(type: "Topological domain",
                                description: "Something else") == nil)
        #expect(Subdomains.band(type: "Binding site",
                                description: "Extracellular") == nil)
    }

    // MARK: - the receptor

    @Test("a GPCR comes out extracellular, membrane and cytoplasmic")
    func theReceptor() throws {
        let (s, features, mapping) = try Self.receptor()
        guard let a = Subdomains.topology(features, in: s, using: mapping)
        else {
            Issue.record("2RH1 got no topology from P07550's own features")
            return
        }
        #expect(a.source == "UniProt topology")
        #expect(Set(a.order) == ["extracellular", "membrane", "cytoplasmic"])
        // **IN THAT ORDER, going into the cell.** Alphabetical would read
        // "cytoplasmic, extracellular, membrane", which in a legend claims
        // an arrangement the protein does not have.
        #expect(a.order == ["extracellular", "membrane", "cytoplasmic"])
        let counts = Dictionary(grouping: a.labels.values, by: { $0 })
            .mapValues(\.count)
        for band in a.order {
            #expect((counts[band] ?? 0) > 0, "no residue is \(band)")
        }
        // A seven-transmembrane receptor has most of its modelled residues
        // in or near the membrane; a figure where three residues were
        // "membrane" would pass every check above.
        #expect((counts["membrane"] ?? 0) > 50, """
            only \(counts["membrane"] ?? 0) residues came out in the \
            membrane of a 7TM receptor
            """)
    }

    /// **THE POSITIVE CONTROL'S OPPOSITE.** A soluble protein must get
    /// nothing, or the band colouring would appear on structures that have
    /// no membrane — and a reader would take a lighter shade at the
    /// N-terminus to mean something about a lipid bilayer that is not
    /// there.
    @Test("a protein with no membrane features gets no bands")
    func nothingToBand() throws {
        let (s, _, mapping) = try Self.receptor()
        #expect(Subdomains.topology([], in: s, using: mapping) == nil)
        // One transmembrane span and no topology either side of it says
        // where a helix is and nothing about which way round the protein
        // sits, which is less than no colouring at all.
        let lonely = [UniProtFeature(type: "Transmembrane", start: 30,
                                     end: 50, description: "Helical")]
        #expect(Subdomains.topology(lonely, in: s, using: mapping) == nil)
    }

    // MARK: - the kinase

    /// 1ATP's own residues, with a kinase domain over chain E and a hinge
    /// partway along it.
    static func kinase() throws -> Structure {
        var s = try MMCIFReader().read(contentsOf: root()
            .appendingPathComponent("fixtures/cif/1atp.cif"))
        // The catalytic chain, by its residue indices in this model.
        let chain = s.residues.first(where: {
            s.chains[Int($0.chainIndex)].authAsymID == "E"
        })?.chainIndex
        var domains: [Int: String] = [:]
        var inChain: [Int] = []
        for (i, r) in s.residues.enumerated() where r.chainIndex == chain {
            inChain.append(i)
        }
        // A domain over the middle of the chain, so there are residues
        // outside it on both sides to prove the split is bounded by it.
        let lo = inChain.count / 10
        let hi = inChain.count * 9 / 10
        let span = inChain[lo...hi]
        for i in span { domains[i] = "Protein kinase domain" }
        s.domains = domains
        s.domainSource = "Pfam"
        let middle = Array(span)[span.count / 2]
        s.motifs = [middle: "hinge", middle + 1: "hinge"]
        s.motifSource = "KLIFS"
        return s
    }

    @Test("a kinase domain splits into N-lobe, hinge and C-lobe")
    func theLobes() throws {
        let s = try Self.kinase()
        guard let a = Subdomains.kinaseLobes(in: s) else {
            Issue.record("a kinase domain with a hinge got no lobes")
            return
        }
        #expect(a.order == ["N-lobe", "hinge", "C-lobe"])
        #expect(a.source == "KLIFS hinge")

        // **THE WHOLE DOMAIN IS SPLIT, NOT JUST THE POCKET.** Taking the
        // lobes from KLIFS membership would colour the ~85 residues KLIFS
        // names and leave the other two thirds of a ~300-residue domain
        // blank, which is the version of this that looks right in a
        // thumbnail and is wrong in the window.
        let domain = s.domains?.count ?? 0
        #expect(a.labels.count == domain, """
            \(a.labels.count) of \(domain) domain residues got a lobe
            """)

        // **AND NOTHING OUTSIDE THE DOMAIN DID.** A lobe that escaped its
        // domain would be a claim about residues Pfam says are not part of
        // the kinase at all.
        for i in a.labels.keys {
            #expect(s.domains?[i] != nil, """
                residue \(i) got a lobe and is in no domain
                """)
        }

        // Both lobes are substantial, and the hinge is the small thing
        // between them rather than one of the halves.
        let counts = Dictionary(grouping: a.labels.values, by: { $0 })
            .mapValues(\.count)
        #expect((counts["hinge"] ?? 0) == 2)
        #expect((counts["N-lobe"] ?? 0) > 10)
        #expect((counts["C-lobe"] ?? 0) > 10)
    }

    /// **BOTH LOBES OR NEITHER.** A model holding only the C-lobe would
    /// otherwise come out one flat colour wearing a key that claims a
    /// split, and a reader would look for a boundary that is not in the
    /// file.
    @Test("one lobe alone is not a split")
    func oneSided() throws {
        var s = try Self.kinase()
        // Put the hinge at the very start of the domain, so there is no
        // residue before it and the N-lobe is empty.
        guard let first = s.domains?.keys.min() else { return }
        s.motifs = [first: "hinge"]
        #expect(Subdomains.kinaseLobes(in: s) == nil)
    }

    /// Without a domain there is nothing to subdivide, and the lobes of a
    /// structure Pfam has not spoken about are not a thing this can name.
    @Test("no domain means no lobes, whatever the motifs say")
    func noDomain() throws {
        var s = try Self.kinase()
        s.domains = nil
        #expect(Subdomains.kinaseLobes(in: s) == nil)
    }
}
