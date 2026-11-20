import Foundation
import GAWPData
import GAWPGrammar

/// WHAT A `measure` STATEMENT MEANS, decided once.
///
/// This lived inside `gawp-cli`, an executable no other target can import —
/// so the CLI could measure and **the app could not measure at all**. The
/// Sheet workspace is a spreadsheet of measurements (`INTERFACE.md` §8) and
/// could not be built while the only code that turns a statement into a
/// number sat somewhere the app cannot see.
///
/// Moved rather than reimplemented, for the reason the app's own engine
/// records at the one place it drifted before: *"This was a second
/// implementation of `SceneRenderer.build`, and the two drifted exactly as
/// two implementations do."* A second measurement path would disagree about
/// what `measure the distance between X and Y` means, and the figure and the
/// table would then print different numbers for the same script line.
///
/// It is also the rule `AppSurfaceTests` already states: the app decides
/// nothing the models already decide. Resolving a measurement is arithmetic
/// over a structure, not a thing a view should know how to do.
public enum LoadDefaults {
    /// Distinct author chains carrying a polymer.
    ///
    /// Author chains, not asym units: a glycoprotein has one asym unit per
    /// sugar, and §5's "multiple chains" means the chains a reader can see.
    public static func polymerChainCount(_ s: Structure) -> Int {
        var ids = Set<String>()
        for r in s.residues where r.isObserved {
            guard let e = s.entities[r.entityID], e.type == .polymer else {
                continue
            }
            let c = r.chainIndex
            guard c >= 0, c < s.chains.count else { continue }
            ids.insert(s.chains[c].authAsymID)
        }
        return max(ids.count, 1)
    }

    /// Runs a `measure` statement against a structure.
    ///
    /// The kind comes from the statement's object — "hydrogen bonds",
    /// "clashes" — and the two subjects from its `between … and …` modifier,
    /// so the script says what is measured and nothing is passed in beside
    /// it.
    @MainActor
    public static func evaluate(_ statement: Statement,
                         in s: Structure,
                         /// What a pronoun in an operand refers to.
                         ///
                         /// §12.1 measures `between ATP and those
                         /// sidechains`, where "those sidechains" is the
                         /// selection shown on the line above. Without it the
                         /// operand went to the engine as a pronoun, failed,
                         /// and the measurement silently did not happen —
                         /// the §3 frozen record missing from a figure whose
                         /// script claims it.
                         antecedent: String? = nil) -> MeasureResult? {
        let engine = SelectionEngine(structure: s)
        // `between X and Y` NAMES TWO; `in X` NAMES ONE.
        //
        // This read only `.betweenAnd`, so `measure clashes in the protein`
        // arrived with NO operands at all and the measurement silently did
        // not happen. The `in X` form is a `.forTarget` modifier, and it is
        // the natural way to ask for clashes within one thing — which is
        // exactly what `gawp-cli measure 1ubq.cif clashes "the protein"` has
        // always computed: 602 vs 602 atoms, 0 clashes.
        var operands = statement.modifiers
            .first { $0.kind == .betweenAnd }?.operands ?? []
        if operands.isEmpty,
           let target = statement.modifiers
               .first(where: { $0.kind == .forTarget })?.operands.first {
            operands = [target]
        }
        func resolve(_ text: String) -> Selection? {
            // A pronoun, or a pronoun with its noun: `them`, `those
            // sidechains`. Matched on the FIRST word so `those sidechains`
            // resolves to what was just shown rather than to every sidechain
            // in the structure — which would be a plausible wrong answer,
            // and a much larger one.
            var phrase = text
            let first = text.split(separator: " ").first.map(String.init) ?? ""
            if SceneState.pronouns.contains(first.lowercased()),
               let antecedent {
                phrase = antecedent
            }
            guard let parsed = try? Canon.parse("show \(phrase)"),
                  let object = parsed.object else { return nil }
            return try? engine.resolve(object)
        }
        let subject = statement.object?.text ?? ""
        let a = operands.count > 0 ? resolve(operands[0]) : nil
        // ONE SELECTION MEANS WITHIN IT.
        //
        // `measure clashes in the protein` gives a single operand, `b` was
        // nil, and the whole statement returned nil — SILENTLY, because the
        // caller is an `if let`. The subcommand had measured it all along:
        // `gawp-cli measure 1ubq.cif clashes "the protein"` reports
        // "602 vs 602 atoms → 0 clashes", which is right for a 1.8 Å
        // structure.
        //
        // Only for the self-comparable kinds. A DISTANCE from a selection to
        // itself is zero and a BURIED AREA between a thing and itself is
        // meaningless, so those still need two and still refuse.
        let selfComparable = ["clash", "contact", "hydrogen"]
            .contains { subject.contains($0) }
        let b = operands.count > 1 ? resolve(operands[1])
            : (selfComparable ? a : nil)

        switch subject {
        case let k where k.contains("hydrogen"):
            guard let a, let b else { return nil }
            return Measure.hydrogenBonds(s, between: a, and: b)
        case let k where k.contains("clash"):
            guard let a, let b else { return nil }
            return Measure.clashes(s, between: a, and: b)
        case let k where k.contains("contact"):
            guard let a, let b else { return nil }
            return Measure.contacts(s, between: a, and: b)
        case let k where k.contains("buried"):
            guard let a, let b else { return nil }
            return Measure.buriedArea(s, between: a, and: b)
        case let k where k.contains("distance"):
            guard let a, let b else { return nil }
            return Measure.distance(s, from: a, to: b)
        case let k where k.contains("radius of gyration"):
            guard let a else { return nil }
            return Measure.radiusOfGyration(s, of: a)
        default:
            // A measurement GAWP cannot compute is not silently skipped: the
            // line is still written, and the absence of a frozen binding
            // under it is what says so.
            return nil
        }
    }

    /// What to call this structure's polymer in a default statement.
    ///
    /// A pure nucleic-acid structure must not open with a statement about
    /// "the protein", which selects nothing in it. A structure with both —
    /// a protein–DNA complex — takes the protein, because that is what a
    /// reader opens such a file to look at and the nucleic acid is still
    /// shown by the `show` line's own default.
    public static func polymerSubject(_ s: Structure) -> String {
        var protein = false, nucleic = false
        for r in s.residues where r.isObserved {
            guard let e = s.entities[r.entityID], e.type == .polymer,
                  let kind = e.polymerKind else { continue }
            if kind == .polypeptide { protein = true }
            if kind.isNucleicAcid { nucleic = true }
        }
        if protein { return "the protein" }
        return nucleic ? "the nucleic acid" : "the protein"
    }

    /// Whether this is a predicted model, FROM THE FILE.
    ///
    /// The first version guessed from the B-factor range — 0…100 with values
    /// above 90 — and fired on haemoglobin, a 1983 crystal structure, because
    /// B-factors of 60–100 Å² are entirely ordinary in a flexible loop. I had
    /// even written that `exptl.method` "would settle it outright" rather
    /// than reading it.
    ///
    /// AlphaFold and Boltz files carry no `exptl` block at all, so an absent
    /// method counts as predicted: a file that states no experiment was not
    /// an experiment, and a real deposition always states one.
    public static func looksPredicted(_ s: Structure) -> Bool {
        s.method.isPredicted
    }
}
