import Foundation
import simd

/// **A LIGAND DRAWN FLAT, from its connection table.**
///
/// Marc, 2026-12-02, with a card from his BoltzMaker: a skeletal depiction
/// with `MW · cLogP · TPSA` under it. And, mid-turn: *"not on white,
/// transparent background to match glass"* — which is also why this draws
/// the molecule rather than fetching a picture of it. RCSB publishes ready
/// made ligand SVGs and they are black strokes on a white rectangle, so
/// they cannot sit on the margin's glass; and a fetched image has no atoms
/// to click, which the PLIP table needs.
///
/// **THE DICTIONARY'S COORDINATES ARE NO USE HERE.**
/// `pdbx_model_Cartn_*_ideal` is a 3-D conformer: projected to a plane it
/// folds rings onto themselves and lands atoms on top of each other. A 2-D
/// depiction is a drawing, not a projection, and it is built the way a
/// chemist draws one — rings first, as regular polygons, then everything
/// else hung off them.
///
/// Shaped like `RamachandranPlot`: a `Placed` in unit coordinates, a
/// `place`, and a `hit` for clicks, so the panel can make an atom
/// interactive the same way it makes a φ/ψ point interactive.
public enum LigandDepiction {

    /// One atom, in unit coordinates with y DOWN, ready to draw.
    public struct Placed: Sendable, Equatable {
        public let atom: Int
        public let x: Double
        public let y: Double
        public let element: String
        public let elementZ: UInt8
        public let charge: Int
        public let hydrogens: Int
        /// **WHAT IS WRITTEN AT THE VERTEX, or nil for a bare carbon.**
        ///
        /// Skeletal convention: carbons are the corners and are not
        /// labelled, every heteroatom is, and the hydrogens ride on the
        /// label — `NH`, `OH`, `NH2`. A depiction that labelled every
        /// carbon would be a different drawing from the one Marc sent.
        public let label: String?

        public init(atom: Int, x: Double, y: Double, element: String,
                    elementZ: UInt8, charge: Int, hydrogens: Int,
                    label: String?) {
            self.atom = atom
            self.x = x
            self.y = y
            self.element = element
            self.elementZ = elementZ
            self.charge = charge
            self.hydrogens = hydrogens
            self.label = label
        }
    }

    /// One bond, by index into `Layout.atoms`.
    public struct Line: Sendable, Equatable {
        public let a: Int
        public let b: Int
        public let order: ChemComponent.BondOrder
        public let isAromatic: Bool

        public init(a: Int, b: Int, order: ChemComponent.BondOrder,
                    isAromatic: Bool) {
            self.a = a
            self.b = b
            self.order = order
            self.isAromatic = isAromatic
        }
    }

    public struct Layout: Sendable, Equatable {
        public let atoms: [Placed]
        public let bonds: [Line]
        /// **WHY THERE IS NO DRAWING**, when there is none. R2: a blank
        /// card and a card for a molecule with nothing in it look the
        /// same, and the reader cannot tell which they are looking at.
        public let refusal: String?

        public var isEmpty: Bool { atoms.isEmpty }

        /// **WHERE THE DRAWING GOES IN A BOX, WITH ONE SCALE FOR BOTH
        /// AXES.**
        ///
        /// `finish` is at pains to normalise with the aspect kept — one
        /// `span`, one `scale`, both axes — because a skeletal drawing is
        /// only right if every bond is the same length and every ring is
        /// a regular polygon. The ligand card then multiplied x by the
        /// canvas width and y by its height, which are 260 and 130 points:
        /// so ATP was drawn with its horizontal bonds exactly **2.000**
        /// times its vertical ones, and its bond angles a mean of 14.9°
        /// and up to **35.4°** away from the geometry above. A 120° ring
        /// angle came out at 84°.
        ///
        /// Nothing caught it because the depiction's tests, and
        /// `gawp-cli component --depict`, both read these unit
        /// coordinates — which were right all along. The distortion was
        /// in the one step between them and the screen, and that step
        /// lived in a `Canvas` closure where nothing could measure it.
        /// It lives here now, which is the point: it is the drawing's
        /// geometry, not the view's layout.
        ///
        /// The CONTENT's box is fitted rather than the unit square, so a
        /// wide molecule in a wide card is drawn large instead of being
        /// held to the height; `finish` already leaves half a bond of
        /// margin for the labels, and `inset` is for whatever the view
        /// wants on top.
        /// **THE SHAPE OF THE DRAWING ITSELF**, width over height of
        /// the atoms' own bounding box.
        ///
        /// `placement` fits that box with ONE scale for both axes and
        /// takes `min(sx, sy)`, so a card whose shape does not match
        /// the molecule wastes the difference: the scale is held down
        /// by whichever axis runs out first and the drawing sits in a
        /// box of empty space. Marc, of the ligand panel: *"resize so
        /// it fits the panel"*.
        ///
        /// A view that asks for this ratio is offered the largest box
        /// of that shape its parent has, which is the whole of fitting.
        ///
        /// **THE DEGENERATE CASES ARE THE ONES `placement` ALREADY
        /// HANDLES.** A single atom has no extent either way and a
        /// straight molecule none in one, where a ratio is 0 or
        /// infinite and a view asked for either lays out nothing. They
        /// are clamped to shapes a card can actually be.
        public var contentAspect: Double {
            let xs = atoms.map(\.x), ys = atoms.map(\.y)
            guard let minX = xs.min(), let maxX = xs.max(),
                  let minY = ys.min(), let maxY = ys.max()
            else { return 1 }
            let bw = maxX - minX, bh = maxY - minY
            guard bw > 1e-9 else { return Self.narrowest }
            guard bh > 1e-9 else { return Self.widest }
            return min(max(bw / bh, Self.narrowest), Self.widest)
        }

