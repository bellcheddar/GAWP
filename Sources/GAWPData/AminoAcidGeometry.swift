import Foundation

/// **WHERE A MUTATED SIDECHAIN'S ATOMS GO — MEASURED, NOT RECALLED.**
///
/// Marc asked for `mutate residue 45 to alanine` on 2026-11-27 and chose
/// "ideal geometry, commonest rotamer" over borrowing a real sidechain. I
/// flagged the risk in asking: standard bond lengths, angles and rotamer
/// chi values written from memory are exactly the plausible-looking answer
/// R2 forbids, because nobody can check them offline.
///
/// **SO THEY ARE NOT FROM MEMORY.** Every number below was measured from
/// **66,847 residues in the 118 structure files committed to this
/// repository** — `fixtures/cif/` and `fixtures/pdb/` — and
/// `AminoAcidGeometryTests` measures them again from those same files on
/// every run. The table cannot drift from the data it came from, and anybody
/// can check it with the structures in the checkout. That is what makes
/// "ideal geometry" a claim rather than an assertion.
///
/// They agree with the values a crystallographer would expect, which is the
/// point: CA–CB 1.522 Å against Engh & Huber's 1.521, C–S 1.810 against
/// 1.808, aromatic C–C 1.386–1.392, C–O 1.417 for serine. Chi-1 at −65° for
/// almost every residue is the classic g− rotamer; valine's +175° and
/// serine's +65° are the two that differ, as they do in every rotamer
/// library.
///
/// **HOW AN ATOM IS PLACED.** Each row gives three atoms already in place
/// and three internal coordinates: the bond to the third, the angle at the
/// third, and the torsion about the second-to-third bond. `place` turns
/// those into Cartesian coordinates. The first row of every residue is `CB`
/// from `C`, `N`, `CA` with a torsion of −122°, and that single number is
/// what makes the residue L and not D — a sign error there produces a
/// mirror-image amino acid that looks perfectly reasonable in a picture.
///
/// **THE TORSION CONVENTION IS IUPAC**, the one a crystallographer reads:
/// φ ≈ −57° and ψ ≈ −47° in an α-helix. The script that measured these had
/// the opposite sign on its first run and reported +60/+43 for the helix in
/// 1CRN, which is how the convention came to be pinned rather than assumed.
/// `AminoAcidGeometryTests.helixSignsAreNegative` holds it.
///
/// **TWO ROWS ARE WORTH READING TWICE.** Arginine's `NH1` has a torsion
/// standard deviation of 44° against 2–6° everywhere else: the guanidinium
/// group is symmetric and refinement programs name its two nitrogens either
/// way round, so that spread is naming and not geometry. Asparagine's `OD1`
/// bond has an inflated spread for the same kind of reason — a handful of
/// outliers in the sample, not a real distribution.
///
/// It is NOT a rotamer library. There is one rotamer per residue here — the
/// commonest in the sample — and `Mutation` rotates about the chi bonds from
/// there to avoid clashes. A real library carries the backbone-dependent
/// distribution and its probabilities, and anything that needs those needs
/// Dunbrack's, which is not in this repository and cannot be fetched.
// **INTERNAL, not public.** `ReachabilityTests` is right that a public type
// no other module mentions is either dead or a feature nothing can reach:
// the geometry is reached through `Mutation`, which is in this module, and
// nothing outside needs the table itself — the provenance a caption wants
// travels in `Mutation.basis`. The tests see it through `@testable`.
// **PUBLIC BECAUSE ITS MEMBERS ALREADY WERE.** `code(for:)` and the
// sidechain builders have been declared `public static` since Phase 3
// inside an INTERNAL enum, so nothing outside this module could reach
// them — the module's own version of the commonest defect in this
// repository, code written for a caller it was never connected to. The
// sequence search needs `code(for:)` to read `PHENYLALANINE 129`, and
// the alternative was a second copy of the twenty names in GAWPStyle,
// which is how two tables come to disagree about aspartate.
public enum AminoAcidGeometry {

