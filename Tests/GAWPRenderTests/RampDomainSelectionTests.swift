import Testing
@testable import GAWPStyle

/// **THE RAMP THE APP DRAWS IS NOT THE RAMP THE TESTS ASKED.**
///
/// Marc, 2026-12-25: *"B-factor and Domains legend does NOT have the row
/// icons."* It was reported against a build whose `EveryLegendRowTests`
/// passed on the B-factor ramp, because that suite asks
/// `Ramps.bFactor.legend()` — the shipped constant — and the app rebinds
/// the domain to the structure's measured range before it draws anything.
///
/// `withDomain` built its result through the memberwise initialiser, which
/// has no `selectProperty` parameter, so the copy came back with nil and
/// every row of the legend on screen offered no phrase. A row with no
/// phrase is not live, and a row that is not live shows no icons on hover.
///
/// These tests ask the COPY. Deleting the `copy.selectProperty` line in
/// `withDomain` fails all three.
@Suite("a rebound ramp still knows what its rows select")
struct RampDomainSelectionTests {

    @Test("the B-factor ramp the app draws offers a phrase per band")
    func reboundBFactorRowsSelect() {
        // The real call: `SceneRenderer` rebinds to the structure's own
        // range before `legend()`, so this is the object on screen.
        let shown = Ramps.bFactor.withDomain(min: 1, max: 100)
        #expect(shown.selectProperty == "B-factor",
                "the rebound ramp forgot which property its rows select on")
        let rows = shown.legend().entries
        #expect(!rows.isEmpty, "the rebound B-factor ramp drew no rows")
        let selectable = rows.filter { $0.selection != nil }
        #expect(selectable.count >= 2,
                "only \(selectable.count) of \(rows.count) rows carry a phrase, so the rest show no icons on hover")
    }

    @Test("rebinding never drops the property, for any ramp that has one")
    func everyRampKeepsItsProperty() {
        for ramp in Ramps.all where ramp.selectProperty != nil {
            let shown = ramp.withDomain(min: 0, max: 1)
            #expect(shown.selectProperty == ramp.selectProperty,
                    "\(ramp.name) selects on \(ramp.selectProperty ?? "nil") until its domain is rebound, and then on \(shown.selectProperty ?? "nil")")
        }
    }

    /// The control. A ramp with no property must not acquire one, or the
    /// test above would pass on a `withDomain` that hard-coded a string.
    @Test("a ramp with no property does not gain one")
    func propertylessRampStaysPropertyless() {
        for ramp in Ramps.all where ramp.selectProperty == nil {
            #expect(ramp.withDomain(min: 0, max: 1).selectProperty == nil,
                    "\(ramp.name) has no select phrase and must not invent one when its domain is rebound")
        }
    }
}