        /// Bounds on the ratio a card is asked for. A drawing wider
        /// than 6:1 in a 248 pt column would be 41 pt tall, which is
        /// smaller than the labels on it.
        static let widest: Double = 6
        static let narrowest: Double = 1.0 / 6.0
        public func placement(inWidth width: Double, height: Double,
                              inset: Double = 0) -> Placement {
            let w = max(width - inset * 2, 1)
            let h = max(height - inset * 2, 1)
            let xs = atoms.map(\.x), ys = atoms.map(\.y)
            let minX = xs.min() ?? 0, maxX = xs.max() ?? 0
            let minY = ys.min() ?? 0, maxY = ys.max() ?? 0
            let bw = maxX - minX, bh = maxY - minY
            // A single atom has no extent in either direction, and a
            // straight molecule none in one. Scaling by 1/0 would put it
            // at infinity; it is centred at whatever scale the other axis
            // allows, and a lone atom at the scale of the box.
            let sx = bw > 1e-9 ? w / bw : Double.infinity
            let sy = bh > 1e-9 ? h / bh : Double.infinity
            let scale = min(sx, sy).isFinite ? min(sx, sy) : min(w, h)
            return Placement(
                scale: scale,
                offsetX: inset + (w - bw * scale) / 2 - minX * scale,
                offsetY: inset + (h - bh * scale) / 2 - minY * scale)
        }
    }

    /// The transform from a `Layout`'s unit coordinates to a view's, as
    /// `Layout.placement(inWidth:height:inset:)` works it out.
    public struct Placement: Sendable, Equatable {
        public let scale: Double
        public let offsetX: Double
        public let offsetY: Double

        public init(scale: Double, offsetX: Double, offsetY: Double) {
            self.scale = scale; self.offsetX = offsetX; self.offsetY = offsetY
        }

        public func point(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
            (x * scale + offsetX, y * scale + offsetY)
        }

        /// The inverse, for turning a click back into the drawing's own
        /// coordinates so `hit(_:_:)` can be asked about it.
        public func unit(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
            guard scale > 1e-12 else { return (0, 0) }
            return ((x - offsetX) / scale, (y - offsetY) / scale)
        }
    }

    /// **THE SAME MOLECULE IS DRAWN THE SAME WAY EVERY TIME.**
    ///
    /// Everything below walks atoms in index order and never in the order
    /// a Dictionary happens to yield them. Swift randomises that order per
    /// process, so the first version drew dasatinib differently on every
    /// run — three runs, three different pictures, which is worse than a
    /// bad layout because nothing about it is reproducible and a figure
    /// cannot be compared with the one beside it.
    ///
    /// Found by running the same component three times and diffing, after
    /// a change that touched nothing to do with the molecule appeared to
    /// alter it.

    /// **HOW CLOSE TWO ATOMS MAY BE, as a fraction of a bond.** Below this
    /// the relaxation pushes them apart; a drawing with two atoms on top of
    /// each other is unreadable whatever else is right about it.
    public static let minimumSeparation = 0.72

    /// **AND WHY IT IS NOT WIDER FOR A LABELLED ATOM, which was tried
    /// twice.**
    ///
    /// This is a distance between POINTS, and a label is not a point:
    /// `OH` and `NH2` are drawn at a fixed caption size while the molecule
    /// scales to fit its card, so at the panel size a label is about two
    /// thirds of a bond wide. A screenshot of 1ATP shows two of them
    /// nearly touching. Measured over every committed component, the
    /// closest labelled pair is ATP's `O` and `OH` at **0.73 bonds** —
    /// this floor exactly — while every other component stands at 1.00 or
    /// more.
    ///
    /// So 1.00 is the obvious figure, and it costs more than it buys
    /// wherever it is applied:
    ///
    /// | where | labels | ATP's phosphates |
    /// |---|---|---|
    /// | now | 0.73 bonds, touching | **90/90/180**, as drawn everywhere |
    /// | widened in `relax` | 1.00 | 171°, 83°, 99°, and a chain at 134° |
    /// | enforced in `freeDirection` | 1.00 | 60°, 120°, 150° |
    ///
    /// The relaxation moves atoms continuously, so it pays for spacing in
    /// angle. Placement only chooses among twelve fixed directions, so the
    /// angles stay ON the 30° grid — but off the compass, and a phosphate
    /// with 60° between two oxygens reads worse than one whose labels are
    /// close.
    ///
    /// **Both of those are the same trade, and that is the finding.** Each
    /// remaining defect in this layout can now only be bought with
    /// another, which is what a greedy placement plus a spring relaxation
    /// runs out at. Fixing crowding AND angle together needs them
    /// optimised together — which is what a purpose-built depiction
    /// library does, and is the strongest argument yet for Marc's original
    /// request to use one.
    /// Passes of relaxation. Enough to open up a fused system without
    /// turning the rings into eggs.
    public static let relaxationPasses = 220

    // MARK: - placing

    public static func place(_ c: ChemComponent) -> Layout {
        let heavy = c.heavyAtoms
        guard !heavy.isEmpty else {
            return Layout(atoms: [], bonds: [],
                          refusal: "this component has no heavy atoms")
        }
        guard heavy.count > 1 || !c.bonds.isEmpty else {
            // A lone ion: one atom, no bonds. Drawn, not refused.
            return finish(c, heavy: heavy,
                          points: [heavy[0]: SIMD2<Double>(0, 0)])
        }
        let neighbours = adjacency(c, heavy: Set(heavy))
        guard heavy.allSatisfy({ !neighbours[$0, default: []].isEmpty })
                || heavy.count == 1 else {
            // A salt written as one entry: two disconnected fragments. The
            // layout below walks one component, so the other would land on
            // top of it at the origin.
            if components(heavy: heavy, neighbours: neighbours).count > 1 {
                return Layout(atoms: [], bonds: [], refusal:
                    "this entry is more than one molecule, which this draws one of")
            }
            return Layout(atoms: [], bonds: [], refusal:
                "this entry has an atom bonded to nothing")
        }
        if components(heavy: heavy, neighbours: neighbours).count > 1 {
            return Layout(atoms: [], bonds: [], refusal:
                "this entry is more than one molecule, which this draws one of")
        }

        var points: [Int: SIMD2<Double>] = [:]
        let rings = MolecularRings.smallest(in: c)
        layOut(heavy: heavy, neighbours: neighbours, rings: rings,
               into: &points)
        guard points.count == heavy.count else {
            return Layout(atoms: [], bonds: [], refusal:
                "\(heavy.count - points.count) atom(s) could not be placed")
        }
        relax(heavy: heavy, neighbours: neighbours, rings: rings,
              points: &points)
        return finish(c, heavy: heavy, points: points)
    }

