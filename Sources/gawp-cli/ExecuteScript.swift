// Running a .gawp script to produce the figure it describes.
//
// `run` validated a script and printed "ok — 4 statements". `render` took a
// single statement. So THE WORKFLOW THE WHOLE TOOL EXISTS FOR — a .gawp script
// in, a figure out — did not exist. INTERFACE.md §3 calls the script "the
// artifact handed to a reviewer"; a reviewer had no way to hand it back.

import Foundation
import GAWPData
import GAWPGrammar
import GAWPRender
import GAWPStyle
import Metal

/// Executes every statement in `script` and writes the figure.
///
/// The statements go through `SceneState`, which is the same model the app
/// mutates, and the scene goes through `SceneRenderer`, which is the same
/// path the app draws. Two front ends with one opinion about what a script
/// means — the alternative already cost us a surface that was orange in one
/// and grey in the other.
@MainActor
func executeScript(_ script: Script, to outPath: String,
                   plan: ExportPlan, figure: FigureAppearance,
                   stamp: ScriptStamp) throws {
    var scene = SceneState()
    var loaded: Structure?

    for statement in script.statements {
        // `load` is the only verb that reaches outside the scene, and it
        // resolves against the committed fixtures only — anything remote
        // belongs to the audited Fetcher path with its ledger.
        if statement.verb == .load {
            let name = statement.object?.text ?? ""
            guard let url = locateStructure(name) else {
                print("load      \(name) NOT FOUND", to: &stdErr)
                continue
            }
            loaded = try MMCIFReader().read(contentsOf: url)
            print("load      \(name) · \(loaded?.atomCount ?? 0) atoms")
        }
        scene.apply(statement)
    }

    guard let structure = loaded else {
        print("nothing loaded — the script never says `load`", to: &stdErr)
        exit(2)
    }
    guard let renderer = try? ImpostorRenderer() else {
        print("no Metal device", to: &stdErr)
        exit(1)
    }

    // MESHED, because this writes a file. §3 item 3: "Marching cubes runs
    // only on export, when geometry is needed for a vector figure" — a PDF
    // cannot contain a raymarch.
    let state = try SceneRenderer.build(scene: scene, structure: structure,
                                        device: renderer.device,
                                        surfaces: .mesh,
                                        notify: { print($0) })
    var camera = Camera(isOrthographic: true)
    camera.frame(centre: state.centre, radius: state.radius)

    let height = Int(Double(plan.pixelWidth) * 0.75)
    // The FIGURE's ground, not the app's (STYLE.md §7). A figure exported on
    // the app's dark chrome would carry a background the journal never asked
    // for and the author never chose.
    let g = figure.background == "white" ? Float(1) : Float(0.05)
    // TIER B ON EXPORT. A still figure is the case that benefits most: it is
    // looked at for longer than any viewport frame, printed at 300 dpi, and
    // the aliasing on a ribbon edge survives into the PDF. Twenty samples cost
    // nothing a user notices, because they already pressed export.
    let samples = Int(flagValue("--samples") ?? "") ?? 20
    let t0 = Date()
    let frame = try renderer.render(
        geometry: state.geometry, bonds: state.bonds, ribbon: state.ribbon,
        instances: nil, camera: camera,
        width: plan.pixelWidth, height: height,
        clear: MTLClearColorMake(Double(g), Double(g), Double(g), 1),
        samples: samples)
    if samples > 1 {
        print(String(format: "settle    %d samples in %.2fs", samples,
                     Date().timeIntervalSince(t0)))
    }

    // Through the same overload the `render` command uses, which knows the
    // frame's byte order. Spelling the order out again here is how the red
    // channel ended up blue the first time.
    try RasterExport.writePNG(frame, dpi: plan.dpi, to: outPath)
    print("wrote     \(outPath)  \(plan.pixelWidth)×\(height) "
          + "at \(plan.dpi) dpi · spec \(stamp.version)")
}

/// Resolves an accession against the committed fixtures.
@MainActor
func locateStructure(_ name: String) -> URL? {
    let fm = FileManager.default
    let lower = name.lowercased()
        .replacingOccurrences(of: "structure ", with: "")
        .trimmingCharacters(in: .whitespaces)
    if lower.contains("/") || lower.hasSuffix(".cif") {
        let u = URL(fileURLWithPath: (lower as NSString).expandingTildeInPath)
        if fm.fileExists(atPath: u.path) { return u }
    }
    let root = URL(fileURLWithPath: fm.currentDirectoryPath)
    for sub in ["fixtures/cif", "fixtures/pdb", "fixtures"] {
        let u = root.appendingPathComponent(sub)
            .appendingPathComponent("\(lower).cif")
        if fm.fileExists(atPath: u.path) { return u }
    }
    return nil
}
