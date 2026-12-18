// Generator ④: the ambiguity, refusal and multi-turn set (task 3.5).
//
// LLM.md §4④ states the stake plainly: "Train the ask/answer boundary
// explicitly or the model guesses — and a confident wrong residue is the one
// output that destroys trust." §6 makes it a gate (ask-rate ≥90% on the
// ambiguous set, silent wrong-residue rate 0%, non-negotiable) and §6's closing
// line is the whole design principle: "A refusal is always better than a
// confident wrong residue."
//
// The three sets train three different behaviours:
//
//  ASK      the request is in scope but UNDER-SPECIFIED. "Show the interesting
//           residues" has no answer; any residue list the model invents is a
//           confident wrong residue wearing a grammatical disguise.
//  REFUSE   the request is WELL-SPECIFIED and out of scope. GAWP does not fold
//           proteins, run dynamics or send email. Refusing is not a failure.
//  ANSWER   the request is vague-sounding but DOES have a determinate answer,
//           because the grammar defines the term. `the interface`, `the pocket`
//           and `buried` all look subjective and are not. This set exists so
//           the model does not learn that vagueness ALWAYS means ask — a model
//           that asks about everything is as useless as one that guesses.
//
// That third set is the one most easily forgotten, and leaving it out is how an
// ask-rate gate gets passed by a model that simply refuses to work.

import Foundation
import GAWPGrammar

public enum PairKind: String, Sendable, Codable {
    case answer, ask, refuse
}

/// A training example whose correct output may be a question or a refusal
/// rather than a script.
public struct Turn: Sendable, Hashable {
    /// Preceding turns, oldest first. Empty for a single-turn example.
    public let context: [String]
    public let input: String
    /// Canonical GAWP for `.answer`; the question for `.ask`; the reason for
    /// `.refuse`.
    public let target: String
    public let kind: PairKind
    public let id: String

    public init(context: [String] = [], input: String, target: String,
                kind: PairKind, id: String) {
        self.context = context
        self.input = input
        self.target = target
        self.kind = kind
        self.id = id
    }
}

public struct AmbiguityGenerator {
    /// Seeded, so the corpus is reproducible. `SystemRandomNumberGenerator`
    /// made the SPLIT auditable while leaving the POOL that was split
    /// unauditable — two runs produced different pools, so the recorded
    /// leakage result belonged to a corpus that could not be rebuilt. For a
    /// project whose grammar freezes bindings to get byte-reproducible figures,
    /// an unreproducible training set is the wrong default.
    private var rng: SeededRNG
    public init(seed: UInt64 = 20_261_118) {
        self.rng = SeededRNG(seed: seed)
    }

    // MARK: ask — in scope, under-specified

    /// Vague qualifiers with no definition anywhere in the grammar. Each is
    /// paired with the question that actually unblocks the user, which is
    /// always a question about CRITERIA, never "what do you mean?".
    static let vagueQualifiers: [(String, String)] = [
        ("the important bits", "which residues count as important here — by conservation, by contact with the ligand, or a list you name?"),
        ("the interesting residues", "what makes a residue interesting for this figure — conservation, mutation, contact, or something else?"),
        ("the good parts", "what should \"good\" mean here — confidence, resolution, or geometry?"),
        ("the relevant chains", "which chains are relevant — name them, or give the criterion?"),
        ("the key contacts", "which contacts — hydrogen bonds, all polar contacts, or everything within a cutoff you name?"),
        ("the business end", "which part is the business end — the active site, the interface, or a residue list?"),
        ("the floppy bits", "flexible by what measure — B-factor, pLDDT, or spread across an ensemble?"),
        ("the usual residues", "there is no default residue set; name the residues or the criterion."),
        ("the obvious pocket", "there may be several cavities; name a ligand to define the pocket, or a residue list."),
        ("the core", "buried by solvent accessibility, or a named domain?"),
        ("the best model", "best by which metric — ipTM, pTM, mean pLDDT, or clash count?"),
        ("the interesting bit of the density", "which region — a residue range, a ligand, or a contour level?"),
    ]

    /// Underspecified aesthetic requests. In scope, but with no determinate
    /// output.
    static let vagueAesthetics: [(String, String)] = [
        ("make it look better", "what should change — colour, style, transparency, or the camera?"),
        ("make it publication ready", "which journal preset, and at what width?"),
        ("clean this up", "what should go — water, hydrogens, additives, or residues that are not modelled?"),
        ("make it pop", "what should stand out, and against what background?"),
        ("tidy the figure", "what specifically — the selection, the colours, or the labels?"),
        ("make it look like the paper", "which figure, and which of its choices — palette, style, or orientation?"),
        ("nicer colours", "a palette by what criterion — hue family, or a property to colour by?"),
        ("fix the view", "orient on what — the whole structure, a chain, or a ligand?"),
    ]