    /// **RINGS FIRST, AND THEN OUTWARD FROM THEM, ALTERNATELY.**
    ///
    /// A ring drawn any other way than as a regular polygon reads as a
    /// mistake, so the rings fix the drawing and everything else hangs off
    /// what they fix. But only the FIRST ring system can be placed from
    /// nothing: the rest have to wait until a chain reaches them, or they
    /// all land on the origin on top of one another.
    ///
    /// That is exactly what the first version did. Dasatinib has four ring
    /// systems sharing no bonds; each was placed at the origin in turn and
    /// the drawing came out as four rings in the same place with the
    /// substituents fanning off the pile. Looking at it is the only thing
    /// that showed it — every atom was present, every bond was right, and
    /// no assertion about counts or connectivity would have failed.
    ///
    /// So placing and growing alternate: place what can be placed, walk
    /// outward from it, and when the walk arrives at an atom belonging to
    /// a system that is still unplaced, anchor that whole system on the
    /// atom the walk came from.
    static func layOut(heavy: [Int], neighbours: [Int: [Int]],
                       rings: [[Int]],
                       into points: inout [Int: SIMD2<Double>]) {
        let systems = MolecularRings.systems(rings)
        /// Which system each ring atom belongs to.
        var systemOf: [Int: Int] = [:]
        for (i, system) in systems.enumerated() {
            for atom in MolecularRings.atoms(of: system, in: rings).sorted() {
                systemOf[atom] = i
            }
        }
        var placedSystems = Set<Int>()

        /// Lays out one system, given that `anchor` is already placed (or
        /// nil for the first, which goes at the origin).
        func place(system i: Int, anchoredAt anchor: Int?,
                   from: SIMD2<Double>?) {
            guard placedSystems.insert(i).inserted else { return }
            // **A PORPHYRIN IS DRAWN THE WAY A CHEMIST DRAWS ONE.**
            //
            // Marc, 2026-12-03: *"do the porphyrin work"*. Haem's four
            // pyrroles share no edge with each other — they are joined by
            // methine bridges — so the general path below places them one
            // at a time as a chain reaches them, and they came out two up
            // and two down. No bonds crossed and it was not a haem.
            //
            // The general path cannot do better, because a pyrrole shares
            // TWO edges with the sixteen-membered macrocycle and a
            // regular pentagon cannot sit on two edges of a regular
            // sixteen-gon. Something has to give, and in every drawn
            // porphyrin it is the macrocycle: the pentagons are regular
            // and the macrocycle comes out square-ish. See
            // `placeMacrocyclic`.
            if placeMacrocyclic(system: systems[i], rings: rings,
                                neighbours: neighbours, into: &points) {
                return
            }
            let ordered = systems[i].sorted { rings[$0].count > rings[$1].count }
            // The ring to start from: the one holding the anchor, so the
            // anchor keeps the position the walk gave it.
            let firstIndex = anchor.flatMap { a in
                ordered.first { rings[$0].contains(a) }
            } ?? ordered.first
            guard let firstIndex else { return }
            let first = rings[firstIndex]
            if let anchor, let from, let p = points[anchor] {
                anchorRing(first, at: anchor, position: p, awayFrom: from,
                           into: &points)
            } else if !first.contains(where: { points[$0] != nil }) {
                placeRegular(first, centre: SIMD2(0, 0), startAngle: .pi / 2,
                             into: &points)
            }
            // The rest of the system, each on a bond it shares with a ring
            // already placed. Repeated because the sharing order is not the
            // size order.
            var pending = ordered.filter { $0 != firstIndex }
            var progress = true
            while progress, !pending.isEmpty {
                progress = false
                for (k, index) in pending.enumerated() {
                    guard let shared = sharedEdge(rings[index], placed: points)
                    else { continue }
                    fuse(rings[index], on: shared, into: &points)
                    pending.remove(at: k)
                    progress = true
                    break
                }
            }
        }

        // The first anchor: the largest ring system, or an atom when there
        // are no rings at all.
        if !systems.isEmpty {
            place(system: 0, anchoredAt: nil, from: nil)
        } else if let seed = heavy.first {
            points[seed] = SIMD2(0, 0)
        }

        // Then outward, placing a system the moment the walk reaches it.
        var queue = points.keys.sorted()
        var guarded = 0
        while !queue.isEmpty, guarded < heavy.count * 12 {
            guarded += 1
            let atom = queue.removeFirst()
            guard let from = points[atom] else { continue }
            for next in neighbours[atom, default: []] where points[next] == nil {
                if let system = systemOf[next], !placedSystems.contains(system) {
                    // Give the ring atom a position first, so the ring can
                    // be anchored on it, then lay the whole system out.
                    points[next] = freeDirection(from: from, around: atom,
                                                 neighbours: neighbours,
                                                 points: points)
                    place(system: system, anchoredAt: next, from: from)
                    // Sorted: `atoms(of:in:)` is a Set and has no order.
                    queue.append(contentsOf: MolecularRings
                        .atoms(of: systems[system], in: rings).sorted())
                } else {
                    points[next] = freeDirection(from: from, around: atom,
                                                 neighbours: neighbours,
                                                 points: points)
                    queue.append(next)
                }
            }
        }
        // Anything still unplaced: a system reached only through an atom
        // the walk never got to. Seeded so the drawing is complete rather
        // than missing a fragment.
        for atom in heavy where points[atom] == nil {
            guard let anchor = neighbours[atom, default: []]
                .first(where: { points[$0] != nil }), let from = points[anchor]
            else { continue }
            points[atom] = freeDirection(from: from, around: anchor,
                                         neighbours: neighbours, points: points)
            if let system = systemOf[atom], !placedSystems.contains(system) {
                place(system: system, anchoredAt: atom, from: from)
            }
        }
    }

