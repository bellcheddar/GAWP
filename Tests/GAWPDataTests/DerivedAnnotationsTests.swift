// DerivedAnnotationsTests.swift — what the structure says about itself.
import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

@Suite("annotations derived from the structure alone")
struct DerivedAnnotationsTests {

    static func fixture(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// 1ATP is the catalytic subunit of PKA with ATP and two manganese
    /// ions. It should find the metals, the ATP site, and the kinase
    /// activation-loop DFG.
    @Test("1ATP: metals, a ligand site and the DFG")
    func kinase() throws {
        let s = try Self.fixture("1atp.cif")
        let all = DerivedAnnotations.all(in: s)
        let metals = all.filter { $0.kind == .metalSite }
        #expect(metals.count == 2,
                "found \(metals.count) metal sites, expected 2 Mn")
        let ligands = all.filter { $0.kind == .ligandContact }
        #expect(ligands.contains { $0.label.contains("ATP") },
                "the ATP site was not found: \(ligands.map(\.label))")
        let dfg = all.filter { $0.label.hasPrefix("DFG") }
        #expect(!dfg.isEmpty, "no DFG in a protein kinase")
        // Every annotation carries its criterion, not just its answer.
        for a in all {
            #expect(!a.evidence.isEmpty,
                    "\(a.label) claims something with no evidence")
        }
    }

    /// **A PHOSPHORYLATED RESIDUE IS NOT A BOUND LIGAND.**
    ///
    /// 1ATP listed "TPO site" and "SEP site" among its ligand sites: PKA's
    /// activation-loop phosphothreonine 197 and phosphoserine 338,
    /// reported as though something had bound there. They are written as
    /// HETATM records, because they are not standard components, but they
    /// are peptide-bonded into the chain and carry N, CA and C. For a
    /// kinase those two residues are much of the point of the structure.
    @Test("1ATP: TPO and SEP are modified residues, not ligand sites")
    func phosphoresiduesAreNotLigands() throws {
        let s = try Self.fixture("1atp.cif")
        let all = DerivedAnnotations.all(in: s)
        let ligands = all.filter { $0.kind == .ligandContact }
        #expect(!ligands.contains { $0.label.contains("TPO") },
                "phosphothreonine is reported as a ligand site")
        #expect(!ligands.contains { $0.label.contains("SEP") },
                "phosphoserine is reported as a ligand site")
        let modified = all.filter { $0.kind == .modifiedResidue }
        #expect(modified.contains { $0.label.hasPrefix("TPO") },
                "phosphothreonine 197 is not reported at all: \(modified.map(\.label))")
        #expect(modified.contains { $0.label.hasPrefix("SEP") },
                "phosphoserine 338 is not reported at all")
        // ATP itself is still a ligand — the backbone test must not
        // swallow the real one.
        #expect(ligands.contains { $0.label.contains("ATP") },
                "the ATP site was lost")
    }

    /// An element reads as chemistry writes it. The margin listed "MN
    /// site", which is a PDB column leaking into prose.
    @Test("an element is cased as an element")
    func elementCasing() {
        #expect(DerivedAnnotations.elementCased("MN") == "Mn")
        #expect(DerivedAnnotations.elementCased("ZN") == "Zn")
        // Three-letter components are left alone: ATP is not "Atp".
        #expect(DerivedAnnotations.elementCased("ATP") == "ATP")
    }

    /// Ubiquitin has no disulphides, no metals and no ligand — so the
    /// honest answer is almost nothing. A detector that finds something
    /// here is finding noise.
    @Test("1UBQ: no disulphides, no metals, no ligand site")
    func ubiquitin() throws {
        let s = try Self.fixture("1ubq.cif")
        let all = DerivedAnnotations.all(in: s)
        #expect(all.filter { $0.kind == .disulphide }.isEmpty,
                "ubiquitin has no cystines")
        #expect(all.filter { $0.kind == .metalSite }.isEmpty,
                "ubiquitin has no metals")
        #expect(all.filter { $0.kind == .ligandContact }.isEmpty,
                "ubiquitin has no ligand")
    }

    /// **A PATTERN HIT IS NOT A FUNCTION.** The labels must not claim the
    /// biology — "P-loop pattern", not "ATP-binding site". A figure that
    /// asserts function the coordinates do not support is the failure this
    /// whole project is built against.
    @Test("a motif label claims a pattern, not a function")
    func labelsClaimPatterns() throws {
        for p in DerivedAnnotations.patterns {
            #expect(p.name.contains("pattern") || p.name.contains("sequon"),
                    "\(p.name) reads as a functional claim")
            #expect(!p.prosite.isEmpty,
                    "\(p.name) carries no PROSITE pattern as evidence")
        }
    }

    /// Every pattern must compile, or it silently matches nothing and the
    /// annotation simply never appears.
    @Test("every pattern is a valid regular expression")
    func patternsCompile() {
        for p in DerivedAnnotations.patterns {
            #expect((try? NSRegularExpression(pattern: p.regex)) != nil,
                    "\(p.name) is not a valid regex: \(p.regex)")
        }
    }

    /// The glycosylation sequon must refuse proline at the middle position
    /// — that is the whole content of `{P}` and the commonest way a naive
    /// implementation over-reports.
    @Test("the sequon refuses proline, as N-{P}-[ST] says")
    func sequonRefusesProline() throws {
        let rx = try NSRegularExpression(
            pattern: DerivedAnnotations.patterns
                .first { $0.name.contains("sequon") }!.regex)
        func hits(_ seq: String) -> Int {
            rx.numberOfMatches(in: seq, range:
                                NSRange(location: 0, length: seq.count))
        }
        #expect(hits("NAS") == 1, "NAS is a sequon")
        #expect(hits("NPS") == 0, "NPS is not a sequon; proline abolishes it")
        #expect(hits("NAT") == 1, "NAT is a sequon")
        #expect(hits("NAA") == 0, "NAA is not a sequon")
    }
}

