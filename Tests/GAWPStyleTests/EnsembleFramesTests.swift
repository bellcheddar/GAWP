import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle
@testable import GAWPData

/// AN NMR ENSEMBLE IS FRAMES.
///
/// `INTERFACE.md` §8's Timeline workspace is gated on `frameCount > 1`, and
/// nothing ever set it — so the tab could not appear even for **1D3Z, a
/// committed fixture carrying ten models** that GAWP has always loaded and
/// always drawn overlaid.
///
/// I had recorded Timeline as needing a binary `.xtc` reader and a new
/// fixture, and told Marc so. That is true of a molecular-dynamics trajectory
/// and **false of the data already in the tree**. The correction cost nothing
/// because it arrived before the format parser did; it would have cost a
/// great deal an hour later.
@Suite("An ensemble's models are frames")
struct EnsembleFramesTests {

    static func ensemble() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1d3z.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// The fixture really does carry ten models.
    @Test("the committed NMR fixture has more than one model")
    func ensembleHasModels() throws {
        let s = try Self.ensemble()
        let models = Set(s.atoms.modelNumber)
        #expect(models.count == 10,
                "1D3Z has \(models.count) models, not the expected 10")
    }

    /// AND `show model N` SELECTS EXACTLY ONE OF THEM.
    ///
    /// Pinned to the fraction, not to "fewer atoms": a selection that took
    /// nine models would also be fewer, and would look right in a render
    /// while being wrong about which conformer the figure shows.
    @Test("model N selects exactly one model's atoms")
    func modelSelectsOne() throws {
        let s = try Self.ensemble()
        let engine = SelectionEngine(structure: s)
        guard let object = try? Canon.parse("show model 3").object,
              let sel = try? engine.resolve(object) else {
            Issue.record("`model 3` did not resolve")
            return
        }
        let n = (0..<s.atomCount).filter(sel.contains).count
        #expect(n == s.atomCount / 10,
                "model 3 selected \(n) of \(s.atomCount), not one tenth")
    }

    /// Every model is reachable, not just the first.
    ///
    /// An off-by-one in the frame index would show model 1 for every step of
    /// the Timeline and look like a slider that does nothing — or worse, like
    /// an ensemble whose models are identical.
    @Test("every model is individually selectable")
    func everyModelReachable() throws {
        let s = try Self.ensemble()
        let engine = SelectionEngine(structure: s)
        var seen: Set<Int32> = []
        for n in 1...10 {
            guard let object = try? Canon.parse("show model \(n)").object,
                  let sel = try? engine.resolve(object) else {
                Issue.record("`model \(n)` did not resolve")
                continue
            }
            let models = Set((0..<s.atomCount).filter(sel.contains)
                                .map { s.atoms.modelNumber[$0] })
            #expect(models.count == 1,
                    "model \(n) spans \(models.count) models")
            if let m = models.first { seen.insert(m) }
        }
        #expect(seen.count == 10,
                "the ten steps reached \(seen.count) distinct models")
    }
}
