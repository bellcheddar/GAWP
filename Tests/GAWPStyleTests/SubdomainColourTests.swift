import Testing
import Foundation
@testable import GAWPStyle
@testable import GAWPData

/// **THE SUB-LEVEL MUST SURVIVE BEING LIT.**
///
/// This suite exists because the first version did not, and nothing in the
/// test suite could have noticed.
///
/// Marc asked on 2026-12-12 for the Domains colouring to carry a second
/// level, so a sub-domain was drawn as the same hue as its parent at a
/// lighter or darker palette step. **In the sequence ruler that was
/// perfect** — three flat bands measured straight off the window at
/// (235,183,143), (214,124,45) and (161,91,31). **In the 3D figure it was
/// invisible.** Sampled off the same screenshot of 2RH1, the extracellular
/// end of the bundle averaged (228,146,132) and the cytoplasmic end
/// (221,129,116) — about 17 apart — while the lighting swung each end
/// across a luma range of about 200. Before the fix, 91% of the figure's
/// coloured pixels fell in ONE 15° hue band; after it, they spread across
/// four at 8/25/32/27%.
///
/// The cause is not a bug in the renderer. **Lightness is the channel
/// diffuse shading uses**, so encoding data in lightness inside a lit scene
/// puts the data and the lighting in the same channel, and the lighting
/// wins by an order of magnitude.
///
/// A unit test cannot light a ribbon. What it CAN do is hold the property
/// that made the figure readable — the sub-level separates by hue at a
/// constant step — so that nobody restores the lightness version because
/// it looks tidier in the palette.
@Suite("a sub-domain separates by hue, not by lightness")
struct SubdomainColourTests {

    /// A real model, because `domainOrder` reads the order a domain first
    /// appears ALONG THE CHAIN — so a structure with no residues has no
    /// domain order and these tests would assert nothing at all.
    static func loaded() throws -> Structure {
        var dir = URL(fileURLWithPath: #filePath)
        dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
        dir.deleteLastPathComponent()
        return try MMCIFReader().read(contentsOf: dir
            .appendingPathComponent("fixtures/cif/1atp.cif"))
    }

    static func structure() throws -> Structure {
        var s = try loaded()
        s.subdomainOrder = ["extracellular", "membrane", "cytoplasmic"]
        return s
    }

    /// Every slot the sub-level uses is in the palette's `.base` step.
    ///
    /// **THE STEP IS WHAT THE DEFECT CHANGED**, so the step is what this
    /// asserts. `Palette.all` walks steps on the outside and hues on the
    /// inside, so one step is one contiguous run of `hueAngles.count`
    /// slots — a slot's step is which run it lands in.
    @Test("the sub-level never changes the palette step")
    func oneStep() throws {
        var s = try Self.structure()
        s.domains = [0: "a", 1: "a", 2: "a"]
        let table = ColourScheme.domainSlots(s)["a"]
        guard let table else {
            Issue.record("the domain got no slot table")
            return
        }
        let hues = Palette.hueAngles.count
        let base = Int(PaletteSlots.hue(0, step: .base))
        let run = ((base - 1) / hues)
        for (label, slot) in table {
            let mine = (Int(slot) - 1) / hues
            #expect(mine == run, """
                \(label.isEmpty ? "the domain itself" : label) took slot \
                \(slot), which is step run \(mine) and not the base run \
                \(run) — a sub-level that separates by lightness is \
                invisible once the ribbon is lit
                """)
        }
    }

    /// And they really are different colours, which is the other half of
    /// the claim: one step with one hue would be a single flat colour
    /// wearing a three-entry key.
    @Test("each sub-domain takes a different hue")
    func differentHues() throws {
        var s = try Self.structure()
        s.domains = [0: "a"]
        guard let table = ColourScheme.domainSlots(s)["a"] else { return }
        let subs = s.subdomainOrder ?? []
        let slots = subs.compactMap { table[$0] }
        #expect(slots.count == subs.count)
        #expect(Set(slots).count == subs.count, """
            \(subs.count) sub-domains took \(Set(slots).count) distinct \
            slots
            """)
    }

    /// **TWO DOMAINS CANNOT LAND ON EACH OTHER'S SHADES.** Each takes a
    /// block of hues as wide as the sub-level; sharing a start would make
    /// the second domain's extracellular band the first domain's membrane.
    @Test("domains take separate blocks of hue")
    func separateBlocks() throws {
        var s = try Self.structure()
        s.domains = [0: "a", 1: "b"]
        let tables = ColourScheme.domainSlots(s)
        let subs = s.subdomainOrder ?? []
        let a = Set(subs.compactMap { tables["a"]?[$0] })
        let b = Set(subs.compactMap { tables["b"]?[$0] })
        #expect(!a.isEmpty && !b.isEmpty)
        #expect(a.isDisjoint(with: b), """
            two domains share the slots \(a.intersection(b))
            """)
    }

    /// **AND A PLAIN DOMAIN FIGURE IS UNCHANGED BY ANY OF THIS.** With no
    /// sub-level the block is one hue wide, which is exactly the
    /// allocation `motifSlot` has always made — so every domain figure
    /// drawn before 2026-12-12 still draws the same.
    @Test("no sub-level leaves the domain hues where they were")
    func unchangedWithout() throws {
        var s = try Self.loaded()
        s.domains = [0: "a", 1: "b", 2: "c"]
        let tables = ColourScheme.domainSlots(s)
        for (i, d) in ColourScheme.domainOrder(s).enumerated() {
            #expect(tables[d]?[""] == ColourScheme.motifSlot(i), """
                \(d) moved off the hue a domain has always taken
                """)
        }
    }
}
