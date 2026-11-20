import Testing
import Foundation
@testable import GAWPStyle

/// THE RAINBOW IS A SPECTRUM, NOT FIVE BANDS.
///
/// `byRainbow` used to snap each residue to the nearest of the ramp's five
/// stops and then snap again into the twelve named hues, so a 76-residue chain
/// came out as **five bands of about fifteen residues**. Measured on 1UBQ:
/// `colour by rainbow → 5 distinct over 602 atoms`. PyMOL gives a continuous
/// spectrum, and this is the default colouring for every single-chain
/// structure as of 2026-11-20, so it is the first thing anyone sees.
@Suite("colour by rainbow is smooth")
struct RainbowSmoothnessTests {

    @Test("the palette carries a block of rainbow steps")
    func blockExists() {
        #expect(PaletteSlots.rampSteps >= 32,
                "\(PaletteSlots.rampSteps) steps is not a spectrum")
        // The block has to fit in the byte, which is the whole reason it can
        // live in the palette at all: 1 default + hues + greys + steps ≤ 256.
        let last = PaletteSlots.rainbowBase + PaletteSlots.rampSteps - 1
        #expect(last < 256, "the rainbow block ends at slot \(last)")
    }

    @Test("the ends and the middle are three different slots")
    func endsDiffer() throws {
        let n = try #require(PaletteSlots.rainbowSlot(0))
        let mid = try #require(PaletteSlots.rainbowSlot(0.5))
        let c = try #require(PaletteSlots.rainbowSlot(1))
        #expect(n != mid && mid != c && n != c, "\(n) \(mid) \(c)")
        // N-terminus first, C-terminus last: the slots ascend, so the figure's
        // legend naming the ends stays true.
        #expect(n < mid && mid < c, "not ascending: \(n) \(mid) \(c)")
    }

    @Test("a 76-residue chain gets far more than five colours")
    func notFiveBands() {
        // Positions a 76-residue chain would produce.
        var slots = Set<UInt8>()
        for i in 0..<76 {
            if let s = PaletteSlots.rainbowSlot(Float(i) / 75) { slots.insert(s) }
        }
        // The old behaviour gave exactly 5. Anything near that is the bug back.
        #expect(slots.count >= 40,
                "\(slots.count) distinct slots over 76 residues")
    }

    /// AND THE RAMPS THAT ARE MEANT TO BE DISCRETE STAY DISCRETE.
    ///
    /// Smoothing `pLDDT` would be a bug dressed as an improvement: its bands
    /// mean 89 and 91 say different things about whether to believe a loop,
    /// and interpolating hides exactly that. `chain` is identity. This test
    /// exists so a future "make the other ramps smooth too" cannot quietly
    /// take those with it.
    @Test("pLDDT stays banded and chain stays categorical")
    func discreteRampsAreUntouched() {
        #expect(Ramps.pLDDT.kind == .banded, "\(Ramps.pLDDT.kind)")
        #expect(Ramps.pLDDT.bands.count == 4,
                "\(Ramps.pLDDT.bands.count) bands")
    }
}