    /// One atom, and the three already-placed atoms it is built from.
    public struct Atom: Sendable, Equatable {
        public let name: String
        /// `a`, `b`, `c` — the torsion is a–b–c–this, the angle b–c–this,
        /// and the bond c–this.
        public let a: String, b: String, c: String
        public let bond: Float
        public let angle: Float
        public let torsion: Float
        /// Which chi this torsion is, or 0 when the torsion is rigid — a
        /// ring internal, a branch improper, or the CB that fixes chirality.
        /// Only the non-zero ones may be rotated to avoid a clash.
        public let chi: Int
        /// How many residues in the fixtures this row was measured from.
        /// Carried so a reader can tell 6,000 observations from 150.
        public let n: Int

        public init(_ name: String, from a: String, _ b: String, _ c: String,
                    bond: Float, angle: Float, torsion: Float,
                    chi: Int, n: Int) {
            self.name = name
            self.a = a; self.b = b; self.c = c
            self.bond = bond; self.angle = angle; self.torsion = torsion
            self.chi = chi; self.n = n
        }
    }

    /// The provenance line, for a figure caption and for the card.
    public static let basis =
        "sidechain built at geometry measured from the 118 committed "
        + "structures (66,847 residues); the commonest rotamer in that "
        + "sample, rotated about its chi bonds to avoid clashes"