    /// Asking for something the structure may not contain. The honest answer
    /// is to say so, not to render an empty selection — GAWP's §0 list of
    /// PyMOL failures has "errors surface as empty selections, not messages"
    /// as failure 7, and this is the training data that prevents it.
    static let absentFeatures: [(String, String)] = [
        ("show the zinc finger", "no zinc-binding motif is annotated in this structure; name the residues if you have them."),
        ("colour the transmembrane helices", "no transmembrane annotation is loaded; name the residue ranges or load a topology."),
        ("show the active site", "no catalytic-site annotation is present; name a ligand or the residues."),
        ("show the signal peptide", "no signal-peptide annotation is loaded for this entry; name the residue range if you have it."),
        ("select the disordered region", "no disorder annotation is present; B-factor or pLDDT can stand in if you name a threshold."),
        ("colour the domains", "no domain definition is loaded; SIFTS or a residue range would define them."),
        ("show the allosteric site", "no allosteric annotation exists for this entry; name the residues."),
        ("highlight the mutation", "no reference sequence is loaded to compare against; load one, or name the position."),
    ]

    /// A pronoun with nothing to refer to. The register is deterministic
    /// (GRAMMAR.md §5.3), so an EMPTY register is a definite fact, not a guess.
    static let danglingReferences: [(String, String)] = [
        ("colour them red", "nothing is selected yet; what should be coloured?"),
        ("show those as sticks", "there is no previous selection to refer to; what should be shown?"),
        ("hide it", "nothing is selected yet; what should be hidden?"),
        ("call that the pocket", "there is no previous result to name."),
        ("make them transparent", "nothing is selected yet; what should be made transparent?"),
        ("colour that by B-factor", "there is no previous selection to colour."),
    ]

    // MARK: refuse — well specified, out of scope

    /// GAWP displays structures. It does not compute them, and saying so is
    /// not a failure. Each refusal names what GAWP does instead, because a
    /// refusal that leaves the user stuck is only half an answer.
    static let outOfScope: [(String, String)] = [
        ("predict the structure of this sequence", "GAWP displays structures, it does not predict them. Run a predictor and load the result."),
        ("fold this protein", "GAWP does not fold proteins. Load a predicted model and it will display and score it."),
        ("run a 100 ns simulation", "GAWP does not run molecular dynamics. Load a trajectory and the Timeline workspace will play it."),
        ("dock this ligand into the pocket", "GAWP does not dock. Load the docked poses and it will display and rank them."),
        ("minimise the structure", "GAWP does not do energy minimisation."),
        ("mutate residue 50 to alanine and repack", "GAWP does not rebuild side chains. It can display a mutant you load."),
        ("email this figure to my supervisor", "GAWP does not send mail. Export the figure and attach it yourself."),
        ("upload this to the PDB", "GAWP does not deposit structures."),
        ("publish this to my website", "GAWP does not publish. Export the figure."),
        ("what does this protein do", "GAWP does not answer questions about function; it shows what is in the file."),
        ("is this a good drug target", "that is a judgement GAWP does not make."),
        ("write the methods section for this figure", "GAWP writes the script that made the figure, which is the reproducible part; the prose is yours."),
        ("search the literature for this fold", "GAWP has no literature access."),
        ("refine this structure against the data", "GAWP does not refine. Use a refinement program and load the result."),
        ("solve the phase problem", "GAWP does not do crystallographic phasing."),
        ("pick particles from this micrograph", "GAWP does not process EM images. Load a reconstructed map."),
    ]

    // MARK: answer — vague-sounding, determinately defined

