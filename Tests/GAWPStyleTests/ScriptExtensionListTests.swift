import Testing
@testable import GAWPGrammar
import GAWPMigrate

/// The grammar cannot see the module that owns the list of script
/// extensions, so it spells them. Two spellings are held to each other
/// here, in the one test target that sees both.
@Suite("The grammar and the reader agree on what a script file is")
struct ScriptExtensionListTests {
    @Test("one list")
    func same() {
        #expect(Set(Parser.scriptExtensions) == Set(ScriptInclusion.extensions))
    }
}