    /// Build order per residue. The backbone — N, CA, C, O — is kept from
    /// the residue being replaced and never rebuilt.
    public static let build: [String: [Atom]] = [
        "ALA": [
            Atom("CB", from: "C", "N", "CA", bond: 1.522, angle: 110.1, torsion: -122.2, chi: 0, n: 5457),
        ],
        "ARG": [
            Atom("CB", from: "C", "N", "CA", bond: 1.529, angle: 110.5, torsion: -122.2, chi: 0, n: 2767),
            Atom("CG", from: "N", "CA", "CB", bond: 1.520, angle: 113.9, torsion: -65.1, chi: 1, n: 2703),
            Atom("CD", from: "CA", "CB", "CG", bond: 1.519, angle: 111.6, torsion: 175.5, chi: 2, n: 2696),
            Atom("NE", from: "CB", "CG", "CD", bond: 1.462, angle: 111.8, torsion: -175.7, chi: 3, n: 2694),
            Atom("CZ", from: "CG", "CD", "NE", bond: 1.335, angle: 124.2, torsion: -175.8, chi: 4, n: 2691),
            Atom("NH1", from: "CD", "NE", "CZ", bond: 1.330, angle: 120.8, torsion: -0.1, chi: 0, n: 2691),
            Atom("NH2", from: "NH1", "NE", "CZ", bond: 1.328, angle: 119.7, torsion: 180.0, chi: 0, n: 2691),
        ],
        "ASN": [
            Atom("CB", from: "C", "N", "CA", bond: 1.529, angle: 110.5, torsion: -122.6, chi: 0, n: 2883),
            Atom("CG", from: "N", "CA", "CB", bond: 1.517, angle: 112.6, torsion: -65.3, chi: 1, n: 2868),
            Atom("OD1", from: "CA", "CB", "CG", bond: 1.238, angle: 120.9, torsion: -24.6, chi: 2, n: 2867),
            Atom("ND2", from: "OD1", "CB", "CG", bond: 1.326, angle: 116.7, torsion: -179.8, chi: 0, n: 2867),
        ],
        "ASP": [
            Atom("CB", from: "C", "N", "CA", bond: 1.532, angle: 110.4, torsion: -122.3, chi: 0, n: 3328),
            Atom("CG", from: "N", "CA", "CB", bond: 1.520, angle: 113.0, torsion: -65.3, chi: 1, n: 3299),
            Atom("OD1", from: "CA", "CB", "CG", bond: 1.249, angle: 119.0, torsion: -15.4, chi: 2, n: 3298),
            Atom("OD2", from: "OD1", "CB", "CG", bond: 1.250, angle: 118.2, torsion: 179.9, chi: 0, n: 3298),
        ],
        "CYS": [
            Atom("CB", from: "C", "N", "CA", bond: 1.529, angle: 110.1, torsion: -121.9, chi: 0, n: 1129),
            Atom("SG", from: "N", "CA", "CB", bond: 1.810, angle: 113.6, torsion: -65.0, chi: 1, n: 1127),
        ],
        "GLN": [
            Atom("CB", from: "C", "N", "CA", bond: 1.528, angle: 110.4, torsion: -122.2, chi: 0, n: 2404),
            Atom("CG", from: "N", "CA", "CB", bond: 1.519, angle: 113.7, torsion: -65.2, chi: 1, n: 2382),
            Atom("CD", from: "CA", "CB", "CG", bond: 1.518, angle: 112.4, torsion: 175.3, chi: 2, n: 2380),
            Atom("OE1", from: "CB", "CG", "CD", bond: 1.233, angle: 120.9, torsion: 55.2, chi: 3, n: 2379),
            Atom("NE2", from: "OE1", "CG", "CD", bond: 1.326, angle: 116.9, torsion: -180.0, chi: 0, n: 2379),
        ],
        "GLU": [
            Atom("CB", from: "C", "N", "CA", bond: 1.529, angle: 110.4, torsion: -122.1, chi: 0, n: 3975),
            Atom("CG", from: "N", "CA", "CB", bond: 1.523, angle: 114.0, torsion: -64.9, chi: 1, n: 3898),
            Atom("CD", from: "CA", "CB", "CG", bond: 1.522, angle: 113.0, torsion: -175.4, chi: 2, n: 3888),
            Atom("OE1", from: "CB", "CG", "CD", bond: 1.249, angle: 118.7, torsion: -4.4, chi: 3, n: 3888),
            Atom("OE2", from: "OE1", "CG", "CD", bond: 1.250, angle: 118.0, torsion: -179.8, chi: 0, n: 3888),
        ],
        "HIS": [
            Atom("CB", from: "C", "N", "CA", bond: 1.532, angle: 110.4, torsion: -122.1, chi: 0, n: 1442),
            Atom("CG", from: "N", "CA", "CB", bond: 1.501, angle: 113.3, torsion: -65.2, chi: 1, n: 1437),
            Atom("ND1", from: "CA", "CB", "CG", bond: 1.381, angle: 122.8, torsion: 84.9, chi: 2, n: 1437),
            Atom("CD2", from: "ND1", "CB", "CG", bond: 1.361, angle: 130.3, torsion: 179.9, chi: 0, n: 1437),
            Atom("CE1", from: "CB", "CG", "ND1", bond: 1.332, angle: 108.4, torsion: 180.0, chi: 0, n: 1437),
            Atom("NE2", from: "CG", "ND1", "CE1", bond: 1.326, angle: 108.9, torsion: -0.1, chi: 0, n: 1437),
        ],
        "ILE": [
            Atom("CB", from: "C", "N", "CA", bond: 1.543, angle: 111.0, torsion: -122.3, chi: 0, n: 4134),
            Atom("CG1", from: "N", "CA", "CB", bond: 1.531, angle: 110.2, torsion: -64.6, chi: 1, n: 4121),
            Atom("CG2", from: "CG1", "CA", "CB", bond: 1.527, angle: 110.5, torsion: -122.3, chi: 0, n: 4121),
            Atom("CD1", from: "CA", "CB", "CG1", bond: 1.521, angle: 113.3, torsion: 174.9, chi: 2, n: 4121),
        ],
        "LEU": [
            Atom("CB", from: "C", "N", "CA", bond: 1.530, angle: 110.1, torsion: -122.0, chi: 0, n: 6098),
            Atom("CG", from: "N", "CA", "CB", bond: 1.528, angle: 116.4, torsion: -65.0, chi: 1, n: 6075),
            Atom("CD1", from: "CA", "CB", "CG", bond: 1.521, angle: 110.3, torsion: 175.1, chi: 2, n: 6073),
            Atom("CD2", from: "CD1", "CB", "CG", bond: 1.521, angle: 110.2, torsion: 122.2, chi: 0, n: 6073),
        ],
        "LYS": [
            Atom("CB", from: "C", "N", "CA", bond: 1.530, angle: 110.4, torsion: -122.1, chi: 0, n: 4125),
            Atom("CG", from: "N", "CA", "CB", bond: 1.522, angle: 113.9, torsion: -65.0, chi: 1, n: 4026),
            Atom("CD", from: "CA", "CB", "CG", bond: 1.527, angle: 111.5, torsion: -175.7, chi: 2, n: 4016),
            Atom("CE", from: "CB", "CG", "CD", bond: 1.529, angle: 111.6, torsion: 175.7, chi: 3, n: 4010),
            Atom("NZ", from: "CG", "CD", "CE", bond: 1.493, angle: 111.7, torsion: 176.4, chi: 4, n: 4006),
        ],
        "MET": [
            Atom("CB", from: "C", "N", "CA", bond: 1.527, angle: 110.4, torsion: -122.1, chi: 0, n: 1543),
            Atom("CG", from: "N", "CA", "CB", bond: 1.516, angle: 113.4, torsion: -65.1, chi: 1, n: 1528),
            Atom("SD", from: "CA", "CB", "CG", bond: 1.802, angle: 112.0, torsion: -175.3, chi: 2, n: 1528),
            Atom("CE", from: "CB", "CG", "SD", bond: 1.789, angle: 100.8, torsion: -64.7, chi: 3, n: 1527),
        ],
        "PHE": [
            Atom("CB", from: "C", "N", "CA", bond: 1.530, angle: 110.3, torsion: -122.1, chi: 0, n: 2593),
            Atom("CG", from: "N", "CA", "CB", bond: 1.506, angle: 113.5, torsion: -64.7, chi: 1, n: 2578),
            Atom("CD1", from: "CA", "CB", "CG", bond: 1.389, angle: 120.5, torsion: 85.1, chi: 2, n: 2578),
            Atom("CD2", from: "CD1", "CB", "CG", bond: 1.388, angle: 120.4, torsion: -179.8, chi: 0, n: 2578),
            Atom("CE1", from: "CB", "CG", "CD1", bond: 1.392, angle: 120.6, torsion: -179.8, chi: 0, n: 2578),
            Atom("CE2", from: "CB", "CG", "CD2", bond: 1.392, angle: 120.6, torsion: 179.8, chi: 0, n: 2578),
            Atom("CZ", from: "CG", "CD1", "CE1", bond: 1.386, angle: 119.9, torsion: 0.0, chi: 0, n: 2578),
        ],
        "SER": [
            Atom("CB", from: "C", "N", "CA", bond: 1.528, angle: 110.3, torsion: -122.1, chi: 0, n: 4228),
            Atom("OG", from: "N", "CA", "CB", bond: 1.417, angle: 110.6, torsion: 64.8, chi: 1, n: 4211),
        ],
        "THR": [
            Atom("CB", from: "C", "N", "CA", bond: 1.543, angle: 110.8, torsion: -121.8, chi: 0, n: 4080),
            Atom("OG1", from: "N", "CA", "CB", bond: 1.431, angle: 108.9, torsion: -55.7, chi: 1, n: 4069),
            Atom("CG2", from: "OG1", "CA", "CB", bond: 1.521, angle: 111.2, torsion: -120.6, chi: 0, n: 4069),
        ],
        "TRP": [
            Atom("CB", from: "C", "N", "CA", bond: 1.530, angle: 110.5, torsion: -122.8, chi: 0, n: 1000),
            Atom("CG", from: "N", "CA", "CB", bond: 1.499, angle: 113.8, torsion: -64.7, chi: 1, n: 999),
            Atom("CD1", from: "CA", "CB", "CG", bond: 1.364, angle: 126.6, torsion: 94.5, chi: 2, n: 999),
            Atom("CD2", from: "CD1", "CB", "CG", bond: 1.427, angle: 126.5, torsion: -180.0, chi: 0, n: 999),
            Atom("NE1", from: "CB", "CG", "CD1", bond: 1.372, angle: 109.7, torsion: 180.0, chi: 0, n: 999),
            Atom("CE2", from: "CG", "CD1", "NE1", bond: 1.363, angle: 109.0, torsion: 0.0, chi: 0, n: 999),
            Atom("CE3", from: "CB", "CG", "CD2", bond: 1.399, angle: 134.1, torsion: -0.0, chi: 0, n: 999),
            Atom("CZ2", from: "CD1", "NE1", "CE2", bond: 1.396, angle: 130.0, torsion: -180.0, chi: 0, n: 999),
            Atom("CZ3", from: "CG", "CD2", "CE3", bond: 1.392, angle: 118.5, torsion: -179.9, chi: 0, n: 999),
            Atom("CH2", from: "CD2", "CE3", "CZ3", bond: 1.400, angle: 121.1, torsion: 0.0, chi: 0, n: 999),
        ],
        "TYR": [
            Atom("CB", from: "C", "N", "CA", bond: 1.531, angle: 110.4, torsion: -122.0, chi: 0, n: 2216),
            Atom("CG", from: "N", "CA", "CB", bond: 1.512, angle: 113.4, torsion: -65.0, chi: 1, n: 2213),
            Atom("CD1", from: "CA", "CB", "CG", bond: 1.393, angle: 120.7, torsion: 84.5, chi: 2, n: 2213),
            Atom("CD2", from: "CD1", "CB", "CG", bond: 1.392, angle: 120.6, torsion: 180.0, chi: 0, n: 2213),
            Atom("CE1", from: "CB", "CG", "CD1", bond: 1.391, angle: 120.9, torsion: 180.0, chi: 0, n: 2213),
            Atom("CE2", from: "CB", "CG", "CD2", bond: 1.391, angle: 120.8, torsion: -179.9, chi: 0, n: 2213),
            Atom("CZ", from: "CG", "CD1", "CE1", bond: 1.386, angle: 119.6, torsion: -0.0, chi: 0, n: 2213),
            Atom("OH", from: "CD1", "CE1", "CZ", bond: 1.376, angle: 119.8, torsion: -180.0, chi: 0, n: 2213),
        ],
        "VAL": [
            Atom("CB", from: "C", "N", "CA", bond: 1.542, angle: 111.0, torsion: -122.4, chi: 0, n: 5388),
            Atom("CG1", from: "N", "CA", "CB", bond: 1.522, angle: 110.7, torsion: 175.4, chi: 1, n: 5383),
            Atom("CG2", from: "CG1", "CA", "CB", bond: 1.521, angle: 110.4, torsion: 122.6, chi: 0, n: 5383),
        ],
        // **GLYCINE HAS NO SIDECHAIN**, not even a CB, so its
        // entry is empty rather than absent: absent would read as
        // "not supported" and send `mutate … to glycine` to the
        // refusal path, which is the wrong answer to the
        // commonest mutation in the literature after alanine.
        "GLY": [],
    ]

