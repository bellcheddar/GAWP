// Slot filling, paraphrasing and the diversity report (task 3.2).
//
// Every emitted target is parsed by the real grammar before it is written, and
// the generator REFUSES to emit a corpus containing an invalid target rather
// than filtering it out quietly. A silently dropped target would mean the
// template that produced it is broken and nobody finds out.

import Foundation
import GAWPGrammar

public struct Pair: Sendable, Equatable, Hashable {
    /// Freeform English, what a user types.
    public let input: String
    /// Canonical GAWP, the label.
    public let target: String
    /// Which template produced it, for the leakage check and the report.
    public let templateID: String
}

public enum GeneratorError: Error, CustomStringConvertible {
    case invalidTarget(template: String, target: String, reason: String)

    public var description: String {
        switch self {
        case .invalidTarget(let t, let target, let reason):
            "template \(t) produced an invalid target — refusing to write a "
            + "corpus with bad labels:\n  \(target)\n  \(reason)"
        }
    }
}

public struct Generator {
    public var pools: Pools
    public var templates: [Template]
    /// Seeded, so the corpus is reproducible. `SystemRandomNumberGenerator`
    /// made the SPLIT auditable while leaving the POOL that was split
    /// unauditable — two runs produced different pools, so a recorded leakage
    /// result belonged to a corpus that could not be rebuilt. For a project
    /// whose grammar freezes bindings to get byte-reproducible figures, an
    /// unreproducible training set is the wrong default.
    private var rng: SeededRNG

    public init(pools: Pools = .default, templates: [Template] = Templates.all,
                seed: UInt64 = 20_261_118) {
        self.pools = pools
        self.templates = templates
        self.rng = SeededRNG(seed: seed)
    }

    // MARK: - slot values

    private static let distances = ["3 Å", "3.5 Å", "4 Å", "4.5 Å", "5 Å",
                                   "6 Å", "8 Å", "10 Å"]
    private static let percents = ["20%", "30%", "40%", "50%", "60%", "70%",
                                   "80%"]
    // **LOWER CASE, because that is the canonical spelling and this list
    // teaches the model what to EMIT.** It read ["X", "Y", "Z"] until
    // 2026-12-17 and every sentence it made survived `Generator`'s
    // `canonical == target` guard only because the parser echoed the axis
    // token back exactly as written. The moment `about X` canonicalised to
    // `about x` — which it should, since `Camera.axisPhrase` and every
    // sentence GAWP writes for itself are lower case — all 19,000 multi-turn
    // items carrying a `turn` or a `spin` were dropped on that guard.
    //
    // So this was a FOURTH spelling of one thing, in the file whose own
    // comment below complains that a third list "drifted the same way as the
    // second". The parser still accepts `about X` from a person; the corpus
    // no longer teaches the model to write it.
    // **READ FROM THE GRAMMAR, NOT SPELLED A FOURTH TIME.** The paragraph
    // above calls this "a FOURTH spelling of one thing"; it was still a
    // fourth spelling, just a correctly-cased one. Marc's ruling of
    // 2026-12-18 added `-x`, `-y` and `-z` to what a turn may name, and a
    // private copy here would have taught the model the old three while the
    // parser accepted six — the drift this file already has a scar from.
    private static var axes: [String] { GrammarVocabulary.turnAxes }
    // **A THIRD LIST OF DECORATIONS, and it drifted the same way as the
    // second.** `Vocab.decorations` is what the parser accepts,
    // `Vocab.decorationHeads` is what the automaton and the completions
    // know, and this is what the model is TAUGHT. `hatching` was in the
    // first alone from the day it shipped; adding it to the second lets the
    // constrained decoder emit it, and adding it here is what gives the
    // model a reason to.
    //
    // THAT IS A CHANGE TO THE NEXT TRAINING ROUND, not to the shipped
    // model, which has never seen either word. Thirteen of the parser's
    // decorations are absent from this list; most have a reason (`carbons`
    // has its own templates, `carve` and `probe` take a number, the base
    // options are nucleic-acid-specific), and these two had none.
    private static let decorations = ["outlines", "shadows",
                                      "ambient occlusion", "sidechains",
                                      "labels", "flat sheets", "hydrogens",
                                      "hatching", "halftone",
                                      "flat colour", "a wash"]
    private static let exportSizes = ["800x600", "1200x900", "1600x1200",
                                      "2400x1800"]

