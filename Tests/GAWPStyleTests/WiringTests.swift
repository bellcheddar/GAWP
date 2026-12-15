import Testing
import Foundation
@testable import GAWPStyle

/// **"BUILT BUT NOT WIRED" IS THIS PROJECT'S SIGNATURE DEFECT**, and until
/// now nothing looked for it mechanically.
///
/// The pattern, over and over: a rule is implemented, tested, reachable from
/// `gawp-cli`, and reachable from nothing in the app. `with shadows` drew no
/// shadows. The lasso drew no path. `align` never applied its transform. The
/// ChimeraX reader was promised in a doc comment for three phases and did not
/// exist. In every case the code was correct and one caller was missing.
///
/// A SwiftUI view that accepts a closure and never calls it is that defect in
/// its purest form, because the compiler is perfectly happy and the control
/// looks finished from both ends: the caller passes a real action, the view
/// renders, and nothing happens. `CommandBar` carried three such parameters
/// (`onRun`, `onAccept`, `completions`) left behind when the cards and the
/// completion list moved out to `StatusOverlay`.
///
/// This checks the app's source because `GAWPApp` is an executable target no
/// test bundle can import — the same reason `AppSurfaceTests` exists.
@Suite("every control is wired to something")
struct WiringTests {

    /// **EVERY FILE IN THE APP TARGET, not just the big one.**
    ///
    /// This read `GAWPApp.swift` alone, which was most of the app when the
    /// suite was written and is less of it every week: `OverlayLineView`,
    /// `MarginView`, `GlassSurface` and `ToolIcons` are all views with
    /// stored properties and all were outside the sweep. A guard that
    /// covers the file the defect was found in, rather than the rule, finds
    /// it exactly once.
    ///
    /// Joined rather than checked file by file, because `structs(_:)` cuts
    /// at top-level declarations and a file boundary is one.
    enum SweepFailure: Error { case lostTheDirectory(Int) }

