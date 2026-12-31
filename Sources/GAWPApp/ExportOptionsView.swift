// ExportOptionsView.swift — the four controls on the export panel.
//
// Marc, 2026-12-17: *"On the export figure popup, let's build out the
// options: pulldown for resolutions, pulldown for common layouts, radio
// buttons to show legend, and scale bar (off by default)."*
//
// **WHY APPKIT AND NOT SWIFTUI.** The export popup is `NSSavePanel`, which a
// sandboxed app needs because the entitlement covers only what the user picks
// there. Its `accessoryView` is an `NSView`; hosting SwiftUI inside one needs
// an `NSHostingView` whose intrinsic size the panel then has to be told
// about, and the panel is already modal on the main actor. Four controls in
// a stack view is less code than the bridge would be.
//
// **IT DECIDES NOTHING.** Every rule is `FigureOptions`' — the defaults, the
// resolutions offered, the pixel width, whether the chosen dpi is below what
// the layout requires. This view reads and writes that value and nothing
// else, which is what makes the behaviour checkable in a test bundle that
// cannot import an executable target.
#if canImport(AppKit)
import AppKit
import GAWPStyle

final class ExportOptionsView: NSView {

    /// What the panel will export with. Read after the panel returns `.OK`.
    private(set) var options: FigureOptions

    private let layoutPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let dpiPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let legendOn = NSButton(radioButtonWithTitle: "Show",
                                    target: nil, action: nil)
    private let legendOff = NSButton(radioButtonWithTitle: "Hide",
                                     target: nil, action: nil)
    private let barOn = NSButton(radioButtonWithTitle: "Show",
                                 target: nil, action: nil)
    private let barOff = NSButton(radioButtonWithTitle: "Hide",
                                  target: nil, action: nil)
    private let summary = NSTextField(labelWithString: "")

    init(options: FigureOptions) {
        self.options = options
        super.init(frame: NSRect(x: 0, y: 0, width: 420, height: 150))
        build()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    private func build() {
        for p in JournalPreset.allCases {
            layoutPopUp.addItem(withTitle: p.rawValue)
        }
        layoutPopUp.selectItem(withTitle: options.preset.rawValue)
        layoutPopUp.target = self
        layoutPopUp.action = #selector(changed)

        // **THE PRESET'S OWN MINIMUM IS AN ITEM, not an empty selection.**
        // A pulldown whose first entry is blank reads as a control that has
        // not been set; this one names what a blank would have meant, which
        // is also what every figure before today was written at.
        for d in FigureOptions.resolutions {
            dpiPopUp.addItem(withTitle: "\(d) dpi")
        }
        dpiPopUp.selectItem(withTitle: "\(options.effectiveDPI) dpi")
        dpiPopUp.target = self
        dpiPopUp.action = #selector(changed)

        for b in [legendOn, legendOff, barOn, barOff] {
            b.target = self
            b.action = #selector(changed)
        }
        (options.legend ? legendOn : legendOff).state = .on
        (options.scaleBar ? barOn : barOff).state = .on

        summary.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        summary.textColor = .secondaryLabelColor

        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Layout"), layoutPopUp],
            [NSTextField(labelWithString: "Resolution"), dpiPopUp],
            [NSTextField(labelWithString: "Legend"), row(legendOn, legendOff)],
            [NSTextField(labelWithString: "Scale bar"), row(barOn, barOff)],
            [NSGridCell.emptyContentView, summary],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 6
        grid.columnSpacing = 10
        grid.translatesAutoresizingMaskIntoConstraints = false
        addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            grid.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            grid.centerXAnchor.constraint(equalTo: centerXAnchor),
        ])
        refresh()
    }

    /// A radio pair reads as one control, so the two buttons share a row.
    /// AppKit groups radios by superview, which is why each pair needs its
    /// own: four radios in one stack would be one four-way choice.
    private func row(_ a: NSButton, _ b: NSButton) -> NSView {
        let stack = NSStackView(views: [a, b])
        stack.orientation = .horizontal
        stack.spacing = 12
        return stack
    }

    @objc private func changed() {
        options = FigureOptions(
            preset: JournalPreset(rawValue: layoutPopUp.titleOfSelectedItem
                                  ?? "") ?? options.preset,
            dpi: FigureOptions.resolutions.first {
                "\($0) dpi" == dpiPopUp.titleOfSelectedItem
            },
            legend: legendOn.state == .on,
            scaleBar: barOn.state == .on,
            // The panel has no field for a length, so the one the script
            // stated is carried across a change to anything else.
            scaleBarÅngströms: options.scaleBarÅngströms)
        refresh()
    }

    /// **WHAT THE FILE WILL ACTUALLY BE**, recomputed from the value rather
    /// than from the controls. The two pulldowns compose — millimetres times
    /// dots per inch — and a reader who has to do that division themselves
    /// is a reader who will get it wrong at a deadline.
    private func refresh() {
        var text = "\(Int(options.preset.widthMillimetres)) mm wide · "
            + "\(options.pixelWidth) px at \(options.effectiveDPI) dpi"
        // The script named its own size and no journal page. Until a
        // layout or a resolution is chosen here, that is what is written.
        if let px = options.pixels {
            summary.stringValue = "\(px.text) px — the size the script "
                + "names. Choose a layout to use a journal page instead."
            return
        }
        if options.isBelowPresetMinimum {
            // SAID, NOT REFUSED — the rule the legibility warning in the same
            // exporter already follows. The user asked for a figure and gets
            // one; what they also get is the sentence.
            text += "  ⚠︎ below \(options.preset.rawValue)'s "
                + "\(options.preset.minimumDPI) dpi minimum"
        }
        summary.stringValue = text
    }
}
#endif
