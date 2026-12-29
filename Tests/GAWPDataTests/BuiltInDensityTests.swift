import Testing
import Foundation
@testable import GAWPData

/// **THE BUILT-IN EXAMPLES' DEPOSITED MAPS — 2026-12-29.**
///
/// Marc, 2026-12-29: *"Keep the built-in examples with the electron density
/// data so they load faster."* All six ship their 2mFo-DFc map in
/// `fixtures/maps/deposited`, and the app reads them before it builds a
/// network policy, so Density on a built-in costs nothing and works with
/// the network off.
///
/// **THE 2mFo-DFc MAP ONLY, and the reason is measured rather than tidy.**
/// The difference maps shipped too at first — twelve files, 26.9 MB — and
/// the interaction stage on 1ATP went from 137 s to 175 s against a 180 s
/// hang detector, which the gate then tripped under load. With both maps
/// local the density check reliably built six isosurface fields where a
/// flaky fetch had let it build two. Shipping the main map alone put that
/// stage at **130 s** — under the original baseline, because `show` is now
/// instant from disk while the switch still fetches as it always did — and
/// halved the payload to 13.5 MB. `show the difference density` is
/// unchanged and still downloads.
///
/// **WHY A TEST AND NOT A GLANCE AT THE DIRECTORY.** `cp` proves a file
/// arrived, not that it is the right map. A truncated download, an HTML
/// error page saved under a `.ccp4` name, or the difference map delivered
/// under the 2mFo-DFc name would all leave six files of plausible size in
/// place. The last is not hypothetical: `Connectors.pdbeMaps` carries a
/// comment about exactly that happening through a shared cache key, where
/// 1ATP showed *"mFo-DFc map for 1ATP from PDBe · σ 0.249"* over 2mFo-DFc
/// data.
///
/// **AND `looksLikeDifferenceMap` CANNOT BE THE CONTROL FOR THAT.** It was
/// the obvious candidate and it answers `true` for every map here,
/// difference or not: a PDBe 2mFo-DFc map is also mean-zero with excursions
/// both ways, so `meanNearZero && bothSigns` does not separate them. A test
/// built on it would have passed whatever was in the directory. What does
/// separate them is σ — every main map's is 1.9× to 3.0× its difference
/// map's — so σ is what is pinned below.
@Suite("The built-in examples ship their electron density")
struct BuiltInDensityTests {

    /// **EVERY front-page example, which is the point of the list.**
    ///
    /// This has to stay in step with `SplashDoors.featuredStructures`: a
    /// button on the opening screen whose Density goes to the network is
    /// the thing the swap of 2026-12-29 was for. `onlyTheBuiltIns` below
    /// fails if this list and the shipped directory disagree.
    ///
    /// The σ beside each is that entry's own 2mFo-DFc σ, read from the
    /// committed bytes. It is the provenance check: the difference map of
    /// the same entry has a σ between a half and two fifths of it, so a
    /// swapped file fails here by a wide margin rather than by a rounding.
    static let withMaps: [(id: String, sigma: Float)] = [
        ("1atp", 0.2489), ("1bl8", 0.1035), ("1bna", 0.2309),
        ("4amj", 0.1681), ("5dk3", 0.1795), ("7rpz", 0.3357),
    ]

    static func deposited(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/maps/deposited/\(name).ccp4")
    }

    @Test("every built-in that claims a map ships one that parses",
          arguments: withMaps)
    func parses(_ entry: (id: String, sigma: Float)) throws {
        let data = try Data(contentsOf: Self.deposited(entry.id))
        let map = try MapReader().read(data)
        #expect(map.columns > 0 && map.rows > 0 && map.sections > 0,
                """
                \(entry.id) read as a \(map.columns)×\(map.rows)×\
                \(map.sections) grid, which is not a map
                """)
        #expect(map.sampleCount == map.samples.count,
                """
                \(entry.id) declares \(map.sampleCount) samples and \
                carries \(map.samples.count)
                """)
        // A map of zeros parses, has the right sample count, and shows
        // nothing. σ is what the contour slider divides by.
        #expect(map.sigma > 0,
                """
                \(entry.id) has σ \(map.sigma), so every contour level \
                drawn from it is the same surface
                """)
    }

    /// **THE PROVENANCE CONTROL: these bytes are the 2mFo-DFc map.**
    @Test("each shipped map is the entry's own 2mFo-DFc map",
          arguments: withMaps)
    func isTheMainMap(_ entry: (id: String, sigma: Float)) throws {
        let data = try Data(contentsOf: Self.deposited(entry.id))
        let map = try MapReader().read(data)
        // Generous enough that a re-deposition does not fail it, tight
        // enough that the difference map — at 0.4× to 0.5× this — does.
        let ratio = map.sigma / entry.sigma
        #expect(ratio > 0.8 && ratio < 1.25,
                """
                \(entry.id).ccp4 has σ \(map.sigma) where the 2mFo-DFc map \
                has \(entry.sigma). That entry's DIFFERENCE map has a σ \
                about 0.4× the main one, so this is most likely the wrong \
                map of the two under the right name
                """)
    }

    /// Nothing else may creep into the directory the bundle copies whole.
    @Test("the shipped directory holds only those maps")
    func onlyTheBuiltIns() throws {
        let dir = Self.deposited("x").deletingLastPathComponent()
        let found = try FileManager.default
            .contentsOfDirectory(atPath: dir.path)
            .filter { !$0.hasPrefix(".") }
            .sorted()
        let want = Self.withMaps.map { "\($0.id).ccp4" }.sorted()
        #expect(found == want,
                """
                the bundle copies this directory whole, so anything here \
                ships: found \(found)
                """)
    }
}
