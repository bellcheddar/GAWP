// OverlayLine.swift — what the one readout says, decided in one place.
//
// **FIVE FLOATING SURFACES BECOME ONE LINE.** Marc, 2026-11-25: *"I really
// want a single screen overlay that is context sensitive instead of separate
// panels"*. Fable's audit found that `INTERFACE.md` §6 already specifies it —
// the command capsule "expands upward into the utterance, the compiled
// canonical script echoed before anything runs, and a result card" — and the
// app does not do it: the echo and results are top-left, the selection is
// named in a bar across the top, and its verbs float over the molecule.
//
// So this adds no surface. It deletes the context bar, the selection
// popover, the inspector, the status overlay and the margin's annotation
// list, and gives their jobs to one 32 pt line above where you type.
//
// **IT IS A PURE FUNCTION, AND THAT IS THE POINT.** The hard part of a
// context-sensitive readout is not drawing it, it is deciding what wins when
// two things are live at once — and a decision made inside a SwiftUI body is
// one no test can reach. Everything here is strings in, strings out, in
// `GAWPStyle`, which the test bundles can import. `GAWPApp` is an executable
// target no test bundle can import, which is the same reason `ContextBar`
// lives here.
import Foundation

public enum OverlayLine {

    /// **THE PRIORITY LADDER.** Higher wins.
    ///
    /// The rule is COVERED, NOT CANCELLED: each context keeps its own
    /// lifetime, the line shows the highest live one, and when that one ends
    /// the one beneath it reappears unchanged. Nothing merges, and there is
    /// one deliberate exception — see `resolve`.
    public enum Level: Int, Sendable, Comparable {
        /// What is loaded. The resting state.
        case structure = 0
        /// What is selected, and the verbs that will act on it.
        case selection
        /// A number that was asked for.
        case result
        /// What the pointer is over.
        case pointer
        /// **WHAT A HELD MODIFIER DOES**, which is legend option 2 — Marc,
        /// 2026-12-17: *"The one line on modifier-hold, plus a generated
        /// help section"*.
        ///
        /// **ABOVE `pointer`, BELOW `tool`.** Holding ⇧ is a question the
        /// user asked and a hovered residue is something they merely did, so
        /// the question wins; an armed tool is a MODE, and a line that
        /// stopped saying "Measure from ARG 45" because a modifier was held
        /// would leave the user in a mode with nothing on screen to say so.
        /// A problem still outranks both: a failure is never covered by a
        /// hint about how to turn the figure.
        case navigation
        /// A tool is armed and the next click means something unusual.
        case tool
        /// Something did not run.
        case problem

        public static func < (a: Level, b: Level) -> Bool {
            a.rawValue < b.rawValue
        }
    }

    /// What sits at the trailing end of the line.
    public enum Controls: Sendable, Equatable {
        case none
        /// A problem, until the next act.
        case dismiss
        /// An armed tool, cancelled with Esc.
        case cancel
        /// **The four verbs, and ONLY beside a selection.**
        ///
        /// This is the invariant that makes the popover safe to delete: a
        /// verb is drawn only on the level whose subject is the noun it
        /// will write. There is therefore no state in which `Hide` sits
        /// beside something it would not hide — which is exactly the risk
        /// of moving verbs away from the thing they act on.
        case verbs
        /// A measurement's frozen record.
        case provenance
        /// **WHAT THE STRUCTURE ITSELF OFFERS**, at rest only.
        ///
        /// `Sites ▾` with its count, and `Contour ▾` when a map is open.
        /// Both in one case rather than two, because the line has one
        /// trailing slot and a structure can have both — modelling them
        /// separately is how the contour menu would go missing the first
        /// time a structure had sites as well.
        ///
        /// It nearly did: the contour menu lived on the deleted context bar
        /// and its test was the thing that noticed.
        case structure(sites: Int, hasMap: Bool)
    }

    public struct Line: Sendable, Equatable {
        public let level: Level
        /// The noun. Always literally the phrase the verbs would write.
        public let subject: String
        /// What is true of it. Truncates before the subject does.
        public let detail: String
        public let controls: Controls
        /// Warning colouring, for a problem only.
        public var isProblem: Bool { level == .problem }

