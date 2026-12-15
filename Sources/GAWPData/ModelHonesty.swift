// Task 4.9 — model-honesty flags from mmCIF alone. `ANNOTATION.md` §7.
//
// §7 claims this is "the single biggest unaddressed failure mode in modern
// structural biology", and the table beside it is a list of ways a figure
// misleads without anyone lying:
//
//   * unobserved residues — "figures routinely show loops never observed"
//   * engineered mutations — "most GPCR structures carry 4–10 thermostabilising
//     mutations; nothing tells you this is not wild type"
//   * fusion partners — "BRIL, T4 lysozyme, rubredoxin — regularly mistaken
//     for part of the target"
//   * expression artifacts — His-tags, cloning scars, non-native termini
//   * crystallisation additives — "is that a fragment or cryoprotectant?"
//   * alternate conformations — altlocs shown honestly as coexisting
//
// "FROM mmCIF ALONE" is the constraint that makes it shippable: every flag
// here is derivable from the deposited file, with no network call and no
// curated database. Where a flag CANNOT be derived that way it is reported as
// undetermined rather than guessed — §7's whole premise is that these
// annotations are trusted, so one that is quietly inferred is worse than one
// that is absent.

import Foundation

public enum HonestyFlag: String, Sendable, Equatable, CaseIterable {
    /// In the sequence but not in the coordinates.
    case unobserved
    /// Modelled with zero occupancy: present in the file, not in the density.
    case zeroOccupancy
    /// More than one conformation modelled at once (`GRAMMAR.md` §7.1).
    case alternateConformation
    /// Backbone only — a side chain the depositor could not see.
    case sidechainNotModelled
    /// Crystallisation chemistry modelled as a ligand.
    case crystallisationAdditive
    /// A purification or cloning remnant.
    case expressionTag
    /// Differs from the reference sequence.
    case engineeredMutation
    /// A fusion partner rather than the target.
    case fusionPartner

    /// **WHAT TO CALL IT TO A READER.**
    ///
    /// The case names are identifiers and read like identifiers:
    /// interpolating one printed `unobserved → ghosted`, which is two
    /// pieces of jargon and neither is the word Marc chose. One concept,
    /// one term, ruled 2026-11-24: residues without coordinates are **not
    /// modelled**.
    ///
    /// The raw values are untouched, because they are what a saved session
    /// and the CLI's `honesty` subcommand are keyed on, and renaming them
    /// would silently invalidate files already written.
    public var label: String {
        switch self {
        case .unobserved:             "not modelled"
        case .zeroOccupancy:          "zero occupancy"
        case .alternateConformation:  "alternate conformations"
        case .sidechainNotModelled:   "side chain not modelled"
        case .crystallisationAdditive: "crystallisation additive"
        case .expressionTag:          "expression tag"
        case .engineeredMutation:     "engineered mutation"
        case .fusionPartner:          "fusion partner"
        }
    }
}

/// How a flag is drawn. §7's visual rule: "Encode trust as **texture, not
/// colour** — ghosted or hatched for unobserved, outlined for engineered — so
/// it never fights colour-by-property."
public enum HonestyTexture: String, Sendable, Equatable, CaseIterable {
    case ghosted, hatched, outlined, dotted, none

    /// The rule as a value, so it is checkable rather than aspirational: a
    /// flag's appearance may never be a colour.
    public static let neverUsesColour = true
}

public struct FlaggedResidue: Sendable, Equatable {
    public let residueIndex: Int
    public let flags: Set<HonestyFlag>
    public init(residueIndex: Int, flags: Set<HonestyFlag>) {
        self.residueIndex = residueIndex
        self.flags = flags
    }
}

public enum ModelHonesty {

    /// §7's mapping from flag to texture. One texture per flag, and no colours.
    public static func texture(for flag: HonestyFlag) -> HonestyTexture {
        switch flag {
        case .unobserved, .zeroOccupancy, .sidechainNotModelled: .ghosted
        case .alternateConformation: .hatched
        case .engineeredMutation, .fusionPartner: .outlined
        case .crystallisationAdditive, .expressionTag: .dotted
        }
    }