    private mutating func value(for slot: Slot) -> String {
        func pick(_ xs: [String]) -> String { xs.randomElement(using: &rng)! }
        switch slot {
        case .accession: return pick(pools.accessions)
        case .chain: return pick(pools.chains)
        case .ligand: return pick(pools.ligands)
        case .structureName: return pick(pools.structureNames)
        case .selectionName: return pick(pools.selectionNames)
        case .residueNumber: return String(Int.random(in: 1...400, using: &rng))
        case .residueName:
            // The nineteen GAWP will build, in full — which is how somebody
            // says it. Proline is absent on purpose: see `Slot.residueName`.
            return pick(["alanine", "arginine", "asparagine", "aspartate",
                         "cysteine", "glutamine", "glutamate", "glycine",
                         "histidine", "isoleucine", "leucine", "lysine",
                         "methionine", "phenylalanine", "serine",
                         "threonine", "tryptophan", "tyrosine", "valine"])
        case .residueRange:
            // The BARE bounds. Every template supplies the `from`, because
            // two of the three already did and a slot that sometimes carries
            // its own keyword is a trap.
            let lo = Int.random(in: 1...200, using: &rng)
            return "\(lo) to \(lo + Int.random(in: 5...120, using: &rng))"
        case .style: return pick(GrammarVocabulary.styles)
        case .hue:
            // The carbons decoration takes a bare hue: `with yellow carbons`
            // parses, `with light green carbons` does not.
            return pick(GrammarVocabulary.hues)
        case .colour:
            // Mix bare hues, stepped hues and greys, so every colour shape is
            // represented rather than only the common one.
            let r = Double.random(in: 0..<1, using: &rng)
            if r < 0.25 {
                return "\(pick(GrammarVocabulary.steps)) \(pick(GrammarVocabulary.hues))"
            } else if r < 0.35 {
                return "grey \(pick(["10", "20", "50", "70", "80", "90"]))%"
            }
            return pick(GrammarVocabulary.hues)
        case .property: return pick(GrammarVocabulary.properties)
        case .distance: return pick(Self.distances)
        case .entity:
            // **`the water`, NOT `water`, SINCE 2026-12-18.** A slot fills a
            // TARGET, and the target must be canonical or the corpus teaches
            // a spelling the canonicaliser rewrites. Marc's `article:
            // articled` ruling made the articled form the canonical one, and
            // the generator refused to write the corpus until this pool
            // agreed — which is the guard working: a label that parses to
            // something other than itself is a bad label.
            return pick(["residues", "atoms", "sidechains", "the water",
                         "hydrogens", "metals", "the protein", "the ligand"])
        case .flag: return pick(GrammarVocabulary.flags)
        case .percent: return pick(Self.percents)
        case .axis: return pick(Self.axes)
        case .duration, .seconds: return String(Int.random(in: 2...10, using: &rng))
        case .size: return String(Int.random(in: 10...90, using: &rng))
        // Sharpening is usually NEGATIVE (a B-factor subtraction that sharpens)
        // and occasionally positive (blurring), so both signs are generated —
        // a corpus that only ever showed one would teach the model that the
        // other is illegal.
        case .bfactor:
            let magnitude = [20, 30, 40, 50, 60, 80, 100]
                .randomElement(using: &rng) ?? 50
            let sign = Int.random(in: 0...3, using: &rng) == 0 ? "" : "-"
            return "\(sign)\(magnitude) Å²"
        // The turns people actually ask for, weighted towards the quarter
        // and half turns, with a few odd ones so the model does not learn
        // that only multiples of 45 are legal.
        case .angle:
            return pick(["15", "30", "45", "60", "90", "90", "120", "180",
                         "180", "270", "10", "5"])
        // One axis of a camera target. Ångströms, one decimal, spread over
        // the range a protein actually occupies — a pan to 900 is not a
        // sentence anybody writes and teaching it would spend capacity on
        // nothing.
        case .coordinate:
            let v = Double(Int.random(in: -800...800, using: &rng)) / 10
            return v == v.rounded() ? String(Int(v)) : String(v)
        // THE UNIT IS SPELLED OUT, because the template's text IS the
        // target and `10 Å` canonicalises to `10 angstroms` — a target that
        // is merely parseable is not canonical, and `GeneratorTests` says so.
        case .viewDistance:
            return pick(["25 angstroms", "30 angstroms", "42.5 angstroms",
                         "60 angstroms", "80 angstroms", "120 angstroms"])
        case .closeDistance:
            return pick(["8 angstroms", "10.5 angstroms", "12 angstroms",
                         "15 angstroms", "18.5 angstroms"])
        case .slabThickness:
            // Thicknesses a crystallographer would actually ask for: a few
            // ångströms cuts into a pocket, thirty shows a domain. The unit
            // is spelled out for the reason above.
            return pick(["4 angstroms", "6 angstroms", "8 angstroms",
                         "10.5 angstroms", "15 angstroms", "20 angstroms",
                         "30 angstroms"])
        case .measureKind: return pick(GrammarVocabulary.measureKinds)
        case .decoration: return pick(Self.decorations)
        case .material: return pick(GrammarVocabulary.materials)
        case .count: return String(Int.random(in: 3...10, using: &rng))
        }
    }

