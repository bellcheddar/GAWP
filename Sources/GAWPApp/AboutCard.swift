import SwiftUI
import GAWPData
import GAWPStyle

/// **ABOUT, WITH SOMEWHERE TO GO FROM IT.**
///
/// Marc, 2026-12-09: *"Add gawp.mdeller.com, mdeller.com, github, and
/// marcdeller.com to the about popup; also include marc@marcdeller.com"*.
///
/// **WHY NOT THE STANDARD PANEL.** macOS's own About box shows the name,
/// the version and a copyright line, and takes extra content only as a
/// `Credits.rtf` or `Credits.html` resource — a second document, in a
/// second format, saying things the app already knows. The links are the
/// point of this box, so it is a view like every other view here, reading
/// the one list of them that already exists.
///
/// **THE LIST IS `SplashDoors.links`, NOT A COPY.** The splash foot shows
/// the same five and the address; a second list would be the kind of
/// duplicate that disagrees the first time one of them moves. §2 removes
/// exactly this, and `SplashLinkTests` checks the one list.
///
/// **A LINK IS NOT EGRESS.** Clicking one hands the URL to the browser,
/// which is the user leaving GAWP rather than GAWP reaching out: no
/// request is made from this process, and the egress ledger has nothing to
/// record. That is why they are shown with the network off as well — an
/// address a reader cannot read is not a privacy gain.
struct AboutCard: View {
    let theme: Theme
    let onClose: () -> Void

    private var unit: CGFloat { CGFloat(IconMetrics.gridUnit) }

    var body: some View {
        VStack(alignment: .leading, spacing: unit * 2) {
            HStack(alignment: .firstTextBaseline, spacing: unit * 2) {
                Text("GAWP")
                    .font(.system(size: CGFloat(TypeScale.size(.display)),
                                  weight: .semibold))
                    .foregroundStyle(swiftUIColour(theme.text))
                // **THE RUNNING BUNDLE'S VERSION, or nothing.** Not a
                // constant in the source: a number typed here is the one
                // that is wrong after a release nobody re-read.
                if !SplashDoors.version.isEmpty {
                    Text(SplashDoors.version)
                        .font(.system(size: CGFloat(TypeScale.size(.body)),
                                      design: .monospaced))
                        .foregroundStyle(swiftUIColour(theme.secondaryText))
                }
                Spacer(minLength: unit * 4)
                Button(action: onClose) {
                    Text("Done")
                        .font(.system(size: CGFloat(TypeScale.size(.body))))
                }
                .buttonStyle(.plain)
                .foregroundStyle(swiftUIColour(theme.accent))
                .keyboardShortcut(.cancelAction)
            }
            Text("Figures from structures, by sentences you can read. "
                 + "The script is the figure.")
                .font(.system(size: CGFloat(TypeScale.size(.body))))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
                .fixedSize(horizontal: false, vertical: true)
            Divider().overlay(swiftUIColour(theme.border))
            VStack(alignment: .leading, spacing: unit) {
                ForEach(SplashDoors.links, id: \.title) { link in
                    if let url = URL(string: link.url) {
                        Link(link.title, destination: url)
                            .font(.system(
                                size: CGFloat(TypeScale.size(.body)),
                                design: .monospaced))
                            .foregroundStyle(swiftUIColour(theme.accent))
                    } else {
                        // **SAID, NOT DROPPED.** R2: a link this box
                        // cannot make is a bug in the list, and a reader
                        // who sees the address can still type it.
                        Text(link.title)
                            .font(.system(
                                size: CGFloat(TypeScale.size(.body)),
                                design: .monospaced))
                            .foregroundStyle(
                                swiftUIColour(theme.secondaryText))
                    }
                }
            }
            Divider().overlay(swiftUIColour(theme.border))
            // **WHAT IS INSIDE THAT IS NOT GAWP'S.** One vendored library,
            // named with its version and its licence, because a reader who
            // ships a figure made here may need to say what made it.
            Text("RDKit \(SMILES.engineVersion), vendored and signed inside "
                 + "this app, for reading SMILES and laying a molecule out. "
                 + "BSD 3-clause, with Boost 1.0; both licences ship with "
                 + "it. Everything else here is GAWP's own.")
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(unit * 4)
        .frame(maxWidth: unit * 72, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: unit * 2)
            .fill(swiftUIColour(theme.chromeGround)))
        // **NO SHADOW.** §7.1's tell 2 — "grey gradient panel headers with
        // 1px bevels" — and `AppSurfaceTests` bans `shadow(` across the
        // whole app. The border and the ground are what separate this card
        // from the figure behind it; a drop shadow would be the one piece
        // of chrome in the app pretending to be a physical object.
        .overlay(RoundedRectangle(cornerRadius: unit * 2)
            .strokeBorder(swiftUIColour(theme.border)))
        .padding(unit * 6)
    }
}