    /// **A RING HUNG OFF A BOND**, with one atom already fixed.
    ///
    /// The centre goes a circumradius from the anchor, along the direction
    /// the bond arrived in, so the ring opens away from what it is attached
    /// to instead of folding back over it.
    static func anchorRing(_ ring: [Int], at anchor: Int,
                           position: SIMD2<Double>, awayFrom: SIMD2<Double>,
                           into points: inout [Int: SIMD2<Double>]) {
        let n = ring.count
        let radius = 0.5 / sin(.pi / Double(n))
        let incoming = position - awayFrom
        let base = simd_length(incoming) > 1e-6
            ? simd_normalize(incoming) : SIMD2<Double>(0, 1)
        guard let start = ring.firstIndex(of: anchor) else { return }
        // **THE LEAST CROWDED SIDE, NOT SIMPLY STRAIGHT AHEAD.**
        //
        // Hanging the ring along the incoming bond is right when there is
        // nothing there and wrong when there is: dasatinib's piperazine
        // and its pyrimidine are separate systems joined by one bond, and
        // placing both straight ahead drew them on top of each other.
        // Looking at the picture is what showed it; every atom and bond
        // was correct and no count could have failed.
        //
        // So the direction is chosen by trying a fan of them and keeping
        // whichever leaves the new ring furthest from everything already
        // drawn.
        var bestCentre = position + base * radius
        var bestClearance = -Double.infinity
        for turn in stride(from: -1.05, through: 1.05, by: 0.15) {
            let dir = SIMD2(base.x * cos(turn) - base.y * sin(turn),
                            base.x * sin(turn) + base.y * cos(turn))
            let candidate = position + dir * radius
            let angle0 = atan2(position.y - candidate.y,
                               position.x - candidate.x)
            var clearance = Double.infinity
            for k in 1..<n {
                let a = angle0 + 2 * Double.pi / Double(n) * Double(k)
                let point = candidate
                    + SIMD2(radius * cos(a), radius * sin(a))
                for atom in points.keys.sorted() where atom != anchor {
                    clearance = min(clearance, simd_length(points[atom]! - point))
                }
            }
            // A small bias towards going straight on, so a ring with room
            // on every side still points away from its substituent.
            let score = clearance - abs(turn) * 0.05
            if score > bestClearance { bestClearance = score; bestCentre = candidate }
        }
        let centre = bestCentre
        let angleA = atan2(position.y - centre.y, position.x - centre.x)
        let step = 2 * Double.pi / Double(n)
        for k in 0..<n {
            let atom = ring[(start + k) % n]
            if points[atom] != nil { continue }
            let a = angleA + step * Double(k)
            points[atom] = centre + SIMD2(radius * cos(a), radius * sin(a))
        }
    }