    mutating func fill(_ template: Template) -> String {
        var out = template.pattern
        // Each occurrence gets its own draw, so `chains {chain} and {chain}`
        // does not produce "chains A and A".
        for slot in Slot.allCases {
            let token = "{\(slot.rawValue)}"
            while let range = out.range(of: token) {
                out.replaceSubrange(range, with: value(for: slot))
            }
        }
        while let range = out.range(of: "{comparator}") {
            out.replaceSubrange(range,
                                with: GrammarVocabulary.comparators.randomElement(using: &rng)!)
        }
        if template.pattern.contains("export at") {
            out = "export at \(Self.exportSizes.randomElement(using: &rng)!)"
        }
        return out
    }

    // MARK: - paraphrase

    /// Freeform variants of a canonical statement. Rule-based for now; `LLM.md`
    /// §4 replaces this with a frontier paraphraser in the production run.
    /// Punctuation and spacing noise, added to TRAINING paraphrases.
    ///
    /// §6 gates "Adversarial: PyMOL syntax, typos, en-GB/en-US, shorthand" at
    /// ≥95%, and the first evaluation came in at 88.29% — the misses
    /// concentrated on trailing full stops and missing commas, which the model
    /// had simply never seen: the adversarial axes were eval-only, so nothing
    /// in training taught punctuation robustness.
    ///
    /// The perturbation FAMILIES are therefore shared with the eval set while
    /// the instances and targets are not: training noise is built from
    /// train-side targets, and the adversarial split is built from SEALED
    /// targets the model never trains on. Sharing the families is necessary —
    /// a gate for robustness nothing teaches is a gate on luck. Sharing the
    /// instances would make the gate measure the training distribution, which
    /// is the Round 1 mistake.
    static func punctuationVariants(of s: String) -> [String] {
        var out: [String] = []
        out.append(s + ".")
        out.append(s + " ")
        out.append(" " + s)
        // A dropped comma before a trailing clause, which is what people
        // actually mistype.
        if s.contains(", ") {
            out.append(s.replacingOccurrences(of: ", ", with: " "))
        }
        // Capitalised first word.
        if let f = s.first {
            out.append(f.uppercased() + s.dropFirst())
        }
        return out
    }

