import Foundation
import simd
import GAWPData
import GAWPGrammar

/// **WHAT A LABEL SAYS.**
///
/// `label the manganese ions with their element` parsed, canonicalised,
/// was scored *understood* by the coverage harness — and drew the words
/// `atoms of element MN` at the centroid. The clause after the object was
/// read by one test: the scene asked whether it contained the substring
/// `names` and ignored everything else, so `with their B-factor`, `with
/// their element` and `with residue name` all drew the same label as no
/// clause at all. The PyMOL translator had been writing `label … by
/// B-factor` into scripts on the strength of it.
///
/// One reader, in the module both binaries link, so the app and the CLI
/// cannot disagree about what a label says — and a clause that names no
/// content is REFUSED (`UnknownClause`) rather than dropped.
public enum LabelContent: Equatable, Sendable {
    /// GAWP's own label: the residue's name and number, one per statement
    /// — or one per residue when the statement asks for names.
    case residue(each: Bool)
    /// One per atom.
    case atomName, element, bFactor
    /// One per chain, at the centre of what was selected of it.
    case chain
    /// The author's own words, once, at the centre of the selection.
    case text(String)
    /// `label the ligand with an arrow` — no words: a mark that points at
    /// the thing. Marc, 2026-12-30: *"Title, scale bar, arrow"*.
    case arrow
    /// `label the ligand with a marker` — a dot at the centre of what
    /// is named, and no words: the place itself is what is being shown.
    case marker

    /// More labels than this is a figure nobody can read, and is refused
    /// by number rather than drawn as a smear.
    public static let limit = 200

    /// What the statement asks to be written; nil when its clause names
    /// nothing a label can show.
    public static func read(_ s: Statement) -> LabelContent? {
        if let text = s.modifiers.first(where: { $0.kind == .asName })?
            .operands.first, !text.isEmpty {
            return .text(text)
        }
        let clauses = s.modifiers.filter { $0.kind == .withDecoration }
        guard !clauses.isEmpty else { return .residue(each: false) }
        // `with name with number` is one request in two clauses.
        let words = clauses.flatMap {
            $0.canonical.lowercased().split(separator: " ").map(String.init)
        }.filter {
            !["with", "their", "the", "its", "and", "a", "an"].contains($0)
        }
        let said = words.joined(separator: " ")
        let atomsNamed: Bool = {
            guard case .noun(let np)? = s.object else { return false }
            return np.entity == .atoms
        }()
        switch said {
        case "arrow", "arrows", "pointer":
            return .arrow
        case "marker", "markers", "dot", "mark":
            return .marker
        case "element", "elements", "element symbol", "element symbols":
            return .element
        case "b-factor", "b-factors", "b factor", "b factors", "bfactor",
             "temperature factor", "temperature factors":
            return .bFactor
        case "atom name", "atom names":
            return .atomName
        case "name", "names":
            return atomsNamed ? .atomName : .residue(each: true)
        case "chain", "chains", "chain id", "chain ids", "chain name",
             "chain names":
            return .chain
        case "residue name", "residue names", "number", "numbers",
             "residue number", "residue numbers", "name number",
             "residue name number", "residue name residue number",
             "names numbers":
            return .residue(each: true)
        default:
            return nil
        }
    }

    /// What `UnknownClause` says for a clause `read` returned nil for.
    public static func refusal(for s: Statement) -> String? {
        guard s.verb == .label, read(s) == nil,
              let bad = s.modifiers.first(where: {
                  $0.kind == .withDecoration }) else { return nil }
        return "`\(bad.canonical)` is not something a label can say, so the "
             + "label would have been drawn without it and called done. A "
             + "label says the residue's name and number; `with their "
             + "names`, `with their element`, `with their B-factor` or "
             + "`with their chain`; or your own words: `label residue 72 "
             + "as catalytic lysine`."
    }

    public struct Note: Sendable, Equatable {
        public let position: SIMD3<Float>
        public let text: String
        /// An arrow rather than words. `text` is then `↓`, which is what a
        /// drawer with only type to draw with shows — the label sits above
        /// its anchor, so the glyph points at it — and a drawer that can
        /// draw a path draws a real one (`LabelRenderer`).
        public let arrow: Bool
        /// Drawn as a dot ON the position, where a label is beside it.
        public let marker: Bool

        public init(position: SIMD3<Float>, text: String,
                    arrow: Bool = false, marker: Bool = false) {
            self.position = position
            self.text = text
            self.arrow = arrow
            self.marker = marker
        }
    }

    /// What an arrow is written as where only type can be drawn.
    public static let arrowGlyph = "↓"
    /// What stands for a marker where only type can be drawn: the window,
    /// and the vector formats' label layer.
    public static let markerGlyph = "●"

    public enum Notes: Equatable, Sendable {
        /// Not this function's: the residue label, drawn as it always was.
        case residueLabels(each: Bool)
        case notes([Note])
        case tooMany(Int)
    }

    /// The labels a statement draws for a selection.
    public static func notes(_ content: LabelContent, atoms: [Int],
                             in s: Structure) -> Notes {
        func at(_ i: Int) -> SIMD3<Float> {
            SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
        }
        func centre(_ of: [Int]) -> SIMD3<Float> {
            of.reduce(SIMD3<Float>(repeating: 0)) { $0 + at($1) }
                / Float(max(of.count, 1))
        }
        switch content {
        case .residue(let each):
            return .residueLabels(each: each)
        case .text(let t):
            return atoms.isEmpty ? .notes([])
                : .notes([Note(position: centre(atoms), text: t)])
        case .arrow:
            return atoms.isEmpty ? .notes([])
                : .notes([Note(position: centre(atoms), text: arrowGlyph,
                               arrow: true)])
        case .marker:
            return atoms.isEmpty ? .notes([])
                : .notes([Note(position: centre(atoms), text: markerGlyph,
                               marker: true)])
        case .chain:
            // **BY THE CHAIN THE AUTHOR NAMED.** The file's own chain
            // table splits one author chain into several — 1ATP's chain
            // E is the protein, its ATP, its two ions and its waters,
            // five rows — and a label per row wrote `chain E` five times.
            var order: [String] = []
            var byChain: [String: [Int]] = [:]
            for i in atoms {
                let r = Int(s.atoms.residueIndex[i])
                guard r >= 0, r < s.residues.count else { continue }
                let c = s.residues[r].chainIndex
                guard c >= 0, c < s.chains.count else { continue }
                let id = s.chains[c].authAsymID
                if byChain[id] == nil { order.append(id) }
                byChain[id, default: []].append(i)
            }
            return .notes(order.map {
                Note(position: centre(byChain[$0]!), text: "chain \($0)")
            })
        case .atomName, .element, .bFactor:
            guard atoms.count <= limit else { return .tooMany(atoms.count) }
            return .notes(atoms.map { i in
                let text: String
                switch content {
                case .atomName:
                    let id = Int(s.atoms.nameID[i])
                    text = id >= 0 && id < s.atomNames.count
                        ? s.atomNames[id] : "?"
                case .element:
                    text = Element.symbol(s.atoms.elementZ[i]) ?? "?"
                default:
                    text = String(format: "%.1f", s.atoms.bFactor[i])
                }
                return Note(position: at(i), text: text)
            })
        }
    }
}
