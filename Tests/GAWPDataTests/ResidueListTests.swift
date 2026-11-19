import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

@Suite("§5's list production, for residues too")
struct ResidueListTests {

    static func structure(_ n: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/\(n).cif"))
    }

    /// **§5 writes `list := id ("," id)* (("and" | "or") id)?` as part of
    /// `noun-phrase := [count] entity list? filter*`, with no restriction on
    /// which entity.** It was implemented for chains, models and frames only:
    ///
    ///     show residues 238 and 240  → "Nested boolean logic is not part of
    ///                                   the grammar"
    ///     show residues 238, 240     → "Expected a transparency percentage"
    ///
    /// The second is the worse of the two — a comma fell through to the
    /// transparency clause, so the error named a feature the statement never
    /// mentioned.
    @Test("a residue list selects exactly its residues")
    func listSelectsItsResidues() throws {
        let s = try Self.structure("1ubq")
        let engine = SelectionEngine(structure: s)
        // 1UBQ's sequence begins MQIFVKTLTG KTITLEVEPS DTIENVKAKI, so
        // residue 10 is Gly (N CA C O), 20 is Ser (+CB OG) and 30 is Ile
        // (+CB CG1 CG2 CD1): 4, 6 and 8 atoms.
        let two = try engine.resolve(
            Canon.parse("select residues 10 and 20").object!)
        #expect(two.count == 10, "\(two.count) atoms for Gly10 + Ser20")
        let three = try engine.resolve(
            Canon.parse("select residues 10, 20 and 30").object!)
        #expect(three.count == 18, "\(three.count) atoms for Gly+Ser+Ile")
    }

    /// The RANGE form must survive unchanged — there is one representation of
    /// a residue range, and a list must not become a second.
    @Test("a range is still a range")
    func rangeIsUntouched() throws {
        let s = try Self.structure("1ubq")
        let engine = SelectionEngine(structure: s)
        #expect(try Canon.parse("show residues 10 to 12").render()
                == "show residues from 10 to 12")
        let r = try engine.resolve(
            Canon.parse("select residues 10 to 12").object!)
        #expect(r.count > 10, "\(r.count)")
    }

    /// **A typo in a list must be LOUD.** Selecting the others quietly would
    /// leave a figure short of one sidechain with nothing said — and the
    /// author would never know which.
    @Test("a number not in the file is refused")
    func missingNumberRefused() throws {
        let s = try Self.structure("1ubq")
        let engine = SelectionEngine(structure: s)
        #expect(throws: SelectionError.self) {
            _ = try engine.resolve(
                Canon.parse("select residues 10 and 9999").object!)
        }
    }

    /// `or` over single residues is still a union: a residue cannot be two
    /// numbers at once, so an intersection would select nothing and read as
    /// a silent empty.
    @Test("or over residues is a union")
    func orIsUnion() throws {
        let s = try Self.structure("1ubq")
        let engine = SelectionEngine(structure: s)
        let sel = try engine.resolve(
            Canon.parse("select residues 10 or 20").object!)
        #expect(sel.count == 10, "\(sel.count)")
    }
}

@Suite("§5.1's equivalent filter — the one nothing implemented")
struct EquivalentFilterTests {

    /// **`Filter.Kind.equivalent` has been in the AST since Phase 1** and
    /// `"the equivalent"` has been in the filter keyword table just as long.
    /// No clause read either, so §5.1's own filter list had one entry
    /// nothing could parse — and it was the entry §9 builds its
    /// cross-structure example on.
    @Test("the filter parses and keeps its operands")
    func filterParses() throws {
        let st = try Canon.parse(
            "show residues 10 the equivalent residue of wild type")
        // `ObjectPhrase` is an enum; the filters live on its noun phrase.
        let np = try #require(st.object?.nounPhrase)
        let f = try #require(np.filters.first { $0.kind == .equivalent })
        #expect(f.operands == ["residue", "wild type"], "\(f.operands)")
        let why = "\(f.canonical)"
        #expect(f.canonical == "the equivalent residue of wild type", "\(why)")
    }

