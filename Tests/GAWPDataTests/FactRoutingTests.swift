import Testing
@testable import GAWPData

/// **WHAT A MODEL IS ALLOWED TO HAVE SAID.**
///
/// The chat tab asks the on-device model which stored fact a question is
/// about, never what the answer is. Measured on 1ATP, naming what each key
/// means lifted that from 1 of 4 paraphrases routed correctly to 4 of 4 —
/// "what kind of experiment was this" to `method`, "how sharp is the data"
/// to `resolution`, "who made this structure" to `authors`.
///
/// **THIS IS THE RULE THAT MAKES THAT SAFE.** Whatever the model replies is
/// a candidate, and becomes an answer only if it is one of the keys it was
/// offered. The value and the source a reader sees are then the index's,
/// unchanged, so the worst a wrong routing can do is answer a DIFFERENT
/// question correctly with that answer's own source printed beneath it —
/// which is visible. An invented molecular weight would not be.
@Suite("what a model is allowed to have said")
struct FactRoutingTests {

    static let keys = ["weight", "resolution", "method", "authors", "dfg"]

    @Test("a key that was offered is accepted")
    func exact() {
        #expect(FactRouting.accept("resolution", keys: Self.keys) == "resolution")
        #expect(FactRouting.accept("dfg", keys: Self.keys) == "dfg")
        // Whitespace and the punctuation a model adds unbidden.
        #expect(FactRouting.accept("  method  ", keys: Self.keys) == "method")
        #expect(FactRouting.accept("\"authors\"", keys: Self.keys) == "authors")
        #expect(FactRouting.accept("weight.", keys: Self.keys) == "weight")
    }

    /// The one liberty worth taking: a key returned capitalised is the
    /// same key, and refusing it would mean refusing a correct routing
    /// over a shift key.
    @Test("case does not matter")
    func caseInsensitive() {
        #expect(FactRouting.accept("Resolution", keys: Self.keys) == "resolution")
        #expect(FactRouting.accept("DFG", keys: Self.keys) == "dfg")
        // And the key that comes back is the index's spelling, not the
        // model's, so the lookup cannot miss.
        #expect(FactRouting.accept("METHOD", keys: Self.keys) == "method")
    }

    /// **NONE IS THE MODEL DOING AS IT WAS TOLD**, and it is a refusal.
    @Test("NONE is a refusal")
    func none() {
        #expect(FactRouting.accept("NONE", keys: Self.keys) == nil)
        #expect(FactRouting.accept("none", keys: Self.keys) == nil)
        #expect(FactRouting.accept(" None. ", keys: Self.keys) == nil)
    }

    /// **A KEY IT INVENTED IS NOT A KEY.** A model asked to pick from a
    /// list will sometimes offer a better name for what it wants.
    @Test("a key that was not offered is refused")
    func inventedKey() {
        #expect(FactRouting.accept("temperature", keys: Self.keys) == nil)
        #expect(FactRouting.accept("molecular_weight", keys: Self.keys) == nil)
        #expect(FactRouting.accept("resolutions", keys: Self.keys) == nil)
        #expect(FactRouting.accept("", keys: Self.keys) == nil)
        #expect(FactRouting.accept("   ", keys: Self.keys) == nil)
        // With no keys offered, nothing can be accepted.
        #expect(FactRouting.accept("weight", keys: []) == nil)
    }

    /// **THE ONE THAT MATTERS: A SENTENCE IS NOT A KEY.**
    ///
    /// If the model answers the question instead of routing it, its reply
    /// contains a key somewhere inside prose. Fishing that key out would
    /// reward exactly the behaviour the instructions forbid — the reader
    /// would be shown a fact chosen by a model that had already decided
    /// what the answer was, which is a different and much worse thing
    /// from a model choosing between facts whose values it has not seen.
    @Test("a reply containing a key is not a reply of that key")
    func proseIsRefused() {
        let replies = [
            "The resolution is 2.20 angstroms.",
            "resolution: 2.20 A",
            "I think the answer is weight",
            "The method entry covers this question.",
            "weight — about 42 kDa",
            "Use 'authors' for this.",
            "dfg is the right entry",
        ]
        for reply in replies {
            #expect(FactRouting.accept(reply, keys: Self.keys) == nil,
                    "a sentence was taken for a key: '\(reply)'")
        }
    }

    /// A model that repeats the list, or offers two, has not chosen.
    @Test("more than one key is not a choice")
    func severalKeys() {
        #expect(FactRouting.accept("weight, resolution", keys: Self.keys) == nil)
        #expect(FactRouting.accept("method or authors", keys: Self.keys) == nil)
        #expect(FactRouting.accept(Self.keys.joined(separator: " "),
                                   keys: Self.keys) == nil)
    }
}
