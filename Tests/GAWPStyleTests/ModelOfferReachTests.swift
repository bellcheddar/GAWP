import Testing
import Foundation
import GAWPGrammar
import GAWPData
@testable import GAWPStyle

/// **What the on-device model is ALLOWED to offer, with a structure loaded.**
///
/// The app parses the model's answer and then asks whether it would do
/// anything. Until 2026-12-01 that second question was `engine.resolve(
/// object)` for every statement — and the object of `measure hydrogen bonds
/// between …` is the words "hydrogen bonds", of `turn the view …` the view,
/// of `call that the rim` a name not yet bound, of `load 1ubq` an accession.
/// None is an atom selection, so each threw, and the offer was dropped.
///
/// With a structure loaded, then — the only time anyone types a request —
/// the model could offer `show`, `hide`, `colour`, `select`, `label` and
/// `count` and nothing else, whatever it answered. Found by measuring the
/// model against one request per member of the vocabulary and asking why
/// the app would have shown fewer of the right answers than the harness.
///
/// The test bundle cannot import the app, so this holds the two halves
/// separately: the RULE the app now calls says the right thing about each
/// kind of statement, and the app CALLS that rule rather than its old copy.
@Suite("the model may offer every verb, not only the six that name atoms")
struct ModelOfferReachTests {

    static func kinase() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// The closure the app passes, word for word.
    static func wouldDoNothing(_ line: String, in s: Structure) throws -> Bool {
        let st = try Canon.parse(line)
        let engine = SelectionEngine(structure: s)
        return !UnappliedStatements.forEmptyResolution(
            statements: [st],
            resolve: { _, object, record in
                do {
                    return .count(try engine.resolve(
                        object, honouringRecord: record).count)
                } catch let e as SelectionError {
                    return .refused(e.description)
                } catch {
                    return .count(1)
                }
            }).isEmpty
    }

    @Test("a statement whose object is not atoms is still offerable")
    func nonSelectionVerbsSurvive() throws {
        let s = try Self.kinase()
        for line in [
            "measure hydrogen bonds between chain E and chain I",
            "measure the distance between residue 72 and the ligand",
            "turn the view 90 degrees about y",
            "save the view as front",
            "call that the rim",
            "load 1ubq",
            "align the mutant to wild type",
            "compare the mutant to wild type",
            "export at 1200x900",
            "use the Elora style",
            "colour the background in white",
            "hide sticks",
            "spin",
        ] {
            #expect(try !Self.wouldDoNothing(line, in: s),
                    "`\(line)` would be dropped as an offer that does nothing")
            // And the OLD check, kept here so this test says what changed:
            // it dropped every one of these that has an object.
        }
    }

    @Test("an offer that selects nothing is still dropped")
    func deadSelectionsAreDropped() throws {
        let s = try Self.kinase()
        for line in ["show the hydrophobic core as sticks",
                     "select residues named ZZZ",
                     "colour licorice in red"] {
            #expect(try Self.wouldDoNothing(line, in: s),
                    "`\(line)` selects nothing and would have been offered")
        }
        #expect(try !Self.wouldDoNothing("show the ligand as sticks", in: s))
    }

    /// The old check, run on the same sentences, so the first test above is
    /// known to be about a real difference and not two spellings of one rule.
    @Test("the check the app used before drops what the rule keeps")
    func theOldCheckWasNarrower() throws {
        let s = try Self.kinase()
        let engine = SelectionEngine(structure: s)
        var dropped = 0
        for line in ["measure hydrogen bonds between chain E and chain I",
                     "turn the view 90 degrees about y", "call that the rim",
                     "load 1ubq", "align the mutant to wild type"] {
            let st = try Canon.parse(line)
            guard let object = st.object else { continue }
            if (try? engine.resolve(object))?.count ?? 0 == 0 { dropped += 1 }
        }
        #expect(dropped == 5,
                "the old per-object check dropped \(dropped) of 5; this suite assumes all 5")
    }

    @Test("the app's validator calls the shared rule")
    func theAppCallsTheRule() throws {
        let app = try OnDeviceTranslatorWiringTests.code(
            "Sources/GAWPApp/GAWPApp.swift")
        let start = try #require(app.range(of: "private func askTheModel"))
        let end = try #require(app.range(
            of: "private func explainEmptyResult", range: start.upperBound..<app.endIndex))
        let body = String(app[start.lowerBound..<end.lowerBound])
        #expect(body.contains("UnappliedStatements.forEmptyResolution"),
                "askTheModel no longer decides an offer with the shared rule")
        #expect(body.contains("UnknownClause.refusal(for: st)"),
                "askTheModel offers statements the unknown-clause rule would refuse")
        #expect(!body.contains("try? engine.resolve(object),"),
                "askTheModel resolves every object as atoms again")
    }
}
