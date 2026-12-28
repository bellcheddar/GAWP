// OverlayLineView.swift — the one readout, drawn above where you type.
//
// **MARC'S RULING OF 2026-11-25:** *"I really want a single screen overlay
// that is context sensitive instead of separate panels"*. Fable's audit
// found that `INTERFACE.md` §6 already specifies it — the command capsule
// "expands upward into the utterance, the compiled canonical script echoed
// before anything runs, and a result card" — and that the app did not do it.
//
// So this surface is not new. It is the line §6 asked for, and it takes over
// the jobs of surfaces that are deleted with it:
//
//   - `ContextBarView`, a 40 pt strip across the top naming the structure
//     whether or not anyone needed it. The viewport gains that 40 pt
//     permanently.
//   - `SelectionPopover`, the four verbs floating beside the selection and
//     drifting across the molecule as it rotated.
//
// **WHAT IT SAYS IS NOT DECIDED HERE.** `OverlayLine.resolve` decides, in
// `GAWPStyle`, where a test can reach it — the priority ladder, the one
// merge and the rule that a verb is never drawn beside a noun it would not
// act on are all asserted there over all 64 combinations of live contexts.
// This file draws the answer and nothing more.
import SwiftUI
import GAWPStyle

struct OverlayLineView: View {

    let line: OverlayLine.Line
    let theme: Theme
    /// Every control writes a sentence, as §1 requires: a click here lands
    /// in the script, the margin and the export exactly as typing would.
    var onStatement: (String) -> Void = { _ in }
    /// Dismisses a problem, cancels an armed tool. Chrome, so no sentence.
    var onDismiss: () -> Void = { }
    /// The structure's derived sites, for `Sites ▾`.
    var sites: [(label: String, evidence: String, statement: String)] = []
    /// **WHICH MAP `Contour ▾` IS CONTOURING.** See `MapLegend.noun`: the
    /// menu wrote `show the map at N sigma` whatever was on screen, so
    /// choosing a level on a difference map replaced it with the 2mFo−DFc
    /// one and said nothing. Defaulted, so a preview that has no scene
    /// still draws the menu.
    var mapNoun: String = "the map"

