// FactRouter.swift — the model chooses WHICH fact, and never what it says.
//
// **THE CHAT TAB WAS A KEYWORD LOOKUP, AND MARC CALLED IT A CHATBOT.**
//
// `StructureFacts.answer` matches a question's words against each fact's
// terms. That answers the four questions Marc wrote down, and it answers
// them deterministically, offline and in microseconds. It also misses
// "how big is this thing", "was this one crystallised or predicted" and
// every other way of asking that nobody thought to list — because a term
// list is a guess about vocabulary, and a reader's vocabulary is not
// enumerable.
//
// **THE MODEL PICKS A KEY. IT DOES NOT WRITE AN ANSWER.**
//
// That distinction is the whole design, and it is what keeps R2 intact.
// The model is shown the index's keys — `weight`, `resolution`, `dfg` —
// and asked which one the question is about. Whatever it replies is looked
// up in the index: if the key exists, the stored fact and its stored
// source are what reach the reader, unchanged; if it does not, the answer
// is a refusal. There is no path by which a sentence the model composed
// can be shown as a fact about a structure.
//
// So the worst a wrong routing can do is answer a DIFFERENT question
// correctly, with the source of that other answer printed beneath it. That
// is visible to a reader. An invented molecular weight would not be.
//
// **KEYWORDS FIRST, ALWAYS.** The model is asked only when the index has
// already failed, so the common questions never wait on it, never vary,
// and work with the Neural Engine busy or the feature unavailable.

import Foundation
import GAWPData

#if canImport(FoundationModels)
import FoundationModels
#endif

enum FactRouter {

    /// Whether the on-device model can be asked at all. The chat works
    /// without it, with the keyword index alone.
    static var isAvailable: Bool { OnDeviceTranslator.isAvailable }

    /// **THE INSTRUCTIONS, which forbid answering.**
    ///
    /// The model is given the keys and told to return one of them or the
    /// word NONE. It is told explicitly not to answer the question,
    /// because a model asked "what is the molecular weight" will answer
    /// it from its own weights given the slightest opening — and that
    /// answer would be fluent, plausible and about no structure in
    /// particular.
    /// **A KEY ALONE DOES NOT SAY WHAT IT MEANS.**
    ///
    /// The first version listed bare keys — `method`, `rfactors`, `dfg` —
    /// and the model answered NONE to "what kind of experiment was this",
    /// which `method` obviously covers. It was right to: nothing told it
    /// that `method` means how the structure was determined, and the
    /// instructions tell it not to guess.
    ///
    /// The index already knows. `Fact.terms` is the list of words that
    /// reach each fact, written when the fact was written, so the hint
    /// costs nothing and cannot drift from what the key does.
    static func instructions(entries: [(key: String, hint: String)]) -> String {
        let listed = entries.map { entry in
            entry.hint.isEmpty ? entry.key : "\(entry.key) — \(entry.hint)"
        }.joined(separator: "\n")
        return """
        You match a question to one entry in a list. You never answer the \
        question itself.

        Each line below is an entry name, then what it is about:
        \(listed)

        Reply with EXACTLY ONE entry from that list, copied character for \
        character, and nothing else. No punctuation, no explanation, no \
        sentence.

        If one entry is about the same subject as the question, reply \
        with that entry even if the question uses different words. Only \
        if NO entry is about the question's subject, reply with the \
        single word NONE.

        Never invent an entry that is not in the list. Never state a fact \
        about a protein. Never give a number. Your entire reply is one \
        entry name or NONE.
        """
    }

    /// The key the model thinks a question is about, or nil.
    ///
    /// **NIL IS A NORMAL OUTCOME**, not a failure: the model being
    /// unavailable, replying with prose, naming a key that does not
    /// exist, or saying NONE all land here, and all of them mean the
    /// caller refuses out loud exactly as it did before this file.
    static func key(for question: String,
                    entries: [(key: String, hint: String)]) async -> String? {
        let keys = entries.map(\.key)
        guard !keys.isEmpty, !question.isEmpty else { return nil }
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            guard isAvailable else { return nil }
            let session = LanguageModelSession(
                instructions: instructions(entries: entries))
            await MainActor.run { ModelMeter.shared.began() }
            let answer = try? await session.respond(to: question)
            await MainActor.run { ModelMeter.shared.ended() }
            guard let out = answer else { return nil }
            let line = out.content
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'`.,"))
            if ProcessInfo.processInfo.environment["GAWP_LLM_DEBUG"] != nil {
                FileHandle.standardError.write(
                    Data("fact router raw: \(line)\n".utf8))
            }
            return FactRouting.accept(line, keys: keys)
        }
        #endif
        return nil
    }

    /// The reply is checked against the list rather than trusted, and
    /// the check lives in `GAWPData` so it can be tested without a model,
    /// a Neural Engine, or a Mac that has the feature enabled. See
    /// `FactRouting.accept`.
}
