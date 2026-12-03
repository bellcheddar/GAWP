import Foundation

/// **ONE QUESTION AND ITS ANSWER, WITH WHOEVER SAID IT.**
///
/// Marc's first margin tab. `StructureFacts.Fact` carries a `Source` and
/// this carries it through to the panel, because an answer that reaches a
/// reader without its source is the thing that whole file exists to
/// prevent: a panel which cannot say where an answer came from will one
/// day answer from nowhere, fluently, and be believed.
public struct ChatExchange: Sendable, Equatable, Identifiable {
    public let id: Int
    /// What was typed, as it was typed.
    public let asked: String
    /// What came back. For a refusal this is the refusal, in full, because
    /// a question that vanished would read as the panel ignoring it.
    public let answer: String
    /// `the deposited header`, `UniProt P07550`. Nil for a refusal and for
    /// a statement that was run rather than answered.
    public let source: String?

    public init(id: Int, asked: String, answer: String, source: String?) {
        self.id = id
        self.asked = asked
        self.answer = answer
        self.source = source
    }
}
