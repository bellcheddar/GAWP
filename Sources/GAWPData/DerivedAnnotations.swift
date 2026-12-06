// DerivedAnnotations.swift — what a structure says about itself, on load.
//
// **MARC: "add more onscreen annotations for motifs and annotated residues
// automatically when a structure loaded, all annotations should be
// interactive with the structure."**
//
// `ANNOTATION.md` §3 already fixes the shape: "a motif is a named resolver
// returning a frozen residue or atom set, plus the evidence that produced
// it." Every annotation below is one of those — a name, the residues, and
// the criterion, printed the way `measure` prints its criteria so a reader
// can tell what was claimed and on what basis.
//
// **ONLY WHAT THE FILE ITSELF SUPPORTS.** §4 wants UniProt, InterPro and a
// family classifier on load. Those need the network or a model, and GAWP's
// privacy promise is that nothing about an unpublished structure leaves the
// machine without per-request consent. So this computes the honest subset
// that needs neither:
//
//   - geometry the coordinates prove: disulphides, metal coordination,
//     ligand contacts;
//   - sequence patterns, as PROSITE writes them;
//   - what the file declares: modified residues, unmodelled gaps.
//
// A Pfam domain or a catalytic triad from a database is a different layer
// and is NOT invented here. An annotation this file cannot support is
// absent rather than guessed, which is R2.
//
// **AND EVERY ONE IS A SELECTION.** `phrase` renders the residue set as a
// sentence the grammar already parses, so clicking an annotation selects it
// in the structure through the same `select` statement a user could type.
// That is what makes them interactive rather than decorative.
import Foundation

public struct DerivedAnnotation: Sendable, Equatable {

    public enum Kind: String, Sendable, CaseIterable {
        case disulphide, metalSite, ligandContact
        case motif, modifiedResidue, chainBreak

        /// What to call a number of them, in English rather than in the
        /// case name. The margin printed "3 ligandContact · 2 metalSite",
        /// which is a raw identifier leaking into the one surface the
        /// house style governs most strictly.
        public func counted(_ n: Int) -> String {
            let one: String
            switch self {
            case .disulphide:      one = "disulphide"
            case .metalSite:       one = "metal site"
            case .ligandContact:   one = "ligand site"
            // **NOT "motif", BECAUSE THAT WORD IS TAKEN.**
            //
            // These are PROSITE regex hits, and `motif` in this app means
            // a named region from a motif source — KLIFS, GPCRdb or the
            // computed families. The margin listed `4 motifs` from this
            // kind directly above `cross-brace zinc module · from the
            // ions`, two different `ANNOTATION.md` §2 layers under one
            // word, with nothing to tell a reader which was measured from
            // coordinates and which was matched against a pattern. §2
            // asks that the layers be distinguishable at all times.
            //
            // The individual labels already got this right — the suite
            // next door requires every pattern name to contain `pattern`
            // or `sequon`, because a pattern hit is not a function. Only
            // the heading that counted them had the ambiguous word.
            case .motif:           one = "sequence pattern"
            case .modifiedResidue: one = "modified residue"
            case .chainBreak:      one = "gap"
            }
            return "\(n) \(one)\(n == 1 ? "" : "s")"
        }

        /// How the sequence panel marks it. Shape carries the meaning, so a
        /// colour-blind reader loses nothing — the same rule the selection
        /// highlight follows.
        public var glyph: String {
            switch self {
            case .disulphide:      "S"
            case .metalSite:       "M"
            case .ligandContact:   "L"
            case .motif:           "*"
            case .modifiedResidue: "+"
            case .chainBreak:      "/"
            }
        }
    }

    public let kind: Kind
    /// What to call it: "disulphide 6–127", "P-loop", "Zn site".
    public let label: String
    /// Residue indices into `Structure.residues`.
    public let residues: [Int]
    /// **THE CRITERION, NOT JUST THE ANSWER.** "SG–SG ≤ 2.5 Å" or
    /// "[AG]-x(4)-G-K-[ST]". A claim a reader cannot check is worth less
    /// than no claim, which is what `measure` already decided.
    public let evidence: String
    /// The ligand or ion the site is a site FOR, when there is one. Set
    /// only for `.ligandContact` and `.metalSite`, the kinds whose
    /// residues are defined by a distance to something.
    public let subject: String?