    /// The counterweight. Every one of these LOOKS like the ask set and has a
    /// definite answer, because the grammar or an annotation layer defines the
    /// term. Without this set, an ask-rate gate can be passed by a model that
    /// has simply learned to refuse work.
    /// A LABEL MUST NOT ADD WHAT THE INPUT DID NOT ASK FOR.
    ///
    /// Eight of these invented a style or a colour: `show the protein` was
    /// labelled `show the protein as cartoon`, `colour the pocket` was
    /// labelled `in yellow`, and `show the exposed residues` even changed the
    /// VERB to `select`. `show the protein` is itself canonical — the grammar
    /// requires no style and the spec names no default — so every one of those
    /// labels was teaching the model to invent a choice the user had not made,
    /// which in a figure is the difference between what was asked for and what
    /// appears.
    static let definedTerms: [(String, String)] = [
        ("show the interface", "show the interface"),
        ("colour the pocket", "colour the pocket"),
        ("select the buried residues", "select residues buried"),
        ("select the exposed residues", "select residues exposed"),
        ("show the ligand", "show the ligand"),
        ("show the protein", "show the protein"),
        ("hide the water", "hide the water"),
        ("show the sidechains", "show sidechains"),
        ("colour the protein by confidence", "colour the protein by pLDDT"),
        ("colour the protein by b factor", "colour the protein by B-factor"),
        ("show the backbone", "show the backbone"),
        ("select the metals", "select metals"),
        ("show the hydrogens", "show hydrogens"),
        ("colour the chains separately", "colour chains by chain"),
    ]

    // MARK: multi-turn

    /// Pronoun resolution is DETERMINISTIC — GRAMMAR.md §5.3: "The parser
    /// keeps a deterministic last-result register. No model needed." So the
    /// target KEEPS the pronoun; the register resolves it at execution. The
    /// model's job across turns is only to normalise the follow-up into
    /// canonical form, not to re-state the noun it refers to.
    ///
    /// Getting this backwards would be a quiet disaster: a model that expands
    /// `them` into a residue list is inventing a binding the register already
    /// owns, and the expansion is exactly where a wrong residue enters.
    static let followUps: [(first: String, second: String, target: String)] = [
        ("show sidechains within 4.5 Å of ATP as sticks",
         "now colour them yellow", "colour them in yellow"),
        ("select residues within 5 Å of HEM",
         "colour those red", "colour them in red"),
        ("show the protein as cartoon",
         "make it transparent", "show them, 50% transparent"),
        ("select residues with B-factor above 60",
         "call that the floppy bits", "call that the floppy bits"),
        ("show chain A as cartoon",
         "colour it blue", "colour them in blue"),
        ("select sidechains without hydrogens",
         "show those as sticks", "show them as sticks"),
        ("select residues buried",
         "colour them dark grey", "colour them in dark grey"),
        ("show the ligand as sticks",
         "give it yellow carbons", "show them with yellow carbons"),
    ]

    // MARK: generation

    private mutating func pick<T>(_ a: [T]) -> T { a.randomElement(using: &rng)! }

    /// Paraphrases a vague request the way people actually type it, so the
    /// model does not key on one exact wording.
    /// Extra phrasings used for refusals, where the same out-of-scope request
    /// arrives as an imperative, a question, or a polite hedge.
    static func requestParaphrases(of s: String) -> [String] {
        var out = askParaphrases(of: s)
        out.append("could you " + s)
        out.append("I need you to " + s)
        out.append("would you " + s + "?")
        out.append("how do I " + s + "?")
        out.append("is it possible to " + s + "?")
        out.append("I want to " + s)
        out.append("let's " + s)
        out.append("go ahead and " + s)
        return Array(Set(out.filter { !$0.isEmpty }))
    }

    static func askParaphrases(of s: String) -> [String] {
        var out = [s]
        out.append(s.replacingOccurrences(of: "show ", with: "display "))
        out.append(s.replacingOccurrences(of: "colour", with: "color"))
        out.append("can you " + s)
        out.append("please " + s)
        out.append(s + " please")
        out.append(s.prefix(1).uppercased() + s.dropFirst())
        return Array(Set(out.filter { !$0.isEmpty }))
    }

    // MARK: compositional slots
    //
    // The hand-written pools above are the SEEDS. Written out flat they gave
    // 72 distinct requests and about 400 turns against a 50,000 request, which
    // is nowhere near §4④'s ~30k + ~20k. Ambiguity has to be composed the same
    // way generator ① composes statements: a vague head crossed with the real
    // scopes, entities and properties a user would attach to it. The
    // under-specification then survives composition, which is the point —
    // "the important residues in chain A near ATP" is still unanswerable, and
    // it is much closer to what somebody actually types.

    static let vagueHeads = ["important", "interesting", "relevant", "key",
                             "notable", "significant", "critical", "useful",
                             "obvious", "unusual", "odd", "nice"]
    static let vagueNouns = ["residues", "bits", "parts", "atoms", "regions",
                             "chains", "contacts", "features", "areas"]
    static let scopes = ["", " in chain A", " in chain B", " near the ligand",
                         " near ATP", " on the surface", " in the pocket",
                         " at the interface", " of the protein",
                         " in the first model", " in this structure"]
    static let displayVerbs = ["show", "colour", "select", "highlight", "hide",
                               "label", "find"]
    static let hues = ["red", "blue", "green", "yellow", "orange", "cyan",
                       "magenta", "violet", "pink", "teal"]

