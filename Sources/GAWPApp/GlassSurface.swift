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
import AppKit
import SwiftUI
import GAWPStyle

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
    /// **BOTH ENTRY WELLS ARE ONE LINE OF BODY TYPE TALL, BY CONSTRUCTION.**
    ///
    /// They used to be as tall as their `TextField` happened to report, and
    /// that is not a stable number. Over eighteen runs of the interaction
    /// harness on 2026-12-06 the command well measured **25, 28 and 30**
    /// points while the find well measured 28 every single time, so
    /// `the two entry boxes are two boxes` failed four times against an
    /// application nobody had changed — three times on that check and once
    /// on the hover check beside it.
    ///
    /// The check was right. Two wells of different heights really are two
    /// different boxes, and a 13 pt line reporting a 13, 16 or 18 pt height
    /// depending on when it is asked is a real instability — brief enough
    /// that a user sees a flicker on launch and a gate sees luck.
    ///
    /// **The tempting fix was the budget**: the check waits 1.5 s for the two
    /// to agree. `GAWPApp.swift` records what that costs. `pointing at a
    /// residue names it` once failed with its own timeout message because of
    /// a genuine main-thread stall, and raising the timeout then "would have
    /// hidden a real stall behind a guard that cannot fail".
    ///
    /// So the height stops being a measurement and becomes a constant, taken
    /// from the font rather than written down, so that it follows the type
    /// scale instead of drifting the first time somebody changes
    /// `TypeScale.body`. At 13 pt it is the 16 pt the passing runs reported,
    /// so nothing moves on screen; what goes away is the other two answers.
    func entryLine() -> some View {
        let f = NSFont.systemFont(ofSize: CGFloat(TypeScale.size(.body)))
        return frame(height: ceil(f.ascender - f.descender + f.leading))
    }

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
