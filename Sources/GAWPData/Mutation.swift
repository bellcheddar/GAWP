import Foundation

/// **`mutate residue 45 of chain A to alanine`.**
///
/// Marc picked this off fable's E.7 list on 2026-11-27 and made two rulings
/// when asked: the sidechain is built at **ideal geometry at the commonest
/// rotamer**, and a clash is **avoided by rotating** rather than reported or
/// refused.
///
/// **THE ONE THING THIS CHANGES ABOUT GAWP.** Everything else in the
/// language leaves the file's coordinates alone — `compute hydrogens` says
/// so in as many words: *"placed, not added, because a figure whose
/// coordinates changed without a `load` behind it is one the script cannot
/// regenerate"*. A mutation does change them, and it is allowed to because
/// it has a STATEMENT behind it: `mutate residue 45 of chain A to alanine`
/// is in the script, the construction is deterministic, and replaying the
/// script gives the same atoms. That is the whole of §1's bargain, and a
/// mutation that was not deterministic would break it.
///
/// **WHAT IT IS NOT.** It is not a modelling program. There is no energy
/// minimisation, no backbone adjustment, no neighbour repacking, and one
/// rotamer per residue rather than a library with probabilities. The
/// sidechains around the mutation keep the conformations they had, which is
/// wrong in exactly the way every "quick mutation" in every viewer is wrong:
/// a real mutant repacks. `basis` says so in one line, and the line travels
/// with the figure.
public enum Mutation {

    /// Why a mutation cannot be made, in the words the user needs.
    public struct Refusal: Error, Equatable, CustomStringConvertible {
        public let reason: String
        public var description: String { reason }
    }

    /// One steric overlap between the new sidechain and something else.
    ///
    /// The criterion is MolProbity's: heavy atoms overlapping by more than
    /// 0.4 Å of their van der Waals radii. A number everyone in the field
    /// already reads, rather than one invented here.
    public struct Clash: Sendable, Equatable {
        public let atom: String
        public let with: String
        public let distance: Float
        public let overlap: Float
    }

    public struct Report: Sendable, Equatable {
        public let from: String
        public let to: String
        public let residue: String
        /// The chi angles used, ascending.
        public let chis: [Float]
        /// True when the search moved off the commonest rotamer to escape a
        /// clash. The distinction matters to a reader: a sidechain at the
        /// common rotamer is the likely conformation, and one rotated to fit
        /// is a guess that was forced.
        public let rotated: Bool
        /// How many rotamer combinations were tried.
        public let tried: Int
        /// What still overlaps after the search, worst first.
        public let clashes: [Clash]
        public let atomsRemoved: Int
        public let atomsAdded: Int

        /// One line for the card, the log and a figure caption.
        public var summary: String {
            var out = "\(from)\(residue) → \(to)"
            if atomsAdded == 0 {
                // Glycine, which has no sidechain at all.
                out += " · no sidechain to place"
            } else if chis.isEmpty {
                // Alanine: a CB and nothing to choose about it. Saying "no
                // sidechain" here was wrong and read as though nothing had
                // been built.
                out += " · one atom, no rotamer to choose"
            } else {
                out += " · chi "
                    + chis.map { String(format: "%.0f°", $0) }
                        .joined(separator: ", ")
                out += rotated
                    ? " (rotated from the commonest rotamer to avoid a clash)"
                    : " (the commonest rotamer)"
            }
            out += " · \(atomsRemoved) atom(s) out, \(atomsAdded) in"
            if let worst = clashes.first {
                out += " · STILL CLASHING: \(worst.atom) overlaps "
                    + "\(worst.with) by "
                    + String(format: "%.2f Å", worst.overlap)
                if clashes.count > 1 {
                    out += " and \(clashes.count - 1) more"
                }
            }
            return out
        }
    }

    public static let basis =
        AminoAcidGeometry.basis
        + "; no energy minimisation, no backbone change and no repacking of "
        + "the neighbours, which a real mutant does"

    /// **MOLPROBITY'S CLASH CRITERION**: heavy atoms whose van der Waals
    /// radii overlap by more than this. Not invented here, and it is the
    /// number a validation report quotes.
    public static let clashOverlap: Float = 0.4

