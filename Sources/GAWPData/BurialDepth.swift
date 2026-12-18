// Depth and flexibility — the two of Marc's four colourings of 2026-12-18
// that need nothing but the coordinates.
//
// Both were in `Vocab.properties`, so `colour the protein by depth` PARSED
// and wrote itself into the script, and then answered *"NOT DRAWN in v1 — is
// not a colouring GAWP knows"*. Loud, and in the right place — which is why
// Marc's sheet called the six of them a promise rather than a defect, and
// why the ruling was `build-four-drop-two` rather than a repair.
//
// **EACH SAYS WHAT IT IS, because neither is the quantity its name might
// suggest to a reader of the literature.** Depth here is a distance to the
// nearest solvent-exposed ATOM, not Chakravarty & Varadarajan's distance to
// the nearest bulk WATER; flexibility is predicted from packing, not
// measured from motion. A legend that said "depth (Å)" and meant something
// a reader would compare against a published table is the plausible wrong
// answer R2 exists to refuse, so the legend titles carry the method and
// `ColourScheme` is where they are set.

import Foundation

/// **HOW FAR INSIDE THE MOLECULE AN ATOM SITS.**
///
/// The surface shell is the set of atoms with any solvent-accessible area at
/// all, from the Shrake–Rupley pass GAWP already runs; depth is then the
/// distance from each atom to the nearest atom of that shell, and zero for
/// the shell itself.
///
/// **THIS IS A PROXY, and the difference is one water radius.** The
/// published residue-depth measure is the distance to the nearest bulk water
/// in an equilibrated solvent box, which GAWP does not build. The two rank
/// atoms the same way and differ by roughly 1.4 Å in absolute value, so a
/// figure is right and a number read off it against a paper's table is not —
/// which is why `ColourScheme`'s legend for it names the method rather than
/// saying "depth".
public enum BurialDepth {

    /// Any accessible area at all counts as surface. Not `SASA.buriedBelow`:
    /// that threshold is a RELATIVE one for calling a residue buried, and a
    /// residue 20% exposed is still on the surface — using it here would put
    /// the shell one layer inside the molecule and report every surface
    /// residue as 2 Å deep.
    public static let exposedAbove: Float = 0.1

    /// Å per atom, parallel to the atom table. nil when nothing is exposed —
    /// which happens only for an empty structure, and is the honest answer
    /// rather than a column of zeroes that would ramp to one flat colour.
    public static func perAtom(_ s: Structure, sasa: SASA? = nil) -> [Float]? {
        let n = s.atomCount
        guard n > 0 else { return nil }
        let area = (sasa ?? ShrakeRupley.compute(s)).perAtom
        guard area.count >= n else { return nil }
        let shell = (0..<n).filter { area[$0] > exposedAbove }
        guard !shell.isEmpty else { return nil }

        // The grid is built over the SHELL, so a query returns candidate
        // surface atoms rather than every atom near the point. Cell size is
        // the query radius, which `NeighbourGrid` asserts.
        let reach: Float = 8
        let grid = NeighbourGrid(x: s.atoms.x, y: s.atoms.y, z: s.atoms.z,
                                 atoms: shell, cellSize: reach)
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let px = s.atoms.x[i], py = s.atoms.y[i], pz = s.atoms.z[i]
            var best = Float.greatestFiniteMagnitude
            for a in grid.neighbours(ofX: px, py, pz, radius: reach) {
                let dx = s.atoms.x[a] - px
                let dy = s.atoms.y[a] - py
                let dz = s.atoms.z[a] - pz
                best = min(best, dx * dx + dy * dy + dz * dz)
            }
            // **DEEPER THAN THE GRID'S REACH IS NOT INFINITELY DEEP.**
            //
            // An atom with no exposed neighbour inside 8 Å is the deep core
            // of a large structure, and clamping it to the reach would
            // flatten the very part of the figure the colouring is about.
            // There are few of them and the shell is small, so they are
            // measured against the whole shell directly.
            if best == .greatestFiniteMagnitude {
                for a in shell {
                    let dx = s.atoms.x[a] - px
                    let dy = s.atoms.y[a] - py
                    let dz = s.atoms.z[a] - pz
                    best = min(best, dx * dx + dy * dy + dz * dz)
                }
            }
            out[i] = best.squareRoot()
        }
        return out
    }
}