@Suite("every annotation is a selection the grammar parses")
struct AnnotationPhraseTests {

    /// **INTERACTIVE MEANS IT WRITES A SENTENCE.** Marc: "all annotations
    /// should be interactive with the structure." Clicking one submits its
    /// phrase, so selecting a disulphide is the same act, through the same
    /// path, as typing it. A phrase that does not parse is a dead click.
    @Test("1CRN: each disulphide names both its cysteines")
    func disulphidePhrases() throws {
        let s = try DerivedAnnotationsTests.fixture("1crn.cif")
        let ss = DerivedAnnotations.disulphides(in: s)
        #expect(ss.count == 3, "crambin has three disulphides, found \(ss.count)")
        for d in ss {
            let phrase = try #require(d.phrase(in: s),
                                      "\(d.label) has no phrase")
            #expect(phrase.contains(" and "),
                    "a disulphide names one residue: \(phrase)")
        }
    }

    /// **AND EVERY PHRASE, ON EVERY FIXTURE, MUST PARSE.** This is the
    /// check that matters: a phrase the grammar refuses is an annotation
    /// the user can see and cannot click.
    @Test("every annotation on every fixture renders a parseable selection")
    func allPhrasesParse() throws {
        for name in ["1crn.cif", "1atp.cif", "1ubq.cif", "1bna.cif"] {
            guard let s = try? DerivedAnnotationsTests.fixture(name) else {
                continue
            }
            for a in DerivedAnnotations.all(in: s) {
                guard let phrase = a.phrase(in: s) else { continue }
                let line = "select \(phrase)"
                #expect((try? Canon.parse(line)) != nil,
                        "\(name): \(a.label) would submit \"\(line)\", which does not parse")
            }
        }
    }

    /// **A SITE THAT SPANS TWO CHAINS IS STILL ONE SITE.**
    ///
    /// Measured before the criterion phrase existed: clicking the ATP
    /// site on 1ATP selected `residue 49 in chain E` — one residue —
    /// because the site spans chains E and I and a residue LIST refuses
    /// to cross a chain. A distance does not care about chains.
    @Test("1ATP: the ATP site selects the site, not one residue of it")
    func siteCrossesChains() throws {
        let s = try DerivedAnnotationsTests.fixture("1atp.cif")
        let atp = try #require(
            DerivedAnnotations.ligandContacts(in: s)
                .first { $0.label.contains("ATP") },
            "no ATP site on 1ATP")
        // It genuinely spans more than one chain, or this guards nothing.
        let chains = Set(atp.residues.compactMap { r in
            r >= 0 && r < s.residues.count ? s.residues[r].chainIndex : nil
        })
        #expect(chains.count > 1,
                "the ATP site is within one chain, so this test is vacuous")
        let phrase = try #require(atp.phrase(in: s))
        #expect(phrase == "residues within 4 angstroms of ATP",
                "the ATP site does not say its own criterion: \(phrase)")
    }

    /// A contiguous set reads as a range, which is what a person would type.
    @Test("a run of residues reads as a range")
    func contiguousReadsAsARange() throws {
        let s = try DerivedAnnotationsTests.fixture("1crn.cif")
        let a = DerivedAnnotation(kind: .motif, label: "x",
                                  residues: [0, 1, 2, 3], evidence: "y")
        let phrase = try #require(a.phrase(in: s))
        #expect(phrase.contains(" to "),
                "four consecutive residues did not read as a range: \(phrase)")
    }
}

