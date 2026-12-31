import Foundation
import GAWPGrammar

/// **`help` — WHAT YOU CAN SAY, GENERATED FROM WHAT GAWP ACCEPTS.**
///
/// Marc asked for it on 2026-11-27, having declined it the day before: with
/// the tool rail gone and typing the only way in, a person's first minute
/// with GAWP is a blank command bar and no list of what it understands. The
/// menus carry the common sentences, and a menu is not where somebody who is
/// already typing looks.
///
/// **IT IS GENERATED, NOT WRITTEN.** Every sentence it offers comes from
/// `MenuCatalogue`, which `MenuCatalogueTests` already runs through
/// `Canon.parse` — so help cannot suggest a sentence the grammar refuses. The
/// verb list comes from `Verb.allCases`, so a verb added tomorrow appears in
/// help the same day. A hand-written help text is a second description of the
/// language, and the first time it disagreed with the parser it would be
/// teaching people sentences that do not work.
///
/// **IT IS NOT A VERB.** `help` changes nothing, writes no line, and is not
/// part of any figure, so putting it in the grammar would add a word to the
/// decoding automaton for something that is not a statement about a
/// molecule. It is intercepted by `CommandLayer.compile` before the parser,
/// exactly as `zoom in` is.
// **INTERNAL, not public.** `ReachabilityTests` is right that a public type
// no other module mentions is either dead or a feature nothing can reach:
// help is reached through `CommandLayer.compile`, which is in this module,
// and nothing outside needs the generator itself. The tests see it through
// `@testable`.
enum Help {

    /// The lines for `help`, `help <word>` or `?`, or nil when the text is
    /// not a request for help.
    static func lines(for text: String) -> [String]? {
        guard let topic = asked(text) else { return nil }
        return topic.isEmpty ? general() : about(topic)
    }

    /// The ways help is asked for, longest first. `usage` is ChimeraX's
    /// word for it and `how do I use` is everybody's.
    static let leads = [
        "show the help for ", "show the usage of ", "show help for ",
        "show help on ", "show usage of ", "how do you use ",
        "how do i use ", "help me with ", "help with ", "help for ",
        "help on ", "usage of ", "usage ", "help ",
    ]

    /// What help was asked about: "" for help in general, nil when the
    /// sentence is not a request for help at all.
    ///
    /// `the color command` is `colour`: the article and the word
    /// `command` are how a question is phrased, not what it is about, and
    /// the verb is looked up in the grammar's own table of spellings —
    /// `help color` answered *I have no sentences with `color` in them*
    /// to a program whose third example sentence is `colour the protein
    /// by chain`.
    static func asked(_ text: String) -> String? {
        var t = text.trimmingCharacters(in: .whitespaces).lowercased()
        while t.hasSuffix("?") && t.count > 1 { t.removeLast() }
        t = t.trimmingCharacters(in: .whitespaces)
        if ["help", "?", "help me", "show help", "show the help", "usage"]
            .contains(t) { return "" }
        guard let lead = leads.first(where: { t.hasPrefix($0) }) else {
            return nil
        }
        var topic = String(t.dropFirst(lead.count))
            .trimmingCharacters(in: .whitespaces)
        for tail in [" commands", " command", " verb", " keyword"]
        where topic.hasSuffix(tail) {
            topic = String(topic.dropLast(tail.count))
        }
        if topic.hasPrefix("the ") { topic = String(topic.dropFirst(4)) }
        topic = topic.trimmingCharacters(in: .whitespaces)
        // A word, not an abbreviation: `help c` is not `help colour`.
        guard topic.count > 2 else { return topic }
        return GrammarVocabulary.verb(for: topic) ?? topic
    }

    static func general() -> [String] {
        var out = [
            "GAWP is driven by sentences. Type what you want to see.",
            "",
        ]
        out += examples(6)
        out += [
            "",
            "The \(Verb.allCases.count) verbs: "
                + Verb.allCases.map(\.canonical).sorted()
                    .joined(separator: ", ") + ".",
            "`help <word>` for the sentences a word appears in — "
                + "`help colour`, `help water`.",
        ]
        return out
    }

