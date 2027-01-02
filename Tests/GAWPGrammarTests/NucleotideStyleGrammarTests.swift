import Testing
@testable import GAWPGrammar

/// 2027-01-01. A person names a base drawing as if it were a
/// representation, as ChimeraX does; GAWP has them as options of the
/// cartoon. ChimeraX's own command was refused with a sentence saying
/// GAWP had none of them, which stopped being true when they were built.
@Suite("A base drawing named as a representation is the cartoon's option")
struct NucleotideStyleGrammarTests {

    @Test("in English", arguments: [
        ("show the nucleotides as a ladder", "with a base ladder"),
        ("show the nucleotide bases as stubs", "with base stubs"),
        ("draw the DNA as slabs", "with base blocks"),
        ("show the bases as filled rings", "with filled bases"),
    ])
    func english(_ said: String, _ option: String) throws {
        #expect(try Canon.parse(said).render()
                == "show the nucleic acid as cartoon \(option)")
    }

    /// Only a nucleic acid has bases to draw this way.
    @Test("a protein as a ladder is not a sentence")
    func notAProtein() {
        #expect(throws: (any Error).self) {
            try Canon.parse("show the protein as a ladder")
        }
    }

    private func read(_ said: String) throws -> (lines: [String], notes: [String]) {
        let reading = try #require(try ForeignCommand.read(said),
                                   "\(said) was not read as ChimeraX")
        #expect(reading.dialect == "ChimeraX")
        return (try reading.sentences.map { try Canon.parse($0).render() },
                reading.notes)
    }

    @Test("in ChimeraX", arguments: [
        ("nuc stubs", "with base stubs"),
        ("nucleotides ladder", "with a base ladder"),
        ("nucleotides fill", "with filled bases"),
        ("nucleotides slab shape box", "with base blocks"),
        ("nucleotides atoms", "without bases"),
    ])
    func chimeraX(_ said: String, _ option: String) throws {
        #expect(try read(said).lines
                == ["show the nucleic acid as cartoon \(option)"])
    }

    @Test("what was not carried over is said")
    func notes() throws {
        // A specifier: GAWP draws every base one way.
        let scoped = try read("nucleotides /A ladder")
        #expect(scoped.lines == ["show the nucleic acid as cartoon with a base ladder"])
        #expect(scoped.notes.contains { $0.contains("specifier") }, "\(scoped.notes)")
        // ChimeraX's default slab is an ellipsoid.
        let slab = try read("nucleotides slab")
        #expect(slab.notes.contains { $0.contains("ellipsoid") }, "\(slab.notes)")
        #expect(try read("nucleotides slab shape box").notes.isEmpty)
    }

    @Test("a drawing GAWP has not is refused by name", arguments: [
        "nucleotides tube/slab", "nucleotides slab shape ellipsoid",
        "nucleotides ladder radius 0.3", "nuc",
    ])
    func refused(_ said: String) {
        do {
            let got = try read(said)
            Issue.record("\(said) was read as \(got.lines)")
        } catch {
            #expect("\(error)".contains("base") || "\(error)".contains("style"),
                    "\(error)")
        }
    }
}
