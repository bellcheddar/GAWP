// `colour NOUN by PROPERTY` — the half of the colour verb that drew nothing.
//
// The grammar accepts eighteen properties for `colour by`. Every one of them
// parsed, applied cleanly, recorded itself in the script, and **rendered a
// uniform grey**: nothing in either front end read `byProperty` back out.
//
// `colour the protein by chain` is among the most-used operations in the
// field, and a figure that claims to be coloured by chain while showing one
// colour is the R2 failure this project keeps rediscovering — the script says
// one thing, the image says another, and only the script is checked.
//
// WHAT IS COMPUTABLE FROM A STRUCTURE ALONE is implemented here. The rest need
// data a coordinate file does not carry — a conservation alignment, a PAE
// matrix, an electrostatics solve — and they say so rather than quietly
// colouring everything one colour, which is how this was missed in the first
// place.

import Foundation
import GAWPData

public enum ColourScheme {

    /// A palette index per atom, or nil if the property needs data that a
    /// structure does not carry.
    ///
    /// Index 0 is reserved for "unset" throughout the renderer, so every
    /// scheme starts at 1 — an off-by-one here would silently paint the first
    /// chain, or the first element, with the default grey and look like a
    /// rendering bug rather than an indexing one.
    public static func indices(for property: String,
                               in structure: Structure) -> [UInt8]? {
        let n = structure.atomCount
        guard n > 0 else { return [] }
        switch normalise(property) {
        case "chain":       return byChain(structure)
        case "element":     return byElement(structure)
        case "b-factor":    return ramp(structure.atoms.bFactor, count: n)
        case "occupancy":   return ramp(structure.atoms.occupancy, count: n)
        default:            return nil
        }
    }

    /// Properties this version can draw. Anything else is reported rather than
    /// drawn wrong.
    public static let supported = ["chain", "element", "b-factor", "occupancy"]

    public static func canDraw(_ property: String) -> Bool {
        supported.contains(normalise(property))
    }

    static func normalise(_ p: String) -> String {
        let t = p.lowercased().trimmingCharacters(in: .whitespaces)
        return t == "bfactor" ? "b-factor" : t
    }

    /// One hue per chain, in the order the chains first appear.
    ///
    /// Appearance order rather than alphabetical: a two-chain complex should
    /// get the same two colours whether its chains are A/B or H/L, and a
    /// reader comparing two panels cares that chain 1 is chain 1, not that H
    /// sorts before L.
    static func byChain(_ s: Structure) -> [UInt8] {
        var seen: [Int: UInt8] = [:]
        var next: UInt8 = 1
        var out = [UInt8](repeating: 0, count: s.atomCount)
        for i in 0..<s.atomCount {
            // Atoms carry a residue index and residues carry the chain, so the
            // chain of an atom is one hop. Reading it per atom rather than
            // caching per residue keeps this honest about missing rows: an
            // atom whose residue index is out of range gets the default
            // rather than silently inheriting its neighbour's colour.
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, r < s.residues.count else { continue }
            let id = s.residues[r].chainIndex
            if let c = seen[id] { out[i] = c; continue }
            seen[id] = next
            out[i] = next
            // Twelve hues, then wrap. A structure with more than twelve chains
            // is a complex where repeated colour is better than running out —
            // and the alternative, interpolating, gives neighbouring chains
            // indistinguishable shades.
            next = next % 12 + 1
        }
        return out
    }

    /// CPK by element: the convention every reader already knows. Carbon grey,
    /// oxygen red, nitrogen blue, sulfur yellow, phosphorus orange.
    static func byElement(_ s: Structure) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: s.atomCount)
        for i in 0..<s.atomCount {
            // Metals and anything unlisted fall to magenta rather than to
            // carbon's grey: an unrecognised element should look unusual,
            // not blend into the backbone.
            out[i] = cpk[s.atoms.elementZ[i]] ?? 11
        }
        return out
    }

    /// Palette indices matching CPK as closely as twelve hues allow.
    ///
    /// Index `p` is `Palette.all[p - 1]`, and the first twelve are the hue
    /// wheel in order: red, orange, yellow, lime, green, teal, cyan, blue,
    /// indigo, violet, magenta, pink. **Index 0 is the renderer's default
    /// grey**, which is what CPK wants for carbon — the convention makes
    /// carbon the unremarkable atom precisely so the heteroatoms carry the
    /// signal.
    ///
    /// The first version of this table wrote oxygen as `1 + 0`, which is 1 —
    /// carbon's index. Oxygen and carbon rendered identically and the whole
    /// protein came out red. Three distinct colours were reported for a
    /// scheme that should give five, and the count was right there in the
    /// output; looking at the figure is what caught it.
    static let cpk: [UInt8: UInt8] = [
        6: 0,    // carbon — grey
        1: 0,    // hydrogen — grey
        7: 8,    // nitrogen — blue
        8: 1,    // oxygen — red
        16: 3,   // sulfur — yellow
        15: 2,   // phosphorus — orange
        9: 4,    // fluorine — lime
        17: 5,   // chlorine — green
        35: 2,   // bromine — orange, darker in CPK but orange is the family
        53: 10,  // iodine — violet
    ]

    /// A continuous property mapped across the twelve hues.
    ///
    /// Returns nil when the column is absent or constant: a B-factor ramp over
    /// a structure with no B-factors would paint everything one colour, which
    /// is indistinguishable from the bug this file exists to fix.
    static func ramp(_ values: [Float], count n: Int) -> [UInt8]? {
        guard values.count >= n, n > 0 else { return nil }
        var lo = Float.greatestFiniteMagnitude
        var hi = -Float.greatestFiniteMagnitude
        for i in 0..<n { lo = min(lo, values[i]); hi = max(hi, values[i]) }
        guard hi > lo else { return nil }
        var out = [UInt8](repeating: 0, count: n)
        for i in 0..<n {
            let t = (values[i] - lo) / (hi - lo)
            out[i] = UInt8(1 + min(Int(t * 11.999), 11))
        }
        return out
    }
}
