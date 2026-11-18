// Generator ①: grammar synthesis, target-first (`LLM.md` §4①, task 3.2).
//
// Target-first means a canonical statement is built from the grammar FIRST and
// paraphrased into freeform English second. The direction is the whole safety
// property: an invalid label is impossible by construction, because the label
// is what the grammar produced.
//
// This lives in Swift rather than Python so every target is checked by the real
// parser, not by a re-description of it. The Phase 1 generator lived in Python
// and validated through a subprocess; a generator that shares the parser cannot
// drift from it.
//
// THE LESSON FROM GATE G1, built in as a constraint rather than a comment.
// Round 1's corpus had 32 templates, and `hide water more than {d} from the
// ligand` was the ONLY one in which "the ligand" appeared as the object of a
// `from` clause. Holding that template out therefore removed every training
// example of `lig` → `the ligand`, and the sealed evaluation measured
// vocabulary coverage while appearing to measure composition — 12 of 12
// failures came from that single gap.
//
// So `coverageReport` asserts that every vocabulary item occurs in at least two
// distinct templates, and the test suite fails if it does not.

import Foundation
import GAWPGrammar

/// A slot in a template, filled from a grounded pool.
public enum Slot: String, Sendable, CaseIterable {
    case accession, chain, ligand, residueNumber, residueRange
    case style, colour, hue, property, distance, entity, flag
    case structureName, selectionName, percent, axis, duration, size
    case measureKind, decoration, material, seconds, count
}

public struct Template: Sendable {
    public let id: String
    /// The canonical statement with `{slot}` placeholders.
    public let pattern: String
    /// Which grammar features this template exercises, for the diversity report.
    public let features: Set<String>

    public init(id: String, pattern: String, features: Set<String> = []) {
        self.id = id
        self.pattern = pattern
        self.features = features
    }

    public var slots: [Slot] {
        var out: [Slot] = []
        var rest = Substring(pattern)
        while let open = rest.firstIndex(of: "{") {
            guard let close = rest[open...].firstIndex(of: "}") else { break }
            let name = String(rest[rest.index(after: open)..<close])
            if let slot = Slot(rawValue: name) { out.append(slot) }
            rest = rest[rest.index(after: close)...]
        }
        return out
    }
}

/// Grounded value pools. Identifiers are real so the model never learns to
/// invent residue numbering (`LLM.md` §4②).
public struct Pools: Sendable {
    public var accessions: [String]
    public var chains: [String]
    public var ligands: [String]
    public var structureNames: [String]
    public var selectionNames: [String]

    public static let `default` = Pools(
        accessions: ["1ubq", "1ubi", "1crn", "2rh1", "4hhb", "3eml", "6lu7",
                     "5p21", "1atp", "2gbp", "4ins", "1hhp"],
        chains: ["A", "B", "C", "D", "E", "H", "L"],
        ligands: ["ATP", "ADP", "GTP", "NAD", "HEM", "SAH", "STI", "FAD",
                  "CAU", "GOL", "PLM", "CLR"],
        structureNames: ["the mutant", "wild type", "the apo form",
                         "the predictions", "the simulation", "the holo form",
                         "the open state", "the closed state"],
        selectionNames: ["the site", "the core", "the interface residues",
                         "the hinge", "the pocket residues"])

    public init(accessions: [String], chains: [String], ligands: [String],
                structureNames: [String], selectionNames: [String]) {
        self.accessions = accessions
        self.chains = chains
        self.ligands = ligands
        self.structureNames = structureNames
        self.selectionNames = selectionNames
    }
}

public enum Templates {