    /// A ring as a regular polygon about `centre`.
    /// **THE PORPHYRIN TEMPLATE.** True when it took the system.
    ///
    /// Applies to a ring system holding one macrocycle with three or more
    /// small rings fused into it — porphyrins, chlorins, corrins. The
    /// small rings go round the macrocycle's centre as REGULAR polygons,
    /// equally spaced and each turned so the atom it shares with no
    /// neighbour faces inward; the atoms between them are then placed by
    /// intersecting unit circles, so every bond is still one long.
    ///
    /// Returns false for everything else, and the general path runs.
    static func placeMacrocyclic(system: [Int], rings: [[Int]],
                                 neighbours: [Int: [Int]],
                                 into points: inout [Int: SIMD2<Double>])
        -> Bool {
        let big = system.filter {
            rings[$0].count > MolecularRings.largestRing
        }
        guard big.count == 1, let macroIndex = big.first else { return false }
        let macro = rings[macroIndex]
        let small = system.filter { $0 != macroIndex }
            .map { rings[$0] }
            .filter { ring in ring.allSatisfy { macro.contains($0) } == false }
        // Only the rings that actually sit ON the macrocycle count,
        // **IN THE ORDER THEY SIT ROUND IT.**
        //
        // `rings` is in ring-index order, which has nothing to do with
        // the way round. Spacing the pyrroles at 90° in that order put
        // rings that are opposite each other on the macrocycle next to
        // each other in the drawing, and the bridges then had to span
        // 2.9 bond lengths instead of 1.7. Haem's bonds came out running
        // 0.093 to 0.135 — the same drawing, measurably wrong, and only
        // the uniform-bond check said so.
        //
        // `macro` is a cycle in connection order, so the position of a
        // ring's first shared atom in it IS the way round.
        //
        // The pivot — a pyrrole's nitrogen, the shared atom with no
        // neighbour elsewhere on the macrocycle — is what each ring is
        // ordered and turned by. Its position is unambiguous, where the
        // first atom of a shared RUN is not: a run that straddles the
        // start of the cycle array begins at index 0 and would sort as
        // though it came first.
        var ordered: [(ring: [Int], run: [Int], pivot: Int, at: Int,
                       sign: Double)] = []
        for ring in small where ring.contains(where: { macro.contains($0) }) {
            let run = ring.filter { macro.contains($0) }
            guard run.count >= 2 else { return false }
            let runSet = Set(run)
            let inner = ring.filter { atom in
                runSet.contains(atom)
                    && (neighbours[atom] ?? []).allSatisfy {
                        ring.contains($0) || !macro.contains($0)
                    }
            }
            guard inner.count == 1, let pivot = inner.first,
                  let at = macro.firstIndex(of: pivot),
                  let inRing = ring.firstIndex(of: pivot) else {
                return false
            }
            // **WHICH WAY THIS RING WINDS, against the macrocycle.**
            //
            // A ring's own cycle order has no fixed handedness, so two
            // pyrroles next to each other can be stored in opposite
            // directions. Laying each one out in its own order then put
            // their α-carbons on the wrong sides, and the bridges
            // between them crossed — twelve crossings, from a template
            // whose pentagons were all individually correct.
            //
            // The macrocycle fixes the direction for all of them: if
            // the atom after the pivot in the ring is the atom after it
            // round the macrocycle, this ring already agrees; otherwise
            // it is laid out mirrored.
            let ringNext = ring[(inRing + 1) % ring.count]
            let macroNext = macro[(at + 1) % macro.count]
            // **MIRRORED WHEN THE TWO ORDERS AGREE**, which is the
            // opposite of what it looks like it should be.
            //
            // The ring's vertices are laid down anticlockwise from its
            // pivot. But the pivot is turned to face the CENTRE, and
            // facing inward flips the handedness: going anticlockwise
            // round the drawing, the ring's own anticlockwise successor
            // ends up on the trailing side. So a ring whose stored order
            // already agrees with the macrocycle has to be laid out
            // mirrored for its α-carbon to meet the bridge that follows
            // it.
            //
            // Measured rather than reasoned, in the end: with the sign
            // the other way the bridges spanned 4.03 bond lengths
            // instead of 1.74, because each methine was reaching for the
            // α-carbon on the far side of its neighbour.
            ordered.append((ring, run, pivot, at,
                            ringNext == macroNext ? -1 : 1))
        }
        ordered.sort { $0.at < $1.at }
        let onRing = ordered.map(\.ring)
        guard onRing.count >= 3 else { return false }
        // **THE RUNS MUST NOT OVERLAP**, or this is some other
        // architecture and the general path is the honest answer.
        let shared = ordered.map(\.run)
        var claimed = Set<Int>()
        for run in shared {
            for atom in run where !claimed.insert(atom).inserted {
                return false
            }
        }

        let k = onRing.count
        // Each ring's pivot faces the centre, which is what puts the
        // metal inside and the substituents outside.
        let pivots = ordered.map(\.pivot)

        // **R BY SEARCH, not by algebra.** The distance from the centre
        // to each small ring's own centre decides how far apart the
        // atoms the bridges must span end up. Scanning for the R that
        // puts them a bond-and-a-bit apart is three lines and cannot be
        // got subtly wrong the way a closed form can.
        func layout(_ radius: Double) -> [Int: SIMD2<Double>] {
            var out: [Int: SIMD2<Double>] = [:]
            for (r, ring) in onRing.enumerated() {
                let theta = 2 * .pi * Double(r) / Double(k) + .pi / 2
                let centre = SIMD2(radius * cos(theta), radius * sin(theta))
                let n = ring.count
                let circum = 0.5 / sin(.pi / Double(n))
                // Turn the ring so its pivot points at the origin.
                guard let at = ring.firstIndex(of: pivots[r]) else {
                    continue
                }
                let inward = theta + .pi
                let sign = ordered[r].sign
                for (j, atom) in ring.enumerated() {
                    let step = Double(j - at)
                    let a = inward + sign * 2 * .pi * step / Double(n)
                    out[atom] = centre
                        + SIMD2(circum * cos(a), circum * sin(a))
                }
            }
            return out
        }
        // **THE ATOMS A BRIDGE ACTUALLY JOINS**, read off the
        // macrocycle rather than guessed at by proximity.
        //
        // The first version took the CLOSEST pair of atoms between
        // neighbouring rings and sized the drawing so that was 1.7
        // apart. The closest pair is a pyrrole's nitrogen and the next
        // pyrrole's α-carbon, which nothing bridges; the α-to-α pair a
        // methine really spans was left at 2.1, past the reach of two
        // unit bonds, so every bridge fell back to a midpoint and came
        // out twice the length of a ring bond. Haem's bonds ran 0.078 to
        // 0.157 — a drawing in which half the bonds were double length,
        // and only `uniformBonds` said so.
        //
        // A bridge atom is a macrocycle atom in none of the small rings,
        // and the two atoms it joins are its own neighbours round the
        // macrocycle. No guessing.
        let onRingAtoms = Set(onRing.flatMap { $0 })
        let bridges: [(Int, Int, Int)] = macro.indices.compactMap { i in
            let atom = macro[i]
            guard !onRingAtoms.contains(atom) else { return nil }
            return (atom, macro[(i + macro.count - 1) % macro.count],
                    macro[(i + 1) % macro.count])
        }
        guard !bridges.isEmpty else { return false }
        func bridgeSpan(_ placed: [Int: SIMD2<Double>]) -> Double {
            var worst = 0.0
            for (_, a, b) in bridges {
                guard let pa = placed[a], let pb = placed[b] else { continue }
                worst = max(worst, distance(pa, pb))
            }
            return worst
        }
        // A bridge of one atom spans about √3 when its two bonds meet at
        // 120°, which is what an sp² methine wants.
        // **THE RINGS MUST NOT OVERLAP EACH OTHER**, which sets the
        // floor the search starts from.
        //
        // Without it the search happily found a radius of 0.68, where
        // the α-to-α span is a perfect 1.73 and the four pyrroles are
        // sitting on top of one another: forty crossings, from a layout
        // that satisfied the thing being optimised exactly. Two rings
        // of circumradius `rr`, `k` of them evenly spaced, are clear of
        // each other only when their centres are 2·rr apart, and those
        // centres are 2·R·sin(π/k) apart.
        let widest = onRing.map { 0.5 / sin(.pi / Double($0.count)) }
            .max() ?? 1
        let floorRadius = widest / sin(.pi / Double(k)) * 1.02
        var bestRadius = floorRadius
        var bestError = Double.greatestFiniteMagnitude
        var radius = floorRadius
        while radius < 6.0 {
            let error = abs(bridgeSpan(layout(radius)) - 3.0.squareRoot())
            if error < bestError { bestError = error; bestRadius = radius }
            radius += 0.01
        }
        let final = layout(bestRadius)
        for (atom, p) in final { points[atom] = p }
        // Each bridge where its two unit bonds meet, on the outside.
        for (atom, a, b) in bridges {
            guard let pa = points[a], let pb = points[b] else { continue }
            points[atom] = outwardIntersection(pa, pb)
        }

        return true
    }

    /// Where two unit circles about `a` and `b` meet, taking the point
    /// further from the origin — the outside of a macrocycle.
    ///
    /// When the two are more than two apart no such point exists, and
    /// the midpoint is the closest honest answer; the relaxation below
    /// then pulls the bonds back towards length.
    static func outwardIntersection(_ a: SIMD2<Double>,
                                    _ b: SIMD2<Double>) -> SIMD2<Double> {
        let mid = (a + b) * 0.5
        let d = distance(a, b)
        guard d > 1e-9, d < 2 else { return mid }
        let half = (1 - d * d / 4).squareRoot()
        let along = (b - a) / d
        let normal = SIMD2(-along.y, along.x)
        let one = mid + normal * half
        let two = mid - normal * half
        return length(one) >= length(two) ? one : two
    }

