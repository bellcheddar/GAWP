import Testing
import Foundation
@testable import GAWPStyle
@testable import GAWPData

/// **A DUPLEX OPENS WITH ITS BASE PAIRS.**
///
/// Marc, 2026-12-23: *"let's add the base-pairing hydrogen bond interactions
/// by default to DNA structures … do this when loading all DNA-containing
/// structures"*.
@Suite("the base pairs a duplex opens with")
struct BasePairDefaultTests {

    static func read(_ id: String) throws -> Structure {
        let url = URL(fileURLWithPath: "fixtures/cif/\(id).cif")
        return try MMCIFReader().read(try Data(contentsOf: url), id: id)
    }

    @Test("1BNA is a duplex and 1ATP is not")
    func whatCounts() throws {
        let dna = "1BNA is a 12-mer B-DNA duplex and the base-pair default"
            + " does not recognise it, so it opens with nothing drawn"
        #expect(LoadDefaults.hasBasePairs(try Self.read("1bna")), "\(dna)")
        for id in ["1atp", "1ubq", "1crn"] {
            let no = "\(id) has no duplex in it and the base-pair default"
                + " claimed it, so a protein opens measuring base pairs"
            #expect(!LoadDefaults.hasBasePairs(try Self.read(id)), "\(no)")
        }
    }

    /// **THE LINE IS SCOPED TO THE NUCLEIC ACID.** A bare duplex reads the
    /// same either way; a protein-DNA complex does not, and an unqualified
    /// `show the hydrogen bonds` would bury the base pairs under every
    /// main-chain bond in the protein.
    @Test("the opening script says it, and says where")
    func theLineIsWritten() throws {
        let lines = Defaults.scriptLines(
            chainCount: 2, isPredicted: false, subject: "the nucleic acid",
            hasBasePairs: true)
        let missing = "a duplex's opening script is \(lines) — it does not"
            + " measure the base pairs at all"
        #expect(lines.contains("show the hydrogen bonds in the nucleic acid"),
                "\(missing)")
        let without = Defaults.scriptLines(
            chainCount: 1, isPredicted: false, hasBasePairs: false)
        let always = "a structure with no duplex in it still opens with a"
            + " hydrogen-bond line: \(without)"
        #expect(!without.contains(where: { $0.contains("hydrogen bonds") }),
                "\(always)")
    }

    /// **EVERY LOAD PATH, NOT THE ONE I HAPPENED TO EDIT.**
    ///
    /// This repository's commonest defect is a feature wired into one
    /// caller and not the others, and `Defaults.scriptLines` has four: two
    /// in the app's load, one in its reload, one in `gawp-cli`. The CLI's
    /// was found by grep AFTER the app's three were done and would
    /// otherwise have shipped a headless render with no base pairs in it
    /// and no way to tell from the app.
    @Test("every caller passes the duplex through")
    func everyCallerIsWired() throws {
        for path in ["Sources/GAWPApp/GAWPApp.swift",
                     "Sources/gawp-cli/ExecuteScript.swift"] {
            let src = try String(contentsOf: URL(fileURLWithPath: path),
                                 encoding: .utf8)
            let water = src.components(separatedBy: "hasWater: LoadDefaults")
                .count - 1
            let pairs = src.components(separatedBy: "hasBasePairs: LoadDefaults")
                .count - 1
            let short = "\(path) passes hasWater at \(water) call sites and"
                + " hasBasePairs at only \(pairs), so at least one load path"
                + " opens a duplex with no base pairs in it"
            #expect(pairs == water, "\(short)")
        }
    }
}