    public static func paraphrases(of canonical: String) -> [String] {
        var out = Set<String>()
        var s = canonical

        // Verb and entity abbreviations, the shorthand people actually type.
        let swaps: [(String, [String])] = [
            ("hide ", ["h ", "hide "]),
            ("show ", ["s ", "show ", "display "]),
            ("select ", ["sel ", "select ", "pick "]),
            ("colour ", ["color ", "col ", "colour "]),
            ("measure ", ["m ", "measure "]),
            ("look at ", ["look at ", "orient ", "zoom "]),
            // `organic` and `solvent` were in the ADVERSARIAL generator's
            // vocabulary and absent from this one, so the model was tested on
            // PyMOL words it had only ever seen inside multi-line `.pml`
            // scripts — never in a GAWP-shaped sentence. It answered `show the
            // organic as ribbon`, treating the word as a name. Tested but
            // never taught, the same gap as the punctuation axis.
            ("the ligand", ["lig", "ligand", "the ligand", "organic"]),
            ("the protein", ["prot", "protein", "polymer", "the protein"]),
            ("sidechains", ["sc", "side chains", "sidechains", "sidechain"]),
            ("residues", ["res", "resi", "residues"]),
            ("the water", ["wat", "waters", "h2o", "water", "solvent",
                           "the waters", "the solvent"]),
            ("hydrogens", ["h", "hydro", "hydrogens", "elem h"]),
        ]
        for (canon, variants) in swaps where s.contains(canon) {
            for v in variants where v != canon {
                out.insert(s.replacingOccurrences(of: canon, with: v))
            }
        }

        // en-US spellings.
        if s.contains("colour") || s.contains("grey") {
            out.insert(s.replacingOccurrences(of: "colour", with: "color")
                        .replacingOccurrences(of: "grey", with: "gray"))
        }

        // Unit shorthand and the `>N` / `<N` idioms.
        if let r = s.range(of: #"more than ([\d.]+) Å from"#,
                           options: .regularExpression) {
            let body = String(s[r])
            let number = body.replacingOccurrences(of: "more than ", with: "")
                             .replacingOccurrences(of: " Å from", with: "")
            out.insert(s.replacingCharacters(in: r, with: ">\(number) of"))
            out.insert(s.replacingCharacters(in: r, with: "more than \(number)A from"))
        }
        if let r = s.range(of: #"within ([\d.]+) Å of"#,
                           options: .regularExpression) {
            let body = String(s[r])
            let number = body.replacingOccurrences(of: "within ", with: "")
                             .replacingOccurrences(of: " Å of", with: "")
            out.insert(s.replacingCharacters(in: r, with: "within \(number)A of"))
            out.insert(s.replacingCharacters(in: r, with: "<\(number) of"))
        }
        s = s.replacingOccurrences(of: " Å", with: " angstroms")
        if s != canonical { out.insert(s) }

        // Legacy style and colour names, accepted on input (`STYLE.md` §1–2).
        for (legacy, canon) in [("putty", "worm"), ("sausage", "worm"),
                                ("cpk", "spheres"), ("vdw", "spheres"),
                                ("wireframe", "mesh")] {
            if canonical.contains("as \(canon)") {
                out.insert(canonical.replacingOccurrences(of: "as \(canon)",
                                                          with: "as \(legacy)"))
            }
        }
        for (legacy, canon) in [("salmon", "light pink"),
                                ("deepsalmon", "deep pink"),
                                ("marine", "deep blue"),
                                ("slate", "light indigo")] {
            if canonical.contains(canon) {
                out.insert(canonical.replacingOccurrences(of: canon, with: legacy))
            }
        }

        // Punctuation and spacing variants, so the model is actually TAUGHT
        // the robustness §6 gates rather than being tested on it blind.
        for v in punctuationVariants(of: canonical) { out.insert(v) }

        out.remove(canonical)
        return out.sorted()
    }

    // MARK: - generation

    /// Generates pairs, validating every target. Throws on the first invalid
    /// one rather than dropping it: a dropped target hides a broken template.
    public mutating func generate(count: Int,
                                  identityShare: Double = 0.2) throws -> [Pair] {
        var out: [Pair] = []
        var seen = Set<String>()
        out.reserveCapacity(count)

        // A pass that adds nothing means the templates have been exhausted:
        // every (input, target) pair they can produce is already in `seen`.
        // Without this the loop spins for ever on any count larger than the
        // template set can supply, which is what hung the test suite — five
        // test processes were still running half an hour later, holding the
        // build lock and making every later build look like a compiler stall.
        var exhaustedPasses = 0
        while out.count < count {
            let before = out.count
            for template in templates {
                let target = fill(template)
                // Validated by the real parser, not a re-description of it.
                do {
                    let canonical = try Canon.parse(target).render()
                    // The target must also be CANONICAL, not merely parseable:
                    // a label the canonicaliser would rewrite teaches the model
                    // a form it should never emit.
                    guard canonical == target else {
                        throw GeneratorError.invalidTarget(
                            template: template.id, target: target,
                            reason: "not canonical — parses as \"\(canonical)\"")
                    }
                } catch let e as GeneratorError {
                    throw e
                } catch {
                    throw GeneratorError.invalidTarget(
                        template: template.id, target: target,
                        reason: String(describing: error))
                }

                var inputs = Self.paraphrases(of: target)
                // Keep a share of already-canonical inputs so the model learns
                // the identity mapping and does not paraphrase what is already
                // correct.
                if Double.random(in: 0..<1, using: &rng) < identityShare {
                    inputs.append(target)
                }
                for input in inputs {
                    let key = "\(input)\u{1}\(target)"
                    guard seen.insert(key).inserted else { continue }
                    out.append(Pair(input: input, target: target,
                                    templateID: template.id))
                    if out.count >= count { return out }
                }
            }
            if out.count == before {
                exhaustedPasses += 1
                // Two fruitless passes is conclusive: slot values are random,
                // so a template with anything left to give would have given it.
                if exhaustedPasses >= 2 { break }
            } else {
                exhaustedPasses = 0
            }
        }
        return out
    }

    /// How many distinct pairs this template set can produce, for callers that
    /// would rather size a request than discover the ceiling.
    public var exhausted: Bool { templates.isEmpty }
}

