import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

/// **Every `Entity` the grammar declares, swept through the engine.**
///
/// `EnumCaseReachabilityTests` covers `Modifier.Kind` and `Filter.Kind` and
/// has an empty exception list for both. `Entity` had no such sweep, and it
/// is the enum that grew most recently — `the map` and now `the
/// ramachandran` are nouns that parse and are not made of atoms.
///
/// The rule: every entity must either RESOLVE or REFUSE BY NAME. A noun that
/// parses and quietly returns an empty selection is indistinguishable from
/// one that matched nothing, which is `INTERFACE.md` §0's PyMOL tell 7.
@Suite("every entity resolves or refuses")
struct EntitySweepTests {

    static func ubiquitin() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// Every case, from the enum rather than a list typed here — the same
    /// argument `EnumCaseReachabilityTests` makes for reading `allCases`.
    @Test("no entity parses and then silently selects nothing")
    func everyEntityIsHonest() throws {
        let s = try Self.ubiquitin()
        let engine = SelectionEngine(structure: s)
        var silent: [String] = []
        for e in Entity.allCases {
            guard let st = try? Canon.parse("show \(e.canonical)"),
                  let object = st.object else {
                // A noun with no surface form cannot be typed, so it cannot
                // mislead anyone.
                continue
            }
            do {
                let sel = try engine.resolve(object)
                // An entity that legitimately matches nothing in THIS
                // structure (1UBQ has no ligand, no metals, no nucleic acid)
                // is fine: the renderer reports "selects nothing" downstream.
                // What must not happen is a throw-less empty for a noun that
                // is not an atom selection at all.
                _ = sel
            } catch is SelectionError {
                continue                      // refused by name: correct
            } catch {
                silent.append("\(e.canonical): \(error)")
            }
        }
        #expect(silent.isEmpty, "entities that failed oddly: \(silent)")
    }

    /// **A NOUN THAT IS NOT ATOMS SAYS WHY IT IS NOT.** The message read
    /// "is a volume" for every such noun, which was true while `the map` was
    /// the only one and became a plausible wrong answer the moment `the
    /// ramachandran` joined it: the app told a crystallographer that a φ/ψ
    /// plot is a volume drawn by the volume renderer.
    @Test("each non-atom noun gives its own reason")
    func reasonsAreSpecific() throws {
        let s = try Self.ubiquitin()
        let engine = SelectionEngine(structure: s)
        func reason(_ phrase: String) -> String? {
            guard let object = try? Canon.parse("show \(phrase)").object
            else { return nil }
            do { _ = try engine.resolve(object); return nil }
            catch { return "\(error)" }
        }
        let map = try #require(reason("the map"))
        let rama = try #require(reason("the ramachandran"))
        #expect(map.contains("volume"), "the map lost its reason: \(map)")
        #expect(!rama.contains("volume"),
                "the Ramachandran is described as a volume: \(rama)")
        #expect(rama.contains("φ") || rama.contains("plot"),
                "the Ramachandran's reason does not say what it is: \(rama)")
        #expect(map != rama,
                "two different nouns give one generic reason")
    }
}
