import Testing
import Foundation
@testable import GAWPData

/// **AN MTZ HANDED TO `gawp-cli map` ANSWERED `No "MAP " stamp at word 53`.**
///
/// GAWP advertises MTZ and reads it correctly: on four real `data.mtz` files
/// from crystallographic datasets, `gawp-cli mtz` reported the right cell,
/// the right columns (`H K L FREE FP SIGFP`) and the right transform,
/// including monoclinic and hexagonal cells. The capability was never in
/// doubt.
///
/// What was wrong is what happened when a user reached for the wrong one of
/// two commands. MTZ holds the structure factors a crystallographer calls
/// map data, so `map` is the natural thing to type, and the answer was a
/// byte-offset complaint naming neither the format supplied nor the command
/// that would have worked.
///
/// **A WRONG FORMAT IS NOT A PARSE FAILURE TO REPORT AT THE BYTE THAT
/// NOTICED IT.** The stamp in the first four bytes says exactly which format
/// this is, so GAWP can answer the question instead of describing where it
/// gave up.
@Suite("telling MTZ from a map grid")
struct MTZMisroutingTests {

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// The four bytes the redirect reads. If MTZ ever stopped starting with
    /// this stamp, the redirect would silently stop firing and the cryptic
    /// message would come back, so the premise is asserted rather than
    /// assumed.
    @Test("an MTZ begins with the MTZ stamp")
    func mtzStamp() throws {
        let url = Self.root.appendingPathComponent("fixtures/maps/synthetic.mtz")
        let head = try FileHandle(forReadingFrom: url)
        defer { try? head.close() }
        let magic = try #require(try head.read(upToCount: 4))
        #expect(String(decoding: magic, as: UTF8.self) == "MTZ ",
                "the fixture no longer carries the stamp the redirect reads")
    }

    @Test("a CCP4 map does not begin with it")
    func ccp4IsNotMTZ() throws {
        let url = Self.root.appendingPathComponent("fixtures/maps/1crn_calc.ccp4")
        let head = try FileHandle(forReadingFrom: url)
        defer { try? head.close() }
        let magic = try #require(try head.read(upToCount: 4))
        #expect(String(decoding: magic, as: UTF8.self) != "MTZ ",
                "a CCP4 map would be redirected to the mtz command")
    }

    /// The MTZ reader reads the fixture, which is what makes the redirect
    /// worth sending someone to.
    @Test("the mtz reader reads an MTZ")
    func mtzReads() throws {
        let f = try MTZReader().read(contentsOf:
            Self.root.appendingPathComponent("fixtures/maps/synthetic.mtz"))
        #expect(!f.columns.isEmpty, "no columns were read")
    }

    /// The map reader refuses it — correctly. The redirect exists because
    /// the refusal, while right, said nothing useful.
    @Test("the map reader refuses an MTZ")
    func mapRefusesMTZ() {
        #expect(throws: (any Error).self) {
            _ = try MapReader().read(contentsOf:
                Self.root.appendingPathComponent("fixtures/maps/synthetic.mtz"))
        }
    }

    /// **THE REDIRECT IS WIRED INTO THE COMMAND**, not merely possible.
    /// A source assertion, because `main.swift` is an executable target no
    /// test bundle can import.
    @Test("the map command checks the stamp before parsing")
    func redirectIsWired() throws {
        let src = try String(
            contentsOf: Self.root.appendingPathComponent(
                "Sources/gawp-cli/main.swift"), encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        #expect(src.contains("== \"MTZ \""),
                "the map command no longer recognises an MTZ, so it will answer with a byte offset again")
        #expect(src.contains("gawp-cli mtz"),
                "the redirect no longer names the command that works")
    }
}
