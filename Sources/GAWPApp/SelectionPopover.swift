// SelectionPopover.swift — Fable step 3's replacement for the dropdowns.
//
// "A selection popover — a small glass capsule anchored near the selection
// with Show as, Colour, Hide and Look at. That popover is what replaces the
// far-right dropdowns, and it puts the verb about 20 pt from its object."
//
// **THE VERB BESIDE ITS OBJECT.** The dropdowns it replaces sat at the far
// right of the context bar: the longest pointer trip in the window, and
// nothing on screen said what they would act on. This appears next to the
// thing it acts on and says its name in every item.
//
// **IT WRITES SENTENCES AND NOTHING ELSE.** §1 allows no other route to the
// scene. Each item puts a line on the same `onStatement` channel the menu
// bar, the context menu and the command bar use, so a click here lands in
// the script, the margin and the export exactly as typing would.
//
// **AND IT IS GLASS, WHICH FABLE ASKS FOR IN ONLY TWO PLACES** — "the
// command capsule and selection popover only — do not stack glass on glass,
// and do not put body text on it". There is no body text here: four short
// controls, which is what the material is for.
import SwiftUI
import GAWPStyle

struct SelectionPopover: View {

    /// The selection's own name, which is what every item acts on.
    let subject: String
    let theme: Theme
    let onStatement: (String) -> Void

    /// **THE SAME FOUR VERBS AS THE CONTEXT MENU, IN THE SAME ORDER**,
    /// and from the same list. `MenuCatalogue.styles` is where both read
    /// it: a second hand-typed copy is how this project has advertised
    /// things it could not do, more than once.
    var body: some View {
        HStack(spacing: CGFloat(IconMetrics.gridUnit)) {
            Menu("Show as") {
                ForEach(MenuCatalogue.styles, id: \.self) { style in
                    Button(style.capitalized) {
                        onStatement("show \(subject) as \(style)")
                    }
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Menu("Colour") {
                ForEach(MenuCatalogue.ramps, id: \.self) { ramp in
                    Button(ramp.capitalized) {
                        onStatement("colour \(subject) \(ramp)")
                    }
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Button("Hide") { onStatement("hide \(subject)") }
                .buttonStyle(.plain)
            Button("Look at") { onStatement("look at \(subject)") }
                .buttonStyle(.plain)
        }
        .font(.system(size: CGFloat(TypeScale.size(.body))))
        .foregroundStyle(swiftUIColour(theme.text))
        .padding(.horizontal, CGFloat(IconMetrics.gridUnit) * 1.5)
        .padding(.vertical, CGFloat(IconMetrics.gridUnit))
        .glassSurface(theme,
                      radius: CGFloat(Shell.capsuleCornerRadius),
                      opacity: 0.94)
        // **NOT IN A SNAPSHOT.** A `Menu` is an AppKit popup and cannot be
        // rasterised; it is chrome besides, and an exported figure must
        // not carry the controls that made it.
        //
        // `GAWP_SHOW_CHROME` overrides it, because a `--storeshot` is how
        // this is reviewed and a control invisible in every screenshot is
        // a control nobody can check. Only the review path sets it.
        .opacity(SelectionPopover.hidden ? 0 : 1)
    }

    /// Hidden while a snapshot is rasterised, unless a reviewer asks.
    static var hidden: Bool {
        if ProcessInfo.processInfo.environment["GAWP_SHOW_CHROME"] != nil {
            return false
        }
        return GAWPApp.isRenderingSnapshot
    }

}