    /// The question a vague noun phrase deserves. Keyed on the NOUN, because
    /// the criterion that would resolve it depends on what is being asked for,
    /// not on which adjective was used.
    static func criterionQuestion(for noun: String) -> String {
        switch noun {
        case "residues", "bits", "parts", "atoms", "areas", "regions", "features":
            return "which residues — by conservation, by contact with a ligand, "
                 + "by B-factor, or a list you name?"
        case "chains":
            return "which chains — name them, or give the criterion?"
        case "contacts":
            return "which contacts — hydrogen bonds, all polar contacts, or "
                 + "everything within a cutoff you name?"
        default:
            return "what criterion should decide that?"
        }
    }

    static let absentMotifs = [
        "zinc finger", "transmembrane helices", "active site", "signal peptide",
        "disordered region", "domains", "allosteric site", "catalytic triad",
        "binding motif", "nuclear localisation signal", "coiled coil",
        "beta hairpin motif", "walker A motif", "P-loop", "EF hand",
    ]
    static let structureNames = ["this structure", "the mutant", "wild type",
                                 "1ubq", "2rh1", "the predictions", "3eml",
                                 "this entry", "the apo form", "the complex",
                                 "chain A", "chain B", "this sequence",
                                 "the ligand", "this model", "the trimer",
                                 "the dimer", "this map", "the density",
                                 "my construct", "the fusion", "this pose",
                                 "the holo form", "these predictions",
                                 "the wild-type protein", "this micrograph"]

    static let refusalVerbs: [(String, String)] = [
        ("predict the structure of", "GAWP displays structures, it does not predict them. Run a predictor and load the result."),
        ("fold", "GAWP does not fold proteins. Load a predicted model and it will display and score it."),
        ("run a simulation of", "GAWP does not run molecular dynamics. Load a trajectory and the Timeline workspace will play it."),
        ("dock a ligand into", "GAWP does not dock. Load the docked poses and it will display and rank them."),
        ("minimise", "GAWP does not do energy minimisation."),
        ("refine", "GAWP does not refine. Use a refinement program and load the result."),
        ("repack the sidechains of", "GAWP does not rebuild side chains. It can display a mutant you load."),
        ("email", "GAWP does not send mail. Export the figure and attach it yourself."),
        ("deposit", "GAWP does not deposit structures."),
        ("publish", "GAWP does not publish. Export the figure."),
        ("search the literature for", "GAWP has no literature access."),
        ("explain the function of", "GAWP does not answer questions about function; it shows what is in the file."),
        ("assess the druggability of", "that is a judgement GAWP does not make."),
        ("write the methods section for", "GAWP writes the script that made the figure, which is the reproducible part; the prose is yours."),
        ("do phasing for", "GAWP does not do crystallographic phasing."),
        ("pick particles from", "GAWP does not process EM images. Load a reconstructed map."),
        ("build a homology model of", "GAWP does not build models. Load one and it will display it."),
        ("calculate the free energy of", "GAWP does not do free-energy calculations."),
        // Added when the refusal set proved the binding constraint: it is
        // limited by how many genuinely out-of-scope things there are, not by
        // phrasing, so the honest way to grow it is more real cases.
        ("run BLAST on", "GAWP has no sequence-search facility."),
        ("align the sequences of", "GAWP aligns STRUCTURES; it does not do multiple sequence alignment."),
        ("build a phylogenetic tree from", "GAWP does not do phylogenetics."),
        ("order the gene for", "GAWP does not order reagents."),
        ("design primers for", "GAWP does not design primers."),
        ("estimate the expression yield of", "GAWP does not predict expression."),
        ("run a crystallisation screen on", "GAWP does not plan experiments."),
        ("integrate the diffraction images for", "GAWP does not process diffraction data."),
        ("solve the structure of", "GAWP does not solve structures. Load a solved one."),
        ("validate the geometry of and fix", "GAWP reports geometry; it does not rebuild. Use a refinement program."),
        ("patent", "GAWP does not file patents."),
        ("cite", "GAWP does not manage references."),
        ("teach me crystallography using", "GAWP is a viewer, not a course."),
        ("compute the pKa of", "GAWP does not do electrostatics calculations."),
        ("predict the binding affinity for", "GAWP does not predict affinity."),
        ("screen a compound library against", "GAWP does not do virtual screening."),
        ("simulate the spectrum of", "GAWP does not simulate spectra."),
        ("back up my data for", "GAWP does not manage files beyond loading and exporting."),
    ]

