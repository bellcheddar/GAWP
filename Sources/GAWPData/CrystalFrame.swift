// Fractional ↔ Cartesian, and the crystallographic mates
// (`SYMMETRY_MAPS.md` §1.1).
//
// A space group's operators act on FRACTIONAL coordinates; atoms are stored
// in angstroms. So placing a symmetry mate is: Cartesian → fractional →
// operator → fractional → Cartesian, and the matrix between the two frames
// is the cell.
//
// **THE CONVENTION IS THE PDB'S**, stated rather than assumed, because the
// alternative conventions differ by a rotation and a figure built in one and
// measured in the other is wrong by exactly that rotation:
//
//   a along x
//   b in the xy-plane
//   c completing a right-handed set
//
// Two checks keep this honest without a second implementation to compare
// against: the determinant of the matrix must equal the cell volume computed
// from the analytic formula, and a Cartesian position taken to fractional
// and back must return where it started.

import Foundation
import simd

/// The cell as a pair of 3×3 matrices.
///
/// **INTERNAL, because nothing outside this module needs it.**
/// `SymmetryExpander` is the public door; `ReachabilityTests` asked why a
/// public type no other module names was public, and the honest answer was
/// that it should not be. It becomes public the day the renderer draws a
/// unit-cell box and needs the frame to place it.
struct CrystalFrame: Sendable {
    /// Fractional → Cartesian. Columns are the cell vectors in angstroms.
    let toCartesian: simd_double3x3
    /// Cartesian → fractional.
    let toFractional: simd_double3x3
    let cell: UnitCell

    /// **THE ANALYTIC VOLUME**, which the matrix determinant must match.
    /// They are computed two different ways on purpose.
    var volume: Double {
        let (ca, cb, cg) = (cos(rad(cell.alpha)), cos(rad(cell.beta)),
                            cos(rad(cell.gamma)))
        let inner = 1 - ca * ca - cb * cb - cg * cg + 2 * ca * cb * cg
        return cell.a * cell.b * cell.c * (inner > 0 ? inner.squareRoot() : 0)
    }

    private static func rad(_ d: Double) -> Double { d * .pi / 180 }
    private func rad(_ d: Double) -> Double { Self.rad(d) }

    init?(cell: UnitCell) {
        guard cell.a > 0, cell.b > 0, cell.c > 0 else { return nil }
        let (al, be, ga) = (Self.rad(cell.alpha), Self.rad(cell.beta),
                            Self.rad(cell.gamma))
        let (ca, cb, cg) = (cos(al), cos(be), cos(ga))
        let sg = sin(ga)
        guard abs(sg) > 1e-9 else { return nil }
        let inner = 1 - ca * ca - cb * cb - cg * cg + 2 * ca * cb * cg
        guard inner > 0 else { return nil }
        let v = cell.a * cell.b * cell.c * inner.squareRoot()
        // Columns, PDB convention.
        let col0 = SIMD3<Double>(cell.a, 0, 0)
        let col1 = SIMD3<Double>(cell.b * cg, cell.b * sg, 0)
        let col2 = SIMD3<Double>(cell.c * cb,
                                 cell.c * (ca - cb * cg) / sg,
                                 v / (cell.a * cell.b * sg))
        let m = simd_double3x3(columns: (col0, col1, col2))
        self.toCartesian = m
        self.toFractional = m.inverse
        self.cell = cell
    }

    func fractional(_ p: SIMD3<Double>) -> SIMD3<Double> {
        toFractional * p
    }

    func cartesian(_ f: SIMD3<Double>) -> SIMD3<Double> {
        toCartesian * f
    }

