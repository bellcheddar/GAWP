// GlassSurface.swift — one place that knows what "glass" means here.
//
// **`theme.glass` WAS A FLAT COLOUR CALLED GLASS.** Six surfaces painted it
// as their background: the inspector, the cards, the echo, the completions.
// It was the honest approximation available at the macOS 14 target — the
// name said glass, the pixels said a solid fill — and `INTERFACE.md` §7.1
// has asked all along for "translucent inspectors that sample what sits
// behind them", which a solid fill cannot do by definition.
//
// Marc raised the target on 2026-11-24 for exactly this: *"Lets use glass
// and foundations models."*
//
// **AND `ImageRenderer` CANNOT DRAW IT.** Glass is hardware-backed, so a
// chrome render or an App Store screenshot rasterises it as the yellow
// placeholder that the Metal canvas and the `TextField` already leave in
// those images. Turning six surfaces into placeholders would have made the
// store screenshots worse, not better — so the fallback lives here, once,
// rather than being remembered at six call sites.
import SwiftUI
import GAWPStyle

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
    /// something to sit on. 0.60 is fable's measured floor: in dark, primary
    /// text clears 4.6:1 against the worst case of pure white behind the
    /// panel, and 6.9:1 against mid-grey.
    public static let scrim: Double = 0.60
    /// Wells sit on scrim plus this, about 0.88 effective.
    public static let wellFill: Double = 0.70
}

extension View {

    /// The app's glass surface: real glass on screen, the old flat colour
    /// while a snapshot is being rasterised.
    ///
    /// `radius` defaults to 0 because most of these surfaces are full-width
    /// strips whose corners are cut by their container.
    /// **THE PANEL RADIUS BY DEFAULT**, not 0. Every surface that used the
    /// default was a square pane, which is half of fable's eight-radii
    /// count; the containers that genuinely clip their own corners pass 0
    /// explicitly, so a square pane is now a decision rather than an
    /// omission.
    func glassSurface(_ theme: Theme, radius: CGFloat = Chrome.panelRadius,
                      opacity: Double = 1) -> some View {
        modifier(GlassSurface(theme: theme, radius: radius, opacity: opacity))
    }
}

struct GlassSurface: ViewModifier {
    let theme: Theme
    let radius: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        if GAWPApp.isRenderingSnapshot {
            // **THE SAME SHAPE, NOT ONLY THE SAME COLOUR.** This branch
            // took the colour and dropped the radius, so the command
            // capsule was a capsule on screen and a rectangle in every
            // stored figure and screenshot. A snapshot that does not look
            // like the app is a snapshot nobody can check the app against,
            // and this one is how the capsule was reviewed.
            content.background(
                swiftUIColour(theme.glass).opacity(opacity),
                in: .rect(cornerRadius: radius))
        } else {
            // **THE SCRIM GOES INSIDE THE GLASS**, above the blurred
            // structure and below the text. Without it the words sat
            // straight on a moving 3D scene and fable measured the
            // secondary text at 1.7:1 against a white backdrop — Marc's
            // "text that cannot be read". At 0.60 the structure still shows
            // through as shape and colour.
            content
                .background(swiftUIColour(theme.chromeGround)
                                .opacity(Chrome.scrim),
                            in: .rect(cornerRadius: radius))
                .glassEffect(.regular, in: .rect(cornerRadius: radius))
        }
    }
}

extension View {

    /// **THE WELL A TYPED FIELD SITS IN.**
    ///
    /// Marc, 2026-11-26: *"in the bottom glass panel, make the two entry
    /// boxes distinguishable from each other, use the same fonts and styles
    /// so they are consistent"*. They were a labelled field and an
    /// unlabelled one, in two different fonts, separated by a hairline, all
    /// inside one glass capsule — which reads as a single input with some
    /// furniture in it.
    ///
    /// One modifier for both, so "consistent" is a fact about the code and
    /// not a thing to keep remembering: the same inset, the same corner, the
    /// same hairline. The fill is faint on purpose — it has to separate two
    /// fields on glass without becoming a second pane competing with the
    /// capsule around them.
    /// **CONCENTRIC WITH THE PANEL IT SITS IN.** The radius was 9.6
    /// (`gridUnit * 1.2`) inside an 18 pt capsule, which is neither the
    /// panel's radius minus its padding nor anything else in particular —
    /// fable counted eight corner radii across four surfaces. A well is
    /// `panelRadius - tight`, so its curve follows the rim around it instead
    /// of arguing with it.
    ///
    /// 12 horizontal and 6 vertical gives a 32 pt field at 13 pt type, and
    /// the fill is 0.70 rather than 0.55: a well sits on the panel's own
    /// 0.60 scrim, so the text inside it has about 0.88 under it, which is
    /// what makes a typed sentence readable over a moving structure.
    func entryWell(_ theme: Theme) -> some View {
        self
            .padding(.horizontal, Chrome.inner)
            .padding(.vertical, Chrome.hair + 2)
            .background(
                RoundedRectangle(cornerRadius: Chrome.wellRadius,
                                 style: .continuous)
                    .fill(swiftUIColour(theme.chromeGround)
                            .opacity(Chrome.wellFill))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Chrome.wellRadius,
                                 style: .continuous)
                    .strokeBorder(swiftUIColour(theme.border).opacity(0.7),
                                  lineWidth: 1)
            )
    }
}