    /// Mutate one residue, returning the new structure and what was done.
    ///
    /// `r` is an index into `residues`.
    /// **EVERY MODEL OF AN ENSEMBLE, 2026-11-28.**
    ///
    /// `V1_3.md` §3 left this as Marc's: *"Mutating all ten is the other
    /// defensible answer, and it is a decision rather than a repair: each
    /// model would be rebuilt at its own backbone and the report would be
    /// ten reports. Marc's, if he wants it."* He wants it — "complete the
    /// list" — so a sentence naming residue 45 of a ten-model ensemble
    /// mutates residue 45 in all ten.
    ///
    /// **THE HARD PART WAS ALREADY DONE.** The clash test has been
    /// model-aware since the refusal was written — it skips atoms of other
    /// models, because a clash against another model's atoms measures the
    /// ensemble's spread rather than a steric problem. That is exactly what
    /// made the single-model mutation of an ensemble report 51 clashes, and
    /// it is why mutating all ten reports each model's own.
    ///
    /// Each model is rebuilt at ITS OWN backbone, which is the whole reason
    /// this is not one mutation copied ten times: the ten conformations
    /// differ, and a sidechain built on model 1's backbone and pasted into
    /// model 7 sits where no conformer of that residue is.
    ///
    /// The peers are found by (chain, author number, insertion code) rather
    /// than by index arithmetic: an ensemble's residues are one per model,
    /// and assuming a stride would break on the first file that orders them
    /// differently.
    public static func mutateEveryModel(_ s: Structure, residue r: Int,
                                        to target: String) throws
        -> (structure: Structure, reports: [Report]) {
        guard r >= 0, r < s.residueCount else {
            throw Refusal(reason: "there is no residue \(r) in \(s.id).")
        }
        let want = s.residues[r]
        let chain = s.chains[want.chainIndex].authAsymID
        let peers = (0..<s.residueCount).filter { i in
            let res = s.residues[i]
            return s.chains[res.chainIndex].authAsymID == chain
                && res.authSeqID == want.authSeqID
                && res.insCode == want.insCode
                && !res.atoms.isEmpty
        }
        guard !peers.isEmpty else {
            throw Refusal(reason:
                "residue \(want.authSeqID ?? -1) of chain \(chain) has no "
                + "observed atoms in \(s.id).")
        }
        var current = s
        var reports: [Report] = []
        for peer in peers {
            // **THE INDEX SURVIVES THE REBUILD**, which is what lets this
            // feed forward: the rebuild walks every residue and appends one
            // per residue, so residue indices are stable even though atom
            // indices are not.
            let (next, report) = try core(current, residue: peer,
                                          to: target)
            current = next
            reports.append(report)
        }
        return (current, reports)
    }

    public static func mutate(_ s: Structure, residue r: Int,
                              to target: String) throws
        -> (structure: Structure, report: Report) {
        guard r >= 0, r < s.residueCount else {
            throw Refusal(reason: "there is no residue \(r) in \(s.id).")
        }
        guard let code = AminoAcidGeometry.code(for: target) else {
            throw Refusal(reason:
                "`\(target)` is not an amino acid I know. Name one of the "
                + "twenty, as a three-letter code or in full.")
        }
        if AminoAcidGeometry.notBuildable.contains(code) {
            throw Refusal(reason:
                "GAWP will not build a proline. Its ring closes back onto "
                + "the backbone nitrogen, so making one means changing the "
                + "backbone — φ is confined to about −60°, the N loses its "
                + "hydrogen, and the preceding carbonyl has to live with it. "
                + "Three carbons placed without touching the backbone would "
                + "be a residue that looks like a proline and is not one.")
        }
        // **AN ENSEMBLE IS REFUSED, and finding out why took asking what a
        // mutation does to 1D3Z.**
        //
        // An NMR ensemble is ten models of the SAME molecule. Its residues
        // are one per model, so a sentence naming residue 45 names ten of
        // them, and mutating the first leaves nine originals overlaid on it:
        // measured on 1D3Z, `mutate residue 45 of chain A to alanine`
        // changed model 1 and then reported "CB overlaps PHE45 CB by 2.71 Å"
        // — the new atom clashing with the residue it had just replaced, in
        // another model.
        //
        // A figure showing one mutant and nine originals is not a model of
        // anything, so this refuses and says so. Mutating all ten is the
        // other defensible answer and is a decision, not a repair: each
        // model would be rebuilt at its own backbone and the report would be
        // ten reports. Recorded rather than guessed.
        if s.modelNumbers.count > 1 {
            throw Refusal(reason:
                "\(s.id) has \(s.modelNumbers.count) models, which are "
                + "alternative conformations of the same molecule. A "
                + "mutation in one of them would leave "
                + "\(s.modelNumbers.count - 1) copies of the original "
                + "residue overlaid on it, which is not a model of anything. "
                + "Use `mutateEveryModel` to change all "
                + "\(s.modelNumbers.count).")
        }
        return try core(s, residue: r, to: target)
    }

