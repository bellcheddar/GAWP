import SwiftUI
import GAWPStyle
import GAWPGrammar

/// **THE HELP PAGE, in the splash's own clothes.**
///
/// Marc, 2026-12-03: *"build out the help panel; clicking this should
/// replace the splash screen with a single page of documentation focused
/// on a very brief introduction, a complete list of all grammar with
/// example commands for each, and an introduction to the wider chat
/// feature and the 6 multifunction panels; use a similar format to the
/// splash screen so it looks consistent."*
///
/// The same top strip, the same kicker-and-title rhythm, the same accent
/// link, the same gutters — `SplashDoors` and this are two pages of one
/// document, and a reader should not be able to tell which file drew
/// which.
///
/// **IT WRITES NO PROSE ABOUT THE GRAMMAR.** Every verb and every example
/// comes from `HelpContent.grammar()`, which asks the parser. A verb
/// added to the language appears here with no edit to this file, and a
/// verb this page could not illustrate would say so rather than be left
/// out — see `HelpContentTests`.
struct HelpPage: View {
    let theme: Theme
    /// Typing an example puts it in the script, which is the fastest way
    /// to learn what a sentence does.
    let onStatement: (String) -> Void
    /// Back to whatever the help replaced.
    let onClose: () -> Void

    private var unit: CGFloat { CGFloat(IconMetrics.gridUnit) }

