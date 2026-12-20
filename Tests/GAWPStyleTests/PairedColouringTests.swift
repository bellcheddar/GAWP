import Testing
import Foundation
@testable import GAWPStyle
import GAWPGrammar

/// **`colour the helices red and the sheets yellow` IS TWO STATEMENTS**, and
/// so it lives beside `show only` in the command layer for exactly the
/// reason that one does: the sentence means two colourings, no single GAWP
/// statement says both, and `Echo.lines` has always been an array.
///
/// A secondary-structure palette is how most cartoon figures get made, and
/// people write it on one line. GAWP answered *Expected end of statement,
/// found "and"*.
///
/// Measured on 1UBQ from a grey baseline: the helices line colours 118 atoms
/// (3.28% of pixels) and the sheets line a further 217 (another 7.23%), so
/// both lines do distinct work rather than one overwriting the other.
@Suite("paired colouring")
struct PairedColouringTests {

    @Test("it becomes two colourings, in order")
    func itBecomesTwo() throws {
        let lines = CommandLayer.pairedColouring(
            "colour the helices red and the sheets yellow")
        #expect(lines == ["colour the helices in red",
                          "colour the sheets in yellow"],
                "\(lines ?? [])")
    }

    @Test("every pair people write", arguments: [
        "colour the helices red and the sheets yellow",
        "colour chain A red and chain B blue",
        "colour the protein grey and the ligand green",
    ])
    func everyPair(_ said: String) {
        #expect(CommandLayer.pairedColouring(said)?.count == 2,
                "\(said) → \(CommandLayer.pairedColouring(said) ?? [])")
    }

    /// **THE DISCRIMINATOR, AND THE WHOLE REASON THIS IS NOT A SPLIT ON
    /// `and`.** `colour the helices and the sheets red` is ONE statement —
    /// two objects, one colour — and it has always parsed. Splitting on
    /// `and` cannot tell them apart by shape, because `colour the helices`
    /// is itself a valid statement.
    ///
    /// So each half is handed to `Canon` and the question is asked of the
    /// RESULT: a colour was given when the rendered statement says ` in `.
    /// The answer comes out of the grammar rather than a colour table copied
    /// into `CommandLayer` — the defect this project has had to fix twice
    /// elsewhere.
    @Test("one colour for two objects is left alone", arguments: [
        "colour the helices and the sheets red",
        "colour chain A and chain B blue",
    ])
    func oneColourTwoObjectsLeftAlone(_ said: String) {
        let split = CommandLayer.pairedColouring(said) ?? []
        #expect(CommandLayer.pairedColouring(said) == nil,
                "a one-statement sentence was split: \(split)")
    }

    /// Ordinary colourings, and a ramp, must not be touched.
    @Test("an ordinary colouring is not a pair", arguments: [
        "colour the protein red",
        "colour the protein by rainbow",
        "show the ligand as sticks",
    ])
    func ordinaryIsNotAPair(_ said: String) {
        #expect(CommandLayer.pairedColouring(said) == nil, "\(said)")
    }

    /// **AND A SCRIPT FILE GETS THE TWO LINES SPELLED OUT.** There is no
    /// command layer in a file, so the parser throws
    /// `meansTwoStatements` — the same error `show only` raises there —
    /// rather than *Expected end of statement, found "and"*.
    @Test("a script file is told what to write")
    func scriptFileIsTold() throws {
        var message = ""
        do {
            _ = try Canon.parse(
                "colour the helices red and the sheets yellow")
        } catch {
            message = "\(error)"
        }
        #expect(message.contains("is two statements"), "\(message)")
        #expect(message.contains("colour the helices in red"), "\(message)")
        #expect(message.contains("colour the sheets in yellow"), "\(message)")
    }
}
