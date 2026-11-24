import Testing
import Foundation
@testable import GAWPStyle

/// **A GUARD THAT COULD NOT FAIL, AND THE FLAG THAT SHOULD HAVE REACHED IT.**
///
/// `ExportError.dpiBelowPreset` exists, carries a good message, and was
/// unreachable from every shipping path: no caller of `Exporter.plan` ever
/// passed a `dpi`, so `request.dpi ?? preset.minimumDPI` always equalled the
/// minimum and `guard dpi >= minimum` was always true.
///
/// The other end of the same defect: `--dpi` was declared in `knownFlags`
/// and `valueFlags`, so the argument and its value were stripped from the
/// command line and nothing read them. `gawp-cli run … --dpi 72` wrote 300
/// dpi and reported 300 dpi, having been asked for 72. **AN UNKNOWN FLAG IS
/// REFUSED** by the usage check — being on the list is exactly what made
/// this one silent.
///
/// Wiring the flag is what makes the guard able to fail, which is the only
/// thing that makes it a guard. Both ends verified through the binary:
///
///     --dpi 72  → "72 dpi is below Nature single column's minimum of
///                  300 dpi.", exit 1, NO FILE WRITTEN
///     --dpi 600 → 2102x1576 at 600 dpi, twice the 300 dpi dimensions
///
/// 600 is the point of the flag: §8 asks for 600 dpi for line art, and
/// before this there was no way to ask for it.
@Suite("the dpi floor refuses and the flag reaches it")
struct DPIFloorTests {

    @Test("below a preset's floor is refused by name")
    func belowFloorRefused() {
        #expect(throws: ExportError.self) {
            _ = try Exporter.plan(ExportRequest(
                preset: .natureSingle,
                composedWidthMillimetres: 89,
                dpi: 72,
                contents: [.cartoon]))
        }
    }

    /// The message must name the number, the floor AND the preset, because
    /// a user who asked for 72 needs to know what to ask for instead.
    @Test("the refusal names the request, the floor and the journal")
    func refusalIsSpecific() {
        let e = ExportError.dpiBelowPreset(requested: 72, minimum: 300,
                                           preset: "Nature single column")
        let text = e.description
        #expect(text.contains("72"), "the refusal does not name what was asked: \(text)")
        #expect(text.contains("300"), "the refusal does not name the floor: \(text)")
        #expect(text.contains("Nature"), "the refusal does not name the preset: \(text)")
    }

    @Test("at the floor is allowed")
    func atFloorAllowed() throws {
        let plan = try Exporter.plan(ExportRequest(
            preset: .natureSingle, composedWidthMillimetres: 89,
            dpi: 300, contents: [.cartoon]))
        #expect(plan.dpi == 300)
    }

    /// **ABOVE THE FLOOR IS THE POINT.** A test that only checked the
    /// refusal would pass on an implementation that rejected every dpi.
    @Test("above the floor is honoured, not clamped")
    func aboveFloorHonoured() throws {
        let plan = try Exporter.plan(ExportRequest(
            preset: .natureSingle, composedWidthMillimetres: 89,
            dpi: 600, contents: [.cartoon]))
        #expect(plan.dpi == 600,
                "600 dpi was clamped to \(plan.dpi); §8 asks for 600 for line art")
    }

    @Test("no dpi given falls back to the preset's own floor")
    func defaultIsTheFloor() throws {
        for preset in JournalPreset.allCases {
            let plan = try Exporter.plan(ExportRequest(
                preset: preset,
                composedWidthMillimetres: preset.widthMillimetres,
                contents: [.cartoon]))
            #expect(plan.dpi == preset.minimumDPI,
                    "\(preset) defaulted to \(plan.dpi), not its floor of \(preset.minimumDPI)")
        }
    }

    /// Every preset's floor must be refusable, not just Nature's — the same
    /// gap the journal widths had, where only the exercised preset was safe.
    @Test("every preset refuses one dpi below its own floor")
    func everyPresetHasALiveFloor() {
        var unguarded: [String] = []
        for preset in JournalPreset.allCases {
            let below = preset.minimumDPI - 1
            do {
                _ = try Exporter.plan(ExportRequest(
                    preset: preset,
                    composedWidthMillimetres: preset.widthMillimetres,
                    dpi: below, contents: [.cartoon]))
                unguarded.append("\(preset) accepted \(below) dpi")
            } catch { continue }
        }
        #expect(unguarded.isEmpty, "presets with no live dpi floor: \(unguarded)")
    }
}

/// The flag must be READ, which is a source assertion because `main.swift`
/// is an executable no test bundle can import.
@Suite("the dpi flag is wired to the export request")
struct DPIFlagWiringTests {

    static func code(_ path: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(path)
        return try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    @Test("both export paths read --dpi")
    func bothPathsReadIt() throws {
        for file in ["Sources/gawp-cli/main.swift",
                     "Sources/gawp-cli/ExecuteScript.swift"] {
            let src = try Self.code(file)
            guard src.contains("ExportRequest(") else { continue }
            #expect(src.contains("flagValue(\"--dpi\")"),
                    "\(file) builds an ExportRequest without reading --dpi, so the flag is silent there")
        }
    }
}


/// **A FLAG MAY NOT CHANGE A FIGURE WITHOUT CHANGING ITS SCRIPT.**
///
/// `--ground` was read by `gawp-cli render` and ignored by `run`, the same
/// per-command gap `--dpi` had. Honouring it on `run` worked — the pixels
/// went from 75% white to 75% rgb(13,13,13) — and then `regenerate` on that
/// figure produced a WHITE one.
///
/// `FigureProvenance` carries the script, the stamp, the application and the
/// date. Not the ground. So a flag that changes the figure and not the
/// script breaks §3's promise that a reviewer can reproduce a figure from
/// the figure, and breaks it in the worst way available: the regeneration
/// succeeds and silently differs.
///
/// The grammar cannot express it either — `colour the background black`
/// parses and resolves to nothing, `the background` being no selection — so
/// there is no spelling that keeps the figure reproducible. `run` refuses
/// it; `render`, which makes no reproducibility claim, still takes it.
@Suite("a figure's appearance comes from its script")
struct GroundReproducibilityTests {

    static func code(_ path: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(path)
        return try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    /// Provenance must carry everything that decides what the figure looks
    /// like, or a flag outside it can change the picture unrecorded. Stated
    /// as a list so that ADDING a field to the figure's appearance without
    /// adding it here fails.
    @Test("provenance carries the script, not the appearance")
    func provenanceIsTheScript() throws {
        let src = try Self.code("Sources/GAWPStyle/FigureProvenance.swift")
        #expect(src.contains("public let script: String"),
                "provenance no longer carries the script, which is what makes a figure reproducible")
        #expect(!src.contains("background") && !src.contains("ground"),
                "provenance has gained a ground: if the figure's appearance is recorded, `run` may honour --ground again")
    }

    /// The refusal must be wired, since a silent acceptance is how this
    /// started.
    @Test("run refuses --ground rather than ignoring it")
    func runRefusesGround() throws {
        let src = try Self.code("Sources/gawp-cli/main.swift")
        #expect(src.contains("flagValue(\"--ground\") != nil"),
                "`run` no longer refuses --ground, so it is silently ignored again")
        #expect(src.contains("figure.background = \"white\""),
                "`run` no longer composes on white, which is what §7 asks for")
    }
}