    static func placeRegular(_ ring: [Int], centre: SIMD2<Double>,
                             startAngle: Double,
                             into points: inout [Int: SIMD2<Double>]) {
        let n = ring.count
        let radius = 0.5 / sin(.pi / Double(n))
        for (i, atom) in ring.enumerated() {
            let a = startAngle + 2 * .pi * Double(i) / Double(n)
            points[atom] = centre + SIMD2(radius * cos(a), radius * sin(a))
        }
    }

    /// The mean of everything placed so far, in atom order.
    static func centroid(of points: [Int: SIMD2<Double>]) -> SIMD2<Double> {
        guard !points.isEmpty else { return .zero }
        var sum = SIMD2<Double>.zero
        for key in points.keys.sorted() { sum += points[key]! }
        return sum / Double(points.count)
    }

    /// A bond of this ring whose two atoms are both already placed.
    static func sharedEdge(_ ring: [Int],
                           placed: [Int: SIMD2<Double>]) -> (Int, Int)? {
        for i in ring.indices {
            let a = ring[i], b = ring[(i + 1) % ring.count]
            if placed[a] != nil && placed[b] != nil { return (a, b) }
        }
        return nil
    }

    /// **A FUSED RING IS A POLYGON ON THE FAR SIDE OF THE SHARED BOND.**
    ///
    /// The two shared atoms are already where the first ring put them, so
    /// the new ring's centre is on the perpendicular bisector of that bond,
    /// at the distance a regular polygon of this size requires, on whichever
    /// side has fewer atoms already — which is what stops the second ring of
    /// a fused pair being drawn on top of the first.
    static func fuse(_ ring: [Int], on edge: (Int, Int),
                     into points: inout [Int: SIMD2<Double>]) {
        guard let pa = points[edge.0], let pb = points[edge.1] else { return }
        let n = ring.count
        let radius = 0.5 / sin(.pi / Double(n))
        let mid = (pa + pb) * 0.5
        let along = simd_normalize(pb - pa)
        let normal = SIMD2(-along.y, along.x)
        let half = simd_length(pb - pa) * 0.5
        let drop = max(radius * radius - half * half, 0).squareRoot()
        // The side with fewer placed atoms near it.
        // **ACROSS THE SHARED BOND, NOT ON TOP OF IT.**
        //
        // The side was chosen by counting how many atoms were already near
        // each candidate centre, and on caffeine that picked the near
        // side: the pentagon's centre landed at (0.481, 0.376) and the
        // hexagon's at (0.500, 0.409) — the same point — so the fused pair
        // was drawn one ring over the other with its bonds crossing. Every
        // bond length was uniform and both rings were perfectly regular,
        // which is why nothing but the picture showed it.
        //
        // The rule is geometric and has no heuristic in it: the new ring's
        // centre goes on the far side of the shared bond from everything
        // already drawn. Their centroid decides which side that is.
        let placedCentroid = centroid(of: points)
        let up = mid + normal * drop, down = mid - normal * drop
        let centre = simd_length(up - placedCentroid)
            >= simd_length(down - placedCentroid) ? up : down
        // Walk the ring from the shared bond so the placed atoms keep
        // their positions and the rest fall into the arc.
        guard let start = ring.firstIndex(of: edge.0) else { return }
        // **WHICH WAY ROUND THE CIRCLE, FROM THE GEOMETRY.**
        //
        // The list order says which atom follows which; it does not say
        // whether that is clockwise or anticlockwise about this centre,
        // and the answer flips with which side of the shared bond the
        // centre landed on. Taking the sign from list order drew caffeine's
        // fused pair with its bonds crossing through the middle — a
        // picture that is wrong in a way no count or connectivity check
        // can see, and that looking at it shows instantly.
        //
        // The step is read off the two atoms that are already placed: one
        // step must carry the first to the second.
        let forward = ring[(start + 1) % n] == edge.1
        let angleA = atan2(pa.y - centre.y, pa.x - centre.x)
        let angleB = atan2(pb.y - centre.y, pb.x - centre.x)
        var delta = angleB - angleA
        while delta > .pi { delta -= 2 * .pi }
        while delta < -.pi { delta += 2 * .pi }
        let step = (delta < 0 ? -1.0 : 1.0) * 2 * Double.pi / Double(n)
        for k in 0..<n {
            let atom = ring[(start + (forward ? k : n - k)) % n]
            if points[atom] != nil { continue }
            let a = angleA + step * Double(k)
            points[atom] = centre + SIMD2(radius * cos(a), radius * sin(a))
        }
    }

