import Foundation

/// **WHICH LIGAND THE CARD IS ABOUT.**
///
/// Marc, 2026-12-02, on the fifth margin tab: *"an annotated RDKit panel
/// showing the main ligand or cofactor (not crystallisation artifacts, use
/// navigation to switch if there are multiple)"*.
///
/// **"NOT CRYSTALLISATION ARTIFACTS" IS A JUDGEMENT, SO IT IS WRITTEN DOWN
/// AND NOT GUESSED AT THE DRAW.** A structure routinely carries glycerol
/// from the cryoprotectant, sulfate from the precipitant and a chloride
/// from the buffer, and a card that opened on the first het group it found
/// would show glycerol for half the PDB. Ranking them in a view would put
/// the judgement somewhere no test can reach it, which is how a rule
/// becomes folklore.
///
/// **THE RANKING IS BY EVIDENCE, NOT BY A LIST ALONE.** A list of known
/// additives is necessary and not sufficient: ATP is not on it and neither
/// is a novel inhibitor, but neither is every buffer component anyone has
/// ever used. So three things decide, in order — whether the component is a
/// known additive, how large it is, and how much protein it touches. A big
/// molecule in a deep pocket is the subject of the structure; a four-atom
/// ion on the surface is not.
public enum LigandChoice {

    /// **THE PDB'S OWN COMMON ADDITIVES.** Every one of these appears in
    /// thousands of entries as a cryoprotectant, precipitant, buffer or
    /// detergent. Being on this list DEMOTES a component; it does not
    /// remove it, because any of them can be the real subject — there are
    /// structures solved to understand glycerol binding, and a card that
    /// refused to show one would be wrong in a way its user cannot fix.
    public static let commonAdditives: Set<String> = [
        // cryoprotectants and polyols
        "GOL", "EDO", "PEG", "PG4", "PGE", "1PE", "2PE", "P6G", "7PE",
        "MPD", "TRS", "BTB", "MES", "EPE", "DOD",
        // precipitants, buffers and salts
        "SO4", "PO4", "ACT", "ACY", "CIT", "FLC", "TAR", "MLA", "MLI",
        "FMT", "OXL", "SCN", "AZI", "NO3", "CO3", "BR", "IOD",
        // ions that are usually from the buffer
        "CL", "NA", "K", "LI", "CS", "RB", "SR", "BA",
        // detergents and small organics that come with the drop
        "DMS", "IMD", "BME", "DTT", "EOH", "IPA", "ACN", "URE", "GAI",
        "SIN", "SRT", "NH4", "UNX", "UNL",
        // **THE LIPIDS AND DETERGENTS A MEMBRANE PROTEIN ARRIVES IN.**
        //
        // Added after 2RH1 ranked CHOLESTEROL above CARAZOLOL — the
        // β2-adrenergic receptor's card opening on the lipid that
        // stabilised the crystal rather than on the drug the structure
        // was solved to show. Cholesterol is 28 heavy atoms against
        // carazolol's 22, so size alone put it first, and size alone is
        // what the first version trusted.
        //
        // A lipidic cubic phase component is a crystallisation additive
        // in exactly the sense glycerol is: it is in the drop because of
        // how the experiment was done. Some of these ARE the subject —
        // there are structures of cholesterol binding sites — which is
        // why this list demotes rather than excludes.
        "CLR", "CHS", "Y01", "OLC", "OLA", "OLB", "PLM", "MYR", "STE",
        "LDA", "LMT", "DDQ", "BOG", "BNG", "C8E", "P15", "PX4", "12P",
        "HEX", "D10", "D12", "HTG", "NG6", "CPS", "PC1", "PCW", "PEE",
        "PGW", "SOG", "UND", "MC3", "POV", "PEF", "PSC", "LMN", "LMU",
    ]

    /// **IONS THAT ARE OFTEN STRUCTURAL and are not demoted as hard.**
    /// A zinc in a zinc finger and a magnesium on a nucleotide are the
    /// point of the structure; the same elements also arrive from the
    /// buffer. They sit between the two, and what separates them is the
    /// third signal — how much protein they touch.
    public static let possiblyStructural: Set<String> = [
        "ZN", "MG", "MN", "CA", "FE", "FE2", "CU", "CU1", "NI", "CO",
        "CD", "HG", "MO", "W", "V", "SE",
    ]

