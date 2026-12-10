import SwiftUI
import GAWPData
import GAWPStyle

/// **THE LIGAND DRAWN, AND THE NUMBERS UNDER IT.**
///
/// Marc, 2026-12-02, with a card from his BoltzMaker showing a 2-D
/// depiction over `MW 488 · cLogP 3.3 · TPSA 107`, and, interrupting the
/// first attempt: *"not on white, transparent background to match glass"*.
///
/// **THAT INTERRUPTION DECIDED BUILD-VERSUS-FETCH.** RCSB publishes a ready
/// drawing of every dictionary entry, and every one is black strokes on an
/// opaque white rectangle — a white card punched through the margin's
/// glass. A fetched image also has no atoms in it, so nothing on it can be
/// clicked, which the contact table next door needs. So GAWP draws the
/// molecule from its connection table: `LigandDepiction` places it,
/// `PolarSurfaceArea` and `CrippenLogP` compute the numbers by the
/// published methods, and every stroke here takes its colour from the theme.
struct LigandCard: View {
    let component: ChemComponent
    let theme: Theme

    /// **WHICH ATOM WAS CLICKED, AND NOTHING ABOUT WHAT THAT MEANS.**
    ///
    /// Marc asked for the depiction to be clickable and chose what a click
    /// does: *"Both: select and highlight"*. Turning an atom into that
    /// needs the structure, the ligand's chain and number, and the
    /// interaction profile — none of which a drawing of a dictionary
    /// component has any business holding. So the card reports the atom's
    /// own name and `LigandClick` in `GAWPData` does the rest, where a
    /// test can read it without a window.
    var onPick: (String) -> Void = { _ in }

    /// **HOW TALL THE DRAWING MAY BE**, which the context decides.
    ///
    /// Marc: *"resize so it fits the panel"*. This was a hard 150,
    /// and the card measured 248×150 in the EXPANDED panel too, with
    /// several hundred points of it empty underneath.
    ///
    /// `placement` fits the content box with one scale and takes
    /// `min(sx, sy)`, so a height nobody chose for the molecule holds
    /// the whole drawing down. Measured in the 248 pt column, bond
    /// length in points: haem 146 → 235, a 1.61× gain, because it is
    /// nearly square; ATP 234 → 239 and 1N1 232 → 232, because both
    /// are wider than 248:150 and were already limited by the width.
    ///
    /// The collapsed margin still passes 150, so nothing in the
    /// column moves; the open panel passes what it has.
    var maxHeight: CGFloat = 150

    /// The width the card was last given. Nought until it has been
    /// laid out once, which is why `height(of:)` falls back.
    @State private var widthSeen: CGFloat = 0

    /// **AS TALL AS THE MOLECULE WANTS, WITHIN THE SPACE THERE IS.**
    ///
    /// A drawing shorter than `shortest` is smaller than the labels
    /// on it, which is the one way this can be worse than the fixed
    /// height it replaces.
    static let shortest: CGFloat = 120

    private func height(of drawn: LigandDepiction.Layout) -> CGFloat {
        guard widthSeen > 1 else { return min(maxHeight, 150) }
        let ideal = widthSeen / CGFloat(drawn.contentAspect)
            + CGFloat(Self.inset) * 2
        return min(maxHeight, max(Self.shortest, ideal))
    }

