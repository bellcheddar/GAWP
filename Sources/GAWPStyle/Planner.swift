// Task 3.13 — the planner. `LLM.md` §2 job ③, §3.
//
// Off-the-shelf 24–30B general instruct at 4-bit (~17 GB), loaded on demand, no
// fine-tune. §2 says why no training is needed: "the translator already
// guarantees syntax; the planner only decides *what*, with the grammar and tool
// schemas in context."
//
// The acceptance criterion is "multi-step request yields a reviewable script,
// never direct mutation", and that is the whole design. A planner is the most
// dangerous component in the system: it is the one asked open-ended questions,
// it is the largest model, and it is the only one whose output is a SEQUENCE —
// so a mistake is not one wrong line but a whole figure built on a wrong
// premise, each line individually plausible.
//
// Three structural consequences:
//
//  1. `Plan` has no `apply`. It cannot reach the scene. The only way a plan
//     becomes state is `approve()`, which hands back echoes that the command
//     layer then runs — the same echo-before-run path a typed utterance takes.
//     The planner gets no privileged channel.
//  2. EVERY line is validated as canonical before the plan is even shown. A
//     24B model with the grammar in context will still occasionally emit
//     something the parser merely tolerates, and a plan that half-parses is
//     worse than one that is rejected, because the user approves the readable
//     part and inherits the rest.
//  3. The plan carries its RATIONALE per step. §6 of INTERFACE.md requires
//     provenance chips on every factual claim; for a planner the claim being
//     made is "this step belongs in your figure", and a step that cannot say
//     why is a step nobody can review.

import Foundation
import GAWPGrammar

public struct Planner: Sendable {

    /// What the planner is told. §2: "the grammar and tool schemas in context".
    ///
    /// Built here rather than hand-written into a prompt so it cannot drift
    /// from the real vocabulary — the same reason the corpus generator reads
    /// `GrammarVocabulary` instead of carrying its own copy.
    public struct Context: Sendable {
        public let verbs: [String]
        public let entities: [String]
        public let styles: [String]
        public let colours: [String]
        public let filters: [String]
        /// Tool schemas: what can be resolved and by which resolver. §2 job ②
        /// is deliberately NOT a model job, so the planner is told what it may
        /// ask for rather than invited to recall facts.
        public let tools: [ToolSchema]
        /// Names that already exist in the session.
        public let known: [String]

        public struct ToolSchema: Sendable, Equatable {
            public let name: String
            public let resolves: String
            public let returns: String
            public init(name: String, resolves: String, returns: String) {
                self.name = name
                self.resolves = resolves
                self.returns = returns
            }
        }

        public static func current(known: [String] = []) -> Context {
            Context(verbs: GrammarVocabulary.verbs,
                    entities: GrammarVocabulary.entities,
                    styles: GrammarVocabulary.styles,
                    colours: GrammarVocabulary.hues,
                    filters: GrammarVocabulary.filterKeywords,
                    tools: [
                        ToolSchema(name: "sifts", resolves: "PDB ↔ UniProt numbering",
                                   returns: "a residue mapping"),
                        ToolSchema(name: "dssp", resolves: "secondary structure",
                                   returns: "per-residue H/E/C"),
                        ToolSchema(name: "sasa", resolves: "solvent accessibility",
                                   returns: "per-residue Å²"),
                        ToolSchema(name: "contacts", resolves: "interatomic contacts",
                                   returns: "atom pairs with distances"),
                    ],
                    known: known)
        }

        /// The prompt preamble. Deliberately states the planner's limits as
        /// well as its vocabulary: it must not invent residue numbers, because
        /// §2 job ② exists precisely so that no model is asked to recall
        /// domain facts.
        public var preamble: String {
            """
            You plan multi-step protein figures as GAWP canonical English.
            Emit ONLY canonical statements, one per line, no prose.

            Verbs: \(verbs.joined(separator: ", "))
            Entities: \(entities.joined(separator: ", "))
            Styles: \(styles.joined(separator: ", "))
            Colours: \(colours.joined(separator: ", "))
            Filters: \(filters.joined(separator: ", "))
            Named already: \(known.isEmpty ? "(nothing)" : known.joined(separator: ", "))

            Tools that can resolve facts for you:
            \(tools.map { "  \($0.name): \($0.resolves) → \($0.returns)" }
                .joined(separator: "\n"))

            Never invent a residue number, chain id or ligand code. If a step
            needs one you do not have, ask for it instead of guessing.
            """
        }
    }

    /// One reviewable step.
    public struct Step: Sendable, Equatable {
        public let statement: Statement
        /// Why this step is here. A step that cannot say why cannot be
        /// reviewed.
        public let rationale: String
        public var line: String { statement.render() }
    }