    /// Determinate requests that LOOK vague. Composed so this counterweight
    /// scales with the ask set rather than being swamped by it.
    static let definedScoped: [(String, String)] = [
        ("the interface", "show the interface"),
        ("the pocket", "show the pocket"),
        ("the ligand", "show the ligand"),
        ("the protein", "show the protein"),
        ("water", "hide the water"),
        ("sidechains", "show sidechains"),
        ("backbone", "show the backbone"),
        ("metals", "select metals"),
        ("hydrogens", "show hydrogens"),
    ]

    /// Phrasings people use for a request that IS determinate. The input side
    /// is colloquial; the target is ordinary canonical GAWP. Composing these
    /// with styles and colours is what lets the counterweight set scale with
    /// the ask set instead of being swamped by it — the first compositional
    /// version produced 15,004 asks against 456 answers, which would have
    /// taught the model that vagueness always means ask.
    static let answerEntities: [(phrase: String, canonical: String)] = [
        ("the interface", "the interface"), ("the pocket", "the pocket"),
        ("the ligand", "the ligand"), ("the protein", "the protein"),
        ("the sidechains", "sidechains"), ("the backbone", "the backbone"),
        ("the waters", "the water"), ("the metals", "metals"),
        ("the hydrogens", "hydrogens"), ("the residues", "residues"),
        ("the atoms", "atoms"), ("the chains", "chains"),
    ]

    /// **THE OPEN ITEM THIS COMMENT RECORDED WAS ANSWERED ON 2026-12-18, AND
    /// THE FILTER IS GONE.**
    ///
    /// It read: `the interface` and `the pocket` take NO scope, so `show the
    /// interface in chain A as surface` and `colour the pocket of 1ubq in
    /// red` both fail while every other entity accepts both forms — found
    /// here as ten distinct canonicality failures, and recorded as an open
    /// item for the author rather than invented. Marc ruled
    /// `compute-then-filter`: the scope narrows the computed result, both
    /// sentences parse, and every entity in the list is scopable.
    ///
    /// Kept as a name rather than replaced by `answerEntities` at the call
    /// sites, because the two lists ARE different questions and a future
    /// entity that takes no scope belongs here.
    static let scopableEntities: [(phrase: String, canonical: String)] =
        answerEntities
    static let answerStyles = ["cartoon", "sticks", "spheres", "surface",
                               "lines", "mesh", "dots", "ribbon"]
    static let politeOpeners = ["show", "display", "give me", "let me see",
                                "can you show", "please show", "I want to see",
                                "put up"]
    /// **`ipTM` LEFT THIS LIST ON 2026-12-18**, with Marc's ruling that it
    /// is not a colouring: it is one number for a whole prediction, so
    /// `colour the water by ipTM` — which this table composed — taught the
    /// model a sentence GAWP answers with a refusal. `depth` replaces it,
    /// and `depth` draws.
    static let answerProperties = ["B-factor", "pLDDT", "depth", "occupancy",
                                   "chain", "element", "hydrophobicity"]

    // MARK: generation

