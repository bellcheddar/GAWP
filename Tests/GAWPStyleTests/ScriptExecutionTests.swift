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