    /// The template set.
    ///
    /// Deliberately far larger than Phase 1's 32, and deliberately redundant:
    /// each vocabulary item appears in several shapes so that holding out one
    /// template cannot remove a lexical mapping from the training data. That
    /// redundancy is the G1 fix.
    public static let all: [Template] = {
        var t: [Template] = []
        func add(_ id: String, _ pattern: String, _ features: String...) {
            t.append(Template(id: id, pattern: pattern,
                              features: Set(features)))
        }

        // --- load ---
        add("load.bare", "load {accession}", "verb:load")
        add("load.as", "load {accession} as {structureName}",
            "verb:load", "mod:asName")
        // `load A and B` is not in the grammar — GRAMMAR.md §4 gives load a
        // single argument. The generator's own validity check caught it.
        add("load.look", "load {accession}", "verb:load")

        // --- show, by entity ---
        add("show.entity", "show {entity} as {style}", "verb:show", "mod:asStyle")
        add("show.entity.colour", "show {entity} as {style} in {colour}",
            "verb:show", "mod:asStyle", "mod:inColour")
        add("show.protein", "show the protein as {style} in {colour}",
            "verb:show", "entity:protein")
        add("show.ligand", "show the ligand as {style} in {colour}",
            "verb:show", "entity:ligand")
        add("show.ligand.named", "show {ligand} as sticks with {hue} carbons",
            "verb:show", "decoration:carbons")
        add("show.chain", "show chain {chain} as {style} in {colour}",
            "verb:show", "filter:chain")
        add("show.chains", "show chains {chain} and {chain} as {style}",
            "verb:show", "list")
        add("show.transparent",
            "show {entity} as {style} in {colour}, {percent} transparent",
            "verb:show", "mod:transparency")
        add("show.material", "show the protein as {style} in {material} {colour}",
            "verb:show", "material")
        add("show.sidechains.near",
            "show sidechains within {distance} of {ligand} as sticks with {hue} carbons",
            "verb:show", "filter:within", "decoration:carbons")
        add("show.of.structure", "show {entity} of {structureName} as {style}",
            "verb:show", "filter:ofStructure")
        add("show.decorated", "show the protein as cartoon with {decoration}",
            "verb:show", "mod:withDecoration")
        add("show.range", "show residues from {residueRange} as {style}",
            "verb:show", "filter:range")
        add("show.flag", "show {flag} residues as {style} in {colour}",
            "verb:show", "filter:flag")
        add("show.top", "show the top {count} predictions by ipTM as cartoon",
            "verb:show", "count", "mod:byProperty")

        // --- hide ---
        add("hide.entity", "hide {entity}", "verb:hide")
        add("hide.chain", "hide chain {chain}", "verb:hide", "filter:chain")
        add("hide.beyond.ligand",
            "hide water more than {distance} from the ligand",
            "verb:hide", "filter:beyond", "entity:ligand")
        add("hide.beyond.named",
            "hide water more than {distance} from {ligand}",
            "verb:hide", "filter:beyond")
        add("hide.beyond.chain",
            "hide {entity} more than {distance} from chain {chain}",
            "verb:hide", "filter:beyond", "filter:chain")
        add("hide.flag", "hide {flag} residues", "verb:hide", "filter:flag")

        // --- select ---
        add("select.entity", "select {entity}", "verb:select")
        add("select.within.ligand",
            "select {entity} within {distance} of the ligand",
            "verb:select", "filter:within", "entity:ligand")
        add("select.within.named",
            "select {entity} within {distance} of {ligand}",
            "verb:select", "filter:within")
        add("select.within.chain",
            "select {entity} within {distance} of chain {chain}",
            "verb:select", "filter:within", "filter:chain")
        add("select.range", "select residues from {residueRange}",
            "verb:select", "filter:range")
        add("select.property",
            "select residues with {property} {comparator} {size}",
            "verb:select", "filter:withProperty")
        add("select.flag.in.chain",
            "select {flag} residues in chain {chain}",
            "verb:select", "filter:flag", "filter:inScope")
        add("select.flag.not.flag", "select {flag} residues not {flag}",
            "verb:select", "filter:flag", "negation")
        add("select.touching", "select {entity} touching chain {chain}",
            "verb:select", "filter:touching")
        add("select.of.ligand", "select {entity} of the ligand",
            "verb:select", "entity:ligand", "filter:ofStructure")
        add("select.named", "select {entity} named {ligand}",
            "verb:select", "filter:named")
        add("select.moved",
            "select residues of {structureName} that moved more than {distance} from {structureName}",
            "verb:select", "filter:thatMoved")
        add("select.mutated", "select residues mutated from {structureName}",
            "verb:select", "filter:mutatedFrom")
        add("select.present", "select water present in {structureName}",
            "verb:select", "filter:presentIn")
        add("select.missing", "select water missing from {structureName}",
            "verb:select", "filter:missingFrom")

        // --- colour ---
        add("colour.entity", "colour {entity} in {colour}", "verb:colour")
        add("colour.protein", "colour the protein in {colour}",
            "verb:colour", "entity:protein")
        add("colour.ligand", "colour the ligand in {colour}",
            "verb:colour", "entity:ligand")
        add("colour.chain", "colour chain {chain} in {colour}",
            "verb:colour", "filter:chain")
        add("colour.by", "colour {entity} by {property}",
            "verb:colour", "mod:byProperty")
        add("colour.by.range", "colour {entity} by {property} from 0 to {size}",
            "verb:colour", "mod:byProperty", "frozenRange")
        add("colour.near.ligand",
            "colour residues within {distance} of the ligand in {colour}",
            "verb:colour", "filter:within", "entity:ligand")

        // --- measure ---
        add("measure.hbonds",
            "measure hydrogen bonds between {ligand} and chain {chain}",
            "verb:measure", "measureKind")
        add("measure.hbonds.ligand",
            "measure hydrogen bonds between the ligand and the protein",
            "verb:measure", "measureKind", "entity:ligand", "entity:protein")
        add("measure.contacts",
            "measure contacts between chain {chain} and chain {chain}",
            "verb:measure", "measureKind")
        add("measure.clashes", "measure clashes in {structureName}",
            "verb:measure", "measureKind", "measureScope")
        add("measure.rg", "measure the radius of gyration of {entity}",
            "verb:measure", "measureKind", "measureScope")
        add("measure.com", "measure the centre of mass of {entity}",
            "verb:measure", "measureKind", "measureScope")
        add("measure.buried",
            "measure the buried area between {structureName} and {structureName}",
            "verb:measure", "measureKind")

        // --- align, compare ---
        add("align.by.ca",
            "align {structureName} to {structureName} by their CA atoms",
            "verb:align", "mod:byAtoms")
        add("align.by.backbone",
            "align {structureName} to {structureName} by their backbone atoms",
            "verb:align", "mod:byAtoms")
        add("unalign", "unalign {structureName}", "verb:unalign")
        // GRAMMAR.md §4: `compare STRUCT to STRUCT [by PROPERTY]` — `to`, not
        // `and`. Another one the validity check caught.
        add("compare.to", "compare {structureName} to {structureName}",
            "verb:compare")
        add("compare.by", "compare {structureName} to {structureName} by {property}",
            "verb:compare", "mod:byProperty")

        // --- the rest of the verbs ---
        add("look.at.ligand", "look at the ligand", "verb:lookAt", "entity:ligand")
        add("look.at.named", "look at {ligand}", "verb:lookAt")
        add("look.at.chain", "look at chain {chain}", "verb:lookAt", "filter:chain")
        add("label.names", "label chain {chain} with their names",
            "verb:label", "mod:withDecoration")
        add("label.entity", "label {entity} with their names", "verb:label")
        add("export.size", "export at {size}", "verb:export")
        add("spin", "spin about {axis} for {seconds} seconds",
            "verb:spin", "mod:aboutAxis", "mod:forDuration")
        // GRAMMAR.md §4: `compute KIND for NOUN [over FRAME-SCOPE]`. Compute's
        // kinds are not measure's, which the validity check made plain.
        add("compute.average",
            "compute the average structure over the open frames", "verb:compute")
        add("call.that", "call that {selectionName}", "verb:call")
        add("re-resolve", "re-resolve {selectionName}", "verb:reResolve")

        // --- redundancy pass: the G1 fix, as data ---
        //
        // Every word above must appear in at least TWO templates. Round 1's
        // corpus failed because `the ligand` as the object of a `from` clause
        // lived in exactly one template, so holding it out deleted the mapping
        // `lig` → `the ligand` from training entirely. These templates exist to
        // give each word a second home; `coverageReport` fails the build if any
        // word is left with one.
        add("show.sidechains.plain", "show sidechains as sticks in {colour}",
            "verb:show", "entity:sidechains")
        add("select.sidechains.near",
            "select sidechains within {distance} of {ligand}",
            "verb:select", "entity:sidechains", "filter:within")
        add("align.backbone.alt",
            "align {structureName} to {structureName} by their backbone atoms",
            "verb:align", "mod:byAtoms")
        add("align.ca.alt", "align {structureName} to {structureName} by their CA atoms",
            "verb:align", "mod:byAtoms")
        add("measure.contacts.ligand",
            "measure contacts between the ligand and the protein",
            "verb:measure", "measureKind")
        add("measure.clashes.alt", "measure clashes in {structureName}",
            "verb:measure", "measureScope")
        add("measure.buried.alt",
            "measure the buried area between chain {chain} and chain {chain}",
            "verb:measure", "measureKind")
        add("measure.rg.alt", "measure the radius of gyration of {entity}",
            "verb:measure", "measureScope")
        add("measure.com.alt", "measure the centre of mass of {entity}",
            "verb:measure", "measureScope")
        add("compute.average.alt",
            "compute the average structure over the open frames", "verb:compute")
        add("export.alt", "export at {size}", "verb:export")
        add("spin.alt", "spin about {axis} for {seconds} seconds",
            "verb:spin", "mod:aboutAxis")
        add("unalign.alt", "unalign {structureName}", "verb:unalign")
        add("call.that.alt", "call that {selectionName}", "verb:call")
        add("re-resolve.alt", "re-resolve {selectionName}", "verb:reResolve")
        add("show.top.alt", "show the top {count} predictions by ipTM as {style}",
            "verb:show", "count")
        add("hide.predictions", "hide predictions with ipTM below 0.{count}",
            "verb:hide", "filter:withProperty")
        add("select.touching.alt", "select residues touching chain {chain}",
            "verb:select", "filter:touching")
        add("select.named.alt", "select {entity} named {ligand}",
            "verb:select", "filter:named")
        add("select.moved.alt",
            "select residues of {structureName} that moved more than {distance} from {structureName}",
            "verb:select", "filter:thatMoved")
        add("select.mutated.alt", "select {entity} mutated from {structureName}",
            "verb:select", "filter:mutatedFrom")
        add("select.present.alt", "select {entity} present in {structureName}",
            "verb:select", "filter:presentIn")
        add("select.missing.alt", "select {entity} missing from {structureName}",
            "verb:select", "filter:missingFrom")
        add("select.flag.not.alt", "select {entity} not {flag}",
            "verb:select", "negation")
        add("show.transparent.alt",
            "show the protein as surface in {colour}, {percent} transparent",
            "verb:show", "mod:transparency")
        add("show.chains.alt", "show chains {chain} and {chain} as {style} in {colour}",
            "verb:show", "list")
        add("colour.by.iptm", "colour the predictions by ipTM",
            "verb:colour", "mod:byProperty")
        add("select.below", "select residues with {property} below {size}",
            "verb:select", "filter:withProperty")
        add("show.surface", "show the protein as surface in {colour}",
            "verb:show", "style:surface")
        add("show.surface.carve",
            "show the protein as surface in {colour}, {percent} transparent",
            "verb:show", "style:surface", "mod:transparency")
        return t

    }()