    /// One symmetry operator as a Cartesian transform, so it can go straight
    /// into the instance list the renderer already draws.
    ///
    /// `shift` is the lattice translation in whole cells — §1.2's per-instance
    /// provenance is "symop k + lattice translation (u,v,w)", and without it
    /// a mate across a cell boundary cannot be placed at all.
    func cartesianTransform(of op: Symop,
                                   shift: SIMD3<Int> = .zero) -> Transform {
        // **THE IDENTITY IS RETURNED EXACTLY, not computed.**
        //
        // `M · I · M⁻¹` in Float is the identity to about 1e-7 and not bit
        // for bit, and `Transform.isIdentity` is an exact comparison — which
        // is not pedantry: `SceneRenderer.build` decides whether to instance
        // a structure AT ALL by `list.contains(where: { !$0.isIdentity })`,
        // so a rounded identity would make every crystal draw as an instanced
        // scene with one copy. Found by the test for it rather than by the
        // figure, which would have looked identical.
        if op.isIdentity, shift == .zero { return .identity }
        // R_cart = M · R_frac · M⁻¹, t_cart = M · (t_frac + shift).
        // `simd_double3x3` takes COLUMNS; the operator holds rows, so this
        // is the transpose of the obvious call. Getting it the wrong way
        // round transposes the rotation, which for a 2-fold is invisible and
        // for a 3-fold screw puts the copy in the wrong place.
        let r = simd_double3x3(columns: (
            SIMD3(op.rows[0][0], op.rows[1][0], op.rows[2][0]),
            SIMD3(op.rows[0][1], op.rows[1][1], op.rows[2][1]),
            SIMD3(op.rows[0][2], op.rows[1][2], op.rows[2][2])))
        let cart = toCartesian * r * toFractional
        let tf = SIMD3<Double>(op.translation[0].value + Double(shift.x),
                               op.translation[1].value + Double(shift.y),
                               op.translation[2].value + Double(shift.z))
        let t = toCartesian * tf
        // `Transform` holds nine ROW-MAJOR floats; `simd_double3x3` is
        // indexed [column][row], so cart[c][r] fills row r column c.
        return Transform(
            rotation: [Float(cart[0][0]), Float(cart[1][0]), Float(cart[2][0]),
                       Float(cart[0][1]), Float(cart[1][1]), Float(cart[2][1]),
                       Float(cart[0][2]), Float(cart[1][2]), Float(cart[2][2])],
            translation: SIMD3<Float>(Float(t.x), Float(t.y), Float(t.z)))
    }
}

public enum SymmetryExpander {

