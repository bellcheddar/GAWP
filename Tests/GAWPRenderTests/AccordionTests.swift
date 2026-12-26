import Testing
@testable import GAWPStyle

/// **THE RIGHT-MARGIN ACCORDION — Marc's choice of 2026-12-25.**
///
/// He picked Concept 3 from the six margin layouts, asking for *"better
/// organization, more minimized sections so there is more room for the
/// multifunction panel"*.
///
/// The rule tested here is one line long, which is why it nearly went
/// untested: the Ramachandran's geometry was also "too small to extract"
/// through three failed repairs, and lived somewhere nothing could call
/// it. `MarginView.section(tapping:open:)` is reachable on purpose.
///
/// It calls `MarginSection.open(tapping:open:)` -- the shipped rule, not
/// a copy. The first version of this file declared its own enum and its
/// own one-line body, and would have passed while the app did something
/// else entirely.
@Suite struct AccordionTests {
    typealias Section = MarginSection

    /// Tapping a shut section opens it.
    @Test func tappingAShutSectionOpensIt() {
        #expect(MarginSection.open(tapping: .annotations, open: .features)
                == .annotations)
        #expect(MarginSection.open(tapping: .gpu, open: .inForce) == .gpu)
    }

    /// **SHUTTING FALLS BACK TO THE MULTIFUNCTION PANEL, NEVER TO
    /// NOTHING.** A column with every section shut is a column of
    /// headings, which is less use than any one of them open -- and the
    /// multifunction panel is what the room was freed for.
    @Test func shuttingTheOpenOneFallsBackToFeatures() {
        for s in [Section.model, .gpu, .inForce, .annotations, .interactions] {
            #expect(MarginSection.open(tapping: s, open: s) == .features,
                    "shutting \(s) left the column with no section open")
        }
    }

    /// Tapping the multifunction panel's own row leaves it open: there is
    /// nothing better to fall back to.
    @Test func theFeaturePanelCannotBeShutIntoNothing() {
        #expect(MarginSection.open(tapping: .features, open: .features)
                == .features)
    }
}
