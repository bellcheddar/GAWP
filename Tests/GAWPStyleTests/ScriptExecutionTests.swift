import Testing
import Foundation

@Suite("A script produces the figure it describes")
struct ScriptExecutionTests {

    /// **THE WORKFLOW THE WHOLE TOOL EXISTS FOR DID NOT EXIST.**
    ///
    /// `gawp-cli run` parsed a script, printed "ok — 4 statements" and wrote
    /// nothing. `render` took a single statement. So a `.gawp` file — which
    /// `INTERFACE.md` §3 calls "the artifact handed to a reviewer" — could be
    /// validated and never executed. A reviewer had no way to hand it back.
    @Test("run executes a script and writes a figure")
    func runExecutes() throws {
        let src = try ScriptExecutionTests.code("Sources/gawp-cli/ExecuteScript.swift")
        #expect(src.contains("func executeScript"),
                "nothing executes a script")
        #expect(src.contains("RasterExport.writePNG"),
                "execution produces no file")
        // Through SceneState and SceneRenderer: the same model the app mutates
        // and the same path it draws.
        #expect(src.contains("var scene = SceneState()"))
        #expect(src.contains("SceneRenderer.build("),
                "the CLI renders by some other route than the app")
        let main = try ScriptExecutionTests.code("Sources/gawp-cli/main.swift")
        #expect(main.contains("try executeScript("),
                "run never calls the executor")
    }

    /// **ONE opinion about what a script means.**
    ///
    /// This logic existed three times — the app's `Engine.apply`, the CLI's
    /// `render`, and nowhere at all for `run`. Three copies is how
    /// `show the ligand as surface in orange` came out orange in the app and
    /// GREY from the CLI: the same script, two front ends, two figures, and
    /// the CLI writes the file that goes into a paper.
    @Test("there is exactly one scene-to-GPU implementation")
    func oneImplementation() throws {
        let renderer = try ScriptExecutionTests.code(
            "Sources/GAWPRender/SceneRenderer.swift")
        #expect(renderer.contains("public static func build(scene:"))

        // Neither front end may build surfaces, ribbons or bonds itself.
        for path in ["Sources/GAWPApp/GAWPApp.swift"] {
            let text = try ScriptExecutionTests.code(path)
            for forbidden in ["SurfaceBuilder.mesh", "RibbonBuilder.build",
                              "BondInference.infer"] {
                #expect(!text.contains(forbidden),
                        "\(path) still builds \(forbidden) itself")
            }
        }
    }

    /// `load` is the only verb that reaches outside the scene, and it resolves
    /// against committed fixtures only. A view reaching for the network would
    /// be exactly the unclassified egress the connector work closed.
    @Test("script execution never reaches the network")
    func noNetworkInExecution() throws {
        let src = try ScriptExecutionTests.code("Sources/gawp-cli/ExecuteScript.swift")
        for forbidden in ["URLSession", "dataTask", "https://", "Fetcher("] {
            #expect(!src.contains(forbidden),
                    "script execution can reach the network via \(forbidden)")
        }
    }

    static func code(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path),
                          encoding: .utf8)
    }
}

@Suite("A traced figure is the figure the script describes")
struct TracedFigureTests {

