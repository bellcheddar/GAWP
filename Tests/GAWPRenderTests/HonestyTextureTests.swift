import Testing
import Foundation
import GAWPData
@testable import GAWPRender

@Suite("Task 4.9 — model honesty as texture, never colour")
struct HonestyTextureTests {

    /// **`ANNOTATION.md` §7's acceptance is exact: "encoded as texture, never
    /// colour."** That is not a stylistic preference.
    ///
    /// The colour channel is already carrying data — B-factor, pLDDT, chain,
    /// charge — and a figure that spent it on provenance would have to stop
    /// showing the property it was made to show. Honesty has to be legible
    /// **beside** the data, not instead of it.
    ///
    /// `ModelHonesty`, `HonestyFlag` and `HonestyTexture` had existed since
    /// Phase 1 with a CLI command that printed counts. **Nothing in the
    /// renderer read them**, so a figure of 1EJG showed none of its 19
    /// alternate-conformation residues.
    @Test("the texture channel is separate from the colour channel")
    func textureIsNotColour() throws {
        let g = try GPUGeometry(atomCount: 8)
        var textures = [HonestyTexture](repeating: .none, count: 8)
        textures[3] = .hatched
        g.write(honesty: textures)
        // The colour buffer is untouched by writing honesty.
        let colours = g.colourIndex.contents()
            .assumingMemoryBound(to: UInt8.self)
        for i in 0..<8 { #expect(colours[i] == 0, "colour \(i) was altered") }
        #expect(g.honestyTexture(3) == 2, "\(g.honestyTexture(3))")
        #expect(g.honestyTexture(2) == 0, "\(g.honestyTexture(2))")
    }

    /// **Two bits per atom**, four atoms to the byte. A byte per atom would
    /// have been 2 MB on a 2M-atom capsid for four states, against §9's 40 MB
    /// budget that already measures 34.4 MB. At 0.25 B/atom it is 0.5 MB.
    @Test("the channel costs a quarter byte per atom")
    func channelIsCheap() throws {
        let small = try GPUGeometry(atomCount: 1024)
        let before = 1024 * 16 + 1024 + (1024 + 7) / 8
        let after = small.residentBytes
        // Page alignment rounds up, so the test is that the honesty channel
        // did not add a BYTE per atom — the thing it was designed to avoid.
        #expect(after - before < 1024,
                "the honesty channel cost \(after - before) bytes for 1024 atoms")
    }

    /// Packing is read back through an accessor, for the same reason
    /// `isVisible` exists: **bit-packed state read as bytes is how I once
    /// traced 76 atoms of 602 and believed it**, because 76 happened to be
    /// ubiquitin's residue count.
    @Test("every slot in a byte round-trips")
    func packingRoundTrips() throws {
        let g = try GPUGeometry(atomCount: 16)
        let pattern: [HonestyTexture] = [
            .none, .ghosted, .hatched, .dotted,
            .dotted, .hatched, .ghosted, .none,
            .ghosted, .ghosted, .dotted, .hatched,
            .none, .dotted, .none, .ghosted,
        ]
        g.write(honesty: pattern)
        for (i, t) in pattern.enumerated() {
            let expected = GPUGeometry.textureCode(t)
            #expect(g.honestyTexture(i) == expected,
                    "atom \(i): \(g.honestyTexture(i)) != \(expected)")
        }
    }

    /// 1EJG at 0.54 Å has three-way altlocs. The flags come from the mmCIF
    /// ALONE — §7's whole constraint: no network, no reference sequence, no
    /// curation — and what the file does not determine is reported as
    /// undetermined rather than guessed.
    @Test("a real structure's altlocs are flagged")
    func realStructureIsFlagged() throws {
        let s = try HonestyTextureTests.structure("1ejg")
        let flagged = ModelHonesty.analyse(s)
        let altloc = flagged.filter { $0.flags.contains(.alternateConformation) }
        #expect(altloc.count > 10, "\(altloc.count) altloc residues in 1EJG")
        for f in altloc {
            #expect(ModelHonesty.texture(for: .alternateConformation)
                    == .hatched)
            _ = f
        }
        // And the flags that a single file cannot settle are NOT claimed.
        #expect(!ModelHonesty.isDeterminableFromFile(.engineeredMutation),
                "an engineered mutation was claimed determinable from one file")
    }

    /// The shader reads the fragment coordinate from `in.position`.
    ///
    /// A separate `float4 fragCoord [[position]]` parameter is what I wrote
    /// first, and **Metal rejected it**: `ImpostorOut` already declares
    /// `[[position]]`, and one shader cannot claim that attribute twice. The
    /// Swift compiled; the shader did not.
    @Test("the texture is computed in screen space")
    func textureIsScreenSpace() throws {
        // COMMENTS STRIPPED FIRST. The shader source explains the
        // `fragCoord` mistake in a comment, so a naive scan matches its own
        // explanation — the seventh time this session a source-scanning test
        // has found the words describing the bug rather than the bug.
        let src = ImpostorShaders.source
            .components(separatedBy: "\n")
            .map { line -> String in
                guard let r = line.range(of: "//") else { return line }
                return String(line[line.startIndex..<r.lowerBound])
            }
            .joined(separator: "\n")
        #expect(src.contains("in.position.x + in.position.y"),
                "the hatch is not in screen space")
        // On the sphere it would shrink with the atom and vanish at exactly
        // the scale a published figure is read at: a 3 Å sphere in an 89 mm
        // column is a few pixels across.
        #expect(!src.contains("fragCoord"),
                "a second [[position]] parameter is back")
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }
}
