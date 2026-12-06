// PDBReader.swift — legacy PDB, which is still the format on everyone's disk.
//
// **GAWP CLAIMED TO READ `.pdb` AND COULD NOT.** The app's empty state offered
// the extension, the support page listed it, and a dropped file answered
// "could not be read". Marc: *"this is currently the standard alongside the
// new mmCIF, so make sure it is fully supported throughout."* He is right about
// the standing: the PDB has served mmCIF as its primary format since 2014 and
// every crystallographer's working directory is still full of `.pdb`.
//
// **PDB IS FIXED-COLUMN, NOT WHITESPACE-DELIMITED, and that is the thing a
// naive parser gets wrong.** The fields abut and run together in real files:
//
//     ATOM   1234  CA AARG A 123A     11.111  22.222  33.333  0.50 25.00   C
//                     ^^   ^     ^
//                     |    |     insertion code, column 27
//                     |    altLoc A, column 17, with no space before the resName
//                     atom name occupying columns 13-16
//
// Splitting that on whitespace yields `AARG` for a residue and loses the altLoc
// entirely. A residue number of 1234 or an x of -123.456 abuts its neighbour
// just as happily. So every field here is taken BY COLUMN, per the PDB format
// specification v3.30, and the one place a value is inferred rather than read
// (the element, when columns 77-78 are blank) says so.
import Foundation

public enum PDBReader {

    public enum Failure: Error, CustomStringConvertible {
        case noAtoms
        case notText

        public var description: String {
            switch self {
            case .noAtoms:
                "this file has no ATOM or HETATM records, so there are no "
                + "coordinates to read"
            case .notText:
                "this file is not text GAWP can decode as a PDB entry"
            }
        }
    }

    public static let readableExtensions = ["pdb", "ent"]

    public static func read(contentsOf url: URL) throws -> Structure {
        // **THE LATIN-1 FALLBACK WAS DEAD CODE, and the compiler said so.**
        //
        // `try? String(…utf8) ?? String(…isoLatin1)` reads as "UTF-8, or
        // Latin-1 if that fails" and is neither: `try?` claims the whole
        // expression, so the `??` sees a non-optional left side and the
        // right side is never evaluated. A PDB file that is valid Latin-1
        // and not valid UTF-8 — which is most of the ones carrying a degree
        // sign or an accented author name — threw inside the `try?`, came
        // out nil, and was refused as "not text GAWP can decode".
        //
        // The release build for 1.36 printed it, for the same reason it
        // printed `ContextBar`'s dead binding before 1.35: an incremental
        // build re-emits warnings only for the modules it recompiled.
        let text: String
        if let utf8 = try? String(contentsOf: url, encoding: .utf8) {
            text = utf8
        } else if let latin1 = try? String(contentsOf: url,
                                           encoding: .isoLatin1) {
            text = latin1
        } else {
            throw Failure.notText
        }
        return try read(text, id: url.deletingPathExtension()
                                    .lastPathComponent.uppercased())
    }

    /// One line's fixed columns, 1-indexed inclusive as the spec writes them.
    ///
    /// Returns "" when the line is short, which real files are: trailing
    /// fields are routinely absent and a reader that assumed 80 columns would
    /// refuse half the PDB.
    private static func field(_ line: [Character], _ from: Int, _ to: Int)
        -> String {
        guard from <= line.count else { return "" }
        let lo = from - 1, hi = min(to, line.count)
        guard lo < hi else { return "" }
        return String(line[lo..<hi]).trimmingCharacters(in: .whitespaces)
    }

