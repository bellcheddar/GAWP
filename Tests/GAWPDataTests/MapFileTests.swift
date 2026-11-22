import Testing
import Foundation
@testable import GAWPData

/// **Opening a map, which the app could not do at all.**
///
/// `SceneRenderer.build` has taken a `map:` parameter since Phase 4 and the
/// app passed nil, so the rail's `map` tool emitted `show the map` with
/// nothing to show and the whole crystallographic half of the language was
/// inert in the binary people install. The readers existed; the function that
/// chose between them lived inside `gawp-cli` and nowhere else.
@Suite("opening a density map")
struct MapFileTests {

    nonisolated static func fixture(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/maps/\(name)")
    }

    @Test("a CCP4 map opens and reports its grid")
    func ccp4() throws {
        let (map, note) = try MapFile.read(
            contentsOf: Self.fixture("1crn_calc.ccp4"))
        #expect(map.samples.count > 0, "the map has no samples")
        #expect(map.samples.count == map.columns * map.rows * map.sections,
                "\(map.samples.count) samples for a \(map.columns)×\(map.rows)×\(map.sections) grid")
        #expect(note.contains("grid"), "note: \(note)")
    }

    /// **AN MTZ IS NOT A MAP.** It is structure factors, and turning it into
    /// one involves a column pairing and an FFT on a grid somebody chose. The
    /// note is not decoration: a density figure whose provenance is "it
    /// appeared" is the kind this project exists to refuse.
    @Test("an MTZ becomes a map, and says how")
    func mtz() throws {
        let (map, note) = try MapFile.read(contentsOf: Self.fixture("synthetic.mtz"))
        #expect(map.samples.count > 0, "the transform produced no samples")
        #expect(note.contains("FFT"), "the note does not say an FFT happened: \(note)")
        #expect(note.contains("reflections"),
                "the note does not say how many reflections: \(note)")
        #expect(note.contains("frozen"),
                "the note does not mark the transform frozen: \(note)")
    }

    @Test("which extensions it claims to read")
    func extensions() {
        for ext in ["ccp4", "map", "mrc", "mtz"] {
            #expect(MapFile.canRead(URL(fileURLWithPath: "/x/y.\(ext)")),
                    "\(ext) is not claimed")
        }
        // AND NOT A STRUCTURE. `open` dispatches on this, so a .cif matching
        // here would be read as a map and fail confusingly.
        for ext in ["cif", "bcif", "gawp", "png"] {
            #expect(!MapFile.canRead(URL(fileURLWithPath: "/x/y.\(ext)")),
                    "\(ext) was claimed as a map")
        }
    }

    /// A file that is not a map must throw rather than return an empty one:
    /// an empty map contours to nothing and looks like a map with no density.
    @Test("a structure file is refused as a map")
    func refusesAStructure() {
        let cif = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        #expect((try? MapFile.read(contentsOf: cif)) == nil,
                "an mmCIF was read as a map")
    }
}

/// **Sharpening happens during the FFT, not afterwards.**
///
/// `sharpen the map by −50 Å²` was ignored by the app: it opened every map at
/// 0 and said nothing. Honouring it means transforming the reflections again,
/// which is why it needs the file the map came from — and why a CCP4, which
/// carries no reflections, cannot be sharpened at all.
@Suite("sharpening a map")
struct MapSharpeningTests {
    @Test("a sharpened transform differs from an unsharpened one")
    func sharpeningChangesTheMap() throws {
        let url = MapFileTests.fixture("synthetic.mtz")
        let plain = try MapFile.read(contentsOf: url)
        let sharp = try MapFile.read(contentsOf: url, sharpenB: -50)
        #expect(plain.map.samples.count == sharp.map.samples.count,
                "the grid changed as well as the sharpening")
        #expect(plain.map.samples != sharp.map.samples,
                "sharpening by -50 Å² produced an identical map")
        #expect(sharp.note.contains("sharpened"),
                "the note does not record that it was sharpened: \(sharp.note)")
        #expect(!plain.note.contains("sharpened"),
                "an unsharpened map claims to be sharpened: \(plain.note)")
    }

    /// NEGATIVE CONTROL: zero is not sharpening, and must not be announced
    /// as if it were.
    @Test("zero sharpening is not reported as sharpening")
    func zeroIsNotSharpening() throws {
        let note = try MapFile.read(contentsOf: MapFileTests.fixture("synthetic.mtz"),
                                    sharpenB: 0).note
        #expect(!note.contains("sharpened"), "note: \(note)")
    }
}
