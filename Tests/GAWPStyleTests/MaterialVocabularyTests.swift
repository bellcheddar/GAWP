import Testing
import Foundation
@testable import GAWPGrammar
@testable import GAWPStyle

/// **The grammar keeps a second copy of `Material.allCases`, and it drifted.**
///
/// `GAWPGrammar` sits below `GAWPStyle` and cannot import it, so
/// `Vocab.materials` is a hand-written list of the same names. Adding
/// `frosted` to the enum left that list at seven: the material existed in the
/// renderer, the enum was right, the parser was right, and
/// `show the protein as surface in frosted white` would not parse. A feature
/// present at both ends of the pipe and unreachable from the language.
///
/// This test target is the only place that imports both modules, so it is the
/// only place the two lists can be compared at all.
@Suite("Every material the renderer has is a word the grammar knows")
struct MaterialVocabularyTests {

    @Test("the grammar's material list matches the enum")
    func materialsAgree() {
        let fromEnum = Set(Material.allCases.map(\.rawValue))
        let fromGrammar = Set(Vocab.materials)
        let missing = fromEnum.subtracting(fromGrammar).sorted()
        let extra = fromGrammar.subtracting(fromEnum).sorted()
        let why = "the grammar cannot say \(missing); "
                + "it accepts \(extra) that no material answers to"
        #expect(missing.isEmpty && extra.isEmpty, "\(why)")
    }

    /// And each one must survive a round trip, not merely be in a list.
    @Test("every material parses in a statement")
    func everyMaterialParses() throws {
        for material in Material.allCases {
            let line = "show the protein as cartoon in \(material.rawValue) deep blue"
            let parsed = try Canon.parse(line)
            #expect(parsed.render() == line, "\(line) did not round-trip")
        }
    }

    /// **`frosted` must not be reachable by the other seven.**
    ///
    /// A material that is another material under a new name is a word with no
    /// meaning behind it — the kind of addition that makes a style list look
    /// longer without making a figure look different.
    @Test("frosted differs from glass and from waxy")
    func frostedIsItsOwnMaterial() {
        let frosted = Material.frosted
        #expect(frosted.transmission > 0,
                "frosted transmits nothing, so it is matte with a new name")
        #expect(frosted.transmission < Material.glass.transmission,
                "frosted transmits as much as glass, so it is glass")
        #expect(frosted.roughness > Material.glass.roughness,
                "frosted is as sharp as glass")
        let sheen = "frosted specular \(frosted.specular), waxy \(Material.waxy.specular)"
        #expect(frosted.specular < Material.waxy.specular, "\(sheen)")
    }
}
