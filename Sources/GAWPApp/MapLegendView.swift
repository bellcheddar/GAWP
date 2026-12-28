// MapLegendView.swift — the key a density map gets, and the controls on it.
//
// Marc, 2026-12-28: *"On loading density, let[']s add an interactive legend
// with colors to denote map types, toggles them on/off and drop down
// sliders to change sigma, radius and any other obvious settings"*.
//
// **THE MODEL IS IN `GAWPStyle`, and so is every sentence this draws.**
// See `MapLegend`: the rows, the hues and the sliders' ranges and templates
// are there because `GAWPApp` has no test bundle, and a slider that emits a
// phrase the grammar refuses fails only when somebody drags it.
//
// **EVERY CONTROL WRITES A SENTENCE**, through `onStatement` — the one path
// the command bar, the menus and the structure key already use. A figure
// built by dragging the σ slider is therefore reproducible by reading the
// script, which is the promise §1 rests on, and the map gets no private
// route into the renderer.

import SwiftUI
import GAWPStyle

struct MapLegendOverlay: View {
    let legend: MapLegend
    let theme: Theme
    var run: (String) -> Void
    /// **FALSE WHEN IT IS A TAB OF THE ONE KEY.** Marc, 2026-12-28: *"I
    /// want only a single legend panel and not 2, add a toggle to switch
    /// between density legend and current coloring mode legend"*. The box
    /// and the title then belong to `ViewportKeysOverlay`, and drawing
    /// them here as well would be a panel inside a panel with the word
    /// `density` above a tab already reading `density`.
    var standalone = true

    /// **SHUT UNTIL ASKED FOR.** The key itself is the thing a reader
    /// needs — which map, at what level, in what colour — and three
    /// sliders under it on every density figure is the furniture §2
    /// refuses. The disclosure is the same shape the navigation panel's
    /// rows use, for the same reason.
    @State private var open = false

    /// Where each slider has been dragged to, keyed by the ROW's title
    /// and the control's label.
    ///
    /// **KEYED BY THE MAP TYPE, so switching maps re-seeds.** 1 σ is the
    /// convention for 2mFo−DFc and a screen of noise on a difference map;
    /// a handle that kept its position across the switch would hand the
    /// user the wrong contour and say nothing. A key that changes means
    /// `value(_:)` falls back to `c.start`, which `MapLegend` takes from
    /// the scene.
    @State private var values: [String: Double] = [:]

    private var unit: CGFloat { CGFloat(IconMetrics.gridUnit) }

    /// The map type the sliders belong to: the one that is on.
    private var liveTitle: String {
        legend.kinds.first(where: \.shown)?.title ?? "—"
    }

    private func key(_ c: NavigationPanel.Control) -> String {
        "\(liveTitle)·\(c.label)"
    }

    private func value(_ c: NavigationPanel.Control) -> Double {
        values[key(c)] ?? c.start
    }

    private func said(_ c: NavigationPanel.Control, at v: Double) -> String {
        c.sentence(at: v, basis: nil) ?? ""
    }