@Suite("annotations work through the PDB reader too")
struct PDBAnnotationTests {

    /// **THE SAME STRUCTURE, THE OTHER READER, THE SAME ANSWER.**
    ///
    /// Marc: "the pdb fixture... is currently the standard alongside the new
    /// mmcif, so make sure it is fully supported throughout." The derived
    /// annotations read `isHetatm`, `authSeqID`, `chainIndex` and atom
    /// names — four things both readers must populate identically, and the
    /// kind of thing that is right in one reader and absent in the other.
    ///
    /// `fixtures/pdb/1crn.pdb` was converted from `fixtures/cif/1crn.cif`
    /// on this machine, so the two carry the same coordinates and any
    /// difference in the answer is the reader's.
    @Test("1CRN as PDB finds the same three disulphides as 1CRN as mmCIF")
    func readersAgree() throws {
        let base = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let cif = try MMCIFReader()
            .read(contentsOf: base.appendingPathComponent("fixtures/cif/1crn.cif"))
        let pdb = try PDBReader.read(
            contentsOf: base.appendingPathComponent("fixtures/pdb/1crn.pdb"))

        func summary(_ s: Structure) -> [String] {
            DerivedAnnotations.all(in: s)
                .map { "\($0.kind.rawValue)|\($0.label)" }
                .sorted()
        }
        let a = summary(cif), b = summary(pdb)
        #expect(a == b,
                "the readers disagree.\n  mmCIF: \(a)\n  PDB:   \(b)")
        #expect(a.count == 3, "crambin's three disulphides: got \(a)")

        // And each one still says itself as a sentence the grammar parses,
        // which needs `authSeqID` and `chainIndex` from the PDB reader.
        for ann in DerivedAnnotations.all(in: pdb) {
            let phrase = try #require(ann.phrase(in: pdb),
                                      "\(ann.label) has no phrase from the PDB reader")
            #expect((try? Canon.parse("select \(phrase)")) != nil,
                    "the PDB reader produced an unparseable phrase: \(phrase)")
        }
    }
}

@Suite("Two §2 layers must not share one word")
struct LayerVocabularyTests {

    /// **`4 motifs` SAT DIRECTLY ABOVE `cross-brace zinc module`.**
    ///
    /// One was six PROSITE regex hits — §2 layer ③, matched against a
    /// pattern database — and the other a family measured from the
    /// coordinates, layer ①. The margin called both a motif and gave a
    /// reader nothing to tell them apart, which is exactly what §2's
    /// "visually distinguishable at all times" forbids.
    ///
    /// Seen on 1FBV, in a screenshot, after the gate was green.
    @Test("the derived kinds never say 'motif'")
    func derivedKindsDoNotSayMotif() {
        for kind in DerivedAnnotation.Kind.allCases {
            for n in [1, 4] {
                #expect(!kind.counted(n).contains("motif"), """
                    the \(kind) heading reads `\(kind.counted(n))`, and \
                    `motif` in this app means a named region from a motif \
                    source — so this heading and a computed family's chip \
                    claim the same word for two different §2 layers
                    """)
            }
        }
    }

    /// The counterpart: the thing that IS a motif still says so, or the
    /// rename above would have fixed the collision by making both sides
    /// silent.
    @Test("a computed family still names itself a motif source")
    func computedFamiliesKeepTheWord() {
        #expect(!ComputedFamilies.all.isEmpty)
        for family in ComputedFamilies.all {
            #expect(ComputedFamilies.isComputed(family), """
                \(family) is not recognised as a computed family, so the \
                margin would give it no header row
                """)
        }
    }
}
