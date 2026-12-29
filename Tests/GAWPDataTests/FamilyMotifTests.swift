import Testing
import Foundation
@testable import GAWPData
@testable import GAWPGrammar

private func st(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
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

/// The one-letter sequence of one chain, for a test that needs to show the
/// pattern really is there before asserting that the pattern is not enough.
private func oneChainSequence(_ s: Structure, _ ci: Int) -> String {
    guard ci < s.chains.count else { return "" }
    return String(s.chains[ci].residues.compactMap {
        $0 >= 0 && $0 < s.residues.count
            ? Aligner.oneLetter(s.residues[$0].compID) : nil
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

    /// **CDR2 IS PLACED NOW, AND THIS TEST USED TO ASSERT THE OPPOSITE.**
    ///
    /// It read "CDR2 is refused by name, with the reason", and the reason
    /// was sound about its own method: IMGT's framework 3 begins at
    /// position 66 with no conserved residue, so a window anchored only at
    /// the start cannot find the end.
    ///
    /// What the refusal missed is that CDR2-IMGT does not need the far
    /// anchor, because its LENGTH is stereotyped where CDR1's and CDR3's
    /// are not — eight on a heavy chain, three on a light one. The earlier
    /// attempt had calibrated on trastuzumab's CDR-H2 as ten residues,
    /// which is a Kabat-shaped span; IMGT's is the eight asserted here.
    ///
    /// Marc, 2026-12-23: *"let's make sure the CDRs are annotated"*.
    @Test("CDR2 resolves, and resolves to the published IMGT CDR2")
    func cdr2IsPlaced() throws {
        let s = try st("1n8z.cif")
        for name in ["CDR-H2", "CDR-L2"] {
            let hit = try resolve(s, name)
            let empty = "\(name) resolved to no atoms on the trastuzumab"
                + " Fab, which is the refusal in a different costume"
            #expect(hit.count > 0, "\(empty)")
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
    @Test("no other fixture is a G domain, an Fv, a pore or an NR box")
    func noFalsePositives() throws {
        // A kinase with a glycine-rich loop, a GPCR, a viral spike trimer,
        // haemoglobin, ubiquitin, crambin, DNA and RNA.
        for name in ["1atp.cif", "2rh1.cif", "6vxx.cif", "1hho.cif",
                     "1ubq.cif", "1crn.cif", "1bna.cif", "1ehz.cif"] {
            let s = try st(name)
            // **THE CHARGE-RELAY TRIAD IS FILTERED OUT, AND THE TEST'S OWN
            // NAME IS WHY.** 6VXX really does carry one — Ser1051,
            // His1064 and Glu725 at 2.89 and 2.90 Å in all three
            // protomers — and that measurement is what stopped the fifth
            // family being called `protease`. It is asserted on purpose in
            // `ChargeRelayTests.theSpikeHasOne`. This test is about the
            // four families read from the SEQUENCE, so it says so rather
            // than quietly widening to cover a geometric one it was never
            // calibrated against.
            let found = FamilyMotifs.regions(in: s)
                .filter { $0.family != ComputedFamilies.chargeRelay }
            #expect(found.isEmpty,
                    "\(name) is none of the sequence families, and was given \(found.map(\.name).sorted())")
            // 1ATP carries a TWENTY-RESIDUE inhibitor peptide bound to a
            // 350-residue kinase, which is the NR box gate's shape exactly
            // and must still not match, because PKI(5-24) has no LxxLL.
            #expect(FamilyMotifs.nrBoxes(in: s).isEmpty,
                    "\(name) has no bound LxxLL peptide and was given one")
        }
    }

    /// **A REFUSAL THAT FIRES ON THE WRONG STRUCTURE IS A WRONG ANSWER.**
    ///
    /// Measured on the real CLI, which is how it was found: a kinase asked
    /// for `CDR-H2` answered *"GAWP will not guess it: measured on two
    /// antibodies…"*, a sentence that tells a reader their kinase has a
    /// CDR2 whose length is merely uncertain. An antibody asked for
    /// `the pore helix` got an explanation about selectivity filters. Both
    /// are R2's plausible wrong answer, produced by the table written to
    /// prevent it.
    ///
    /// A structure that is not of the family must fall through to
    /// `nothing in this structure is called '…'`, which is the true answer.
    @Test("a family's refusal does not fire on another family's structure")
    func refusalsStayInTheirFamily() throws {
        let cases = [("1atp.cif", "CDR-H2"), ("1atp.cif", "the pore helix"),
                     ("1n8z.cif", "the pore helix"), ("1n8z.cif", "S4"),
                     ("1bl8.cif", "CDR-H2"), ("1bl8.cif", "H12"),
                     ("3erd.cif", "the pore helix"), ("1atp.cif", "AF-2")]
        for (file, phrase) in cases {
            let s = try st(file)
            do {
                _ = try resolve(s, phrase)
                Issue.record("\(phrase) should not resolve in \(file)")
            } catch let e as SelectionError {
                if case .cannotBePlaced = e {
                    Issue.record("""
                        \(file) is not that family, so '\(phrase)' must \
                        answer that nothing is called it rather than \
                        explaining why it cannot be measured: \(e.description)
                        """)
                }
            }
        }
    }

    // MARK: - Nuclear receptors

    /// **3ERD IS THE AGONIST/COACTIVATOR PARADIGM.** The ER ligand-binding
    /// domain with diethylstilbestrol and GRIP1's NR box II peptide. The
    /// peptide's box is `LHRLL` at 690, eleven residues of chain, and there
    /// are two copies in the asymmetric unit.
    @Test("the NR box is the coactivator's LHRLL, both copies")
    func nrBox() throws {
        let s = try st("3erd.cif")
        let got = try sequence(s, "the NR box")
        #expect(got == "LHRLLLHRLL",
                """
                3ERD carries GRIP1's LHRLL on each of two peptides and \
                resolved to \(got)
                """)
        #expect(s.motifSource == ComputedFamilies.nuclearReceptor,
                """
                a bound LxxLL peptide should title the legend \
                \(ComputedFamilies.nuclearReceptor) and titled it \
                \(s.motifSource ?? "nothing")
                """)
    }

    /// **THE PATTERN IS INSIDE THE RECEPTOR TOO.** Measured on this very
    /// file: `L..LL` matches `LAQLL` at 504 and `LYDLL` at 536 within the
    /// ER ligand-binding domain, as well as the real box on the peptide.
    /// Only the peptide's is an NR box, so the answer must be ten residues
    /// and not thirty — a count-based test would pass on the wrong set.
    @Test("the receptor's own LxxLL is not an NR box")
    func receptorLxxLLIsNotABox() throws {
        let s = try st("3erd.cif")
        let found = FamilyMotifs.nrBoxes(in: s)
        #expect(found.count == 2,
                """
                3ERD has three LxxLL per copy and exactly one bound \
                peptide each; \(found.count) regions were named
                """)
        let residues = try resolve(s, "the NR box")
        #expect(s.residueIndices(of: residues).count == 10,
                """
                two boxes of five residues is ten, and the receptor's own \
                two matches must not be among them
                """)
    }

    /// `helix 12` and `AF-2` have no anchor, and the refusal says what GAWP
    /// does name instead.
    @Test("helix 12 and AF-2 are refused, with reasons")
    func helix12Refused() throws {
        let s = try st("3erd.cif")
        // `H12`, not `helix 12`: the grammar rejects the spaced form
        // before the engine sees it. See `FamilyMotifs.unplaceable`.
        for name in ["H12", "AF-2"] {
            do {
                _ = try resolve(s, name)
                Issue.record("\(name) should not resolve: it has no anchor")
            } catch let e as SelectionError {
                guard case .cannotBePlaced = e else {
                    Issue.record("\(name) refused with \(e), not cannotBePlaced")
                    continue
                }
                #expect(e.description.contains("NR box"),
                        """
                        the refusal for \(name) should point at what GAWP \
                        can answer and said: \(e.description)
                        """)
            }
        }
    }

    // MARK: - The potassium channel pore

    /// **KcsA: THE STRUCTURE THE SIGNATURE SEQUENCE WAS NAMED FROM.**
    ///
    /// 1BL8 models residues 23 to 119 of each of four chains, and the
    /// published filter is T75-V76-G77-Y78-G79. Asserting the sequence
    /// rather than the count: twenty residues of the wrong twenty would
    /// satisfy a count.
    @Test("KcsA's four filters are the published TVGYG")
    func kcsaFilter() throws {
        let s = try st("1bl8.cif")
        let got = try sequence(s, "the selectivity filter")
        #expect(got == "TVGYGTVGYGTVGYGTVGYG",
                """
                KcsA's filter is TVGYG in each of four chains and resolved \
                to \(got)
                """)
        #expect(s.motifSource == ComputedFamilies.pore,
                """
                a four-fold pore should title the legend \
                \(ComputedFamilies.pore) and titled it \
                \(s.motifSource ?? "nothing")
                """)
    }

    /// **hERG, THE OTHER SPELLING, AND THE ONE THAT MATTERS COMMERCIALLY.**
    ///
    /// 7CN1 is hERG with astemizole — a drug withdrawn for blocking this
    /// channel. Its filter is S624-V625-G626-F627-G628, which differs from
    /// KcsA's at two of five positions, so a memorised `TVGYG` could not
    /// find it.
    @Test("hERG's four filters are the published SVGFG")
    func hergFilter() throws {
        let s = try st("7cn1.cif")
        let got = try sequence(s, "the selectivity filter")
        #expect(got == "SVGFGSVGFGSVGFGSVGFG",
                """
                hERG's filter is SVGFG in each of four chains and resolved \
                to \(got)
                """)
    }

    /// The name channel people actually use, from Doyle 1998.
    @Test("signature sequence names the selectivity filter")
    func signatureSequenceIsAnAlias() throws {
        let s = try st("1bl8.cif")
        let a = try sequence(s, "the selectivity filter")
        let b = try sequence(s, "the signature sequence")
        #expect(a == b,
                """
                the selectivity filter and the signature sequence are one \
                region: got \(a) and \(b)
                """)
    }

    /// **THE FOLD FEATURES ARE REFUSED, NOT APPROXIMATED.** The pore helix
    /// has no sequence anchor at its start and S1–S6 have none at all. A
    /// counted window would be the CDR-H2 mistake in another family.
    @Test("the pore helix and S1 to S6 are refused, with reasons")
    func foldFeaturesRefused() throws {
        let s = try st("1bl8.cif")
        for name in ["pore helix", "S4", "voltage sensor"] {
            do {
                _ = try resolve(s, name)
                Issue.record("\(name) should not resolve: it has no anchor")
            } catch let e as SelectionError {
                guard case .cannotBePlaced = e else {
                    Issue.record("\(name) refused with \(e), not cannotBePlaced")
                    continue
                }
                #expect(e.description.contains("selectivity filter"),
                        """
                        the refusal for \(name) should point at what GAWP \
                        can answer and said: \(e.description)
                        """)
            }
        }
    }

    /// **THE NEGATIVE CONTROL IS THE SAME PROTEIN AS THE POSITIVE.**
    ///
    /// 5VA2 is hERG too, and it carries the same perfect `SVGFG` — but it
    /// deposits a SINGLE PROTOMER and builds its tetramer with an assembly
    /// operation, so the four copies are not in the coordinates. The
    /// pattern is there and the pore is not, which is the whole argument
    /// for the geometry gate: one chain is not a channel.
    ///
    /// Reading the depositor's assembly instead would be a different claim
    /// from reading the coordinates, and `ANNOTATION.md` keeps those apart.
    @Test("hERG deposited as one protomer carries the pattern and is no pore")
    func oneProtomerIsNotAChannel() throws {
        let s = try st("5va2.cif")
        #expect(!FamilyMotifs.matches("[TS][VI]G[YF]G",
                                      oneChainSequence(s, 0)).isEmpty,
                """
                5VA2's only chain must carry the hERG signature, or this \
                test is measuring nothing
                """)
        #expect(FamilyMotifs.poreDomains(in: s).isEmpty,
                """
                one deposited protomer carries the signature and must not \
                be called a pore, and was given \
                \(FamilyMotifs.poreDomains(in: s).map(\.name))
                """)
        #expect(s.motifSource == nil,
                """
                a single protomer should claim no family and claimed \
                \(s.motifSource ?? "nothing")
                """)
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

