import Testing
@testable import GAWPGrammar

/// **`show the protein as a cartoon` WAS A SYNTAX ERROR, AND THE TRANSLATOR
/// ANSWERED IT BY DROPPING THE STYLE.**
///
/// The grammar said "Expected a style, found 'a'". That alone is a refusal,
/// which is survivable. What was not: the translator is constrained by this
/// parser, so asked for `show the protein as a cartoon` it emitted
///
///     show the protein
///
/// — a valid statement, silently missing the thing the user asked for. Same
/// for `as a ribbon` and `as a surface`. The user asks for a cartoon, gets a
/// canonical line without one, and nothing says a word. That is the failure
/// R2 forbids, reached by typing ordinary English.
///
/// Marc's standing instruction on this class: *"I want gawp to be aware of
/// subtle language changes like this so it is flexible"* — said of `compare
/// with` against `compare to`, which is the same shape. The article carries
/// no meaning before a style, so it is skipped rather than given one, and
/// the canonical form stays `as cartoon`.
@Suite("an article before a style is read, not refused")
struct StyleArticleTests {

    static func canon(_ s: String) -> String? {
        (try? Canon.parse(s))?.render()
    }

    /// Written out rather than looped over `stylePhrases`, so the test
    /// cannot agree with a broken table — the lesson from the synonym
    /// sweeps.
    static let withArticle: [(said: String, means: String)] = [
        ("show the protein as a cartoon", "show the protein as cartoon"),
        ("show the protein as a ribbon", "show the protein as ribbon"),
        ("show the ligand as a surface", "show the ligand as surface"),
        ("show the ligand as a mesh", "show the ligand as mesh"),
        ("show water as a dots", "show the water as dots"),
    ]

    @Test("an article before a style is skipped")
    func articleSkipped() {
        var wrong: [String] = []
        for (said, means) in Self.withArticle {
            guard let got = Self.canon(said) else {
                wrong.append("\(said) does not parse")
                continue
            }
            if got != means { wrong.append("\(said) → \(got), expected \(means)") }
        }
        #expect(wrong.isEmpty, "articles not handled: \(wrong)")
    }

    /// **AND IT MUST NOT SWALLOW A NAME.** `load 1ubq as a` names a
    /// structure `a`, and `annotate … as "x"` takes a literal — neither is a
    /// style, so the article logic must leave them alone.
    @Test("a name after `as` is still a name")
    func nameNotSwallowed() {
        #expect(Self.canon("load 1ubq as a") == "load 1ubq as a",
                "naming a structure `a` broke: \(String(describing: Self.canon("load 1ubq as a")))")
        #expect(Self.canon("load 1ubq as an") == "load 1ubq as an",
                "naming a structure `an` broke")
    }

    /// A word that is not a style must still be refused, or the article
    /// logic has turned a good error into a guess.
    @Test("as a nonsense is still refused")
    func nonsenseStillRefused() {
        #expect(Self.canon("show the protein as an ellipsoid") == nil,
                "`an ellipsoid` is not a style and should not parse")
        #expect(Self.canon("show the protein as a banana") == nil,
                "`a banana` is not a style and should not parse")
    }

    /// Export takes a format or a preset after `as`, never a style, and
    /// `export as a png` is not English anyone writes.
    @Test("export is unaffected")
    func exportUnaffected() {
        #expect(Self.canon("export as png") == "export as png")
        #expect(Self.canon("export at 1200x900") == "export at 1200x900")
    }

    /// The form without an article is what the canonical script says, and
    /// must be untouched.
    @Test("the bare form still round-trips")
    func bareFormUnchanged() {
        for (_, means) in Self.withArticle {
            #expect(Self.canon(means) == means,
                    "\(means) no longer round-trips")
        }
    }
}
