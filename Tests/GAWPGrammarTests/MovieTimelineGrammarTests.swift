import Testing
@testable import GAWPGrammar

/// PyMOL's timeline and ChimeraX's recorder, 2027-01-01, read as the
/// one motion GAWP has: the turn. Each says what it was read as.
@Suite("another viewer's movie commands are read as the turn, and say so")
struct MovieTimelineGrammarTests {

    private func read(_ said: String, as dialect: String) throws
        -> (lines: [String], notes: [String]) {
        let reading = try #require(try ForeignCommand.read(said),
                                   "\(said) was not read as \(dialect)")
        #expect(reading.dialect == dialect)
        return (try reading.sentences.map { try Canon.parse($0).render() },
                reading.notes)
    }

    @Test("PyMOL", arguments: [
        ("mplay", "spin"),
        ("mstop", "spin nothing"),
        ("mset 1 x120", "spin for 4 seconds"),
        ("mset 1 x75", "spin for 2.5 seconds"),
        ("mset 1 x30", "spin for 1 seconds"),
    ])
    func pymol(said: String, means: String) throws {
        #expect(try read(said, as: "PyMOL").lines == [means])
    }

    @Test("what was changed on the way is said")
    func notes() throws {
        let set = try read("mset 1 x120", as: "PyMOL").notes
        #expect(set.contains { $0.contains("120 frames") && $0.contains("30 a second") },
                "\(set)")
        #expect(try read("mplay", as: "PyMOL").notes
            .contains { $0.contains("turn") })
        #expect(try read("movie record", as: "ChimeraX").notes
            .contains { $0.contains("movie encode") })
        // Stopping is stopping: nothing to explain.
        #expect(try read("mstop", as: "PyMOL").notes.isEmpty)
    }

    @Test("ChimeraX's recorder starting is the movie being written")
    func chimerax() throws {
        #expect(try read("movie record", as: "ChimeraX").lines
                == ["export a spin movie"])
    }

    @Test("what is not a turn is refused, and sent to what is", arguments: [
        "mset 1 -60", "mset 1 x1", "mset", "mview store",
        "movie encode out.mp4", "movie stop",
        "movie record supersample 3",
    ])
    func refused(said: String) {
        do {
            let got = try ForeignCommand.read(said)
            Issue.record("\(said) was read as \(got?.sentences ?? [])")
        } catch {
            #expect("\(error)".contains("export a spin movie"), "\(error)")
        }
    }
}