    static func app() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let dir = root.appendingPathComponent("Sources/GAWPApp")
        let files = try FileManager.default
            .contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        // A sweep that silently reads one file is the failure mode this
        // widening exists to prevent, so a single-file read is an error
        // rather than a quiet pass.
        guard files.count > 1 else {
            throw SweepFailure.lostTheDirectory(files.count)
        }
        return try files
            .map { try String(contentsOf: $0, encoding: .utf8) }
            .joined(separator: "\n")
    }

    /// Top-level view structs, as (name, body) pairs.
    static func structs(_ src: String) -> [(String, String)] {
        var out: [(String, String)] = []
        let lines = src.components(separatedBy: "\n")
        var current: String?
        var buffer: [String] = []
        for line in lines {
            let isDecl = line.hasPrefix("struct ")
                || line.hasPrefix("private struct ")
                || line.hasPrefix("public struct ")
            if isDecl {
                if let c = current { out.append((c, buffer.joined(separator: "\n"))) }
                current = line.components(separatedBy: " ")
                    .first(where: { $0.first?.isUppercase == true })
                    ?? line
                // strip a trailing ": View {" and friends
                current = current?.components(separatedBy: ":").first?
                    .trimmingCharacters(in: .whitespaces)
                buffer = [line]
            } else if current != nil {
                if line.hasPrefix("}") || line.hasPrefix("extension ")
                    || line.hasPrefix("enum ") || line.hasPrefix("final class") {
                    out.append((current!, buffer.joined(separator: "\n")))
                    current = nil; buffer = []
                } else {
                    buffer.append(line)
                }
            }
        }
        if let c = current { out.append((c, buffer.joined(separator: "\n"))) }
        return out
    }

    /// A closure-typed stored property is USED when its name appears anywhere
    /// in the body other than its own declaration — called as `f()`, passed
    /// onward as `.onSubmit(f)`, or forwarded as `onRun: f`.
    @Test("no view accepts a closure it never uses")
    func noDeadCallbacks() throws {
        let src = try Self.app()
        var dead: [String] = []
        for (name, body) in Self.structs(src) {
            let lines = body.components(separatedBy: "\n")
            for line in lines {
                let t = line.trimmingCharacters(in: .whitespaces)
                // `let onThing: (Int) -> Void` / `var action: () -> Void = …`
                guard t.hasPrefix("let ") || t.hasPrefix("var "),
                      t.contains("->"), t.contains(":") else { continue }
                let afterKeyword = t.dropFirst(4)
                guard let prop = afterKeyword.components(separatedBy: ":").first?
                        .trimmingCharacters(in: .whitespaces),
                      !prop.isEmpty, !prop.contains(" ") else { continue }
                let uses = lines.filter {
                    $0.contains(prop) && $0.trimmingCharacters(in: .whitespaces) != t
                }.count
                if uses == 0 { dead.append("\(name).\(prop)") }
            }
        }
        #expect(dead.isEmpty,
                "these views accept a closure and never call or forward it, so the control looks finished from both ends and does nothing: \(dead)")
    }

    /// **AND THE SAME DEFECT IN A FORM THE CHECK ABOVE CANNOT SEE.**
    ///
    /// `CommandBar` took `let cards: [CommandLayer.Card]` and read it
    /// nowhere. The closure check could not catch it — no `->` in the type —
    /// and the compiler cannot, because a stored property is legitimately
    /// allowed to be unused. So the caller passed every card the app had to
    /// say, the view rendered, and the cards went nowhere. That is the same
    /// shape as the three dead callbacks this suite was written for.
    ///
    /// Bindings and `@State` are excluded: they are read through `$name` and
    /// by SwiftUI itself, and a binding written and never read is the other
    /// test's business.
    @Test("no view accepts data it never reads")
    func noDeadData() throws {
        let src = try Self.app()
        var dead: [String] = []
        for (name, body) in Self.structs(src) {
            let lines = body.components(separatedBy: "\n")
            for line in lines {
                let t = line.trimmingCharacters(in: .whitespaces)
                guard t.hasPrefix("let "), t.contains(":"),
                      !t.contains("->"), !t.contains("@") else { continue }
                guard let prop = t.dropFirst(4).components(separatedBy: ":")
                        .first?.trimmingCharacters(in: .whitespaces),
                      !prop.isEmpty, !prop.contains(" ") else { continue }
                let uses = lines.filter {
                    $0.contains(prop) && $0.trimmingCharacters(in: .whitespaces) != t
                }.count
                if uses == 0 { dead.append("\(name).\(prop)") }
            }
        }
        #expect(dead.isEmpty,
                "these views accept data and never read it, so the caller believes it is shown and it is not: \(dead)")
    }

    /// **The companion check: a closure that is only ever called with a
    /// constant.** Not an error, but worth seeing — it usually means a
    /// parameter that wants to be a value.
    @Test("state is read as well as written")
    func stateIsRead() throws {
        let src = try Self.app()
        let decls = src.components(separatedBy: "\n").compactMap { line -> String? in
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.contains("@State"), t.contains(" var ") else { return nil }
            guard let after = t.range(of: " var ") else { return nil }
            return t[after.upperBound...].components(separatedBy: CharacterSet(charactersIn: " :="))
                .first?.trimmingCharacters(in: .whitespaces)
        }
        var writeOnly: [String] = []
        for name in Set(decls) where !name.isEmpty {
            // A read is any mention that is not `name =` and not the declaration.
            let mentions = src.components(separatedBy: "\n").filter {
                $0.contains(name) && !$0.contains("@State")
            }
            let reads = mentions.filter {
                let t = $0.trimmingCharacters(in: .whitespaces)
                return !t.hasPrefix("\(name) =") && !t.hasPrefix("\(name)=")
            }
            if mentions.count > 0 && reads.isEmpty { writeOnly.append(name) }
        }
        // **IT NAMES THEM NOW.** This failed with "writeOnly.isEmpty"
        // and nothing else, after a deletion orphaned two pieces of
        // state; finding which took re-implementing the test's own loop
        // in a scratch script. A check that knows the answer should say
        // it.
        let orphans = writeOnly.sorted().joined(separator: ", ")
        #expect(writeOnly.isEmpty, "\(orphans) — assigned and never read, so whatever sets it changes nothing")
    }
}
