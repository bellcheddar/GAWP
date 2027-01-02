import Testing
@testable import GAWPGrammar

/// 2027-01-01. Running a script file is `load` with a script's name.
@Suite("Run the script X is a load of X")
struct RunAScriptGrammarTests {

    @Test("said in English", arguments: [
        ("run the script 1atp.pml", "load 1atp.pml"),
        ("run 1atp.pml", "load 1atp.pml"),
        ("execute the commands in setup.gawp", "load setup.gawp"),
        ("source \"my figure.cxc\"", "load \"my figure.cxc\""),
        ("replay the script fig.gawp", "load fig.gawp"),
    ])
    func english(_ said: String, _ canon: String) throws {
        #expect(try Canon.parse(said).render() == canon)
    }

    /// `run` is not a verb. Only a script's file name makes it a load.
    @Test("without a script's name it is still not a sentence", arguments: [
        "run the analysis", "run script.py", "run", "run the script",
        "execute order 66",
    ])
    func notAScript(_ said: String) {
        #expect(throws: (any Error).self) { try Canon.parse(said) }
    }
}
