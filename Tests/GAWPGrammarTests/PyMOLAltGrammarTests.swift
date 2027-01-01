import Testing
@testable import GAWPGrammar

/// 2027-01-01. PyMOL's `alt` was refused whole. One spelling of it is a
/// thing GAWP has a noun for.
@Suite("PyMOL's alt A+\"\" is GAWP's conformer A")
struct PyMOLAltGrammarTests {

    private func lines(_ said: String) throws -> [String] {
        let reading = try #require(try ForeignCommand.read(said),
                                   "\(said) was not read as PyMOL")
        #expect(reading.dialect == "PyMOL")
        // Every step is a sentence the parser takes on its own.
        return try reading.sentences.map { try Canon.parse($0).render() }
    }

    @Test("the labelled atoms and the shared ones are a conformer")
    func whole() throws {
        #expect(try lines(#"select alt A+"""#) == ["select conformer A"])
        #expect(try lines(#"select altconf, alt A+"""#)
                == ["select conformer A", "call that the altconf"])
        #expect(try lines(#"select b, alt b+"""#)
                == ["select conformer B", "call that the b"])
    }

    /// `alt A` is 175 atoms of 1EJG and `conformer A` is 637. Answering
    /// one with the other is the defect `ParserOtherViewers` records.
    @Test("the labelled atoms alone are refused, with the spelling that works",
          arguments: ["select x, alt A", "select x, alt A+B", #"select x, alt """#])
    func labelledOnly(_ said: String) {
        do {
            let got = try lines(said)
            Issue.record("\(said) was read as \(got)")
        } catch {
            #expect("\(error)".contains("conformer A"), "\(error)")
        }
    }
}
