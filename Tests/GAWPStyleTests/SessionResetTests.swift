import Testing
import Foundation

/// **A RESET THAT CLEARS SOME OF THE SESSION IS THIS PROJECT'S NAMED
/// DEFECT CLASS.**
///
/// Marc, 2026-12-08: *"Add a 'reset' link to the left of the 'help' link
/// which resets to the initial splash screen to start a fresh session."*
/// The splash shows when `structure` is nil, so one assignment puts the
/// doors back — and the "fresh" session behind them would still hold the
/// old script, the old selections, the old measurements, the old fetched
/// panels, the old chat log and the old undo stack. It would look right
/// and be wrong, which is the hardest kind to notice.
///
/// `ShellView.resetSession` therefore assigns **every** `@State` the view
/// declares. This counts them, so the day someone adds state to that view
/// without deciding what a reset does to it, they are told. That is the
/// defect this guards; no assertion here is about the behaviour of any
/// particular field, because the fields will change and the rule will not.
///
/// `GAWPApp` is an executable target no test bundle can import, so this
/// reads the source — see `SourceAssertionReachTests` for why that is the
/// shape of every assertion about this target, and for the canary that
/// fires when the target gains a file none of them read.
@Suite("a fresh session clears everything the shell holds")
struct SessionResetTests {

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    static func source() throws -> [String] {
        let url = root.appendingPathComponent("Sources/GAWPApp/GAWPApp.swift")
        return try String(contentsOf: url, encoding: .utf8)
            .components(separatedBy: "\n")
    }

    /// `ShellView`'s own declarations: from `struct ShellView` to the next
    /// type declared at the top level of the file.
    static func shellViewLines(_ lines: [String]) throws -> [String] {
        guard let start = lines.firstIndex(where: {
            $0.hasPrefix("struct ShellView")
        }) else {
            throw Failure.notFound("struct ShellView")
        }
        let after = lines[(start + 1)...]
        let end = after.firstIndex(where: {
            $0.hasPrefix("struct ") || $0.hasPrefix("final class ")
                || $0.hasPrefix("private struct ")
        }) ?? lines.endIndex
        return Array(lines[start..<end])
    }

    enum Failure: Error { case notFound(String) }

    static func declaredState(_ lines: [String]) -> [String] {
        lines.compactMap { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("@State ") else { return nil }
            // `@State private var name: Type = value` → `name`
            guard let varRange = t.range(of: "var ") else { return nil }
            let rest = t[varRange.upperBound...]
            let name = rest.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
            return name.isEmpty ? nil : String(name)
        }
    }

    /// **EVERY FIELD, AND THE LIST IS READ RATHER THAN REMEMBERED.**
    @Test("resetSession assigns every @State the shell declares")
    func everyFieldIsReset() throws {
        let lines = try Self.source()
        let shell = try Self.shellViewLines(lines)
        let declared = Self.declaredState(shell)
        #expect(declared.count > 60,
                "found only \(declared.count) @State fields in ShellView, so this test is reading the wrong range and would pass whatever resetSession does")

        guard let start = shell.firstIndex(where: {
            $0.contains("func resetSession()")
        }) else {
            throw Self.Failure.notFound("func resetSession()")
        }
        // To the function's closing brace at its own indentation.
        let after = shell[(start + 1)...]
        let end = after.firstIndex(where: { $0 == "    }" }) ?? shell.endIndex
        let body = shell[(start + 1)..<end].joined(separator: "\n")

        // **`+=` IS AN ASSIGNMENT, added 2026-12-18.** This read only `= `
        // and `?.`, and reported `densityGeneration` — a monotonic counter
        // the detached RSCC task compares itself against before applying —
        // as unreset when `resetSession` does assign it, by incrementing.
        // Writing `densityGeneration = densityGeneration + 1` to satisfy the
        // string match would have been changing the SPELLING to pass a test
        // that reads source text, and zeroing it would be wrong: a task from
        // generation 0 of the old session would then match the new one.
        // Recognising the operator is the honest fix.
        let missing = declared.filter { name in
            !body.contains("\n        \(name) = ")
                && !body.contains("\n        \(name) += ")
                && !body.contains("\n        \(name)?.")
        }
        #expect(missing.isEmpty,
                "resetSession does not clear \(missing.count) of ShellView's \(declared.count) fields: \(missing.sorted().joined(separator: ", ")) — a fresh session would inherit them from the old one")
    }

    /// **AND SOMETHING CALLS IT.** The reset existing and the link calling
    /// it are two facts; this project's commonest defect is the first
    /// without the second.
    @Test("the canvas reset link calls it")
    func theLinkIsWired() throws {
        let lines = try Self.source()
        let src = lines.joined(separator: "\n")
        #expect(src.contains("onResetSession: { resetSession() }"),
                "nothing passes resetSession to the canvas, so the reset link cannot reach it")
        #expect(src.contains("Button(action: onResetSession)"),
                "the reset link does not call onResetSession")
        #expect(src.contains("Text(\"reset\")"),
                "there is no reset link on the canvas")
    }

    /// **LEFT OF `help`, AND IN ITS ROW.** Marc asked for the position,
    /// and the row is what makes the two words share a baseline at any
    /// type scale — the same reason `help` shares the help page's
    /// container rather than carrying a padding of its own.
    @Test("reset is left of help in the same baseline row")
    func leftOfHelp() throws {
        let lines = try Self.source()
        let src = lines.joined(separator: "\n")
        guard let row = src.range(of: "private var canvasHelpLink: some View") else {
            throw Self.Failure.notFound("canvasHelpLink")
        }
        let tail = src[row.upperBound...]
        guard let reset = tail.range(of: "Text(\"reset\")"),
              let help = tail.range(of: "Text(\"help\")") else {
            throw Self.Failure.notFound("both links in canvasHelpLink")
        }
        #expect(reset.lowerBound < help.lowerBound,
                "reset is drawn after help, so it sits to its right")
        // One HStack, so one baseline: the row must not have been split.
        let between = tail[reset.upperBound..<help.lowerBound]
        #expect(!between.contains("HStack") && !between.contains("VStack"),
                "a container was opened between reset and help, so they no longer share the baseline the row gives them")
    }
}