        public init(level: Level, subject: String, detail: String,
                    controls: Controls) {
            self.level = level
            self.subject = subject
            self.detail = detail
            self.controls = controls
        }
    }

    // MARK: - what the app hands in

    /// A tool that changes what the next click means.
    public struct ArmedTool: Sendable, Equatable {
        /// `measure`, `lasso`, and so on — the word the rail shows.
        public let name: String
        /// The first operand, once it has been picked.
        public let firstPick: String?
        public init(name: String, firstPick: String? = nil) {
            self.name = name
            self.firstPick = firstPick
        }

        /// **WHAT THE TOOL VOLUNTEERS, BEFORE THE FIRST CLICK.**
        ///
        /// These were cards posted by `note(…)` — titled "Data", carrying a
        /// chip reading `computed · network`, a mode hint filed as a data
        /// result and pushed off screen by the next three cards. Here, so
        /// the sentence is in the same place as the rule about when it is
        /// shown, and so a test can read it.
        ///
        /// `between … and …`, NOT `from … to …`: the first version of the
        /// measure hint told the user a form the grammar refuses, so the
        /// one place the app volunteers syntax was the one place it was
        /// wrong. It parses now, and `OverlayLineTests` checks that it
        /// still does.
        public var opening: String {
            switch name {
            case "lasso":
                return "drag a loop round the residues you want"
            case "measure":
                return "click two residues"
            case "select":
                return "click a residue, or the background to clear"
            default:
                return "click the first residue"
            }
        }
    }

    /// What the pointer is over, in the figure or in the sequence row.
    public struct Pointed: Sendable, Equatable {
        public let label: String
        /// The criterion that found it, where there is one — a derived
        /// site carries `SG–SG ≤ 2.5 Å` and a residue carries nothing.
        public let evidence: String?
        public init(label: String, evidence: String? = nil) {
            self.label = label
            self.evidence = evidence
        }
    }

    /// A measurement that has been made.
    public struct Answered: Sendable, Equatable {
        /// `8.31 Å`, already formatted.
        public let value: String
        /// `distance, centroid to centroid · residue 10 – residue 30`.
        public let criteria: String
        /// **WHETHER THE `frozen` MARK IS TRUE OF THIS ANSWER.**
        ///
        /// §3: a measurement is a claim with a method attached, and the mark
        /// says the number was frozen into the script and will not drift.
        /// The app's other answers -- a fetch receipt, an import summary,
        /// the reason a line changed nothing -- are not records of anything
        /// and must not wear the mark. A chip that means "this is a dated
        /// claim" on a sentence that is not one is the kind of unattributed
        /// authority §3 decision ② exists to prevent.
        ///
        /// Defaulted so that the measurement call sites, which were the only
        /// ones when this type was written, say what they always said.
        public let isFrozen: Bool
        public init(value: String, criteria: String, isFrozen: Bool = true) {
            self.value = value
            self.criteria = criteria
            self.isFrozen = isFrozen
        }

        /// **A SENTENCE THE APP SAID, SPLIT WHERE IT ALREADY BREAKS.**
        ///
        /// The app's answers are sentences rather than numbers — "`colour
        /// the mutant by chain` changed nothing: nothing in this structure
        /// is called 'the mutant'" — and the line draws `value` large and
        /// semibold with `criteria` beside it in secondary. A whole sentence
        /// in the value truncates mid-clause and reads as a title; the
        /// claim in front and the reason beside it is the same shape a
        /// measurement already has, and is what §3 decision ② asks for.
        ///
        /// Split at the first `: ` or `. `, whichever comes first, when that
        /// leaves a head short enough to be a claim. Otherwise the sentence
        /// stands alone — a receipt like "Fetched 1ATP from RCSB · 1.2 MB"
        /// has no reason to give and must not be cut at a full stop that is
        /// part of a file name.
        ///
        /// Never frozen: these record nothing, so they wear no mark.
        public static func said(_ sentence: String) -> Answered {
            let head = [": ", ". "]
                .compactMap { sentence.range(of: $0) }
                .min { $0.lowerBound < $1.lowerBound }
            guard let cut = head,
                  sentence.distance(from: sentence.startIndex,
                                    to: cut.lowerBound) <= 70 else {
                return Answered(value: sentence, criteria: "", isFrozen: false)
            }
            return Answered(
                value: String(sentence[..<cut.lowerBound]),
                criteria: String(sentence[cut.upperBound...]),
                isFrozen: false)
        }
    }

