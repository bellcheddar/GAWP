import Foundation

/// **Attaching a trajectory's frames to the structure that supplies topology.**
///
/// A DCD carries coordinates and an atom count — no elements, no residue
/// names, no chains, no connectivity. So a trajectory is never "opened": it
/// is APPLIED to a structure already loaded, and this builds the combined
/// result.
///
/// **FRAMES BECOME MODELS**, which is not an improvisation: `Structure`'s own
/// `modelNumbers` is documented as "one for crystallography, many for NMR
/// ensembles **and for a trajectory read as models**". The Timeline workspace
/// is gated on `frameCount > 1` and an NMR ensemble already drives it, so a
/// trajectory read this way lights up machinery that exists and is tested
/// rather than a second path beside it.
///
/// The shape matches what the mmCIF reader produces for an ensemble: 1D3Z is
/// 12,310 atoms, 760 residues and 10 chains — one full set per model — so
/// this replicates residues and chains per frame exactly as that does. A
/// trajectory that produced only one residue set would draw one frame and
/// animate nothing.
public enum TrajectoryAttachment {

    public enum Failure: Error, CustomStringConvertible {
        case noFrames
        public var description: String {
            switch self {
            case .noFrames: "the trajectory has no frames in it"
            }
        }
    }

    /// Builds a structure whose models are the trajectory's frames.
    ///
    /// The first frame REPLACES the structure's own coordinates rather than
    /// being added to them: a trajectory's frame 1 is the simulation's
    /// starting point, and keeping the deposited coordinates as an extra
    /// model would show a frame the simulation never had.
    public static func apply(_ t: DCDReader.Trajectory,
                             to s: Structure) throws -> Structure {
        guard !t.frames.isEmpty else { throw Failure.noFrames }
        let n = s.atomCount
        let frameCount = t.frames.count

        var atoms = AtomTable()
        let total = n * frameCount
        atoms.x.reserveCapacity(total); atoms.y.reserveCapacity(total)
        atoms.z.reserveCapacity(total)
        atoms.occupancy.reserveCapacity(total)
        atoms.bFactor.reserveCapacity(total)
        atoms.elementZ.reserveCapacity(total); atoms.altLoc.reserveCapacity(total)
        atoms.nameID.reserveCapacity(total)
        atoms.residueIndex.reserveCapacity(total)
        atoms.serial.reserveCapacity(total)
        atoms.modelNumber.reserveCapacity(total)
        atoms.isHetatm.reserveCapacity(total)

        var residues: [Residue] = []
        residues.reserveCapacity(s.residues.count * frameCount)
        var chains: [Chain] = []
        chains.reserveCapacity(s.chains.count * frameCount)

        for (f, frame) in t.frames.enumerated() {
            let atomBase = f * n
            let residueBase = f * s.residues.count
            let model = Int32(f + 1)
            for i in 0..<n {
                let p = frame[i]
                atoms.x.append(p.x); atoms.y.append(p.y); atoms.z.append(p.z)
                // EVERYTHING BUT THE COORDINATES IS THE TOPOLOGY'S. The
                // trajectory has no opinion about elements or B-factors, and
                // inventing one would be data this never measured.
                atoms.occupancy.append(s.atoms.occupancy[i])
                atoms.bFactor.append(s.atoms.bFactor[i])
                atoms.elementZ.append(s.atoms.elementZ[i])
                atoms.altLoc.append(s.atoms.altLoc[i])
                atoms.nameID.append(s.atoms.nameID[i])
                atoms.residueIndex.append(
                    s.atoms.residueIndex[i] + Int32(residueBase))
                atoms.serial.append(s.atoms.serial[i])
                atoms.modelNumber.append(model)
                atoms.isHetatm.append(s.atoms.isHetatm[i])
            }
            for r in s.residues {
                residues.append(Residue(
                    compID: r.compID, authSeqID: r.authSeqID,
                    labelSeqID: r.labelSeqID, insCode: r.insCode,
                    chainIndex: r.chainIndex + f * s.chains.count,
                    entityID: r.entityID, isObserved: r.isObserved,
                    atoms: (r.atoms.lowerBound + atomBase)
                        ..< (r.atoms.upperBound + atomBase)))
            }
            for c in s.chains {
                chains.append(Chain(
                    authAsymID: c.authAsymID, labelAsymID: c.labelAsymID,
                    entityID: c.entityID,
                    residues: (c.residues.lowerBound + residueBase)
                        ..< (c.residues.upperBound + residueBase)))
            }
        }

        var out = Structure(
            id: s.id, title: s.title, atoms: atoms, residues: residues,
            chains: chains, entities: s.entities, components: s.components,
            assemblies: s.assemblies, operations: s.operations,
            atomNames: s.atomNames,
            modelNumbers: (1...frameCount).map(Int32.init))
        out.method = s.method
        return out
    }
}