    /// **PROLINE IS NOT HERE, AND THAT IS A REFUSAL AND NOT AN OMISSION.**
    ///
    /// Its sidechain closes back onto the backbone nitrogen, so building one
    /// means changing the backbone: the N loses its hydrogen, φ is confined
    /// to about −60°, and the preceding residue's carbonyl has to be able to
    /// live with it. A tool that placed three carbons and called the result
    /// a proline would be handing a crystallographer a residue whose
    /// backbone it had not touched.
    ///
    /// Mutating AWAY from proline is fine and is allowed: the ring is
    /// deleted like any other sidechain.
    public static let notBuildable: Set<String> = ["PRO"]

    /// The three-letter code for a name a user typed, or nil.
    ///
    /// Full names as well as codes, because `mutate residue 45 to alanine`
    /// is what somebody says and `to ALA` is what they type when they are in
    /// a hurry.
    public static func code(for name: String) -> String? {
        let t = name.uppercased().trimmingCharacters(in: .whitespaces)
        if build[t] != nil || t == "PRO" { return t }
        return fullNames[t.lowercased()]
    }

    static let fullNames: [String: String] = [
        "alanine": "ALA", "arginine": "ARG", "asparagine": "ASN",
        "aspartate": "ASP", "aspartic acid": "ASP", "cysteine": "CYS",
        "glutamine": "GLN", "glutamate": "GLU", "glutamic acid": "GLU",
        "glycine": "GLY", "histidine": "HIS", "isoleucine": "ILE",
        "leucine": "LEU", "lysine": "LYS", "methionine": "MET",
        "phenylalanine": "PHE", "proline": "PRO", "serine": "SER",
        "threonine": "THR", "tryptophan": "TRP", "tyrosine": "TYR",
        "valine": "VAL",
    ]

