import Foundation

/// **A QUESTION ABOUT THE PROGRAM OR THE FILE, ANSWERED IN WORDS — 2026-12-30.**
///
/// `show the version`, `show the view matrix`, `show the views`, `show the
/// colours`, `show the alternate locations`, `show the assemblies`, `show
/// the structure information`. None of
/// them selects atoms and none of them changes the figure: each is
/// answered, as a `count` is, and nothing is drawn.
///
/// They are `show` statements because that is what people and the other
/// two viewers' translators already wrote — “show the version” was
/// accepted, looked up as though a residue might be called `the version`,
/// and did nothing. This type is the one place that says which objects
/// are questions, so the parser's rewrites, the selection engine's
/// refusal, the scene and both binaries cannot come to disagree.
public enum Report: String, CaseIterable, Sendable {
    case version = "the version"
    case viewMatrix = "the view matrix"
    case views = "the views"
    case colours = "the colours"
    case alternateLocations = "the alternate locations"
    case assemblies = "the assemblies"
    case structure = "the structure information"

    /// The canonical sentence.
    public var sentence: String { "show \(rawValue)" }

    /// Every way the object may be said, without its article.
    static let spellings: [(Report, [String])] = [
        (.version, ["version", "gawp version", "program version",
                    "version number", "version of gawp"]),
        (.viewMatrix, ["view matrix", "camera matrix", "viewing matrix",
                       "view transformation", "camera position"]),
        (.views, ["views", "saved views", "named views", "view names",
                  "stored views", "list of views", "list of saved views"]),
        (.colours, ["colours", "colors", "colour names", "color names",
                    "named colours", "named colors", "available colours",
                    "available colors", "list of colours",
                    "list of colors"]),
        (.alternateLocations, ["alternate locations", "altlocs",
                               "alternate conformations",
                               "alternative locations",
                               "alternate location identifiers",
                               "alternative conformations"]),
        (.structure, ["structure information", "model information",
                      "structure info", "model info", "molecule information",
                      "information about the structure",
                      "information about the model",
                      "structure summary", "model summary"]),
        (.assemblies, ["assemblies", "biological assemblies",
                       "biological units", "bioassemblies",
                       // Not `biological assembly`: `show the biological
                       // assembly` DRAWS it, and was read as a question.
                       "assembly information"]),
    ]

    /// The report a phrase names, with or without `the`.
    public static func named(_ phrase: String) -> Report? {
        var k = phrase.lowercased()
            .split(separator: " ").joined(separator: " ")
        for article in ["the ", "a ", "all the ", "all "]
        where k.hasPrefix(article) {
            k = String(k.dropFirst(article.count))
            break
        }
        return spellings.first { $0.1.contains(k) }?.0
    }

    /// The report a statement asks for: a bare `show` of one of the
    /// objects above. With any clause it is something else, and is left
    /// for the grammar to refuse or the selection engine to explain.
    public static func kind(of st: Statement) -> Report? {
        guard st.verb == .show, st.modifiers.isEmpty,
              let text = st.object?.text else { return nil }
        return named(text)
    }
}
