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
        /// What `measure` accepts. A closed set, so naming it in the prompt
        /// prevents a whole class of invented statement.
        public let measurables: [String]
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
                    measurables: GrammarVocabulary.measurables,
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
        /// The prompt the planner is given.
        ///
        /// **Nothing in this string may contain a concrete accession, residue
        /// number, chain id or ligand code that is not part of a legal worked
        /// example.** A few-shot prompt leaks its literals: an earlier version
        /// ended its example with `load 1abc`, and the planner copied that
        /// accession into a real plan — a fabricated identifier that parsed
        /// cleanly and would have loaded the wrong protein.
        ///
        /// The first fix removed the example's `load` line but explained the
        /// problem *inside the preamble*, naming the offending accession. That
        /// put it straight back into the model's context: the warning about the
        /// leak was itself a leak. The explanation therefore lives here, in a
        /// comment the model never sees, and `exampleIsLegalAndLeaksNothing`
        /// asserts the string stays clean.
        public var preamble: String {
            """
            You plan multi-step protein figures as GAWP canonical English.
            Emit ONLY canonical statements, one per line, no prose.

            Verbs: \(verbs.joined(separator: ", "))
            Entities: \(entities.joined(separator: ", "))
            Styles: \(styles.joined(separator: ", "))
            Colours: \(colours.joined(separator: ", "))
            Filters: \(filters.joined(separator: ", "))
            `measure` accepts ONLY: \(measurables.joined(separator: ", "))
            Named already: \(known.isEmpty ? "(nothing)" : known.joined(separator: ", "))

            Tools that can resolve facts for you:
            \(tools.map { "  \($0.name): \($0.resolves) → \($0.returns)" }
                .joined(separator: "\n"))

            A statement is VERB + ENTITY + modifiers. A style is never an
            entity: write `show the protein as cartoon`, never `show cartoon`.
            That one confusion was the planner's first real failure — the
            vocabulary lists were in context and it still used a style where an
            entity belongs, because a list of words does not show their SHAPE.

            Worked example, GRAMMAR.md §12.1's ligand-site figure:

              show the protein as cartoon in light grey, 60% transparent
              show ATP as sticks with yellow carbons
              show sidechains within 4.5 Å of ATP as sticks with cyan carbons
              measure hydrogen bonds between ATP and those sidechains
              look at ATP

            Note what the example teaches that a word list cannot: the entity
            comes straight after the verb, `as <style>` and `in <colour>` are
            modifiers that follow it, a filter like `within 4.5 Å of ATP`
            attaches to the entity, and a later step can refer back to an
            earlier selection.

            Shapes that are easy to get wrong, each one a mistake the planner
            has actually made:

              name a selection   `call that the pocket`      (NOT `label … as "pocket"`)
              refer back         `those sidechains`, `that`, `them`
              label something    `label the pocket`          (takes no `as`)
              distances          `5 Å`                       (NOT `5.0 Å`, not `angstroms`)

            NEVER write any of these. Each is a mistake the planner has
            actually made, and the grammar rejects all of them:

              label X as "Y"      ← there are NO QUOTED STRINGS in the language
              label X as Y        ← `label` takes no `as` at all
              show cartoon        ← a style is not an entity
              5.0 Å               ← write `5 Å`
              measure distances…  ← `measure` takes only the kinds listed above

            A name is bare words, introduced by `call that`. To label
            something, name the thing: `label residue 450`, `label the pocket`.

            FILTERS CHAIN BY JUXTAPOSITION. They intersect by sitting next to
            each other — there is no `and`, no `that`, no `that are`:

              select residues named HIS within 3 Å of metals     ← right
              select residues named HIS that are within 3 Å …    ← wrong
              select residues named HIS and within 3 Å …         ← wrong

            IF YOU NEED A FACT YOU DO NOT HAVE, ASK. Write a single line
            beginning `ask:` and nothing else:

              ask: which residues form the catalytic triad?

            Asking is a CORRECT answer, not a failure. A plan that guesses a
            residue number is worse than no plan, because it looks right and is
            not. Phrases like "the active site", "the catalytic triad" or "the
            binding pocket" are not grammar — they are facts about a particular
            structure. Either express them as a filter you can actually write
            (`within 4.5 Å of ATP`) or ask.

            A NAME MUST BE DEFINED BEFORE IT IS USED, in an earlier step. Steps
            run in order, so this is wrong:

              show the pocket as sticks            ← nothing has defined it

            and this is right:

              select sidechains within 4.5 Å of ATP
              call that the pocket
              show the pocket as sticks with cyan carbons

            Only the names listed above as "Named already" exist without a
            `call that` step of your own.

            Never invent a residue number, chain id, ligand code OR PDB
            ACCESSION. If a step needs one you do not have, ask for it instead
            of guessing.

            Do not emit a `load` step at all unless the request names a
            specific structure. The example above deliberately has none, because
            a few-shot example leaks its literals: an accession written here
            would be copied into a real plan, where it would parse cleanly and
            load the wrong protein.
            """
        }
    }

    /// A step the planner wrote non-canonically, with what the grammar made
    /// of it.
    public struct Normalisation: Sendable, Equatable {
        public let from: String
        public let to: String
        public init(from: String, to: String) {
            self.from = from
            self.to = to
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

        /// Steps the planner wrote non-canonically, and what they became.
        ///
        /// Kept so planner drift is VISIBLE. A plan with many of these is
        /// working, but its prompt is not teaching the vocabulary well — and
        /// that is worth seeing rather than silently absorbing.
        public var normalised: [Normalisation] = []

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
            // **THE PLAN IS A FOURTH CONSUMER, AND IT IS THE ONE THAT WOULD
            // HAVE BEEN MISSED.** A step's line is canonical, but canonical
            // is exactly what a supplied default produces — `rotate 180
            // degrees` becomes `turn the view 180 degrees about y` and the
            // note is the only thing that says the axis was not the user's.
            // **AND IT READS THE STATEMENT, NOT THE LINE.** The first
            // version of this re-parsed `$0.line` — which is
            // `statement.render()`, already canonical, with every default
            // ALREADY APPLIED. Parsing it back supplies nothing, so the
            // notes were always empty: a no-op wearing a fix's comment, on
            // the exact path this comment claims to be protecting. The
            // statement is right here and carries them.
            return steps.map {
                CommandLayer.Echo(utterance: request, lines: [$0.line],
                                  problem: nil, authoredWith: authoredWith,
                                  notes: $0.statement.supplied)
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
        // Names the PLAN defines, which grow as its steps are read.
        //
        // This was a real bug, and it made the most natural multi-step shape
        // impossible: `known` was a `let`, so a `call that the pocket` step
        // never made `the pocket` available to a later step, and every plan
        // that defined and then used a name was rejected. The worked example in
        // the preamble demonstrates exactly that shape, so the planner was
        // following its instructions and being refused for it.
        //
        // `Session.execute` already does this at RUN time — `names[name] =
        // prior` on a `.call` verb — so the planner was simply not modelling
        // the semantics the runtime has. Mirrored here rather than reimplemented
        // differently.
        var known = known
        let lines = raw.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        var steps: [Step] = []
        var rationale: String?
        var normalised: [Normalisation] = []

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
            // NORMALISE, do not reject.
            //
            // This guard used to fail the whole plan when a step parsed but was
            // not already canonical. It was defensible — the planner is handed
            // the exact vocabulary, so `gray` for `grey` means it ignored its
            // instructions — but the failure mode was wrong: a four-step plan
            // was discarded because one distance came back as `5.0 Å` instead
            // of `5 Å`. The user got nothing, for a difference the parser had
            // already resolved.
            //
            // `LLM.md` §3 settles it: the planner "only decides WHAT, with the
            // grammar and translator guaranteeing syntax". Normalising IS the
            // grammar guaranteeing syntax. And the user reviews the canonical
            // rendering either way, so normalising never shows them something
            // worse than rejection would have — it shows them something.
            //
            // The diagnostic value is kept rather than discarded: each
            // normalisation is recorded, so planner drift stays visible instead
            // of being silently absorbed.
            if s.render() != line {
                normalised.append(Normalisation(from: line, to: s.render()))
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
            // A `call that <name>` step defines that name for the steps after
            // it, exactly as `Session.execute` does.
            if s.verb == .call, let name = s.object?.text {
                known.insert(name)
            }
            steps.append(Step(statement: s,
                              rationale: rationale ?? "no rationale given"))
            rationale = nil
        }

        guard !steps.isEmpty else {
            return Plan(request: request, steps: [],
                        problem: .notUnderstood(raw), authoredWith: model)
        }
        var plan = Plan(request: request, steps: steps, problem: nil,
                        authoredWith: model)
        plan.normalised = normalised
        return plan
    }
}
