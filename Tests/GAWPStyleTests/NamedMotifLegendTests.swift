import Testing
import Foundation
import GAWPData
@testable import GAWPStyle

@Suite("§4 rule ② — two entries of one colour key nothing")
struct NamedMotifLegendTests {

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    /// **MEASURED OFF THE FIGURE, not reasoned about.**
    ///
    /// `colour the protein by chain` then `colour the cross-brace zinc
    /// module in magenta` on 1FBV put chain C and the motif at exactly
    /// (197, 113, 194) — sampled from the rendered PNG. The legend listed
    /// both, so a magenta ribbon could be read as either, and the key
    /// resolved nothing.
    @Test("a motif sharing a chain's colour is said to share it")
    func clashIsNamed() throws {
        let s = try Self.structure("1fbv")
        let base = ColourScheme.chainLegend(s)
        let taken = try #require(base.entries.last)
        let merged = try #require(
            ColourScheme.withNamedMotifs(
                base, [(label: "cross-brace zinc module",
                        colour: taken.colour)]))
        let note = merged.note ?? ""
        #expect(note.contains("the same colour as \(taken.label)"),
                "the note does not say which entry it matches: \(note)")
        // Said once, not twice: the note is capped at half the figure's
        // width, and the motif's name is already in the sentence before it.
        #expect(note.components(separatedBy: "cross-brace zinc module")
                    .count - 1 == 1,
                "the motif is named more than once in: \(note)")
    }

    /// The guard that proves the one above can fail: a motif in a colour
    /// no chain is using must NOT be reported as clashing.
    @Test("a motif in its own colour is not reported as a clash")
    func noClashIsSilent() throws {
        let s = try Self.structure("1fbv")
        let base = ColourScheme.chainLegend(s)
        let free = try #require(
            ColourScheme.chemistryLegend().entries
                .first { e in !base.entries.contains { $0.colour == e.colour } })
        let merged = try #require(
            ColourScheme.withNamedMotifs(
                base, [(label: "cross-brace zinc module",
                        colour: free.colour)]))
        let note = merged.note ?? ""
        #expect(!note.contains("same colour"),
                "a motif in an unused colour was called a clash: \(note)")
        #expect(note.contains("is a motif, not a"),
                "the motif sentence went missing: \(note)")
    }

    /// The colour is NOT changed to dodge the clash. A user who asked for
    /// magenta by name gets magenta; nudging it would make the figure
    /// disagree with the sentence that produced it.
    @Test("the asked-for colour survives being reported as a clash")
    func theColourIsNotNudged() throws {
        let s = try Self.structure("1fbv")
        let base = ColourScheme.chainLegend(s)
        let taken = try #require(base.entries.last)
        let merged = try #require(
            ColourScheme.withNamedMotifs(
                base, [(label: "the motif", colour: taken.colour)]))
        #expect(merged.entries.last?.colour == taken.colour,
                "the motif's colour was changed to avoid the clash")
    }
}
