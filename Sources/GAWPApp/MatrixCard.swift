import SwiftUI
import GAWPData
import GAWPStyle

/// **TWO PLOTS, BECAUSE A PREDICTION AND A CRYSTAL ARE NOT JUDGED THE SAME
/// WAY.**
///
/// Marc, 2026-12-02, on the third margin tab: *"Aligned residue vs Scored
/// residue matrix plot from alphafold.com for modeled structures, for
/// experimental structures, this will display RSRZ vs residue"*.
///
/// A predicted model's uncertainty is PAIRWISE — how far one residue would
/// sit from its true position if the structure were aligned on another —
/// so it is a matrix. A crystal structure's is PER RESIDUE: how well each
/// one fits the density it was built into. Drawing either as the other
/// would be a category error dressed as a figure.
struct MatrixCard: View {
    let theme: Theme
    /// The predicted model's matrix, when this is one.
    let pae: PredictedAlignedError?
    /// The deposited model's validation report, when this is one.
    let validation: ValidationReport?
    /// **HOW THE STRUCTURE WAS DETERMINED, because it decides whether
    /// an empty trace is a defect or a fact.**
    ///
    /// RSRZ is a real-space R-factor Z-score: it measures how a residue
    /// fits the density a DIFFRACTION experiment produced. A cryo-EM
    /// entry's validation report carries none, so 6VXX — the spike
    /// trimer — drew an empty plot under "0 residues with an RSRZ", which
    /// is true and reads exactly like a tab that has failed.
    let method: String?
    /// **A CLICK TAKES THE RULER'S PATH.** `openFromPanel` runs sticks,
    /// selection and `look at`, so a click on the worst RSRZ residue goes
    /// there rather than lighting it somewhere off screen.
    let onOpen: ([String]) -> Void

    var body: some View {
        if let pae {
            paeView(pae)
        } else if let validation {
            rsrzView(validation)
        }
    }

    // MARK: - PAE

