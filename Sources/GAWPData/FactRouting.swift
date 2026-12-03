import Foundation

/// **WHAT A MODEL IS ALLOWED TO HAVE SAID.**
///
/// The chat tab asks the on-device model which stored fact a question is
/// about, and never what the answer is. That distinction is the whole
/// design, and this is where it is enforced: whatever comes back is a
/// candidate key, and it only becomes an answer if it is one of the keys
/// that was offered.
///
/// **IT LIVES HERE, NOT BESIDE THE MODEL CALL, so it can be tested.** The
/// session needs `FoundationModels`, a Mac that has it enabled, and the
/// Neural Engine; this needs a string and a list. Putting the check next
/// to the call would have made the one safety-critical rule in the
/// feature reachable only by running the model and reading a log — and a
/// rule that cannot be exercised is one that will be quietly broken.
public enum FactRouting {

    /// The key the model named, or nil.
    ///
    /// **NIL IS THE SAFE OUTCOME AND THE COMMON ONE.** A model told to
    /// return one of twelve words will sometimes return thirteen words, a
    /// key it has improved upon, or the answer it was told not to give.
    /// All of those land here as nil, and the caller refuses out loud —
    /// which is why nothing the model composes can reach a reader as a
    /// fact about a structure.
    public static func accept(_ reply: String, keys: [String]) -> String? {
        let trimmed = reply
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'`.,"))
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.uppercased() != "NONE" else { return nil }
        // Exact, because that is what was asked for.
        if keys.contains(trimmed) { return trimmed }
        // Then case-insensitively, the one liberty worth taking: a key
        // returned as `Weight` means the same key as `weight`.
        if let match = keys.first(where: {
            $0.compare(trimmed, options: .caseInsensitive) == .orderedSame
        }) { return match }
        // **A SENTENCE IS NOT A KEY.**
        //
        // If the model answered the question instead of routing it, its
        // reply contains a key somewhere inside prose — and fishing that
        // key out would reward exactly the behaviour the instructions
        // forbid. The reader would then be shown a fact chosen by a model
        // that had already decided what the answer was, which is a
        // different and much worse thing from a model choosing between
        // facts it has not seen the values of.
        //
        // So a reply that is not, by itself, one of the offered keys is
        // refused however much of one it contains.
        return nil
    }
}
