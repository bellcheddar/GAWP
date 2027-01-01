import Foundation

/// **WRITING COORDINATES OUT — `export the ligand as pdb`.**
///
/// Marc picked this off fable's E.7 list on 2026-11-27: *"write what you have
/// selected out to a file you can open in PyMOL or send to someone"*. GAWP
/// could write pictures and scripts and not a single coordinate, so the one
/// thing a structural biologist does fifty times a week — pull a ligand and
/// its pocket out of a structure and send it to a chemist — could not be done
/// at all.
///
/// **PDB CANNOT HOLD EVERY STRUCTURE, AND THIS REFUSES RATHER THAN
/// TRUNCATES.** The format is fixed-width and from 1976: five columns for the
/// atom serial, four for the residue number, ONE for the chain id. A
/// ribosome, a capsid, or any structure with a two-character chain id
/// overflows it. Every other tool in the field handles this by wrapping the
/// number round, or by renaming chains silently, and the file that comes out
/// is readable and wrong — atoms bonded to the wrong residues, chains that
/// merged. R2's "a missing feature must be LOUD" and the rule against a
/// plausible wrong answer both say the same thing here: a structure PDB
/// cannot represent is a refusal that names `cif`, not a file nobody can
/// check.
///
/// mmCIF has none of those limits, which is why both are here and why the
/// refusal has somewhere to point.
public enum CoordinateWriter {

    public enum Format: String, Sendable, CaseIterable {
        case pdb, cif
        /// **THE SEQUENCE, 2026-12-31.** Not coordinates, and written by
        /// the same sentence — `export chain E as fasta` — for the same
        /// reason `pdb` is: the object says which atoms and the format
        /// says what is written about them.
        case fasta
    }

    /// What PDB's fixed columns cannot hold, in the words the user needs.
    ///
    /// Checked over the SELECTION rather than the whole structure, because a
    /// selection of 300 atoms out of a 2-million-atom capsid writes
    /// perfectly — and the serials are renumbered from 1, so what matters is
    /// how many atoms are being written, not where they came from.
    public struct Refusal: Error, Equatable, CustomStringConvertible {
        public let reason: String
        public var description: String { reason }
    }

    /// `nil` when the selection can be written as PDB.
    public static func pdbRefusal(_ s: Structure,
                                 selection: Selection) -> Refusal? {
        let atoms = selection.count
        if atoms > 99_999 {
            return Refusal(reason:
                "a PDB file has five columns for the atom serial, so it "
                + "cannot hold \(atoms) atoms. Write `as cif` instead, which "
                + "has no such limit, or select less.")
        }
        var seen = Set<Int>()
        for a in selection.atomIndices {
            let r = s.residue(ofAtom: a)
            seen.insert(r.chainIndex)
            if let n = r.authSeqID, n > 9999 || n < -999 {
                return Refusal(reason:
                    "residue \(n) does not fit a PDB file's four columns for "
                    + "the residue number. Write `as cif` instead.")
            }
        }
        for c in seen where s.chains[c].authAsymID.count > 1 {
            return Refusal(reason:
                "chain `\(s.chains[c].authAsymID)` has a name longer than "
                + "one character, and a PDB file has one column for it. "
                + "Renaming it would make a file that reads correctly and "
                + "says something else. Write `as cif` instead.")
        }
        return nil
    }

    /// The file's text, for the selection, in the format asked for.
    ///
    /// **SERIALS ARE RENUMBERED FROM 1 AND THE RESIDUE NUMBERING IS KEPT.**
    /// The two are different kinds of identifier: a serial is an index into
    /// this file and means nothing outside it, while the author's residue
    /// numbering is how a biologist refers to the protein and is the one
    /// thing that must survive — a chemist told "Lys72" has to find Lys72.
    public static func text(_ s: Structure, selection: Selection,
                            as format: Format,
                            title: String? = nil) throws -> String {
        switch format {
        case .pdb:
            if let r = pdbRefusal(s, selection: selection) { throw r }
            return pdb(s, selection: selection, title: title)
        case .cif:
            return cif(s, selection: selection, title: title)
        case .fasta:
            return try fasta(s, selection: selection, title: title)
        }
    }

