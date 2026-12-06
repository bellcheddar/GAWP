import Testing
@testable import GAWPStyle

/// **GAWP WROTE A PNG UNDER AN `.svg` NAME.**
///
/// `export as svg` was refused by name, correctly and with a good message.
/// `--out figure.svg` — the same request, in the spelling a user is likelier
/// to type at a shell — was not, and produced a raster file with a vector
/// extension: one Illustrator will not open, and that a journal asking for
/// vector would reject after acceptance.
///
/// The cause is this codebase's recurring one: the rule lived at ONE call
/// site rather than in a type, so the second call site could not inherit it.
/// The fix is not a second check — it is moving the one check to where the
/// format is settled, after both spellings have resolved into it.
@Suite("writable figure formats")
struct FigureFormatTests {

    @Test("the formats with writers are not refused")
    func writableNotRefused() {
        for f in ["png", "pdf", "svg", "tiff", "PNG", "Tiff", "SVG"] {
            #expect(FigureFormat.refusal(for: f) == nil,
                    "\(f) has a writer and was refused")
        }
    }

    /// **THIS TEST ASSERTED THE REFUSAL, AND IT WAS RIGHT TO FAIL.**
    ///
    /// `svg is refused by name, in either case` guarded the gap between
    /// what the grammar accepts and what the exporter can write, for as
    /// long as that gap held SVG. Task 4b.6 closed it, and the test fired
    /// on the next run — which is what a guard is for, and the reason it
    /// is rewritten here rather than deleted: the behaviour it protects
    /// is that a format in `requestable` with no writer must say so, and
    /// that is now about whatever format comes next.
    @Test("svg is written, in either case")
    func svgIsWritten() {
        for f in ["svg", "SVG", "Svg"] {
            #expect(FigureFormat.refusal(for: f) == nil,
                    "\(f) is written now and was refused: \(FigureFormat.refusal(for: f) ?? "")")
            #expect(FigureFormat.named(f) == .svg,
                    "\(f) does not name the svg format")
            #expect(FigureFormat.isVector(f), "\(f) is not treated as vector")
        }
    }

    /// **AND A FORMAT WITH NO WRITER IS STILL REFUSED BY NAME**, which is
    /// the rule the test above used to carry. Asserted on a format that
    /// does not exist rather than on one that does, so closing the next gap
    /// cannot quietly take this guard with it.
    @Test("a requestable format with no writer is refused")
    func unwritableIsRefused() throws {
        // A grammar that accepts `eps` and an exporter that cannot write
        // one: the state every format in this file has passed through, and
        // the state `svg` was in until today.
        let why = try #require(
            FigureFormat.refusal(for: "eps", in: ["png", "pdf", "svg",
                                                  "tiff", "eps"]),
            "a format the grammar accepts and nothing writes was not refused")
        #expect(why.contains("cannot write"), "the refusal is unclear: \(why)")
        #expect(FigureFormat.refusal(for: "eps") == nil,
                "a format this grammar does not accept is not this function's to refuse")
    }

    /// **EVERY REQUESTABLE FORMAT EITHER WRITES OR REFUSES.** A format the
    /// grammar accepts and the exporter cannot write, with nothing to say
    /// about it, is how the silent PNG happened in the first place.
    @Test("no requestable format is silently unwritable")
    func noSilentGap() {
        var silent: [String] = []
        for f in FigureFormat.requestable
        where FigureFormat.named(f) == nil && FigureFormat.refusal(for: f) == nil {
            silent.append(f)
        }
        #expect(silent.isEmpty,
                "accepted by the grammar, no writer, and no refusal: \(silent)")
    }

    /// The parser's list and the writer's list are allowed to differ — that
    /// gap is what gets refused — but every writable format must be
    /// requestable, or it could never be asked for at all.
    @Test("every writable format can be asked for")
    func writableIsRequestable() {
        for f in FigureFormat.allCases {
            #expect(FigureFormat.requestable.contains(f.rawValue),
                    "\(f.rawValue) can be written and cannot be requested")
        }
    }

    @Test("an unknown extension is not treated as a format question")
    func unknownExtension() {
        // `--out notes.txt` is not a format refusal; the export path has its
        // own handling for a name it does not recognise.
        #expect(FigureFormat.refusal(for: "txt") == nil)
        #expect(FigureFormat.refusal(for: "") == nil)
    }
}

/// The CLI must carry the refusal on BOTH spellings, which is a source
/// assertion because `ExecuteScript` is not importable from a test bundle.
@Suite("the exporter consults the one rule")
struct ExporterRefusalWiringTests {

    static func source(_ path: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(path)
        return try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    @Test("the refusal is keyed on the settled format, not one spelling")
    func keyedOnEffectiveFormat() throws {
        let s = try Self.source("Sources/gawp-cli/ExecuteScript.swift")
        #expect(s.contains("FigureFormat.refusal(for: effectiveFormat)"),
                "the exporter no longer refuses on the settled format, so one spelling can slip past again")
    }

    @Test("the old single-spelling refusal is gone")
    func noStaleSpellingCheck() throws {
        let s = try Self.source("Sources/gawp-cli/ExecuteScript.swift")
        #expect(!s.contains("if asked == \"svg\""),
                "the per-spelling svg check is back, which is what let --out fig.svg through")
    }
}

import Foundation
