import Testing
import Foundation
@testable import GAWPData

/// **Two lists documented as one, which had already drifted — in the
/// direction of the bug.**
///
/// `ModelHonesty.additives` says it is *"the same list the selection engine
/// and the grounded corpus generator use"*. It was not: it carried `HOH`,
/// `DOD` and `WAT`, and `SelectionEngine.additives` never did — the engine
/// tests for water separately, one line above its own use of the set.
///
/// The consequence was the drift being the defect. Every ordered water in
/// every figure rendered with the `dotted` texture that means
/// *"crystallisation chemistry, not a ligand of interest"*, and an ordered
/// water is observed density: modelled because it was seen, and frequently
/// the subject of the figure. 1BNA drew 80 stippled spheres over a 24-base
/// duplex and read as a rendering fault rather than an annotation, which is
/// the one thing a model-honesty texture must never be.
@Suite("The two additive lists are one list")
struct AdditiveListTests {

    @Test("the honesty layer and the selection engine agree")
    func listsAgree() {
        let honesty = ModelHonesty.additives
        let selection = SelectionEngine.additives
        let onlyHonesty = honesty.subtracting(selection).sorted()
        let onlySelection = selection.subtracting(honesty).sorted()
        let why = "only the honesty layer calls \(onlyHonesty) additives; "
                + "only the selection engine calls \(onlySelection) additives"
        #expect(onlyHonesty.isEmpty && onlySelection.isEmpty, "\(why)")
    }

    /// Water belongs to neither. It is not bench chemistry, and the test says
    /// so in its own right rather than leaving it to the comparison above —
    /// two lists that agreed about water being an additive would pass that
    /// one.
    @Test("water is not crystallisation chemistry")
    func waterIsNotAnAdditive() {
        for water in ["HOH", "DOD", "WAT"] {
            #expect(!ModelHonesty.additives.contains(water),
                    "\(water) is flagged as crystallisation chemistry")
            #expect(!SelectionEngine.additives.contains(water),
                    "\(water) is set aside as crystallisation chemistry")
        }
    }

    /// And the things that ARE bench chemistry still are, or the fix would
    /// have been to empty the list.
    @Test("glycerol and PEG are still additives")
    func realAdditivesRemain() {
        for additive in ["GOL", "PEG", "EDO", "SO4", "MPD"] {
            #expect(ModelHonesty.additives.contains(additive),
                    "\(additive) is no longer crystallisation chemistry")
        }
    }
}
