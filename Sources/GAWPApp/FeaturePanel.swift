import SwiftUI
import GAWPData
import GAWPStyle

/// **SIX THINGS IN ONE PANEL, AND A WAY TO SAY WHICH.**
///
/// Marc, 2026-12-02: *"I want to add a new multi-feature glass panel to the
/// right margin, replacing the current command lists panel; use the same
/// format and spacing as the other panels on the margin. This will serve 6
/// main functions with navigation at the top to switch between them"* —
/// chat, Ramachandran, matrix, header, ligands, PLIP.
///
/// **THE TABS ARE DECLARED, NOT DRAWN AD HOC.** Each case says what it is
/// called, what it needs, and what it says when it does not have it. A tab
/// whose data is absent still appears and still explains itself, because a
/// tab that vanished when its source was missing would make the navigation
/// change shape under the reader's hand and would hide the difference
/// between "nothing found" and "never asked" — which is the same rule
/// `MarginView.panelHead` already follows for the panels beside it.
public enum FeatureTab: String, CaseIterable, Sendable, Identifiable {
    case chat, rama, matrix, header, ligand, plip

    public var id: String { rawValue }

    /// **SHORT ENOUGH FOR SIX ACROSS 256 POINTS.** Measured: the margin is
    /// 304 pt wide and loses 32 to its own padding, so a six-way control
    /// has about 42 pt a tab. "Ramachandran" does not fit and "R" says
    /// nothing, so each tab carries a symbol and the full word arrives as
    /// a tooltip and as the panel's own heading once it is open.
    public var label: String {
        switch self {
        case .chat: "chat"
        case .rama: "rama"
        case .matrix: "matrix"
        case .header: "header"
        case .ligand: "ligand"
        case .plip: "contacts"
        }
    }

    /// The SF Symbol on the tab control.
    public var symbol: String {
        switch self {
        case .chat: "bubble.left.and.text.bubble.right"
        case .rama: "chart.dots.scatter"
        case .matrix: "square.grid.3x3"
        case .header: "doc.text"
        case .ligand: "atom"
        case .plip: "point.3.connected.trianglepath.dotted"
        }
    }

    /// What the heading says when this tab is open, in full.
    public var title: String {
        switch self {
        case .chat: "chat"
        case .rama: "ramachandran"
        case .matrix: "matrix"
        case .header: "pdb header"
        case .ligand: "ligands"
        // **NOT "interactions", because that panel already exists.** The
        // margin's own interactions panel sits four inches below this
        // one, and a column holding two headings with the same word in it
        // reads as a repeat rather than as two views of one thing. This
        // is the table; that is the tally.
        case .plip: "contacts"
        }
    }

    /// **WHAT THIS TAB NEEDS, named so an empty one can say so.**
    ///
    /// R2: a blank tab and a tab for a structure with nothing in it look
    /// identical, and the first is a defect while the second is a fact.
    /// Every tab answers this, so no tab can be silently empty.
    public var requires: String {
        switch self {
        case .chat:
            "a loaded structure. Ask about its chains, residues, weight, "
                + "resolution, authors or ligands, or type a statement to "
                + "drive the figure."
        case .rama:
            "backbone phi and psi, which needs protein residues with their "
                + "N, CA and C atoms."
        case .matrix:
            "a PAE matrix from AlphaFold for a predicted model, or the "
                + "wwPDB validation report for a deposited one."
        case .header:
            "a deposited header. A file opened from disk without one has "
                + "nothing here to show."
        case .ligand:
            // **THIS USED TO SAY ADDITIVES "ARE NOT SHOWN", AND THEY
            // ARE.** `LigandChoice` demotes glycerol and the lipids
            // rather than hiding them, deliberately: some structures are
            // about cholesterol, and a card that refused to draw one
            // would be wrong in a way its reader cannot fix. So a
            // structure whose only het group is glycerol DOES show
            // glycerol — and a panel describing its own behaviour
            // inaccurately is the same defect as one reporting a number
            // inaccurately, in the place a reader is least able to check.
            "a ligand or cofactor. Waters are left out; crystallisation "
                + "additives are ranked last rather than hidden."
        case .plip:
            "a ligand, because these are the contacts between it and the "
                + "protein around it."
        }
    }
}

