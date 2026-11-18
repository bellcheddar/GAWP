import Testing
import Foundation
@testable import GAWPStyle

@Suite("Export · journal presets, legible type, hybrid layers · STYLE.md §8")
struct ExportTests {

    /// THE FEATURE §8 SAYS NOBODY HAS. "The exporter warns, or refuses, if any
    /// label would land below ~5 pt at final size. A figure whose labels end
    /// up 4 pt is wasted work, and NO TOOL CURRENTLY CHECKS."
    ///
    /// The case that matters is the invisible one: a 9 pt label looks fine
    /// while composing at 180 mm, and lands at 4.4 pt in an 89 mm Nature
    /// column. Nobody eyeballing the figure at composition size can see that
    /// coming, which is exactly why a check is worth anything.
    @Test("a label that survives composition but not the page is caught")
    func catchesTheInvisibleCase() {
        let check = TypeLegibility(labelPoints: 9, preset: .natureSingle,
                                   composedWidthMillimetres: 180)
        #expect(abs(check.scale - 89.0 / 180.0) < 1e-9)
        #expect(abs(check.finalPoints - 4.45) < 0.01,
                "\(check.finalPoints) pt")
        #expect(!check.isLegible, "4.45 pt was called legible")
        // And it says what to do about it, not just that it is wrong.
        #expect(check.requiredComposedPoints > 9)
        #expect(check.message.contains("compose at"), "\(check.message)")
    }

    /// The same label is fine when the figure is composed at the final width —
    /// so the check is about SCALING, not about a global minimum point size.
    @Test("no scaling means no false positive")
    func noScalingNoProblem() {
        let check = TypeLegibility(labelPoints: 6, preset: .natureSingle,
                                   composedWidthMillimetres: 89)
        #expect(check.scale == 1.0)
        #expect(check.finalPoints == 6)
        #expect(check.isLegible)
    }

    /// Composing SMALLER than the final width scales labels up, which is
    /// always safe — the check must not fire on it.
    @Test("composing smaller than the page is safe")
    func upscalingIsSafe() {
        let check = TypeLegibility(labelPoints: 4, preset: .natureDouble,
                                   composedWidthMillimetres: 89)
        #expect(check.scale > 1)
        #expect(check.finalPoints > 5)
        #expect(check.isLegible, "an upscaled 4 pt label was refused")
    }

    /// §8 says "warns, OR refuses". Both exist, and REFUSAL IS THE DEFAULT,
    /// because §8's argument is that the figure is wasted work otherwise — a
    /// warning that can be clicked through at the end of an afternoon is not
    /// much better than no check.
    @Test("refusal is the default and warning is opt-in")
    func refusalIsDefault() throws {
        #expect(IllegibleTypePolicy.default == .refuse)

        // At 89/180 = 0.494×, 9 pt lands at 4.45 and 10 pt at 4.94 — both
        // under 5. An earlier version used 11 pt, which lands at 5.44 and is
        // legible: my arithmetic, not the checker's.
        var request = ExportRequest(preset: .natureSingle,
                                    composedWidthMillimetres: 180,
                                    labelPoints: [9, 10])
        #expect(throws: ExportError.self) { _ = try Exporter.plan(request) }

        // Opting into a warning returns a plan AND keeps the warnings, so they
        // cannot be silently dropped.
        request.policy = .warn
        let plan = try Exporter.plan(request)
        #expect(plan.warnings.count == 2, "\(plan.warnings)")
        #expect(plan.warnings[0].contains("pt"), "\(plan.warnings[0])")
    }

    /// The refusal has to name every offending label, or the user fixes one
    /// and runs into the next.
    @Test("a refusal lists every illegible label")
    func refusalIsComplete() {
        let request = ExportRequest(preset: .natureSingle,
                                    composedWidthMillimetres: 200,
                                    labelPoints: [8, 9, 10, 20])
        do {
            _ = try Exporter.plan(request)
            Issue.record("an illegible export was allowed")
        } catch let e as ExportError {
            guard case .illegibleType(let messages) = e else {
                Issue.record("wrong error: \(e)"); return
            }
            // 8, 9 and 10 pt all land under 5 pt at 0.445×; 20 pt does not.
            #expect(messages.count == 3, "\(messages.count) reported")
            #expect("\(e)".contains("Refusing to export"), "\(e)")
        } catch {
            Issue.record("wrong error type")
        }
    }

    /// §8: Nature single column is 89 mm at "300 dpi min, 600 for line art".
    @Test("the presets carry §8's own numbers")
    func presetNumbers() {
        #expect(JournalPreset.natureSingle.widthMillimetres == 89)
        #expect(JournalPreset.natureSingle.minimumDPI == 300)
        #expect(JournalPreset.natureSingle.lineArtDPI == 600)
        // 89 mm at 300 dpi is 1051 px.
        #expect(JournalPreset.natureSingle.pixelWidth() == 1051,
                "\(JournalPreset.natureSingle.pixelWidth())")
        // §8's shipping set is ten names; every one has a real width.
        #expect(JournalPreset.allCases.count >= 10)
        for p in JournalPreset.allCases {
            #expect(p.widthMillimetres > 0, "\(p.rawValue) has no width")
            #expect(p.minimumDPI >= 150, "\(p.rawValue)")
        }
        // A slide is 16:9.
        #expect(JournalPreset.slide.aspectRatio != nil)
    }

    /// dpi below a preset's minimum is refused — a 150 dpi Nature figure is
    /// rejected at submission, so rejecting it here saves the round trip.
    @Test("dpi below the preset minimum is refused")
    func dpiFloor() {
        var request = ExportRequest(preset: .natureSingle,
                                    composedWidthMillimetres: 89)
        request.dpi = 150
        #expect(throws: ExportError.self) { _ = try Exporter.plan(request) }
        request.dpi = 600
        #expect(throws: Never.self) { _ = try Exporter.plan(request) }
    }

    /// §8: "Cartoons, ribbons, labels and measurement lines export as TRUE
    /// VECTORS… surfaces and volumes raster; the two composite. PyMOL's output
    /// is always raster, so this is a visible quality difference on any journal
    /// page."
    ///
    /// Which layer a thing belongs to is a property of the CONTENT, not a user
    /// setting — offering it as a choice would let someone raster a cartoon and
    /// lose the difference §8 exists to deliver.
    @Test("vector and raster layers are decided by content")
    func hybridLayers() throws {
        #expect(ExportContent.cartoon.layer == .vector)
        #expect(ExportContent.ribbon.layer == .vector)
        #expect(ExportContent.label.layer == .vector)
        #expect(ExportContent.measurementLine.layer == .vector)
        #expect(ExportContent.surface.layer == .raster)
        #expect(ExportContent.volume.layer == .raster)
        #expect(ExportContent.impostorSpheres.layer == .raster)

        let request = ExportRequest(
            preset: .natureSingle, composedWidthMillimetres: 89,
            contents: [.cartoon, .label, .surface])
        let plan = try Exporter.plan(request)
        #expect(plan.vectorContents == [.cartoon, .label])
        #expect(plan.rasterContents == [.surface])
        #expect(plan.isHybrid, "a cartoon over a surface is the hybrid case")
    }

    /// A figure with only vectors, or only raster, is not hybrid — and the
    /// plan should say so rather than implying a composite that is not needed.
    @Test("a single-layer figure is not reported as hybrid")
    func singleLayerIsNotHybrid() throws {
        let vectorOnly = try Exporter.plan(ExportRequest(
            preset: .natureSingle, composedWidthMillimetres: 89,
            contents: [.cartoon, .ribbon]))
        #expect(!vectorOnly.isHybrid)
        #expect(vectorOnly.rasterContents.isEmpty)

        let rasterOnly = try Exporter.plan(ExportRequest(
            preset: .natureSingle, composedWidthMillimetres: 89,
            contents: [.surface, .volume]))
        #expect(!rasterOnly.isHybrid)
        #expect(rasterOnly.vectorContents.isEmpty)
    }

    /// A figure with no labels cannot fail the type check, and a degenerate
    /// composed width must not divide by zero.
    @Test("degenerate inputs do not crash or false-positive")
    func degenerateInputs() throws {
        let noLabels = try Exporter.plan(ExportRequest(
            preset: .natureSingle, composedWidthMillimetres: 180))
        #expect(noLabels.warnings.isEmpty)

        let zeroWidth = TypeLegibility(labelPoints: 9, preset: .natureSingle,
                                       composedWidthMillimetres: 0)
        #expect(zeroWidth.scale == 1)
        #expect(zeroWidth.isLegible)
    }
}