    /// The mutation itself, for ONE residue, with no view about ensembles.
    ///
    /// Split out on 2026-11-28 so `mutateEveryModel` can call it per model.
    /// The checks above it — the residue exists, the target is an amino
    /// acid, proline is refused — are about the SENTENCE and belong to the
    /// caller; this is about the atoms.
    private static func core(_ s: Structure, residue r: Int,
                             to target: String) throws
        -> (structure: Structure, report: Report) {
        guard let code = AminoAcidGeometry.code(for: target) else {
            throw Refusal(reason:
                "`\(target)` is not an amino acid I know. Name one of the "
                + "twenty, as a three-letter code or in full.")
        }
        let old = s.residues[r]
        guard let rows = AminoAcidGeometry.build[code] else {
            throw Refusal(reason: "no geometry for \(code).")
        }
        let chain = s.chains[old.chainIndex].authAsymID
        let label = "\(old.authSeqID ?? old.labelSeqID ?? -1) of chain \(chain)"

        // **THE BACKBONE IS KEPT, ONE CONFORMER ONLY.** A sidechain built on
        // a backbone that mixes alternate conformations sits in a place no
        // conformer of that residue occupies. Found in the geometry tests,
        // where mixing them moved a rebuilt CB 1.2 Å.
        var backbone: [String: SIMD3<Float>] = [:]
        var kept: [Int] = []
        for a in old.atoms {
            let alt = s.atoms.altLoc[a]
            guard alt == 0 || alt == UInt8(ascii: "A") else { continue }
            let name = s.atomName(a)
            guard ["N", "CA", "C", "O", "OXT"].contains(name) else { continue }
            backbone[name] = SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
            kept.append(a)
        }
        guard backbone["N"] != nil, backbone["CA"] != nil,
              backbone["C"] != nil else {
            let missing = ["N", "CA", "C"].filter { backbone[$0] == nil }
                .joined(separator: ", ")
            throw Refusal(reason:
                "residue \(label) has no complete backbone — \(missing) "
                + "missing. A sidechain placed on half a backbone is an "
                + "invented atom on a disordered loop.")
        }

        // **THE ROTAMER SEARCH.** A small grid about the measured rotamer:
        // the three staggered positions for every chi, and the 180° flip as
        // well for the last chi of a residue whose end group is planar —
        // where the flip is a different orientation and not a different
        // rotamer. It is a search, not a library: the commonest rotamer is
        // tried FIRST and kept unless something else is strictly better, so
        // a mutation with room around it lands where a mutation usually
        // lands.
        let chiIndices = AminoAcidGeometry.chis(of: code)
        let base: [Int: Float] = Dictionary(
            uniqueKeysWithValues: rows.filter { $0.chi > 0 }
                .map { ($0.chi, $0.torsion) })
        var grids: [[Float]] = []
        for chi in chiIndices {
            let t = base[chi] ?? 180
            if chi == chiIndices.last, planarEnd.contains(code) {
                grids.append([t, wrap(t + 180)])
            } else {
                grids.append([t, wrap(t + 120), wrap(t - 120)])
            }
        }
        // Every heavy atom that is not this residue's, for the clash test.
        var others: [(p: SIMD3<Float>, z: UInt8, label: String)] = []
        let model = kept.first.map { s.atoms.modelNumber[$0] } ?? 1
        for a in 0..<s.atomCount {
            guard !old.atoms.contains(a) else { continue }
            guard s.atoms.elementZ[a] != 1 else { continue }
            // **ONE MODEL, and one alternate conformation.** A clash test
            // against another model's atoms measures the ensemble's own
            // spread, not a steric problem — see the refusal above, which
            // is what this would otherwise be papering over.
            guard s.atoms.modelNumber[a] == model else { continue }
            let alt = s.atoms.altLoc[a]
            guard alt == 0 || alt == UInt8(ascii: "A") else { continue }
            let res = s.residue(ofAtom: a)
            others.append((SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a]),
                           s.atoms.elementZ[a],
                           "\(res.compID)\(res.authSeqID ?? -1) "
                           + s.atomName(a)))
        }

        var bestChis: [Float] = []
        var bestAtoms: [(name: String, position: SIMD3<Float>)] = []
        var bestClashes: [Clash] = []
        var bestScore = Float.greatestFiniteMagnitude
        var tried = 0
        for combination in combinations(grids) {
            tried += 1
            var chis: [Int: Float] = [:]
            for (i, chi) in chiIndices.enumerated() {
                chis[chi] = combination[i]
            }
            guard let built = AminoAcidGeometry.sidechain(
                residue: code, backbone: backbone, chis: chis) else {
                continue
            }
            let found = clashes(of: built, code: code, against: others)
            let score = found.reduce(Float(0)) { $0 + $1.overlap }
            // STRICTLY better, so the first combination — the commonest
            // rotamer — wins every tie.
            if score < bestScore - 1e-4 {
                bestScore = score
                bestChis = combination
                bestAtoms = built
                bestClashes = found.sorted { $0.overlap > $1.overlap }
            }
            if bestScore == 0, tried == 1 { break }   // nothing to improve on
        }
        if chiIndices.isEmpty {
            // Alanine and glycine: no chi, so no search.
            bestAtoms = AminoAcidGeometry.sidechain(
                residue: code, backbone: backbone, chis: [:]) ?? []
            bestClashes = clashes(of: bestAtoms, code: code, against: others)
                .sorted { $0.overlap > $1.overlap }
            tried = 1
        }
        let rotated = !bestChis.isEmpty
            && zip(bestChis, chiIndices).contains { chi, i in
                abs(chi - (base[i] ?? chi)) > 0.5
            }

        let report = Report(
            from: old.compID, to: code, residue: label,
            chis: bestChis, rotated: rotated, tried: tried,
            clashes: bestClashes,
            atomsRemoved: old.atoms.count - kept.count,
            atomsAdded: bestAtoms.count)
        let out = rebuild(s, replacing: r, keeping: kept,
                          with: bestAtoms, named: code)
        return (out, report)
    }

    /// Residues whose last chi turns a PLANAR end group, where a 180° flip
    /// is a different orientation rather than a different rotamer.
    ///
    /// Written out, because the alternative — deciding it from the atom
    /// names — would be a rule inferred from a spelling.
    static let planarEnd: Set<String> = [
        "ASP", "ASN", "GLU", "GLN", "HIS", "PHE", "TYR", "TRP", "ARG",
    ]

    static func wrap(_ a: Float) -> Float {
        var v = a
        while v > 180 { v -= 360 }
        while v <= -180 { v += 360 }
        return v
    }

    /// Every combination of one value from each grid, in order, so the first
    /// is always every chi at its measured value.
    static func combinations(_ grids: [[Float]]) -> [[Float]] {
        guard !grids.isEmpty else { return [[]] }
        var out: [[Float]] = [[]]
        for g in grids {
            var next: [[Float]] = []
            for prefix in out {
                for v in g { next.append(prefix + [v]) }
            }
            out = next
        }
        return out
    }

    static func clashes(of built: [(name: String, position: SIMD3<Float>)],
                        code: String,
                        against others: [(p: SIMD3<Float>, z: UInt8,
                                          label: String)]) -> [Clash] {
        var out: [Clash] = []
        for atom in built {
            // The element from the atom's name, which is how a PDB reader
            // decides it too: the first letter, except for the two-letter
            // symbols that occur in a sidechain (none do — every sidechain
            // atom is C, N, O or S).
            let z = Element.number(String(atom.name.prefix(1)))
            let r1 = Element.radius(z: z)
            for other in others {
                let d = (atom.position - other.p)
                let dist = (d * d).sum().squareRoot()
                guard dist < 5 else { continue }
                let overlap = r1 + Element.radius(z: other.z) - dist
                if overlap > clashOverlap {
                    out.append(Clash(atom: atom.name, with: other.label,
                                     distance: dist, overlap: overlap))
                }
            }
        }
        return out
    }

    /// **A NEW STRUCTURE WITH ONE RESIDUE'S ATOMS REPLACED.**
    ///
    /// Every residue after the mutated one has its atom range shifted, which
    /// is why this rebuilds the whole table rather than splicing: a range
    /// left stale points at another residue's atoms, and nothing downstream
    /// would say so — the figure would simply colour the wrong atoms.
    static func rebuild(_ s: Structure, replacing r: Int, keeping kept: [Int],
                        with built: [(name: String, position: SIMD3<Float>)],
                        named code: String) -> Structure {
        var names = s.atomNames
        var nameID: [String: Int32] = [:]
        for (i, n) in names.enumerated() { nameID[n] = Int32(i) }
        func id(of name: String) -> Int32 {
            if let i = nameID[name] { return i }
            names.append(name)
            let i = Int32(names.count - 1)
            nameID[name] = i
            return i
        }
        var atoms = AtomTable()
        atoms.reserve(s.atomCount + built.count)
        var residues: [Residue] = []
        residues.reserveCapacity(s.residueCount)

        func copy(_ a: Int, residue: Int) {
            atoms.x.append(s.atoms.x[a]); atoms.y.append(s.atoms.y[a])
            atoms.z.append(s.atoms.z[a])
            atoms.occupancy.append(s.atoms.occupancy[a])
            atoms.bFactor.append(s.atoms.bFactor[a])
            atoms.elementZ.append(s.atoms.elementZ[a])
            atoms.altLoc.append(s.atoms.altLoc[a])
            atoms.nameID.append(s.atoms.nameID[a])
            atoms.residueIndex.append(Int32(residue))
            atoms.serial.append(Int32(atoms.count))
            atoms.modelNumber.append(s.atoms.modelNumber[a])
            atoms.isHetatm.append(s.atoms.isHetatm[a])
        }

        for (i, res) in s.residues.enumerated() {
            let start = atoms.count
            if i == r {
                for a in kept { copy(a, residue: i) }
                // The new sidechain inherits the backbone's occupancy and
                // B-factor, and says so by carrying the CA's: a built atom
                // has no measurement of its own, and a B-factor of 0 would
                // read as a perfectly ordered atom.
                let model = kept.first.map { s.atoms.modelNumber[$0] } ?? 1
                let occ = kept.first.map { s.atoms.occupancy[$0] } ?? 1
                let b = kept.first.map { s.atoms.bFactor[$0] } ?? 0
                for atom in built {
                    atoms.x.append(atom.position.x)
                    atoms.y.append(atom.position.y)
                    atoms.z.append(atom.position.z)
                    atoms.occupancy.append(occ)
                    atoms.bFactor.append(b)
                    atoms.elementZ.append(
                        Element.number(String(atom.name.prefix(1))))
                    atoms.altLoc.append(0)
                    atoms.nameID.append(id(of: atom.name))
                    atoms.residueIndex.append(Int32(i))
                    atoms.serial.append(Int32(atoms.count))
                    atoms.modelNumber.append(model)
                    atoms.isHetatm.append(false)
                }
            } else {
                for a in res.atoms { copy(a, residue: i) }
            }
            residues.append(Residue(
                compID: i == r ? code : res.compID,
                authSeqID: res.authSeqID, labelSeqID: res.labelSeqID,
                insCode: res.insCode, chainIndex: res.chainIndex,
                entityID: res.entityID,
                isObserved: res.isObserved,
                atoms: start..<atoms.count))
        }
        var out = Structure(
            id: s.id, title: s.title, atoms: atoms, residues: residues,
            chains: s.chains, entities: s.entities,
            components: s.components, assemblies: s.assemblies,
            operations: s.operations, atomNames: names,
            modelNumbers: s.modelNumbers)
        out.method = s.method
        return out
    }
}