    /// What the script has selected.
    public struct Selected: Sendable, Equatable {
        /// The phrase, exactly as the script says it.
        public let phrase: String
        /// `GLU · 9 atoms`, or `6 residues · 41 atoms`.
        public let detail: String
        /// **WHAT THE PHRASE RESOLVED TO, in a reader's words.**
        ///
        /// Marc, 2026-12-02: *"residue name in bottom panel should report
        /// the residue name for example, 'Residue GLU 170 of chain E 9
        /// atoms' for 1atp"*. `phrase` is the script's own `residue 170 of
        /// chain E` — what the grammar selects BY, and silent about which
        /// residue that is.
        ///
        /// Nil when there is nothing better to say than the phrase: a named
        /// selection, a whole chain, anything resolving to more than one
        /// residue. The line falls back to the phrase, which is what it has
        /// always shown.
        public let resolved: String?
        public init(phrase: String, detail: String,
                    resolved: String? = nil) {
            self.phrase = phrase
            self.detail = detail
            self.resolved = resolved
        }
    }

    /// What is loaded.
    public struct Loaded: Sendable, Equatable {
        public let name: String
        /// `ContextBar.provenance`, which already assembles this.
        public let provenance: String
        /// How many derived sites the structure has, for `Sites ▾`.
        public let siteCount: Int
        /// Whether a density map is open, for `Contour ▾`.
        public let hasMap: Bool
        public init(name: String, provenance: String, siteCount: Int,
                    hasMap: Bool = false) {
            self.name = name
            self.provenance = provenance
            self.siteCount = siteCount
            self.hasMap = hasMap
        }
    }

    /// **A HELD MODIFIER, OR THE FIRST LOAD.** Both say the same kind of
    /// thing on the same level, and both read their text off
    /// `NavigationBindings` — this carries the answer rather than deciding
    /// it, so the one table stays the only place a gesture is spelled.
    public struct Moving: Sendable, Equatable {
        /// What the modifier does, as `NavigationBindings` worded it.
        public let says: String
        /// The modifier being held, or nil for the once-at-first-load form.
        public let modifier: String?

        public init(says: String, modifier: String? = nil) {
            self.says = says
            self.modifier = modifier
        }
    }

    public struct Input: Sendable, Equatable {
        public var problem: String?
        /// **WHAT KIND OF PROBLEM IT IS**, in two or three words: `Not run`,
        /// `Out of scope`, `Not understood`, `Needs a criterion`.
        ///
        /// The line hard-coded `Not run` for all four, which is wrong about
        /// the one that matters most: a QUESTION is the app asking the user
        /// for a criterion -- "which chain?" -- and `Not run` reads as a
        /// refusal of something they asked for. `CommandLayer` has labelled
        /// its cards from the start and the label was read by `ResultCard`,
        /// which stopped being drawn when the status overlay went, so the
        /// distinction existed in the record and reached no reader.
        ///
        /// Defaulted, because a head is a label and not a sentence: an app
        /// that has nothing better to say than "Not run" still says it.
        public var problemHead: String?
        public var tool: ArmedTool?
        public var pointer: Pointed?
        public var navigation: Moving?
        public var result: Answered?
        public var selection: Selected?
        public var structure: Loaded?

        public init(problem: String? = nil, problemHead: String? = nil,
                    tool: ArmedTool? = nil,
                    pointer: Pointed? = nil, navigation: Moving? = nil,
                    result: Answered? = nil,
                    selection: Selected? = nil, structure: Loaded? = nil) {
            self.navigation = navigation
            self.problem = problem
            self.problemHead = problemHead
            self.tool = tool
            self.pointer = pointer
            self.result = result
            self.selection = selection
            self.structure = structure
        }
    }

    // MARK: - the decision

