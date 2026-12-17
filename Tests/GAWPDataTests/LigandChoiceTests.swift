import Testing
import Foundation
@testable import GAWPData

/// **WHICH LIGAND THE CARD OPENS ON.**
///
/// Marc, 2026-12-02: *"an annotated RDKit panel showing the main ligand or
/// cofactor (not crystallisation artifacts, use navigation to switch if
/// there are multiple)"*.
///
/// "Not crystallisation artifacts" is a judgement, so it is written down
/// where a test can reach it. These check it against structures whose
/// subject is not in dispute: PKA was solved with ATP, haemoglobin carries
/// haem, the β2-adrenergic receptor was solved with carazolol bound, and
/// ubiquitin has nothing at all.
@Suite("which ligand the card is about")
struct LigandChoiceTests {

    static func structure(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)")
        return try StructureFile.read(contentsOf: url)
    }

    static func best(_ name: String) throws -> LigandChoice.Candidate? {
        LigandChoice.rank(in: try structure(name)).first
    }

    /// **THE SUBJECT OF THE STRUCTURE, on four where it is not arguable.**
    @Test("the card opens on the ligand the structure was solved for")
    func theRightLigand() throws {
        let atp = try #require(try Self.best("1atp.cif"))
        #expect(atp.code == "ATP",
                "PKA's card opens on \(atp.code), not the nucleotide")
        let hem = try #require(try Self.best("1hho.cif"))
        #expect(hem.code == "HEM",
                "haemoglobin's card opens on \(hem.code), not the haem")
        #expect(LigandChoice.rank(in: try Self.structure("1ubq.cif")).isEmpty,
                "ubiquitin was given a ligand it does not have")
    }

    /// **THE CASE THAT BROKE THE FIRST RULE.**
    ///
    /// 2RH1 is the β2-adrenergic receptor solved with CARAZOLOL bound, and
    /// the first ranking opened its card on CHOLESTEROL: 28 heavy atoms
    /// against carazolol's 22, so size alone put the lipid first and size
    /// alone was what that version trusted. Carazolol is the more buried
    /// of the two — 20 protein contacts against 13 — and burial is the
    /// only signal here that measures what the protein closed around.
    @Test("a membrane protein's card opens on the drug, not the lipid")
    func lipidDoesNotWin() throws {
        let ranked = LigandChoice.rank(in: try Self.structure("2rh1.cif"))
        let best = try #require(ranked.first)
        #expect(best.code == "CAU",
                "the β2 receptor's card opens on \(best.code) (\(best.reason))")
        // Cholesterol is still OFFERED — some structures are about it —
        // and is simply not first.
        #expect(ranked.contains { $0.code == "CLR" },
                "cholesterol was removed rather than demoted")
        let chol = try #require(ranked.first { $0.code == "CLR" })
        #expect(chol.reason.contains("crystallisation additive"),
                "cholesterol is ranked without saying why: \(chol.reason)")
        #expect(best.score > chol.score,
                "carazolol scores \(best.score) against cholesterol's \(chol.score)")
    }

    /// **A DEMOTION IS NOT A DELETION.** Any additive can be the subject —
    /// there are structures solved to understand glycerol binding — and a
    /// card that refused to show one would be wrong in a way its reader
    /// cannot fix. Every non-solvent component is offered.
    @Test("every bound component is offered, additives included")
    func nothingIsHidden() throws {
        let s = try Self.structure("1atp.cif")
        let ranked = LigandChoice.rank(in: s)
        // **ONE ENTRY PER COMPONENT, not per copy.** 1ATP has ATP and
        // TWO manganese ions, and the card offers two things to look at
        // rather than three. See `copies`: 6VXX carries sixty-three NAG,
        // one sugar repeated at every glycosylation site, and stepping
        // through all of them to discover they are the same sugar is not
        // switching between anything.
        #expect(ranked.count == 2,
                "1ATP offers \(ranked.map(\.code)), not two components")
        let mn = try #require(ranked.first { $0.code == "MN" },
                              "the manganese was hidden rather than ranked below")
        #expect(mn.copies == 2, "the manganese reports \(mn.copies) copies")
        #expect(mn.reason.contains("2 copies bound"),
                "the card does not say how many: \(mn.reason)")
        // ATP is a single copy, so it says nothing about copies at all.
        let atp = try #require(ranked.first { $0.code == "ATP" })
        #expect(atp.copies == 1)
        #expect(!atp.reason.contains("copies"),
                "a lone ligand mentions copies: \(atp.reason)")
        // And no water or polymer residue reached the list.
        for c in ranked {
            #expect(!["HOH", "DOD", "WAT"].contains(c.code),
                    "a water was offered as a ligand")
            #expect(c.code != "ALA" && c.code != "GLY",
                    "a polymer residue was offered as a ligand")
        }
    }

    /// **AN ION IS JUDGED ON ITS BURIAL, NOT ON ITS ELEMENT.** The same
    /// magnesium can be a catalytic cofactor or a buffer component, and
    /// the difference shows in how much protein it touches.
    @Test("a structural ion says how buried it is")
    func ionsSayWhy() throws {
        let ranked = LigandChoice.rank(in: try Self.structure("1atp.cif"))
        let mn = try #require(ranked.first { $0.code == "MN" })
        #expect(mn.contacts >= 3,
                "the catalytic manganese has \(mn.contacts) protein contacts")
        #expect(mn.reason.contains("probably structural"),
                "a buried ion reads: \(mn.reason)")
        #expect(mn.heavyAtoms == 1, "a manganese ion has \(mn.heavyAtoms) heavy atoms")
    }

    /// **EVERY CANDIDATE SHOWS ITS WORKING**, so a reader can disagree
    /// with the order rather than only with the answer.
    @Test("every candidate carries its evidence and its sentence")
    func evidenceAndStatement() throws {
        let ranked = LigandChoice.rank(in: try Self.structure("2rh1.cif"))
        #expect(!ranked.isEmpty)
        for c in ranked {
            #expect(!c.reason.isEmpty, "\(c.code) is ranked with no reason")
            #expect(c.statement.hasPrefix("select residue "),
                    "\(c.code) writes '\(c.statement)'")
            #expect(!c.atoms.isEmpty, "\(c.code) names no atoms")
            #expect(!c.label.isEmpty, "\(c.code) has no label")
        }
        // §1: a click writes a line, and the line names a real residue.
        let best = try #require(ranked.first)
        #expect(best.statement.contains("\(best.number)"),
                "the statement does not name the residue: \(best.statement)")
    }

    /// **SIXTY-THREE COPIES OF ONE SUGAR IS ONE LIGAND.**
    ///
    /// 6VXX is the SARS-CoV-2 spike trimer, and its card read "1 of 63":
    /// NAG, repeated at every glycosylation site. Marc asked for
    /// navigation *"to switch if there are multiple"*, and he meant
    /// multiple LIGANDS. The best-placed copy represents the rest,
    /// because its contacts are what earned the position.
    @Test("navigation steps between distinct components, not copies")
    func copiesAreGrouped() throws {
        let ranked = LigandChoice.rank(in: try Self.structure("6vxx.cif"))
        #expect(ranked.count == 1,
                "the spike trimer offers \(ranked.count) things to look at")
        let nag = try #require(ranked.first)
        #expect(nag.code == "NAG", "it opens on \(nag.code)")
        #expect(nag.copies == 63, "it reports \(nag.copies) copies")
        #expect(nag.reason.contains("63 copies bound"),
                "the card does not say how many: \(nag.reason)")
        // The one shown is a real copy with a real position, so a click
        // still reaches the figure.
        #expect(!nag.atoms.isEmpty)
        #expect(nag.phrase.hasPrefix("residue "))
    }

    /// **THE RANKING IS COMPUTED ON THE MAIN ACTOR, so it has to be
    /// fast, and it was not.**
    ///
    /// The first version compared each candidate's atoms against every
    /// polymer atom in turn. On 6VXX — the SARS-CoV-2 spike trimer,
    /// 23,694 atoms and 63 bound components — that is tens of millions of
    /// distance tests: **13.8 seconds** in a debug build, all of it in
    /// `body`, all of it with the window frozen. `NeighbourGrid` has been
    /// in `Selection` since Phase 1 and does exactly this job; using it
    /// took the same structure to **0.77 s**, eighteen times faster, with
    /// every count unchanged.
    ///
    /// A correctness test would not have caught this: the answers were
    /// right the whole time. This one asserts the SHAPE of the work, by
    /// timing the largest structure in the corpus — a bound on an
    /// operation the user waits for, not a benchmark.
    @Test("ranking a 23,000-atom structure does not freeze the window")
    func ranksLargeStructuresQuickly() throws {
        let s = try Self.structure("6vxx.cif")
        #expect(s.atomCount > 20_000,
                "6VXX has \(s.atomCount) atoms, so this measures the wrong thing")
        let started = Date()
        let ranked = LigandChoice.rank(in: s)
        let took = Date().timeIntervalSince(started)
        #expect(!ranked.isEmpty, "the spike trimer ranked nothing")
        // Generous against the 0.77 s measured in a DEBUG build on the
        // build host, because a test that fails on a busy machine teaches
        // people to re-run it. The all-pairs version took 13.8 s and
        // would fail this by a factor of three.
        #expect(took < 5,
                "ranking 6VXX took \(took) s, and it runs on the main actor")
    }

    /// **A STABLE ORDER.** Two equal candidates must not swap places
    /// between runs — the defect that drew dasatinib three different ways
    /// in one afternoon.
    @Test("the ranking is the same on every run")
    func deterministic() throws {
        let s = try Self.structure("2rh1.cif")
        let a = LigandChoice.rank(in: s).map(\.id)
        let b = LigandChoice.rank(in: s).map(\.id)
        let c = LigandChoice.rank(in: s).map(\.id)
        #expect(a == b && b == c,
                "three runs gave \(Set([a, b, c]).count) different orders")
    }
}