    public static func read(_ text: String, id: String = "PDB")
        throws -> Structure {
        var atoms = AtomTable()
        var residues: [Residue] = []
        var chains: [Chain] = []
        var names: [String] = []
        var nameIndex: [String: Int32] = [:]
        var components: [String: ComponentRef] = [:]
        var title: String?
        var entryID: String?
        var method: ExperimentalMethod = .unknown
        var models = Set<Int32>()

        var model: Int32 = 1
        // Residue and chain boundaries, detected by a change in the key rather
        // than by TER: TER is optional, frequently absent, and sometimes wrong.
        var currentResidueKey: String?
        var currentChainID: String?
        var residueStart = 0, chainResidueStart = 0

        func closeResidue(_ comp: String, _ seq: Int?, _ ins: String?,
                          _ chainIdx: Int) {
            guard let key = currentResidueKey, !key.isEmpty else { return }
            let parts = key.split(separator: "\u{1}", omittingEmptySubsequences: false)
            residues.append(Residue(
                compID: String(parts[0]),
                authSeqID: Int(parts[1]),
                labelSeqID: Int(parts[1]),
                insCode: parts[2].isEmpty ? nil : String(parts[2]),
                chainIndex: chainIdx,
                entityID: parts[0] == "HOH" ? "water" : "polymer",
                isObserved: true,
                atoms: residueStart..<atoms.count))
            residueStart = atoms.count
        }

        func closeChain() {
            guard let id = currentChainID else { return }
            chains.append(Chain(authAsymID: id, labelAsymID: id,
                                entityID: "polymer",
                                residues: chainResidueStart..<residues.count))
            chainResidueStart = residues.count
        }

        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = Array(raw)
            guard line.count >= 6 else { continue }
            let record = field(line, 1, 6)

            switch record {
            case "HEADER":
                // The ID code lives in columns 63-66, not at the end of the
                // line: the classification field before it contains spaces.
                let code = field(line, 63, 66)
                if !code.isEmpty { entryID = code }
                continue
            case "TITLE":
                let part = field(line, 11, 80)
                title = title.map { $0 + " " + part } ?? part
                continue
            case "EXPDTA":
                // The one line that says how the model was made. Without it a
                // structure is `.unknown`, which since the predicted-model fix
                // means unknown rather than predicted.
                let d = field(line, 11, 80).uppercased()
                if d.contains("X-RAY") { method = .xray }
                else if d.contains("NMR") { method = .nmr }
                else if d.contains("ELECTRON MICROSCOPY") { method = .electronMicroscopy }
                else if d.contains("NEUTRON") { method = .neutron }
                else if d.contains("THEORETICAL") || d.contains("PREDICT") {
                    method = .predicted
                }
                continue
            case "MODEL":
                model = Int32(field(line, 11, 14)) ?? (model + 1)
                continue
            case "TER", "ENDMDL":
                // A chain ends at TER, and every chain ends at ENDMDL. The
                // residue is closed too, or its atoms would run into the next.
                closeResidue("", nil, nil, max(chains.count, 0))
                closeChain()
                currentResidueKey = nil
                currentChainID = nil
                continue
            case "ATOM", "HETATM":
                break
            default:
                continue
            }

            // --- the coordinate record, by column -------------------------
            let serial = Int32(field(line, 7, 11)) ?? Int32(atoms.count + 1)
            let rawName = field(line, 13, 16)
            let altLoc = field(line, 17, 17)
            let comp = field(line, 18, 20)
            let chainID = field(line, 22, 22)
            let seq = Int(field(line, 23, 26))
            let ins = field(line, 27, 27)
            guard let x = Float(field(line, 31, 38)),
                  let y = Float(field(line, 39, 46)),
                  let z = Float(field(line, 47, 54)) else { continue }
            let occ = Float(field(line, 55, 60)) ?? 1
            let b = Float(field(line, 61, 66)) ?? 0
            let elementField = field(line, 77, 78)

            // A NEW CHAIN OR RESIDUE closes the previous one. The key carries
            // every field that distinguishes a residue, insertion code
            // included: `100` and `100A` are different residues and a reader
            // that drops the code merges them.
            if chainID != currentChainID {
                closeResidue("", nil, nil, chains.count)
                closeChain()
                currentChainID = chainID
                currentResidueKey = nil
            }
            let key = "\(comp)\u{1}\(seq.map(String.init) ?? "")\u{1}\(ins)"
            if key != currentResidueKey {
                closeResidue("", nil, nil, chains.count)
                currentResidueKey = key
            }

            if nameIndex[rawName] == nil {
                nameIndex[rawName] = Int32(names.count)
                names.append(rawName)
            }
            if components[comp] == nil {
                components[comp] = ComponentRef(
                    id: comp, type: nil, name: nil, formula: nil)
            }

            atoms.x.append(x); atoms.y.append(y); atoms.z.append(z)
            atoms.occupancy.append(occ)
            atoms.bFactor.append(b)
            atoms.elementZ.append(element(elementField, name: rawName))
            atoms.altLoc.append(altLoc.isEmpty ? 0
                                : UInt8(altLoc.utf8.first ?? 0))
            atoms.nameID.append(nameIndex[rawName] ?? 0)
            atoms.residueIndex.append(Int32(residues.count))
            atoms.serial.append(serial)
            atoms.modelNumber.append(model)
            atoms.isHetatm.append(record == "HETATM")
            models.insert(model)
        }
        closeResidue("", nil, nil, chains.count)
        closeChain()

        guard atoms.count > 0 else { throw Failure.noAtoms }

        var s = Structure(
            id: entryID ?? id,
            title: title?.isEmpty == false ? title : nil,
            atoms: atoms, residues: residues, chains: chains,
            entities: ["polymer": StructureEntity(
                id: "polymer", type: .polymer, description: title,
                sequence: nil, polymerKind: nil)],
            components: components, assemblies: [], operations: [:],
            atomNames: names, modelNumbers: models.sorted())
        s.method = method

