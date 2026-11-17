/// SYMMETRY_MAPS.md §4 — both spellings always parse; the canonical form follows a
/// locale stamp written into the script header.
public enum ScriptLocale: String, Sendable, Equatable, CaseIterable {
    case enGB = "en-GB"
    case enUS = "en-US"

    /// Internal canonical vocabulary is en-GB; en-US is produced on render.
    static let gbToUS: [String: String] = [
        "colour": "color", "colours": "colors", "coloured": "colored",
        "grey": "gray", "centre": "center", "neighbour": "neighbor",
        "neighbours": "neighbors", "normalise": "normalize",
        "visualise": "visualize", "analyse": "analyze",
    ]
    static let usToGB: [String: String] = {
        var m = [String: String]()
        for (gb, us) in gbToUS { m[us] = gb }
        return m
    }()

    /// Fold an input word to the internal (en-GB) vocabulary.
    static func fold(_ word: String) -> String { usToGB[word] ?? word }

    /// Render an internal word for this locale.
    func render(_ word: String) -> String {
        switch self {
        case .enGB: return word
        case .enUS: return Self.gbToUS[word] ?? word
        }
    }
}
