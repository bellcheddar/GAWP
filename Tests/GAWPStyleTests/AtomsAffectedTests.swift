import Testing
import Foundation
@testable import GAWPStyle
import GAWPGrammar

/// **A field declared, threaded through three signatures, rendered in the
/// UI, and never once set.**
///
/// `SceneEffect.atomsAffected` has existed since the command layer was
/// built. `JournalledScene.apply` takes it, `SceneState.apply` takes it, and
/// the app's script workspace renders `Text("\(atoms) atoms")` beside every
/// line. Every call site took the `nil` default, so that text has never
/// appeared on screen.
///
/// Found by running 251 harvested statements through the app and noticing
/// that NOT ONE reported an atom count -- the instrument printed the count
/// when there was one, and there never was.
///
/// `CommandLayer.run` cannot compute it: it has no structure and cannot
/// resolve a selection. So it takes a closure, the same shape as
/// `translate:`, and the caller that owns the structure supplies it.
@Suite("the atom count reaches the effect")
struct AtomsAffectedTests {

    static func echo(_ line: String) -> CommandLayer.Echo {
        CommandLayer.compile(line, known: [])
    }

    @Test("a supplied count lands on the effect")
    func countIsRecorded() throws {
        var scene = JournalledScene()
        _ = try CommandLayer.run(Self.echo("show the protein as cartoon"),
                                 on: &scene, atomsIn: { _ in 602 })
        let last = try #require(scene.scene.effects.last)
        #expect(last.atomsAffected == 602,
                "the count did not reach the effect: \(String(describing: last.atomsAffected))")
    }

    /// **NIL IS NOT ZERO.** Zero is a claim -- "this line touched no atoms"
    /// -- and nil means "nobody asked". The workspace shows the count only
    /// when there is one, so a nil omits it rather than printing "0 atoms"
    /// beside a line that was never counted.
    @Test("no closure means no count, not a zero")
    func nilIsNotZero() throws {
        var scene = JournalledScene()
        _ = try CommandLayer.run(Self.echo("show the protein as cartoon"),
                                 on: &scene)
        let last = try #require(scene.scene.effects.last)
        #expect(last.atomsAffected == nil,
                "an uncounted line reported \(String(describing: last.atomsAffected))")
    }

    /// A closure that declines for this statement is also nil, not zero.
    @Test("a declining closure leaves it unset")
    func decliningClosure() throws {
        var scene = JournalledScene()
        _ = try CommandLayer.run(Self.echo("show the protein as cartoon"),
                                 on: &scene, atomsIn: { _ in nil })
        #expect(scene.scene.effects.last?.atomsAffected == nil,
                "a declining closure produced a count")
    }

    /// **THE APP ACTUALLY SUPPLIES ONE**, asserted by source because
    /// `GAWPApp` is an executable target no test bundle can import. Without
    /// this the three tests above would pass with the seam unfilled, which
    /// is exactly the state they were written to end.
    @Test("the app passes a counter at every run site")
    func appSuppliesIt() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let src = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/GAWPApp/GAWPApp.swift"), encoding: .utf8)
        let runs = src.components(separatedBy: "CommandLayer.run(").count - 1
        let supplied = src.components(separatedBy: "atomsIn:").count - 1
        #expect(runs > 0, "the app no longer calls CommandLayer.run")
        #expect(supplied >= runs,
                "\(runs) call(s) to CommandLayer.run and only \(supplied) supply a counter")
        #expect(src.contains("private func atomsAffected(by"),
                "the app's counter is gone")
    }
}