    /// **THE ANNOTATION AS A SENTENCE THE GRAMMAR PARSES.**
    ///
    /// This is what makes an annotation interactive rather than
    /// decorative: clicking it submits this line, so selecting a
    /// disulphide is the same act, through the same path, as typing
    /// `select residues 3 and 40 of chain A`. §1 allows no other route.
    ///
    /// Nil when the residues span more than one chain or have no author
    /// numbering — a phrase that cannot be written honestly is not
    /// written. `measure` already made that choice.
    public func phrase(in s: Structure) -> String? {
        // **A SITE IS BEST SAID AS ITS OWN CRITERION.**
        //
        // `residues within 4 angstroms of ATP` beats a list of
        // twenty-three numbers three ways: it says WHY those residues, it
        // is the same sentence the annotation was computed from, and the
        // grammar resolves it live rather than freezing a list that a
        // later `load` would make wrong.
        //
        // It also fixes a real defect. Measured before this was written:
        // clicking the ATP site on 1ATP selected `residue 49 in chain E`
        // — ONE residue — because the site spans chains E and I and a
        // list phrase refuses to cross a chain. A distance crosses chains
        // without any trouble.
        if let ligand = subject {
            let d = kind == .metalSite ? "3" : "4"
            return "residues within \(d) angstroms of \(ligand)"
        }
        var chains = Set<String>()
        var numbers: [Int] = []
        for r in residues {
            guard r >= 0, r < s.residues.count else { return nil }
            let res = s.residues[r]
            guard let n = res.authSeqID else { return nil }
            let c = Int(res.chainIndex)
            guard c >= 0, c < s.chains.count else { return nil }
            chains.insert(s.chains[c].authAsymID)
            numbers.append(n)
        }
        guard chains.count == 1, let chain = chains.first,
              !numbers.isEmpty else { return nil }
        let sorted = Array(Set(numbers)).sorted()
        if sorted.count == 1 {
            return "residue \(sorted[0]) of chain \(chain)"
        }
        // A contiguous run reads as a range, which is both shorter and
        // what a person would have typed.
        if sorted.count > 2, sorted.last! - sorted.first! == sorted.count - 1 {
            return "residues \(sorted.first!) to \(sorted.last!) of chain \(chain)"
        }
        let list = sorted.map(String.init)
        let body = list.count == 2
            ? list.joined(separator: " and ")
            : list.dropLast().joined(separator: ", ") + " and " + list.last!
        return "residues \(body) of chain \(chain)"
    }

    public init(kind: Kind, label: String, residues: [Int],
                evidence: String, subject: String? = nil) {
        self.kind = kind
        self.label = label
        self.residues = residues
        self.evidence = evidence
        self.subject = subject
    }
}

public enum DerivedAnnotations {

    /// Everything the structure supports, in a stable order.
    public static func all(in s: Structure) -> [DerivedAnnotation] {
        disulphides(in: s) + metalSites(in: s) + ligandContacts(in: s)
            + motifs(in: s) + modifiedResidues(in: s) + chainBreaks(in: s)
    }

    // MARK: - Geometry the coordinates prove

    /// **DISULPHIDES, FROM THE SULPHURS.**
    ///
    /// A cystine's SG–SG distance is 2.03 Å give or take; 2.5 Å is the
    /// usual cut and is loose enough for a modest-resolution structure
    /// without reaching the 3.5 Å where two free cysteines merely sit near
    /// each other. Read from the coordinates rather than from the file's
    /// SSBOND records, because plenty of files have none and a bond that is
    /// there is there.
    public static func disulphides(in s: Structure) -> [DerivedAnnotation] {
        var sg: [(residue: Int, x: Float, y: Float, z: Float)] = []
        for (r, res) in s.residues.enumerated() where res.compID == "CYS" {
            for i in res.atoms where s.atomNames.indices
                .contains(Int(s.atoms.nameID[i])) {
                guard s.atomNames[Int(s.atoms.nameID[i])] == "SG" else {
                    continue
                }
                sg.append((r, s.atoms.x[i], s.atoms.y[i], s.atoms.z[i]))
            }
        }
        var out: [DerivedAnnotation] = []
        for a in 0..<sg.count {
            for b in (a + 1)..<sg.count {
                let dx = sg[a].x - sg[b].x
                let dy = sg[a].y - sg[b].y
                let dz = sg[a].z - sg[b].z
                let d = (dx * dx + dy * dy + dz * dz).squareRoot()
                guard d <= 2.5 else { continue }
                let n1 = s.residues[sg[a].residue].authSeqID
                let n2 = s.residues[sg[b].residue].authSeqID
                let name = [n1, n2].compactMap { $0 }.map(String.init)
                    .joined(separator: "–")
                out.append(DerivedAnnotation(
                    kind: .disulphide,
                    label: name.isEmpty ? "disulphide" : "disulphide \(name)",
                    residues: [sg[a].residue, sg[b].residue],
                    evidence: String(format: "SG–SG %.2f Å ≤ 2.5 Å", d)))
            }
        }
        return out
    }

