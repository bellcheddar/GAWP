import Testing
import Foundation
@testable import GAWPGrammar
@testable import GAWPData

/// **A noun that resolves as an OBJECT resolves as a filter's TARGET.**
///
/// `SelectionEngine` keeps its own table of the nouns `within N Å of` and
/// `touching` may point at. It was topped up by hand twice, each time with a
/// comment saying a word that resolves as a noun must resolve as a target,
/// and on 2026-12-01 it was 65 spellings behind the parser's:
///
///     select the strands                             496 atoms
///     select residues within 5 Å of the strands      nothing in this
///                                                    structure is called
///                                                    'the strands'
///
/// The engine now asks the grammar's table. This sweep is read from that
/// table, so a noun added to the vocabulary is held to the same rule on the
/// day it is added.
@Suite("an object noun is a target noun")
struct TargetSymmetryTests {

    static func kinase() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    @Test("every noun that selects atoms can be measured from")
    func everyObjectNounIsATarget() throws {
        let engine = SelectionEngine(structure: try Self.kinase())
        var asymmetric: [String] = []
        var checked = 0
        for (phrase, entity) in Vocab.entityPhrases
        where SelectionEngine.atomBearingTargets.contains(entity) {
            // Only nouns this structure HAS: a kinase with no disulfide
            // cannot say anything about `the disulfides` either way.
            guard let st = try? Canon.parse("select \(phrase)"),
                  let object = st.object,
                  let direct = try? engine.resolve(object),
                  direct.count > 0 else { continue }
            checked += 1
            for frame in ["select residues within 5 of \(phrase)",
                          "select residues touching \(phrase)"] {
                guard let near = try? Canon.parse(frame),
                      let target = near.object else {
                    asymmetric.append("`\(frame)` does not parse")
                    continue
                }
                do {
                    _ = try engine.resolve(target)
                } catch {
                    asymmetric.append("`\(frame)`: \(error)")
                }
            }
        }
        // The sweep is only evidence if it is sweeping something.
        #expect(checked > 40, "only \(checked) nouns were checked")
        #expect(asymmetric.isEmpty,
                "\(asymmetric.count) nouns select atoms and cannot be a target: \(asymmetric.prefix(8))")
    }

    /// The same set of atoms, whichever way the noun is reached.
    @Test("a target resolves to what the object resolves to")
    func aTargetIsTheSameAtoms() throws {
        let engine = SelectionEngine(structure: try Self.kinase())
        for (said, canonical) in [("the strands", "sheets"),
                                  ("the helices", "helices"),
                                  ("the small molecules", "the small molecules"),
                                  ("the n-terminus", "the N terminus")] {
            let viaTarget = try engine.resolve(
                try #require(Canon.parse("select atoms within 0.01 of \(said)").object))
            let direct = try engine.resolve(
                try #require(Canon.parse("select \(canonical)").object))
            #expect(viaTarget.count == direct.count,
                    "\(said): \(viaTarget.count) as a target, \(direct.count) as an object")
        }
    }

    /// **A COMPARISON SAID IN ENGLISH SELECTS WHAT THE COMPARATOR SELECTS.**
    ///
    /// `with B-factor greater than 40` was rewritten to `over 40`, which is a
    /// span of frames: the selection came back as every atom in the file.
    /// The grammar test for that rewrite compared two strings and passed.
    /// This one asks the engine, which is the only thing that knows.
    @Test("greater than selects what above selects, and not everything")
    func comparisonsResolve() throws {
        let s = try Self.kinase()
        let engine = SelectionEngine(structure: s)
        func count(_ said: String) throws -> Int {
            try engine.resolve(try #require(Canon.parse(said).object)).count
        }
        let above = try count("select residues with B-factor above 40")
        #expect(above > 0 && above < s.atomCount,
                "the reference selection is \(above) of \(s.atomCount) atoms")
        for said in ["select residues with B-factor greater than 40",
                     "select residues with B factor higher than 40",
                     "select residues with B-factor over 40",
                     "select residues with bfactor above 40"] {
            #expect(try count(said) == above, "\(said)")
        }
        let below = try count("select residues with B-factor below 40")
        #expect(try count("select residues with B factor less than 40") == below)
        #expect(try count("select residues with B-factor under 40") == below)
    }

    /// A flag with its noun left off is a NAME — `call that exposed` is a
    /// legal sentence — so it is not rewritten; the refusal proposes.
    @Test("a bare flag is refused with the sentence that was meant")
    func aBareFlagProposes() throws {
        let engine = SelectionEngine(structure: try Self.kinase())
        let object = try #require(Canon.parse("select hydrophobic").object)
        do {
            _ = try engine.resolve(object)
            Issue.record("`select hydrophobic` resolved, and should have been refused")
        } catch {
            #expect("\(error)".contains("hydrophobic residues"),
                    "the refusal does not propose the full form: \(error)")
        }
    }
}
