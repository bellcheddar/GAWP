// NavigationPanelView.swift — the glass navigation card, concept R.
//
// **THE CARD `NavigationBindings` RECORDS AS REJECTED.** That file's header
// says a fourth copy in a glass card was considered and turned down on
// 2026-12-17, for two reasons: *"this project has deleted five floating
// surfaces for saying things in a second place, and a legend drawn on the
// canvas is furniture, which exports — a navigation hint in the PNG is a
// defect, not a feature."*
//
// Marc asked for it again on 2026-12-23 and chose concept R from five. Both
// objections are answered rather than overruled:
//
//   - **It says nothing of its own.** Every row comes from
//     `NavigationPanel`, which assembles them from `NavigationBindings` and
//     `MenuCatalogue` and is tested to drop none and invent none. There is
//     no gesture string and no key glyph in this file.
//   - **It never reaches an export.** The first thing `body` does is
//     disappear while a snapshot is rasterising. Not flattened to the glass
//     fallback like every other surface — absent. A legend in the PNG is
//     the defect the rejection named, and `glassSurface`'s fallback would
//     have drawn one.
//
// Concept R is the switch in the header: two glyphs, one per pointing
// device. The alternative was to follow the hand, which `NavigationBindings`
// says cannot be done — *"a Magic Mouse and a trackpad send the same precise
// scroll; telling them apart needs a hand on both"* — so a panel that
// guessed would have been built on the one inference the source rules out.
import AppKit
import SwiftUI
import GAWPStyle

struct NavigationPanelView: View {
    let theme: Theme
    /// Which hand the rows describe. Held by the caller so it survives a
    /// redraw and can be persisted beside the other view settings.
    @Binding var device: PointingDevice
    @Binding var minimised: Bool
    /// Rows that write a sentence submit it, through the same path a menu
    /// item does. A row with no sentence — there are none yet — would be a
    /// legend line and is not tappable.
    let onStatement: (String) -> Void

    /// Which groups are SHUT, or nil before the first draw has decided.
    ///
    /// **NIL RATHER THAN A SEEDED SET**, because the seed is
    /// `Group.openOnLoad` and the groups are not known until `body` runs.
    /// The first version kept one set holding two KINDS of marker — a title
    /// meaning shut, and `open:Title` meaning the user opened a group that
    /// starts shut — and `isShut` was a two-clause expression nobody could
    /// read twice the same way. State logic that reads as a puzzle is where
    /// the next defect lives. This is one set of titles, and `isShut` is
    /// `contains`.
    @State private var shut: Set<String>?
    /// The height of the rows, measured. See `NavigationPanelHeightKey`.
    @State private var contentHeight: CGFloat = 0

    /// Which row is open. One at a time: the card is 368 pt wide and two
    /// sliders open at once pushes the rest off the bottom.
    @State private var open: String?

    /// Where each slider sits. Keyed by row name, empty until dragged, so
    /// a control that has never been touched reads its resting value from
    /// the model rather than from a copy of it here.
    @State private var values: [String: Double] = [:]

    /// Where the card has been dragged to, from the top-left corner.
    @State private var offset: CGSize = .zero
    @State private var dragStart: CGSize = .zero

    private var measure: some View {
        GeometryReader { g in
            Color.clear.preference(key: NavigationPanelHeightKey.self,
                                   value: g.size.height)
        }
    }

    private var groups: [NavigationPanel.Group] {
        NavigationPanel.groups(on: device)
    }

    var body: some View {
        // **GONE, NOT FLATTENED.** See the file header: the rejection this
        // card had to answer was that a legend exports.
        if GAWPApp.isRenderingSnapshot {
            EmptyView()
        } else if minimised {
            pill
        } else {
            card
        }
    }

    // ------------------------------------------------------------------