    /// Metals the file contains, and what coordinates them.
    ///
    /// 3.0 Å to any N, O or S: wide enough for the long Mg–O and Ca–O
    /// distances, tight enough to exclude second-shell water. A metal with
    /// nothing within that is still reported — an uncoordinated ion in a
    /// model is a fact about the model.
    public static func metalSites(in s: Structure) -> [DerivedAnnotation] {
        // **THE SHARED SET.** This read `[11…30]`, which stops at zinc,
        // so a molybdenum or mercury site was invisible here and
        // reported by `Interactions`. See `Element.coordinatingMetals`.
        let metals = Element.coordinatingMetals
        let donors: Set<UInt8> = [7, 8, 16]
        var out: [DerivedAnnotation] = []
        for (r, res) in s.residues.enumerated() {
            guard res.atoms.count == 1, let m = res.atoms.first,
                  metals.contains(s.atoms.elementZ[m]) else { continue }
            var near: Set<Int> = []
            for i in 0..<s.atomCount where donors.contains(s.atoms.elementZ[i]) {
                let dx = s.atoms.x[i] - s.atoms.x[m]
                let dy = s.atoms.y[i] - s.atoms.y[m]
                let dz = s.atoms.z[i] - s.atoms.z[m]
                guard dx * dx + dy * dy + dz * dz <= 9.0 else { continue }
                let rr = Int(s.atoms.residueIndex[i])
                if rr >= 0, rr != r { near.insert(rr) }
            }
            out.append(DerivedAnnotation(
                kind: .metalSite,
                label: "\(elementCased(res.compID)) site",
                residues: [r] + near.sorted(),
                evidence: "\(near.count) N/O/S within 3.0 Å",
                subject: res.compID))
        }
        return out
    }

    /// Residues lining a ligand, at the 4.0 Å a binding-site figure uses.
    ///
    /// Waters and ions are excluded: a water contact is not a binding site,
    /// and ions have their own annotation above.
    public static func ligandContacts(in s: Structure) -> [DerivedAnnotation] {
        let skip: Set<String> = ["HOH", "DOD", "WAT"]
        // **THE SHARED SET.** This read `[11…30]`, which stops at zinc,
        // so a molybdenum or mercury site was invisible here and
        // reported by `Interactions`. See `Element.coordinatingMetals`.
        let metals = Element.coordinatingMetals
        var out: [DerivedAnnotation] = []
        for res in s.residues {
            guard !skip.contains(res.compID), !res.atoms.isEmpty,
                  res.atoms.allSatisfy({ s.atoms.isHetatm[$0] }),
                  // A modified residue is peptide-bonded into the chain,
                  // not bound to it. See `hasBackbone`.
                  !hasBackbone(res, in: s) else {
                continue
            }
            if res.atoms.count == 1,
               metals.contains(s.atoms.elementZ[res.atoms.lowerBound]) {
                continue
            }
            var near: Set<Int> = []
            for i in res.atoms {
                for j in 0..<s.atomCount where !s.atoms.isHetatm[j] {
                    let dx = s.atoms.x[j] - s.atoms.x[i]
                    let dy = s.atoms.y[j] - s.atoms.y[i]
                    let dz = s.atoms.z[j] - s.atoms.z[i]
                    guard dx * dx + dy * dy + dz * dz <= 16.0 else { continue }
                    let rr = Int(s.atoms.residueIndex[j])
                    if rr >= 0 { near.insert(rr) }
                }
            }
            guard !near.isEmpty else { continue }
            out.append(DerivedAnnotation(
                kind: .ligandContact,
                label: "\(elementCased(res.compID)) site",
                residues: near.sorted(),
                evidence: "\(near.count) residues within 4.0 Å of \(res.compID)",
                subject: res.compID))
        }
        return out
    }
}

public extension DerivedAnnotations {

