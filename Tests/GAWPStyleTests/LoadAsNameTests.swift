import Testing
import Foundation
@testable import GAWPStyle
import GAWPGrammar

/// **`load <file> as <name>` never worked in the app.**
///
/// The handler sliced the rendered line instead of reading the parsed
/// statement:
///
/// ```swift
/// let accession = line.dropFirst(5)
///     .trimmingCharacters(in: .whitespaces)
///     .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
/// ```
///
/// That works for `load 1ubq` and for `load "/path/x.cif"`. It fails for
/// `load "/path/x.cif" as the mutant`, because the trailing quote is no
/// longer at the end of the string, so the "accession" came out as
///
///     /path/x.cif" as the mutant
///
/// quote and all. The file was not found, no name was bound, and a later
/// `align the mutant to wild type` answered "the mutant was never loaded".
/// `gawp-cli` runs the identical script correctly -- it reads the parsed
/// statement -- so multi-structure work by file path worked in one binary
/// and not the other.
///
/// Found by chasing an unfilled seam: `Alignment.align` takes `mobileName:`
/// and `referenceName:` that no caller supplied, and testing whether a
/// user-given name survived to the alignment report led here instead.
@Suite("a load can name its structure")
struct LoadAsNameTests {

    static func parse(_ s: String) throws -> Statement { try Canon.parse(s) }

    /// The parser separates the two, which is why asking it is both shorter
    /// and right.
    @Test("the path and the name are separate in the parse")
    func pathAndNameAreSeparate() throws {
        let st = try Self.parse("load \"/tmp/x.cif\" as the mutant")
        #expect(st.verb == .load, "verb: \(st.verb)")
        let object = (st.object?.text ?? "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        #expect(object == "/tmp/x.cif", "object: \(object)")
        let name = st.modifiers.first { $0.kind == .asName }?.operands.first
        #expect(name == "the mutant", "name: \(String(describing: name))")
    }

    /// **The slicing that was there, shown failing.** Kept as a test so the
    /// shortcut cannot come back looking harmless.
    @Test("slicing the rendered line gets it wrong")
    func slicingIsWrong() throws {
        let line = try Self.parse("load \"/tmp/x.cif\" as the mutant").render()
        let sliced = line.dropFirst(5)
            .trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        #expect(sliced != "/tmp/x.cif",
                "slicing now yields the path, so this test has lost its point")
        #expect(sliced.contains("as the mutant"),
                "the slice was \(sliced)")
    }

    /// The app must read the parse, asserted by source because `GAWPApp` is
    /// an executable target no test bundle can import.
    @Test("the app parses its load lines")
    func appParses() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let src = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/GAWPApp/GAWPApp.swift"), encoding: .utf8)
        // **COMMENTS ARE DOCUMENTATION, NOT CODE.** The fix's own comment
        // quotes the slicing it replaced, because showing the bad line is
        // how the next reader understands it -- and a naive `contains`
        // flagged that comment as the defect. The same false positive
        // `StaleClaimsTests` hit, for the same reason, two hours earlier.
        let code = src.components(separatedBy: "\n").filter {
            let t = $0.trimmingCharacters(in: .whitespaces)
            return !t.hasPrefix("//") && !t.hasPrefix("///")
        }.joined(separator: "\n")
        #expect(!code.contains("line.dropFirst(5)"),
                "the app is slicing its load lines again")
        #expect(src.contains("st.verb == .load"),
                "the app no longer parses its load lines")
        #expect(src.contains("kind == .asName"),
                "the app no longer reads the name a load gives")
    }
}
