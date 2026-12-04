// MarginState.swift — INTERFACE.md item 10, option E.
import GAWPData
//
// **THE MARGIN SHOWS HISTORY; THIS IS THE STATE.**
//
// Measured on a 301-statement script: eleven lines visible, 1.25 s to
// render, no performance problem at all. The problem is that asking "what
// is colouring chain B right now?" means reading 301 sentences, because
// nothing distinguishes a line that still governs from one superseded four
// statements later.
//
// Marc ruled on 2026-11-25, from the four options put to him: E, a derived
// state header above the history, together with D, a subject filter.
//
// **DERIVED ON EVERY DRAW, NEVER STORED.** This is the whole discipline of
// the thing. A stored summary is a second copy of the truth and will
// disagree with the scene the first time something changes without going
// through it — which is the same defect as a view that quietly disagrees
// with the parser. Everything below is computed from `SceneState`'s own
// dictionaries and nothing is cached.
//
// It also hides nothing. The full history is directly underneath, and the
// header adds a reading of it rather than replacing it.
import Foundation

public enum MarginState {

    /// One line of the header: a label and what is in force under it.
    public struct Row: Sendable, Equatable {
        public let label: String
        public let detail: String
        public init(label: String, detail: String) {
            self.label = label
            self.detail = detail
        }
    }

    /// **WHAT IS IN FORCE**, from the scene and nothing else.
    ///
    /// Empty when the scene says nothing is — an empty header is absent
    /// rather than a box containing the word "none", which is furniture
    /// claiming to be information.
    /// **`in` IS THE STRUCTURE THE SCHEMES ARE CLAIMED OVER**, so a
    /// scheme that cannot be drawn on it is not reported as in force.
    ///
    /// The scene journals `colour the protein by motif` whether or not
    /// anything can colour by motif, which is right -- §1 keeps the ask,
    /// and if the KLIFS lookup answers a moment later the figure follows
    /// it. What was wrong is that the header then stated it flatly: a
    /// ubiquitin with the Motifs button pressed read `colour · the
    /// protein by motif` beside a figure in one colour. The reader is
    /// told the figure is coloured by something it is not.
    ///
    /// Optional because a header with no structure open has nothing to
    /// check against and nothing to claim either.
    public static func rows(of s: SceneState,
                            in structure: Structure? = nil) -> [Row] {
        var out: [Row] = []

        // Shown: each subject with the style in force on it. Sorted, so
        // the header does not reorder itself between draws for no reason.
        let shown = s.styles
            .filter { !s.hidden.contains($0.key) }
            .sorted { $0.key < $1.key }
            .map { "\($0.key) as \($0.value)" }
        if !shown.isEmpty {
            out.append(Row(label: "shown", detail: shown.joined(separator: " · ")))
        }

        // Colour: an explicit colour and a property ramp are different
        // claims and are kept apart. `colour chain B in orange` says what
        // it is; `colour chain B by B-factor` says what it encodes.
        var colour: [String] = []
        for (k, v) in s.colours.sorted(by: { $0.key < $1.key }) {
            colour.append("\(k) in \(v)")
        }
        for (k, v) in s.colourSchemes.sorted(by: { $0.key < $1.key }) {
            // The scene stores the bare property — `B-factor`, not
            // `by B-factor` — so the header has to say the preposition or
            // it reads "chain B B-factor", which is not a sentence and not
            // what the user typed.
            let ramp = v.hasPrefix("by ") ? v : "by \(v)"
            // **SAID ONLY IF IT DREW.** `ColourScheme.indices` is what
            // the renderer itself asks, so the header cannot reach a
            // different answer from the figure beside it.
            let bare = v.hasPrefix("by ")
                ? String(v.dropFirst(3)) : v
            if let structure,
               ColourScheme.indices(for: bare, in: structure) == nil {
                colour.append("\(k) \(ramp) · not drawn")
            } else {
                colour.append("\(k) \(ramp)")
            }
        }
        if !colour.isEmpty {
            out.append(Row(label: "colour", detail: colour.joined(separator: " · ")))
        }

        if !s.hidden.isEmpty {
            out.append(Row(label: "hidden",
                           detail: s.hidden.sorted().joined(separator: " · ")))
        }
        if let sel = s.selected, !sel.isEmpty {
            out.append(Row(label: "selected", detail: sel))
        }
        if s.mapShown {
            out.append(Row(label: "map",
                           detail: String(format: "contoured at %.1f σ", s.mapSigma)))
        }
        return out
    }

    // MARK: - Option D: the subject filter

    /// **THE SUBJECTS A SCRIPT ACTUALLY TALKS ABOUT**, in the order they
    /// first appear, so the chips do not reshuffle as a session grows.
    ///
    /// Taken from the statements rather than from the structure: a chain
    /// nobody has mentioned is not worth a chip, and a name the user coined
    /// with `call` is.
    public static func subjects(in script: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for line in script {
            guard let subject = subject(of: line) else { continue }
            if seen.insert(subject).inserted { out.append(subject) }
        }
        return out
    }

    /// The noun phrase a statement is about, or nil for one that has none.
    ///
    /// Deliberately simple: everything after the verb, with any trailing
    /// clause removed. A filter that needed the full parser would be a
    /// second grammar, and a chip is a convenience rather than a claim.
    public static func subject(of line: String) -> String? {
        let words = line.split(separator: " ").map(String.init)
        guard words.count > 1 else { return nil }
        var rest = words.dropFirst()
        // `look at X` and `measure the distance between X and Y` have a
        // second word that is part of the verb, not of the noun.
        if rest.first == "at" { rest = rest.dropFirst() }
        var out: [String] = []
        for w in rest {
            // A clause boundary ends the noun.
            if ["as", "by", "in", "to", "between", "and", "of"].contains(w),
               !out.isEmpty {
                // `residues 10 to 20 of chain A` keeps going; a bare `of`
                // or `to` inside a residue range is not a boundary.
                if w == "of" || w == "to" { out.append(w); continue }
                break
            }
            out.append(w)
        }
        let phrase = out.joined(separator: " ")
        return phrase.isEmpty ? nil : phrase
    }

    /// Whether a line belongs under a chip.
    ///
    /// Substring, not equality: `chain B` must catch
    /// `residues 10 to 20 of chain B` as well as `chain B` itself, or the
    /// filter answers a narrower question than the one the chip asks.
    public static func line(_ line: String, mentions subject: String) -> Bool {
        line.localizedCaseInsensitiveContains(subject)
    }

    /// **WHAT A FILTERED MARGIN MUST SAY ABOUT ITSELF.**
    ///
    /// A filtered history reads exactly like a complete one, and that is
    /// how somebody concludes a figure was built differently from how it
    /// was. The count is not decoration and is not optional: it is the
    /// thing that stops the filter being a lie by omission.
    public static func filterNote(showing: Int, of total: Int,
                                  subject: String) -> String {
        "showing \(showing) of \(total) — filtered to \(subject)"
    }
}
