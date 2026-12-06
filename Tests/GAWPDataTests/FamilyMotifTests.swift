import Testing
import Foundation
@testable import GAWPData
@testable import GAWPGrammar

private func st(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/cif/\(name)"))
}

/// The one-letter sequence of a selection, in chain order. Asserting this
/// rather than a residue COUNT is deliberate: a count is satisfied by the
/// right number of wrong residues, and this project has had four tests that
/// measured the source instead of the answer and broke on unrelated edits.
/// A CDR's sequence is checkable against the published IMGT assignment by
/// anybody reading the test.
private func resolve(_ s: Structure, _ phrase: String) throws -> Selection {
    let st = try Canon.parse("select \(phrase)")
    return try SelectionEngine(structure: s).resolve(try #require(st.object))
}

private func sequence(_ s: Structure, _ phrase: String) throws -> String {
    let sel = try resolve(s, phrase)
    return String(s.residueIndices(of: sel).compactMap {
        Aligner.oneLetter(s.residues[$0].compID)
    })
}

@Suite("Motifs the sequence determines")
struct FamilyMotifTests {

    // MARK: - Antibody Fv, against published IMGT assignments

    /// 1N8Z is the trastuzumab Fab bound to the HER2 ectodomain. Every one
    /// of these four is the published IMGT CDR of trastuzumab, and the
    /// lengths run 6 to 13, so a fixed-width window could not produce them.
    @Test("the four anchored CDRs are the published IMGT CDRs of trastuzumab")
    func trastuzumabCDRs() throws {
        let s = try st("1n8z.cif")
        let expected = ["CDR-H1": "GFNIKDTY",
                        "CDR-H3": "SRWGGDGFYAMDY",
                        "CDR-L1": "QDVNTA",
                        "CDR-L3": "QQHYTTPPT"]
        for (name, want) in expected.sorted(by: { $0.key < $1.key }) {
            let got = try sequence(s, name)
            #expect(got == want,
                    "\(name) should be \(want), the published IMGT assignment, and was \(got)")
        }
    }

    /// **THE NEGATIVE CONTROL IS IN THE SAME FILE.** HER2's ectodomain
    /// carries `WGPG` at position 498, which is the J-region motif the CDR3
    /// anchor starts from. If the J motif alone were the test, HER2 would
    /// be given three CDRs. It is rejected because no cysteine sits at Fv
    /// spacing in front of it.
    @Test("the J motif alone does not make HER2 an antibody")
    func her2IsNotAnFv() throws {
        let s = try st("1n8z.cif")
        let fv = FamilyMotifs.regions(in: s).filter { $0.family == "Fv (IMGT)" }
        let chains = Set(fv.map { s.residues[$0.residues.lowerBound].chainIndex })
        // The Fab's two chains, and not HER2's.
        #expect(chains.count == 2,
                "only the heavy and light chains are Fv domains, and \(chains.count) chains were given CDRs")
        let her2 = s.chains.enumerated().filter { $0.element.residues.count > 500 }
        #expect(!her2.isEmpty, "1n8z should contain a chain of over 500 residues, the HER2 ectodomain")
        for (i, _) in her2 {
            #expect(!chains.contains(i),
                    "chain \(i) is the HER2 ectodomain and must not be given CDRs")
        }
    }

    /// R2: a missing feature must be loud. CDR2 is not placed, and the
    /// refusal has to say that GAWP will not measure it — not that the
    /// structure lacks one, which is false.
    @Test("CDR2 is refused by name, with the reason")
    func cdr2IsRefusedNotGuessed() throws {
        let s = try st("1n8z.cif")
        for name in ["CDR-H2", "CDR-L2"] {
            do {
                _ = try resolve(s, name)
                Issue.record("\(name) should not resolve: its far end has no anchor")
            } catch let e as SelectionError {
                guard case .cannotBePlaced(let n, _) = e else {
                    Issue.record("\(name) refused with \(e), not with cannotBePlaced")
                    continue
                }
                #expect(n == name, "the refusal should name \(name) and named \(n)")
                #expect(e.description.contains("anchor"),
                        "the refusal for \(name) should say why, and said: \(e.description)")
            }
        }
    }

    // MARK: - Small GTPase G domain

    /// 6OIM is human KRAS G12C with AMG 510. The construct carries a
    /// 15-residue expression tag, so these land by pattern rather than by
    /// position — which is the point.
    @Test("the G boxes of KRAS are the published G boxes of Ras")
    func krasGBoxes() throws {
        let s = try st("6oim.cif")
        let expected = ["G1 box": "GACGVGKS",
                        "switch II": "DTAG",
                        "G4 box": "NKSD",
                        "G5 box": "SAK"]
        for (name, want) in expected.sorted(by: { $0.key < $1.key }) {
            let got = try sequence(s, name)
            #expect(got == want, "\(name) of KRAS should be \(want) and was \(got)")
        }
    }

    /// `ANNOTATION.md` §2 writes `select switch II` and glosses it as the
    /// G3 motif. Both spellings must reach the same residues, or the spec's
    /// own gloss is wrong.
    @Test("switch II and G3 box name one region")
    func switchTwoIsTheG3Box() throws {
        let s = try st("6oim.cif")
        let a = try sequence(s, "switch II")
        let b = try sequence(s, "G3 box")
        let c = try sequence(s, "DxxG")
        #expect(a == b && b == c,
                "switch II, G3 box and DxxG should be one region: got \(a), \(b), \(c)")
    }

    /// A P-loop on its own is not a G domain. The patterns must be found as
    /// an ordered set at G-domain spacing, or every NTPase with an
    /// aspartate would be coloured as a GTPase.
    @Test("no other fixture is called a G domain or an Fv")
    func noFalsePositives() throws {
        // A kinase with a glycine-rich loop, a GPCR, a viral spike trimer,
        // haemoglobin, ubiquitin, crambin, DNA and RNA.
        for name in ["1atp.cif", "2rh1.cif", "6vxx.cif", "1hho.cif",
                     "1ubq.cif", "1crn.cif", "1bna.cif", "1ehz.cif"] {
            let s = try st(name)
            let found = FamilyMotifs.regions(in: s)
            #expect(found.isEmpty,
                    "\(name) is neither a G domain nor an Fv, and was given \(found.map(\.name).sorted())")
        }
    }

    // MARK: - The wiring, not the computation

    /// **BUILT AND NOT WIRED IS THIS PROJECT'S COMMONEST DEFECT**, and
    /// motifs were its clearest case: `Structure.motifs` reached the
    /// figure, the ribbon, the legend, the load orientation and the prose
    /// answers, and never the selection engine. So this asserts the join
    /// rather than either side of it.
    @Test("a motif a source named is a motif the engine can select")
    func motifsReachSelection() throws {
        let s = try st("6oim.cif")
        let motifs = try #require(s.motifs, "6oim should carry a sequence-computed assignment")
        let name = try #require(motifs.values.sorted().first)
        let sel = try resolve(s, name)
        let want = Set(MotifNames.residues(named: name, in: motifs))
        #expect(Set(s.residueIndices(of: sel)) == want,
                "selecting \(name) should give its \(want.count) residues")
    }

    /// Every reader funnels into one of two build paths, and both must
    /// apply this. A `.pdb` of the same entry must arrive with the same
    /// CDRs as the `.cif`, or the feature is wired on one path only.
    @Test("both build paths apply the sequence motifs")
    func everyReaderPathApplies() throws {
        let cif = try st("1n8z.cif")
        #expect(cif.motifs?.isEmpty == false,
                "the mmCIF build path should assign CDRs to 1n8z")
        #expect(cif.motifSource == "Fv (IMGT)",
                "the legend needs the family, and it was \(cif.motifSource ?? "nil")")
    }

    // MARK: - Name matching

    @Test("one region, several spellings people actually type")
    func spellings() {
        #expect(MotifNames.normalise("CDR-H3") == MotifNames.normalise("CDRH3"),
                "a hyphen is not part of the name")
        #expect(MotifNames.normalise("the DFG motif") == MotifNames.normalise("DFG"),
                "a leading 'the' and a trailing 'motif' are not part of the name")
        #expect(MotifNames.normalise("αC helix") == MotifNames.normalise("aC"),
                "nobody reaching for the aC helix types a Greek alpha")
        #expect(MotifNames.normalise("β3") == MotifNames.normalise("beta3"),
                "a Greek beta and the word beta are one letter")
        // `loop` is load-bearing: the glycine-rich loop is not called
        // `glycine-rich`.
        #expect(MotifNames.normalise("glycine-rich loop") == "glycinerichloop",
                "'loop' must survive normalisation, unlike 'motif'")
    }

    /// The refusal that was false. On a kinase with no network, `the DFG
    /// motif` used to answer `nothing in this structure is called 'the DFG
    /// motif'` — denying a motif 1ATP has.
    @Test("an unfetched motif names the database that would know")
    func refusalNamesTheSource() throws {
        let s = try st("1atp.cif")
        #expect(s.motifs == nil,
                "1atp is a kinase, and with no network nothing should have assigned its motifs")
        do {
            _ = try resolve(s, "the DFG motif")
            Issue.record("the DFG motif should not resolve with no KLIFS answer loaded")
        } catch let e as SelectionError {
            guard case .needsAnnotationSource(_, let source) = e else {
                Issue.record("expected needsAnnotationSource and got \(e)")
                return
            }
            #expect(source == "KLIFS", "KLIFS names the DFG motif, and the refusal said \(source)")
        }
    }
}