    /// The page itself, lifted out of the scroller so a snapshot can draw
    /// it directly. See `body`.
    @ViewBuilder private var helpBody: some View {
        VStack(alignment: .leading, spacing: unit * 3) {
            section("start here", "The script is the figure",
                    HelpContent.introduction)
            grammarSection
            movingSection
            section("a molecule you type", "SMILES, read on "
                    + "this Mac", HelpContent.molecules)
            section("the chat tab", "Asking, as opposed to telling",
                    HelpContent.chat)
            panelsSection
        }
        .padding(.horizontal, unit * 4)
        .padding(.vertical, unit * 3)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topStrip
            Divider().overlay(swiftUIColour(theme.border))
            // **A SNAPSHOT GETS THE PAGE, NOT THE SCROLLER.**
            //
            // `ImageRenderer` does not lay out a `ScrollView`'s contents,
            // so the eighth store screenshot came out as the help page's
            // header strip over an empty black panel: the title, the
            // subtitle, a `close` link, and none of the help. The margin
            // has carried the same substitution since the column had the
            // same problem — see `MarginView.column`.
            //
            // Clipped to the frame either way, so what a reader sees is
            // the top of the page, which is what the scroller would have
            // shown them.
            Group {
                if GAWPApp.isRenderingSnapshot {
                    // **PINNED TO THE TOP, or the page starts in the
                    // middle.**
                    //
                    // The body is taller than the space it is given, and
                    // SwiftUI CENTRES an oversized child: the first
                    // screenshot opened half way down the verb table with
                    // the title strip off the top, and a `maxHeight`
                    // frame with `.top` did not move it, because the
                    // child was still choosing its own height. Giving it
                    // the container's exact height makes the alignment
                    // bite and sends the overflow downwards, where
                    // `.clipped()` takes it — the same view a reader
                    // would see before scrolling.
                    GeometryReader { geo in
                        helpBody
                            .frame(width: geo.size.width,
                                   height: geo.size.height,
                                   alignment: .top)
                            .clipped()
                    }
                } else {
                    ScrollView { helpBody }
                }
            }
            .clipped()
        }
        // **OPAQUE, AND THE WHOLE CANVAS.**
        //
        // `SplashDoors` needs neither: it is only ever shown when nothing
        // is loaded, so it has an empty viewport behind it. Help is shown
        // over a figure, and the first version let the molecule, its
        // labels and its legend read straight through the documentation.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(swiftUIColour(theme.viewportGround).opacity(1))
    }

    private var topStrip: some View {
        HStack(alignment: .firstTextBaseline, spacing: unit * 3) {
            Text("GAWP")
                .font(.system(size: CGFloat(TypeScale.size(.display)),
                              weight: .semibold))
                .foregroundStyle(swiftUIColour(theme.text))
            Text("Every sentence the viewer understands")
                .font(.system(size: CGFloat(TypeScale.size(.body))))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
            Spacer(minLength: unit * 2)
            Button(action: onClose) {
                Text("close")
                    .font(.system(size: CGFloat(TypeScale.size(.body)),
                                  design: .monospaced))
            }
            .buttonStyle(.plain)
            .foregroundStyle(swiftUIColour(theme.accent))
            .help("Back to the figure")
        }
        .padding(.horizontal, unit * 4)
        .padding(.top, unit * 3)
        .padding(.bottom, unit * 3)
    }

    private func section(_ kicker: String, _ title: String,
                         _ body: String) -> some View {
        VStack(alignment: .leading, spacing: unit) {
            Text(kicker.uppercased())
                .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(swiftUIColour(theme.secondaryText))
            Text(title)
                .font(.system(size: CGFloat(TypeScale.size(.title)),
                              weight: .semibold))
                .foregroundStyle(swiftUIColour(theme.text))
            Text(body)
                .font(.system(size: CGFloat(TypeScale.size(.body))))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: unit * 90, alignment: .leading)
        }
    }

    /// **ALL OF IT**, counted out loud so a reader can see it is all of it.
    private var grammarSection: some View {
        let rows = HelpContent.grammar()
        return VStack(alignment: .leading, spacing: unit) {
            Text("THE GRAMMAR")
                .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(swiftUIColour(theme.secondaryText))
            Text("All \(rows.count) verbs")
                .font(.system(size: CGFloat(TypeScale.size(.title)),
                              weight: .semibold))
                .foregroundStyle(swiftUIColour(theme.text))
            Text("Click an example to put it in the script.")
                .font(.system(size: CGFloat(TypeScale.size(.body))))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows, id: \.verb) { row in
                    verbRow(row)
                }
            }
            .padding(.top, unit)
        }
    }

    private func verbRow(_ row: HelpContent.Row) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: unit * 2) {
            Text(row.verb)
                .font(.system(size: CGFloat(TypeScale.size(.body)),
                              weight: .semibold, design: .monospaced))
                .foregroundStyle(swiftUIColour(theme.text))
                .frame(width: unit * 14, alignment: .leading)
            if let example = row.example {
                Button { onStatement(example) } label: {
                    Text(example)
                        .font(.system(size: CGFloat(TypeScale.size(.body)),
                                      design: .monospaced))
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
                .foregroundStyle(swiftUIColour(theme.accent))
            } else {
                // **SAID, NOT HIDDEN.** R2: a verb this page cannot
                // illustrate is a gap in the help, and a reader who is
                // told has somewhere to go. A reader who is not told
                // thinks the verb does not exist.
                Text("no example yet — see GRAMMAR.md")
                    .font(.system(size: CGFloat(TypeScale.size(.body))))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, unit / 2)
    }

    /// **"MOVING THE FIGURE" — THE OTHER HALF OF LEGEND 2+4.**
    ///
    /// Marc, 2026-12-17: *"The one line on modifier-hold, plus a generated
    /// help section"*. This is the generated section, and the word matters:
    /// every row comes from `NavigationBindings.helpRows()`, the same table
    /// the hint reads and the router tests check. Nothing here spells a
    /// gesture, exactly as nothing in `grammarSection` spells a verb — and
    /// for the same reason, which that section's own comment gives: a
    /// hand-written list is complete on the day it is written and wrong
    /// quietly by the next one.
    ///
    /// **THE PLANNED BINDINGS ARE NOT HERE**, because `helpRows()` filters
    /// on `.works`. A page listing ⌥-scroll for a slab GAWP has no state for
    /// would teach a gesture that does nothing, which is worse than a short
    /// page. The planned rows are in `NavigationBindings.all` with their
    /// reasons, where the next one gets added.
    private var movingSection: some View {
        VStack(alignment: .leading, spacing: unit) {
            Text("MOVING THE FIGURE")
                .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(swiftUIColour(theme.secondaryText))
            Text("The hand, not the script")
                .font(.system(size: CGFloat(TypeScale.size(.title)),
                              weight: .semibold))
                .foregroundStyle(swiftUIColour(theme.text))
            // **THE ONE SENTENCE THAT IS NOT A BINDING.** Every gesture here
            // writes a line — `pan the view to x y z`, `look at …` — so the
            // figure a reader moves by hand is still a figure they can
            // reproduce by typing. Said once, here, rather than on each row.
            Text("Every movement writes its sentence, so a figure you "
                 + "turned by hand is one you can type again.")
                .font(.system(size: CGFloat(TypeScale.size(.body))))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: unit * 90, alignment: .leading)
            ForEach(NavigationBindings.helpRows(), id: \.action) { row in
                VStack(alignment: .leading, spacing: unit / 2) {
                    Text(row.action)
                        .font(.system(size: CGFloat(TypeScale.size(.body)),
                                      weight: .semibold))
                        .foregroundStyle(swiftUIColour(theme.text))
                    Text(row.gestures)
                        .font(.system(size: CGFloat(TypeScale.size(.body))))
                        .foregroundStyle(swiftUIColour(theme.secondaryText))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: unit * 90, alignment: .leading)
                }
                .padding(.top, unit / 2)
            }
        }
    }

    private var panelsSection: some View {
        VStack(alignment: .leading, spacing: unit) {
            Text("THE RIGHT MARGIN")
                .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(swiftUIColour(theme.secondaryText))
            Text("Six panels, one tab each")
                .font(.system(size: CGFloat(TypeScale.size(.title)),
                              weight: .semibold))
                .foregroundStyle(swiftUIColour(theme.text))
            ForEach(HelpContent.panels, id: \.title) { panel in
                VStack(alignment: .leading, spacing: unit / 2) {
                    Text(panel.title)
                        .font(.system(size: CGFloat(TypeScale.size(.body)),
                                      weight: .semibold))
                        .foregroundStyle(swiftUIColour(theme.text))
                    Text(panel.says)
                        .font(.system(size: CGFloat(TypeScale.size(.body))))
                        .foregroundStyle(swiftUIColour(theme.secondaryText))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: unit * 90, alignment: .leading)
                }
                .padding(.top, unit / 2)
            }
        }
    }
}