    private var pill: some View {
        Button {
            minimised = false
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "hand.draw")
                Text("Navigate")
            }
            .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              weight: .semibold))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
        }
        .buttonStyle(.plain)
        .glassSurface(theme, radius: Chrome.panelRadius)
        .accessibilityLabel("Show the navigation panel")
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().overlay(swiftUIColour(theme.border))
            columnHeads
            Divider().overlay(swiftUIColour(theme.border))
            // **THE CARD IS AS TALL AS WHAT IS IN IT.** A `ScrollView`
            // takes every point it is offered up to its maximum, whatever
            // the content, so with three of the four groups folded the
            // panel kept the full 452 and left 175 pt of empty glass under
            // the last row. No test caught it: the rows were all correct
            // and the fold state was right. One screenshot of the real
            // window did.
            //
            // Measured rather than estimated, the way the bottom strip is
            // measured — a row's height depends on the type scale, the
            // grid and how a cell wraps, and a number derived from those
            // here would be a second place for the layout to live.
            ScrollView { rows.background(measure) }
                .frame(height: min(max(contentHeight, 1), 452))
                .onPreferenceChange(NavigationPanelHeightKey.self) {
                    contentHeight = $0
                }
        }
        .frame(width: 368)
        .glassSurface(theme, radius: Chrome.panelRadius)
        .offset(x: offset.width, y: offset.height)
    }

    /// **THE HANDLE MOVES THE CARD.** The brief's first question was
    /// "option to move panel or minimize" and the grip is the affordance
    /// that says so, which makes it a promise the drag has to keep.
    ///
    /// On the header only. A drag anywhere on the card would fight the
    /// sliders, and a card that slides when you miss a slider by two
    /// points is worse than one that does not move at all.
    private var moveHandle: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { g in
                offset = CGSize(width: dragStart.width + g.translation.width,
                                height: dragStart.height + g.translation.height)
            }
            .onEnded { _ in dragStart = offset }
    }

    /// **DRAWN, NOT NAMED.** `dot.grid.2x3` is not an SF Symbol: SwiftUI
    /// renders an `Image(systemName:)` it does not know as nothing at all,
    /// so the handle was simply absent and the build was green and the
    /// tests were green. A screenshot is the only thing that noticed.
    ///
    /// Six dots in two columns, which is what concept R draws and what
    /// every draggable surface on this platform looks like. Drawing it
    /// costs nine lines and cannot silently disappear.
    private var grip: some View {
        let d: CGFloat = 2.6
        return VStack(spacing: 2.4) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 2.4) {
                    ForEach(0..<2, id: \.self) { _ in
                        Circle().frame(width: d, height: d)
                    }
                }
            }
        }
        .foregroundStyle(swiftUIColour(theme.secondaryText))
        .accessibilityLabel("Drag to move the navigation panel")
    }

    private var header: some View {
        HStack(spacing: 8) {
            // **A GRIP, NOT A HAMBURGER.** Marc, 2026-12-23: concept R
            // draws six dots here and I shipped `line.3.horizontal`, which
            // is the glyph for a menu. The difference is not decoration —
            // a hamburger promises a list of commands when pressed, and
            // this is a handle that promises the panel will move. It does
            // move: the drag below is what makes the promise true, and
            // the brief asked for it in the first sentence.
            grip
            Text("Navigate")
                .font(.system(size: CGFloat(TypeScale.size(.secondary)),
                      weight: .semibold))
            Spacer(minLength: 4)
            Text(count)
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
            deviceSwitch
            Button { minimised = true } label: {
                Image(systemName: "chevron.up").font(.system(size: CGFloat(TypeScale.size(.caption))))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Minimise the navigation panel")
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .gesture(moveHandle)
    }

    /// **CONCEPT R.** Two glyphs; the live one is tinted. The column head,
    /// the cells and the cell shape all follow it.
    private var deviceSwitch: some View {
        HStack(spacing: 2) {
            ForEach([PointingDevice.trackpad, .mouse], id: \.self) { d in
                Button { device = d } label: {
                    Image(systemName: glyph(for: d))
                        .font(.system(size: CGFloat(TypeScale.size(.caption))))
                        .frame(width: 27, height: 18)
                        .background(d == device
                                    ? swiftUIColour(theme.accent).opacity(0.22)
                                    : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 5))
                        .foregroundStyle(d == device ? swiftUIColour(theme.accent)
                                                     : swiftUIColour(theme.secondaryText))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show what a \(d.rawValue) does")
            }
        }
        .padding(2)
        .background(swiftUIColour(theme.chip), in: RoundedRectangle(cornerRadius: 7))
    }

    /// SF Symbols, not drawn paths: the app's other glyphs are symbols and a
    /// hand-drawn trackpad here would be a second icon vocabulary.
    private func glyph(for d: PointingDevice) -> String {
        switch d {
        case .trackpad: return "rectangle.and.hand.point.up.left"
        case .mouse: return "computermouse"
        case .keyboard: return "keyboard"
        }
    }

    private var count: String {
        let n = groups.reduce(0) { $0 + $1.rows.count }
        return "\(n) bindings"
    }

    private var columnHeads: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            Text("KEY").frame(minWidth: 48)
            Text(device == .mouse ? "MOUSE" : "TRACKPAD").frame(minWidth: 110)
        }
        .font(.system(size: CGFloat(TypeScale.size(.caption)),
                      weight: .semibold))
        .tracking(1.1)
        .foregroundStyle(swiftUIColour(theme.secondaryText))
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .padding(.vertical, 5)
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(groups, id: \.title) { group in
                groupHead(group)
                if !isShut(group) {
                    ForEach(group.rows, id: \.name) { row in
                        line(row)
                    }
                }
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 9)
        .padding(.bottom, 8)
    }

    /// The shut set, seeded from `openOnLoad` the first time it is asked
    /// for. `openOnLoad` decides the FIRST state only; after that this set
    /// is the whole record, the user shutting the opening group included.
    private var shutNow: Set<String> {
        shut ?? Set(groups.filter { !$0.openOnLoad }.map(\.title))
    }

    private func isShut(_ g: NavigationPanel.Group) -> Bool {
        shutNow.contains(g.title)
    }

    private func groupHead(_ g: NavigationPanel.Group) -> some View {
        Button {
            toggle(g)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isShut(g) ? "chevron.right" : "chevron.down")
                    .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              weight: .bold))
                Text(g.title.uppercased())
                    .font(.system(size: CGFloat(TypeScale.size(.caption)),
                      weight: .semibold))
                    .tracking(1.1)
                Text("\(g.rows.count)")
                    .font(.system(size: CGFloat(TypeScale.size(.caption))))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
                Spacer(minLength: 0)
            }
            .foregroundStyle(isShut(g) ? swiftUIColour(theme.secondaryText) : swiftUIColour(theme.accent))
            .padding(.top, 7)
            .padding(.bottom, 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(isShut(g) ? "Show" : "Hide") \(g.title)")
    }

    private func toggle(_ g: NavigationPanel.Group) {
        var next = shutNow
        if next.contains(g.title) { next.remove(g.title) }
        else { next.insert(g.title) }
        shut = next
    }

    /// **A ROW OPENS; IT DOES NOT FIRE.** Concept R, and the first version
    /// of this got it wrong in a way worth recording: a row was a button
    /// that ran its sentence immediately, so `Zoom` meant "zoom to whatever
    /// number the table happens to carry" and `Turn the figure` meant
    /// nothing at all, because it had no sentence and was simply disabled.
    /// Marc, 2026-12-23: "the interactive drop-downs and sliders on the
    /// MOVE THE VIEW menu items are missing".
    ///
    /// Opening shows the control that does the same job as the gesture —
    /// a slider where the action takes a number, the sentence alone where
    /// it does not. The panel teaches by showing what it is about to say.
    @ViewBuilder
    private func line(_ row: NavigationPanel.Row) -> some View {
        let opens = row.control != nil || row.sentence != nil
        VStack(alignment: .leading, spacing: 0) {
            Button {
                guard opens else { return }
                open = (open == row.name) ? nil : row.name
            } label: {
                HStack(spacing: 8) {
                    Text(row.name)
                        .font(.system(size: CGFloat(TypeScale.size(.caption))))
                        .foregroundStyle(swiftUIColour(theme.text))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    cell(row.keys, kind: .key)
                    cell(row.hand, kind: device == .mouse ? .mouse : .trackpad)
                    Image(systemName: open == row.name
                          ? "chevron.down" : "chevron.right")
                        .font(.system(size: CGFloat(TypeScale.size(.caption)),
                                      weight: .bold))
                        .foregroundStyle(swiftUIColour(
                            opens ? theme.secondaryText : theme.border))
                        .frame(width: 10)
                }
                .padding(.vertical, 3)
            }
            .buttonStyle(.plain)
            .disabled(!opens)
            .accessibilityLabel(label(row))

            if open == row.name { opened(row) }
        }
    }

    /// What a row opens onto: its slider, or the sentence it writes.
    @ViewBuilder
    private func opened(_ row: NavigationPanel.Row) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let c = row.control {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(c.label)
                        .font(.system(size: CGFloat(TypeScale.size(.caption))))
                        .foregroundStyle(swiftUIColour(theme.secondaryText))
                    Spacer(minLength: 0)
                    Text(c.readout(at: value(row, c)))
                        .font(.system(size: CGFloat(TypeScale.size(.caption)),
                                      weight: .semibold))
                        .foregroundStyle(swiftUIColour(theme.accent))
                        .monospacedDigit()
                }
                Slider(value: binding(row, c),
                       in: c.lowest...c.highest, step: c.step)
                    .controlSize(.mini)
                    .tint(swiftUIColour(theme.accent))
                    .accessibilityLabel("\(row.name), \(c.label)")
                // **THE SENTENCE, BEFORE IT IS SAID.** The whole argument
                // for a slider here is that it is a way of SAYING
                // something; showing the line it will write is what makes
                // that visible rather than claimed.
                said(c.sentence(at: value(row, c)))
            } else if let sentence = row.sentence {
                said(sentence)
            }
        }
        .padding(.leading, 2)
        .padding(.bottom, 7)
    }

    private func said(_ sentence: String) -> some View {
        Text(sentence)
            .font(.system(size: CGFloat(TypeScale.size(.caption)),
                          design: .monospaced))
            .foregroundStyle(swiftUIColour(theme.accent))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// **THE SLIDER RUNS THE SENTENCE, and that is the only way it reaches
    /// the figure.** No second path into the renderer: dragging writes a
    /// statement exactly as typing it would, so the margin records it and
    /// the script replays it. `CommandLayer` is the one mutation path and
    /// this does not become the exception.
    private func binding(_ row: NavigationPanel.Row,
                         _ c: NavigationPanel.Control) -> Binding<Double> {
        Binding(get: { value(row, c) },
                set: { v in
                    values[row.name] = v
                    onStatement(c.sentence(at: v))
                })
    }

    private func value(_ row: NavigationPanel.Row,
                       _ c: NavigationPanel.Control) -> Double {
        values[row.name] ?? c.start
    }

    private func label(_ row: NavigationPanel.Row) -> String {
        let said = [row.keys, row.hand].filter { !$0.isEmpty }
            .joined(separator: " ")
        return said.isEmpty ? row.name : "\(row.name), \(said)"
    }

    private enum CellKind { case key, trackpad, mouse }

    /// **THE SHAPE SAYS WHICH DEVICE, so a screenshot with the header
    /// cropped still reads correctly.** Square cap for the keyboard, rounded
    /// pill for a trackpad, dashed box for a mouse — and a dimmed dash where
    /// that half of the binding does not exist, which is as much a fact as a
    /// gesture is.
    @ViewBuilder
    private func cell(_ text: String, kind: CellKind) -> some View {
        let width: CGFloat = kind == .key ? 48 : 110
        if text.isEmpty {
            Text("\u{2014}")
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .foregroundStyle(swiftUIColour(theme.secondaryText).opacity(0.7))
                .frame(minWidth: width)
        } else {
            Text(text)
                .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              weight: kind == .key ? .semibold : .medium))
                .foregroundStyle(kind == .key ? swiftUIColour(theme.accent) : swiftUIColour(theme.text))
                .padding(.horizontal, kind == .key ? 5 : 6)
                .padding(.vertical, kind == .key ? 2 : 1)
                .frame(minWidth: width)
                .background(background(kind))
        }
    }

    @ViewBuilder
    private func background(_ kind: CellKind) -> some View {
        switch kind {
        case .key:
            RoundedRectangle(cornerRadius: 5).fill(swiftUIColour(theme.accent).opacity(0.14))
        case .trackpad:
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(swiftUIColour(theme.border), lineWidth: 1)
        case .mouse:
            RoundedRectangle(cornerRadius: 3)
                .strokeBorder(swiftUIColour(theme.border),
                              style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
        }
    }
}

/// What the rows measure, so the card can be as tall as they are.
/// `BottomStripHeightKey` is the same idea for the strip along the bottom.
struct NavigationPanelHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
