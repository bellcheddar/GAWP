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

    /// **THE ATOMS THAT TOUCH THE PROTEIN, AND WHAT THEY TOUCH.**
    ///
    /// Marc: *"highlight the atoms in contact with the protein using a
    /// subtle neon halo, label each halo with the protein residue it
    /// contacts"*. Worked out in `LigandContacts`, which a test can read
    /// without a window; this view only draws what it is given.
    var halos: [LigandContacts.Halo] = []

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
                .overlay { hoverTargets(drawn, in: space.size) }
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
                                    inset: drawInset)
        let u = place.unit(Double(location.x), Double(location.y))
        guard let p = LigandDepiction.hit(x: u.x, y: u.y, in: drawn),
              p.atom >= 0, p.atom < component.atoms.count else { return }
        pick(atomNamed: component.atoms[p.atom].id)
    }

    /// **ONE WAY OUT OF THIS VIEW, so the harness counts every route.**
    ///
    /// The halo overlay sits above the canvas and swallows the click that
    /// would otherwise reach the gesture below it. Routing both through
    /// here keeps `--ligandtest` honest: a click on a haloed atom is still
    /// a hit, and a counter that only the canvas path increments would
    /// make the overlay look like dead weight the first time anyone
    /// measured it.
    private func pick(atomNamed name: String) {
        InteractionTest.ligandHits += 1
        onPick(name)
    }

    /// The label room the drawing leaves at the edges. A label is centred
    /// on its atom and `finish` leaves half a bond at the border, which is
    /// enough for one letter and not for `NH2` at the end of a chain.
    static let inset: Double = 16

    /// **ROOM FOR THE LABELS, WHEN THERE ARE LABELS.**
    ///
    /// The border inset is label room for the molecule's OWN captions —
    /// `NH2` at the end of a chain. A residue label is three times as wide
    /// and sits further out, so with halos on, 16 pt left `PHE 327 E` and
    /// `GLY 55 E` sliced off at the card's edge. Measured on 1ATP: nine of
    /// eighteen labels touched a border.
    ///
    /// **AND THE LABELS ARE NOT DRAWN AT ALL IN THE CLOSED CARD.** At 150
    /// pt an inset wide enough for them leaves about 70 pt of molecule,
    /// which trades a readable drawing for captions too crowded to read.
    /// The halo still marks the atom there and the hover still names it.
    private var labelsFit: Bool { maxHeight >= 200 }

    private var drawInset: Double {
        guard !halos.isEmpty else { return Self.inset }
        return labelsFit ? 42 : 20
    }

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
                                        inset: drawInset)
            func point(_ x: Double, _ y: Double) -> CGPoint {
                let p = place.point(x, y)
                return CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))
            }
            var placed: [Int: LigandDepiction.Placed] = [:]
            for p in drawn.atoms { placed[p.atom] = p }

            // **THE HALOS GO UNDER THE BONDS**, which is what makes them
            // read as a glow behind the atom rather than a ring drawn on
            // top of the chemistry. Over the bonds they looked like
            // circled errors on a marked exam paper.
            drawHalos(context: context, drawn: drawn, size: size,
                      point: point)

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

    /// **A NEON RING, AND THE RESIDUE IT IS FOR.**
    ///
    /// *Subtle* was the instruction, and the first attempt was not: a
    /// solid 2 pt ring at full chroma turned a ligand with fourteen
    /// contacts into a chain of bullseyes and the molecule stopped being
    /// the subject of its own drawing. What reads as neon is a bright,
    /// saturated hue at LOW opacity laid down in three widening rings —
    /// the outer two are the glow, the inner one the edge. Total ink is
    /// well under one opaque ring.
    ///
    /// Cyan, because every element colour in a depiction is on the
    /// red–white–blue–yellow axis and a halo the colour of an oxygen
    /// would read as part of the molecule.
    private func drawHalos(context: GraphicsContext,
                           drawn: LigandDepiction.Layout,
                           size: CGSize,
                           point: (Double, Double) -> CGPoint) {
        guard !halos.isEmpty else { return }
        var byName: [String: LigandDepiction.Placed] = [:]
        for p in drawn.atoms where p.atom >= 0
                                  && p.atom < component.atoms.count {
            byName[component.atoms[p.atom].id] = p
        }
        // The drawing's own centre, so a label can be pushed AWAY from the
        // molecule instead of across it.
        var cx = 0.0, cy = 0.0
        for p in drawn.atoms { cx += p.x; cy += p.y }
        let n = Double(max(drawn.atoms.count, 1))
        let middle = point(cx / n, cy / n)

        let neon = swiftUIColour(Palette.colour(hue: "cyan", step: .base)
                                 ?? Palette.white)
        // **THE MOLECULE'S OWN CAPTIONS COUNT AS TAKEN.**
        //
        // The first pass only avoided other residue labels, so `ASP 184 E`
        // landed squarely on a phosphate's `OH` and `GLY 50 E` on another.
        // Avoiding a caption that is part of the chemistry matters more
        // than avoiding one that is part of the annotation: the `OH` is
        // what the reader came for.
        var taken: [CGRect] = drawn.atoms.compactMap { atom in
            guard let label = atom.label else { return nil }
            let at = point(atom.x, atom.y)
            let box = labelSize(label)
            return CGRect(x: at.x - box.width / 2, y: at.y - box.height / 2,
                          width: box.width, height: box.height)
        }
        var named: [(String, CGPoint)] = []
        for halo in halos {
            guard let p = byName[halo.atomName] else { continue }
            let at = point(p.x, p.y)
            for (radius, alpha) in [(11.0, 0.10), (8.0, 0.16), (5.5, 0.34)] {
                let r = CGFloat(radius)
                let box = CGRect(x: at.x - r, y: at.y - r,
                                 width: r * 2, height: r * 2)
                context.stroke(Path(ellipseIn: box),
                               with: .color(neon.opacity(alpha)),
                               lineWidth: radius > 9 ? 3 : 1.5)
            }

            // **A LABEL THAT COLLIDES IS DROPPED, NOT DRAWN ANYWAY.**
            //
            // ATP in 1ATP has 27 contacts over 18 atoms, and labelling
            // every one of them put eighteen captions across the molecule:
            // `ALA 70` over `LEU 173` over `THR 183`, `LYS 72` twice, and
            // the chemistry invisible underneath. A drawing where the
            // annotation hides the subject is worse than no annotation.
            //
            // So each label is tried outward from the drawing's centre and
            // at a few angles either side, and the first clear position
            // wins. One that has nowhere to go is left out: the halo still
            // marks the atom and the tooltip still names the residue, so
            // nothing is lost that a reader cannot get back by hovering.
            // `halos` arrives sorted nearest-contact-first, so when labels
            // compete the closest contact keeps its caption.
            guard labelsFit, !halo.label.isEmpty else { continue }
            let box = labelSize(halo.label)
            // The direction away from the drawing's centre. Only the ANGLE
            // is wanted — the distance out is `reach`, which depends on how
            // wide the label is — so there is no length to take here.
            let dx = at.x - middle.x, dy = at.y - middle.y
            let base = atan2(dy, dx)
            var placedAt: CGPoint?
            for turn in [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6] {
                let angle = base + turn
                let reach = 15 + box.width / 2
                let spot = CGPoint(x: at.x + CGFloat(cos(angle)) * reach,
                                   y: at.y + CGFloat(sin(angle)) * reach)
                let rect = CGRect(x: spot.x - box.width / 2,
                                  y: spot.y - box.height / 2,
                                  width: box.width, height: box.height)
                // **CLIPPED IS WORSE THAN ABSENT.** A caption half
                // outside the card reads as a rendering fault; a missing
                // one reads as nothing at all, and the tooltip still has it.
                guard CGRect(origin: .zero, size: size).contains(rect) else {
                    continue
                }
                let clash = taken.contains { $0.intersects(rect) }
                // A second caption for a residue already named nearby is
                // noise: LYS 72 reaches two phosphate oxygens and wants
                // the label twice.
                let repeated = named.contains { name, where_ in
                    name == halo.label
                        && abs(where_.x - spot.x) < 90
                        && abs(where_.y - spot.y) < 90
                }
                if !clash && !repeated {
                    taken.append(rect.insetBy(dx: -1, dy: -1))
                    named.append((halo.label, spot))
                    placedAt = spot
                    break
                }
                if repeated { break }
            }
            guard let out = placedAt else { continue }
            context.draw(
                Text(halo.label)
                    .font(.system(size: CGFloat(TypeScale.size(.caption)) - 3,
                                  weight: .medium))
                    .foregroundStyle(neon.opacity(0.85)),
                at: out)
        }
    }

    /// **THE LABEL'S FOOTPRINT, ESTIMATED.** A `GraphicsContext` can
    /// resolve text and measure it exactly, and the estimate is within a
    /// point or two for the only alphabet these labels use: three capitals,
    /// a space, a number, maybe a chain letter. Being slightly generous is
    /// the safe direction — it drops a borderline label rather than
    /// drawing one that overlaps.
    private func labelSize(_ label: String) -> CGSize {
        let size = CGFloat(TypeScale.size(.caption)) - 3
        return CGSize(width: CGFloat(label.count) * size * 0.62 + 2,
                      height: size + 2)
    }

    /// **THE HOVER, WHICH A `Canvas` CANNOT DO.**
    ///
    /// A canvas draws; it has no subviews to attach `.help` to, and the
    /// tooltip Marc asked for — *"a hover over/tooltip with more details on
    /// the interaction including type and distance"* — is a per-atom thing.
    /// So the glow is drawn and the hover target is a clear circle laid
    /// over it, positioned through the SAME placement, which is the rule
    /// the click already follows.
    @ViewBuilder private func hoverTargets(_ drawn: LigandDepiction.Layout,
                                           in size: CGSize) -> some View {
        if !halos.isEmpty, size.width > 0, size.height > 0 {
            let place = drawn.placement(inWidth: Double(size.width),
                                        height: Double(size.height),
                                        inset: drawInset)
            var spots: [String: CGPoint] = [:]
            let _ = drawn.atoms.forEach { p in
                guard p.atom >= 0, p.atom < component.atoms.count else {
                    return
                }
                let q = place.point(p.x, p.y)
                spots[component.atoms[p.atom].id] =
                    CGPoint(x: CGFloat(q.x), y: CGFloat(q.y))
            }
            ZStack(alignment: .topLeading) {
                ForEach(halos) { halo in
                    if let at = spots[halo.atomName] {
                        Circle()
                            .fill(Color.white.opacity(0.001))
                            .frame(width: 22, height: 22)
                            .position(at)
                            // A click here still selects the atom: the
                            // overlay covers the gesture underneath it.
                            .onTapGesture { pick(atomNamed: halo.atomName) }
                            .help(halo.tooltip)
                    }
                }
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
                                    inset: drawInset)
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
        // **THE METHOD LINES ARE GONE FROM THIS PANEL.** Marc, 2026-12-09:
        // remove *"TPSA by Ertl..."*; 2026-12-10: remove *"cLogP by..."*
        // too. Where each number comes from now lives in the help page,
        // under Ligands — `HelpContent.panels` — rather than under every
        // card. The citation is not lost, it has one home instead of two,
        // and `FeaturePanelTests` checks the help still carries it.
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
        // **A REFUSAL IS NOT A CITATION.** Only the attribution goes; the
        // line below stays, because "no cLogP" with no reason beside it is
        // the blank-where-a-number-should-be that R2 exists to prevent.
        if logP.value == nil, !logP.untyped.isEmpty {
            parts.append("no cLogP: \(logP.untyped.count) atoms this "
                         + "implementation cannot type")
        }
        if !tpsa.unmatched.isEmpty {
            parts.append("\(tpsa.unmatched.count) atoms outside Ertl's table")
        }
        return parts.joined(separator: " · ")
    }
}