    /// One candidate, with everything the ranking used, so a reader can
    /// disagree with the order rather than only with the answer.
    public struct Candidate: Sendable, Equatable, Identifiable {
        public var id: String { "\(code)|\(chain)|\(number)" }
        /// `ATP`, `MN`, `GOL`.
        public let code: String
        /// The component's own name from the file, where it states one.
        public let name: String?
        /// Author chain and number, for naming it and for selecting it.
        public let chain: String
        public let number: Int
        /// Atom indices, so a click reaches the figure.
        public let atoms: [Int]
        /// Heavy atoms: the first signal of whether this is a molecule or
        /// an ion.
        public let heavyAtoms: Int
        /// **HOW MANY POLYMER RESIDUES IT TOUCHES**, within 4.5 Å. A
        /// ligand in a pocket is surrounded; a glycerol on the surface
        /// has two or three neighbours and a lattice chloride often one.
        public let contacts: Int
        /// Why it sits where it does, in words, for the panel and for a
        /// failing test to print.
        public let reason: String
        /// **HOW MANY COPIES OF THIS COMPONENT ARE BOUND.**
        ///
        /// 6VXX — the spike trimer — carries sixty-three NAG, one
        /// molecule repeated at every glycosylation site, and the card
        /// read "1 of 63". Marc asked for navigation *"to switch if there
        /// are multiple"*, and he meant multiple LIGANDS: stepping
        /// through sixty-three copies of one sugar to discover they are
        /// all the same sugar is not switching between anything.
        ///
        /// The ranking still sees every copy — the best-placed one is the
        /// one shown, and its own contacts are what ranked it — but the
        /// navigation steps between distinct components.
        public let copies: Int
        /// The score the order came from. Higher is more likely the
        /// subject of the structure.
        public let score: Double

        public init(code: String, name: String?, chain: String, number: Int,
                    atoms: [Int], heavyAtoms: Int, contacts: Int,
                    reason: String, score: Double, copies: Int = 1) {
            self.code = code
            self.name = name
            self.chain = chain
            self.number = number
            self.atoms = atoms
            self.heavyAtoms = heavyAtoms
            self.contacts = contacts
            self.reason = reason
            self.score = score
            self.copies = copies
        }

        /// `ATP 355 E`, the way every other surface names a residue.
        public var label: String {
            chain.isEmpty ? "\(code) \(number)" : "\(code) \(number) \(chain)"
        }

        /// The sentence a click writes. §1: nothing changes the figure
        /// without a script line.
        public var statement: String {
            chain.isEmpty
                ? "select residue \(number)"
                : "select residue \(number) of chain \(chain)"
        }

        /// **THE PHRASE THE RULER'S PATH TAKES.** A card click goes
        /// through `openFromPanel`, so the view lands on the ligand
        /// rather than selecting it somewhere off screen.
        public var phrase: String {
            chain.isEmpty
                ? "residue \(number)"
                : "residue \(number) of chain \(chain)"
        }
    }

    /// **HOW CLOSE COUNTS AS TOUCHING.** 4.5 Å is the cutoff the
    /// interaction profile beside this uses for a hydrophobic contact, so
    /// the two surfaces agree about what being near something means.
    public static let contactDistance: Float = 4.5