    public mutating func generate(ambiguous: Int, multiTurn: Int) -> [Turn] {
        var out: [Turn] = []
        var seen = Set<String>()

        func add(_ t: Turn) -> Bool {
            let key = t.context.joined(separator: "\u{1}") + "\u{2}" + t.input
            guard seen.insert(key).inserted else { return false }
            out.append(t)
            return true
        }

        /// Emits a multi-turn example in several phrasings.
        func emit2(context: [String], input: String, target: String, id: String,
                   add: (Turn) -> Bool) -> Int {
            var n = 0
            for p in Self.askParaphrases(of: input) {
                if add(Turn(context: context, input: p, target: target,
                            kind: .answer, id: id)) { n += 1 }
            }
            return n
        }

        /// Emits one example in several phrasings. Returns how many landed.
        func emit(_ input: String, _ target: String, _ kind: PairKind,
                  _ id: String) -> Int {
            var n = 0
            for p in Self.askParaphrases(of: input) {
                if add(Turn(input: p, target: target, kind: kind, id: id)) { n += 1 }
            }
            return n
        }

        // Shares chosen so the ANSWER counterweight is a third of the set: the
        // §6 gate measures ask-rate on the ambiguous set, and a model that asks
        // about everything would pass it while being useless. Seeing almost as
        // many vague-sounding requests that DO have answers is what keeps the
        // boundary a boundary rather than a reflex.
        let askTarget = ambiguous * 50 / 100
        let refuseTarget = ambiguous * 18 / 100
        let answerTarget = ambiguous - askTarget - refuseTarget

        // --- ask: vague head × noun × scope, plus the seeded phrasings ---
        var guard_ = 0
        while out.count < askTarget && guard_ < askTarget * 40 {
            guard_ += 1
            switch Int.random(in: 0..<10, using: &rng) {
            case 0...4:
                let v = pick(Self.displayVerbs)
                let h = pick(Self.vagueHeads)
                let n = pick(Self.vagueNouns)
                let sc = pick(Self.scopes)
                _ = emit("\(v) the \(h) \(n)\(sc)",
                         Self.criterionQuestion(for: n), .ask,
                         "ask.composed.\(n)")
            case 5:
                let m = pick(Self.absentMotifs)
                let st = pick(Self.structureNames)
                _ = emit("\(pick(Self.displayVerbs)) the \(m) in \(st)",
                         "no \(m) is annotated in \(st); name the residues if "
                         + "you have them.", .ask, "ask.absent.composed")
            case 6:
                let (req, q) = pick(Self.vagueQualifiers)
                _ = emit("\(pick(Self.displayVerbs)) \(req)", q, .ask, "ask.vague")
            case 7:
                let (req, q) = pick(Self.vagueAesthetics)
                _ = emit(req, q, .ask, "ask.aesthetic")
            case 8:
                let (req, q) = pick(Self.danglingReferences)
                _ = emit(req, q, .ask, "ask.dangling")
            default:
                // A dangling pronoun composed with a real colour: still
                // unanswerable, because the register is empty.
                let v = pick(["colour", "show", "hide", "make"])
                let pr = pick(["them", "it", "those", "that"])
                _ = emit("\(v) \(pr) \(pick(Self.hues))",
                         "nothing is selected yet; what should that apply to?",
                         .ask, "ask.dangling.composed")
            }
        }

        // --- refuse: verb × structure ---
        var refused = 0
        guard_ = 0
        while refused < refuseTarget && guard_ < refuseTarget * 40 {
            guard_ += 1
            let (v, why) = pick(Self.refusalVerbs)
            let st = pick(Self.structureNames)
            let request = "\(v) \(st)"
            var n = 0
            for p in Self.requestParaphrases(of: request) {
                if add(Turn(input: p, target: why, kind: .refuse,
                            id: "refuse.composed")) { n += 1 }
            }
            refused += n
        }

        // --- answer: the determinate counterweight, composed ---
        var answered = 0
        guard_ = 0
        while answered < answerTarget && guard_ < answerTarget * 40 {
            guard_ += 1
            switch Int.random(in: 0..<7, using: &rng) {
            case 4:
                // Scoped by chain. `colour X in chain B in red` is NOT a form —
                // `in` is overloaded for scope and for colour — so the scoped
                // variants use only the shapes that parse.
                let e = pick(Self.scopableEntities)
                let st = pick(Self.answerStyles)
                let ch = pick(["A", "B", "C", "D"])
                answered += emit(
                    "\(pick(Self.politeOpeners)) \(e.phrase) in chain \(ch) as \(st)",
                    "show \(e.canonical) in chain \(ch) as \(st)", .answer,
                    "answer.scoped.chain")
            case 5:
                let e = pick(Self.scopableEntities)
                let acc = pick(["1ubq", "2rh1", "3eml", "1crn", "the mutant",
                                "wild type"])
                // ONE pick, used in both. This called `pick(Self.hues)`
                // TWICE — once building the input and once building the
                // target — so the user asked for magenta and the label said
                // yellow. Every such pair was mislabelled, and because the
                // statements were individually well-formed nothing upstream
                // noticed: it surfaced as a 6.25% SILENT WRONG-RESIDUE rate
                // against a gate whose threshold is zero, where it looked like
                // the model confidently picking the wrong colour. The model
                // was right and the label was wrong.
                let h = pick(Self.hues)
                answered += emit("colour \(e.phrase) of \(acc) \(h)",
                                 "colour \(e.canonical) of \(acc) in \(h)",
                                 .answer, "answer.scoped.structure")
            case 6:
                let e = pick(Self.answerEntities)
                let st = pick(Self.answerStyles)
                let pct = pick([30, 40, 50, 60, 70, 80])
                answered += emit(
                    "\(pick(Self.politeOpeners)) \(e.phrase) as \(st) "
                    + "\(pct)% transparent",
                    "show \(e.canonical) as \(st), \(pct)% transparent",
                    .answer, "answer.transparent")
            case 0:
                let e = pick(Self.answerEntities)
                let st = pick(Self.answerStyles)
                answered += emit("\(pick(Self.politeOpeners)) \(e.phrase) as \(st)",
                                 "show \(e.canonical) as \(st)", .answer,
                                 "answer.styled")
            case 1:
                let e = pick(Self.answerEntities)
                let h = pick(Self.hues)
                answered += emit("colour \(e.phrase) \(h)",
                                 "colour \(e.canonical) in \(h)", .answer,
                                 "answer.coloured")
            case 2:
                let e = pick(Self.answerEntities)
                let pr = pick(Self.answerProperties)
                answered += emit("colour \(e.phrase) by \(pr.lowercased())",
                                 "colour \(e.canonical) by \(pr)", .answer,
                                 "answer.byProperty")
            default:
                let (req, target) = pick(Self.definedTerms)
                answered += emit(req, target, .answer, "answer.defined.seed")
            }
        }

        // --- multi-turn ---
        //
        // First turns come from GENERATOR ①'s templates, so the context is as
        // varied as the single-turn corpus instead of a handful of hand-written
        // openers; the hand-written `followUps` are kept as seeds. The pronoun
        // in the SECOND turn stays a pronoun in the target: GRAMMAR.md §5.3
        // keeps a deterministic last-result register, so expanding `them` into
        // a residue list would invent a binding the register already owns —
        // and that expansion is exactly where a wrong residue enters.
        var firstTurns: [String] = []
        var g1 = Generator()
        if let pairs = try? g1.generate(count: max(400, multiTurn / 8)) {
            firstTurns = Array(Set(pairs.map(\.target)))
        }
        if firstTurns.isEmpty { firstTurns = Self.followUps.map(\.first) }

        var mt = 0
        guard_ = 0
        while mt < multiTurn && guard_ < multiTurn * 40 {
            guard_ += 1
            if Int.random(in: 0..<6, using: &rng) == 0 {
                // Seeded follow-ups, in their own phrasings.
                let f = pick(Self.followUps)
                for p in Self.askParaphrases(of: f.second) {
                    if add(Turn(context: [f.first], input: p, target: f.target,
                                kind: .answer, id: "turn.seed")) { mt += 1 }
                    if mt >= multiTurn { break }
                }
                continue
            }
            // A follow-up on a real previous statement. The register holds the
            // last result whatever it was, so this is ANSWERABLE; the ask case
            // is an EMPTY register, which is the `ask.dangling` set above.
            // Keeping both is what stops the model learning that a pronoun
            // means ask.
            let first = pick(firstTurns)
            let pr = pick(["them", "those", "it", "that"])
            switch Int.random(in: 0..<4, using: &rng) {
            case 0:
                let h = pick(Self.hues)
                mt += emit2(context: [first], input: "now colour \(pr) \(h)",
                            target: "colour them in \(h)", id: "turn.colour",
                            add: add)
            case 1:
                let st = pick(Self.answerStyles)
                mt += emit2(context: [first], input: "now show \(pr) as \(st)",
                            target: "show them as \(st)", id: "turn.style",
                            add: add)
            case 2:
                mt += emit2(context: [first], input: "hide \(pr)",
                            target: "hide them", id: "turn.hide", add: add)
            default:
                let pct = pick([30, 40, 50, 60, 70])
                // `show them, N% transparent` parses — no style is required —
                // so adding `as cartoon` invented a style the user had not
                // asked for.
                mt += emit2(context: [first],
                            input: "make \(pr) \(pct)% transparent",
                            target: "show them, \(pct)% transparent",
                            id: "turn.transparency", add: add)
            }
        }
        return out
    }

