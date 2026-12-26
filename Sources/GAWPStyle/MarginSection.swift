/// **THE RIGHT MARGIN'S SECTIONS, AND WHICH ONE A TAP OPENS.**
///
/// Marc chose the accordion from six right-margin concepts on
/// 2026-12-25, asking for *"better organization, more minimized sections
/// so there is more room for the multifunction panel"*.
///
/// In `GAWPStyle` rather than nested in `MarginView` so a test can call
/// the rule the buttons call. The first version of `AccordionTests`
/// MIRRORED the rule -- it declared its own enum and its own copy of the
/// one-line body -- which proves only that a line I typed twice agrees
/// with itself. That is the same shape as `RulerMenuTests` retyping its
/// five sentences, and as three Ramachandran repairs living inside a
/// `GeometryReader` where nothing could reach them.
public enum MarginSection: String, CaseIterable, Sendable {
    case model, gpu, inForce, features, annotations, interactions

    /// Which section is open after `section`'s header is tapped.
    ///
    /// **SHUTTING FALLS BACK TO THE MULTIFUNCTION PANEL, NEVER TO
    /// NOTHING.** A column with every section shut is a column of
    /// headings, which is less use than any one of them open -- and the
    /// multifunction panel is the one the room was freed for.
    public static func open(tapping section: MarginSection,
                            open current: MarginSection) -> MarginSection {
        section == current ? .features : section
    }
}