    /// Why a flag matters, in the words a figure legend needs. §7's point is
    /// that the reader does not know to ask, so the annotation has to explain
    /// itself.
    public static func explain(_ flag: HonestyFlag) -> String {
        switch flag {
        case .unobserved:
            "in the sequence but not in the coordinates — never observed"
        case .zeroOccupancy:
            "modelled at zero occupancy — in the file, not in the density"
        case .alternateConformation:
            "more than one conformation modelled; both are real"
        case .sidechainNotModelled:
            "backbone only — the side chain was not visible"
        case .crystallisationAdditive:
            "crystallisation chemistry, not a ligand of interest"
        case .expressionTag:
            "a purification or cloning remnant, not native sequence"
        case .engineeredMutation:
            "differs from the reference sequence — this is not wild type"
        case .fusionPartner:
            "a fusion partner, not the target protein"
        }
    }

    /// Crystallisation chemistry. The same list the selection engine and the
    /// grounded corpus generator use, for the same reason: a figure in which
    /// "the ligand" means glycerol is a figure that misleads.
    ///
    /// **WATER IS NOT ON IT, and was.** `HOH`, `DOD` and `WAT` were here, so
    /// every water in every figure rendered with the `dotted` texture that
    /// means *"crystallisation chemistry, not a ligand of interest"*. Marc's
    /// correction, 2026-11-20: *"the waters are not crystallization
    /// additives, they are structural, so should not be stippled."*
    ///
    /// He is right, and the distinction is the one this layer exists to make.
    /// Glycerol and PEG are bench chemistry that got into the drop; an
    /// ordered water is **observed density**, modelled because it was seen,
    /// and often the point of the figure — a water bridging a ligand to a
    /// kinase hinge is the interaction being argued about. Stippling it says
    /// the opposite of what is true.
    ///
    /// It also drowned the figure it was meant to annotate: 1BNA drew 80
    /// stippled spheres over a 24-base duplex, and Marc read them as a
    /// rendering fault rather than as an annotation — which is the one thing
    /// an honesty texture must never be.
    ///
    /// `SelectionEngine.additives` never contained water: it tests for
    /// `HOH`/`DOD`/`WAT` separately, one line above. The two lists were
    /// documented as "the same list" and had already drifted, in the
    /// direction of the bug. `AdditiveListTests` compares them now.
    public static let additives: Set<String> = [
        "GOL", "EDO", "PEG", "PG4", "PGE", "SO4", "PO4",
        "ACT", "ACY", "DMS", "MPD", "TRS", "EPE", "IMD", "CIT", "MES", "FMT",
        "NO3", "BU1", "BU2", "ACM", "MOH", "IPA", "TLA", "CL", "BR", "IOD",
        "NA", "K", "MG", "CA", "ZN", "UNX", "UNL",
    ]

    /// Residues an expression tag is made of, when it appears as a run at a
    /// terminus. A single histidine is not a tag; six in a row at the N or C
    /// terminus is.
    static let tagMinimumRun = 4

    /// The minimum atoms a modelled amino acid needs before its side chain
    /// counts as present. Glycine and alanine have no side chain to miss, so
    /// they are excluded rather than flagged forever.
    static let backboneAtomNames: Set<String> = ["N", "CA", "C", "O", "OXT"]

