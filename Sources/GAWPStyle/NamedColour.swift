import Foundation
import GAWPGrammar

/// **A COLOUR THE SCRIPT NAMES.** 2027-01-02.
///
/// `use #3366CC as sky` — and from that line on, `colour the ligand in
/// sky`. What PyMOL's `set_color` is for: a paper's colours said once
/// and used by name, so changing one is one line.
///
/// A statement is parsed alone, with no script around it, so `in sky`
/// cannot be known for a colour where it is read: it parses as a place
/// (`in chain A`, `in the pocket`). The scene holds the names, and puts
/// the colour where the name stands before the statement is applied.
/// The rule is here so the tool, which reports on a statement as well
/// as applying it, reads the same statement the scene does.
public enum NamedColour {

    public struct Definition: Equatable, Sendable {
        /// Lower-cased, without an article: what `in <name>` is matched
        /// against.
        public let name: String
        /// As written: a hex, or a colour GAWP already knows.
        public let colour: String
    }

    static func key(_ name: String) -> String {
        var k = name.lowercased().trimmingCharacters(in: .whitespaces)
        for article in ["the ", "a ", "an "] where k.hasPrefix(article) {
            k = String(k.dropFirst(article.count))
            break
        }
        return k
    }

    /// `use COLOUR as NAME`, and nothing else that starts with `use`.
    public static func definition(_ s: Statement) -> Definition? {
        guard s.verb == .use,
              let name = s.modifiers.first(where: { $0.kind == .asName })?
                .operands.first, !key(name).isEmpty,
              let colour = s.object?.text else { return nil }
        return Definition(name: key(name), colour: colour)
    }

    /// Why a definition is not taken, or nil when it is.
    public static func refusal(_ d: Definition) -> String? {
        if (try? ColourParser.parse(d.colour)) == nil {
            return "'\(d.colour)' is not a colour I know, so `\(d.name)` "
                 + "would be a name for nothing"
        }
        // **ASKED OF THE GRAMMAR AS WELL AS THE PALETTE.** `crimson`
        // is not a colour the palette parses, and it is one the grammar
        // reads — it writes `in crimson` as the colour it stands for —
        // so a name spelled like it was never found where it stood, and
        // `use red as crimson` painted crimson and said it was red.
        // Found by the coverage check's control, 2027-01-02.
        let reads = (try? Canon.parse("colour atoms in \(d.name)"))?
            .modifiers.contains { $0.kind == .inColour } ?? false
        if reads || (try? ColourParser.parse(d.name)) != nil {
            return "`\(d.name)` is a colour already, and a script that "
                 + "made it mean another would be read wrongly by "
                 + "everyone who knows what \(d.name) is"
        }
        if d.name.split(separator: " ").count > 3 {
            return "a colour's name is three words at most"
        }
        return nil
    }

    /// The statement with each named colour written out where its name
    /// stands: `in sky`, `with sky carbons`. Unchanged when it names
    /// none, which is every statement of every script before this.
    public static func resolve(_ s: Statement,
                               with table: [String: String]) -> Statement {
        guard !table.isEmpty,
              [.show, .colour, .label].contains(s.verb) else { return s }
        var text = s.render()
        var changed = false
        // Longest first, so `sky blue` is not read as `sky` and a word.
        for name in table.keys.sorted(by: { $0.count > $1.count }) {
            guard let colour = table[name] else { continue }
            let n = NSRegularExpression.escapedPattern(for: name)
            for (pattern, template) in [
                ("(?i)\\bin (?:the )?\(n)(?=$|[ ,])", "in \(colour)"),
                ("(?i)\\bwith (?:the )?\(n) carbons\\b",
                 "with \(colour) carbons"),
            ] {
                guard let re = try? NSRegularExpression(pattern: pattern)
                else { continue }
                let range = NSRange(text.startIndex..., in: text)
                let out = re.stringByReplacingMatches(
                    in: text, range: range,
                    withTemplate: NSRegularExpression
                        .escapedTemplate(for: template))
                if out != text { text = out; changed = true }
            }
        }
        guard changed, var parsed = try? Canon.parse(text) else { return s }
        parsed.bindings = s.bindings
        return parsed
    }
}

public extension NamedColour {
    /// A whole script with its named colours written out, and what was
    /// changed, in the tool's own words. For the passes that read a
    /// script BEFORE it runs — one of them resolves every statement's
    /// object, and told the author that nothing in the structure was
    /// called `sky` about a line that went on to paint it.
    static func resolved(_ script: Script)
        -> (script: Script, said: [String]) {
        var table: [String: String] = [:]
        var said: [String] = []
        var out = script
        out.lines = script.lines.map { line in
            guard case .statement(let st) = line else { return line }
            let now = resolve(st, with: table)
            if now != st {
                said.append("colour    `\(st.render())` is `\(now.render())`"
                    + ": the script named that colour")
            }
            if let named = definition(now), refusal(named) == nil {
                table[named.name] = named.colour
            }
            return .statement(now)
        }
        return (out, said)
    }
}
