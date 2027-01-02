// Furniture.swift — the scale bar, the legend and the title, as things a
// script says.
//
// **THE GAP `FigureOptions` RECORDED ON 2026-12-17, CLOSED ON 2026-12-30.**
// A figure's scale bar and legend were properties of one export: ticked on
// the app's save panel, hard-coded on in `gawp-cli`, and written nowhere a
// script could read — so a figure regenerated from its own script got the
// defaults and not what was chosen, and `hide the scale bar` parsed, went
// into the script, and hid nothing (the phrase is not atoms, so it fell to
// "nothing in this structure is called 'the scale bar'").
//
// Marc, 2026-12-30, on what the second corpus should reach next: *"Title,
// scale bar, arrow"*. Nine of its sentences are about the bar and the key.
//
// **ONE PREDICATE, HERE, because three layers ask the question**: the
// selection engine (to say "that is not atoms" instead of looking a scale
// bar up as a residue name), the scene (to switch it), and
// `FigureOptions.read` (so the save panel opens on what the script says).
// `GAWPGrammar` is the only module all three can see.
import Foundation

public enum Furniture {

    /// What a script has said about the scale bar.
    public struct ScaleBar: Sendable, Equatable {
        public var shown: Bool
        /// The length asked for, in ångströms. Nil is the round length that
        /// fits — the 1-2-5 step `Shell.scaleBar` picks from the camera.
        public var ångströms: Double?

        public init(shown: Bool, ångströms: Double? = nil) {
            self.shown = shown
            self.ångströms = ångströms
        }
    }

    /// The longest bar a script may ask for. A virus capsid is about
    /// 1,000 Å across; ten times that is a length no figure of a molecule
    /// states, and a number past it is a typing mistake.
    public static let longestBar = 10_000.0

    private static let ångströmUnits: Set<String> = [
        "å", "a", "angstrom", "angstroms", "ångström", "ångströms",
    ]

    /// What a script has said the figure's title is.
    public enum Title: Sendable, Equatable {
        /// `label the figure`, with no words of its own: the name the
        /// structure was loaded under. A title nobody worded is given one
        /// and told which, as a size nobody numbered is.
        case structureName
        /// `label the figure as …` — the author's words.
        case text(String)
    }

    /// Everything a script has said about the furniture. Nil in any field
    /// is "nothing said", which each surface answers with its own default.
    public struct State: Sendable, Equatable {
        public var scaleBar: ScaleBar?
        public var legend: Bool?
        /// `show the legend with red at -10, white at 0 and blue at 10`:
        /// the key as the author states it, in place of the one the
        /// figure would write for itself. Nil is the figure's own.
        public var key: [KeyStop]?
        public var title: Title?
        public init() {}
    }

    /// One row of a stated key: a colour, and what it stands for.
    public struct KeyStop: Sendable, Equatable {
        public let colour: String
        public let value: String
        public init(colour: String, value: String) {
            self.colour = colour
            self.value = value
        }
    }

    /// The first operand of the clause that states a key, so the clause
    /// is read by what it is and not by how its canonical text happens
    /// to be spelled.
    public static let statedKeyOperand = "stated key"

    public static func statedKey(_ m: Modifier) -> [KeyStop]? {
        guard m.kind == .withDecoration,
              m.operands.first == statedKeyOperand,
              m.operands.count >= 5, m.operands.count % 2 == 1
        else { return nil }
        return stride(from: 1, to: m.operands.count, by: 2).map {
            KeyStop(colour: m.operands[$0], value: m.operands[$0 + 1])
        }
    }

    /// The longest title a figure carries. Longer than a line of a
    /// single-column figure at 9 pt, so the drawer's own "does it fit" is
    /// what decides; this stops a pasted paragraph.
    public static let longestTitle = 120

    /// The scale bar a noun phrase names, or nil when it names something
    /// else. `the scale bar`, `a scale bar`, `a 10 Å scale bar`, `a scale
    /// bar of 10 Å`.
    ///
    /// A length that is not a length — `a 0 Å scale bar`, `a 10 scale bar`
    /// with no unit — is NOT read as a bar of some other length. It names
    /// nothing, and the statement says so.
    public static func scaleBar(_ phrase: String) -> ScaleBar? {
        var k = phrase.lowercased().trimmingCharacters(in: .whitespaces)
        for article in ["a ", "an ", "the ", "my "] where k.hasPrefix(article) {
            k = String(k.dropFirst(article.count))
            break
        }
        k = k.replacingOccurrences(of: "scalebar", with: "scale bar")
            .replacingOccurrences(of: "scale-bar", with: "scale bar")
            .replacingOccurrences(of: "scale bars", with: "scale bar")
        var words = k.split(separator: " ").map(String.init)
        var length: [String] = []
        if words.suffix(2) == ["scale", "bar"] {
            length = Array(words.dropLast(2))
        } else if words.prefix(2) == ["scale", "bar"] {
            words.removeFirst(2)
            if let first = words.first, ["of", "at"].contains(first) {
                words.removeFirst()
            }
            if words.last == "long" { words.removeLast() }
            // `the scale bar of` with nothing after it is not a sentence.
            guard !words.isEmpty else { return nil }
            length = words
        } else {
            return nil
        }
        if length.isEmpty { return ScaleBar(shown: true) }
        guard let å = ångströms(length), å > 0, å <= longestBar else {
            return nil
        }
        return ScaleBar(shown: true, ångströms: å)
    }

