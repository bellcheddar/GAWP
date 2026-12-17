import Testing
import Foundation
import GAWPData
@testable import GAWPRender

@Suite("The §9 budget has one answer")
struct BudgetAgreementTests {

    /// **The same number was computed in two modules and only one learned
    /// about the honesty channel.**
    ///
    /// `GPUGeometry.projectedBytes` said 17.375 B/atom; `gawp-cli select`
    /// printed `RenderAttributes.residentBytes` as 17.125 — differing by
    /// exactly the two bits per atom added for task 4.9, with nothing
    /// noticing. `RENDERER.md` §9 is a budget a reviewer is invited to check,
    /// so two answers to it is worse than a wrong one.
    ///
    /// Found by sweeping every command over every fixture and reading the
    /// numbers, not by a test — which is why this test now exists.
    @Test("both paths agree on what an upload costs")
    func bothPathsAgree() throws {
        for name in ["1crn", "1ubq", "1atp", "6vxx"] {
            let s = try BudgetAgreementTests.structure(name)
            let all = Selection.all(universe: s.atomCount)
            let attrs = s.renderAttributes(visible: all)
            let projected = GPUGeometry.projectedBytes(atoms: s.atomCount)
            // `RenderAttributes` rounds visibility to 8-byte words where
            // `projectedBytes` rounds to bytes, so they agree to within one
            // word per structure rather than exactly.
            let slack = 8
            let why = "\(name): attributes \(attrs.residentBytes) vs "
                    + "projected \(projected)"
            #expect(abs(attrs.residentBytes - projected) <= slack, "\(why)")
        }
    }

    /// And the per-atom figure stays inside §9's line on every fixture.
    @Test("every fixture is inside the 20 B/atom budget")
    func everyFixtureIsInsideBudget() throws {
        for name in ["1crn", "1ubq", "1atp", "2rh1", "6vxx"] {
            let s = try BudgetAgreementTests.structure(name)
            let perAtom = Double(GPUGeometry.projectedBytes(atoms: s.atomCount))
                        / Double(s.atomCount)
            #expect(perAtom <= 20.0, "\(name): \(perAtom) B/atom")
        }
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }
}