    /// Drawn once per component rather than per frame. The layout walks
    /// every ring and relaxes the result, and `body` runs on every draw.
    private var layout: LigandDepiction.Layout {
        LigandDepiction.place(component)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            let drawn = layout
            if let refusal = drawn.refusal {
                // R2: a refusal that names itself, not an empty frame.
                Text(refusal)
                    .font(.system(size: CGFloat(TypeScale.size(.caption))))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                depiction(drawn)
            }
            numbers
        }
    }

    /// **NO GROUND AT ALL.** Marc's instruction, and the reason the
    /// structure stays visible through the margin: the canvas draws bonds
    /// and labels and nothing else, so the glass behind it shows through
    /// exactly as it does for every other panel.
    private func depiction(_ drawn: LigandDepiction.Layout) -> some View {
        // **THE GESTURE AND THE DRAWING MUST AGREE ABOUT THE SIZE.**
        //
        // `Canvas` is handed its own size and the placement is derived
        // from it, so a click has to be mapped back through the SAME
        // placement or it hit-tests against a drawing that is not on
        // screen. A `GeometryReader` gives both the one size, which is
        // why the gesture lives out here rather than on the Canvas with
        // a size of its own guessing.
        GeometryReader { space in
            depictionCanvas(drawn)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onEnded { value in
                    pick(at: value.location, in: space.size, of: drawn)
                })
                .onAppear { publishPoints(drawn, in: space) }
                .onChange(of: space.frame(in: .global)) { _, _ in
                    publishPoints(drawn, in: space)
                }
        }
        // **THE DRAWING'S OWN SHAPE, UP TO WHAT THE CONTEXT ALLOWS.**
        //
        // Written first as `.aspectRatio(aspect, contentMode: .fit)`
        // with a `maxHeight`, which COLLAPSED THE CARD TO 40×22: a
        // `maxHeight` caps and does not propose, the enclosing VStack
        // proposes no height at all, and an aspect-ratio view with
        // `maxWidth: .infinity` and nothing to divide has no size to
        // pick. Measured, not reasoned about — the expanded panel
        // went 248×150 to 248×138, which is smaller, in the change
        // meant to make it bigger.
        //
        // So the height is arithmetic on a width that has been
        // measured. `widthSeen` is set from the same GeometryReader
        // the gesture reads; the column's width does not depend on
        // this height, so the extra layout pass settles rather than
        // oscillating.
        .frame(height: height(of: drawn))
        .frame(maxWidth: .infinity)
    }

    /// **BACK TO THE LAYOUT'S OWN COORDINATES BEFORE HIT-TESTING**, so
    /// the model never sees a view's coordinate system — the same rule
    /// the Ramachandran plot's click follows.
    private func pick(at location: CGPoint, in size: CGSize,
                      of drawn: LigandDepiction.Layout) {
        InteractionTest.ligandGestures += 1
        guard size.width > 0, size.height > 0 else { return }
        let place = drawn.placement(inWidth: Double(size.width),
                                    height: Double(size.height),
                                    inset: Self.inset)
        let u = place.unit(Double(location.x), Double(location.y))
        guard let p = LigandDepiction.hit(x: u.x, y: u.y, in: drawn),
              p.atom >= 0, p.atom < component.atoms.count else { return }
        InteractionTest.ligandHits += 1
        onPick(component.atoms[p.atom].id)
    }

    /// The label room the drawing leaves at the edges. A label is centred
    /// on its atom and `finish` leaves half a bond at the border, which is
    /// enough for one letter and not for `NH2` at the end of a chain.
    static let inset: Double = 16

    private func depictionCanvas(_ drawn: LigandDepiction.Layout) -> some View {
        Canvas { context, size in
            // **ONE SCALE FOR BOTH AXES**, which is the whole of a
            // skeletal drawing: every bond the same length, every ring a
            // regular polygon. This used to be `x * w` and `y * h` with w
            // and h the canvas's own 260 × 130, so ATP's horizontal bonds
            // were drawn exactly twice its vertical ones and its angles
            // were out by up to 35°. See `Layout.placement`, where the
            // arithmetic now lives so that a test can measure it.
            //
            // The inset carries the label room: a label is centred on its
            // atom and `finish` leaves half a bond at the edges, which is
            // enough for one letter and not for `NH2` at the end of a
            // chain that reaches the border.
            let place = drawn.placement(inWidth: Double(size.width),
                                        height: Double(size.height),
                                        inset: Self.inset)
            func point(_ x: Double, _ y: Double) -> CGPoint {
                let p = place.point(x, y)
                return CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))
            }
            var placed: [Int: LigandDepiction.Placed] = [:]
            for p in drawn.atoms { placed[p.atom] = p }

            // **BONDS FIRST, SHORTENED WHERE A LABEL SITS.** A stroke run
            // to the centre of a labelled atom crosses the letter, and a
            // depiction where the bonds run through the N and the O reads
            // as a drawing error before it reads as chemistry.
            for bond in drawn.bonds {
                guard let a = placed[bond.a], let b = placed[bond.b] else {
                    continue
                }
                let from = point(a.x, a.y), to = point(b.x, b.y)
                let dx = to.x - from.x, dy = to.y - from.y
                let length = max(0.001, (dx * dx + dy * dy).squareRoot())
                let ux = dx / length, uy = dy / length
                let gapA: CGFloat = a.label == nil ? 0 : 7
                let gapB: CGFloat = b.label == nil ? 0 : 7
                let p0 = CGPoint(x: from.x + ux * gapA, y: from.y + uy * gapA)
                let p1 = CGPoint(x: to.x - ux * gapB, y: to.y - uy * gapB)
                draw(context: context, from: p0, to: p1, bond: bond,
                     ux: ux, uy: uy)
            }

            // Then the labels, over the gaps left for them.
            for p in drawn.atoms {
                guard let label = p.label else { continue }
                let text = Text(label)
                    .font(.system(size: CGFloat(TypeScale.size(.caption)),
                                  weight: .medium))
                    .foregroundStyle(colour(forElement: p.elementZ))
                context.draw(text, at: point(p.x, p.y))
            }
        }
    }

    /// **THE ATOMS' POSITIONS, FOR `--ligandtest` TO CLICK ONE.**
    ///
    /// Published from the same `GeometryReader` the gesture reads, so the
    /// harness clicks where the drawing actually is rather than where the
    /// paddings say it should be.
    private func publishPoints(_ drawn: LigandDepiction.Layout,
                               in space: GeometryProxy) {
        guard space.size.width > 0, space.size.height > 0 else { return }
        let place = drawn.placement(inWidth: Double(space.size.width),
                                    height: Double(space.size.height),
                                    inset: Self.inset)
        let origin = space.frame(in: .global).origin
        var out: [(name: String, at: CGPoint)] = []
        for p in drawn.atoms where p.atom >= 0
                                  && p.atom < component.atoms.count {
            let q = place.point(p.x, p.y)
            out.append((component.atoms[p.atom].id,
                        CGPoint(x: origin.x + CGFloat(q.x),
                                y: origin.y + CGFloat(q.y))))
        }
        if abs(widthSeen - space.size.width) > 0.5 {
            widthSeen = space.size.width
        }
        InteractionTest.ligandPublishes += 1
        InteractionTest.ligandCardFrame = space.frame(in: .global)
        InteractionTest.ligandAtomPoints = out
    }

    /// One bond, with its order drawn as the lines a chemist expects.
    private func draw(context: GraphicsContext, from: CGPoint, to: CGPoint,
                      bond: LigandDepiction.Line, ux: CGFloat, uy: CGFloat) {
        let ink = swiftUIColour(theme.text)
        var line = Path()
        line.move(to: from)
        line.addLine(to: to)
        context.stroke(line, with: .color(ink),
                       style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        // **AROMATIC IS NOT A NUMBER.** The dictionary writes rings in
        // Kekulé form with a separate aromatic flag, so the orders that
        // arrive here are single, double and triple; an entry that states
        // `AROM` outright is drawn as one line, because a circle inside
        // every ring is a different convention from the one Marc's card
        // uses.
        let strokes: Int
        switch bond.order {
        case .double: strokes = 2
        case .triple: strokes = 3
        case .single, .aromatic: strokes = 1
        }
        guard strokes >= 2 else { return }
        // The second and third strokes run parallel, offset across the
        // bond. An aromatic ring written in Kekulé form draws as
        // alternating singles and doubles, which is what the dictionary
        // states and what a chemist draws by hand.
        let offset: CGFloat = strokes == 2 ? 2.4 : 2.8
        for sign in (strokes == 2 ? [1.0] : [1.0, -1.0]) {
            var parallel = Path()
            let nx = -uy * offset * CGFloat(sign)
            let ny = ux * offset * CGFloat(sign)
            parallel.move(to: CGPoint(x: from.x + nx, y: from.y + ny))
            parallel.addLine(to: CGPoint(x: to.x + nx, y: to.y + ny))
            context.stroke(parallel, with: .color(ink),
                           style: StrokeStyle(lineWidth: 1.0, lineCap: .round))
        }
    }

    /// **THE HOUSE ELEMENT COLOURS**, the same ones the figure uses, so a
    /// nitrogen is the same blue on the card as it is on the molecule.
    private func colour(forElement z: UInt8) -> Color {
        guard let rgb = ColourScheme.elementColour(Int(z)) else {
            // Carbon and hydrogen: CPK leaves them unremarkable on
            // purpose, so they take the panel's own ink.
            return swiftUIColour(theme.text)
        }
        return swiftUIColour(rgb)
    }

    /// **THE NUMBERS, EACH BY ITS PUBLISHED METHOD AND SAYING SO.**
    ///
    /// Marc's card reads `MW 488 · cLogP 3.3 · TPSA 107`. The TPSA figure
    /// is Ertl's classic, which counts nitrogen and oxygen only — PubChem
    /// publishes the variant that includes sulfur and phosphorus, and the
    /// two differ by 28.24 on dasatinib alone. Which one this is, is
    /// written on the card.
    private var numbers: some View {
        let weight = component.formula.flatMap {
            ChemicalFormula($0)?.molecularWeight
        }
        let tpsa = PolarSurfaceArea.of(component)
        let logP = CrippenLogP.of(component)
        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                if let weight {
                    Text(String(format: "MW %.1f", weight))
                }
                if let value = logP.value {
                    Text(String(format: "cLogP %.2f", value))
                }
                Text(String(format: "TPSA %.1f", tpsa.value))
                Spacer(minLength: 0)
            }
            .font(.system(size: CGFloat(TypeScale.size(.caption))))
            .monospacedDigit()
            .foregroundStyle(swiftUIColour(theme.text))

            // **WHAT THE NUMBERS ARE, so nobody compares them with the
            // wrong published figure.** This is one line and it is the
            // difference between a figure a reader can check and one they
            // have to trust.
            Text(caption(tpsa: tpsa, logP: logP))
                .font(.system(size: CGFloat(TypeScale.size(.caption)) - 1))
                .foregroundStyle(swiftUIColour(theme.secondaryText).opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func caption(tpsa: PolarSurfaceArea.Result,
                         logP: CrippenLogP.Result) -> String {
        // **THE METHOD LINE IS GONE FROM THIS PANEL.** Marc, 2026-12-09:
        // remove *"TPSA by Ertl..."* from the ligands panel. Where each
        // number comes from now lives in the help page, under Ligands —
        // `HelpContent.panels` — rather than under every card.
        //
        // **THE SECOND NUMBER IS NOT A CITATION AND STAYS.** TPSA has two
        // published variants that differ by 28.24 on dasatinib alone:
        // Ertl's counts nitrogen and oxygen, PubChem publishes the one
        // that includes sulfur and phosphorus. A reader comparing GAWP's
        // figure with PubChem's sees the other number here instead of
        // concluding one of the two is wrong.
        var parts: [String] = []
        if tpsa.includingSulfurAndPhosphorus != tpsa.value {
            parts.append(String(format: "TPSA %.1f with S and P",
                                tpsa.includingSulfurAndPhosphorus))
        }
        if logP.value != nil {
            parts.append("cLogP by Wildman-Crippen 1999")
        } else if !logP.untyped.isEmpty {
            parts.append("no cLogP: \(logP.untyped.count) atoms this "
                         + "implementation cannot type")
        }
        if !tpsa.unmatched.isEmpty {
            parts.append("\(tpsa.unmatched.count) atoms outside Ertl's table")
        }
        return parts.joined(separator: " · ")
    }
}
