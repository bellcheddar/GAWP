import Testing
import Foundation

@Suite("The CLI's help must list what the CLI does")
struct CLIUsageTests {

    /// **Fourteen commands existed and were not in the help**, including
    /// `density`, `honesty`, `omit`, `rama` and `render` — the entry points
    /// to most of Phase 4.
    ///
    /// That is the same class of failure as a status line written from types:
    /// the program and its description disagreed, and the description was the
    /// only thing a user could see. Someone looking for the model-honesty
    /// flags would have concluded they were not built — which is exactly what
    /// I concluded about several features today, from the same kind of
    /// evidence.
    ///
    /// Scanned from the SOURCE rather than by running the binary, so the test
    /// works in a checkout that has not been built.
    @Test("every dispatched command appears in the usage text")
    func everyCommandIsDocumented() throws {
        let source = try CLIUsageTests.main()

        // The dispatch arms: `    case "name":` at one indent level inside
        // the switch.
        var dispatched: Set<String> = []
        for line in source.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("    case \""), t.hasSuffix(":") else {
                continue
            }
            // `case "a", "b":` — several spellings of one command.
            for part in t.dropFirst(5).dropLast().components(separatedBy: ",") {
                let name = part.trimmingCharacters(
                    in: CharacterSet(charactersIn: " \""))
                if !name.isEmpty, name.first!.isLetter || name.hasPrefix("-") {
                    dispatched.insert(name)
                }
            }
        }
        #expect(dispatched.count > 30,
                "only \(dispatched.count) commands found — the scan is wrong")

        // The usage block is everything the help prints at two spaces.
        let usage = source.components(separatedBy: "\n")
            .filter { $0.hasPrefix("      ") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .compactMap { $0.components(separatedBy: " ").first }

        let documented = Set(usage)
        let missing = dispatched.subtracting(documented).sorted()
        let why = "undocumented commands: \(missing.joined(separator: ", "))"
        #expect(missing.isEmpty, "\(why)")
    }

    static func main() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(
            contentsOf: root.appendingPathComponent("Sources/gawp-cli/main.swift"),
            encoding: .utf8)
    }
}