    /// **THE ANGLE AT THE ATOM DECIDES, AND CROWDING ONLY BREAKS TIES.**
    ///
    /// Marc, of build 66: *"the 2D projection in the ligands panel is still
    /// distorted with non-standard looking bond angles"*. This function was
    /// the distortion. It chose the direction LEAST CROWDED — the candidate
    /// furthest from every atom already placed — and from the end of a chain
    /// that is always **straight ahead**. Measured over the committed
    /// components:
    ///
    /// | drawn | chemistry |
    /// |---|---|
    /// | `BUT`, `HEX`, `DEE`, `DME`, `ETL` at **180°** | a 120° zig-zag |
    /// | `AAC`, `AAM`, `ACT` at **90°** | 120° |
    /// | `BZA`, `CUM`, `EBZ` at **150°** | 120° |
    ///
    /// Butane drawn as a straight line is the whole complaint, and the old
    /// comment here said the 30° grid "contains the 120° a chain wants" —
    /// it did contain it, and nothing ever scored it, which is a guard that
    /// could not fire.
    ///
    /// Every test this had passed asked about bond LENGTHS, ring regularity,
    /// crossings and overlaps. A straight-line alkane satisfies all four.
    /// `ChainAngleTests` asks the question none of them asked.
    ///
    /// The target is 120°, the sp²/sp³ angle a chemist draws, except at an
    /// atom carrying four heavy neighbours, where 2-D leaves no room for it
    /// and the convention is 90°.
    static func freeDirection(from: SIMD2<Double>, around atom: Int,
                              neighbours: [Int: [Int]],
                              points: [Int: SIMD2<Double>]) -> SIMD2<Double> {
        // The neighbours of `atom` that are already drawn: the bonds whose
        // angle to the new one is what the eye reads.
        let fixed = neighbours[atom, default: []].sorted()
            .compactMap { points[$0] }
            .map { $0 - from }
            .filter { simd_length($0) > 1e-9 }
        let target: Double =
            neighbours[atom, default: []].count >= 4 ? 90 : 120

        var best = from + SIMD2(1, 0)
        var bestScore = -Double.infinity
        // Twelve directions: a 30° grid, which contains 120° exactly.
        for k in 0..<12 {
            let a = Double(k) * .pi / 6
            let direction = SIMD2(cos(a), sin(a))
            let candidate = from + direction

            // **HOW FAR THIS DIRECTION IS FROM THE ANGLE CHEMISTRY WANTS.**
            var angleCost = 0.0
            for f in fixed {
                let unit = simd_normalize(f)
                let cosine = max(-1, min(1, simd_dot(unit, direction)))
                let deg = acos(cosine) * 180 / .pi
                angleCost += abs(deg - target)
            }

            // Crowding, as before, but now only to choose between the two
            // directions that both make the right angle — which is what
            // turns a chain into a zig-zag instead of a spiral.
            var clearance = Double.infinity
            // Sorted, not `points.values`: see `place`.
            for key in points.keys.sorted() {
                clearance = min(clearance,
                                simd_length(points[key]! - candidate))
            }
            if clearance == .infinity { clearance = 0 }

            // **AN OVERLAP IS DISQUALIFYING, NOT MERELY UNATTRACTIVE.**
            //
            // The first version of this scored clearance as a linear bonus
            // worth 10° a bond, which let an angularly perfect direction
            // win while putting an atom ON another: ASP drew O2 and O11
            // 6e-16 bonds apart. The relaxation cannot recover from that —
            // its push needs a direction, and two coincident atoms have
            // none, so `guard r > 1e-6` skips them forever.
            //
            // So anything inside the relaxation's own floor is penalised
            // far beyond what any angle can be worth, and clearance past
            // the floor is only a tie-break.
            let shortfall = max(0, minimumSeparation - clearance)
            let score = -angleCost - shortfall * 1_000
                + min(clearance, 2.0) * 2
            if score > bestScore { bestScore = score; best = candidate }
        }
        return best
    }

    /// **RELAXATION, WITH THE RINGS HELD RIGID.**
    ///
    /// Bonds pull towards unit length and atoms that are too close push
    /// apart. Ring atoms are pinned: a ring that breathed under the
    /// repulsion would stop being a regular polygon, which is the one
    /// thing a chemist's eye checks first.
    static func relax(heavy: [Int], neighbours: [Int: [Int]],
                      rings: [[Int]], points: inout [Int: SIMD2<Double>]) {
        var pinned = Set<Int>()
        for ring in rings { pinned.formUnion(ring) }
        for _ in 0..<relaxationPasses {
            var force: [Int: SIMD2<Double>] = [:]
            for a in heavy {
                guard let pa = points[a] else { continue }
                for b in heavy where b != a {
                    guard let pb = points[b] else { continue }
                    let d = pa - pb
                    let r = simd_length(d)
                    guard r < minimumSeparation, r > 1e-6 else { continue }
                    let push = (minimumSeparation - r) * 0.5
                    force[a, default: .zero] += simd_normalize(d) * push
                }
                for b in neighbours[a, default: []] {
                    guard let pb = points[b] else { continue }
                    let d = pb - pa
                    let r = simd_length(d)
                    guard r > 1e-6 else { continue }
                    force[a, default: .zero] +=
                        simd_normalize(d) * (r - 1) * 0.35
                }
            }
            // **AN ANGULAR SPRING WAS TRIED HERE AND MADE IT WORSE.**
            //
            // Placement alone cannot always reach 120°: `freeDirection`
            // chooses from a 30° grid and must refuse a direction that
            // would land an atom on another, so where the ideal seat is
            // taken it settles, and ASP keeps one degree-3 atom at 60° and
            // 180°. The obvious cure is a tangential force per bond pair
            // pulling each angle towards 120° (90° at four bonds).
            //
            // Measured, 2026-12-09:
            //
            // | | before | with the spring |
            // |---|---|---|
            // | ASP degree 3 | 60–180° | 113–133° |
            // | ATP degree 2 | **120° exactly** | 101–160° |
            // | ATP degree 4 | 90/90/180 | **42°** at worst |
            //
            // One uncommon molecule gained and ATP — a ligand in a great
            // many structures — lost the exact angles the placement fix had
            // just won, with a 42° centre at the phosphates. A global force
            // that trades the common case for the rare one is the wrong
            // shape of fix, so it is not here. ASP's crowded centre is
            // recorded in `ChainAngleTests` as the one place the layout
            // settles, rather than hidden by a tolerance wide enough to
            // cover it.
            for atom in force.keys.sorted() where !pinned.contains(atom) {
                points[atom, default: .zero] += force[atom]!
            }
        }
    }

    // MARK: - finishing