    /// **THE MATES, as instances rather than atoms** — `SYMMETRY_MAPS.md`
    /// §1.2: "instances are an orthogonal axis, not a third hierarchy
    /// level", so a mate is a transform plus a label and never a new
    /// structure.
    ///
    /// Returns the identity first, then every operator and lattice shift
    /// whose copy comes within `within` angstroms of the asymmetric unit.
    /// **The identity is never counted as a mate of itself**, and an
    /// operator that maps the ASU onto itself — a special position — is
    /// dropped, because drawing a copy on top of the original is how a
    /// viewer makes a monomer look like a dimer.
    public static func mates(of s: Structure,
                            within radius: Double = 5.0,
                            cells: Int = 1) throws -> [AssemblyInstance] {
        guard let cell = s.cell else { return [] }
        guard let frame = CrystalFrame(cell: cell) else { return [] }
        guard let group = s.spaceGroupName else { return [] }
        let ops = try Symop.operators(ofSpaceGroup: group)
        guard s.atoms.count > 0 else { return [] }

        // The ASU's own extent, for the cheap rejection below.
        var lo = SIMD3<Double>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Double>(repeating: -.greatestFiniteMagnitude)
        var points: [SIMD3<Double>] = []
        points.reserveCapacity(s.atoms.count)
        for i in 0..<s.atoms.count {
            let p = SIMD3<Double>(Double(s.atoms.x[i]), Double(s.atoms.y[i]),
                                  Double(s.atoms.z[i]))
            points.append(p)
            lo = simd_min(lo, p)
            hi = simd_max(hi, p)
        }

        // One grid over the asymmetric unit, queried by every candidate.
        // `NeighbourGrid` asserts the query radius is no larger than its
        // cell, so the cell IS the radius.
        let grid = NeighbourGrid(x: s.atoms.x, y: s.atoms.y, z: s.atoms.z,
                                 atoms: Array(0..<s.atoms.count),
                                 cellSize: Float(radius))

        var out: [AssemblyInstance] = [AssemblyExpander.identity()]
        let asymIDs = Array(Set(s.chains.map(\.labelAsymID))).sorted()
        for (k, op) in ops.enumerated() {
            for u in -cells...cells {
                for v in -cells...cells {
                    for w in -cells...cells {
                        let shift = SIMD3<Int>(u, v, w)
                        if k == 0, shift == .zero { continue }
                        let t = frame.cartesianTransform(of: op, shift: shift)
                        // Bounding-box rejection first: a copy whose box is
                        // further than the radius cannot have a close atom.
                        var clo = SIMD3<Double>(repeating: .greatestFiniteMagnitude)
                        var chi = SIMD3<Double>(repeating: -.greatestFiniteMagnitude)
                        for corner in corners(lo: lo, hi: hi) {
                            let m = t.apply(x: Float(corner.x),
                                            y: Float(corner.y),
                                            z: Float(corner.z))
                            let d = SIMD3<Double>(Double(m.x), Double(m.y),
                                                  Double(m.z))
                            clo = simd_min(clo, d)
                            chi = simd_max(chi, d)
                        }
                        let gap = simd_max(simd_max(lo - chi, clo - hi),
                                           SIMD3<Double>(repeating: 0))
                        if simd_length(gap) > radius { continue }
                        // **AND THEN THE ATOMS, because the box is not the
                        // molecule.** The box test above is a prefilter: a
                        // bounding box can come within 5 Å while no pair of
                        // atoms does, and reporting that as "16 mates within
                        // 5 Å" is a claim about the crystal that the
                        // measurement does not support. Same class of error
                        // as every message corrected today, in a number
                        // rather than a sentence.
                        if !anyAtomWithin(radius, of: grid, under: t,
                                          points: points) { continue }
                        // **AND IT MUST NOT LAND ON THE ORIGINAL.** A
                        // special position maps the ASU onto itself; a copy
                        // drawn there doubles every atom and reads as a real
                        // dimer.
                        if landsOnItself(points: points, transform: t) { continue }
                        let name = "symop \(k + 1)"
                            + (shift == .zero
                               ? "" : " + lattice (\(u),\(v),\(w))")
                        out.append(AssemblyInstance(transform: t,
                                                    asymIDs: asymIDs,
                                                    provenance: name))
                    }
                }
            }
        }
        return out
    }

    /// True when any atom of the transformed copy comes within `radius` of
    /// an atom of the original. Stops at the first one: the question is
    /// whether this mate is a neighbour, not how many contacts it makes.
    private static func anyAtomWithin(_ radius: Double,
                                      of grid: NeighbourGrid,
                                      under t: Transform,
                                      points: [SIMD3<Double>]) -> Bool {
        for p in points {
            let m = t.apply(x: Float(p.x), y: Float(p.y), z: Float(p.z))
            if !grid.neighbours(ofX: m.x, m.y, m.z,
                                radius: Float(radius)).isEmpty {
                return true
            }
        }
        return false
    }