    /// **ONE ATOM FROM THREE, by internal coordinates.**
    ///
    /// The standard construction — the one every builder and every
    /// refinement program uses. Written out rather than taken from a
    /// library because there is no library here, and because the sign of
    /// the torsion is the whole correctness question: get it wrong and
    /// every sidechain is a mirror image of itself, which looks right.
    ///
    /// IUPAC sign: positive torsion is clockwise when looking from b to c.
    public static func place(a: SIMD3<Float>, b: SIMD3<Float>,
                             c: SIMD3<Float>,
                             bond: Float, angle: Float,
                             torsion: Float) -> SIMD3<Float> {
        let rad = Float.pi / 180
        let bc = normalise(c - b)
        // **`b - a`, NOT `a - b`.** Negating this negates the frame's other
        // two axes with it, which maps the torsion to torsion + 180 — the
        // bond and the angle still come out exactly right, so the atom is
        // in a perfectly plausible place and the rotamer is the wrong one.
        // Measured on the first run of
        // `AminoAcidGeometryTests.placeAndMeasureAgree`: placed at -120,
        // measured at +60, all the way round the circle.
        let n = normalise(cross(b - a, bc))
        let m = cross(n, bc)
        // In the frame at c: bc is the local -x, n the local z.
        let d2 = SIMD3<Float>(-bond * cos(angle * rad),
                              bond * sin(angle * rad) * cos(torsion * rad),
                              bond * sin(angle * rad) * sin(torsion * rad))
        return c + d2.x * bc + d2.y * m + d2.z * n
    }

