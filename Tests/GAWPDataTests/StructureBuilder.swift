import Foundation
@testable import GAWPData

/// A small `Structure` builder for tests.
///
/// It exists because the committed fixtures cannot exercise every path and are
/// right not to: 2RH1 has no altlocs (every `label_alt_id` is `.`) and no
/// backbone-only residues, so zero is the CORRECT answer there. Without a
/// builder those code paths would be untested while appearing exercised by a
/// real structure — the most comfortable kind of gap.
///
/// Deliberately minimal: it builds exactly the fields the honesty flags read,
/// so a test states its own premises rather than inheriting a fixture's.
struct StructureBuilder {
    private var atoms = AtomTable()
    private var residues: [Residue] = []
    private var names: [String] = []
    private var nameIndex: [String: Int32] = [:]
    private var chainOrder: [String] = []
    private var chainResidues: [String: [Int]] = [:]

    mutating func addResidue(compID: String, chain: String, seq: Int,
                             atomNames: [String],
                             occupancies: [Float]? = nil,
                             altLocs: [UInt8]? = nil,
                             observed: Bool = true) {
        let start = atoms.count
        for (i, name) in atomNames.enumerated() {
            let id: Int32
            if let existing = nameIndex[name] {
                id = existing
            } else {
                id = Int32(names.count)
                nameIndex[name] = id
                names.append(name)
            }
            atoms.x.append(Float(i) * 1.5)
            atoms.y.append(Float(seq) * 3.8)
            atoms.z.append(0)
            atoms.occupancy.append(occupancies?[i] ?? 1)
            atoms.bFactor.append(20)
            atoms.elementZ.append(6)
            atoms.altLoc.append(altLocs?[i] ?? 0)
            atoms.nameID.append(id)
            atoms.residueIndex.append(Int32(residues.count))
        }
        if !chainOrder.contains(chain) { chainOrder.append(chain) }
        chainResidues[chain, default: []].append(residues.count)
        residues.append(Residue(
            compID: compID, authSeqID: seq, labelSeqID: seq,
            insCode: nil,
            chainIndex: chainOrder.firstIndex(of: chain) ?? 0,
            entityID: "1", isObserved: observed,
            atoms: start..<atoms.count))
    }

    func build(id: String = "TEST") -> Structure {
        var chains: [Chain] = []
        for name in chainOrder {
            let indices = chainResidues[name] ?? []
            let lo = indices.min() ?? 0
            let hi = (indices.max() ?? -1) + 1
            chains.append(Chain(authAsymID: name, labelAsymID: name,
                                entityID: "1", residues: lo..<hi))
        }
        return Structure(
            id: id, title: nil, atoms: atoms, residues: residues,
            chains: chains, entities: [:], components: [:], assemblies: [],
            operations: [:], atomNames: names, modelNumbers: [1])
    }
}