    /// **THE FROZEN RECORD** — `SYMMETRY_MAPS.md` §1.3: *"`symmetry mates
    /// within 5 Å` resolves to a specific operator-and-translation set, and
    /// that freezes."*
    ///
    /// Deterministic from the file, so why freeze it at all? Because the
    /// **THE OPERATOR A PROVENANCE NAMES, SPELLED OUT.**
    ///
    /// `symop 8` is GAWP's own index into `Symop.operators(ofSpaceGroup:)`,
    /// and 1HHO's own CIF calls the SAME operation `7_555` — the deposited
    /// assembly's `pdbx_struct_oper_list` row reads
    /// `2 'crystal symmetry operation' 7_555 y,x,-z`. So the number GAWP
    /// printed beside "in the assembly" was a number a crystallographer
    /// would look up and not find: operator 8 of P4₁2₁2 in the file's
    /// numbering is a different operation. The index cannot simply be
    /// renumbered — the frozen record in `frozenRecord(of:within:)` writes
    /// it, `GRAMMAR.md` §6 freezes what a figure records, and a published
    /// figure's record must not change meaning under it.
    ///
    /// So the triplet is ADDED where a person reads it, and the token stays
    /// what it was: `symop 8 (y,x,-z)` is unambiguous whatever either
    /// numbering says, which is the point of printing an operator at all.
    /// One function, because the CLI, the app's symmetry card and the
    /// frozen-record reader would otherwise each parse this string.
    public static func spelled(_ provenance: String,
                               of s: Structure) -> String {
        let parts = provenance.components(separatedBy: " + lattice ")
        let token = parts[0].replacingOccurrences(of: "symop ", with: "")
        guard let k = Int(token),
              let group = s.spaceGroupName,
              let ops = try? Symop.operators(ofSpaceGroup: group),
              k >= 1, k <= ops.count
        else { return provenance }
        let triplet = ops[k - 1].triplet
        return "symop \(k) (\(triplet))"
            + (parts.count > 1 ? " + lattice \(parts[1])" : "")
    }

    /// ATOMS can move: `mutate` is the one verb that changes coordinates,
    /// and a figure published with eight neighbours must not come back with
    /// seven because a sidechain was replaced. The set is a claim about the
    /// structure as it was when the sentence ran.
    ///
    /// §1.3's own shape: the count, the operators, the translations.
    public static func frozenRecord(of s: Structure,
                                    within radius: Double) -> String? {
        guard let mates = try? mates(of: s, within: radius) else { return nil }
        let generated = mates.dropFirst()
        guard !generated.isEmpty else { return nil }
        // `symop 2 + lattice (1,0,0)` is the provenance each instance
        // carries; the record groups them the way §1.3 writes it.
        var symops: [String] = []
        var shifts: [String] = []
        for m in generated {
            let parts = m.provenance.components(separatedBy: " + lattice ")
            let op = parts[0].replacingOccurrences(of: "symop ", with: "")
            if !symops.contains(op) { symops.append(op) }
            let shift = parts.count > 1 ? parts[1] : "(0,0,0)"
            if !shifts.contains(shift) { shifts.append(shift) }
        }
        let n = generated.count
        return "\(n) mate\(n == 1 ? "" : "s") · symops "
            + symops.sorted().joined(separator: ",")
            + " · translations " + shifts.joined(separator: ",")
    }

    private static func corners(lo: SIMD3<Double>,
                                hi: SIMD3<Double>) -> [SIMD3<Double>] {
        var c: [SIMD3<Double>] = []
        for x in [lo.x, hi.x] {
            for y in [lo.y, hi.y] {
                for z in [lo.z, hi.z] { c.append(SIMD3(x, y, z)) }
            }
        }
        return c
    }

    /// True when the transform maps the structure onto itself — every
    /// transformed atom sits on an original one.
    private static func landsOnItself(points: [SIMD3<Double>],
                                      transform t: Transform) -> Bool {
        // A sample is enough: if the first few atoms all land on an original
        // atom, the operator is a self-map. Checking all of them against all
        // of them is O(n²) for an answer the sample gives.
        let sample = stride(from: 0, to: points.count,
                            by: max(1, points.count / 24)).prefix(24)
        for i in sample {
            let p = points[i]
            let m = t.apply(x: Float(p.x), y: Float(p.y), z: Float(p.z))
            let q = SIMD3<Double>(Double(m.x), Double(m.y), Double(m.z))
            var onTop = false
            for other in points where simd_distance(q, other) < 0.1 {
                onTop = true
                break
            }
            if !onTop { return false }
        }
        return true
    }
}