    /// **THE WHOLE SIDECHAIN, from a backbone and a set of chi angles.**
    ///
    /// `chis` overrides the table's torsion for the chi it names, which is
    /// what makes two things possible: `Mutation` rotating about a chi bond
    /// to escape a clash, and the test that rebuilds a REAL residue from its
    /// own measured chis and compares every atom to where it actually is.
    /// That test is the only check that catches a wrong parent, a wrong
    /// angle or a flipped torsion sign, and it would not be writable if the
    /// chis were fixed in the table.
    ///
    /// Returns nil when the backbone is incomplete — a residue with no CA
    /// cannot carry a sidechain, and guessing one onto half a backbone is
    /// how a disordered loop acquires invented atoms.
    public static func sidechain(residue: String,
                                 backbone: [String: SIMD3<Float>],
                                 chis: [Int: Float] = [:])
        -> [(name: String, position: SIMD3<Float>)]? {
        guard let rows = build[residue.uppercased()] else { return nil }
        guard backbone["N"] != nil, backbone["CA"] != nil,
              backbone["C"] != nil else { return nil }
        var at = backbone
        var out: [(name: String, position: SIMD3<Float>)] = []
        for row in rows {
            guard let a = at[row.a], let b = at[row.b], let c = at[row.c]
            else { return nil }
            let t = row.chi > 0 ? (chis[row.chi] ?? row.torsion) : row.torsion
            let p = place(a: a, b: b, c: c, bond: row.bond,
                          angle: row.angle, torsion: t)
            at[row.name] = p
            out.append((row.name, p))
        }
        return out
    }

    /// Which chi angles a residue type has, ascending.
    public static func chis(of residue: String) -> [Int] {
        (build[residue.uppercased()] ?? []).map(\.chi).filter { $0 > 0 }
            .sorted()
    }

    /// The torsion a–b–c–d, in degrees, IUPAC sign.
    ///
    /// Here as well as in `Measure` because this module must be able to
    /// check its own arithmetic: `place` and this function are inverses, and
    /// a test that builds an atom at a stated torsion and measures it back
    /// is the only check that catches a sign error in either.
    public static func torsion(_ a: SIMD3<Float>, _ b: SIMD3<Float>,
                               _ c: SIMD3<Float>, _ d: SIMD3<Float>)
        -> Float {
        let b1 = b - a, b2 = c - b, b3 = d - c
        let n1 = normalise(cross(b1, b2))
        let n2 = normalise(cross(b2, b3))
        let m = cross(n1, normalise(b2))
        return -atan2(dot(m, n2), dot(n1, n2)) * 180 / Float.pi
    }

    static func normalise(_ v: SIMD3<Float>) -> SIMD3<Float> {
        let n = (v * v).sum().squareRoot()
        return n > 0 ? v / n : v
    }
    static func cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(a.y * b.z - a.z * b.y,
              a.z * b.x - a.x * b.z,
              a.x * b.y - a.y * b.x)
    }
    static func dot(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        (a * b).sum()
    }
}