    var body: some View {
        HStack(alignment: .firstTextBaseline,
               spacing: CGFloat(IconMetrics.gridUnit)) {
            Text(line.subject)
                .font(.system(size: CGFloat(TypeScale.size(.body)),
                              weight: .semibold))
                .foregroundStyle(swiftUIColour(
                    line.isProblem ? theme.warning : theme.text))
                .lineLimit(1)
                .truncationMode(.middle)
                // **THE SUBJECT NEVER TRUNCATES BELOW A READABLE NAME.**
                // It is literally the noun the verbs will write, so a
                // reader who cannot finish reading it cannot know what
                // `Hide` would hide.
                .layoutPriority(2)

            if !line.detail.isEmpty {
                Text(line.detail)
                    .font(.system(size: CGFloat(TypeScale.size(.secondary))))
                    .monospacedDigit()
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(1)
            }

            Spacer(minLength: CGFloat(IconMetrics.gridUnit))
            controls
        }
        .padding(.horizontal, CGFloat(IconMetrics.gridUnit) * 1.5)
        .frame(height: CGFloat(IconMetrics.gridUnit) * 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var controls: some View {
        switch line.controls {
        case .none:
            EmptyView()
        case .dismiss:
            Button("Dismiss", action: onDismiss)
                .buttonStyle(.plain)
                .font(.system(size: CGFloat(TypeScale.size(.secondary)),
                              weight: .semibold))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
        case .cancel:
            Button("Cancel", action: onDismiss)
                .buttonStyle(.plain)
                .font(.system(size: CGFloat(TypeScale.size(.secondary)),
                              weight: .semibold))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
        case .provenance:
            // The frozen record's own mark. §3: a measurement is a claim
            // with a method attached, not a number.
            Text("frozen")
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .foregroundStyle(swiftUIColour(theme.chromeGround))
                .padding(.horizontal, CGFloat(IconMetrics.gridUnit) / 2)
                .padding(.vertical, 1)
                .background(Capsule().fill(swiftUIColour(theme.accent)))
        case .verbs:
            verbs
        case .structure(let n, let hasMap):
            HStack(spacing: CGFloat(IconMetrics.gridUnit)) {
                if n > 0 {
                    menu("Sites (\(n))") {
                        ForEach(Array(sites.enumerated()), id: \.offset) { _, s in
                            Button("\(s.label) — \(s.evidence)") {
                                onStatement(s.statement)
                            }
                        }
                    }
                }
                // **THE CONTOUR MENU, which nearly went missing.** It lived
                // on the deleted context bar, and that bar's own test is
                // what noticed — a map would have been openable with no way
                // to contour it. The levels come from `ContextBar`, which
                // still owns them, rather than from a second list here.
                if hasMap {
                    menu("Contour") {
                        ForEach(ContextBar.offeredContours, id: \.self) { c in
                            Button(String(format: "%.1f σ", c)) {
                                onStatement(String(
                                    format: "show \(mapNoun) at %.1f sigma",
                                    c))
                            }
                        }
                    }
                }
            }
            .font(.system(size: CGFloat(TypeScale.size(.secondary))))
            .foregroundStyle(swiftUIColour(theme.accent))
        }
    }

    /// **A `Menu` IS APPKIT-BACKED AND `ImageRenderer` CANNOT DRAW IT.**
    ///
    /// It rasterises as the yellow "no entry" placeholder the Metal canvas
    /// and the `TextField` already leave, so every chrome render and every
    /// App Store screenshot that showed the deleted context bar carried two
    /// broken-looking blocks in the top right — in the images used to SELL
    /// the app. `--storeshot`'s own header describes drawing the command
    /// line as text for the same reason.
    ///
    /// **THE LINE INHERITED THE DEFECT AND NOT THE FIX, for four builds.**
    /// The bar's menus went through this branch; the line's four did not,
    /// and the only thing that noticed was the bar's own snapshot test
    /// failing when `ContextBarView` was deleted on 2026-11-26. Had that
    /// test been deleted with its subject, the next store screenshot would
    /// have carried a placeholder where `Sites (7)` should be, and nothing
    /// in the tree would have said so.
    ///
    /// The label keeps the disclosure chevron a menu shows, so the image
    /// says "this is a menu" rather than quietly inventing a button.
    @ViewBuilder private func menu<Content: View>(
        _ label: String, @ViewBuilder content: () -> Content) -> some View {
        if GAWPApp.isRenderingSnapshot {
            Text("\(label)  ⌄").fixedSize()
        } else {
            Menu(label, content: content)
                .menuStyle(.borderlessButton)
                .fixedSize()
        }
    }

    /// **THE SAME FOUR VERBS, FROM THE SAME LIST**, as the context menu and
    /// the deleted popover. `MenuCatalogue` is where all of them read it: a
    /// second hand-typed copy is how this project has advertised things it
    /// could not do, more than once.
    ///
    /// They appear only on the selection level, which `OverlayLineTests`
    /// asserts over every combination — so there is no state in which
    /// `Hide` sits beside something it would not hide. That invariant is
    /// what made the popover safe to delete: it put the verb next to its
    /// object in SPACE, and this puts it next to its object in the SENTENCE.
    @ViewBuilder private var verbs: some View {
        let subject = line.subject
        HStack(spacing: CGFloat(IconMetrics.gridUnit)) {
            menu("Show as") {
                ForEach(MenuCatalogue.styles, id: \.self) { style in
                    Button(style.capitalized) {
                        onStatement("show \(subject) as \(style)")
                    }
                }
            }
            menu("Colour") {
                ForEach(MenuCatalogue.ramps, id: \.self) { ramp in
                    Button(ramp.capitalized) {
                        onStatement("colour \(subject) \(ramp)")
                    }
                }
            }
            Button("Hide") { onStatement("hide \(subject)") }
                .buttonStyle(.plain)
            Button("Look at") { onStatement("look at \(subject)") }
                .buttonStyle(.plain)
        }
        .font(.system(size: CGFloat(TypeScale.size(.secondary))))
        .foregroundStyle(swiftUIColour(theme.accent))
    }
}
