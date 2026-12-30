import Foundation
import GAWPGrammar
import GAWPData

/// **THE ANSWER TO A `Report`, HELD ONCE.**
///
/// The app answers on a card and `gawp-cli` on a line, and a report that
/// lived in either would be the `count` of 2026-12-18 again: answered in
/// one binary and silently accepted by the other. Both call this.
///
/// Nothing here draws and nothing changes the scene. What a caller cannot
/// know — there is no structure, the camera is not placed yet — is said
/// as that, never as an empty answer: "no saved views" is a real answer
/// to `show the views` and must not also mean "nothing is loaded".
public enum ReportDispatch {

    public struct Result: Sendable, Equatable {
        /// What was asked.
        public let report: Report
        /// The answer, one line each. Never empty.
        public let lines: [String]
        /// One sentence for a surface with room for one.
        public var sentence: String { lines.joined(separator: "; ") }
    }

    /// - Parameters:
    ///   - structure: what is loaded, if anything.
    ///   - savedViews: the names `save the view as …` gave before this
    ///     statement, from `ViewStatements.savedNames`, which owns what a
    ///     saved view is.
    ///   - viewMatrix: the camera's 4×4 view matrix, row by row, from
    ///     whoever holds the camera; nil when there is none to read.
    ///   - program: what the binary calls itself and its version.
    public static func evaluate(_ st: Statement,
                                in structure: Structure?,
                                savedViews: [String],
                                viewMatrix: [Float]?,
                                program: String) -> Result? {
        guard let report = Report.kind(of: st) else { return nil }
        let lines: [String]
        switch report {
        case .version:
            lines = ["\(program), GAWP language \(GAWPGrammar.specVersion)"]
        case .viewMatrix:
            lines = matrix(viewMatrix)
        case .views:
            lines = views(savedViews)
        case .colours:
            lines = colours()
        case .alternateLocations:
            lines = alternates(structure)
        case .assemblies:
            lines = assemblies(structure)
        case .structure:
            lines = information(structure)
        }
        return Result(report: report, lines: lines)
    }

    // MARK: each answer

    static func matrix(_ m: [Float]?) -> [String] {
        guard let m, m.count == 16 else {
            return ["no view to report — nothing is loaded, so no camera "
                    + "has been placed"]
        }
        var out = ["the view the figure is drawn from, world to eye, "
                   + "row by row:"]
        for r in 0..<4 {
            out.append((0..<4).map {
                String(format: "%10.4f", Double(m[r * 4 + $0]))
            }.joined(separator: " "))
        }
        return out
    }

    static func views(_ names: [String]) -> [String] {
        if names.isEmpty {
            return ["no saved views — `save the view as front` saves one, "
                    + "and `use the front view` returns to it"]
        }
        return ["\(names.count) saved view\(names.count == 1 ? "" : "s"): "
                + names.joined(separator: ", ")]
    }

    static func colours() -> [String] {
        let hues = Palette.hues
        return [
            "\(hues.count) hues: " + hues.joined(separator: ", "),
            "each plain or with a step — pale, light, deep, dark — as in "
                + "`light blue` or `dark red`: \(hues.count * 5) colours",
            "and white, black and grey, which takes a step too: "
                + "`light grey`, `dark grey`",
        ]
    }

    static func alternates(_ s: Structure?) -> [String] {
        guard let s else {
            return ["nothing is loaded, so there are no alternate "
                    + "locations to list"]
        }
        // An altLoc byte of 0, a space or a full stop is "none".
        var perLetter: [UInt8: Int] = [:]
        var residues = Set<Int>()
        for (i, a) in s.atoms.altLoc.enumerated()
        where a != 0 && a != 32 && a != 46 && a != 63 {
            perLetter[a, default: 0] += 1
            if i < s.atoms.residueIndex.count {
                residues.insert(Int(s.atoms.residueIndex[i]))
            }
        }
        let name = s.id.uppercased()
        guard !perLetter.isEmpty else {
            return ["\(name) has no alternate locations: every one of its "
                    + "\(s.atoms.count) atoms is modelled once"]
        }
        let letters = perLetter.keys.sorted().map {
            "\(String(UnicodeScalar($0))) (\(perLetter[$0]!) atoms)"
        }
        let total = perLetter.values.reduce(0, +)
        return ["\(name) has \(total) atoms with an alternate location, "
                + "in \(residues.count) residue"
                + (residues.count == 1 ? "" : "s") + ": "
                + letters.joined(separator: ", ")]
    }

    /// What is loaded, in the file's own words and by count.
    static func information(_ s: Structure?) -> [String] {
        guard let s else {
            return ["nothing is loaded, so there is nothing to describe"]
        }
        var out: [String] = []
        let title = s.title?.trimmingCharacters(in: .whitespaces) ?? ""
        out.append(s.id.uppercased() + (title.isEmpty ? "" : " — " + title))
        // By the letters the authors gave, which are the ones `chain E`
        // means; the file's own label ids give every ligand and water a
        // chain of its own.
        var letters: [String] = []
        for c in s.chains where !letters.contains(c.authAsymID) {
            letters.append(c.authAsymID)
        }
        let residues = s.residues.count
        out.append("\(s.atoms.count) atoms in \(residues) "
            + "residue\(residues == 1 ? "" : "s") and \(letters.count) "
            + "chain\(letters.count == 1 ? "" : "s"): "
            + letters.joined(separator: ", "))
        return out
    }

    static func assemblies(_ s: Structure?) -> [String] {
        guard let s else {
            return ["nothing is loaded, so there are no assemblies to list"]
        }
        let name = s.id.uppercased()
        guard !s.assemblies.isEmpty else {
            return ["\(name) declares no biological assembly: the file "
                    + "carries the asymmetric unit and nothing else"]
        }
        var out = ["\(name) declares \(s.assemblies.count) "
                   + "assembl\(s.assemblies.count == 1 ? "y" : "ies"):"]
        for a in s.assemblies {
            var line = "assembly \(a.id)"
            if let n = a.oligomericCount {
                line += " — \(n) chain\(n == 1 ? "" : "s")"
            }
            if let d = a.details, !d.isEmpty, d != "?" {
                line += ", \(d.replacingOccurrences(of: "_", with: " "))"
            }
            out.append(line)
        }
        return out
    }
}
