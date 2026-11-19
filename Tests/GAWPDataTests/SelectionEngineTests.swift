import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

@Suite("`of` and `in` name the same things")
struct OfEntityTests {

    /// **`residues of the protein` threw** — with *"nothing in this structure
    /// is called 'the protein'"*, about a protein that is plainly there.
    ///
    /// `.ofStructure` required its operand to be a structure NAME and threw
    /// otherwise; `.inScope` fell back to the general resolver. So
    /// `residues IN the protein` worked and `residues OF the protein` did
    /// not, for no reason a user could guess, and the error said the opposite
    /// of the truth.
    ///
    /// Found by running `gawp-cli compare` with a phrase I would naturally
    /// type, not by a test.
    @Test("of and in agree on an entity")
    func ofAndInAgree() throws {
        let s = try OfEntityTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        for entity in ["the protein", "the ligand"] {
            let a = try engine.resolve(
                Canon.parse("select residues of \(entity)").object!)
            let b = try engine.resolve(
                Canon.parse("select residues in \(entity)").object!)
            #expect(a.count == b.count,
                    "\(entity): of \(a.count) vs in \(b.count)")
            #expect(a.count > 0, "\(entity) selected nothing")
        }
    }

    /// **The article, added or omitted.** `atoms of water` canonicalises its
    /// operand to "the water", which the target table does not list — while
    /// `water` and `waters` are both there. A user cannot be expected to know
    /// which spelling a clause will produce.
    @Test("an entity resolves with or without its article")
    func articleIsOptional() throws {
        let s = try OfEntityTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        var counts: Set<Int> = []
        for phrase in ["atoms of water", "atoms of the water",
                       "residues of waters"] {
            let sel = try engine.resolve(Canon.parse("select \(phrase)").object!)
            counts.insert(sel.count)
        }
        #expect(counts.count == 1, "three spellings gave \(counts)")
        // 1ATP's waters — the same 103 the bond inference reports as oxygens
        // with no bonded neighbour.
        #expect(counts.first == 103, "\(counts)")
    }

    /// **The literal lookup wins.** Stripping articles unconditionally is
    /// what broke `call that the pocket` once before, so the article
    /// fallback is tried only after the exact phrase fails — and phrases that
    /// live in the table WITH their article still match themselves.
    @Test("a phrase that includes its article still matches itself")
    func literalPhrasesStillMatch() throws {
        let s = try OfEntityTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        // `the pocket` needs computation GAWP has not done, and must say so
        // rather than resolving to something else or to nothing.
        #expect(throws: SelectionError.self) {
            _ = try engine.resolve(
                Canon.parse("select residues of the pocket").object!)
        }
        // And the canonicaliser is untouched.
        #expect(try Canon.parse("call that the pocket").render()
                == "call that the pocket")
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/\(name).cif"))
    }
}

@Suite("GRAMMAR.md §6 vague terms say what is true")
struct VagueTermTests {

    /// **"Nothing in this structure is called 'the catalytic triad'" is false
    /// about every kinase ever deposited.**
    ///
    /// §6 lists the vague terms verbatim — `the binding site`, `the pocket`,
    /// `the interface`, `the catalytic triad`, `the hinge`, `the HRD motif`,
    /// `the oxyanion hole` — as terms *requiring resolvers*. Five of them
    /// reached the generic unresolved-reference error, which tells a user
    /// their structure lacks a feature it plainly has.
    ///
    /// The truth is that GAWP has no detector. Saying so is the difference
    /// between a missing feature and a wrong answer about the data.
    @Test("a vague term with no resolver says so")
    func vagueTermsAreHonest() throws {
        let s = try VagueTermTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        for term in ["the binding site", "the catalytic triad", "the hinge",
                     "the HRD motif", "the oxyanion hole"] {
            let object = try #require(
                Canon.parse("select \(term)").object)
            var thrown: Error?
            do { _ = try engine.resolve(object) } catch { thrown = error }
            let message = "\(thrown.map { "\($0)" } ?? "no error")"
            #expect(message.contains("vague term"),
                    "\(term) → \(message)")
            // And it must NOT claim the structure lacks the thing.
            #expect(!message.contains("nothing in this structure"),
                    "\(term) still denies the feature exists")
        }
    }

    /// **Two of §6's seven have real answers and must keep them.**
    ///
    /// `the interface` is computed from inter-chain contacts — a real answer
    /// rather than a guess — and `the pocket` refuses through its own path
    /// with its own message. Neither should be swallowed by the vague-term
    /// list, which would turn working behaviour into a refusal.
    @Test("the interface still resolves")
    func interfaceStillResolves() throws {
        let s = try VagueTermTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        let sel = try engine.resolve(
            Canon.parse("select the interface").object!)
        // The kinase–inhibitor interface: real contacts, not the whole file.
        #expect(sel.count > 100, "\(sel.count)")
        #expect(sel.count < s.atomCount / 2,
                "\(sel.count) of \(s.atomCount) is not an interface")
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/\(name).cif"))
    }
}