    private func binding(_ c: NavigationPanel.Control) -> Binding<Double> {
        Binding(get: { value(c) },
                set: { v in
                    values[key(c)] = v
                    let line = said(c, at: v)
                    if !line.isEmpty { run(line) }
                })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: unit / 2) {
            if standalone {
                Text(MapLegend.tabTitle)
                    .font(.system(size: CGFloat(TypeScale.size(.secondary)),
                                  weight: .semibold))
                    .foregroundStyle(swiftUIColour(theme.text))
            }
            ForEach(legend.kinds, id: \.title) { kind in
                row(kind)
            }
            disclosure
            if open {
                ForEach(legend.controls, id: \.label) { c in
                    slider(c)
                }
                Text(legend.note)
                    .font(.system(size: CGFloat(TypeScale.size(.secondary))))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: unit * 30, alignment: .leading)
            }
        }
        .keyBox(unit: unit, theme: theme, on: standalone)
        .background(GeometryReader { geo in
            Color.clear
                .onAppear { InteractionTest.mapLegendRect
                    = geo.frame(in: .global) }
                .onChange(of: geo.frame(in: .global)) { _, f in
                    InteractionTest.mapLegendRect = f
                }
        })
        .onAppear { publish() }
        .onChange(of: legend) { _, _ in publish() }
    }

    /// **WHAT THE HARNESS PRESSES.** A native row in a SwiftUI overlay
    /// cannot be clicked by a posted event with any reliability — the
    /// viewport's own high-priority gesture eats it, which is the defect
    /// `--legendtest` measured as *0 taps arriving*. So the rows publish
    /// the closures they run, exactly as the ruler label's pull-down
    /// does, and the check runs them.
    private func publish() {
        InteractionTest.mapLegendRows = legend.kinds.map { k in
            InteractionTest.MapLegendRow(
                title: k.title, shown: k.shown,
                swatches: k.lobes.map(\.label),
                act: { run(k.shown ? k.hide : k.show) })
        }
        InteractionTest.mapLegendControls = legend.controls.map { c in
            InteractionTest.MapLegendControl(
                label: c.label,
                lowest: c.lowest, highest: c.highest,
                at: value(c),
                sentence: { said(c, at: $0) },
                act: { run(said(c, at: $0)) })
        }
    }

    private func row(_ kind: MapLegend.Kind) -> some View {
        // **FIXED COLUMNS, NOT A `Spacer`.** The first build pushed the
        // eye to the trailing edge with `Spacer(minLength:)`, which makes
        // the HStack greedy — and a greedy row inside a `maxWidth:
        // .infinity` overlay made the whole key a band across the
        // viewport, photographed on 1ATP before anything else was looked
        // at. Two fixed columns put the eyes under each other and let the
        // box hug its content, which is what a key in a corner must do.
        HStack(spacing: unit / 2) {
            // Both lobes of a difference map, so the row carries its own
            // colours rather than a single swatch standing for two.
            HStack(spacing: 2) {
                ForEach(kind.lobes, id: \.label) { lobe in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(swiftUIColour(lobe.colour))
                        .frame(width: unit, height: unit)
                        .opacity(kind.shown ? 1 : 0.35)
                        .help(lobe.meaning)
                }
            }
            .frame(width: unit * 2.5, alignment: .leading)
            Text(kind.title)
                .font(.system(size: CGFloat(TypeScale.size(.secondary))))
                .foregroundStyle(swiftUIColour(theme.text))
                .opacity(kind.shown ? 1 : 0.55)
                .fixedSize()
                .frame(width: unit * 9, alignment: .leading)
            Text(kind.lobes.map(\.label).joined(separator: " · "))
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
                .monospacedDigit()
                .fixedSize()
                .frame(width: unit * 9, alignment: .leading)
            // **THE EYE SAYS WHAT THE FIGURE IS, not what was clicked.**
            // `shown` comes from `CommandLayer.mapKind` and `mapShown`,
            // so hiding the map from the command bar turns this icon
            // round with it. The structure key's eye is read the same way
            // and for the same reason.
            Button { run(kind.shown ? kind.hide : kind.show) } label: {
                Image(systemName: kind.shown ? "eye" : "eye.slash")
            }
            .buttonStyle(.plain)
            .help(kind.shown ? kind.hide : kind.show)
        }
    }

    private var disclosure: some View {
        Button { open.toggle() } label: {
            HStack(spacing: unit / 4) {
                Image(systemName: open ? "chevron.down" : "chevron.right")
                Text("settings")
            }
            .font(.system(size: CGFloat(TypeScale.size(.caption))))
            .foregroundStyle(swiftUIColour(theme.accent))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(open ? "hide the map's sliders" : "sigma, carve and sharpening")
    }

    private func slider(_ c: NavigationPanel.Control) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: unit / 2) {
                Text(c.label)
                    .font(.system(size: CGFloat(TypeScale.size(.caption))))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
                Spacer(minLength: 0)
                Text(c.readout(at: value(c)))
                    .font(.system(size: CGFloat(TypeScale.size(.caption)),
                                  weight: .semibold))
                    .foregroundStyle(swiftUIColour(theme.accent))
                    .monospacedDigit()
            }
            Slider(value: binding(c), in: c.lowest...c.highest, step: c.step)
                .controlSize(.mini)
                .tint(swiftUIColour(theme.accent))
                .accessibilityLabel("density, \(c.label)")
            // **THE SENTENCE, BEFORE IT IS SAID.** The argument for a
            // slider here is that it is a way of SAYING something;
            // showing the line it writes is what makes that visible
            // rather than claimed. The navigation panel does the same.
            Text(said(c, at: value(c)))
                .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              design: .monospaced))
                .foregroundStyle(swiftUIColour(theme.accent))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: unit * 28, alignment: .leading)
    }
}