    /// A reviewable script. NO `apply` — it cannot reach the scene.
    public struct Plan: Sendable, Equatable {
        public let request: String
        public let steps: [Step]
        /// Set when the planner declined, which is an answer, not a failure.
        public let problem: Problem?
        /// The planner model, for the §7 stamp. A plan always has one: unlike
        /// canonical input, a plan is by definition authored.
        public let authoredWith: String

        public enum Problem: Sendable, Equatable {
            /// A step needed a fact the planner was told not to invent.
            case needsFact(String)
            case notUnderstood(String)
            case refused(String)
            /// The planner emitted a line that is not canonical. Reported with
            /// the line, because a plan that half-parses is worse than one
            /// rejected: the user approves the readable part and inherits the
            /// rest.
            case invalidStep(String, reason: String)
        }

        public var isReviewable: Bool { problem == nil && !steps.isEmpty }
        public var script: [String] { steps.map(\.line) }

        /// The ONLY route from a plan to the scene: echoes for the command
        /// layer to run, exactly as a typed utterance would produce. The
        /// planner gets no privileged channel.
        public func approve() -> [CommandLayer.Echo] {
            guard isReviewable else { return [] }
            return steps.map {
                CommandLayer.Echo(utterance: request, lines: [$0.line],
                                  problem: nil, authoredWith: authoredWith)
            }
        }
    }

    /// The model. Injected, so the ~17 GB 4-bit checkpoint is a deployment
    /// concern rather than a dependency of the logic — and so this is testable
    /// without it.
    public typealias Complete = @Sendable (_ prompt: String) -> String?

    public let model: String
    public let context: Context
    private let complete: Complete

    public init(model: String, context: Context, complete: @escaping Complete) {
        self.model = model
        self.context = context
        self.complete = complete
    }

    /// Produces a plan. Never touches the scene — there is no scene parameter.
    public func plan(_ request: String) -> Plan {
        let trimmed = request.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            return Plan(request: request, steps: [],
                        problem: .notUnderstood("say what the figure should show"),
                        authoredWith: model)
        }
        let prompt = context.preamble + "\n\nRequest: " + trimmed + "\n"
        guard let raw = complete(prompt) else {
            return Plan(request: request, steps: [],
                        problem: .notUnderstood(trimmed), authoredWith: model)
        }
        return Self.parse(raw, request: request, model: model,
                          known: Set(context.known))
    }

    /// Parses and VALIDATES the planner's output.
    static func parse(_ raw: String, request: String, model: String,
                      known: Set<String>) -> Plan {
        let lines = raw.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        var steps: [Step] = []
        var rationale: String?

        for line in lines {
            if line.hasPrefix("ask:") {
                return Plan(request: request, steps: [],
                            problem: .needsFact(String(line.dropFirst(4))
                                .trimmingCharacters(in: .whitespaces)),
                            authoredWith: model)
            }
            if line.hasPrefix("refuse:") {
                return Plan(request: request, steps: [],
                            problem: .refused(String(line.dropFirst(7))
                                .trimmingCharacters(in: .whitespaces)),
                            authoredWith: model)
            }
            // A `#` line is the rationale for the step that follows it.
            if line.hasPrefix("#") {
                rationale = String(line.dropFirst())
                    .trimmingCharacters(in: .whitespaces)
                continue
            }
            guard let s = try? Canon.parse(line) else {
                return Plan(request: request, steps: [],
                            problem: .invalidStep(line, reason: "does not parse"),
                            authoredWith: model)
            }
            guard s.render() == line else {
                return Plan(request: request, steps: [],
                            problem: .invalidStep(
                                line, reason: "not canonical — parses as "
                                            + "\"\(s.render())\""),
                            authoredWith: model)
            }
            // The same check the command layer makes: a bare name the session
            // does not know is not executable, and a plan built on one would
            // produce an empty selection at run time.
            guard CommandLayer.resolves(s, known: known) else {
                return Plan(request: request, steps: [],
                            problem: .invalidStep(
                                line, reason: "refers to \"\(s.object?.text ?? "")\", "
                                            + "which nothing has defined"),
                            authoredWith: model)
            }
            steps.append(Step(statement: s,
                              rationale: rationale ?? "no rationale given"))
            rationale = nil
        }

        guard !steps.isEmpty else {
            return Plan(request: request, steps: [],
                        problem: .notUnderstood(raw), authoredWith: model)
        }
        return Plan(request: request, steps: steps, problem: nil,
                    authoredWith: model)
    }
}
