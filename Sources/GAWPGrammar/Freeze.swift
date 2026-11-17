/// GRAMMAR.md §6 — vague terms resolve once; the resolution is written into the
/// script with a version stamp, and the stamp is part of the format.
public struct FreezeBinding: Equatable, Sendable {
    public var subject: String?
    public var resolution: String
    public var stamp: String?
    /// Text exactly as read from file, preserved so round-trip is byte-identical.
    var raw: String?

    public init(subject: String?, resolution: String, stamp: String?) {
        self.subject = subject
        self.resolution = resolution
        self.stamp = stamp
        self.raw = nil
    }

    init(raw: String) {
        self.raw = raw
        // "subject = resolution [stamp]" | "resolution [stamp]" | "resolution"
        var body = raw
        var stamp: String?
        if body.hasSuffix("]"), let open = body.lastIndex(of: "[") {
            stamp = String(body[body.index(after: open)..<body.index(before: body.endIndex)])
            body = String(body[body.startIndex..<open]).trimmed
        }
        if let eq = body.firstIndex(of: "="),
           !body[body.startIndex..<eq].contains("·") {
            self.subject = String(body[body.startIndex..<eq]).trimmed
            self.resolution = String(body[body.index(after: eq)...]).trimmed
        } else {
            self.subject = nil
            self.resolution = body
        }
        self.stamp = stamp
    }

    public func render() -> String {
        if let raw { return "   -> " + raw }
        var s = ""
        if let subject { s += "\(subject) = " }
        s += resolution
        if let stamp { s += " [\(stamp)]" }
        return "   -> " + s
    }
}

/// GRAMMAR.md §6 — the vague terms needing a resolver, plus every superlative.
public enum VagueTerm {
    static let terms: Set<String> = [
        "the binding site", "the pocket", "the interface", "the catalytic triad",
        "the hinge", "the oxyanion hole", "the hrd motif", "the dfg motif",
        "the active site", "the nucleophile elbow", "the activation loop",
        "the gatekeeper", "the selectivity filter", "the membrane",
    ]
    static let superlatives: [String] = [
        "the best", "the worst", "the top", "the first", "the last",
    ]

    public static func isVague(_ phrase: String) -> Bool {
        let p = phrase.lowercased().trimmed
        if terms.contains(p) { return true }
        return superlatives.contains { p.hasPrefix($0) }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespaces) }
}