/// **ONE PANEL IN THE CORNER, WITH A SWITCH ACROSS THE TOP.**
///
/// Marc, 2026-12-28: *"I want only a single legend panel and not 2, add a
/// toggle to switch between density legend and current coloring mode
/// legend"*.
///
/// Two stacked keys were what the density key's first build left behind,
/// and on a kinase that is nineteen KLIFS motifs with a density key sitting
/// on top of them — §4 rule ② asks for a key BY its figure, not for two
/// boxes competing for the same corner. So the keys became tabs of one box,
/// and the tab labels are the keys' own titles rather than invented words.
///
/// **THE SWITCH IS DRAWN ONLY WHEN THERE IS SOMETHING TO SWITCH TO.** A
/// figure with no map shows the colour key with no chrome above it, exactly
/// as it did before any of this; a tab strip with one tab is furniture.
struct ViewportKeysOverlay: View {
    enum Tab: Hashable { case colour, density }

    let colour: Legend?
    let map: MapLegend?
    let theme: Theme
    var run: (String) -> Void
    var describe: (String) -> String?
    var hidden: (String) -> Bool
    var selected: String?

    /// **NIL MEANS "WHATEVER WAS ASKED FOR LAST".**
    ///
    /// Reset when a map arrives, so `show the map` brings its own key
    /// forward without a second click — the density is what the sentence
    /// just asked for. A deliberate tap then sticks until the figure
    /// changes under it.
    @State private var chosen: Tab?

    private var unit: CGFloat { CGFloat(IconMetrics.gridUnit) }

    private var offered: [Tab] {
        (colour == nil ? [] : [Tab.colour]) + (map == nil ? [] : [.density])
    }

    private var live: Tab? {
        guard !offered.isEmpty else { return nil }
        if let chosen, offered.contains(chosen) { return chosen }
        // The density, when there is one: it is the newer answer, and the
        // colour key is one tap away.
        return offered.contains(.density) ? .density : offered.first
    }

    private func title(_ t: Tab) -> String {
        switch t {
        case .colour: return colour?.title ?? "colours"
        case .density: return MapLegend.tabTitle
        }
    }