    /// Two tables had to change for the clause to be REACHED: the keyword
    /// gate and the clause switch. The clause alone was dead code behind
    /// `filterHead`'s `default: return nil` — which is what the comment forty
    /// lines above it in that same function already records happening to
    /// `not well supported by density`.
    @Test("the filter head is recognised without breaking the article")
    func articleStillWorks() throws {
        // `the` is a filter head ONLY before `equivalent`; everywhere else it
        // is an article, and claiming it unconditionally would break every
        // statement in the language.
        #expect(try Canon.parse("show the protein as cartoon").render()
                == "show the protein as cartoon")
        #expect(try Canon.parse("show the ligand").render()
                == "show the ligand")
        #expect(try Canon.parse("colour the protein by chain").render()
                == "colour the protein by chain")
    }

    /// **§9: "Cross-structure equivalence only ever goes through a frozen
    /// alignment."** Without one, this must refuse and name the alignment to
    /// run — not guess an equivalence from residue numbers two structures
    /// need not share.
    @Test("without an alignment it refuses and names the remedy")
    func needsAlignment() throws {
        let wt = try ResidueListTests.structure("1ubq")
        let mut = try ResidueListTests.structure("1ubi")
        var set = StructureSet()
        set.add(mut, as: "the mutant")
        set.add(wt, as: "wild type")
        let engine = SelectionEngine(structure: mut, peers: set,
                                     selfName: "the mutant")
        var thrown: Error?
        do {
            _ = try engine.resolve(Canon.parse(
                "select residues 10 the equivalent residue of wild type")
                .object!)
        } catch { thrown = error }
        let message = "\(thrown.map { "\($0)" } ?? "no error")"
        #expect(message.contains("not been aligned"), "\(message)")
        #expect(message.contains("align"), "it does not name the remedy")
    }

    /// A structure is not its own equivalent. The renderer applies a
    /// statement to every loaded structure, so this filter reaches the
    /// reference as well as the mobile one — and asked to align wild type to
    /// wild type, the comparator produced advice no one can follow.
    @Test("a structure is not its own equivalent")
    func notItsOwnEquivalent() throws {
        let wt = try ResidueListTests.structure("1ubq")
        var set = StructureSet()
        set.add(wt, as: "wild type")
        let engine = SelectionEngine(structure: wt, peers: set,
                                     selfName: "wild type")
        var thrown: Error?
        do {
            _ = try engine.resolve(Canon.parse(
                "select residues 10 the equivalent residue of wild type")
                .object!)
        } catch { thrown = error }
        let message = "\(thrown.map { "\($0)" } ?? "no error")"
        #expect(message.contains("not its own equivalent"), "\(message)")
        // And NOT the vague-term boilerplate: §5.1 specifies this filter
        // exactly, so borrowing `needsResolver` wrapped a precise message in
        // a false one.
        #expect(!message.contains("vague term"), "\(message)")
    }
}

@Suite("§5.1's `at member-ref`, one member at a time")
struct AtMemberTests {

    /// **`at model N` needed nothing new.** `modelReference` has selected
    /// atoms by model number since Phase 1 — it is how `hint == .models`
    /// resolves — and a multi-model file carries them. Only the filter case
    /// was never written, so the whole family threw `unsupportedFilter` and
    /// the one member that works went with it.
    @Test("at model selects exactly one model")
    func atModelSelectsOne() throws {
        let s = try ResidueListTests.structure("1d3z")
        let engine = SelectionEngine(structure: s)
        let sel = try engine.resolve(
            Canon.parse("select residues at model 3").object!)
        // 1D3Z is 12,310 atoms over ten models, so one model is exactly
        // 1,231 — arithmetic the file itself settles.
        #expect(s.atomCount == 12310, "\(s.atomCount)")
        #expect(sel.count == s.atomCount / 10, "\(sel.count)")
    }

    /// Every model must be reachable, and none may overlap: the ten
    /// selections partition the file.
    @Test("the models partition the file")
    func modelsPartition() throws {
        let s = try ResidueListTests.structure("1d3z")
        let engine = SelectionEngine(structure: s)
        var total = 0
        for m in 1...10 {
            let sel = try engine.resolve(
                Canon.parse("select residues at model \(m)").object!)
            total += sel.count
        }
        #expect(total == s.atomCount, "\(total) vs \(s.atomCount)")
    }

    /// **A frame is not a model, and the refusal says which.** The four
    /// members GAWP cannot serve are refused separately and for their own
    /// reasons, so a user is told which of the five they asked for rather
    /// than that `at` is unsupported.
    @Test("a frame is distinguished from a model")
    func frameIsNotAModel() throws {
        let s = try ResidueListTests.structure("1d3z")
        let engine = SelectionEngine(structure: s)
        var thrown: Error?
        do {
            _ = try engine.resolve(
                Canon.parse("select residues at frame 1").object!)
        } catch { thrown = error }
        let m = "\(thrown.map { "\($0)" } ?? "no error")"
        #expect(m.contains("trajectory"), "\(m)")
        #expect(m.contains("at model"), "it does not name what does work: \(m)")
    }

