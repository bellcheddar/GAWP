import Foundation
import simd
import GAWPData
import GAWPGrammar

/// **SEPARATE OBJECTS.** Marc's decision of 2027-01-01, on the eight
/// corpus sentences that split a structure by chain, tile what was split
/// and combine it again: *build separate objects, as the other programs
/// have* — each chain a thing with its own place.
///
/// What an object is here, and is not:
///
/// - **It is a chain's atoms, and it is addressed as that chain.** PyMOL
///   names each new object and ChimeraX numbers it; a later line then
///   depends on a name only the split made, and deleting the split
///   orphans it. §7.3 says every script line is self-contained, so no
///   name is made: after `split atoms by chain`, chain E is `chain E`.
/// - **It has a place of its own**, which `tile` gives it. That is a
///   change of coordinates, so it goes where `mutate` and an alignment
///   inside one structure go: replayed from the file in script order
///   (`MutationDispatch`). `combine` is applied to the LIST, as `unalign`
///   is — it takes the splits and the tilings out, and the replay never
///   makes the move. What comes back is the file's numbers, bit for bit.
///
/// The state is the script. Nothing here is stored: which objects exist
/// at a statement is worked out from the statements before it.
public enum Objects {

    /// One object: a chain's atoms within what was split.
    public struct Part: Sendable {
        /// The chain's author identifier, as `chain E` selects it.
        public let chain: String
        public let atoms: Selection
        /// The phrase that selects it.
        public var phrase: String { "chain \(chain)" }
    }

    /// Whether a statement is `split … by chain`.
    public static func isSplit(_ st: Statement) -> Bool {
        st.verb == .split && st.modifiers.contains {
            $0.canonical.lowercased() == "by chain"
        }
    }

    /// The chains among `sel`, in the order the file has them. By the
    /// author's chain identifier, so a chain's ligand, its ions and its
    /// waters go with it — as they do in `chain E`, and as PyMOL's
    /// `split_chains` takes them.
    public static func byChain(_ sel: Selection, in s: Structure) -> [Part] {
        var order: [String] = []
        var members: [String: [Int]] = [:]
        for a in sel.atomIndices {
            let r = s.residues[Int(s.atoms.residueIndex[a])]
            let id = s.chains[r.chainIndex].authAsymID
            if members[id] == nil { order.append(id) }
            members[id, default: []].append(a)
        }
        return order.map {
            Part(chain: $0, atoms: Selection(universe: s.atomCount,
                                             atoms: members[$0] ?? []))
        }
    }

    /// Where `tile` puts each object.
    public struct Grid: Sendable {
        public let columns: Int
        public let rows: Int
        /// Centre to centre, in ångströms.
        public let pitch: Float
        /// One shift per part, in the order given.
        public let shifts: [SIMD3<Float>]
        /// The direction the columns run in, and the one the rows do.
        /// Kept because a symmetric assembly has no single widest
        /// direction: four chains about an axis are as wide one way as
        /// the other, and which pair of directions the arithmetic
        /// settles on is then its own business — so whoever wants to
        /// know asks the grid, and does not work it out again.
        public let across: SIMD3<Float>
        public let up: SIMD3<Float>
    }

    /// The broadest face of some atoms: across, and up.
    ///
    /// `up` is the one the opening camera is given when something is
    /// known about the structure — a duplex's axis, a kinase's N-lobe —
    /// and the shape decides the rest. See `PrincipalFrame` for why this
    /// is not the camera's own routine.
    static func broadestFace(_ points: [SIMD3<Float>],
                             up: SIMD3<Float>? = nil)
        -> (across: SIMD3<Float>, up: SIMD3<Float>) {
        guard let m = PrincipalFrame.broadest(points, up: up) else {
            return (SIMD3(1, 0, 0), SIMD3(0, 1, 0))
        }
        return (m.columns.0, m.columns.1)
    }

