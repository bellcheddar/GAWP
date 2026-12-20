import Testing
import Foundation
@testable import GAWPGrammar

/// **`show b-factor` DIED IN A NAME LOOKUP, 2026-12-20.**
///
/// Found by sweeping every word in `Vocabulary.swift` through `show <word>`
/// on 1UBQ and reading which ones reported *nothing in this structure is
/// called 'X'*. 158 of the 795 did. Most are honest — `show red` is not a
/// sentence, and neither is `show png` — but every PROPERTY has a working
/// `colour by X`, and GAWP already routed one of them: `show secondary
/// structure` has always become `show atoms as cartoon`.
@Suite("A property named with show is a colouring")
struct ShowAPropertyTests {

    /// Written out rather than read from `Vocab.properties`, so this is an
    /// assertion about what GAWP DOES and not a restatement of the table the
    /// rewrite reads.
    static let routed: [(String, String)] = [
        ("b-factor", "B-factor"), ("bfactor", "B-factor"),
        ("charge", "charge"), ("conservation", "conservation"),
        ("depth", "depth"), ("electrostatics", "electrostatics"),
        ("element", "element"), ("flexibility", "flexibility"),
        ("hydrophobicity", "hydrophobicity"), ("occupancy", "occupancy"),
        ("pae", "PAE"), ("plddt", "pLDDT"), ("rmsd", "RMSD"),
        ("rmsf", "RMSF"), ("rscc", "RSCC"), ("chain", "chain"),
        ("local resolution", "local resolution"),
    ]

    @Test("every property reaches its colouring")
    func everyProperty() throws {
        for (said, shown) in Self.routed {
            for verb in ["show", "display"] {
                let got = try Canon.parse("\(verb) \(said)").render()
                #expect(got == "colour atoms by \(shown)",
                        "`\(verb) \(said)` became `\(got)`")
            }
        }
    }

    /// **AND A PROPERTY ADDED LATER CANNOT SLIP THROUGH.** This is the
    /// structural half: every entry in `Vocab.properties` must either reach a
    /// colouring or be the one documented exception. A new property wired
    /// into `colour by` and not into `show` fails here rather than waiting to
    /// be found by another sweep.
    @Test("no property is left unrouted")
    func noneLeftOut() throws {
        for prop in Vocab.properties {
            if prop == "secondary structure" { continue }
            let got = try Canon.parse("show \(prop)").render()
            #expect(got.hasPrefix("colour atoms by "),
                    "`show \(prop)` became `\(got)`")
        }
    }

    /// The note, which is the whole of Marc's ruling: a default, and a word
    /// about why.
    @Test("the routed form says it was read as a colouring")
    func theNote() throws {
        let routed = try Canon.parse("show b-factor")
        #expect(routed.supplied.contains { $0.contains("colouring") },
                "no note: \(routed.supplied)")
        // The author who writes the colouring themselves chose it, so there
        // is nothing to tell them.
        let chosen = try Canon.parse("colour by b-factor")
        #expect(chosen.supplied.isEmpty == true,
                "an explicit colouring was annotated: \(chosen.supplied)")
    }

    /// **CONTROLS.** The property must be the whole of what was said.
    @Test("a selection is still a selection")
    func selectionsUntouched() throws {
        for said in ["show chain A", "show atoms of element ZN",
                     "show the protein", "show the ligand",
                     "show residues 10 to 20"] {
            let got = try Canon.parse(said).render()
            #expect(!got.hasPrefix("colour"), "`\(said)` became `\(got)`")
        }
    }

    /// The one property GAWP already routed, and routed somewhere else: a
    /// cartoon, not a colouring. Left exactly as it was.
    @Test("secondary structure still means the cartoon")
    func secondaryStructure() throws {
        let got = try Canon.parse("show secondary structure").render()
        #expect(got == "show atoms as cartoon", "became `\(got)`")
    }
}