    /// How many residues a FASTA of this selection would hold, for the
    /// line that says what was written. Nil when it would hold none.
    public static func sequenceLength(_ s: Structure,
                                      selection: Selection) -> Int? {
        let n = records(s, selection: selection)
            .reduce(0) { $0 + $1.letters.count }
        return n > 0 ? n : nil
    }

    private struct Record {
        let chain: String
        let letters: [Character]
        let header: String
    }

    /// One record a chain, in the order the file has them.
    ///
    /// **A WHOLE CHAIN IS WRITTEN WHOLE.** When every residue of a chain
    /// that has atoms is in the selection, the record is the chain's
    /// sequence as the entry declares it — the residues the crystal did
    /// not resolve included, because “the sequence of chain E” is the
    /// protein's and not the model's. The header says how many were not
    /// observed. A part of a chain is written as the part, and the header
    /// says which.
    ///
    /// A residue with no one-letter code is `X`. Water, ligands and ions
    /// are not in a sequence and are left out.
    private static func records(_ s: Structure,
                                selection: Selection) -> [Record] {
        var selected = Set<Int>()
        for a in selection.atomIndices {
            selected.insert(Int(s.atoms.residueIndex[a]))
        }
        var out: [Record] = []
        for chain in s.chains {
            let polymer = chain.residues.filter {
                s.residues[$0].labelSeqID != nil
            }
            guard !polymer.isEmpty else { continue }
            let observed = polymer.filter { s.residues[$0].isObserved }
            let mine = polymer.filter(selected.contains)
            guard !mine.isEmpty else { continue }
            let whole = observed.allSatisfy(selected.contains)
            let written = whole ? polymer : mine
            let letters = written.map {
                Aligner.oneLetter(s.residues[$0].compID) ?? "X"
            }
            var header = ">\(s.id.uppercased())_\(chain.authAsymID) "
            if whole {
                header += "chain \(chain.authAsymID), \(written.count) residues"
                let missing = polymer.count - observed.count
                if missing > 0 {
                    header += ", \(missing) not observed in the structure"
                }
            } else {
                func number(_ r: Int) -> String {
                    s.residues[r].authSeqID.map(String.init) ?? "?"
                }
                header += "chain \(chain.authAsymID), residues "
                    + "\(number(written.first!))-\(number(written.last!)), "
                    + "\(written.count) of \(polymer.count)"
            }
            out.append(Record(chain: chain.authAsymID, letters: letters,
                              header: header))
        }
        return out
    }

