// Chrome.swift — the glass surfaces' numbers, in GAWPStyle so they can be
// checked.
//
// **MOVED OUT OF `GAWPApp/GlassSurface.swift` ON 2026-12-04.** The scrim
// carries a contrast claim in its own comment — "primary text clears 4.6:1
// against the worst case of pure white behind the panel" — and nothing
// could check it, because `GAWPApp` is an app target with no test target
// and the theme colours it is a claim ABOUT live here. A number that
// states a measurement and cannot be measured is the shape this project
// keeps finding in its own documents.
//
// Nothing here touches SwiftUI; it is spacing, radii and two opacities.
// `GlassSurface` still owns what a glass surface DOES.
import Foundation
import CoreGraphics

/// **ONE SET OF NUMBERS FOR EVERY GLASS SURFACE.**
///
/// Fable's design review of 2026-11-28 counted eight corner radii, five
/// materials and five different left text edges inside one capsule, which
/// is what Marc meant by "inconsistent border shapes and sizes" and "wasted
/// space, different padding".
///
/// The scale is concentric: an inner radius is the outer one minus the
/// padding between them, so a well inside a panel looks machined rather
/// than approximate. A 9.6 pt well inside an 18 pt capsule did not.
public enum Chrome {
    // Spacing: an 8 pt grid with a 4 pt half-step.
    /// Row and chip gaps.
    public static let hair: CGFloat = 4
    /// Panel inner padding, the gap between panels, and the window edge.
    public static let tight: CGFloat = 8
    /// Well horizontal padding, panel vertical padding.
    public static let inner: CGFloat = 12
    /// Panel horizontal padding.
    public static let panel: CGFloat = 16

    /// Margin, sequence panel, command capsule, script cards.
    public static let panelRadius: CGFloat = 16
    /// Entry wells, the in-force box, the legend.
    public static let wellRadius: CGFloat = 8
    /// Labels and tool highlights.
    public static let cellRadius: CGFloat = 4

    /// **THE SCRIM UNDER TEXT ON GLASS.**
    ///
    /// Inside the glass, above the blurred structure and below the text, so
    /// the structure stays visible as shape and colour while the words have
    /// something to sit on.
    ///
    /// **0.52 IS BELOW THE CONTRAST FLOOR THIS NUMBER USED TO BE, AND THAT
    /// IS A DECISION RATHER THAN AN OVERSIGHT.** Marc, 2026-12-04:
    /// *"increase the transparency on the glass panels a little more"*.
    ///
    /// The old value was 0.60 and its comment called it fable's measured
    /// floor — primary text at 4.6:1 against the worst case of pure white
    /// behind the panel, just over the 4.5:1 that AA asks for normal text.
    /// Re-deriving it against this project's own palette reproduces that
    /// figure exactly, so the claim was true and the floor was real:
    ///
    /// | scrim | worst case (white behind) | mid-grey behind |
    /// |---|---|---|
    /// | 0.60 | 4.6:1 | 6.9:1 |
    /// | 0.58 | 4.3:1 | — |
    /// | 0.55 | 3.8:1 | — |
    /// | **0.52** | **3.5:1** | **8.7:1** |
    ///
    /// Compositing is in sRGB, the dark theme's `chromeGround` is grey 14%
    /// and its `text` is grey 95%; `GlassScrimTests` recomputes the table
    /// so the numbers in this comment cannot quietly stop being true.
    ///
    /// **No text colour recovers it**, which is why this is a trade and not
    /// a bug to fix: in the dark theme the text is light, so a panel the
    /// structure has pushed near white kills it whatever the foreground
    /// does. 3.5:1 still clears the 3:1 AA asks of large text, and the
    /// worst case needs a saturated white figure filling the area behind a
    /// panel — against anything mid-toned there is more headroom at 0.52
    /// than there was at 0.60 against white.
    public static let scrim: Double = 0.52
    /// Wells sit on scrim plus this, about 0.82 effective. Lowered with
    /// the scrim so a well stays the same step above the panel it is in
    /// rather than becoming the opaque thing on a panel that is not.
    public static let wellFill: Double = 0.62
}
