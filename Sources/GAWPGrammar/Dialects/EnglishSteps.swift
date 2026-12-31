import Foundation

/// **ONE ENGLISH SENTENCE THAT IS SEVERAL GAWP STATEMENTS — 2026-12-31.**
///
/// `GRAMMAR.md` §5.2 keeps a filter's target flat and says what to do
/// instead: *build complex logic as named steps*. So `select the
/// arginines and lysines in helices` was refused, with that advice, while
/// the three statements the advice describes worked.
///
/// This writes the steps. It sits beside the PyMOL and ChimeraX readers
/// because it is the same act — a line that is not one GAWP statement is
/// read, and what goes into the script is GAWP's own sentences, each of
/// which a reader can see and a parser has checked. Nothing here adds a
/// behaviour: every sentence it emits already ran.
///
/// The names it binds are plain and reused — `the named residues`, `the
/// listed residues` — so a second sentence re-binds them before it reads
/// them, and a script does not fill with one name per sentence.
enum EnglishSteps {

    /// English for a residue, singular or plural, to its component code.
    static let residues: [String: String] = {
        let names: [(String, String)] = [
            ("alanine", "ALA"), ("arginine", "ARG"), ("asparagine", "ASN"),
            ("aspartate", "ASP"), ("cysteine", "CYS"), ("glutamine", "GLN"),
            ("glutamate", "GLU"), ("glycine", "GLY"), ("histidine", "HIS"),
            ("isoleucine", "ILE"), ("leucine", "LEU"), ("lysine", "LYS"),
            ("methionine", "MET"), ("phenylalanine", "PHE"),
            ("proline", "PRO"), ("serine", "SER"), ("threonine", "THR"),
            ("tryptophan", "TRP"), ("tyrosine", "TYR"), ("valine", "VAL"),
        ]
        var out: [String: String] = [:]
        for (name, code) in names {
            out[name] = code
            out[name + "s"] = code
        }
        return out
    }()

    /// `the arginines and lysines` → `ARG and LYS`; nil unless every word
    /// between the conjunctions is a residue.
    static func codes(_ words: ArraySlice<String>) -> String? {
        var w = Array(words)
        if w.first == "the" { w.removeFirst() }
        let parts = w.split(separator: "and").map(Array.init)
        guard parts.count >= 2 else { return nil }
        var out: [String] = []
        for p in parts {
            var q = p.filter { $0 != "," && $0 != "the" }
            if q.count == 1, q[0].hasSuffix(",") { q[0].removeLast() }
            guard q.count == 1, let code = residues[q[0]] else { return nil }
            out.append(code)
        }
        return out.dropLast().joined(separator: ", ")
            .replacingOccurrences(of: ", ", with: " and ")
            + " and " + out[out.count - 1]
    }

    static func read(_ line: String) throws -> ForeignOutput? {
        let raw = line.split(separator: " ").map(String.init)
        let low = raw.map { $0.lowercased() }
        guard low.count >= 4 else { return nil }
        let said = low.joined(separator: " ")
        let named = "the named residues"
        let bind = "call the selection \(named)"

        // `rename the model to kinase`: a second name for the atoms, as
        // PyMOL's `set_name` and ChimeraX's `rename` are read.
        if low[0] == "rename", low.count == 5, low[1] == "the",
           ["model", "object", "structure", "molecule"].contains(low[2]),
           low[3] == "to" {
            return ForeignOutput(
                sentences: ["select atoms", "call the selection \(raw[4])"],
                notes: ["A structure keeps the name it was loaded under; "
                    + "`\(raw[4])` is a name for its atoms."])
        }

        guard low[0] == "select" else { return nil }

        // `select the CA atoms of residues 50 and 70 to 85`.
        if low.count >= 7, low[1] == "the", low[3] == "atoms",
           low[4] == "of", low[5] == "residues",
           raw[2] == raw[2].uppercased(),
           low[6...].contains("and") {
            let list = raw[6...].joined(separator: " ")
            return ForeignOutput(sentences: [
                "select residues \(list)",
                "call the selection the listed residues",
                "select atoms named \(raw[2]) in the listed residues",
            ])
        }

        // `select the arginines and lysines in helices`.
        if let at = low.lastIndex(of: "in"), at >= 4, at + 1 < low.count,
           let codes = codes(low[1..<at]) {
            var where_ = Array(low[(at + 1)...])
            if where_.first == "the" { where_.removeFirst() }
            if where_.count == 1,
               ["helices", "sheets", "strands", "loops"].contains(where_[0]) {
                let ss = where_[0] == "strands" ? "sheets" : where_[0]
                return ForeignOutput(sentences: [
                    "select residues named \(codes)", bind,
                    "select the \(ss) in \(named)",
                ])
            }
        }

        // `select the aromatic ring carbons of the phenylalanines and
        // tyrosines`. The six ring carbons carry the same names in both,
        // and in nothing else, so the rule is for these two residues.
        if low.count >= 8,
           Array(low[1...5]) == ["the", "aromatic", "ring", "carbons", "of"],
           let codes = codes(low[6...]),
           Set(codes.components(separatedBy: " and ")).isSubset(
               of: ["PHE", "TYR"]) {
            return ForeignOutput(sentences: [
                "select residues named \(codes)", bind,
                "select atoms named CG, CD1, CD2, CE1, CE2 and CZ "
                    + "in \(named)",
            ])
        }

        // `select the sidechains of the phenylalanines and tyrosines`.
        if low.count >= 6, low[1] == "the",
           ["sidechains", "side", "backbone"].contains(low[2]) {
            var k = 3
            if low[2] == "side", low[3] == "chains" { k = 4 }
            if k < low.count, low[k] == "of",
               let codes = codes(low[(k + 1)...]) {
                let part = low[2] == "backbone" ? "backbone" : "sidechains"
                return ForeignOutput(sentences: [
                    "select residues named \(codes)", bind,
                    "select the \(part) in \(named)",
                ])
            }
        }

        // `select the atoms within 3.8 Å of the lysine NZ atoms`.
        if let within = low.firstIndex(of: "within"),
           let of = low[within...].firstIndex(of: "of"),
           of + 4 == low.count - 1 || of + 3 == low.count - 1,
           low.last == "atoms" {
            var k = of + 1
            if low[k] == "the" { k += 1 }
            if k + 2 == low.count - 1, let code = residues[low[k]],
               raw[k + 1] == raw[k + 1].uppercased() {
                let distance = raw[(within + 1)..<of].joined(separator: " ")
                return ForeignOutput(sentences: [
                    "select residues named \(code)", bind,
                    "select atoms named \(raw[k + 1]) in \(named)",
                    "call the selection the named atoms",
                    "select atoms within \(distance) of the named atoms",
                ])
            }
        }
        _ = said
        return nil
    }
}
