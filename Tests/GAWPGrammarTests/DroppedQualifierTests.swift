import Testing
@testable import GAWPGrammar

/// 2027-01-01, after “polar” turned out to be read by nothing: two more
/// sentences whose qualifier was dropped without a word.
@Suite("a qualifier GAWP does not act on is said, not dropped")
struct DroppedQualifierTests {

    @Test("without fitting: the comparison says it reports that number too",
          arguments: ["measure the RMSD without fitting",
                      "measure the RMSD without superposition"])
    func withoutFitting(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == "compare the two structures")
        #expect(st.supplied.contains { $0.contains("as loaded") },
                "\(st.supplied)")
    }

    @Test("a plain comparison carries no such note")
    func plain() throws {
        #expect(try Canon.parse("compare the two structures").supplied.isEmpty)
    }

    @Test("PyMOL's hydrogen-bond cutoff is named as not carried over",
          arguments: ["distance hbonds, resn ATP, chain E, 3.2, mode=2",
                      "distance hbonds, resn ATP, chain E, cutoff=3.2, mode=2"])
    func cutoff(_ said: String) throws {
        let reading = try #require(try ForeignCommand.read(said))
        #expect(reading.sentences.count == 1
                && reading.sentences[0].contains("hydrogen bonds between ATP and chain E"),
                "\(reading.sentences)")
        #expect(reading.notes.contains { $0.contains("3.2") && $0.contains("3.5 Å") },
                "\(reading.notes)")
    }

    /// The notes had one reader, the command bar. A script file's line
    /// came through `Canon`, which kept the sentences and let the notes
    /// fall.
    @Test("a script's foreign line carries the dialect's notes too")
    func notesReachTheStatement() throws {
        let line = "distance hbonds, resn ATP, chain E, 3.2, mode=2"
        let one = try Canon.parse(line)
        #expect(one.supplied.contains { $0.contains("3.2") }, "\(one.supplied)")
        let all = try Canon.parseAll(line)
        #expect(all.count == 1
                && all[0].supplied.contains { $0.contains("3.2") })
        // Once, and on the first statement of a line that means two.
        let two = try Canon.parseAll("scene F1, store")
        #expect(two.first?.supplied.count == 1, "\(two.map(\.supplied))")
        // A line with nothing to say about itself says nothing.
        #expect(try Canon.parse("hide everything").supplied.isEmpty)
    }

    @Test("with no cutoff there is nothing to say")
    func noCutoff() throws {
        let reading = try #require(
            try ForeignCommand.read("distance hbonds, resn ATP, chain E, mode=2"))
        #expect(!reading.notes.contains { $0.contains("cutoff") }, "\(reading.notes)")
    }
}