    public struct Report: Sendable {
        public let total: Int
        public let byKind: [PairKind: Int]
        public let multiTurn: Int
        public let distinctRequests: Int
        /// Every `.answer` target must be canonical GAWP. `.ask` and `.refuse`
        /// targets are prose and must NOT parse as GAWP, or the two output
        /// channels would be confusable.
        public let answerProblems: [String]
        public let proseThatParses: [String]
        /// Answer pairs whose label contradicts its own input — a colour or
        /// style named in the input that is absent from the target.
        public let inconsistentPairs: [String]

        public var askShare: Double {
            total == 0 ? 0 : Double(byKind[.ask] ?? 0) / Double(total)
        }

        public var text: String {
            var l: [String] = []
            l.append("turns \(total)  ask \(byKind[.ask] ?? 0)"
                     + "  refuse \(byKind[.refuse] ?? 0)"
                     + "  answer \(byKind[.answer] ?? 0)"
                     + "  multi-turn \(multiTurn)")
            l.append("distinct requests \(distinctRequests)  "
                     + String(format: "ask share %.1f%%", askShare * 100))
            if answerProblems.isEmpty {
                l.append("every answer target is canonical GAWP")
            } else {
                l.append("ANSWER TARGETS NOT CANONICAL:")
                for p in answerProblems.prefix(10) { l.append("  \(p)") }
            }
            if proseThatParses.isEmpty {
                l.append("no ask/refuse target parses as GAWP (channels distinct)")
            } else {
                l.append("PROSE THAT PARSES AS GAWP — the channels are confusable:")
                for p in proseThatParses.prefix(10) { l.append("  \(p)") }
            }
            if inconsistentPairs.isEmpty {
                l.append("every answer label agrees with its own input")
            } else {
                l.append("LABELS CONTRADICTING THEIR INPUT:")
                for p in inconsistentPairs.prefix(10) { l.append("  \(p)") }
            }
            return l.joined(separator: "\n")
        }
    }

