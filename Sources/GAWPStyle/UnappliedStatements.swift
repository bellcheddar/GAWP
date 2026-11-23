// UnappliedStatements.swift — what a script asked for that this run cannot do.
//
// **A PLAIN `gawp-cli run script.gawp` SAID NOTHING ABOUT STATEMENTS IT HAD
// NOT APPLIED.** The notices lived inside `executeScript`, which runs only
// when `--out` is given, so:
//
//     $ gawp-cli run spin.gawp
//     ok — 2 statements, locale en-GB, 0 frozen
//
// for a script containing `spin the protein`, which a still figure cannot do.
// Running WITHOUT an export is exactly how someone checks a script before
// committing it, and that is the run that was silent. With `--export` the
// same script printed "spin not applied".
//
// This is the same shape as the 111-of-117 silent spec examples found earlier
// in the v1.2 audit: an instrument that only reports under a flag nobody
// passes when they are just looking.
//
// IT LIVES IN `GAWPStyle` because the rule is worth a test and neither
// `gawp-cli` nor `GAWPApp` can be imported by a test bundle. Both call it.
import Foundation
import GAWPGrammar

public enum UnappliedStatements {

    /// One notice: the statement, and why this run could not honour it.
    public struct Notice: Sendable, Equatable {
        public let verb: String
        public let reason: String
        public init(verb: String, reason: String) {
            self.verb = verb
            self.reason = reason
        }
    }

    /// What a STILL figure cannot do, whatever else the script contains.
    ///
    /// `spin` is the whole list today, and the list is the point: a verb
    /// added later that animation-only gets an entry here rather than
    /// silence.
    ///
    /// - `animating`: true when the caller can actually animate -- the app's
    ///   viewport can, a PNG cannot -- in which case there is nothing to
    ///   report.
    public static func forStill(script: [String],
                                animating: Bool = false) -> [Notice] {
        // Re-parsing is for the caller that holds rendered lines rather than
        // statements. `SceneState.script` is `[String]`; a `Script` hands
        // over `statements` already parsed, and that overload is preferred.
        forStill(statements: script.compactMap { try? Canon.parse($0) },
                 animating: animating)
    }

    public static func forStill(statements: [Statement],
                                animating: Bool = false) -> [Notice] {
        guard !animating else { return [] }
        var out: [Notice] = []
        for st in statements {
            if st.verb == .spin, !out.contains(where: { $0.verb == "spin" }) {
                // THE REASON NAMES THE PLACE IT DOES WORK. The previous
                // wording said "the Timeline workspace is post-v1
                // (BUILD.md §4)", which was true when written and stopped
                // being true the day trajectories landed -- the same stale
                // honesty as the rail's "lasso: not built" note that
                // outlived the lasso. A message a user believes and acts on
                // is worse wrong than absent.
                out.append(Notice(
                    verb: "spin",
                    reason: "a still figure cannot spin. It turns in the "
                        + "app's viewport, and `export … as movie` is the "
                        + "route to a moving file; everything else in this "
                        + "script was applied."))
            }
        }
        return out
    }

    /// Formatted the way the CLI prints every other notice: a padded tag,
    /// then the sentence.
    public static func lines(_ notices: [Notice]) -> [String] {
        notices.map { n in
            let tag = n.verb.padding(toLength: max(9, n.verb.count),
                                     withPad: " ", startingAt: 0)
            return "\(tag) not applied — \(n.reason)"
        }
    }
}