    /// **SEQUENCE MOTIFS, AS PROSITE WRITES THEM.**
    ///
    /// A small, deliberately conservative set: each is a pattern a
    /// structural biologist would recognise on sight, each is specific
    /// enough that a hit is worth looking at, and each carries its own
    /// pattern as evidence so a reader can judge it.
    ///
    /// **A PATTERN HIT IS NOT A FUNCTION.** A P-loop match means those
    /// residues match the P-loop pattern — not that the protein is a
    /// kinase, and not that this site binds anything. The labels say
    /// "pattern" for that reason. Calling a motif by its function is how a
    /// figure ends up asserting biology the coordinates do not support.
    static let patterns: [(name: String, prosite: String, regex: String)] = [
        // Walker A / P-loop: the phosphate-binding loop of P-loop NTPases.
        ("P-loop pattern", "[AG]-x(4)-G-K-[ST]", "[AG].{4}GK[ST]"),
        // Walker B: hhhhDE, the magnesium-binding aspartate.
        ("Walker B pattern", "[LIVMF](4)-D-E", "[LIVMF]{4}DE"),
        // N-glycosylation sequon. Proline at x abolishes it, hence [^P].
        ("N-glycosylation sequon", "N-{P}-[ST]", "N[^P][ST]"),
        // Zinc-binding protease motif.
        ("HExxH pattern", "H-E-x(2)-H", "HE..H"),
        // The thioredoxin / disulphide-exchange motif.
        ("CxxC pattern", "C-x(2)-C", "C..C"),
        // The kinase activation-loop aspartate.
        ("DFG pattern", "D-F-G", "DFG"),
        // Aspartic-protease catalytic motif.
        ("DTG pattern", "D-[ST]-G", "D[ST]G"),
    ]

    static func motifs(in s: Structure) -> [DerivedAnnotation] {
        var out: [DerivedAnnotation] = []
        // Per chain: a pattern must not span a chain boundary, and a gap in
        // the model is not a gap in the sequence a pattern is read against.
        for chain in s.chains {
            var letters = ""
            var index: [Int] = []
            for r in chain.residues {
                guard r >= 0, r < s.residues.count,
                      let one = oneLetter(s.residues[r].compID) else { continue }
                letters.append(one)
                index.append(r)
            }
            guard letters.count >= 3 else { continue }
            for p in patterns {
                guard let rx = try? NSRegularExpression(pattern: p.regex)
                else { continue }
                let ns = letters as NSString
                for m in rx.matches(in: letters, range:
                                        NSRange(location: 0, length: ns.length)) {
                    let lo = m.range.location
                    let hi = lo + m.range.length - 1
                    guard lo >= 0, hi < index.count else { continue }
                    let residues = Array(index[lo...hi])
                    let first = s.residues[residues[0]].authSeqID
                    let at = first.map { " at \($0)" } ?? ""
                    out.append(DerivedAnnotation(
                        kind: .motif,
                        label: "\(p.name)\(at) · chain \(chain.authAsymID)",
                        residues: residues,
                        evidence: "PROSITE \(p.prosite)"))
                }
            }
        }
        return out
    }

    /// Residues the file itself says are not standard — MSE, TPO, SEP and
    /// the rest. Not a guess: the component is simply not one of the
    /// twenty, and `oneLetter` says so.
    static func modifiedResidues(in s: Structure) -> [DerivedAnnotation] {
        var out: [DerivedAnnotation] = []
        for chain in s.chains {
            for r in chain.residues {
                guard r >= 0, r < s.residues.count else { continue }
                let res = s.residues[r]
                // **A NUCLEOTIDE IS NOT A MODIFIED AMINO ACID.** Measured
                // before this was written: 1BNA, the Drew–Dickerson
                // dodecamer, reported 24 "modified residues" — every DA,
                // DC, DG and DT in it, because they are not among the
                // twenty. A detector that calls an ordinary B-DNA duplex
                // 24 modifications is worse than no detector.
                guard isPolymerResidue(res.compID),
                      oneLetter(res.compID) == nil,
                      nucleotide(res.compID) == nil,
                      // In the chain, by either evidence: an ATOM record,
                      // or a backbone on a HETATM one. TPO and SEP are
                      // HETATM throughout and are still residues.
                      res.atoms.contains(where: { !s.atoms.isHetatm[$0] })
                        || hasBackbone(res, in: s)
                else { continue }
                let at = res.authSeqID.map { " \($0)" } ?? ""
                out.append(DerivedAnnotation(
                    kind: .modifiedResidue,
                    label: "\(res.compID)\(at)",
                    residues: [r],
                    evidence: "in the polymer, not one of the twenty"))
            }
        }
        return out
    }