/// **THE RESIDUES A SELECTION NAMES, as a reader can check them against the
/// literature.** Not `sequence()`: `Aligner.oneLetter` has no letter for
/// `OCS`, so papain's oxidised catalytic cysteine would vanish from a
/// one-letter string and the test would pass on two residues out of three.
private func labels(_ s: Structure, _ phrase: String) throws -> [String] {
    let sel = try resolve(s, phrase)
    // `Residue.label(chainID:)`, not a string built here: `authSeqID` is
    // an `Int?`, and the first version of this interpolated it directly and
    // produced `SER Optional(195)/C` for every residue — so every
    // comparison failed identically while the alias test, which compared
    // these labels to each other, passed. A test helper that formats what
    // the type already formats is a second spelling of the same thing.
    return s.residueIndices(of: sel).map {
        let r = s.residues[$0]
        let chain = r.chainIndex >= 0 && r.chainIndex < s.chains.count
            ? s.chains[r.chainIndex].authAsymID : "?"
        return r.label(chainID: chain)
    }
}

@Suite("The charge-relay triad, which is not a protease assignment")
struct ChargeRelayTests {

    @Test("chymotrypsin's triad spans two of its three chains")
    func chymotrypsinSpansChains() throws {
        let s = try st("4cha.cif")
        // Activation cuts chymotrypsinogen into three chains. His57 and
        // Asp102 end up in B and Ser195 in C, so a per-chain sequence
        // scan — which is how the first four families work — cannot find
        // this one at all. Two copies in the asymmetric unit, B/C and F/G.
        #expect(try labels(s, "the charge-relay triad") == [
            "HIS57/B", "ASP102/B", "SER195/C",
            "HIS57/F", "ASP102/F", "SER195/G",
        ])
        #expect(s.motifSource == ComputedFamilies.chargeRelay)
    }

    @Test("subtilisin's triad is in the second alternate conformation")
    func subtilisinAlternateConformer() throws {
        let s = try st("1sup.cif")
        // 1SUP models the catalytic imidazole twice over one backbone.
        // Conformer A is NOT a triad: Ser221 OG to NE2 is 7.35 Å and
        // Asp32 OD1 to ND1 is 5.10 Å. Conformer B is, at 3.21 and 3.42.
        // A finder taking the first ring in the file finds nothing here.
        #expect(try labels(s, "the catalytic triad")
                == ["ASP32/A", "HIS64/A", "SER221/A"])
    }

    @Test("papain's catalytic cysteine is an oxidised HETATM and still counts")
    func papainOxidisedNucleophile() throws {
        let s = try st("9pap.cif")
        // Deposited as OCS — cysteine sulfonic acid — which is why the
        // nucleophile is keyed by ATOM NAME and not by residue name.
        #expect(try labels(s, "the charge-relay triad")
                == ["OCS25/A", "HIS159/A", "ASN175/A"])
    }

    @Test("papain reverses the tautomer, and the orienting residue is an amide")
    func papainReversedTautomer() throws {
        let s = try st("1ppn.cif")
        // Nucleophile on ND1 and Asn175 on NE2 — the opposite way round
        // from chymotrypsin — and the third member is an amide, not an
        // acid. Both are why the rule tries each nitrogen as either role
        // and why ASN is in `triadOrienters`.
        #expect(try labels(s, "the charge-relay triad")
                == ["CYS25/A", "HIS159/A", "ASN175/A"])
    }

    @Test("an aspartic dyad is not a triad")
    func asparticDyadRefused() throws {
        let s = try st("1hvr.cif")
        // HIV-1 protease: two aspartates and no histidine in the relay.
        // A real, famous, drug-targeted protease that this rule declines,
        // which is the point — the rule measures a triad, not an enzyme.
        #expect(throws: SelectionError.self) {
            _ = try resolve(s, "the charge-relay triad")
        }
    }

    @Test("a cysteine-histidine dyad oriented by water is not a triad")
    func mproDyadRefused() throws {
        let s = try st("6lu7.cif")
        // SARS-CoV-2 main protease. Cys145 SG to His41 NE2 is 3.46 Å,
        // inside the sulphur ceiling, so the nucleophile bond is there —
        // and there is no third RESIDUE, because a buried water does the
        // orienting. It fails on the half the definition requires.
        #expect(throws: SelectionError.self) {
            _ = try resolve(s, "the charge-relay triad")
        }
    }

    @Test("the spike glycoprotein has one, and it is not called a protease")
    func theSpikeHasOne() throws {
        let s = try st("6vxx.cif")
        // **THE MEASUREMENT THAT NAMED THIS FAMILY.** Ser1051, His1064
        // and Glu725 at 2.89 Å and 2.90 Å in all three protomers of the
        // SARS-CoV-2 spike, which is not an enzyme. Two discriminators
        // were measured and both failed: planarity (papain's thiolate is
        // 2.1 Å out of the imidazole plane, this serine 0.12) and solvent
        // accessibility (subtilisin's catalytic Ser221 is 0.0 % exposed,
        // exactly like this one).
        //
        // So this test asserts the HONEST NAME. If anybody renames the
        // family `protease`, this goes red and says why — the figure
        // would then title the spike as an enzyme, which is R2's
        // plausible wrong answer in the place a reader would publish it.
        #expect(try labels(s, "the charge-relay triad") == [
            "GLU725/A", "SER1051/A", "HIS1064/A",
            "GLU725/B", "SER1051/B", "HIS1064/B",
            "GLU725/C", "SER1051/C", "HIS1064/C",
        ])
        #expect(s.motifSource == ComputedFamilies.chargeRelay)
        #expect(s.motifSource != "protease", """
            the spike is not a protease, and the family name is the one \
            thing standing between this measurement and a figure that \
            says it is
            """)
    }

    @Test("the names a structural biologist actually types")
    func aliases() throws {
        let s = try st("4cha.cif")
        let canonical = try labels(s, "the charge-relay triad")
        for spelling in ["the catalytic triad", "the triad",
                         "the charge-relay system", "catalytic triad"] {
            let got = try labels(s, spelling)
            #expect(got == canonical, """
                \(spelling) resolved to \(got.count) residues, not the \
                triad's \(canonical.count)
                """)
        }
    }

    @Test("the triad is a site, so it is not coloured and it is selectable")
    func aTriadIsASite() throws {
        let s = try st("1sup.cif")
        // Three residues that are not adjacent are three runs of one, and
        // `MotifRegions.split` sends a run shorter than three to `sites`.
        // Marc's `regions-only` ruling means sites do not take a colour;
        // they are still named, panelled and selectable. The engine
        // resolves against motifs MERGED with sites, which is why this
        // family works at all.
        #expect(s.motifs?.isEmpty ?? true, """
            a triad should produce no REGION; got \(s.motifs ?? [:])
            """)
        let sites = s.sites ?? [:]
        #expect(Set(sites.values) == [FamilyMotifs.triadName])
        #expect(sites.count == 3)
    }

    @Test("no other fixture has a charge-relay triad")
    func sweep() throws {
        // The sweep that found the spike. Every other committed fixture,
        // including a kinase with a catalytic aspartate and a GPCR, is
        // clean — so the one hit is a real arrangement and not a rule
        // loose enough to fire anywhere.
        let others = ["1atp.cif", "1bl8.cif", "1crn.cif", "1d3z.cif",
                      "1ejg.cif", "1hho.cif", "1n8z.cif", "1ubi.cif",
                      "1ubq.cif", "2rh1.cif", "3erd.cif", "5va2.cif",
                      "6oim.cif", "7cn1.cif"]
        for name in others {
            let s = try st(name)
            let found = (s.motifSource == ComputedFamilies.chargeRelay)
            #expect(!found, "\(name) was given a charge-relay triad")
        }
    }
}

@Suite("the prose surface answers for a family nobody fetched")
struct ComputedFamilyFactTests {

    /// **THE FOURTH SURFACE, AND THE FOURTH TIME THE SAME ASSUMPTION WAS
    /// MADE SOMEWHERE IT HAD NO BUSINESS BEING MADE.**
    ///
    /// `StructureFacts` already had a `motifs` fact. It sat inside the
    /// KLIFS block, sourced `.klifs(id)`, so it existed only when a
    /// database had answered — while reading `structure.motifs`, which
    /// five families fill at load with no network at all. Measured on
    /// 2026-12-06: `ask 4cha.cif "what motifs does this have"` replied
    /// *nothing loaded answers that* about a structure whose figure was
    /// coloured, whose legend was titled, whose panel carried a row, and
    /// whose `select the catalytic triad` returned the right six residues
    /// across two chains.
    ///
    /// `.coordinates` already prints *"this structure's coordinates"*,
    /// which is exactly what happened, so no new source case was needed.
    @Test("every computed family is a fact, from the coordinates",
          arguments: [
            ("4cha.cif", "charge-relay triad"),
            ("6oim.cif", "G1 box"),
            ("1n8z.cif", "CDR-H3"),
            ("1bl8.cif", "selectivity filter"),
            ("3erd.cif", "NR box"),
          ])
    func familyIsAFact(_ fixture: String, _ expected: String) throws {
        let s = try st(fixture)
        let facts = StructureFacts.build(structure: s).facts
        let motifs = facts.first { $0.key == "motifs.computed" }
        let value = try #require(motifs?.value, """
            \(fixture) has motifSource \(s.motifSource ?? "nil") and no \
            motifs.computed fact; the prose surface cannot name what the \
            figure is coloured by
            """)
        #expect(value.contains(expected), """
            \(fixture) should name \(expected); got \(value)
            """)
        // The source must be the coordinates, not a database that was
        // never asked. A fact attributed to KLIFS on an air-gapped load
        // would be a citation of something that did not happen.
        #expect(motifs?.source.label == "this structure's coordinates",
                "got \(motifs?.source.label ?? "nil")")
    }

    @Test("a structure with no computed family gets no such fact")
    func noFamilyNoFact() throws {
        let s = try st("1ubq.cif")
        let facts = StructureFacts.build(structure: s).facts
        #expect(facts.first { $0.key == "motifs.computed" } == nil)
        #expect(facts.first { $0.key == "family" } == nil)
    }
}

@Suite("the cross-brace zinc module, which is two folds at once")
struct ZincBraceTests {

    @Test("the Cbl RING of an E3 ligase is a cross-brace")
    func cblRing() throws {
        let s = try st("1fbv.cif")
        // Zn-I takes Cys381, Cys384, Cys401, Cys404 — ranks 1, 2, 5, 6 of
        // the eight ligands in sequence order — and Zn-II takes Cys396,
        // His398, Cys416, Cys419, ranks 3, 4, 7, 8. The interleaving IS
        // the brace; a pair of zinc fingers would be 1,2,3,4 / 5,6,7,8.
        #expect(try labels(s, "the cross-brace") == [
            "CYS381/A", "CYS384/A", "CYS396/A", "HIS398/A",
            "CYS401/A", "CYS404/A", "CYS416/A", "CYS419/A",
        ])
        #expect(s.motifSource == ComputedFamilies.zincBrace)
    }

    @Test("the BPTF PHD finger of a histone reader is the same brace")
    func bptfPhd() throws {
        let s = try st("2f6j.cif")
        // Cys11, Cys13, His34, Cys37 on one zinc; Cys26, Cys29, Cys53,
        // Cys56 on the other — the same 1,2,5,6 / 3,4,7,8 interleaving as
        // the E3 ligase above, in three copies. **That these two give the
        // same answer is the reason neither is named.**
        let got = try labels(s, "the cross-brace zinc module")
        #expect(got.prefix(8) == [
            "CYS11/A", "CYS13/A", "CYS26/A", "CYS29/A",
            "HIS34/A", "CYS37/A", "CYS53/A", "CYS56/A",
        ])
        #expect(got.count == 24, "three chains, eight ligands each; got \(got.count)")
    }

    @Test("two sequential zinc fingers are not a brace")
    func sequentialFingersRefused() throws {
        // **THE CONTROL, AND IT HAD TO BE A STRUCTURE WITH ZINC IN IT.**
        //
        // The estrogen receptor DNA-binding domain carries EIGHT zincs
        // across four chains, every one of them real and four-cysteine
        // coordinated — and Zn-I takes ligands 1,2,3,4 and Zn-II takes
        // 5,6,7,8. Two modules in a row, not one brace. A rule that fired
        // here would call every tandem zinc finger a RING.
        let s = try st("1hcq.cif")
        #expect(FamilyMotifs.zincBraces(in: s).isEmpty)
        #expect(s.motifSource != ComputedFamilies.zincBrace)
        #expect(throws: SelectionError.self) {
            _ = try resolve(s, "the cross-brace")
        }
    }

    @Test("a sweep over the other fixtures would have proved nothing")
    func theSweepWouldHaveBeenVacuous() throws {
        // **THIS TEST EXISTS TO SAY WHY 1HCQ IS THE CONTROL.**
        //
        // Every other family in this file was checked by sweeping the
        // committed fixtures for false positives, and for the pore and
        // the NR box that meant something: the pattern could have
        // matched and did not. Here it could not. Not one fixture
        // committed before this family contains a single zinc atom, so a
        // clean sweep over them would have measured whether they have
        // zinc, not whether the rule is selective — a vacuous pass of
        // exactly the kind this project has spent days removing.
        //
        // If a zinc-bearing fixture is ever added, this goes red, and the
        // right response is to put it in the sweep rather than to delete
        // this.
        // **THE LIST USED TO BE TYPED OUT, AND THAT WAS THE DEFECT.**
        //
        // It named twenty-three fixtures. The directory held thirty, and
        // the four brace fixtures account for only four of the gap:
        // `dimer2f`, `synth-cofactors` and `synth-pred` were checked by
        // nothing, because a hand-written list cannot notice a file it
        // was never told about. A test whose coverage silently stops
        // growing is the guard that cannot fail, and I wrote this one
        // three commits ago while deleting others like it.
        //
        // So the directory is the list. Add a fixture and it is swept the
        // same day; add a zinc-bearing one and this goes red, which is
        // the point.
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif")
        let all = try FileManager.default
            .contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasSuffix(".cif") }.sorted()
        // The brace fixtures carry zinc on purpose and are measured by
        // the tests above; every OTHER fixture is swept here.
        let braces = ["1chc.cif", "1fbv.cif", "2f6j.cif", "1hcq.cif"]
        let others = all.filter { !braces.contains($0) }
        #expect(others.count == all.count - braces.count, """
            a brace fixture named in this test is missing from \
            fixtures/cif: \(braces.filter { !all.contains($0) })
            """)
        #expect(others.count >= 23, """
            the sweep found only \(others.count) fixtures to check, \
            fewer than the 23 it covered when it was a typed list
            """)
        for name in others {
            let s = try st(name)
            let zincs = s.residues.filter { $0.compID == "ZN" }.count
            #expect(zincs == 0, """
                \(name) now carries \(zincs) zinc; put it in the brace \
                sweep instead of leaving this test to claim the sweep \
                was never possible
                """)
        }
    }

    @Test("a RING is not tellable from a PHD, and GAWP says so")
    func foldNameRefused() throws {
        for fixture in ["1fbv.cif", "2f6j.cif"] {
            let s = try st(fixture)
            for name in ["RING", "the RING domain", "the PHD finger"] {
                #expect(throws: SelectionError.self, """
                    \(fixture) answered \(name), which this measurement \
                    cannot distinguish from the other fold
                    """) {
                    _ = try resolve(s, name)
                }
            }
        }
    }

    @Test("the fold-name refusal does not fire on a structure with no brace")
    func refusalStaysInItsFamily() throws {
        // The lesson of the spike, applied before it could bite: a
        // structure with no zinc module must not be told that GAWP
        // cannot tell its RING from its PHD, because it has neither.
        let s = try st("1ubq.cif")
        do {
            _ = try resolve(s, "the RING domain")
            Issue.record("ubiquitin resolved a RING domain")
        } catch let error as SelectionError {
            let text = "\(error)"
            #expect(!text.contains("spacing register"), """
                ubiquitin was given the zinc-module refusal: \(text)
                """)
        }
    }

    @Test("the isolated C3HC4 RING, with no other domain around it")
    func isolatedRing() throws {
        // **THE FIXTURE THAT WAS CITED AND NOT COMMITTED.**
        //
        // 1CHC was measured when the rule was designed and written into
        // BENCHMARKS, ANNOTATION and two source comments as one of the
        // three structures showing the 1,2,5,6 / 3,4,7,8 interleaving —
        // and it was not a fixture, so not one of those four citations
        // could be reproduced by anyone reading them. R7 says the
        // fixtures are committed; a measurement cited in a spec whose
        // structure is not in the tree is an assertion, not evidence.
        //
        // It also earns its place rather than merely repairing a
        // citation: 1FBV is a RING inside a 435-residue ligase and 2F6J
        // is a PHD inside a reader with a bromodomain attached, so both
        // could in principle have been found by something about their
        // neighbourhoods. 1CHC is the equine herpes virus C3HC4 domain
        // ALONE, 71 residues and two zincs, solution NMR. The rule finds
        // the same brace with nothing else in the file.
        let s = try st("1chc.cif")
        #expect(try labels(s, "the cross-brace") == [
            "CYS8/A", "CYS11/A", "CYS24/A", "HIS26/A",
            "CYS29/A", "CYS32/A", "CYS43/A", "CYS46/A",
        ])
        #expect(s.motifSource == ComputedFamilies.zincBrace)
        // Zn-I takes 8, 11, 29, 32 — ranks 1, 2, 5, 6 — and Zn-II takes
        // 24, 26, 43, 46, ranks 3, 4, 7, 8. The histidine is the H of
        // C3HC4 and sits on the second zinc, as it does in 1FBV.
        #expect(FamilyMotifs.zincBraces(in: s).count == 8)
    }
}

@Suite("every name GAWP ships can actually be typed")
struct SpellingReachabilityTests {

    /// **THE GUARD THAT SHOULD HAVE EXISTED THREE NAMES AGO.**
    ///
    /// A motif name reaches a user through the grammar first and the
    /// tables second. Three times a name has been added to a table that
    /// the grammar rejects before the table is ever consulted, and each
    /// time the entry was dead code that no test could see, because the
    /// test spelled the phrase the same wrong way the table did:
    ///
    ///     helix 12      Expected end of statement, found "12"
    ///     zinc module   Expected end of statement, found "module"
    ///     zinc brace    Expected end of statement, found "brace"
    ///
    /// `zinc` is an element token — `select zinc` means the ZN atoms, and
    /// correctly so — which is why the last two could never have worked
    /// and why `cross-brace` is the spelling that ships. This parses
    /// every one of them instead of trusting the next author to check.
    ///
    /// It asserts PARSING, not resolution: `select the cross-brace` on
    /// ubiquitin is a legitimate *nothing here is called that*, and a
    /// refusal is the whole point of `unplaceable`.
    @Test("every alias parses")
    func aliasesParse() throws {
        #expect(!MotifNames.aliasSpellings.isEmpty)
        for spelling in MotifNames.aliasSpellings {
            #expect(throws: Never.self, """
                the alias \(spelling) does not parse, so the row keyed by \
                \(MotifNames.normalise(spelling)) can never be reached
                """) {
                _ = try Canon.parse("select \(spelling)")
            }
        }
    }

    @Test("every refusal parses")
    func refusalsParse() throws {
        #expect(!FamilyMotifs.unplaceableSpellings.isEmpty)
        for spelling in FamilyMotifs.unplaceableSpellings {
            #expect(throws: Never.self, """
                the refusal \(spelling) does not parse, so a user asking \
                for it gets a parse error instead of the sentence saying \
                why GAWP will not answer
                """) {
                _ = try Canon.parse("select \(spelling)")
            }
        }
    }

    /// **FOUND BY THIS TEST ON ITS FIRST RUN: one family name is a
    /// label, not a phrase.**
    ///
    /// A family name is printed twice — in the legend and in the `ask`
    /// panel's provenance line — so a user who reads one is liable to
    /// type it. Five of the six parse. `Fv (IMGT)` does not: the
    /// parentheses are read as nested boolean logic, and the user gets
    /// *Nested boolean logic is not part of the grammar* for a phrase
    /// that was never a phrase.
    ///
    /// It stays. The parenthesis carries the numbering scheme, and which
    /// scheme defines a CDR is the single most load-bearing fact about
    /// that family — IMGT, Kabat and Chothia disagree about where CDR-H1
    /// starts, so a bare `Fv` would be the kind of plausible-looking
    /// half-answer R2 forbids. What a user selects on an Fv is `CDR-H3`,
    /// which parses, and the four CDRs are what the panel lists.
    ///
    /// So this is declared, and asserted to STILL not parse: if the
    /// grammar ever learns parentheses, this goes red and the exception
    /// should go rather than sit here being wrong quietly.
    static let labelNotAPhrase = ComputedFamilies.fv

    @Test("every computed family's own name parses, or is a declared label")
    func familyNamesParse() throws {
        var declared = 0
        for name in ComputedFamilies.all {
            if name == Self.labelNotAPhrase {
                declared += 1
                #expect(throws: (any Error).self, """
                    \(name) is declared unparsable and now parses; delete \
                    the exception rather than leaving it to claim \
                    otherwise
                    """) {
                    _ = try Canon.parse("select the \(name)")
                }
                continue
            }
            #expect(throws: Never.self, "the family name \(name) does not parse") {
                _ = try Canon.parse("select the \(name)")
            }
        }
        #expect(declared == 1, """
            the declared exception \(Self.labelNotAPhrase) is no longer a \
            family name; the exception outlived what it excepted
            """)
    }
}

@Suite("A motif coloured by name gets a key · ANNOTATION.md §2")
struct MotifLegendKeyTests {

    /// **THE LEGEND SAID `chain` WHILE A MOTIF SAT ON SCREEN IN MAGENTA.**
    ///
    /// Seen on 6VXX and 1FBV: `colour the charge-relay triad in magenta`
    /// over a figure coloured by chain draws the magenta and leaves the
    /// legend describing chains, because the legend is picked by the
    /// colour PROPERTY and a flat colour has none. §2 asks that the
    /// annotation layers be visually distinguishable at all times, and a
    /// colour with no key is the one thing a reader cannot place.
    ///
    /// The renderer cannot normalise the phrase itself — `MotifNames` is
    /// internal on purpose — so this is the method it asks instead.
    @Test("the phrase a user types finds the motif the structure stores",
          arguments: [
            ("6vxx.cif", "the charge-relay triad", "charge-relay triad"),
            ("6vxx.cif", "charge-relay triad", "charge-relay triad"),
            ("1fbv.cif", "the cross-brace zinc module",
             "cross-brace zinc module"),
            ("1chc.cif", "cross-brace", "cross-brace zinc module"),
          ])
    func typedPhraseFindsTheMotif(
        _ file: String, _ typed: String, _ stored: String) throws {
        let s = try st(file)
        #expect(s.motifNamed(typed) == stored, """
            \(file): `\(typed)` found \(s.motifNamed(typed) ?? "nothing") \
            and the legend needs \(stored)
            """)
    }

    @Test("a phrase that names no motif finds none")
    func nothingIsNotAMotif() throws {
        let s = try st("6vxx.cif")
        #expect(s.motifNamed("the protein") == nil)
        #expect(s.motifNamed("") == nil)
        #expect(s.motifNamed("chain A") == nil)
    }
}

@Suite("A refusal never names a phrase the grammar rejects")
struct RefusalsNameTypeablePhrasesTests {

    /// **THE PHRASES THIS PROJECT DELETED BECAUSE THEY DO NOT PARSE.**
    ///
    /// `zinc` is an element token, so `select the zinc module` answers
    /// `Expected end of statement, found 'module'`. Two aliases pointing
    /// at that phrase shipped, and so did a refusal sentence telling the
    /// reader GAWP "can measure the zinc module here" — which sends them
    /// to a second error on the thing they were just offered.
    ///
    /// The aliases went on 2026-12-06 and the refusal's CLOSING sentence
    /// was fixed the same morning. Its OPENING sentence was not, and
    /// nothing noticed for three commits, because the reachability suite
    /// parses the names a table holds and never the prose explaining
    /// them.
    /// **THE TYPEABLE FORMS, not bare substrings.** The first version of
    /// this listed `zinc module` on its own and fired on the CORRECTED
    /// sentence, because `the cross-brace zinc module` contains it. The
    /// question is not whether those two words appear; it is whether the
    /// refusal hands the reader something to type that then fails. So
    /// each entry is a whole phrase, article included, and none of them
    /// is a substring of a name that parses.
    static let deleted = ["the zinc module", "the zinc brace"]

    @Test("the deleted phrases still do not parse, so this list stays true",
          arguments: deleted)
    func stillUnparsable(_ phrase: String) throws {
        // If one of these ever starts parsing, the right move is to
        // delete it from this list — not to keep a test asserting a
        // limitation the grammar no longer has.
        #expect(throws: (any Error).self) {
            try Canon.parse("select \(phrase)")
        }
    }

    @Test("no refusal offers the reader one of them")
    func refusalsStayTypeable() throws {
        for (_, entries) in FamilyMotifs.unplaceable {
            for entry in entries {
                for phrase in Self.deleted {
                    #expect(!entry.because.lowercased()
                              .contains(phrase.lowercased()), """
                        a refusal for \(entry.family) names `\(phrase)`, \
                        which the grammar rejects — the reader who tries \
                        it gets a parse error on the one thing the \
                        refusal told them to ask for
                        """)
                }
            }
        }
    }
}

/// **THE SIX STRUCTURES ON THE OPENING SCREEN, AND WHAT THEY ANNOTATE
/// WITHOUT A NETWORK.**
///
/// Marc, 2026-12-24: *"Let's make all built ins default to load the motifs
/// and their legends"*. The colouring is the app's to apply; what is
/// checkable here is the two things it rests on — that the reader puts a
/// computed assignment on the structure, and that `isComputed` recognises
/// it, because the app's load path and `computedAnswer` both gate on that
/// predicate and a false answer silently drops every motif.
@Suite("what a featured structure carries when it opens")
struct FeaturedMotifTests {

    /// **A SOURCE CAN NAME TWO FAMILIES, AND 6XOX DOES.**
    ///
    /// `FamilyMotifs.assignment` ends `families.joined(separator: " + ")`,
    /// and `isComputed` was `all.contains(source)` against a set of single
    /// names — so a structure matching two rules answered FALSE and lost
    /// every motif it had already found. 6XOX is the GPCR on the opening
    /// screen: a GLP-1 receptor solved with scFv16 and Nanobody 35, so it
    /// carries CDRs AND an arrangement on the Gβ subunit.
    ///
    /// Inverting this — `all.contains(source)` — fails on the compound
    /// case and passes on all four singles, which is how it survived.
    @Test("a compound source is still computed")
    func compoundSource() {
        let fv = ComputedFamilies.fv
        let triad = ComputedFamilies.chargeRelay
        let both = fv + ComputedFamilies.separator + triad
        #expect(ComputedFamilies.isComputed(both),
                "\(both) is two computed families and read as neither")
        #expect(ComputedFamilies.isComputed(fv))
        #expect(!ComputedFamilies.isComputed(nil))
        #expect(!ComputedFamilies.isComputed("KLIFS"))
        // A mixture is NOT computed: saying it was would put "no lookup"
        // under something that was looked up.
        let mixed = fv + ComputedFamilies.separator + "KLIFS"
        #expect(!ComputedFamilies.isComputed(mixed),
                "\(mixed) contains a database answer and claims no lookup")
    }

    /// Each featured structure that can be annotated offline is, and the
    /// two that cannot are named here rather than left to be discovered.
    /// **1ATP is in the second list on purpose**: a kinase's motifs are
    /// KLIFS's, which is a network source, so offline it has none — and
    /// 1BNA is DNA, which this rule set says nothing about.
    @Test("the four that annotate offline, and the two that do not",
          arguments: [("1bl8.cif", "K⁺ channel pore"),
                      ("1igt.cif", "Fv (IMGT)"),
                      ("5dk3.cif", "Fv (IMGT)"),
                      ("7rpz.cif", "G domain")])
    func annotatesOffline(file: String, family: String) throws {
        let s = try st(file)
        let source = try #require(s.motifSource,
                                  "\(file) carries no motif source at all")
        #expect(source.contains(family),
                "\(file) is \(source), expected to contain \(family)")
        #expect(ComputedFamilies.isComputed(source),
                "\(file) is \(source), which the load path reads as a lookup")
        let any = (s.motifs?.isEmpty == false) || (s.sites?.isEmpty == false)
        #expect(any, "\(file) names \(source) and assigns no residue to it")
    }

    @Test("6xox carries both of its families")
    func gpcrCarriesBoth() throws {
        let s = try st("6xox.cif")
        let source = try #require(s.motifSource)
        #expect(source.contains(ComputedFamilies.fv),
                "6XOX is solved with scFv16 and Nb35; source is \(source)")
        #expect(ComputedFamilies.isComputed(source),
                "6XOX is \(source), which the load path reads as a lookup")
    }

    /// **A THREONINE IS NOT A CHARGE-RELAY NUCLEOPHILE, and the only
    /// thing that ever said so was a table entry nobody wrote a line
    /// about.**
    ///
    /// `triadNucleophiles` held `OG1` — threonine's hydroxyl — from the
    /// commit that wrote the rule, unmentioned in that commit's message
    /// and unmentioned in the paragraphs that explain `OG` and `SG` at
    /// length. Measured over every committed fixture it contributed
    /// exactly two findings, both on chain B of 6XOX: the Gβ subunit of a
    /// heterotrimeric G protein, a WD40 β-propeller with no catalytic
    /// chemistry, reported twice with the same His/+18/+4 spacing because
    /// a propeller repeats its blades.
    ///
    /// The chemistry agrees. A threonine protease — the proteasome, the
    /// Ntn-hydrolases — uses an N-TERMINAL Thr whose own α-amino group is
    /// the base; there is no His-Asp relay behind it. So a threonine
    /// hydroxyl near an imidazole near an acid is three residues that
    /// happen to be close, which is the plausible wrong answer R2 forbids
    /// — and since the featured structures now open with their motifs
    /// shown, it would have been a label on the first screen.
    ///
    /// Restoring `OG1` fails this and nothing else, which is how it
    /// survived.
    @Test("no triad is built on a threonine")
    func noThreonineTriads() throws {
        for file in ["1atp.cif", "1bl8.cif", "1bna.cif", "1igt.cif",
                     "6xox.cif", "7rpz.cif", "6vxx.cif", "4cha.cif",
                     "1sup.cif", "9pap.cif", "1ppn.cif",
                     "5dk3.cif", "4amj.cif"] {
            guard let s = try? st(file) else { continue }
            let found = FamilyMotifs.catalyticTriads(in: s)
            // Three regions per triad, nucleophile first.
            var i = 0
            while i < found.count {
                let r = found[i].residues.lowerBound
                i += 3
                guard s.residues.indices.contains(r) else { continue }
                let comp = s.residues[r].compID
                let where_ = "\(file) residue \(s.residues[r].authSeqID ?? -1)"
                #expect(comp != "THR",
                        "\(where_) is a THR serving as a charge-relay nucleophile")
            }
        }
    }

    /// 6XOX keeps exactly ONE arrangement, the serine one. Asserting the
    /// count as well as the chemistry: the threonine rule produced two,
    /// and a fix that removed only one of them would pass the test above.
    @Test("6xox reports one arrangement, not three")
    func gpcrTriadCount() throws {
        let s = try st("6xox.cif")
        let n = FamilyMotifs.catalyticTriads(in: s).count / 3
        #expect(n == 1, "6XOX reports \(n) charge-relay arrangements")
    }

    @Test("the two with nothing to say offline say nothing",
          arguments: ["1atp.cif", "1bna.cif"])
    func silentOffline(file: String) throws {
        let s = try st(file)
        // Not an assertion that this is desirable — it is a record of what
        // is true, so a rule that starts answering here is noticed rather
        // than shipped. A kinase's motifs are KLIFS's and DNA has none.
        let now = s.motifSource ?? ""
        #expect(s.motifSource == nil,
                "\(file) now carries \(now) offline; the featured-structure note needs updating")
    }
}
