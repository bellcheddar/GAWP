import Foundation
import GAWPData
import GAWPGrammar

/// **AN `export` THAT WRITES ATOMS AND NOT A PICTURE.** `export chain I as
/// pdb`, `export the water to wat.cif`, `export chain E as fasta`.
///
/// The app has done this since coordinates could be exported at all. A
/// SCRIPT run by `gawp-cli` did it for one object only — `export the
/// structure as pdb` — and for every other wrote the figure: `export chain
/// I as pdb` produced a PNG of the whole structure and no coordinates, and
/// said `wrote`. Found 2026-12-31 on the way to FASTA; five sentences of
/// the corpus were scored as done on that PNG arriving.
///
/// One reading of the statement, here, for the executor, for the rule that
/// decides whether a script asks for a figure, and for the check.
public enum CoordinateExport {
    public struct Ask: Sendable, Equatable {
        public let format: CoordinateWriter.Format
        /// What to write: nil for all of it (`the structure`, `the
        /// coordinates`, or no object).
        public let object: String?
        /// A file the statement names, or nil for the script's own name.
        public let path: String?
    }

    /// The objects that mean every atom.
    static let everything: Set<String> = [
        "the structure", "structure", "the coordinates", "coordinates",
        "the model", "the molecule", "everything", "the sequence",
        "sequence",
    ]

    /// The objects that are a picture or a script, and so not atoms.
    static let notAtoms = ["figure", "image", "picture", "session", "view",
                           "script"]

    static func format(named ext: String) -> CoordinateWriter.Format? {
        let e = ext.lowercased()
        if e == "mmcif" { return .cif }
        if e == "fa" || e == "fas" { return .fasta }
        return CoordinateWriter.Format(rawValue: e)
    }

    /// Nil when the statement is not an export of atoms.
    public static func ask(_ st: Statement) -> Ask? {
        guard st.verb == .export else { return nil }
        let target = st.modifiers.first { $0.kind == .toTarget }?
            .operands.first
        let object = st.object?.text
        // A file named in the statement, with an extension that says what
        // it is. `export the water to wat.pdb`; `export site.cif`.
        let named = [target, object].compactMap { $0 }.first {
            !$0.contains(" ")
                && format(named: ($0 as NSString).pathExtension) != nil
        }
        let said = st.modifiers.filter { $0.kind == .asName }
            .compactMap { $0.operands.first }
            .compactMap(format(named:)).first
        // **NO FORMAT, AND AN OBJECT THAT CAN ONLY BE ATOMS.** `export
        // the structure` — “save the molecule” — has always written a
        // PDB, and `export the sequence` can only be a FASTA. Any other
        // object with no format is a picture of it: `export the ligand`.
        let low = (object ?? "").lowercased()
        let implied: CoordinateWriter.Format? =
            ["the sequence", "sequence"].contains(low) ? .fasta
            : (everything.contains(low) && low != "everything") ? .pdb : nil
        guard let fmt = said
                ?? named.flatMap({ format(named: ($0 as NSString).pathExtension) })
                ?? implied
        else { return nil }
        var what = object == named ? nil : object
        if let w = what?.lowercased(), everything.contains(w) { what = nil }
        return Ask(format: fmt, object: what, path: named)
    }

    /// The atoms an export names, for a statement standing after
    /// `earlier` in its script: the selection, a name, what is on show.
    /// The engine `count` resolves with.
    public static func atoms(_ ask: Ask, after earlier: [Statement],
                             in s: Structure) throws -> Selection {
        guard let phrase = ask.object else {
            return Selection.all(universe: s.atomCount)
        }
        guard let object = try Canon.parse("select \(phrase)").object else {
            return Selection(universe: s.atomCount)
        }
        return try ScriptContext.engine(after: earlier, in: s).resolve(object)
    }

    /// Why an export of atoms cannot be made of this object, or nil.
    /// `export the figure as pdb`: a figure is a picture.
    public static func refusal(for st: Statement) -> String? {
        guard let a = ask(st), let object = a.object?.lowercased(),
              notAtoms.contains(where: { object.contains($0) })
        else { return nil }
        return "`\(st.render())` NOT WRITTEN — `\(a.object ?? "")` is not "
            + "atoms, and \(a.format.rawValue) is written from atoms. "
            + "`export the structure as \(a.format.rawValue)` writes all "
            + "of them; `export chain A as \(a.format.rawValue)` a part."
    }
}
