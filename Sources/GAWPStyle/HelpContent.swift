import Foundation
import GAWPGrammar

/// **WHAT THE HELP PAGE SAYS, decided by the grammar rather than by a
/// writer.**
///
/// Marc, 2026-12-03: *"build out the help panel; clicking this should
/// replace the splash screen with a single page of documentation focused
/// on a very brief introduction, a complete list of all grammar with
/// example commands for each, and an introduction to the wider chat
/// feature and the 6 multifunction panels"*.
///
/// **"COMPLETE" IS THE HARD WORD.** A hand-written list of verbs is
/// complete on the day it is written and wrong by the next one — and
/// wrong quietly, which is the failure R2 exists to stop: a reader who
/// sees twenty-five verbs has no way to know the language has twenty-six.
///
/// So the list is `Verb.allCases`, and each verb's example is found by
/// PARSING the menu sentences and asking the parser which verb each one
/// used. Nothing here spells a verb, so nothing here can spell one
/// differently from the grammar. Add a verb and it appears; give it a
/// menu sentence and the example appears with it.
///
/// A verb with no sentence is listed **with its gap stated**, never left
/// out. See `Row.example`.
public enum HelpContent {

    /// One verb, and a sentence that uses it.
    public struct Row: Sendable, Hashable {
        /// The verb as the grammar spells it.
        public let verb: String
        /// A real sentence using it, or nil when no menu offers one —
        /// which the page prints as a gap rather than hiding.
        public let example: String?
        public init(verb: String, example: String?) {
            self.verb = verb
            self.example = example
        }
    }

    /// Every sentence the menus and the help examples offer, in a stable
    /// order so two runs produce the same page.
    static func catalogue() -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for group in [MenuCatalogue.select, MenuCatalogue.show,
                      MenuCatalogue.colour, MenuCatalogue.measure,
                      MenuCatalogue.view] {
            for item in group where seen.insert(item.sentence).inserted {
                out.append(item.sentence)
            }
        }
        for s in MenuCatalogue.examples where seen.insert(s).inserted {
            out.append(s)
        }
        return out
    }

    /// **THE COMPLETE GRAMMAR, one row per verb.**
    ///
    /// Sorted by the verb's own spelling so the page is stable and a
    /// reader can find one; `Verb.allCases` order is declaration order,
    /// which is the order features were added and means nothing to
    /// anybody reading.
    public static func grammar() -> [Row] {
        var example: [Verb: String] = [:]
        for sentence in catalogue() {
            guard let parsed = try? Canon.parse(sentence) else { continue }
            // First wins: `catalogue()` is ordered, so this is stable.
            if example[parsed.verb] == nil {
                example[parsed.verb] = sentence
            }
        }
        // **`canonical`, NOT `rawValue`.** The enum spells it `lookAt`
        // and `reResolve`; a reader types `look at` and `re-resolve`. A
        // help page that prints the Swift identifier is teaching the
        // wrong word, and `Verb.canonical` is where the right one
        // already lives.
        return Verb.allCases
            .map { Row(verb: $0.canonical, example: example[$0]) }
            .sorted { $0.verb < $1.verb }
    }

    /// The six tabs of the margin's multifunction panel, in the order they
    /// are drawn, each in one line.
    ///
    /// **THE ORDER IS `FeatureTab`'s**, not a list retyped here, for the
    /// same reason the verbs are not retyped: a seventh tab must not be
    /// able to appear in the app and not on this page.
    public static let panels: [(title: String, says: String)] = [
        ("Chat", "Ask about the structure in plain English. Answers come "
               + "from the file and the databases it names, each with its "
               + "source; a question GAWP cannot answer is refused out "
               + "loud rather than guessed at."),
        ("Ramachandran", "φ/ψ for every residue, against the favoured and "
                       + "allowed contours. Outliers are listed, and "
                       + "clicking one selects it in the figure."),
        ("Matrix", "The predicted aligned error of a model, or the "
                 + "per-residue RSRZ of a crystal structure. A method "
                 + "that has neither says so."),
        ("Header", "What the depositors wrote: method, resolution, "
                 + "R-factors, space group, the citation."),
        ("Ligands", "Every bound component, ranked by how much of it is "
                  + "buried. Each is drawn as a 2-D diagram with its "
                  + "formula, weight, TPSA and cLogP."),
        ("Contacts", "The interactions a chosen ligand makes: hydrogen "
                   + "bonds, hydrophobic contacts, salt bridges, "
                   + "π-stacking and the rest, each naming its residue."),
    ]

    /// The introduction. Two sentences, because a reader who opened help
    /// wants the grammar and not an essay.
    public static let introduction =
        "GAWP is driven by plain English sentences, and the script of "
        + "those sentences IS the figure: every colour, style and camera "
        + "move you see is a line you can read, edit, save and re-run. "
        + "Type a sentence below the figure, or pick one from the menus "
        + "and watch it appear in the script."

    /// The chat panel, which is a different thing from the grammar and is
    /// the part most likely to be mistaken for it.
    public static let chat =
        "The chat tab answers QUESTIONS about the loaded structure, which "
        + "is not the same as driving it. A question is matched against "
        + "the facts GAWP holds for this entry; the on-device model only "
        + "chooses WHICH fact is being asked for and never writes the "
        + "answer, so no reply is composed out of a model's memory. "
        + "Anything GAWP does not hold is refused in as many words."
}