    /// A model number not in the file names the ones that are, rather than
    /// selecting nothing and looking like an answer.
    @Test("a missing model names the models that exist")
    func missingModelNamesThem() throws {
        let s = try ResidueListTests.structure("1d3z")
        let engine = SelectionEngine(structure: s)
        var thrown: Error?
        do {
            _ = try engine.resolve(
                Canon.parse("select residues at model 99").object!)
        } catch { thrown = error }
        let m = "\(thrown.map { "\($0)" } ?? "no error")"
        #expect(m.contains("10 model"), "\(m)")
    }
}

@Suite("Ranking over an ensemble")
struct EnsembleRankingTests {

    /// **"The top 5 residues" must be five DISTINCT residues.**
    ///
    /// On a ten-model ensemble the reader gives each model its own residue
    /// entries — 1D3Z has 760 for 76 residues — and every copy of a residue
    /// shares its RMSF value. So a ranking over ENTRIES returns the same
    /// residue five times: the count is right, the content is wrong, and
    /// nothing in the figure says so.
    @Test("the top 5 by RMSF are five different residues")
    func topFiveAreDistinct() throws {
        let s = try ResidueListTests.structure("1d3z")
        var engine = SelectionEngine(structure: s)
        engine.rankingProperty = "RMSF"
        let sel = try engine.resolve(
            Canon.parse("select the top 5 residues by RMSF").object!)
        var seen = Set<Int>()
        for (i, r) in s.residues.enumerated() where
            r.atoms.contains(where: { sel.contains($0) }) {
            _ = i
            seen.insert(r.authSeqID ?? -1)
        }
        let why = "picked \(seen.count) distinct residue number(s): "
            + "\(seen.sorted())"
        #expect(seen.count == 5, "\(why)")
    }
}

@Suite("§5.1's `when` condition, delimited")
struct WhenFilterTests {

    /// **`when` ate the rest of the statement.**
    ///
    /// `while !done { words.append(…) }` consumed everything to the end, so
    /// `show residues when the pocket is open AS STICKS` put `as sticks`
    /// inside the condition. The statement then had no style, drew nothing,
    /// and said nothing — the one combination R2 forbids outright.
    ///
    /// §12's example is `select frames when the pocket is open` with nothing
    /// after it, which is why greedy consumption looked correct for as long
    /// as nobody wrote a style on the same line.
    @Test("a style after a when condition survives")
    func styleSurvives() throws {
        let st = try Canon.parse(
            "show residues when the pocket is open as sticks")
        let f = try #require(st.object?.nounPhrase?.filters
            .first { $0.kind == .when })
        #expect(f.operands.first == "the pocket is open", "\(f.operands)")
        // The style must be a MODIFIER, not part of the condition.
        let style = st.modifiers.first { $0.kind == .asStyle }
        #expect(style?.operands.first == "sticks",
                "the style was eaten: \(st.modifiers)")
        // And it round-trips.
        #expect(st.render()
                == "show residues when the pocket is open as sticks",
                "\(st.render())")
    }

    /// `when` with nothing after it is incomplete, not a condition of zero
    /// words — which would have matched everything.
    @Test("a bare when is refused")
    func bareWhenRefused() {
        #expect(throws: (any Error).self) {
            _ = try Canon.parse("show residues when")
        }
    }

    /// The refusal names a CLASSIFIER, because the condition names one. The
    /// generic "needs data GAWP has not computed yet" sent a user looking
    /// for a file.
    @Test("the refusal names the classifier and what does work")
    func refusalNamesClassifier() throws {
        let s = try ResidueListTests.structure("1ubq")
        let engine = SelectionEngine(structure: s)
        var thrown: Error?
        do {
            _ = try engine.resolve(Canon.parse(
                "select residues when the pocket is open").object!)
        } catch { thrown = error }
        let m = "\(thrown.map { "\($0)" } ?? "no error")"
        #expect(m.contains("classifier"), "\(m)")
        #expect(m.contains("buried"), "it does not name what works: \(m)")
    }
}