    /// Single-atom ions the POLYMER coordinates, by residue index.
    ///
    /// **A LIST OF THREE-LETTER CODES CANNOT TELL A BUFFER SALT FROM THE
    /// POINT OF THE STRUCTURE.** `K` is in `additives` because most
    /// potassiums in the PDB are from the crystallisation drop. In 1BL8 the
    /// three potassiums ARE the selectivity filter — the whole reason the
    /// structure exists — and GAWP drew the honesty stipple over them.
    /// Every structural zinc in the fixtures had the same treatment: 1CHC,
    /// 1FBV, 1HCQ and 2F6J are zinc fingers, and their zinc was annotated
    /// as something the crystallographer added to make the protein behave.
    ///
    /// **Geometry, not `_struct_conn`**, for the reason `SelectionEngine`
    /// gives for disulphides: the category is optional and predicted models
    /// have none at all. A coordinated ion is one with several polymer
    /// N/O/S at coordination distance, and that is in every file by
    /// construction.
    ///
    /// Measured across the fixtures, polymer N/O/S within 3.2 Å:
    ///
    /// | ion | contacts |
    /// |---|---|
    /// | 1BL8 K401, K403 (filter) | 7, 8 |
    /// | 1BL8 K402 (central cavity) | **0** |
    /// | 1CHC, 1FBV, 1HCQ, 2F6J zinc fingers | 4 each |
    /// | 1SUP Ca276, Na277 | 7, 5 |
    /// | 1EHZ Mg (tRNA) | 0, 0, 2, 2, 3 |
    /// | 1PPN UNL301 | 1 |
    ///
    /// Three is the line, and nothing in the set sits at the boundary
    /// except 1EHZ's MG590 — three inner-sphere contacts to RNA, which is a
    /// specific site by any crystallographic reading.
    ///
    /// **And an ion in the same site as a coordinated one.** 1BL8's K402
    /// sits in the water-filled central cavity with NO protein contact, 3.30
    /// Å from K403, which has eight. It is the same conduction pathway and
    /// stippling one of three would read as a rendering fault rather than
    /// an annotation — the failure 1BNA already taught. The next nearest
    /// ion-to-ion distance in the fixtures is 7.32 Å, and in 1EHZ 8.92, so
    /// 4 Å separates "the same site" from "two sites" with room to spare.
    static func coordinatedIons(_ s: Structure) -> Set<Int> {
        var ions: [(residue: Int, x: Float, y: Float, z: Float)] = []
        for (i, r) in s.residues.enumerated()
        where r.atoms.count == 1 && additives.contains(r.compID) {
            let a = r.atoms.lowerBound
            ions.append((i, s.atoms.x[a], s.atoms.y[a], s.atoms.z[a]))
        }
        guard !ions.isEmpty else { return [] }

        var contacts = [Int](repeating: 0, count: ions.count)
        for (j, r) in s.residues.enumerated() {
            guard isPolymerResidue(s, r) else { continue }
            for b in r.atoms {
                let e = s.atoms.elementZ[b]
                guard e == 7 || e == 8 || e == 16 else { continue }
                let bx = s.atoms.x[b], by = s.atoms.y[b], bz = s.atoms.z[b]
                for (k, ion) in ions.enumerated() where ion.residue != j {
                    let dx = bx - ion.x, dy = by - ion.y, dz = bz - ion.z
                    if dx * dx + dy * dy + dz * dz <= 3.2 * 3.2 {
                        contacts[k] += 1
                    }
                }
            }
        }

        var functional = Set<Int>()
        for (k, ion) in ions.enumerated() where contacts[k] >= 3 {
            functional.insert(ion.residue)
        }
        // One pass of "the same site": an uncoordinated ion beside a
        // coordinated one. Not transitive, so a chain of buffer ions
        // cannot walk the flag away from the protein.
        for (k, ion) in ions.enumerated() where contacts[k] < 3 {
            for (m, other) in ions.enumerated()
            where m != k && contacts[m] >= 3 {
                let dx = other.x - ion.x
                let dy = other.y - ion.y
                let dz = other.z - ion.z
                if dx * dx + dy * dy + dz * dz <= 4.0 * 4.0 {
                    functional.insert(ion.residue)
                    break
                }
            }
        }
        return functional
    }

    static func isPolymerResidue(_ s: Structure, _ r: Residue) -> Bool {
        if let e = s.entities[r.entityID] { return e.type == .polymer }
        return ComponentRef.aminoAcids.contains(r.compID)
            || ComponentRef.nucleotides.contains(r.compID)
    }