    /// **THE SENTENCES THAT WORD APPEARS IN**, which is more use than a
    /// definition: somebody who types `help colour` wants to know what they
    /// can say next, not what colouring is.
    ///
    /// Matched on the whole word, so `help water` does not also answer for
    /// `watermelon` and `help c` does not match every sentence containing a
    /// letter c.
    static func about(_ topic: String) -> [String] {
        let hits = everySentence().filter { mentions($0, topic) }
        guard !hits.isEmpty else {
            // **NAMED, NOT SHRUGGED AT.** A help system that answers
            // "unknown" to a word the language does have would be worse than
            // none, so the two cases are told apart: a word GAWP knows with
            // no example sentence, and a word it does not know at all.
            let known = Verb.allCases.contains { $0.canonical == topic }
            return known
                ? ["`\(topic)` is one of GAWP's verbs, and no example "
                   + "sentence here uses it yet. Try typing it and see what "
                   + "it asks for.",
                   "`help` lists what there is."]
                : ["I have no sentences with `\(topic)` in them.",
                   "`help` lists what there is."]
        }
        return ["Sentences with `\(topic)` in them:", ""]
            + hits.prefix(12).map { "  " + $0 }
            + (hits.count > 12
               ? ["", "…and \(hits.count - 12) more. `help` lists the verbs."]
               : [])
    }

    /// Every sentence the menus offer, in menu order, deduplicated — then
    /// `MenuCatalogue.examples`.
    ///
    /// **THE EXAMPLES ARE WHAT MAKES `help <verb>` WORK FOR NINETEEN OF THE
    /// TWENTY-SIX VERBS.** The menus name seven. Before this, `help mutate`,
    /// `help align`, `help export`, `help save`, `help spin` and fourteen
    /// others answered "no example sentence here uses it yet" — correct, and
    /// useless, in the one feature a new user reaches for.
    ///
    /// Last, so the general `help` listing still opens with the common
    /// sentences: `examples(_:)` takes its spread from the menu groups and
    /// never reaches these.
    static func everySentence() -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        // `MenuCatalogue.groups` and not five named arrays: this list
        // was typed out in four files, and the sixty sentences the menu
        // trees added reached the menu bar and none of Help.
        for group in MenuCatalogue.groups {
            for item in group where !seen.contains(item.sentence) {
                seen.insert(item.sentence)
                out.append(item.sentence)
            }
        }
        for sentence in MenuCatalogue.examples where !seen.contains(sentence) {
            seen.insert(sentence)
            out.append(sentence)
        }
        return out
    }

    /// A spread across the menus rather than the first few, which would all
    /// be `select`.
    static func examples(_ n: Int) -> [String] {
        // Round-robin over the groups, so the spread is across the
        // menus rather than the first few — which would all be `select`.
        let groups = MenuCatalogue.groups
        var out: [String] = []
        var round = 0
        while out.count < n, round < 4 {
            for g in groups where out.count < n {
                if round < g.count { out.append("  " + g[round].sentence) }
            }
            round += 1
        }
        return out
    }

    /// **A HYPHENATED VERB IS ONE WORD.**
    ///
    /// `words(of:)` splits on anything that is not a letter or a number, so
    /// `re-resolve the open state` yields `re` and `resolve` and `help
    /// re-resolve` matched nothing — falling through to *"`re-resolve` is
    /// one of GAWP's verbs, and no example sentence here uses it yet"* about
    /// a sentence sitting in the list. `re-resolve` is the only verb GAWP
    /// spells with a hyphen, which is why the split survived this long.
    ///
    /// The whole-word test stays: it is what stops `help c` matching every
    /// sentence with a letter c in it. A topic that is not a bare word is
    /// matched as a run of words instead.
    static func mentions(_ sentence: String, _ topic: String) -> Bool {
        if words(of: sentence).contains(topic) { return true }
        let parts = topic.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
        guard parts.count > 1 else { return false }
        let joined = sentence.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
        guard joined.count >= parts.count else { return false }
        for start in 0...(joined.count - parts.count)
        where Array(joined[start..<(start + parts.count)]) == parts {
            return true
        }
        return false
    }

    private static func words(of sentence: String) -> Set<String> {
        Set(sentence.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init))
    }
}