/// **FLEXIBILITY, PREDICTED FROM PACKING.**
///
/// The contact number — how many other residues sit within a shell of this
/// one — is the oldest and most robust structural predictor of mobility: a
/// residue with few neighbours has room to move, and contact number
/// correlates with crystallographic B-factor and with ensemble RMSF across
/// every benchmark it has been measured on.
///
/// **IT IS A PREDICTION AND NOT A MEASUREMENT, which is the whole reason it
/// is a separate word from both of the things it predicts.** `colour by
/// B-factor` shows what the crystal says; `colour by RMSF` shows what an
/// ensemble does; this shows what the fold allows, on a single structure
/// with neither. Presenting it as though it were either of the other two
/// would be a claim the data does not support, so the legend names the
/// method.
public enum Flexibility {

    /// Contact shell. 10 Å between Cα-equivalents is the usual choice in the
    /// contact-number literature and is wide enough that a single missing
    /// sidechain does not move a residue's score.
    public static let shell: Float = 10

    /// A relative score per atom in **0…1**, larger meaning more flexible.
    ///
    /// Inverted so that the ramp reads the way a reader expects: the hot
    /// end is the mobile end, as it is for B-factor and RMSF. Returning the
    /// raw contact number would have drawn every figure's loops at the COLD
    /// end — a picture that is exactly as informative and reads as the
    /// opposite of what it says.
    ///
    /// **And normalised, since 2026-12-18, because the figure said why.**
    /// It returned the raw inverted count and the key under a 1UBQ
    /// flexibility figure read *range 0–26* — a number of neighbouring
    /// residues, which is nothing a reader of that figure wants. There is
    /// no absolute scale here and there cannot be one: this is a ranking
    /// INSIDE ONE STRUCTURE, so it is reported as one, and
    /// `Ramps.flexibility` declares the matching domain. A positive affine
    /// map leaves the ranking untouched, so the B-factor correlation and
    /// the C-terminal-tail control measure what they always measured.
    public static func perAtom(_ s: Structure) -> [Float]? {
        let n = s.atomCount
        guard n > 0, !s.residues.isEmpty else { return nil }

        // One representative point per residue, so a big sidechain does not
        // count for more than a glycine.
        var px = [Float](), py = [Float](), pz = [Float]()
        px.reserveCapacity(s.residues.count)
        py.reserveCapacity(s.residues.count)
        pz.reserveCapacity(s.residues.count)
        var present = [Bool](repeating: false, count: s.residues.count)
        for (ri, r) in s.residues.enumerated() {
            var cx: Float = 0, cy: Float = 0, cz: Float = 0, count = 0
            var ca: Int? = nil
            for a in r.atoms {
                if s.atomName(a) == "CA" || s.atomName(a) == "C1'" { ca = a }
                cx += s.atoms.x[a]; cy += s.atoms.y[a]; cz += s.atoms.z[a]
                count += 1
            }
            guard count > 0 else {
                px.append(0); py.append(0); pz.append(0)
                continue
            }
            present[ri] = true
            if let ca {
                px.append(s.atoms.x[ca]); py.append(s.atoms.y[ca])
                pz.append(s.atoms.z[ca])
            } else {
                px.append(cx / Float(count)); py.append(cy / Float(count))
                pz.append(cz / Float(count))
            }
        }
        let live = (0..<s.residues.count).filter { present[$0] }
        guard live.count > 1 else { return nil }

        let grid = NeighbourGrid(x: px, y: py, z: pz, atoms: live,
                                 cellSize: shell)
        var contacts = [Float](repeating: 0, count: s.residues.count)
        var hi: Float = 0
        for ri in live {
            // Minus one: a residue is always its own neighbour.
            let c = Float(max(0, grid.neighbours(ofX: px[ri], py[ri], pz[ri],
                                                 radius: shell).count - 1))
            contacts[ri] = c
            hi = max(hi, c)
        }
        guard hi > 0 else { return nil }

        // **NORMALISED INTO 0…1, 2026-12-18.** It returned the raw inverted
        // contact count, and the figure said so: the key under a
        // flexibility figure of 1UBQ read *range 0–26*, which is a number
        // of neighbouring residues — a quantity no reader of a flexibility
        // figure has any use for, dressed as a measurement. There is no
        // absolute scale here and there cannot be one: this is a RELATIVE
        // ranking inside a single structure, so it is reported as one, and
        // `Ramps.flexibility` declares the 0…1 domain to match.
        //
        // The ranking is untouched — a positive affine map — so the
        // B-factor correlation and the C-terminal-tail control measure
        // exactly what they measured before.
        let scores = live.map { hi - contacts[$0] }
        let lo = scores.min() ?? 0
        let span = max((scores.max() ?? 0) - lo, 1e-6)
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let ri = Int(s.atoms.residueIndex[i])
            guard ri >= 0, ri < contacts.count, present[ri] else { continue }
            out[i] = ((hi - contacts[ri]) - lo) / span
        }
        return out
    }
}