        // **THE SEQUENCE-COMPUTED MOTIFS, AT THE ONE PLACE EVERY LOAD
        // REACHES.** `FamilyMotifs` needs no network, so it belongs on the
        // build path rather than beside a fetch: every reader funnels
        // through here or through `PDBReader`, and wiring it at a caller
        // would be this project's commonest defect by construction —
        // `gawp-cli` alone loads structures at eight call sites, three of
        // which bypass `StructureFile.read`.
        //
        // A network source still wins: `MotifPrecedence` ranks `KLIFS` and
        // `GPCRdb` above these, and the app overwrites `motifs` with the
        // winner when a fetch lands. This is the answer when nothing was
        // asked, which is every CLI run and every air-gapped session.
        if let (family, map) = FamilyMotifs.assignment(in: s) {
            let split = MotifRegions.split(map, in: s)
            s.motifs = split.regions.isEmpty ? nil : split.regions
            s.sites = split.sites.isEmpty ? nil : split.sites
            // **REGIONS OR SITES.** This read `!split.regions.isEmpty`,
            // and every family that existed then answered in runs of
            // three or more, so it was right on all four. The
            // charge-relay triad is three residues that are not
            // adjacent: `MotifRegions.split` sends all three to `sites`,
            // correctly, and this line then left `motifSource` nil. The
            // selection engine still answered, because it resolves
            // against motifs MERGED with sites — so the family was
            // selectable, and nameless. No chip row, no legend title,
            // and `ComputedFamilies.isComputed(nil)` false.
            //
            // One assumption — that a family answers in regions — in
            // THREE places: the engine had it right, the panel did not,
            // and neither did this. Found by a test that asserted the
            // source name rather than the residues.
            if !split.regions.isEmpty || !split.sites.isEmpty {
                s.motifSource = family
            }
        }
        return s
    }

    /// The element, read from columns 77-78 when present and INFERRED from the
    /// atom name when not.
    ///
    /// Files written before the element column was mandatory omit it, and
    /// plenty of modern tools still do. The inference reads the atom name's
    /// first alphabetic characters, which is right for `CA`, `N`, `OXT` and
    /// `FE`, and the one ambiguity worth naming is `CA`: in a protein it is a
    /// carbon alpha, as a HETATM it may be calcium. The element column
    /// resolves it when present, and the name-based fallback prefers CARBON,
    /// because a misread calcium is one atom and a misread Cα is every residue.
    static func element(_ field: String, name: String) -> UInt8 {
        if !field.isEmpty, let z = elementZ[field.uppercased()] { return z }
        let letters = name.prefix(while: { $0.isLetter || $0.isNumber })
            .filter(\.isLetter).uppercased()
        if letters.count >= 2, let z = elementZ[String(letters.prefix(2))],
           // Two-letter names that are really a carbon with a remoteness
           // indicator: CA, CB, CG, CD, CE, CZ, NZ, OD… `CB` is not caesium.
           !isBackboneOrSidechain(String(letters.prefix(2))) {
            return z
        }
        if let first = letters.first, let z = elementZ[String(first)] {
            return z
        }
        return 0
    }

    /// Two-letter atom names that are a standard protein or nucleic atom, not
    /// a two-letter element.
    private static func isBackboneOrSidechain(_ s: String) -> Bool {
        // A carbon/nitrogen/oxygen/sulphur/phosphorus followed by a Greek
        // remoteness letter, which is how every standard residue names its
        // atoms. `CA CB CG CD CE CZ CH` and their N/O/S equivalents.
        guard s.count == 2, let first = s.first, let second = s.last else {
            return false
        }
        return "CNOSP".contains(first) && "ABGDEZH".contains(second)
    }

    private static let elementZ: [String: UInt8] = {
        let symbols = [
            "H", "HE", "LI", "BE", "B", "C", "N", "O", "F", "NE",
            "NA", "MG", "AL", "SI", "P", "S", "CL", "AR", "K", "CA",
            "SC", "TI", "V", "CR", "MN", "FE", "CO", "NI", "CU", "ZN",
            "GA", "GE", "AS", "SE", "BR", "KR", "RB", "SR", "Y", "ZR",
            "NB", "MO", "TC", "RU", "RH", "PD", "AG", "CD", "IN", "SN",
            "SB", "TE", "I", "XE", "CS", "BA", "LA", "CE", "PR", "ND",
            "PM", "SM", "EU", "GD", "TB", "DY", "HO", "ER", "TM", "YB",
            "LU", "HF", "TA", "W", "RE", "OS", "IR", "PT", "AU", "HG",
            "TL", "PB", "BI", "PO", "AT", "RN",
        ]
        var m: [String: UInt8] = [:]
        for (i, s) in symbols.enumerated() { m[s] = UInt8(i + 1) }
        // `D` is deuterium in a neutron structure, and it is hydrogen.
        m["D"] = 1
        return m
    }()
}
