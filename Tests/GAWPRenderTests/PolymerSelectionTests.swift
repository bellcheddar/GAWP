import Testing
import Foundation
@testable import GAWPRender
@testable import GAWPStyle
@testable import GAWPData

/// A POLYMER STYLE APPLIES TO WHAT THE STATEMENT SELECTED.
///
/// `SceneRenderer` found the last `show … as <polymer style>` in the script,
/// took the style, and **dropped the statement's object** — so
/// `show residues 22 to 35 as cartoon` drew a cartoon over the whole chain.
///
/// Measured before the fix: that statement reported `cartoon 601 samples`,
/// which is all 76 residues of 1UBQ, while `as spheres` and `as sticks` on the
/// same selection correctly reported `residues from 22 to 35`. The polymer
/// styles were the only ones ignoring their selection, which makes this the
/// kind of silent wrong answer R2 exists to forbid: the figure shows more than
/// the script asked for and says nothing.
@Suite("A cartoon covers only what was selected")
struct PolymerSelectionTests {

    static func fixture(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// Samples the builder produces for a residue set, as the renderer would.
    static func samples(_ s: Structure, residues: Set<Int>?) -> Int {
        RibbonBuilder.build(s, residues: residues).samples.count
    }

    @Test("a narrowed cartoon is shorter than the whole chain")
    func narrowedIsShorter() throws {
        let s = try Self.fixture("1ubq.cif")
        let whole = Self.samples(s, residues: nil)
        // Residues 22–35 by index, which is what the engine resolves to.
        let some = Set(21..<35)
        let part = Self.samples(s, residues: some)
        #expect(whole > 400, "the whole chain is only \(whole) samples")
        #expect(part > 0, "the narrowed cartoon drew nothing")
        #expect(part < whole / 2,
                "narrowed \(part) vs whole \(whole) — the selection was ignored")
    }

    /// AND AN EMPTY SELECTION DRAWS NOTHING, rather than falling back to the
    /// whole chain. Falling back is what the bug did, and it is worse than
    /// drawing nothing: a figure that quietly shows more than it was asked
    /// for gives no sign that anything went wrong.
    @Test("an empty selection draws no ribbon at all")
    func emptyDrawsNothing() throws {
        let s = try Self.fixture("1ubq.cif")
        #expect(Self.samples(s, residues: []) == 0,
                "an empty selection still drew a ribbon")
    }

    /// The whole-protein case must be untouched, because it is the default
    /// every figure starts from.
    @Test("the whole protein is unchanged")
    func wholeIsUnchanged() throws {
        let s = try Self.fixture("1ubq.cif")
        let whole = Self.samples(s, residues: nil)
        let all = Set(0..<s.residueCount)
        #expect(Self.samples(s, residues: all) == whole,
                "selecting everything differs from selecting nothing-in-particular")
    }
}