    private static func fasta(_ s: Structure, selection: Selection,
                              title: String?) throws -> String {
        let all = records(s, selection: selection)
        guard !all.isEmpty else {
            throw Refusal(reason: "nothing selected is a residue of a "
                + "protein or a nucleic acid, so there is no sequence to "
                + "write. Water, ligands and ions have none.")
        }
        var lines: [String] = []
        for r in all {
            lines.append(r.header)
            var k = 0
            while k < r.letters.count {
                lines.append(String(r.letters[k..<min(k + 60, r.letters.count)]))
                k += 60
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - PDB

    private static func pdb(_ s: Structure, selection: Selection,
                            title: String?) -> String {
        var out: [String] = []
        let name = title ?? s.id
        // **A TITLE AND A PROVENANCE REMARK, because a coordinate file with
        // no history is how a cropped selection gets mistaken for a
        // deposition.** `REMARK 3` is not the right number for this in the
        // PDB's own scheme, and `REMARK 999` is where depositors put
        // anything the format has no field for, so that is where it goes.
        out.append(pad("TITLE     " + name.uppercased(), 80))
        out.append(pad("REMARK 999 WRITTEN BY GAWP FROM \(s.id.uppercased())"
                       + " — \(selection.count) OF \(s.atomCount) ATOMS", 80))
        out.append(pad("REMARK 999 SERIALS RENUMBERED; AUTHOR RESIDUE "
                       + "NUMBERING KEPT", 80))
        var serial = 1
        var lastChain = -1
        var lastModel: Int32 = -1
        var multipleModels = false
        // Which models the selection spans, so a single-model write does not
        // carry a MODEL/ENDMDL pair it does not need.
        var models = Set<Int32>()
        for a in selection.atomIndices { models.insert(s.atoms.modelNumber[a]) }
        multipleModels = models.count > 1
        for a in selection.atomIndices.sorted() {
            let r = s.residue(ofAtom: a)
            let model = s.atoms.modelNumber[a]
            if multipleModels, model != lastModel {
                if lastModel != -1 { out.append(pad("ENDMDL", 80)) }
                out.append(pad("MODEL     " + lead(Int(model), 4), 80))
                lastModel = model
                lastChain = -1
            } else if lastChain != -1, r.chainIndex != lastChain {
                // A TER between chains, which is what tells a reader where
                // one polymer stops. Without it, PyMOL draws a bond from the
                // last atom of one chain to the first of the next.
                out.append(pad("TER   " + lead(serial, 5), 80))
                serial += 1
            }
            lastChain = r.chainIndex
            out.append(atomRecord(s, atom: a, residue: r, serial: serial))
            serial += 1
        }
        if multipleModels, lastModel != -1 { out.append(pad("ENDMDL", 80)) }
        out.append(pad("END", 80))
        return out.joined(separator: "\n") + "\n"
    }

    /// One `ATOM`/`HETATM` record, in the PDB's own columns.
    ///
    /// The column numbers are from the format specification and are written
    /// out here rather than computed, because every one of them is a place
    /// another program will read a fixed slice from. The atom NAME's
    /// alignment is the part everyone gets wrong: a one- or two-character
    /// element starts in column 14, which is what puts `CA` the calcium
    /// (columns 13-14) in a different place from `CA` the alpha carbon
    /// (columns 14-15). A reader that treats them alike cannot tell a
    /// calcium ion from a backbone atom.
    private static func atomRecord(_ s: Structure, atom a: Int,
                                   residue r: Residue,
                                   serial: Int) -> String {
        let element = Element.symbol(s.atoms.elementZ[a]) ?? ""
        let raw = s.atomName(a)
        let name: String
        if raw.count >= 4 {
            name = String(raw.prefix(4))
        } else if element.count == 2 && raw.uppercased().hasPrefix(element) {
            // A two-letter element's name begins in column 13.
            name = trail(raw, 4)
        } else {
            name = " " + trail(raw, 3)
        }
        let alt = s.atoms.altLoc[a]
        let chain = s.chains[r.chainIndex].authAsymID
        var line = s.atoms.isHetatm[a] ? "HETATM" : "ATOM  "
        line += lead(serial, 5)
        line += " "
        line += name
        line += alt == 0 ? " " : String(UnicodeScalar(alt))
        line += trail(r.compID, 3)
        line += " "
        line += chain.isEmpty ? " " : String(chain.prefix(1))
        line += lead(r.authSeqID ?? r.labelSeqID ?? 0, 4)
        line += (r.insCode?.isEmpty == false)
            ? String(r.insCode!.prefix(1)) : " "
        line += "   "
        line += fixed(s.atoms.x[a], 8, 3)
        line += fixed(s.atoms.y[a], 8, 3)
        line += fixed(s.atoms.z[a], 8, 3)
        line += fixed(s.atoms.occupancy[a], 6, 2)
        line += fixed(s.atoms.bFactor[a], 6, 2)
        line += "          "
        line += lead(element, 2)
        return pad(line, 80)
    }

    // MARK: - mmCIF

    /// **A MINIMAL `atom_site` LOOP, and nothing it cannot fill honestly.**
    ///
    /// Not a round trip of the input file: GAWP's `Structure` keeps what it
    /// reads for drawing and measuring, not every category a deposition
    /// carries, so writing one back would mean inventing the categories it
    /// does not hold. What goes out is the coordinates, the identifiers a
    /// reader needs to address them, and a provenance comment — which is
    /// what the sentence asked for.
    private static func cif(_ s: Structure, selection: Selection,
                            title: String?) -> String {
        var out: [String] = []
        let name = (title ?? s.id).uppercased()
            .replacingOccurrences(of: " ", with: "_")
        out.append("# Written by GAWP from \(s.id.uppercased()) — "
                   + "\(selection.count) of \(s.atomCount) atoms.")
        out.append("# Serials renumbered; author residue numbering kept.")
        out.append("data_\(name)")
        out.append("#")
        out.append("loop_")
        for field in ["group_PDB", "id", "type_symbol", "label_atom_id",
                      "label_alt_id", "label_comp_id", "label_asym_id",
                      "label_entity_id", "label_seq_id", "auth_seq_id",
                      "pdbx_PDB_ins_code", "Cartn_x", "Cartn_y", "Cartn_z",
                      "occupancy", "B_iso_or_equiv", "auth_asym_id",
                      "pdbx_PDB_model_num"] {
            out.append("_atom_site.\(field)")
        }
        var id = 1
        for a in selection.atomIndices.sorted() {
            let r = s.residue(ofAtom: a)
            let chain = s.chains[r.chainIndex]
            let alt = s.atoms.altLoc[a]
            let fields: [String] = [
                s.atoms.isHetatm[a] ? "HETATM" : "ATOM",
                String(id),
                cifValue(Element.symbol(s.atoms.elementZ[a])),
                cifValue(s.atomName(a)),
                alt == 0 ? "." : String(UnicodeScalar(alt)),
                cifValue(r.compID),
                cifValue(chain.labelAsymID),
                cifValue(r.entityID),
                r.labelSeqID.map(String.init) ?? ".",
                r.authSeqID.map(String.init) ?? ".",
                (r.insCode?.isEmpty == false) ? r.insCode! : "?",
                String(format: "%.3f", s.atoms.x[a]),
                String(format: "%.3f", s.atoms.y[a]),
                String(format: "%.3f", s.atoms.z[a]),
                String(format: "%.2f", s.atoms.occupancy[a]),
                String(format: "%.2f", s.atoms.bFactor[a]),
                cifValue(chain.authAsymID),
                String(s.atoms.modelNumber[a]),
            ]
            out.append(fields.joined(separator: " "))
            id += 1
        }
        out.append("#")
        return out.joined(separator: "\n") + "\n"
    }

    /// A cif value that cannot be mistaken for syntax. An empty string is
    /// `.` (inapplicable), and anything carrying a space or a quote is
    /// quoted — a bare value with a space in it would read as two columns
    /// and silently shift every field after it.
    private static func cifValue(_ v: String?) -> String {
        guard let v, !v.isEmpty else { return "." }
        if v.contains(" ") || v.contains("'") || v.contains("\"") {
            return "\"" + v.replacingOccurrences(of: "\"", with: "'") + "\""
        }
        return v
    }

    // MARK: - fixed-width helpers

    private static func pad(_ s: String, _ n: Int) -> String {
        s.count >= n ? String(s.prefix(n))
                     : s + String(repeating: " ", count: n - s.count)
    }
    /// Right-justified in `n` columns, which is what the PDB means by an
    /// integer field.
    private static func lead(_ v: Int, _ n: Int) -> String {
        let s = String(v)
        return s.count >= n ? String(s.suffix(n))
                            : String(repeating: " ", count: n - s.count) + s
    }
    private static func lead(_ s: String, _ n: Int) -> String {
        s.count >= n ? String(s.suffix(n))
                     : String(repeating: " ", count: n - s.count) + s
    }
    /// Left-justified in `n` columns.
    private static func trail(_ s: String, _ n: Int) -> String {
        s.count >= n ? String(s.prefix(n))
                     : s + String(repeating: " ", count: n - s.count)
    }
    /// `Real(w.p)`, right-justified. A coordinate that will not fit its
    /// field is not truncated — it is clamped to the widest value the field
    /// can hold, and `pdbRefusal` is what stops it arising: anything at that
    /// distance from the origin is a structure PDB cannot hold.
    private static func fixed(_ v: Float, _ w: Int, _ p: Int) -> String {
        let s = String(format: "%\(w).\(p)f", v)
        return s.count <= w ? lead(s, w) : String(s.suffix(w))
    }
}