    /// Every non-polymer, non-water component in the structure, best
    /// first. Empty for a structure with nothing bound, which is a fact
    /// and not a failure.
    public static func rank(in s: Structure) -> [Candidate] {
        var grouped: [Int: [Int]] = [:]
        for i in 0..<s.atomCount {
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, r < s.residues.count else { continue }
            let residue = s.residues[r]
            if s.entities[residue.entityID]?.type == .polymer { continue }
            if ["HOH", "DOD", "WAT"].contains(residue.compID.uppercased()) {
                continue
            }
            grouped[r, default: []].append(i)
        }
        guard !grouped.isEmpty else { return [] }

        // **A GRID, NOT EVERY PAIR.**
        //
        // The first version compared each candidate's atoms against every
        // polymer atom in turn. On 6VXX — the spike trimer, 23,694 atoms
        // and 63 bound components — that is tens of millions of distance
        // tests, and it took 13.8 seconds. The ranking is computed from
        // `body`, on the main actor, so that was 13.8 seconds of frozen
        // window before the margin drew at all.
        //
        // `NeighbourGrid` has been in `Selection` since Phase 1 and does
        // exactly this: bucket the atoms once, then ask each ligand atom
        // only for what is near it.
        var polymerAtoms: [Int] = []
        for i in 0..<s.atomCount {
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, r < s.residues.count else { continue }
            if s.entities[s.residues[r].entityID]?.type == .polymer {
                polymerAtoms.append(i)
            }
        }
        // One cell per cutoff, which is what makes a lookup a constant
        // number of buckets rather than a sweep.
        let grid = NeighbourGrid(x: s.atoms.x, y: s.atoms.y, z: s.atoms.z,
                                 atoms: polymerAtoms,
                                 cellSize: contactDistance)

        var out: [Candidate] = []
        for (residueIndex, atoms) in grouped {
            let residue = s.residues[residueIndex]
            let code = residue.compID.uppercased()
            let heavy = atoms.filter { i in
                i < s.atoms.elementZ.count && s.atoms.elementZ[i] > 1
            }.count
            let touching = contacts(of: atoms, near: grid, in: s)

            // **THE SCORE, and what each part of it is for.**
            //
            // Size dominates, because the subject of a structure is
            // almost always the largest thing bound to it. Contacts break
            // the ties that size leaves — two ions of equal size, one
            // buried and one on the surface — and the additive list
            // demotes without excluding.
            // **BURIAL COUNTS AS MUCH AS SIZE, PER UNIT.**
            //
            // The first version weighted heavy atoms twice and contacts
            // once, so a big molecule lying along the surface outranked a
            // smaller one in a pocket — which is how 2RH1's cholesterol
            // came first. The subject of a structure is the thing the
            // protein closes around, and the contact count is the only
            // signal here that measures that.
            var score = Double(heavy) * 2 + Double(touching) * 2
            var reasons: [String] = []
            if commonAdditives.contains(code) {
                // Enough to put glycerol (6 heavy atoms) below almost
                // anything else, and not enough to hide it when it is all
                // there is.
                score -= 40
                reasons.append("a common crystallisation additive")
            } else if possiblyStructural.contains(code) {
                // An ion that may be structural: judged on its burial
                // rather than on its element.
                score -= 6
                reasons.append(touching >= 3
                               ? "an ion with \(touching) protein contacts, so probably structural"
                               : "an ion with \(touching) protein contact\(touching == 1 ? "" : "s")")
            }
            if heavy >= 10 {
                reasons.append("\(heavy) heavy atoms")
            } else if heavy == 1 {
                reasons.append("a single atom")
            } else {
                reasons.append("\(heavy) heavy atoms")
            }
            if touching > 0, !possiblyStructural.contains(code) {
                reasons.append("\(touching) protein contact\(touching == 1 ? "" : "s")")
            }

            let chain = residue.chainIndex < s.chains.count
                ? s.chains[residue.chainIndex].authAsymID : ""
            out.append(Candidate(
                code: code,
                name: s.components[residue.compID]?.name,
                chain: chain,
                number: residue.authSeqID ?? 0,
                atoms: atoms.sorted(),
                heavyAtoms: heavy,
                contacts: touching,
                reason: reasons.joined(separator: ", "),
                score: score))
        }
        // **A STABLE ORDER.** Score first, then the code and the number,
        // so two equal candidates do not swap places between runs — the
        // defect that drew dasatinib three different ways.
        let ranked = out.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.code != b.code { return a.code < b.code }
            return a.number < b.number
        }
        // **ONE ENTRY PER COMPONENT, carrying how many there are.**
        //
        // The best-placed copy represents the rest, because it is the one
        // whose contacts earned the position. A reader who wants a
        // particular copy clicks it on the figure; a reader looking at
        // the card wants to know what is bound, not how many times.
        var seen = Set<String>()
        return ranked.compactMap { candidate -> Candidate? in
            guard seen.insert(candidate.code).inserted else { return nil }
            let copies = ranked.filter { $0.code == candidate.code }.count
            guard copies > 1 else { return candidate }
            return Candidate(
                code: candidate.code, name: candidate.name,
                chain: candidate.chain, number: candidate.number,
                atoms: candidate.atoms, heavyAtoms: candidate.heavyAtoms,
                contacts: candidate.contacts,
                reason: "\(copies) copies bound, "
                      + "best placed at \(candidate.label), "
                      + candidate.reason,
                score: candidate.score, copies: copies)
        }
    }

    /// Distinct polymer residues within `contactDistance` of these atoms,
    /// asked of a grid rather than of every atom in the structure.
    static func contacts(of atoms: [Int], near grid: NeighbourGrid,
                         in s: Structure) -> Int {
        let cutoff = contactDistance * contactDistance
        var residues = Set<Int>()
        for i in atoms {
            guard i < s.atoms.x.count else { continue }
            let px = s.atoms.x[i], py = s.atoms.y[i], pz = s.atoms.z[i]
            for j in grid.neighbours(ofX: px, py, pz,
                                     radius: contactDistance) {
                guard j < s.atoms.x.count else { continue }
                let dx = px - s.atoms.x[j]
                let dy = py - s.atoms.y[j]
                let dz = pz - s.atoms.z[j]
                if dx * dx + dy * dy + dz * dz <= cutoff {
                    residues.insert(Int(s.atoms.residueIndex[j]))
                }
            }
        }
        return residues.count
    }
}
