import Testing
import Foundation
import Metal
import GAWPGrammar
import GAWPData
import GAWPStyle
@testable import GAWPRender

/// **THE HALF OF `by heteroatom` THAT ONLY A BUILT SCENE CAN SHOW.**
///
/// `ColourScheme.indices(for: "heteroatom")` returns exactly the element
/// indices — by design, because that function hands back one index PER ATOM
/// and has no way to say "leave this one alone". So nothing in `GAWPStyle`
/// can tell `by heteroatom` from `by element`; the difference is the
/// renderer skipping element 6, and this is where that is asserted.
///
/// ChimeraX's `color.py` filters its set with `element_numbers != 6` and
/// PyMOL's `util.cnc` colours all but carbon. GAWP's own mirror image is
/// `with yellow carbons`, which paints the carbons and leaves the rest CPK.
@Suite("Colouring by heteroatom, in a built scene")
struct HeteroatomRenderTests {

    static func built(_ lines: [String]) throws -> (SceneGPUState, Structure) {
        let device = try #require(MTLCreateSystemDefaultDevice(),
                                  "no Metal device: this asserted NOTHING")
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        let s = try MMCIFReader().read(contentsOf: url)
        var scene = SceneState()
        for l in lines { _ = scene.apply(try Canon.parse(l)) }
        let state = try SceneRenderer.build(
            scene: scene, structure: s, device: device, surfaces: .mesh,
            notify: { _ in })
        return (state, s)
    }

    static func colours(_ st: SceneGPUState, _ n: Int) -> [UInt8] {
        let p = st.geometry.colourIndex.contents()
            .bindMemory(to: UInt8.self, capacity: n)
        return Array(UnsafeBufferPointer(start: p, count: n))
    }

    /// **A CARBON KEEPS THE COLOUR IT HAD; ITS OXYGENS DO NOT.**
    ///
    /// The prior colour here comes from a SCHEME (`by chain`) rather than a
    /// flat `in red`, and that is not an accident of writing the test. Two
    /// things in the renderer make a flat colour the wrong probe:
    /// `SceneState.apply` treats a flat colour and a scheme on the same key
    /// as mutually exclusive and drops the one that lost, and the flat
    /// colour pass runs AFTER the scheme pass whatever order the script
    /// used. So `colour atoms in red` then `colour atoms by heteroatom`
    /// cannot show this, and the first version of this test asserted it
    /// anyway and failed — measuring the architecture, not the colouring.
    ///
    /// `by chain` is the right probe for a second reason: the renderer
    /// already treats it as a claim about CARBONS only, leaving N, O and S
    /// to the element convention. So this is the figure the idiom is for —
    /// a chain-coloured protein whose heteroatoms carry their chemistry.
    @Test("carbons keep their colour and the rest take the element colours")
    func carbonsKeepTheirColour() throws {
        let (st, s) = try Self.built([
            "show atoms as spheres",
            // TWO KEYS, deliberately. `scene.colourSchemes` holds ONE
            // scheme per selection text, so naming the same selection
            // twice replaces the first outright — which is right, and is
            // why the second version of this test also failed. The idiom
            // is two different selections: the protein carries the
            // identity colouring, and the heteroatom pass reaches across
            // everything to give the non-carbons their chemistry.
            "colour the protein by chain",
            "colour atoms by heteroatom",
        ])
        let got = Self.colours(st, s.atomCount)
        let cpk = try #require(ColourScheme.indices(for: "element", in: s))
        let chain = try #require(ColourScheme.indices(for: "chain", in: s))
        let protein = Set((0..<s.atomCount).filter {
            s.residue(ofAtom: $0).compID != "HOH"
        })

        var carbons = 0, others = 0
        for i in 0..<s.atomCount {
            // Waters and anything outside the protein were never given
            // the chain colouring, so only the protein's carbons carry the
            // claim this test is about.
            if s.atoms.elementZ[i] == 6 {
                guard protein.contains(i) else { continue }
                carbons += 1
                #expect(got[i] == chain[i],
                        "carbon \(i) was repainted: by heteroatom is not by element")
            } else {
                others += 1
                #expect(got[i] == cpk[i],
                        "non-carbon \(i) did not take its element colour")
            }
        }
        // A fixture with no carbons, or no heteroatoms, would pass both
        // loops vacuously. And the two colourings must actually DIFFER on
        // the non-carbons, or "unchanged" would satisfy the second claim.
        #expect(carbons > 100, "only \(carbons) carbons; the first claim is thin")
        #expect(others > 100, "only \(others) non-carbons; the second claim is thin")
        let moved = (0..<s.atomCount).filter {
            s.atoms.elementZ[$0] != 6 && cpk[$0] != chain[$0]
        }
        #expect(moved.count > 50,
                "only \(moved.count) non-carbons change colour between the two schemes, so this proves little")
    }

    /// The control: `by element` DOES repaint the carbons. Without this the
    /// test above would pass on a renderer that had stopped applying the
    /// scheme at all.
    @Test("colouring by element repaints the carbons, which is the difference")
    func byElementRepaintsCarbons() throws {
        let (st, s) = try Self.built([
            "show atoms as spheres",
            "colour atoms in red",
            "colour atoms by element",
        ])
        let got = Self.colours(st, s.atomCount)
        let cpk = try #require(ColourScheme.indices(for: "element", in: s))
        let carbons = (0..<s.atomCount).filter { s.atoms.elementZ[$0] == 6 }
        let repainted = carbons.filter { got[$0] == cpk[$0] }
        #expect(repainted.count == carbons.count,
                "\(carbons.count - repainted.count) carbons kept the flat colour under `by element`")
    }
}