    /// **THE WHOLE RULE, IN ONE FUNCTION.**
    ///
    /// Nil when nothing is loaded: the viewport shows the drop hint and a
    /// line saying nothing would be furniture.
    ///
    /// The order is Marc's, decided on 2026-11-25 with the trade stated:
    ///
    ///   - **A problem beats everything.** It is the only state in which the
    ///     reader's belief about the scene is WRONG, and it lasts exactly
    ///     one act, so it can never become a permanent banner.
    ///   - **An armed tool beats the pointer and the selection.** It changes
    ///     what a click means. Showing `Hide` beside a selection while the
    ///     next click is a measurement pick would misdescribe the click.
    ///   - **The pointer beats the result and the selection.** Marc's call,
    ///     against the alternative: the reverse makes pointing useless
    ///     whenever anything is selected, which is nearly always. It is
    ///     safe because the selection keeps its halo on the molecule and its
    ///     band in the sequence row, so nothing is lost while you point —
    ///     only the line changes, and it changes back when you move away.
    ///   - **A result beats the selection.** The number was asked for. It
    ///     holds until the next act rather than on a timer, so it cannot
    ///     vanish while it is being copied.
    ///
    /// **THE ONE EXCEPTION**, and it is a merge rather than an override:
    /// with a measurement armed and one pick made, a hover fills the second
    /// slot. The line then previews exactly what the click will write, which
    /// is the only case where two live contexts are about the same act.
    public static func resolve(_ i: Input) -> Line? {
        if let problem = i.problem, !problem.isEmpty {
            let head = i.problemHead.flatMap { $0.isEmpty ? nil : $0 }
            return Line(level: .problem, subject: head ?? "Not run",
                        detail: problem, controls: .dismiss)
        }
        if let tool = i.tool {
            guard let first = tool.firstPick else {
                return Line(level: .tool, subject: tool.name.capitalized,
                            detail: tool.opening, controls: .cancel)
            }
            // The exception: the hover is the second operand, previewed.
            if let p = i.pointer {
                return Line(level: .tool,
                            subject: "\(tool.name.capitalized) "
                                   + "from \(first) → \(p.label)",
                            detail: "click to measure",
                            controls: .cancel)
            }
            return Line(level: .tool,
                        subject: "\(tool.name.capitalized) from \(first)",
                        detail: "click the second residue",
                        controls: .cancel)
        }
        if let m = i.navigation, !m.says.isEmpty {
            // **THE SUBJECT IS THE MODIFIER AND THE DETAIL IS WHAT IT DOES**,
            // which is the line's own shape: the subject is the thing, the
            // detail is what is true of it. At first load there is no
            // modifier to name, so the hint itself is the subject.
            guard let key = m.modifier else {
                return Line(level: .navigation, subject: m.says,
                            detail: "", controls: .none)
            }
            return Line(level: .navigation, subject: key,
                        detail: m.says, controls: .none)
        }
        if let p = i.pointer {
            return Line(level: .pointer, subject: p.label,
                        detail: p.evidence ?? "", controls: .none)
        }
        if let r = i.result {
            return Line(level: .result, subject: r.value,
                        detail: r.criteria,
                        controls: r.isFrozen ? .provenance : .none)
        }
        if let s = i.selection {
            // The reader's name for it when there is one, and the script's
            // own phrase when there is not. See `Selected.resolved`.
            return Line(level: .selection, subject: s.resolved ?? s.phrase,
                        detail: s.detail, controls: .verbs)
        }
        if let s = i.structure {
            let offers = s.siteCount > 0 || s.hasMap
            return Line(level: .structure, subject: s.name,
                        detail: s.provenance,
                        controls: offers
                            ? .structure(sites: s.siteCount,
                                         hasMap: s.hasMap)
                            : .none)
        }
        return nil
    }

    /// **WHETHER AN ACT CLEARS THE TOP LEVEL.**
    ///
    /// A problem and a result both last "until the next act", which is the
    /// only lifetime in the ladder that is not self-clearing — a pointer
    /// leaves, a tool completes, a selection is replaced. Saying what an act
    /// IS in one place stops two views disagreeing about whether a
    /// mouse-move counts.
    ///
    /// It does not: moving the pointer is how you read the line, and a
    /// result that vanished when you reached for the mouse could never be
    /// copied.
    public enum Act: Sendable, Equatable {
        case statement, edit, escape, click, pointerMove
    }

    public static func clears(_ act: Act) -> Bool {
        switch act {
        case .statement, .edit, .escape, .click: return true
        case .pointerMove: return false
        }
    }
}