    /// Normalises to the unit square with the aspect kept, and builds the
    /// labels.
    static func finish(_ c: ChemComponent, heavy: [Int],
                       points: [Int: SIMD2<Double>]) -> Layout {
        let hydrogens = c.hydrogenCounts()
        let ordered = points.keys.sorted().map { points[$0]! }
        let xs = ordered.map(\.x), ys = ordered.map(\.y)
        let minX = xs.min() ?? 0, maxX = xs.max() ?? 0
        let minY = ys.min() ?? 0, maxY = ys.max() ?? 0
        // A margin of half a bond, so a label at the edge is not clipped.
        let span = max(maxX - minX, maxY - minY) + 1.0
        let scale = span > 0 ? 1 / span : 1
        let offsetX = (1 - (maxX - minX) * scale) / 2 - minX * scale
        let offsetY = (1 - (maxY - minY) * scale) / 2 - minY * scale

        var placed: [Placed] = []
        var index: [Int: Int] = [:]
        for atom in heavy {
            guard let p = points[atom] else { continue }
            index[atom] = placed.count
            let a = c.atoms[atom]
            placed.append(Placed(
                atom: atom,
                x: p.x * scale + offsetX,
                // **Y DOWN**, which is what every drawing surface in this
                // app uses. Flipping it here keeps the flip out of the view.
                y: 1 - (p.y * scale + offsetY),
                element: a.element.capitalized,
                elementZ: a.elementZ,
                charge: a.charge,
                hydrogens: hydrogens[atom],
                label: label(for: a, hydrogens: hydrogens[atom])))
        }
        var lines: [Line] = []
        for b in c.bonds {
            guard let a = index[b.a], let z = index[b.b] else { continue }
            lines.append(Line(a: a, b: z, order: b.order,
                              isAromatic: b.isAromatic))
        }
        // **THE DRAWING CHECKS ITSELF, because a crossing bond is
        // measurable and a tangled picture is a wrong answer.**
        //
        // HEM — haem, in thousands of PDB entries — came out with EIGHT
        // crossings. It is a porphyrin: four pyrroles fused into a
        // sixteen-membered macrocycle, which is past `largestRing`, so
        // the ring finder sees four separate five-rings joined by bridges
        // and an iron bonded to all four nitrogens. The layout cannot
        // satisfy that, and what it produced was a picture a reader would
        // take for the molecule's connectivity and be wrong about.
        //
        // R2: a drawing that misrepresents a structure is worse than no
        // drawing, because nothing on it says it is wrong. So the layout
        // measures its own crossings and refuses rather than shipping
        // one. The atoms and bonds are still returned, so a caller that
        // wants to show the tangle for diagnosis can.
        let crossings = countCrossings(placed, lines)
        guard crossings == 0 else {
            return Layout(
                atoms: placed, bonds: lines,
                refusal: "GAWP cannot lay this molecule out cleanly: "
                       + "\(crossings) of its bonds cross. That is usually a "
                       + "macrocycle larger than \(MolecularRings.largestRing) "
                       + "atoms, or a metal bonded to several ring nitrogens "
                       + "at once, as in a porphyrin.")
        }
        return Layout(atoms: placed, bonds: lines, refusal: nil)
    }

    /// Bonds that properly cross — sharing an atom does not count, since
    /// every pair of bonded atoms meets at one by construction.
    static func countCrossings(_ placed: [Placed], _ lines: [Line]) -> Int {
        var at: [Int: Placed] = [:]
        for p in placed { at[p.atom] = p }
        let usable = lines.filter { at[$0.a] != nil && at[$0.b] != nil }
        func side(_ a: (Double, Double), _ b: (Double, Double),
                  _ c: (Double, Double)) -> Int {
            let v = (b.0 - a.0) * (c.1 - a.1) - (b.1 - a.1) * (c.0 - a.0)
            return abs(v) < 1e-9 ? 0 : (v > 0 ? 1 : -1)
        }
        var count = 0
        for i in usable.indices {
            for j in (i + 1)..<usable.count {
                let one = usable[i], two = usable[j]
                guard Set([one.a, one.b, two.a, two.b]).count == 4 else {
                    continue
                }
                let p1 = at[one.a]!, p2 = at[one.b]!
                let p3 = at[two.a]!, p4 = at[two.b]!
                let a = side((p1.x, p1.y), (p2.x, p2.y), (p3.x, p3.y))
                let b = side((p1.x, p1.y), (p2.x, p2.y), (p4.x, p4.y))
                let c = side((p3.x, p3.y), (p4.x, p4.y), (p1.x, p1.y))
                let d = side((p3.x, p3.y), (p4.x, p4.y), (p2.x, p2.y))
                if a != 0, b != 0, c != 0, d != 0, a != b, c != d {
                    count += 1
                }
            }
        }
        return count
    }

    /// **SKELETAL: a carbon is a corner, everything else is written.**
    static func label(for atom: ChemComponent.Atom,
                      hydrogens: Int) -> String? {
        if atom.elementZ == 6 && atom.charge == 0 { return nil }
        var out = atom.element.capitalized
        if hydrogens == 1 { out += "H" }
        if hydrogens > 1 { out += "H\(hydrogens)" }
        if atom.charge > 0 { out += atom.charge == 1 ? "+" : "\(atom.charge)+" }
        if atom.charge < 0 {
            out += atom.charge == -1 ? "−" : "\(-atom.charge)−"
        }
        return out
    }

    // MARK: - clicking

    /// The atom at a point in unit coordinates, or nil. Shaped like
    /// `RamachandranPlot.hit`, so the panel treats an atom and a φ/ψ point
    /// the same way.
    public static func hit(x: Double, y: Double, in layout: Layout,
                           within tolerance: Double = 0.04) -> Placed? {
        var best: Placed?
        var bestDistance = tolerance
        for p in layout.atoms {
            let d = ((p.x - x) * (p.x - x) + (p.y - y) * (p.y - y)).squareRoot()
            if d <= bestDistance { bestDistance = d; best = p }
        }
        return best
    }

    // MARK: - graph helpers

    static func adjacency(_ c: ChemComponent, heavy: Set<Int>) -> [Int: [Int]] {
        var out: [Int: [Int]] = [:]
        for atom in heavy { out[atom] = [] }
        for b in c.bonds where heavy.contains(b.a) && heavy.contains(b.b) {
            out[b.a, default: []].append(b.b)
            out[b.b, default: []].append(b.a)
        }
        return out
    }

    /// The connected fragments of the heavy-atom graph.
    static func components(heavy: [Int],
                           neighbours: [Int: [Int]]) -> [[Int]] {
        var seen = Set<Int>()
        var out: [[Int]] = []
        for start in heavy where !seen.contains(start) {
            var stack = [start], group: [Int] = []
            seen.insert(start)
            while let atom = stack.popLast() {
                group.append(atom)
                for next in neighbours[atom, default: []]
                where seen.insert(next).inserted {
                    stack.append(next)
                }
            }
            out.append(group)
        }
        return out
    }
}
