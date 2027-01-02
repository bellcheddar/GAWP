import Testing
import Foundation
import GAWPData
import GAWPStyle
import simd
@testable import GAWPRender

/// `with base stubs`, 2027-01-01: ChimeraX's `nucleotides stubs`. One rod
/// per nucleotide to its own base, and none spanning a pair — what the
/// ladder already drew for a base with no partner.
@Suite("Base stubs stop at their own base")
struct BaseStubsTests {

    @Test("a stub ends at its own nitrogen even where the base is paired")
    func neverSpans() throws {
        let dna = try NucleicLadderTests.fixture("1bna")
        let geo = RibbonBuilder.build(dna)
        let byResidue = geo.rungsByResidue()
        var paired = 0
        for rung in geo.rungs {
            // Handed every partner, as the ladder is, and still its own.
            let stub = geo.rungEnd(rung, bases: .stubs, byResidue)
            #expect(stub == rung.glycosidic)
            guard rung.partner != nil else { continue }
            paired += 1
            // And the ladder's end is somewhere else, or the two options
            // are one drawing under two names.
            let span = geo.rungEnd(rung, bases: .ladder, byResidue)
            let apart = simd_distance(span, stub)
            #expect(apart > 1, "\(apart) Å between a ladder's end and a stub's")
        }
        #expect(paired == 24, "\(paired) paired bases")
    }

    @Test("the words reach the option, and the last said wins")
    func words() {
        #expect(RibbonOptions(decorationWords: ["with base stubs"]).bases == .stubs)
        #expect(RibbonOptions(decorations: [.baseStubs, .baseLadder]).bases == .ladder)
        #expect(RibbonOptions(decorations: [.baseLadder, .baseStubs]).bases == .stubs)
        #expect(Decoration.baseStubs.describing == "with base stubs")
        #expect(!BaseStyle.stubs.fillsRings)
        #expect(BaseStyle.stubs.rungRadius == BaseStyle.ladder.rungRadius)
    }
}