    /// **WHERE THE MODEL STOPS AND STARTS AGAIN.**
    ///
    /// A jump in author numbering inside one chain is a disordered loop
    /// nobody modelled. §7's honesty layer: a reader measuring across one
    /// of these is measuring across nothing.
    static func chainBreaks(in s: Structure) -> [DerivedAnnotation] {
        var out: [DerivedAnnotation] = []
        for chain in s.chains {
            // **POLYMER RESIDUES ONLY.** Measured before this was written:
            // 1ATP reported 47 gaps. A chain's residue range includes its
            // waters and ligands, and ordered waters are numbered 401, 402,
            // 518… so every jump between them counted as a disordered loop.
            // A gap means the POLYMER stops and starts again.
            let rs = chain.residues.filter {
                $0 >= 0 && $0 < s.residues.count
                    && isPolymerResidue(s.residues[$0].compID)
            }
            for (a, b) in zip(rs, rs.dropFirst()) {
                guard let n1 = s.residues[a].authSeqID,
                      let n2 = s.residues[b].authSeqID,
                      n2 > n1 + 1 else { continue }
                out.append(DerivedAnnotation(
                    kind: .chainBreak,
                    label: "gap \(n1)–\(n2) · chain \(chain.authAsymID)",
                    residues: [a, b],
                    evidence: "\(n2 - n1 - 1) residue(s) not modelled"))
            }
        }
        return out
    }

    /// **DOES THIS RESIDUE HAVE A PROTEIN BACKBONE?**
    ///
    /// The test that separates a modified residue from a bound ligand,
    /// and it is chemical rather than a naming convention. Phosphothreonine
    /// and phosphoserine are written as HETATM records — they are not
    /// standard components — but they are peptide-bonded into the chain
    /// and carry N, CA and C like any other residue. ATP does not.
    ///
    /// **MEASURED, NOT ASSUMED.** 1ATP listed "TPO site" and "SEP site"
    /// among its ligand sites: PKA's activation-loop phosphothreonine 197
    /// and phosphoserine 338, reported as though something had bound
    /// there. For a kinase those two residues are the point of the
    /// structure, and calling them ligands is exactly the kind of
    /// confident wrong answer R2 forbids.
    static func hasBackbone(_ r: Residue, in s: Structure) -> Bool {
        var n = false, ca = false, c = false
        for i in r.atoms {
            let id = Int(s.atoms.nameID[i])
            guard id >= 0, id < s.atomNames.count else { continue }
            switch s.atomNames[id] {
            case "N":  n = true
            case "CA": ca = true
            case "C":  c = true
            default:   break
            }
        }
        return n && ca && c
    }

    /// An element symbol as chemistry writes it — "Mn", not the file's
    /// "MN". The margin listed "MN site", which is a PDB column leaking
    /// into prose.
    static func elementCased(_ compID: String) -> String {
        let c = compID.uppercased()
        guard c.count == 2, c.allSatisfy({ $0.isLetter }) else { return compID }
        return c.prefix(1) + c.dropFirst().lowercased()
    }

    /// Whether a component is part of a biological polymer — one of the
    /// twenty, a standard nucleotide, or a modified version of either that
    /// still sits in the chain. Waters, ions and free ligands are not.
    static func isPolymerResidue(_ compID: String) -> Bool {
        let c = compID.uppercased()
        if ["HOH", "DOD", "WAT"].contains(c) { return false }
        if oneLetter(c) != nil || nucleotide(c) != nil { return true }
        // A modified residue keeps a three-letter code and sits between
        // two standard ones; a free ligand does not. The caller checks the
        // ATOM/HETATM record for that, so anything else is allowed through
        // here and filtered there.
        return c.count == 3
    }

    /// Standard nucleotides, DNA and RNA.
    static func nucleotide(_ compID: String) -> Character? {
        [
            "DA": "A", "DC": "C", "DG": "G", "DT": "T", "DU": "U",
            "A": "A", "C": "C", "G": "G", "U": "U", "T": "T", "I": "I",
        ][compID.uppercased()]
    }

    /// One-letter code, or nil for anything that is not one of the twenty.
    static func oneLetter(_ compID: String) -> Character? {
        [
            "ALA": "A", "ARG": "R", "ASN": "N", "ASP": "D", "CYS": "C",
            "GLN": "Q", "GLU": "E", "GLY": "G", "HIS": "H", "ILE": "I",
            "LEU": "L", "LYS": "K", "MET": "M", "PHE": "F", "PRO": "P",
            "SER": "S", "THR": "T", "TRP": "W", "TYR": "Y", "VAL": "V",
        ][compID.uppercased()]
    }
}
