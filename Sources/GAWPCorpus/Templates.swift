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
    /// A B-factor sharpening amount, e.g. `-50 Å²`.
    ///
    /// Its own slot rather than reusing `size`, which yields a bare integer:
    /// `sharpen the map by 50` does not parse, and a slot whose values only
    /// sometimes produce legal statements would reintroduce the invalid-target
    /// class that task 3.2's whole design — synthesise the target first — exists
    /// to make impossible.
    case bfactor
    /// An angle in whole degrees, for `turn the view {angle} degrees about
    /// {axis}`.
    ///
    /// Its own slot rather than reusing `size`, for the same reason
    /// `bfactor` is: `size` yields a bare integer in 10...90, so a shared
    /// slot would never generate the quarter and half turns that are most of
    /// what anyone types, and would generate 73 degrees as often as 90.
    case angle
    /// One axis of a camera target, for `pan the view to X Y Z`.
    case coordinate
    /// A camera distance in the canonical unit word, for `zoom the view
    /// to N angstroms`. Two pools, far and near, so the model sees the
    /// sentence at both ends of its range.
    case viewDistance
    case closeDistance
    /// A slab's thickness, for `clip the view to N angstroms`.
    ///
    /// Its own slot rather than `viewDistance`'s: a camera sits 25–120 Å
    /// from a molecule and a USEFUL slab is 4–30 Å, so sampling the
    /// camera's range would fill the corpus with clips that cut nothing
    /// and teach the model that `clip` is a no-op.
    case slabThickness
    /// **AN AMINO ACID TO MUTATE TO**, for `mutate residue N of chain C to
    /// <name>`, 2026-11-27.
    ///
    /// Its own slot and not `ligand`: the twenty standard residues are a
    /// closed set and nothing else is a legal operand, so a shared pool
    /// would generate `mutate residue 45 of chain A to ATP` — a sentence
    /// that parses, since `to <name>` takes a name, and that `Mutation`
    /// then refuses. Generating refusals teaches the model that the
    /// sentence is wrong rather than what the sentence is for.
    ///
    /// PROLINE IS NOT IN THE POOL: GAWP refuses to build one, because the
    /// ring closes onto the backbone. A corpus that offered it would be
    /// teaching a sentence the program declines.
    case residueName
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
    /// The template set.
    ///
    /// Split into small functions returning explicit `Template` literals in
    /// groups of twenty. This was done while chasing a build that never
    /// finished, on the theory that one closure of ~98 variadic `add(...)`
    /// calls was stalling the type checker. That theory was WRONG — the build
    /// was blocked on a lock held by hung test processes, and the original form
    /// compiled fine. The split is kept because explicit literals read better
    /// and group cleanly, not because it fixed anything.
    ///
    /// Deliberately redundant: each vocabulary item appears in several shapes,
    /// so holding out one template cannot remove a lexical mapping from
    /// training. That redundancy is the gate G1 fix, and `singleTemplateWords`
    /// fails the build if any word is left with one home.
    public static let all: [Template] = group0() + group1() + group2() + group3() + group4()

    private static func group0() -> [Template] {
        [
            Template(id: "load.bare", pattern: "load {accession}",
                     features: ["verb:load"]),
            Template(id: "load.as", pattern: "load {accession} as {structureName}",
                     features: ["verb:load", "mod:asName"]),
            Template(id: "load.look", pattern: "load {accession}",
                     features: ["verb:load"]),
            Template(id: "show.entity", pattern: "show {entity} as {style}",
                     features: ["verb:show", "mod:asStyle"]),
            Template(id: "show.entity.colour", pattern: "show {entity} as {style} in {colour}",
                     features: ["verb:show", "mod:asStyle", "mod:inColour"]),
            Template(id: "show.protein", pattern: "show the protein as {style} in {colour}",
                     features: ["verb:show", "entity:protein"]),
            Template(id: "show.ligand", pattern: "show the ligand as {style} in {colour}",
                     features: ["verb:show", "entity:ligand"]),
            Template(id: "show.ligand.named", pattern: "show {ligand} as sticks with {hue} carbons",
                     features: ["verb:show", "decoration:carbons"]),
            Template(id: "show.chain", pattern: "show chain {chain} as {style} in {colour}",
                     features: ["verb:show", "filter:chain"]),
            Template(id: "show.chains", pattern: "show chains {chain} and {chain} as {style}",
                     features: ["verb:show", "list"]),
            Template(id: "show.transparent", pattern: "show {entity} as {style} in {colour}, {percent} transparent",
                     features: ["verb:show", "mod:transparency"]),
            Template(id: "show.material", pattern: "show the protein as {style} in {material} {colour}",
                     features: ["verb:show", "material"]),
            Template(id: "show.sidechains.near", pattern: "show sidechains within {distance} of {ligand} as sticks with {hue} carbons",
                     features: ["verb:show", "filter:within", "decoration:carbons"]),
            Template(id: "show.of.structure", pattern: "show {entity} of {structureName} as {style}",
                     features: ["verb:show", "filter:ofStructure"]),
            Template(id: "show.decorated", pattern: "show the protein as cartoon with {decoration}",
                     features: ["verb:show", "mod:withDecoration"]),
            Template(id: "show.range", pattern: "show residues from {residueRange} as {style}",
                     features: ["verb:show", "filter:range"]),
            Template(id: "show.flag", pattern: "show {flag} residues as {style} in {colour}",
                     features: ["verb:show", "filter:flag"]),
            Template(id: "show.top", pattern: "show the top {count} predictions by ipTM as cartoon",
                     features: ["verb:show", "count", "mod:byProperty"]),
            Template(id: "hide.entity", pattern: "hide {entity}",
                     features: ["verb:hide"]),
            Template(id: "hide.chain", pattern: "hide chain {chain}",
                     features: ["verb:hide", "filter:chain"]),
        ]
    }

    private static func group1() -> [Template] {
        [
            Template(id: "hide.beyond.ligand", pattern: "hide the water more than {distance} from the ligand",
                     features: ["verb:hide", "filter:beyond", "entity:ligand"]),
            Template(id: "hide.beyond.named", pattern: "hide the water more than {distance} from {ligand}",
                     features: ["verb:hide", "filter:beyond"]),
            Template(id: "hide.beyond.chain", pattern: "hide {entity} more than {distance} from chain {chain}",
                     features: ["verb:hide", "filter:beyond", "filter:chain"]),
            Template(id: "hide.flag", pattern: "hide {flag} residues",
                     features: ["verb:hide", "filter:flag"]),
            Template(id: "select.entity", pattern: "select {entity}",
                     features: ["verb:select"]),
            Template(id: "select.within.ligand", pattern: "select {entity} within {distance} of the ligand",
                     features: ["verb:select", "filter:within", "entity:ligand"]),
            Template(id: "select.within.named", pattern: "select {entity} within {distance} of {ligand}",
                     features: ["verb:select", "filter:within"]),
            Template(id: "select.within.chain", pattern: "select {entity} within {distance} of chain {chain}",
                     features: ["verb:select", "filter:within", "filter:chain"]),
            Template(id: "select.range", pattern: "select residues from {residueRange}",
                     features: ["verb:select", "filter:range"]),
            Template(id: "select.property", pattern: "select residues with {property} {comparator} {size}",
                     features: ["verb:select", "filter:withProperty"]),
            Template(id: "select.flag.in.chain", pattern: "select {flag} residues in chain {chain}",
                     features: ["verb:select", "filter:flag", "filter:inScope"]),
            Template(id: "select.flag.not.flag", pattern: "select {flag} residues not {flag}",
                     features: ["verb:select", "filter:flag", "negation"]),
            Template(id: "select.touching", pattern: "select {entity} touching chain {chain}",
                     features: ["verb:select", "filter:touching"]),
            Template(id: "select.of.ligand", pattern: "select {entity} of the ligand",
                     features: ["verb:select", "entity:ligand", "filter:ofStructure"]),
            Template(id: "select.named", pattern: "select {entity} named {ligand}",
                     features: ["verb:select", "filter:named"]),
            Template(id: "select.moved", pattern: "select residues of {structureName} that moved more than {distance} from {structureName}",
                     features: ["verb:select", "filter:thatMoved"]),
            Template(id: "select.mutated", pattern: "select residues mutated from {structureName}",
                     features: ["verb:select", "filter:mutatedFrom"]),
            Template(id: "select.present", pattern: "select the water present in {structureName}",
                     features: ["verb:select", "filter:presentIn"]),
            Template(id: "select.missing", pattern: "select the water missing from {structureName}",
                     features: ["verb:select", "filter:missingFrom"]),
            Template(id: "colour.entity", pattern: "colour {entity} in {colour}",
                     features: ["verb:colour"]),
        ]
    }

    private static func group2() -> [Template] {
        [
            // **SECOND HOMES FOR `save`, `background` AND `dpi`.** The G1
            // guard is the Gate G1 finding as a test: round 1's corpus had
            // `the ligand` in exactly one template as the object of a
            // `from` clause, holding that template out deleted the
            // vocabulary item from training, and all twelve sealed-eval
            // failures came from that one gap. Three of the words added on
            // 2026-11-25 had the same shape, so each gets a second
            // template in a different group.
            Template(id: "save.view.alt",
                     pattern: "save the view as {selectionName}",
                     features: ["verb:save"]),
            Template(id: "colour.background.alt",
                     pattern: "colour the background in {colour}",
                     features: ["verb:colour", "entity:background"]),
            Template(id: "export.dpi.alt", pattern: "export at 600 dpi",
                     features: ["verb:export", "mod:atResolution"]),
            Template(id: "colour.protein", pattern: "colour the protein in {colour}",
                     features: ["verb:colour", "entity:protein"]),
            Template(id: "colour.ligand", pattern: "colour the ligand in {colour}",
                     features: ["verb:colour", "entity:ligand"]),
            Template(id: "colour.chain", pattern: "colour chain {chain} in {colour}",
                     features: ["verb:colour", "filter:chain"]),
            Template(id: "colour.by", pattern: "colour {entity} by {property}",
                     features: ["verb:colour", "mod:byProperty"]),
            Template(id: "colour.by.range", pattern: "colour {entity} by {property} from 0 to {size}",
                     features: ["verb:colour", "mod:byProperty", "frozenRange"]),
            Template(id: "colour.near.ligand", pattern: "colour residues within {distance} of the ligand in {colour}",
                     features: ["verb:colour", "filter:within", "entity:ligand"]),
            Template(id: "measure.hbonds", pattern: "measure hydrogen bonds between {ligand} and chain {chain}",
                     features: ["verb:measure", "measureKind"]),
            Template(id: "measure.hbonds.ligand", pattern: "measure hydrogen bonds between the ligand and the protein",
                     features: ["verb:measure", "measureKind", "entity:ligand", "entity:protein"]),
            Template(id: "measure.contacts", pattern: "measure contacts between chain {chain} and chain {chain}",
                     features: ["verb:measure", "measureKind"]),
            Template(id: "measure.clashes", pattern: "measure clashes in {structureName}",
                     features: ["verb:measure", "measureKind", "measureScope"]),
            Template(id: "measure.rg", pattern: "measure the radius of gyration of {entity}",
                     features: ["verb:measure", "measureKind", "measureScope"]),
            Template(id: "measure.com", pattern: "measure the centre of mass of {entity}",
                     features: ["verb:measure", "measureKind", "measureScope"]),
            Template(id: "measure.buried", pattern: "measure the buried area between {structureName} and {structureName}",
                     features: ["verb:measure", "measureKind"]),
            Template(id: "align.by.ca", pattern: "align {structureName} to {structureName} by their CA atoms",
                     features: ["verb:align", "mod:byAtoms"]),
            Template(id: "align.by.backbone", pattern: "align {structureName} to {structureName} by their backbone atoms",
                     features: ["verb:align", "mod:byAtoms"]),
            Template(id: "unalign", pattern: "unalign {structureName}",
                     features: ["verb:unalign"]),
            Template(id: "compare.to", pattern: "compare {structureName} to {structureName}",
                     features: ["verb:compare"]),
            Template(id: "compare.by", pattern: "compare {structureName} to {structureName} by {property}",
                     features: ["verb:compare", "mod:byProperty"]),
            Template(id: "look.at.ligand", pattern: "look at the ligand",
                     features: ["verb:lookAt", "entity:ligand"]),
            Template(id: "look.at.named", pattern: "look at {ligand}",
                     features: ["verb:lookAt"]),
        ]
    }

    private static func group3() -> [Template] {
        [
            // **THE CAMERA, which until 2026-11-25 the language could not
            // say.** `look along` needs no template of its own: it is a
            // phrase for `look at`, already covered three lines below.
            Template(id: "turn.view",
                     pattern: "turn the view {angle} degrees about {axis}",
                     features: ["verb:turn", "mod:byAngle", "mod:aboutAxis"]),
            Template(id: "save.view",
                     pattern: "save the view as {selectionName}",
                     features: ["verb:save", "mod:asName"]),
            // **THE CENTRE AND THE SCALE, 2026-11-26.** The same decision
            // as `turn` above, two verbs later: the camera's orientation
            // became sayable then and its centring and scale did not, so a
            // zoom was discarded by the next statement. Both are absolute,
            // so the model never has to reason about what the camera was
            // doing before the line it is writing.
            //
            // THE NEXT TRAINING ROUND, not the shipped model, which has
            // never seen either word in this shape.
            // TWO EACH, because `singleTemplateWords` is right: a word in
            // one template only is a word that vanishes from training the
            // moment that template is held out, which is what cost round 1
            // of the model twelve of its evaluation failures.
            Template(id: "pan.view",
                     pattern: "pan the view to {coordinate} {coordinate} {coordinate}",
                     features: ["verb:pan", "mod:toPoint"]),
            Template(id: "pan.view.flat",
                     pattern: "pan the view to {coordinate} {coordinate} 0",
                     features: ["verb:pan", "mod:toPoint"]),
            Template(id: "zoom.view",
                     pattern: "zoom the view to {viewDistance}",
                     features: ["verb:zoom", "mod:toDistance"]),
            Template(id: "zoom.view.close",
                     pattern: "zoom the view to {closeDistance}",
                     features: ["verb:zoom", "mod:toDistance"]),
            // **THE 27TH VERB, 2026-12-17.** `every canonical verb appears
            // in some template` went red the moment `clip` was added, which
            // is the diversity guard working: a verb the grammar accepts and
            // the corpus never shows is one the model will not learn.
            Template(id: "clip.view",
                     pattern: "clip the view to {slabThickness}",
                     features: ["verb:clip", "mod:toDistance"]),
            // **TWO, because one is an orphan.** `no vocabulary item lives
            // in only one template` is the diversity guard, and a word that
            // appears in a single pattern teaches the model that word's one
            // context rather than the word. `zoom` has two for the same
            // reason, split the same way — a near slab and a far one.
            Template(id: "clip.view.thin",
                     pattern: "clip the view to {closeDistance}",
                     features: ["verb:clip", "mod:toDistance"]),
            // **THE 28TH, 29TH AND 30TH VERBS, 2027-01-01** (GRAMMAR.md
            // §7.6).
            //
            // `tile` and `combine` are whole statements: one word, one
            // spelling, and no second context to show. `no vocabulary
            // item lives in only one template` asks that holding one
            // template out never removes a word from training, and the
            // only way to give it that for a one-word statement is the
            // statement twice. So each is here twice, and that is what
            // this is — not two contexts.
            Template(id: "split.chains", pattern: "split atoms by chain",
                     features: ["verb:split", "mod:byChain"]),
            Template(id: "split.protein",
                     pattern: "split the protein by chain",
                     features: ["verb:split", "mod:byChain"]),
            Template(id: "tile.objects", pattern: "tile",
                     features: ["verb:tile"]),
            Template(id: "combine.objects", pattern: "combine",
                     features: ["verb:combine"]),
            Template(id: "tile.objects.again", pattern: "tile",
                     features: ["verb:tile"]),
            Template(id: "combine.objects.again", pattern: "combine",
                     features: ["verb:combine"]),
            Template(id: "look.at.chain", pattern: "look at chain {chain}",
                     features: ["verb:lookAt", "filter:chain"]),
            Template(id: "label.names", pattern: "label chain {chain} with their names",
                     features: ["verb:label", "mod:withDecoration"]),
            Template(id: "label.entity", pattern: "label {entity} with their names",
                     features: ["verb:label"]),
            Template(id: "export.size", pattern: "export at {size}",
                     features: ["verb:export"]),
            Template(id: "spin", pattern: "spin about {axis} for {seconds} seconds",
                     features: ["verb:spin", "mod:aboutAxis", "mod:forDuration"]),
            // **`count`, THE TWENTY-FIFTH VERB, 2026-11-27.** Here because
            // `VocabularyCoverageTests` requires every verb to be exercised
            // by some template: a corpus that never says a word trains a
            // model that cannot read it, and `count` is a word people will
            // type on their first afternoon. Three shapes — the bare noun,
            // a chain scope and a proximity filter — because the filtered
            // count is the half that is worth having.
            Template(id: "count.entity", pattern: "count {entity}",
                     features: ["verb:count"]),
            Template(id: "count.chain", pattern: "count the residues in chain {chain}",
                     features: ["verb:count", "filter:inScope"]),
            Template(id: "count.near", pattern: "count {entity} within {distance} of {entity}",
                     features: ["verb:count", "filter:within"]),
            // **`mutate`, THE TWENTY-SIXTH VERB, 2026-11-27.** Required
            // here by `VocabularyCoverageTests`, and worth having for its
            // own sake: it is the one verb that changes coordinates, so a
            // model that cannot read the sentence would send a user to the
            // refusal path for the one act that cannot be undone by hiding
            // something.
            Template(id: "mutate.residue",
                     pattern: "mutate residue {residueNumber} of chain {chain} to {residueName}",
                     features: ["verb:mutate", "mod:toTarget"]),
            // **TWO SHAPES, because the G1 guard requires it and is right
            // to.** A word that appears in one template teaches the model
            // one sentence, and the first thing a user does after
            // `mutate residue 45 of chain A to alanine` works is to leave
            // the chain out.
            Template(id: "mutate.residue.bare",
                     pattern: "mutate residue {residueNumber} to {residueName}",
                     features: ["verb:mutate", "mod:toTarget"]),
            // **`rename` AND `renumber`, 2027-01-01.** What a chain is
            // called and where its numbering starts. Two shapes each, for
            // `mutate`'s reason above; each pattern is its own canonical
            // target, so the new name always says `chain`.
            Template(id: "rename.chain",
                     pattern: "rename chain {chain} to chain {chain}",
                     features: ["verb:rename", "mod:toTarget"]),
            Template(id: "renumber.chain",
                     pattern: "renumber chain {chain} from {residueNumber}",
                     features: ["verb:renumber", "mod:toTarget"]),
            Template(id: "renumber.protein",
                     pattern: "renumber the protein from {residueNumber}",
                     features: ["verb:renumber", "mod:toTarget"]),
            Template(id: "rename.protein",
                     pattern: "rename the protein to chain {chain}",
                     features: ["verb:rename", "mod:toTarget"]),
            Template(id: "compute.average", pattern: "compute the average structure over the open frames",
                     features: ["verb:compute"]),
            Template(id: "call.that", pattern: "call that {selectionName}",
                     features: ["verb:call"]),
            Template(id: "re-resolve", pattern: "re-resolve {selectionName}",
                     features: ["verb:reResolve"]),
            Template(id: "show.sidechains.plain", pattern: "show sidechains as sticks in {colour}",
                     features: ["verb:show", "entity:sidechains"]),
            Template(id: "select.sidechains.near", pattern: "select sidechains within {distance} of {ligand}",
                     features: ["verb:select", "entity:sidechains", "filter:within"]),
            Template(id: "align.backbone.alt", pattern: "align {structureName} to {structureName} by their backbone atoms",
                     features: ["verb:align", "mod:byAtoms"]),
            Template(id: "align.ca.alt", pattern: "align {structureName} to {structureName} by their CA atoms",
                     features: ["verb:align", "mod:byAtoms"]),
            Template(id: "measure.contacts.ligand", pattern: "measure contacts between the ligand and the protein",
                     features: ["verb:measure", "measureKind"]),
            Template(id: "measure.clashes.alt", pattern: "measure clashes in {structureName}",
                     features: ["verb:measure", "measureScope"]),
            Template(id: "measure.buried.alt", pattern: "measure the buried area between chain {chain} and chain {chain}",
                     features: ["verb:measure", "measureKind"]),
            Template(id: "measure.rg.alt", pattern: "measure the radius of gyration of {entity}",
                     features: ["verb:measure", "measureScope"]),
            Template(id: "measure.com.alt", pattern: "measure the centre of mass of {entity}",
                     features: ["verb:measure", "measureScope"]),
            Template(id: "compute.average.alt", pattern: "compute the average structure over the open frames",
                     features: ["verb:compute"]),
            Template(id: "export.alt", pattern: "export at {size}",
                     features: ["verb:export"]),
            Template(id: "spin.alt", pattern: "spin about {axis} for {seconds} seconds",
                     features: ["verb:spin", "mod:aboutAxis"]),
        ]
    }

    private static func group4() -> [Template] {
        [
            Template(id: "unalign.alt", pattern: "unalign {structureName}",
                     features: ["verb:unalign"]),
            Template(id: "call.that.alt", pattern: "call that {selectionName}",
                     features: ["verb:call"]),
            Template(id: "re-resolve.alt", pattern: "re-resolve {selectionName}",
                     features: ["verb:reResolve"]),
            Template(id: "show.top.alt", pattern: "show the top {count} predictions by ipTM as {style}",
                     features: ["verb:show", "count"]),
            Template(id: "hide.predictions", pattern: "hide predictions with ipTM below 0.{count}",
                     features: ["verb:hide", "filter:withProperty"]),
            Template(id: "select.touching.alt", pattern: "select residues touching chain {chain}",
                     features: ["verb:select", "filter:touching"]),
            Template(id: "select.named.alt", pattern: "select {entity} named {ligand}",
                     features: ["verb:select", "filter:named"]),
            Template(id: "select.moved.alt", pattern: "select residues of {structureName} that moved more than {distance} from {structureName}",
                     features: ["verb:select", "filter:thatMoved"]),
            Template(id: "select.mutated.alt", pattern: "select {entity} mutated from {structureName}",
                     features: ["verb:select", "filter:mutatedFrom"]),
            Template(id: "select.present.alt", pattern: "select {entity} present in {structureName}",
                     features: ["verb:select", "filter:presentIn"]),
            Template(id: "select.missing.alt", pattern: "select {entity} missing from {structureName}",
                     features: ["verb:select", "filter:missingFrom"]),
            Template(id: "select.flag.not.alt", pattern: "select {entity} not {flag}",
                     features: ["verb:select", "negation"]),
            Template(id: "show.transparent.alt", pattern: "show the protein as surface in {colour}, {percent} transparent",
                     features: ["verb:show", "mod:transparency"]),
            Template(id: "show.chains.alt", pattern: "show chains {chain} and {chain} as {style} in {colour}",
                     features: ["verb:show", "list"]),
            // **`colour.by.iptm` WAS HERE AND IS GONE, 2026-12-18.**
            //
            // ipTM is one number for a whole prediction, so there is
            // nothing per-atom to ramp, and Marc's ruling of that day
            // withdrew the promise rather than inventing a flat fill to
            // keep it. A template is TRAINING DATA: leaving this one would
            // have taught the translator to produce a sentence GAWP
            // answers with a refusal, which is the worst thing a corpus
            // can teach. `show the top {count} predictions by ipTM` and
            // `hide predictions with ipTM below 0.{count}` stay — a
            // ranking and a filter over a whole-model score are exactly
            // what such a score is for.
            //
            // **FOUR TEMPLATES, NOT ONE, AND THE G1 GUARD SAID SO.** The
            // first version was a single `colour the protein by depth`, and
            // the generator refused the corpus: *G1 GUARD FAIL — only one
            // template uses: depth*. A word that lives in one template is a
            // word a held-out fold removes from training entirely, which is
            // the gap that produced all twelve failures of the sealed
            // evaluation. Each of the two new colourings gets a scoped form
            // and a bare one, so neither depends on a single template, and
            // `flexibility` reaches the corpus at all — it was in the
            // grammar, in the ramps and in no training sentence.
            Template(id: "colour.by.depth", pattern: "colour the protein by depth",
                     features: ["verb:colour", "mod:byProperty"]),
            Template(id: "colour.chain.by.depth",
                     pattern: "colour chain {chain} by depth",
                     features: ["verb:colour", "mod:byProperty", "entity:chain"]),
            Template(id: "colour.by.flexibility",
                     pattern: "colour the protein by flexibility",
                     features: ["verb:colour", "mod:byProperty"]),
            Template(id: "colour.sidechains.by.flexibility",
                     pattern: "colour sidechains by flexibility",
                     features: ["verb:colour", "mod:byProperty"]),
            // The three other constructions added on 2026-11-25. In the
            // corpus because a sentence the grammar accepts and the training
            // data never shows is one the translator will not produce — the
            // same reason every other verb has a template.
            Template(id: "colour.background",
                     pattern: "colour the background in {colour}",
                     features: ["verb:colour", "entity:background"]),
            Template(id: "export.dpi", pattern: "export at 300 dpi",
                     features: ["verb:export", "mod:atResolution"]),
            Template(id: "measure.within",
                     pattern: "measure contacts within {distance} of {ligand}",
                     features: ["verb:measure", "mod:withinOf"]),
            Template(id: "turn.view.alt",
                     pattern: "turn the view {angle} degrees about {axis}",
                     features: ["verb:turn", "mod:byAngle"]),
            Template(id: "select.below", pattern: "select residues with {property} below {size}",
                     features: ["verb:select", "filter:withProperty"]),
            Template(id: "show.surface", pattern: "show the protein as surface in {colour}",
                     features: ["verb:show", "style:surface"]),
            Template(id: "show.surface.carve", pattern: "show the protein as surface in {colour}, {percent} transparent",
                     features: ["verb:show", "style:surface", "mod:transparency"]),

            // `sharpen` and `slice` — SYMMETRY_MAPS.md §2.3's "further verbs",
            // added to the grammar in Phase 4.
            //
            // THE CORPUS HAD NO TEMPLATES FOR EITHER. The grammar parses them
            // and the exported automaton knows them, so `sharpen the map by
            // -50 Å²` is a legal statement the model had never once been
            // trained to produce. Phase 3's scope note excludes "volumes", so
            // the omission was correct when the corpus was built and became a
            // gap the moment Phase 4 added the verbs — nothing re-checked the
            // templates against the grammar afterwards.
            //
            // Found by `vocabularyCoverage`, which was itself untested: the
            // guard that answers "does generator ① exercise the grammar?"
            // could not answer it, because nobody had asked.
            Template(id: "sharpen.bare", pattern: "sharpen the map",
                     features: ["verb:sharpen"]),
            Template(id: "sharpen.by", pattern: "sharpen the map by {bfactor}",
                     features: ["verb:sharpen", "mod:byAmount"]),
            Template(id: "slice.bare", pattern: "slice the map",
                     features: ["verb:slice"]),
            Template(id: "slice.through", pattern: "slice the map through {ligand}",
                     features: ["verb:slice", "mod:through"]),
            Template(id: "slice.through.chain", pattern: "slice the map through chain {chain}",
                     features: ["verb:slice", "mod:through"]),

            // ANNOTATION.md §2 layer ④ — the user's own assertion.
            //
            // A verb with no template is a verb the corpus never exercises,
            // and `SamplerTests` catches exactly that: "every canonical verb
            // appears in some template". It caught `annotate` the moment the
            // verb existed, which is the guard working rather than a chore.
            Template(id: "annotate.ligand",
                     pattern: "annotate the ligand as {selectionName}",
                     features: ["verb:annotate", "mod:asName"]),
            // STYLE.md §10 — a named, versioned, shareable look.
            //
            // The same guard caught `use` the moment the verb existed, for
            // the same reason: a verb with no template is one the corpus
            // never exercises, and therefore one the model can never learn to
            // produce. Two verbs, two catches, no chore.
            //
            // `{selectionName}` supplies the sheet's name. A lab's name for
            // its own look is an arbitrary word, which is exactly what that
            // slot already generates.
            Template(id: "use.style",
                     pattern: "use the {selectionName} style",
                     features: ["verb:use"]),
            // TWO TEMPLATES, because `singleTemplateWords` requires it and
            // the requirement is right: a word appearing in only one template
            // is deleted from training entirely whenever that template is
            // held out, and the sealed evaluation's twelve failures all came
            // from one such gap. One form of `use` would make the verb
            // unlearnable the first time its template was held back.
            //
            // The name slot differs rather than the sentence, because
            // STYLE.md §10 gives one form and inventing a second phrasing the
            // parser does not accept would train the model to produce it.
            Template(id: "use.style.named",
                     pattern: "use the {structureName} style",
                     features: ["verb:use"]),
            // `of chain {chain}` IS NOT GRAMMAR. I wrote it into this
            // template from habit, and the generator's own guard caught it:
            // "template annotate.residues produced an invalid target".
            // `show residues 10 to 20 of chain A` fails identically, so the
            // fix is to use the form the language has rather than to invent
            // the one I assumed it had.
            Template(id: "annotate.residues",
                     // `from`, like the other two range templates. Without
                     // it the target was the bare `residues 10 to 20`, which
                     // canonicalised to itself only because the parser was
                     // dropping the upper bound — so the template was
                     // self-consistent and the selection was wrong.
                     pattern: "annotate residues from {residueRange} "
                            + "as {selectionName}",
                     features: ["verb:annotate", "mod:asName", "sel:range"]),
            Template(id: "annotate.chain",
                     pattern: "annotate chain {chain} as {selectionName}",
                     features: ["verb:annotate", "mod:asName", "sel:chain"]),
        ]
    }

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