    /// A grid across the objects' broadest face — columns along the
    /// widest direction of all of them together, rows along the second,
    /// depth untouched — as near square as the count allows, filled in
    /// the file's order, and centred where the objects' own middle was.
    ///
    /// The pitch is the widest object's extent along either direction
    /// and a tenth more: no two objects can touch, and every cell is one
    /// size, so the eye reads a table and not a heap.
    ///
    /// Not the plane the view is turned to. A statement's effect may not
    /// depend on where the view happened to be when it was typed, or the
    /// script would not replay. It is the plane a structure is shown in
    /// when it opens, found from the atoms by the rule the camera uses;
    /// and a figure that is tiled and says nothing of its view is shown
    /// square to the grid (`Grid.across`, `Grid.up`).
    public static func grid(_ parts: [Part], in s: Structure) -> Grid? {
        guard parts.count >= 2 else { return nil }
        var all: [SIMD3<Float>] = []
        for p in parts {
            for a in p.atoms.atomIndices {
                all.append(SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a]))
            }
        }
        let face = broadestFace(all, up: LoadOrientation.upDirection(s))
        // Each object's extent in the face: (low, high) along each axis.
        var spans: [(u: ClosedRange<Float>, v: ClosedRange<Float>)] = []
        for p in parts {
            var lu = Float.greatestFiniteMagnitude, hu = -lu
            var lv = Float.greatestFiniteMagnitude, hv = -lv
            for a in p.atoms.atomIndices {
                let x = SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
                let u = simd_dot(x, face.across), v = simd_dot(x, face.up)
                lu = min(lu, u); hu = max(hu, u)
                lv = min(lv, v); hv = max(hv, v)
            }
            guard lu <= hu else { return nil }
            spans.append((lu...hu, lv...hv))
        }
        var widest: Float = 0
        var lu = spans[0].u.lowerBound, hu = spans[0].u.upperBound
        var lv = spans[0].v.lowerBound, hv = spans[0].v.upperBound
        for sp in spans {
            widest = max(widest, sp.u.upperBound - sp.u.lowerBound,
                         sp.v.upperBound - sp.v.lowerBound)
            lu = min(lu, sp.u.lowerBound); hu = max(hu, sp.u.upperBound)
            lv = min(lv, sp.v.lowerBound); hv = max(hv, sp.v.upperBound)
        }
        let pitch = widest * 1.1
        let columns = Int(Float(parts.count).squareRoot().rounded(.up))
        let rows = (parts.count + columns - 1) / columns
        var shifts: [SIMD3<Float>] = []
        for (i, sp) in spans.enumerated() {
            let column = Float(i % columns), row = Float(i / columns)
            let cellU = (lu + hu) / 2
                + (column - Float(columns - 1) / 2) * pitch
            let cellV = (lv + hv) / 2
                + (Float(rows - 1) / 2 - row) * pitch
            let ownU = (sp.u.lowerBound + sp.u.upperBound) / 2
            let ownV = (sp.v.lowerBound + sp.v.upperBound) / 2
            shifts.append(face.across * (cellU - ownU)
                          + face.up * (cellV - ownV))
        }
        return Grid(columns: columns, rows: rows, pitch: pitch,
                    shifts: shifts, across: face.across, up: face.up)
    }

    /// The view a tiled figure is shown by when its script names none:
    /// the grid's own directions, so the first object is top left.
    public static func view(across: SIMD3<Float>, up: SIMD3<Float>)
        -> simd_float3x3 {
        simd_float3x3(columns: (
            across, up, simd_normalize(simd_cross(across, up))))
    }

    /// What a split says it made: “2 objects: chain E (2899 atoms), chain
    /// I (171 atoms)”.
    public static func said(_ parts: [Part]) -> String {
        "\(parts.count) objects: " + parts.map {
            "\($0.phrase) (\($0.atoms.count) atoms)"
        }.joined(separator: ", ")
    }
}
