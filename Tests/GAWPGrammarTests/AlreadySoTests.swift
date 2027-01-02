import Testing
@testable import GAWPGrammar

/// **A SETTING GAWP IS ALREADY IN IS ANSWERED, IN ENGLISH TOO.**
/// 2027-01-02. PyMOL's `set antialias, 2` has been answered since
/// December; the English for it was not understood.
@Suite("A state the figure is already in")
struct AlreadySoTests {

    @Test("asking for antialiasing is answered and writes nothing",
          arguments: [
            "turn on antialiasing", "Turn on anti-aliasing",
            "enable antialiasing", "turn antialiasing on",
            "smooth the edges of the graphics", "smooth the jagged edges",
            "antialias the image",
          ])
    func antialiasing(_ said: String) throws {
        let r = try #require(try ForeignCommand.read(said),
                             "`\(said)` was not read at all")
        #expect(r.sentences.isEmpty, "`\(said)` wrote \(r.sentences)")
        #expect(r.notes == [EnglishSteps.alwaysAntialiased])
        // The same answer PyMOL's command gets.
        let pymol = try #require(try ForeignCommand.read("set antialias, 2"))
        #expect(pymol.notes == r.notes)
    }

    @Test("asking for it off is refused by name",
          arguments: ["turn off antialiasing", "disable anti-aliasing",
                      "turn antialiasing off"])
    func off(_ said: String) {
        #expect {
            _ = try ForeignCommand.read(said)
        } throws: { error in
            (error as? ForeignLineRefused)?.why
                .contains("always antialiases") == true
        }
    }

    @Test("a surface asked to match its atoms is answered",
          arguments: [
            "color the surface to match the atoms",
            "colour the cartoon the same as the atoms",
            "make the surface match the atom colours",
            "color /I fromatoms",
          ])
    func surface(_ said: String) throws {
        let r = try #require(try ForeignCommand.read(said),
                             "`\(said)` was not read at all")
        #expect(r.sentences.isEmpty, "`\(said)` wrote \(r.sentences)")
        #expect(r.notes == [EnglishSteps.surfaceFollowsAtoms])
    }

    /// The answers are for whole sentences. Each of these asks for
    /// something, and must go on to be read as what it is.
    @Test("a sentence that only mentions these is not answered",
          arguments: [
            "colour the surface in red",
            "colour the surface by element",
            "smooth the edges of the ribbon",
            "show the surface",
            "turn on shadows",
            "colour the surface to match chain A",
          ])
    func notThese(_ said: String) throws {
        let r = try? ForeignCommand.read(said)
        if let r {
            #expect(!r.notes.contains(EnglishSteps.alwaysAntialiased)
                    && !r.notes.contains(EnglishSteps.surfaceFollowsAtoms),
                    "`\(said)` was answered as already so")
        }
    }
}