public extension Generator {
    /// Validates every template once, reporting ALL failures rather than
    /// throwing on the first. A generator that stops at the first bad template
    /// hides the rest, and fixing them one build at a time is slow.
    mutating func checkTemplates(attempts: Int = 6)
        -> [(template: String, target: String, reason: String)] {
        var failures: [(String, String, String)] = []
        for template in templates {
            for _ in 0..<attempts {
                let target = fill(template)
                do {
                    let canonical = try Canon.parse(target).render()
                    if canonical != target {
                        failures.append((template.id, target,
                                         "not canonical — parses as \"\(canonical)\""))
                        break
                    }
                } catch {
                    failures.append((template.id, target,
                                     String(describing: error)))
                    break
                }
            }
        }
        return failures.map { (template: $0.0, target: $0.1, reason: $0.2) }
    }
}

/// The diversity report task 3.2 asks for.
public struct DiversityReport: Sendable {
    public let pairCount: Int
    public let uniqueTargets: Int
    public let uniqueInputs: Int
    public let templatesUsed: Int
    public let templatesAvailable: Int
    /// Vocabulary items appearing in only one template — the G1 failure mode.
    public let singleTemplateWords: [String]
    public let targetLengthHistogram: [Int: Int]
    public let featureCoverage: [String: Int]
    /// Distinct target strings per template, lowest first: a template that
    /// yields few distinct targets is a slot-pool problem.
    public let thinnestTemplates: [(id: String, distinctTargets: Int)]

    /// True when every pair came from generator ②, whose ids are shape names.
    public let isGrounded: Bool

    public var text: String {
        var lines: [String] = []
        lines.append("pairs \(pairCount)  unique targets \(uniqueTargets)  "
                     + "unique inputs \(uniqueInputs)")
        // Grounded pairs carry shape ids, not template ids, and no feature
        // tags — printing "templates 10/98  features 0" for them was wrong.
        if isGrounded {
            lines.append("shapes \(templatesUsed)/\(templatesAvailable)"
                         + "  identifiers drawn from real structures")
        } else {
            lines.append("templates \(templatesUsed)/\(templatesAvailable)  "
                         + "features \(featureCoverage.count)")
        }
        let lens = targetLengthHistogram.keys.sorted()
        if let lo = lens.first, let hi = lens.last {
            lines.append("target words \(lo)–\(hi)")
        }
        lines.append(singleTemplateWords.isEmpty
            ? "every vocabulary item appears in ≥2 templates (G1 guard: pass)"
            : "G1 GUARD FAIL — only one template uses: "
              + singleTemplateWords.joined(separator: ", "))
        if !thinnestTemplates.isEmpty {
            let label = isGrounded ? "per-shape distinct targets" : "thinnest templates"
            let shown = isGrounded ? thinnestTemplates.count : 5
            let thin = thinnestTemplates.suffix(shown).reversed()
                .map { "\($0.id.replacingOccurrences(of: "grounded.", with: "")):"
                       + "\($0.distinctTargets)" }
                .joined(separator: " ")
            lines.append("\(label)  \(thin)")
        }
        return lines.joined(separator: "\n")
    }

    public static func of(_ pairs: [Pair],
                          templatesAvailable: Int = Templates.all.count)
        -> DiversityReport {
        var byTemplate: [String: Set<String>] = [:]
        var lengths: [Int: Int] = [:]
        for p in pairs {
            byTemplate[p.templateID, default: []].insert(p.target)
            lengths[p.target.split(separator: " ").count, default: 0] += 1
        }
        var features: [String: Int] = [:]
        let used = Set(pairs.map(\.templateID))
        for t in Templates.all where used.contains(t.id) {
            for f in t.features { features[f, default: 0] += 1 }
        }
        let allGrounded = !pairs.isEmpty
            && pairs.allSatisfy { $0.templateID.hasPrefix("grounded.") }
        return DiversityReport(
            pairCount: pairs.count,
            uniqueTargets: Set(pairs.map(\.target)).count,
            uniqueInputs: Set(pairs.map(\.input)).count,
            templatesUsed: used.count,
            templatesAvailable: templatesAvailable,
            singleTemplateWords: Templates.singleTemplateWords(),
            targetLengthHistogram: lengths,
            featureCoverage: features,
            thinnestTemplates: byTemplate
                .map { (id: $0.key, distinctTargets: $0.value.count) }
                .sorted { $0.distinctTargets < $1.distinctTargets },
            isGrounded: allGrounded)
    }
}
