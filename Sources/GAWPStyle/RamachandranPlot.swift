import Foundation
import GAWPData
import GAWPGrammar

/// **The Ramachandran overlay: where each point sits, and what it means.**
///
/// Marc, 2026-11-23: *"Add the ramachandran to grammar and as an overlay on
/// the workspace, make the data points interactive with the protein
/// selection in the viewer."*
///
/// The ARITHMETIC lives here rather than in the view, for the reason every
/// other rule moved out of `GAWPApp` this week: it is an executable target no
/// test bundle can import, so a placement rule written there is a rule no
/// test can reach. The view draws what this returns and turns a click into a
/// statement; it decides nothing.
///
/// φ and ψ both run −180° to +180°, and the plot is square with φ across and
/// ψ up — the convention every Ramachandran in the literature uses. Getting
/// that backwards produces a plot that looks plausible and is transposed,
/// which is exactly the kind of wrong answer a reader cannot catch.
public enum RamachandranPlot {

    /// One plotted point, in UNIT coordinates: x and y both 0...1, origin at
    /// the plot's bottom-left as a reader expects, NOT at a view's top-left.
    ///
    /// The view flips y once, where it knows its own height. Flipping here
    /// would mean a sign error that cancels in one place only — the same
    /// trap `ViewportLabels` records for its own projection.
    public struct Placed: Sendable, Equatable {
        public let residueIndex: Int
        public let x: Double
        public let y: Double
        public let region: RamachandranRegion
        public let category: ResidueCategory
        /// φ and ψ as measured, carried so a tooltip can state them rather
        /// than the view recomputing them from x and y.
        public let phi: Float
        public let psi: Float
    }

    /// Maps one angle in −180...180 to 0...1.
    public static func unit(_ degrees: Float) -> Double {
        let clamped = max(-180, min(180, Double(degrees)))
        return (clamped + 180) / 360
    }

    /// The inverse, for turning a click back into angles.
    public static func degrees(fromUnit u: Double) -> Float {
        Float(max(0, min(1, u)) * 360 - 180)
    }

    /// Every residue with a φ/ψ pair, placed.
    ///
    /// Residues without both angles are absent rather than placed at the
    /// origin: a terminal residue has no φ, and a point at (−180, −180) for
    /// it would be a data point that is not data.
    public static func place(_ structure: Structure) -> [Placed] {
        Ramachandran.analyse(structure).map {
            Placed(residueIndex: $0.residueIndex,
                   x: unit($0.phi), y: unit($0.psi),
                   region: $0.region, category: $0.category,
                   phi: $0.phi, psi: $0.psi)
        }
    }

    /// **The point nearest a click, or nil when the click missed.**
    ///
    /// `radius` is in unit coordinates, so a view passes its own hit radius
    /// divided by its own size and this needs to know nothing about pixels.
    ///
    /// NEAREST, not first-within: two points can both be inside the radius,
    /// and taking the first found would select whichever happened to be
    /// earlier in the structure — a selection that depends on file order is
    /// one a user cannot predict or repeat.
    public static func hit(x: Double, y: Double, in placed: [Placed],
                           radius: Double) -> Placed? {
        var best: Placed?
        var bestD = Double.greatestFiniteMagnitude
        for p in placed {
            let dx = p.x - x, dy = p.y - y
            let d = dx * dx + dy * dy
            if d < bestD { bestD = d; best = p }
        }
        guard let best, bestD <= radius * radius else { return nil }
        return best
    }

    /// The statement a click on a point writes.
    ///
    /// §1: nothing changes state without a script line, so a click on the
    /// plot does not "select a residue" — it WRITES `select residue N of
    /// chain X`, which the user could have typed and can edit afterwards.
    /// The same rule the lasso already follows.
    public static func statement(for p: Placed,
                                 in structure: Structure) -> String? {
        guard p.residueIndex >= 0, p.residueIndex < structure.residueCount
        else { return nil }
        let r = structure.residues[p.residueIndex]
        guard let number = r.authSeqID else { return nil }
        let chain = structure.chains[Int(r.chainIndex)].authAsymID
        return "select residue \(number) of chain \(chain)"
    }

    /// Which plotted points belong to a selection, so they can be drawn
    /// as selected.
    ///
    /// Takes the RESIDUE indices rather than a `Selection` of atoms, because
    /// a plot point is a residue and converting here would mean the view
    /// knowing how an atom maps to a residue.
    public static func selected(_ placed: [Placed],
                                residues: Set<Int>) -> [Placed] {
        placed.filter { residues.contains($0.residueIndex) }
    }

    /// §9's model honesty: the plot says what it is.
    ///
    /// `Ramachandran.isMolProbityEquivalent` is false and has always been,
    /// so the overlay must not imply validation-grade contours. A reader who
    /// takes this for MolProbity would report an outlier count that nobody
    /// else can reproduce.
    /// **A POINT PER RESIDUE PER MODEL, said as such when there is more
    /// than one model.**
    ///
    /// 1D3Z is ubiquitin solved by NMR: 76 residues, ten models, and this
    /// read *"740 residues"*. Plotting every model is the right thing — an
    /// ensemble's spread is what the plot is for, and MolProbity does the
    /// same — but a reader seeing "740 residues" takes it for the size of
    /// the protein, which is wrong by a factor of ten.
    ///
    /// `ValidationReport` already takes model 1 alone for the RSRZ trace,
    /// because twenty overlapping curves called one curve is a different
    /// kind of lie. The two surfaces disagree on purpose: a scatter shows
    /// an ensemble honestly and a trace does not.
    public static func caption(_ placed: [Placed], models: Int = 1) -> String {
        let outliers = placed.filter { $0.region == .outlier }.count
        let favoured = placed.filter { $0.region == .favoured }.count
        let what = models > 1
            ? "\(placed.count) points from \(models) models"
            : "\(placed.count) residues"
        // **THE BASIS IS NOT IN THIS CAPTION ANY MORE.** Marc,
        // 2026-12-09: remove *"not molprobity..."* from the Ramachandran
        // panel. `Ramachandran.basis` still says what the regions are and
        // `isMolProbityEquivalent` is still false — what moved is WHERE a
        // reader is told: the help page's Ramachandran entry, in
        // `HelpContent.panels`, which is one click from the canvas and
        // does not repeat itself under every plot.
        return "\(what) · \(favoured) favoured · "
            + "\(outliers) outlier\(outliers == 1 ? "" : "s")"
    }
}