    var body: some View {
        Group {
            if let live {
                VStack(alignment: .leading, spacing: unit / 2) {
                    if offered.count > 1 { switcher(live) }
                    switch live {
                    case .colour:
                        if let colour {
                            ViewportLegendOverlay(
                                legend: colour, theme: theme, run: run,
                                describe: describe, hidden: hidden,
                                selected: selected,
                                standalone: false,
                                showsTitle: offered.count == 1)
                        }
                    case .density:
                        if let map {
                            MapLegendOverlay(legend: map, theme: theme,
                                             run: run,
                                             standalone: false)
                        }
                    }
                }
                .padding(unit)
                .background(
                    RoundedRectangle(cornerRadius: unit / 2)
                        .fill(swiftUIColour(theme.chromeGround)
                                .opacity(0.9)))
                .padding(unit * 1.5)
            }
        }
        // **THE TABS THAT ARE NOT LIVE PUBLISH NOTHING.**
        //
        // Both keys fill `InteractionTest` as they draw, and a tab that is
        // not on screen is not drawn — so without this the harness reads
        // the rows of whichever key was shown last and presses a control
        // nobody can see. The same trap `legendPhrasesInView` was given a
        // `.onChange` for when one legend replaced another.
        .onChange(of: live) { _, t in forget(except: t); publishTabs(t) }
        .onAppear { forget(except: live); publishTabs(live) }
        // **PUBLISHED HERE, NOT IN THE STRIP.** The strip is drawn only
        // when there is more than one tab, so its own `onChange` never
        // fires on the transition that matters — `hide the map` dropping
        // the figure to one key. `keyTabs` then still listed `density`
        // for a density that was gone, which is the instrument outliving
        // its subject again, and the check caught it.
        .onChange(of: offered) { _, _ in publishTabs(live) }
        .onChange(of: map == nil) { _, gone in
            // A map that has just arrived brings its key forward.
            if !gone { chosen = nil }
        }
    }

    private func forget(except t: Tab?) {
        if t != .colour {
            InteractionTest.legendPhrasesInView = []
        }
        if t != .density {
            InteractionTest.mapLegendRows = []
            InteractionTest.mapLegendControls = []
            InteractionTest.mapLegendRect = .zero
        }
    }

    /// Two words and an underline, not a `Picker`: a segmented control in
    /// the viewport's corner is AppKit-backed, and `ImageRenderer` draws
    /// one as the yellow placeholder that `OverlayLineView.menu` documents
    /// — in the chrome renders and the App Store screenshots.
    private func switcher(_ live: Tab) -> some View {
        HStack(spacing: unit) {
            ForEach(offered, id: \.self) { t in
                Button {
                    chosen = t
                    InteractionTest.keyTabTaps += 1
                    InteractionTest.lastKeyTab = title(t)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(t))
                            .font(.system(
                                size: CGFloat(TypeScale.size(.secondary)),
                                weight: t == live ? .semibold : .regular))
                            .foregroundStyle(swiftUIColour(
                                t == live ? theme.text
                                          : theme.secondaryText))
                        Rectangle()
                            .fill(swiftUIColour(theme.accent))
                            .frame(height: 1.5)
                            .opacity(t == live ? 1 : 0)
                    }
                    .fixedSize()
                }
                .buttonStyle(.plain)
                .help(t == .density
                      ? "the density key: contour levels and their colours"
                      : "the colour key: what each colour in the figure is")
            }
        }
        .background(GeometryReader { geo in
            Color.clear
                .onAppear { InteractionTest.keyTabStrip
                    = geo.frame(in: .global) }
                .onChange(of: geo.frame(in: .global)) { _, f in
                    InteractionTest.keyTabStrip = f
                }
        })
    }

    private func publishTabs(_ live: Tab?) {
        InteractionTest.keyTabs = offered.map { t in
            InteractionTest.KeyTab(title: title(t), live: t == live,
                                   act: { chosen = t })
        }
    }
}

/// The box every key in the viewport's corner sits in — one shape, so the
/// density tab and the colour tab cannot drift apart, and so a key drawn
/// as a TAB can leave the box to the panel that holds it.
extension View {
    @ViewBuilder
    func keyBox(unit: CGFloat, theme: Theme, on: Bool) -> some View {
        if on {
            self
                .padding(unit)
                .background(
                    RoundedRectangle(cornerRadius: unit / 2)
                        .fill(swiftUIColour(theme.chromeGround)
                                .opacity(0.9)))
                .padding(unit * 1.5)
        } else {
            self
        }
    }
}