/// **THE PANEL, which owns only the choosing.**
///
/// Each tab's content is a view of data built and tested elsewhere —
/// `StructureFacts`, `RamachandranPlot`, `PredictedAlignedError`,
/// `ValidationReport`, `PDBHeader`, `LigandDepiction`,
/// `Interactions.Contact`. Nothing here computes anything, which is why
/// none of it needed a new test to be trustworthy: the numbers were
/// already gated before this file existed.
public struct FeaturePanel: View {
    public let theme: Theme
    @Binding public var tab: FeatureTab
    /// **EXPANDED, BECAUSE A QUARTER IS NOT ENOUGH FOR ALL SIX.**
    ///
    /// Marc asked for the same format and spacing as the panels beside it,
    /// and those are quarters of the column — about 180 pt tall once the
    /// heading and the tab control are taken out. A chat transcript and a
    /// header read fine in that. A Ramachandran plot, a ligand depiction
    /// and a contact table do not, so this follows the model panel's own
    /// precedent and takes the column when it is opened.
    @Binding public var expanded: Bool

    let content: (FeatureTab) -> AnyView

    public init(theme: Theme, tab: Binding<FeatureTab>,
                expanded: Binding<Bool>,
                @ViewBuilder content: @escaping (FeatureTab) -> AnyView) {
        self.theme = theme
        self._tab = tab
        self._expanded = expanded
        self.content = content
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            head
            tabs
            // **A TAB CANNOT BLEED INTO THE PANEL BELOW IT.**
            //
            // The Ramachandran caption wrapped to four lines in a
            // quarter-height panel and drew straight over the annotations
            // panel underneath, one panel's text on top of another's. A
            // `GeometryReader` does not clip its overflow, and neither
            // does a `VStack`; nothing in the column did, because until
            // this panel every row in it was a single line of text.
            content(tab)
                .frame(maxWidth: .infinity, alignment: .leading)
                // **THE SCROLLBARS LINE UP WITH THE PANELS BELOW.**
                //
                // Marc, 2026-12-03: *"align scroll bars in the right
                // margin panel"*. The annotations, interactions and model
                // panels each sit in an `entryWell`, which insets its
                // content by `Chrome.inner`; this one has no well, so its
                // scroll view ran to the column's edge and its scrollbar
                // stood about twelve points right of the other three.
                //
                // The inset is matched rather than the well adopted: the
                // multifunction panel is deliberately not a recessed box
                // — it is the column's head, not one of its rows — and
                // giving it one would change the thing he did not ask
                // about to fix the thing he did.
                .padding(.horizontal, Chrome.inner)
                .clipped()
        }
    }

    /// The same heading shape as every other panel in the margin, so this
    /// one does not announce itself as a different kind of thing.
    private var head: some View {
        HStack(spacing: 6) {
            Text(tab.title)
                .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              weight: .semibold))
                .foregroundStyle(swiftUIColour(theme.accent))
            Spacer(minLength: 0)
            Button {
                expanded.toggle()
            } label: {
                Image(systemName: expanded
                      ? "arrow.down.right.and.arrow.up.left"
                      : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: CGFloat(TypeScale.size(.caption)),
                                  weight: .semibold))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
            }
            .buttonStyle(.plain)
            .help(expanded ? "shrink this panel" : "give this panel the column")
        }
    }

    /// **SIX BUTTONS, NOT A `Picker`.** A segmented picker sizes to its
    /// widest label and six words do not fit 256 points; symbols do, and
    /// the word is in the heading above and in the tooltip.
    private var tabs: some View {
        HStack(spacing: 2) {
            ForEach(FeatureTab.allCases) { item in
                Button {
                    tab = item
                } label: {
                    Image(systemName: item.symbol)
                        .font(.system(size: CGFloat(TypeScale.size(.secondary)),
                                      weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .fill(item == tab
                                      ? swiftUIColour(theme.accent).opacity(0.18)
                                      : .clear))
                        .foregroundStyle(item == tab
                                         ? swiftUIColour(theme.accent)
                                         : swiftUIColour(theme.secondaryText))
                }
                .buttonStyle(.plain)
                .help(item.label)
                .accessibilityLabel(item.label)
            }
        }
    }
}

/// **WHAT A TAB SAYS WHEN IT HAS NOTHING.**
///
/// R2 made into a view: never a blank pane. The tab states what it needs,
/// in its own words, so a reader can tell an absent source from an empty
/// answer from a defect.
public struct FeatureEmpty: View {
    public let theme: Theme
    public let tab: FeatureTab

    public init(theme: Theme, tab: FeatureTab) {
        self.theme = theme
        self.tab = tab
    }

    public var body: some View {
        Text("needs \(tab.requires)")
            .font(.system(size: CGFloat(TypeScale.size(.caption))))
            .foregroundStyle(swiftUIColour(theme.secondaryText))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 2)
    }
}
