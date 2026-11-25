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

extension View {

    /// The app's glass surface: real glass on screen, the old flat colour
    /// while a snapshot is being rasterised.
    ///
    /// `radius` defaults to 0 because most of these surfaces are full-width
    /// strips whose corners are cut by their container.
    func glassSurface(_ theme: Theme, radius: CGFloat = 0,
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
            content.glassEffect(.regular, in: .rect(cornerRadius: radius))
        }
    }
}
