import Testing
import Foundation

/// **THE DEPTH PAN'S WIRING, asked of the source because the app target is
/// not testable.**
///
/// Every claim here is one a unit test cannot make: that the gesture is
/// routed, that the branch order is right, and that the sentence goes
/// through the formatter that round-trips.
@Suite struct SlabMoveReachTests {

    /// Comment lines stripped, so a claim cannot be satisfied by prose that
    /// merely discusses the code. `PivotRecentreReachTests` learned this the
    /// hard way: a check for `clickCount == 1` matched `mouseUp`'s own
    /// explanatory comment and passed while the code said nothing.
    static func code(_ path: String) throws -> String {
        let src = try String(contentsOfFile: path, encoding: .utf8)
        return src.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("///") }
            .joined(separator: "\n")
    }

    static let host = "Sources/GAWPRender/MetalLayerHost.swift"
    static let app = "Sources/GAWPApp/GAWPApp.swift"

    @Test func theHostCarriesTheGesture() throws {
        let src = try Self.code(Self.host)
        #expect(src.contains("onSlabMove"),
                "the host must expose the depth pan, or nothing can reach it")
        #expect(src.contains("ScrollZoom.steps"),
                "and it must use the additive step, not the zoom factor")
    }

    /// **THE ORDER IS THE WHOLE BUG RISK.** ⇧⌥ contains ⌥, so a `scrollWheel`
    /// that asks about ⌥ first sends every slab MOVE into the slab THICKEN
    /// branch and the move never arrives — a gesture built, wired, and dead.
    @Test func shiftOptionIsTestedBeforeOptionAlone() throws {
        let src = try Self.code(Self.host)
        let wheel = try #require(src.range(of: "override func scrollWheel"))
        let body = String(src[wheel.lowerBound...].prefix(2200))
        let shiftAt = try #require(body.range(of: "contains(.shift)"),
                                   "the wheel never looks for shift")
        let optionAt = try #require(body.range(of: "onSlab?("),
                                    "the wheel never reaches the thickness branch")
        #expect(shiftAt.lowerBound < optionAt.lowerBound,
                "⇧⌥ must be tested before ⌥ alone, or the thickness branch swallows the move")
    }

    @Test func theAppInstallsItWhereTheOthersAre() throws {
        let src = try Self.code(Self.app)
        #expect(src.contains("host.onSlabMove ="),
                "the app must install the handler")
        let installs = src.components(separatedBy: "installHostGestures(on: engine)")
        #expect(installs.count - 1 == 2,
                "the installer must still run at both lifecycle sites, not \(installs.count - 1)")
    }

    /// **THROUGH THE FORMATTER THAT ROUND-TRIPS, not the one that does not.**
    /// `CommandLayer.coordinate` writes two decimals and the grammar keeps
    /// one; a new gesture inheriting that would add a second place where the
    /// card and the camera disagree.
    @Test func theSentenceUsesTheRoundTrippingFormatter() throws {
        let src = try Self.code(Self.app)
        let f = try #require(src.range(of: "func writeSlabMoveSentence"))
        let body = String(src[f.lowerBound...].prefix(600))
        #expect(body.contains("PivotRecentre.sentence"),
                "the slab move must write through the one-decimal formatter")
        #expect(!body.contains("Self.coordinate"),
                "and must NOT use the two-decimal one, which does not round-trip")
    }

    /// §1: no state change without a statement. The gesture moves the
    /// camera, so it must write.
    @Test func itWritesASentenceAndSettles() throws {
        let src = try Self.code(Self.app)
        let f = try #require(src.range(of: "func writeSlabMoveSentence"))
        let body = String(src[f.lowerBound...].prefix(600))
        #expect(body.contains("onCameraSentence"),
                "a camera move with no sentence is the defect §1 exists to prevent")
        #expect(body.contains("engine.settle()"),
                "and it must settle, or the renderer stays at interactive quality")
    }

    /// With no slab there is nothing to move: a ⇧⌥-scroll on an unclipped
    /// figure would dolly the camera with no visible cause.
    @Test func itDoesNothingWithoutASlab() throws {
        let src = try Self.code(Self.app)
        let f = try #require(src.range(of: "func slabMoveBy"))
        let body = String(src[f.lowerBound...].prefix(400))
        #expect(body.contains("engine.camera.slab else { return }")
                || body.contains("let slab = engine.camera.slab"),
                "the move must require a slab to move")
    }
}