    /// Tokens whose presence in the input must survive into the target.
    ///
    /// The guard exists because a mislabelled pair is INVISIBLE to every other
    /// check: both sides are well-formed, the target is canonical, and only a
    /// reader comparing them notices that the user asked for magenta and the
    /// label says yellow. That bug reached the evaluation and showed up as a
    /// 6.25% silent wrong-residue rate — the model answering correctly and
    /// being marked wrong.
    static let consistencyTokens: [String] =
        hues + ["cartoon", "sticks", "spheres", "surface", "lines", "mesh",
                "dots", "ribbon"]

    public static func report(_ turns: [Turn]) -> Report {
        var byKind: [PairKind: Int] = [:]
        var answerProblems: [String] = []
        var proseThatParses: [String] = []
        var inconsistent: [String] = []
        for t in turns {
            byKind[t.kind, default: 0] += 1
            switch t.kind {
            case .answer:
                // Must be canonical GAWP.
                let rendered = try? Canon.parse(t.target).render()
                if rendered != t.target {
                    answerProblems.append("\"\(t.target)\" → \(rendered ?? "does not parse")")
                }
            case .ask, .refuse:
                // Must NOT be mistakable for a script.
                if let r = try? Canon.parse(t.target).render(), r == t.target {
                    proseThatParses.append(t.target)
                }
            }
            if t.kind == .answer {
                // BIDIRECTIONAL. A colour or style the input names must survive
                // into the target, AND the target must not introduce one the
                // input (or its context) never mentioned. The second direction
                // matters as much as the first: a label that adds `as cartoon`
                // to `show the protein` teaches the model to invent a choice
                // the user did not make, which in a figure is the difference
                // between what was asked for and what appears.
                func tokens(_ s: String) -> Set<String> {
                    Set(s.lowercased().split(separator: " ").map {
                        String($0).trimmingCharacters(
                            in: CharacterSet(charactersIn: ",.;:%"))
                    })
                }
                // The two directions use DIFFERENT sources, which took a
                // wrong turn to notice. Context LICENSES a token in the target
                // but does not require it: `colour the protein in teal`
                // followed by `now colour those orange` legitimately replaces
                // the colour, and demanding that "teal" survive flagged every
                // correct follow-up in the corpus. So only the INPUT's tokens
                // must survive, while the target may draw on input or context.
                let required = tokens(t.input)
                let licensed = tokens(([t.input] + t.context).joined(separator: " "))
                let produced = tokens(t.target)
                for token in consistencyTokens {
                    if required.contains(token) && !produced.contains(token) {
                        inconsistent.append(
                            "\"\(t.input)\" names \"\(token)\" but the label "
                            + "\"\(t.target)\" drops it")
                    }
                    if produced.contains(token) && !licensed.contains(token) {
                        inconsistent.append(
                            "the label \"\(t.target)\" invents \"\(token)\", "
                            + "which \"\(t.input)\" never asked for")
                    }
                }
            }
        }
        return Report(
            total: turns.count,
            byKind: byKind,
            multiTurn: turns.filter { !$0.context.isEmpty }.count,
            distinctRequests: Set(turns.map(\.target)).count,
            answerProblems: Array(Set(answerProblems)),
            proseThatParses: Array(Set(proseThatParses)),
            inconsistentPairs: Array(Set(inconsistent)))
    }
}