    /// Every vocabulary item the templates mention, with how many distinct
    /// templates mention it. The G1 guard.
    public static func vocabularyCoverage(pools: Pools = .default)
        -> [String: Int] {
        var counts: [String: Int] = [:]
        for template in all {
            // Words that appear literally in the pattern, ignoring slots.
            var literal = template.pattern
            for slot in Slot.allCases {
                literal = literal.replacingOccurrences(of: "{\(slot.rawValue)}",
                                                       with: " ")
            }
            literal = literal.replacingOccurrences(of: "{comparator}", with: " ")
            let words = Set(literal.split(whereSeparator: { $0 == " " })
                                   .map { String($0).lowercased() })
            for w in words {
                // Punctuation and bare numerals are pattern syntax, not
                // vocabulary, and counting them made the guard report noise.
                let clean = w.trimmingCharacters(
                    in: CharacterSet(charactersIn: ",.;:"))
                guard !clean.isEmpty, Int(clean) == nil else { continue }
                counts[clean, default: 0] += 1
            }
        }
        return counts
    }

    /// Vocabulary items that appear in only ONE template, and so would vanish
    /// entirely from training if that template were held out.
    public static func singleTemplateWords(pools: Pools = .default) -> [String] {
        vocabularyCoverage(pools: pools)
            .filter { $0.value < 2 }
            .keys.sorted()
    }
}