    /// Flags every residue, from the file alone.
    public static func analyse(_ s: Structure) -> [FlaggedResidue] {
        var out: [FlaggedResidue] = []
        let histidineRuns = terminalHistidineRuns(s)
        let functionalIons = coordinatedIons(s)

        for (i, r) in s.residues.enumerated() {
            var flags = Set<HonestyFlag>()

            if !r.isObserved {
                flags.insert(.unobserved)
            } else {
                // Occupancy and altlocs are per ATOM, so a residue carries the
                // flag if any of its atoms does.
                var allZero = !r.atoms.isEmpty
                var hasAlt = false
                var hasSidechainAtom = false
                for a in r.atoms {
                    if s.atoms.occupancy[a] > 0.001 { allZero = false }
                    if s.atoms.altLoc[a] != 0 { hasAlt = true }
                    if !backboneAtomNames.contains(s.atomName(a)) {
                        hasSidechainAtom = true
                    }
                }
                if allZero { flags.insert(.zeroOccupancy) }
                if hasAlt { flags.insert(.alternateConformation) }

                let isAminoAcid = Aligner.oneLetter(r.compID) != nil
                // GLY has no side chain; ALA's is a single methyl that is
                // always modelled with the backbone. Flagging either would
                // produce a permanent false positive.
                let couldHaveSidechain = isAminoAcid
                    && r.compID != "GLY" && r.compID != "ALA"
                if couldHaveSidechain, !hasSidechainAtom {
                    flags.insert(.sidechainNotModelled)
                }

                if !isAminoAcid, additives.contains(r.compID),
                   !functionalIons.contains(i) {
                    flags.insert(.crystallisationAdditive)
                }
                if histidineRuns.contains(i) {
                    flags.insert(.expressionTag)
                }
            }

            if !flags.isEmpty {
                out.append(FlaggedResidue(residueIndex: i, flags: flags))
            }
        }
        return out
    }

    /// Histidine runs at a chain terminus — a His-tag.
    ///
    /// Deliberately conservative. A run of four or more histidines WITHIN a
    /// domain is a real feature of some proteins, so only runs that reach a
    /// terminus count. Flagging an internal histidine cluster as a cloning
    /// artifact would be the annotation layer itself misleading, which is the
    /// one thing §7 cannot afford.
    static func terminalHistidineRuns(_ s: Structure) -> Set<Int> {
        var flagged = Set<Int>()
        var runsByChain: [Int: [[Int]]] = [:]
        var current: [Int] = []
        var currentChain = -1

        func close() {
            if current.count >= tagMinimumRun, currentChain >= 0 {
                runsByChain[currentChain, default: []].append(current)
            }
            current = []
        }

        for (i, r) in s.residues.enumerated() {
            if r.compID == "HIS", r.chainIndex == currentChain || current.isEmpty {
                if current.isEmpty { currentChain = r.chainIndex }
                current.append(i)
            } else {
                close()
                currentChain = r.compID == "HIS" ? r.chainIndex : -1
                current = r.compID == "HIS" ? [i] : []
            }
        }
        close()

        // Keep only runs touching the first or last residue of their chain.
        for (chain, runs) in runsByChain {
            let indices = s.residues.indices.filter {
                s.residues[$0].chainIndex == chain
            }
            guard let first = indices.first, let last = indices.last else {
                continue
            }
            for run in runs where run.contains(first) || run.contains(last) {
                flagged.formUnion(run)
            }
        }
        return flagged
    }

    /// Engineered mutations and fusion partners need a REFERENCE SEQUENCE,
    /// which mmCIF does not carry — so they cannot be derived from the file
    /// alone and are reported as undetermined.
    ///
    /// §7 lists both, and saying "none found" would be the annotation layer
    /// lying by omission: a GPCR structure with ten thermostabilising
    /// mutations would come back clean. An explicit "not determinable from this
    /// file" is the honest answer, and it tells the caller what to go and get.
    public static let requiresExternalReference: Set<HonestyFlag> = [
        .engineeredMutation, .fusionPartner,
    ]

    public static func isDeterminableFromFile(_ flag: HonestyFlag) -> Bool {
        !requiresExternalReference.contains(flag)
    }

    public struct Summary: Sendable {
        public let counts: [HonestyFlag: Int]
        public let undetermined: Set<HonestyFlag>
        public var text: String {
            var l: [String] = []
            for f in HonestyFlag.allCases {
                if let n = counts[f], n > 0 {
                    l.append("\(f.rawValue): \(n) "
                             + "(\(texture(for: f).rawValue))")
                }
            }
            if !undetermined.isEmpty {
                let names = undetermined.map(\.rawValue).sorted()
                    .joined(separator: ", ")
                l.append("not determinable from this file: \(names)")
            }
            return l.isEmpty ? "nothing unusual in this model"
                             : l.joined(separator: "\n")
        }
    }

    public static func summarise(_ flagged: [FlaggedResidue]) -> Summary {
        var counts: [HonestyFlag: Int] = [:]
        for f in flagged {
            for flag in f.flags { counts[flag, default: 0] += 1 }
        }
        return Summary(counts: counts, undetermined: requiresExternalReference)
    }
}