    /// **THE MATRIX, drawn the way AlphaFold draws it.**
    ///
    /// Dark is confident. The scale runs to the file's own stated maximum
    /// rather than to the worst value present, so two models of the same
    /// protein can be compared — a plot normalised to its own contents
    /// makes every structure look equally certain.
    private func paeView(_ m: PredictedAlignedError) -> some View {
        let scale = scale(m)
        return VStack(alignment: .leading, spacing: 3) {
            Canvas { context, size in
                let side = min(size.width, size.height)
                guard m.count > 0, side > 2 else { return }
                // One rectangle per residue pair would be a quarter of a
                // million draws for a 500-residue model. The matrix is
                // sampled at the resolution the view actually has.
                let cells = min(m.count, Int(side))
                let step = max(1, m.count / max(1, cells))
                // **CELLS THAT TILE EXACTLY.**
                //
                // The first version placed each cell at `index / step *
                // cell` and drew it half a point oversize to close the
                // gaps. At 142 residues across 250 points that is a cell
                // of 1.76 drawn 2.26 wide at fractional offsets, so
                // adjacent cells overlapped by varying amounts and the
                // matrix came out banded — a moiré pattern that reads as
                // structure in the data and is an artifact of the
                // drawing. Each cell's edges are now rounded to the same
                // positions its neighbours use, so they meet exactly.
                func edge(_ index: Int) -> CGFloat {
                    (CGFloat(min(index, m.count)) / CGFloat(m.count) * side)
                        .rounded()
                }
                var row = 0
                while row < m.count {
                    let y0 = edge(row), y1 = edge(row + step)
                    var column = 0
                    while column < m.count {
                        let x0 = edge(column), x1 = edge(column + step)
                        let value = m.value(aligned: row, scored: column) ?? 0
                        let rect = CGRect(x: x0, y: y0,
                                          width: max(1, x1 - x0),
                                          height: max(1, y1 - y0))
                        context.fill(Path(rect),
                                     with: .color(swiftUIColour(
                                        scale.colour(for: value))))
                        column += step
                    }
                    row += step
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: .infinity, alignment: .leading)

            scaleBar(m)

            Text("\(m.count) residues · aligned on the vertical, scored on "
                 + "the horizontal")
                .font(.system(size: CGFloat(TypeScale.size(.caption)) - 1))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// **THE SCALE THE PLOT IS ACTUALLY DRAWN ON**, rebound to the file's
    /// own stated maximum.
    ///
    /// `Ramps.PAE` has existed since the ramp library was written and this
    /// view never used it: it had a private `shade()` that faded one colour
    /// by opacity, so the matrix and `colour the protein by PAE` drew the
    /// same quantity two different ways and nothing connected them. That is
    /// this project's commonest defect — a thing built and not wired — and
    /// it survived here because the plot looked perfectly reasonable.
    ///
    /// The domain follows the file rather than the worst value present, so
    /// two models of the same protein stay comparable; a plot normalised to
    /// its own contents makes every structure look equally certain.
    private func scale(_ m: PredictedAlignedError) -> Ramp {
        Ramps.PAE.withDomain(min: 0, max: max(m.maximum, 0.001))
    }

    /// **THE ÅNGSTRÖM SCALE, the way the AlphaFold server draws it.**
    ///
    /// Marc, 2026-12-10: *"include an Ångström scale legend like they do at
    /// AlphaFold server"*. A continuous ramp with no key is §4 rule ②'s own
    /// complaint — "a property-coloured figure without a scale is
    /// uninterpretable" — and this plot had only a sentence saying "dark is
    /// confident", which stopped being true the moment the ramp did.
    ///
    /// The bar is drawn FROM the ramp, not painted to match it: the
    /// gradient samples `colour(for:)` across the domain, so a key that
    /// disagreed with the plot would have to be a bug in the ramp itself
    /// rather than in a second copy of its colours.
    @ViewBuilder private func scaleBar(_ m: PredictedAlignedError) -> some View {
        let ramp = scale(m)
        let top = max(m.maximum, 0.001)
        VStack(alignment: .leading, spacing: 2) {
            Text("Expected position error")
                .font(.system(size: CGFloat(TypeScale.size(.caption)) - 1))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
            Canvas { context, size in
                // One stripe per point: the bar is a few hundred points at
                // most, and sampling the ramp per stripe keeps it honest
                // for a non-linear ramp as well as this linear one.
                var x: CGFloat = 0
                while x < size.width {
                    let t = Float(x / max(size.width, 1))
                    let rect = CGRect(x: x, y: 0, width: 2,
                                      height: size.height)
                    context.fill(Path(rect), with: .color(swiftUIColour(
                        ramp.colour(for: t * top))))
                    x += 1
                }
            }
            .frame(height: 8)
            .clipShape(RoundedRectangle(cornerRadius: 2))
            HStack(spacing: 0) {
                ForEach(tickValues(top), id: \.self) { v in
                    Text(v == tickValues(top).last
                         ? String(format: "%.0f Å", v)
                         : String(format: "%.0f", v))
                        .font(.system(size: CGFloat(TypeScale.size(.caption))
                                            - 2))
                        .foregroundStyle(swiftUIColour(theme.secondaryText))
                        .frame(maxWidth: .infinity,
                               alignment: v == tickValues(top).first
                                   ? .leading
                                   : (v == tickValues(top).last ? .trailing
                                                                : .center))
                }
            }
        }
    }

    /// Five ticks across the file's range, ending exactly on the maximum so
    /// the last label is the number the domain actually stops at rather
    /// than a round number near it.
    private func tickValues(_ top: Float) -> [Double] {
        (0...4).map { Double(top) * Double($0) / 4 }
    }

    // MARK: - RSRZ

    /// **RSRZ AGAINST RESIDUE, with the wwPDB's own threshold drawn.**
    ///
    /// A residue above 2 is an outlier by the wwPDB's own count — the
    /// number on the entry's PDB page — so the line is drawn rather than
    /// left for a reader to judge by eye. **A RESIDUE WITH NO RSRZ IS NOT
    /// PLOTTED AT ZERO:** 108 of 1ATP's 462 have none, and putting them
    /// on the ideal line would be the most flattering possible lie about
    /// a structure's fit to its density.
    private func rsrzView(_ report: ValidationReport) -> some View {
        let trace = report.rsrzTrace
        if trace.isEmpty {
            return AnyView(noRSRZ(report))
        }
        return AnyView(rsrzPlot(report, trace: trace))
    }

    /// **R2: AN EMPTY PLOT AND A BROKEN ONE LOOK THE SAME.** So when
    /// there is nothing to plot, the tab says what it is and why, rather
    /// than drawing an axis over no data.
    private func noRSRZ(_ report: ValidationReport) -> some View {
        // **THE RULE IS DIFFRACTION, NOT A LIST OF METHODS.**
        //
        // The first version named electron microscopy, and an NMR entry
        // then fell through to a generic "the report carries none" that
        // did not say why — the same half-answer, one method along. RSRZ
        // is a real-space R-factor Z-score: it measures a residue's fit
        // to a density a DIFFRACTION experiment produced. X-ray and
        // neutron have one; cryo-EM and NMR do not, and neither will
        // whatever is next.
        let named = method ?? ""
        let diffraction = named.uppercased().contains("DIFFRACTION")
        let reason: String
        if named.isEmpty {
            reason = "\(report.residues.count) modelled residues, and the "
                   + "wwPDB report carries an RSRZ for none of them. That "
                   + "is the report's own content, not a failure to read it."
        } else if diffraction {
            // A diffraction entry with no RSRZ is unusual and worth
            // saying plainly rather than explaining away.
            reason = "\(report.residues.count) modelled residues, and no "
                   + "RSRZ for any of them, although this is a \(named) "
                   + "structure. That is the report's own content."
        } else {
            reason = "\(report.residues.count) modelled residues, and no "
                   + "RSRZ for any of them: this is a \(named) structure, "
                   + "and a real-space R-factor Z-score measures fit to a "
                   + "density from diffraction. The wwPDB report carries "
                   + "none for a method that produces no such density."
        }
        return Text(reason)
        .font(.system(size: CGFloat(TypeScale.size(.caption))))
        .foregroundStyle(swiftUIColour(theme.secondaryText))
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rsrzPlot(_ report: ValidationReport,
                          trace: [ValidationReport.Residue]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Canvas { context, size in
                guard !trace.isEmpty, size.width > 2, size.height > 2 else {
                    return
                }
                let values = trace.compactMap(\.rsrz)
                let low = min(-1, values.min() ?? -1)
                let high = max(ValidationReport.rsrzOutlier + 0.5,
                               values.max() ?? 3)
                func y(_ v: Float) -> CGFloat {
                    let t = (v - low) / max(0.001, high - low)
                    return size.height * (1 - CGFloat(t))
                }
                // The outlier threshold, first, so the points sit over it.
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y(ValidationReport.rsrzOutlier)))
                line.addLine(to: CGPoint(x: size.width,
                                         y: y(ValidationReport.rsrzOutlier)))
                context.stroke(
                    line,
                    with: .color(swiftUIColour(theme.secondaryText).opacity(0.5)),
                    style: StrokeStyle(lineWidth: 1, dash: [2, 2]))

                let step = size.width / CGFloat(max(1, trace.count))
                for (i, residue) in trace.enumerated() {
                    guard let value = residue.rsrz else { continue }
                    let x = CGFloat(i) * step
                    let outlier = value > ValidationReport.rsrzOutlier
                    let bar = CGRect(x: x,
                                     y: min(y(value), y(0)),
                                     width: max(0.8, step),
                                     height: abs(y(value) - y(0)))
                    context.fill(
                        Path(bar),
                        with: .color(outlier
                                     ? swiftUIColour(Palette.colour(
                                        hue: "red", step: .base) ?? theme.text)
                                     : swiftUIColour(theme.secondaryText)
                                        .opacity(0.65)))
                }
            }
            .frame(height: 110)
            .frame(maxWidth: .infinity)

            Text("\(trace.count) residues with an RSRZ · "
                 + "\(report.outlierCount) above 2, the wwPDB's own "
                 + "threshold · \(report.residues.count - trace.count) "
                 + "modelled residues have none and are not plotted")
                .font(.system(size: CGFloat(TypeScale.size(.caption)) - 1))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
                .fixedSize(horizontal: false, vertical: true)

            // **THE WORST FEW, NAMED AND CLICKABLE.** A trace shows that
            // something is wrong; it does not say which residue, and that
            // is the question a reader has next.
            ForEach(worst(trace), id: \.id) { row in
                Button { onOpen([row.phrase]) } label: {
                    HStack(spacing: 4) {
                        Text("\(row.name) \(row.number) \(row.chain)")
                            .foregroundStyle(swiftUIColour(theme.text))
                        Spacer(minLength: 0)
                        Text(String(format: "%.2f", row.value))
                            .monospacedDigit()
                            .foregroundStyle(swiftUIColour(theme.secondaryText))
                    }
                    .font(.system(size: CGFloat(TypeScale.size(.caption))))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("look at \(row.phrase)")
            }
        }
    }

    private struct WorstRow: Identifiable {
        let id: String
        let name: String
        let number: Int
        let chain: String
        let value: Float
        let phrase: String
    }

    private func worst(_ trace: [ValidationReport.Residue]) -> [WorstRow] {
        trace.sorted { ($0.rsrz ?? 0) > ($1.rsrz ?? 0) }
            .prefix(5)
            .map { r in
                WorstRow(
                    id: "\(r.chain)|\(r.number)",
                    name: r.name, number: r.number, chain: r.chain,
                    value: r.rsrz ?? 0,
                    phrase: r.chain.isEmpty
                        ? "residue \(r.number)"
                        : "residue \(r.number) of chain \(r.chain)")
            }
    }
}