    /// `10 å`, `10å`, `10-å` → ångströms. Nil without a unit: a bare
    /// number on a scale bar is a length in nothing. Ångströms only — the
    /// lexer has no nanometre, so a branch for one here would be read by
    /// nothing.
    static func ångströms(_ words: [String]) -> Double? {
        var number: String
        var unit: String
        switch words.count {
        case 2:
            number = words[0]
            unit = words[1]
        case 1:
            let w = words[0].replacingOccurrences(of: "-", with: "")
            let digits = w.prefix { $0.isNumber || $0 == "." }
            number = String(digits)
            unit = String(w.dropFirst(digits.count))
        default:
            return nil
        }
        guard let value = Double(number), value.isFinite else { return nil }
        return ångströmUnits.contains(unit) ? value : nil
    }

    /// Whether a noun phrase names the figure's legend — the key to its
    /// colours.
    public static func isLegend(_ phrase: String) -> Bool {
        var k = phrase.lowercased().trimmingCharacters(in: .whitespaces)
        for article in ["a ", "an ", "the "] where k.hasPrefix(article) {
            k = String(k.dropFirst(article.count))
            break
        }
        return ["legend", "key", "colour key", "color key", "colour legend",
                "color legend", "figure legend"].contains(k)
    }

    private static func bare(_ phrase: String) -> String {
        var k = phrase.lowercased().trimmingCharacters(in: .whitespaces)
        for article in ["a ", "an ", "the "] where k.hasPrefix(article) {
            k = String(k.dropFirst(article.count))
            break
        }
        return k
    }

    /// Whether a noun phrase names the page itself — what `label the
    /// figure` puts a title on.
    public static func isFigure(_ phrase: String) -> Bool {
        ["figure", "image", "picture"].contains(bare(phrase))
    }

    /// Whether a noun phrase names the title: what `hide the title` takes
    /// off. `the text` is ChimeraX's word for the same thing (“~2dlab”).
    public static func isTitle(_ phrase: String) -> Bool {
        ["title", "figure title", "text", "caption", "heading"]
            .contains(bare(phrase))
    }

    /// Whether a phrase names a piece of furniture at all. What the
    /// selection engine asks before it goes looking for atoms.
    public static func names(_ phrase: String) -> Bool {
        scaleBar(phrase) != nil || isLegend(phrase) || isFigure(phrase)
            || isTitle(phrase)
    }

    /// Applies one statement. True when it was about the furniture.
    ///
    /// The LAST statement wins and carries everything: `show the scale
    /// bar` after `show a 10 Å scale bar` is the round length again, a
    /// hidden bar has no length to remember, and a figure has one title.
    @discardableResult
    public static func apply(_ st: Statement, to state: inout State) -> Bool {
        guard let text = st.object?.text else { return false }
        if st.verb == .label, isFigure(text) {
            // `label the figure as …` takes the rest of the line, so the
            // words are the modifier's own operand and nothing is guessed.
            let said = st.modifiers.first { $0.kind == .asName }?
                .operands.first?.trimmingCharacters(in: .whitespaces)
            if let said, !said.isEmpty {
                state.title = .text(String(said.prefix(longestTitle)))
            } else {
                state.title = .structureName
            }
            return true
        }
        guard st.verb == .show || st.verb == .hide else { return false }
        if var asked = scaleBar(text) {
            asked.shown = st.verb == .show
            if !asked.shown { asked.ångströms = nil }
            state.scaleBar = asked
            return true
        }
        if isLegend(text) {
            state.legend = st.verb == .show
            // The last thing said about the legend is the legend: a key
            // stated here is it, and `show the legend` with none said
            // is the figure's own again.
            state.key = st.verb == .show
                ? st.modifiers.lazy.compactMap(statedKey).first : nil
            return true
        }
        if isTitle(text) {
            // `show the title` keeps the words already said, and has the
            // structure's name to fall back on; `hide the title` drops it.
            state.title = st.verb == .show
                ? (state.title ?? .structureName) : nil
            return true
        }
        return false
    }

    /// What a whole script says about the furniture.
    public static func read(_ script: [String]) -> State {
        var state = State()
        for line in script {
            guard let st = try? Canon.parse(line) else { continue }
            apply(st, to: &state)
        }
        return state
    }
}