    /// **The first `--trace` build read `renderAttributes()` — every atom in
    /// the file.** A script saying `hide water` and
    /// `show the protein as cartoon` traced a space-filling model WITH the
    /// waters in it: a perfectly good-looking figure that was not the one the
    /// script described, which is the only failure this project cannot
    /// tolerate.
    @Test("the tracer reads the scene, not the file")
    func tracerReadsTheScene() throws {
        // MOVED with the trace into `TracedFigure`, shared with the app.
        let src = try TracedFigureTests.code(
            "Sources/GAWPRender/TracedFigure.swift")
        #expect(src.contains("state.geometry.isVisible(i)"),
                "the tracer traces atoms the script hid")
        #expect(src.contains("state.geometry.positionRadius"),
                "the tracer no longer reads the scene's own geometry")
        // AND NEITHER CALLER REBUILDS IT FROM THE WHOLE FILE.
        for file in ["Sources/gawp-cli/ExecuteScript.swift",
                     "Sources/GAWPRender/TracedFigure.swift",
                     "Sources/GAWPApp/GAWPApp.swift"] {
            let other = try TracedFigureTests.code(file)
            #expect(!other.contains("tracer.build(positionRadius: structure"),
                    "\(file) builds the tracer from the whole file")
        }
    }

    /// **Visibility is BIT-PACKED.** Reading it as bytes compiles, runs, and
    /// answers a different question — "is any atom in this group of eight
    /// visible" — then takes the first N atoms regardless. It traced 76 of
    /// 602, and 76 happens to be ubiquitin's residue count, which is the kind
    /// of coincidence that sends you hunting a selection bug that is not
    /// there.
    @Test("visibility is read through the accessor")
    func visibilityUsesTheAccessor() throws {
        for file in ["Sources/gawp-cli/ExecuteScript.swift",
                     "Sources/GAWPRender/TracedFigure.swift"] {
            let src = try TracedFigureTests.code(file)
            #expect(!src.contains("state.geometry.visibility.contents()"),
                    "\(file) reads the bit-packed visibility buffer as bytes")
        }
        // And the accessor IS used where the trace now lives.
        let shared = try TracedFigureTests.code(
            "Sources/GAWPRender/TracedFigure.swift")
        #expect(shared.contains("state.geometry.isVisible(i)"),
                "the tracer no longer reads visibility through the accessor")
    }

    /// **Tier C draws spheres.** A cartoon or a surface is different
    /// geometry, and tracing the atoms underneath one would hand back a
    /// space-filling model under the name of a ribbon — the same substitution
    /// as `as surface` drawing spheres, which R2 forbids.
    ///
    /// MOVED 2026-11-22 into `TracedFigure`, shared with the app: the trace
    /// lived in the CLI and nowhere else, so `with shadows` worked there and
    /// was accepted and dropped in the app. These assertions follow the rules
    /// to their new home and add the one that keeps them there — the CLI must
    /// NOT grow a second copy.
    @Test("styles tier C cannot trace are reported")
    func untraceableStylesAreLoud() throws {
        let src = try TracedFigureTests.code(
            "Sources/GAWPRender/TracedFigure.swift")
        #expect(src.contains("cannot be traced"),
                "an untraceable style is silently traced as spheres")
        #expect(src.contains("nothing visible to trace"),
                "a fully hidden scene traces an empty image without saying so")
        #expect(src.contains("space-filling model under the name of"),
                "the refusal no longer says what would have gone wrong")
        let cli = try TracedFigureTests.code(
            "Sources/gawp-cli/ExecuteScript.swift")
        #expect(!cli.contains("RayTracedTierC(device:"),
                "the CLI has its own copy of the tracer again")
    }

    /// The traced figure must use the SAME palette the raster path draws
    /// with. The shader hashed the index into a colour — stable per index and
    /// wrong: oxygen traced purple where the raster path draws it red. A
    /// figure whose colours change when rendered for publication has a
    /// caption describing the screen rather than the file.
    @Test("traced colours come from the real palette")
    func tracedColoursMatch() throws {
        let tracer = try TracedFigureTests.code(
            "Sources/GAWPRender/RayTracedTierC.swift")
        #expect(tracer.contains("palette[idx].rgb"),
                "the shader still derives colour from the index")
        #expect(!tracer.contains("fract(idx * 0.17)"),
                "the colour hash is still there")
        // **THE RASTER'S OWN PALETTE, not a second copy of part of it.**
        //
        // This asserted `Palette.all.prefix(255)`, which is what the tracer
        // built — and the raster builds `PaletteTexture.indices()`:
        // `[grey 80%] + Palette.all + the grey steps + THE RAINBOW BLOCK`.
        // So every ramp colour indexed past the end of the tracer's shorter
        // table and padded to grey, and `show the protein as spheres with
        // shadows` traced a GREY figure of a script whose raster is rainbow
        // N→C. Marc reported it as "nothing looks ray-traced".
        //
        // The test encoded the shorter table, so it passed throughout.
        let shared = try TracedFigureTests.code(
            "Sources/GAWPRender/TracedFigure.swift")
        #expect(shared.contains("PaletteTexture.indices()"),
                "the tracer is not given the raster's own palette")
        #expect(!shared.contains("Palette.all.prefix(255)"),
                "the tracer is building its own shorter palette again")
    }

    static func code(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path),
                          encoding: .utf8)
    }
}
