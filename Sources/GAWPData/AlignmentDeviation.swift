// Where the two structures actually disagree, residue by residue.
//
// `Alignment.rmsd` is ONE NUMBER over the whole superposition, and one number
// is what a figure caption cannot show: a 1.8 Å RMSD can be a uniform 1.8 Å
// everywhere, or a rigid core at 0.4 with one loop at 9. Those are different
// biological claims and they currently produce the same report line.
//
// Marc's ruling of 2026-12-18, `props: build-four-drop-two`: RMSD is one of
// the four. `colour the mutant by RMSD` parsed, wrote itself into the script
// and drew nothing.
//
// **THIS READS THE FROZEN ALIGNMENT AND NEVER MAKES ITS OWN.** `GRAMMAR.md`
// §9: cross-structure equivalence only ever goes through a frozen alignment.
// A colouring that re-derived its own residue pairing could disagree with the
// superposition the figure was drawn from — the same residue coloured as a
// 0.3 Å match while sitting 6 Å from where the picture puts its partner.

import Foundation
import simd

enum AlignmentDeviation {

    /// Per-residue deviation in ångströms, keyed by MOBILE residue index.
    ///
    /// **A RESIDUE WITH NO PARTNER IS ABSENT FROM THE RESULT.** An insertion
    /// the alignment put in a gap has no deviation; entering it as zero would
    /// paint it the colour of a perfect match, which is the most misleading
    /// answer available on a figure whose whole subject is where two models
    /// differ. `ColourScheme.byResidueValue` leaves those atoms unscored.
    ///
    /// **THE ATOMS ARE THE ONES THE ALIGNMENT ITSELF USED**, through its own
    /// recorded `selector`, so the colouring and the reported RMSD are two
    /// views of one calculation. Aligning on Cα and then colouring by
    /// all-atom deviation would produce a figure whose numbers no line of the
    /// report accounts for.
    static func perResidue(alignment a: Alignment,
                                  mobile: Structure,
                                  reference: Structure) -> [Int: Float] {
        var out: [Int: Float] = [:]
        for pair in a.residuePairs {
            let mi = Int(pair.mobile), ri = Int(pair.reference)
            guard mi >= 0, mi < mobile.residues.count,
                  ri >= 0, ri < reference.residues.count else { continue }
            let mRes = mobile.residues[mi]
            let rRes = reference.residues[ri]
            let wanted = a.selector.names(for: mRes.compID)

            // Matched BY ATOM NAME, because two residues of different
            // types share only the atoms they both have — and because the
            // order atoms appear in a file is not a correspondence.
            var byName: [String: SIMD3<Float>] = [:]
            for i in rRes.atoms {
                let name = reference.atomName(i)
                if let wanted, !wanted.contains(name) { continue }
                byName[name] = SIMD3(reference.atoms.x[i],
                                     reference.atoms.y[i],
                                     reference.atoms.z[i])
            }

            var sum: Float = 0
            var n = 0
            for i in mRes.atoms {
                let name = mobile.atomName(i)
                if let wanted, !wanted.contains(name) { continue }
                guard let r = byName[name] else { continue }
                // **THE MOBILE ATOM MOVES FIRST.** The superposition is
                // recorded as a transform rather than applied to the
                // coordinates, so a deviation measured on the stored
                // positions would be the distance between two structures
                // that were never superposed — the alignment's own RMSD
                // with the alignment left out.
                let m = a.transform.apply(x: mobile.atoms.x[i],
                                          y: mobile.atoms.y[i],
                                          z: mobile.atoms.z[i])
                sum += simd_length_squared(m - r)
                n += 1
            }
            guard n > 0 else { continue }
            out[mi] = (sum / Float(n)).squareRoot()
        }
        return out
    }
}

extension Structure {
    /// **ONE LINE AT EACH SITE THAT RECORDS AN ALIGNMENT**, so the two front
    /// ends cannot compute the deviation differently.
    ///
    /// The app records through `StructureSet.record` and the CLI keeps its
    /// own `members` dictionary and calls `Aligner.align` directly. That is
    /// two storage paths, and this project's commonest defect is a feature
    /// reachable down one of them. The storage stays different; the
    /// CALCULATION is here, and both call it.
    public mutating func annotateRMSD(from a: Alignment,
                                      against reference: Structure,
                                      named referenceName: String) {
        let d = AlignmentDeviation.perResidue(alignment: a, mobile: self,
                                              reference: reference)
        guard !d.isEmpty else { return }
        rmsdByResidue = d
        rmsdSource = referenceName
    }

    /// **AND ONE LINE AT EACH SITE THAT LOADS A MAP**, for the same reason.
    ///
    /// Returns whether anything was scored, because the caller reports the
    /// map load and a map that overlaps nothing is worth saying out loud —
    /// a map for a different entry loads perfectly well and scores NOTHING,
    /// which would otherwise look like a model that disagrees with its data.
    ///
    /// **"Overlaps nothing" is the precise condition, and the first wording
    /// here said "correlates with nothing", which is false.** A structure
    /// outside the map's box samples nil everywhere and is annotated with
    /// nothing; a structure INSIDE a wrong map's box is scored, and scored
    /// LOW — 1UBQ against 1CRN's calculated map, measured on 2026-12-18,
    /// because their coordinate boxes overlap by about ten ångströms in
    /// every axis. Low is the true answer to the question asked, and the
    /// caller names the map so a reader can tell the two cases apart.
    @discardableResult
    public mutating func annotateRSCC(from map: VolumeMap,
                                      named mapName: String) -> Int {
        let r = CalculatedDensity.rsccByResidue(structure: self, observed: map)
        guard !r.isEmpty else { return 0 }
        rsccByResidue = r
        rsccSource = mapName
        return r.count
    }
}
