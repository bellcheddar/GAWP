/// GRAMMAR.md §4 — the closed verb set. `work on` is deliberately absent: it is
/// input-only and expanded away by the canonicaliser (§7.3).
public enum Verb: String, CaseIterable, Sendable, Equatable {
    case load, show, hide, colour, select, call, measure, align, unalign
    case compare, label, lookAt, spin, compute, export, reResolve
    /// `sharpen the map by −50 Å²` and `slice the map through ATP`
    /// (SYMMETRY_MAPS.md §2.3, "Further verbs").
    case sharpen, slice
    // STYLE.md §11's grammar delta states it outright: `verbs += "use"
    // style-sheet`. Twentieth verb, added the same way `sharpen` and `slice`
    // came from SYMMETRY_MAPS.md and `annotate` from ANNOTATION.md — the
    // count is corrected in GRAMMAR.md's decision log rather than a spec's
    // own example being left unparseable (R1).
    case use
    /// `annotate the catalytic triad as "the nucleophile elbow"`
    /// (ANNOTATION.md §2, layer ④).
    ///
    /// Layer ④ is the one that has nowhere else to live: *"a structural
    /// biologist's most valuable annotations are the ones they worked out
    /// themselves, and no existing tool gives them anywhere to live except a
    /// lab-book photo."* Making it a VERB rather than a side panel is what
    /// makes it versioned, frozen and exportable — because §1 then carries it
    /// in the script with everything else.
    case annotate

    public var canonical: String {
        switch self {
        case .lookAt: return "look at"
        case .reResolve: return "re-resolve"
        default: return rawValue
        }
    }
}

public enum Entity: String, Sendable, Equatable, CaseIterable {
    case atoms, residues, chains, sidechains, backbone
    case protein, ligand, water, hydrogens, metals
    /// DNA or RNA. `GRAMMAR.md` §5 listed no nucleic-acid entity at all, so
    /// the grammar could not say "the DNA" — and `the protein` matched any
    /// polymer, which meant it matched the DNA instead. A viewer that cannot
    /// name nucleic acid cannot make a figure of a protein–DNA complex, which
    /// is a large share of structural biology. Added to §5 and recorded in
    /// §14, the way `FORMAT` was.
    case nucleicAcid = "the nucleic acid"
    case helices, sheets, loops, interface, pocket
    case structures, predictions, models, frames, seeds, classes, both
    /// A volume. SYMMETRY_MAPS.md §2.3 writes `show the map within 2 Å of ATP`
    /// and `colour the map by local resolution`, so `the map` has to be a noun
    /// that accepts filters and property ramps — which only an entity can be.
    /// As a bare literal it could take neither.
    case map
    /// **The Ramachandran plot, as a noun.**
    ///
    /// Marc asked for it on 2026-11-23: "Add the ramachandran to grammar and
    /// as an overlay on the workspace". Added as an ENTITY rather than as a
    /// 21st verb, following `the map` exactly — §4's verb list is closed and
    /// a plot is a thing you show, not a new thing you do. `show the
    /// ramachandran` and `hide the ramachandran` then come free, and so does
    /// `colour the ramachandran by …` if a ramp is ever wanted.
    ///
    /// It is NOT a selection of atoms, and the selection engine says so
    /// rather than returning an empty one: a plot has no atoms, and an empty
    /// selection would make `show the ramachandran` draw nothing and report
    /// success.
    case ramachandran

    public var canonical: String {
        switch self {
        case .protein: return "the protein"
        case .ligand: return "the ligand"
        case .interface: return "the interface"
        case .pocket: return "the pocket"
        case .map: return "the map"
        case .ramachandran: return "the ramachandran"
        default: return rawValue
        }
    }

    /// Singular form, used when a noun phrase names one thing (`chain A`).
    public var singular: String {
        switch self {
        case .atoms: return "atom"
        case .residues: return "residue"
        case .chains: return "chain"
        case .helices: return "helix"
        case .sheets: return "sheet"
        case .loops: return "loop"
        case .structures: return "structure"
        case .predictions: return "prediction"
        case .models: return "model"
        case .frames: return "frame"
        case .metals: return "metal"
        default: return canonical
        }
    }
}

/// A keyword-led filter. GRAMMAR.md §5.1.
///
/// `canonical` carries this filter's rendered form so round-trip is exact, while
/// `kind` and `operands` give the selection engine (task 1.10) what it needs.
public struct Filter: Equatable, Sendable {
    /// `CaseIterable` so a test can enumerate the cases instead of listing
    /// them by hand. My first version of that test typed the list out and
    /// got two names wrong (`property` for `withProperty`, `moved` for
    /// `thatMoved`) and missed `without` entirely — the same drift the
    /// vocabulary tables are shared to avoid.
    public enum Kind: String, Sendable, CaseIterable {
        case inScope, range, named, within, beyond, touching, withProperty
        case ofStructure, thatMoved, mutatedFrom, presentIn, missingFrom
        case equivalent, atMember, flag, when, byProperty
        /// `sidechains without hydrogens` — GRAMMAR.md §5.4 names `without
        /// hydrogens` as a legal unary negation alongside `not buried`.
        case without
    }
    public var kind: Kind
    public var negated: Bool
    public var canonical: String
    public var operands: [String]

    public func render() -> String {
        // A single-residue range renders as the bare number, because that is
        // the form GRAMMAR.md §9.1 writes: `show residue 238 of the mutant`.
        // Internally it stays a `from N to N` range so there is one
        // representation to reason about, but `from 238 to 238` is not what
        // anyone types or wants to read back.
        if kind == .range, operands.count == 2, operands[0] == operands[1] {
            return negated ? "not " + operands[0] : operands[0]
        }
        return negated ? "not " + canonical : canonical
    }
}

public struct CountSpec: Equatable, Sendable {
    public var superlative: String?   // "the top", "the best", "the first"
    public var number: Int?
}

public struct NounPhrase: Equatable, Sendable {
    public var count: CountSpec?
    public var entity: Entity
    /// Whether the author wrote the plural form; rendering preserves it.
    public var plural: Bool = true
    /// Whether a definite article was written (`the predictions` vs `predictions`).
    /// Both appear in GRAMMAR.md §12, so the author's choice is preserved.
    public var definite: Bool = false
    public var list: [String] = []
    public var listIsUnion: Bool = false
    /// Flag filters written adjectivally before the entity ("hydrophobic residues").
    public var adjectives: [Filter] = []
    /// Keyword-led filters following the entity.
    public var postFilters: [Filter] = []

    /// All filters, in reading order. Juxtaposition means AND (GRAMMAR.md §5.2).
    public var filters: [Filter] { adjectives + postFilters }
}

public indirect enum ObjectPhrase: Equatable, Sendable {
    case noun(NounPhrase)
    case reference(String)
    case literal(String)
    /// **TWO OR MORE NOUN PHRASES, JOINED BY `and`.**
    ///
    /// GRAMMAR.md §588 carried this as an open item for the author from
    /// 2026-11-19: §9's own worked example —
    ///
    ///     show residue 238 of the mutant and the equivalent residue of wild type
    ///
    /// could not parse, because §5 gives `noun-phrase := [count] entity
    /// list? filter*` with **no conjunction of noun phrases**. The
    /// `equivalent` filter it needs was built; the `and` joining two clauses
    /// sat outside the grammar by one production. Marc authorised the
    /// addition on 2026-11-23.
    ///
    /// **IT BINDS AT THE NOUN PHRASE, NEVER AT THE FILTER.** §5.2 is explicit
    /// that `and`/`or` never joins filters, so
    ///
    ///     select residues from 44 to 50 of chain A and chain B
    ///
    /// is the union of "residues 44 to 50 of chain A" with "chain B" —
    /// NOT "of chain A and chain B". That reading is forced by §5.2 and is
    /// not a choice made here; a user who wants the other meaning writes two
    /// statements, which is also what makes the figure's script say which
    /// they meant.
    case conjunction([ObjectPhrase])

    public var nounPhrase: NounPhrase? {
        if case .noun(let n) = self { return n }
        return nil
    }
    /// The parts of a conjunction, or this phrase alone.
    ///
    /// Callers that resolve or inspect an object want "every phrase in it",
    /// and writing that as a switch at each site is how one of them ends up
    /// handling only the first.
    public var parts: [ObjectPhrase] {
        if case .conjunction(let list) = self { return list }
        return [self]
    }
    public var text: String {
        switch self {
        case .noun(let n): return Renderer.noun(n)
        case .reference(let r), .literal(let r): return r
        case .conjunction(let list):
            return list.map(\.text).joined(separator: " and ")
        }
    }
}

/// Modifiers and verb arguments. Same pragmatic shape as `Filter`.
public struct Modifier: Equatable, Sendable {
    /// `CaseIterable` for the same reason as `Filter.Kind`.
    public enum Kind: String, Sendable, CaseIterable {
        case asStyle, inColour, byProperty, withDecoration, atSize
        case transparency, toTarget, byAtoms, betweenAnd, asName, withFile
        case fromDirection, aboutAxis, forDuration, overFrames, atMember, forTarget
        /// `slice the map through ATP` (SYMMETRY_MAPS.md §2.3).
        case throughPoint
        /// `show the difference map at 3 sigma` (SYMMETRY_MAPS.md §2.2).
        case atSigma
    }
    public var kind: Kind
    public var canonical: String
    public var operands: [String]
    /// Rendered with a leading comma (STYLE.md transparency idiom).
    public var commaPrefixed: Bool = false
}

public struct Statement: Equatable, Sendable {
    public var verb: Verb
    /// Overrides `verb.canonical` on render for the two-word `call that` /
    /// `call those` forms (GRAMMAR.md §4).
    public var verbPhrase: String?
    public var object: ObjectPhrase?
    public var modifiers: [Modifier] = []
    public var bindings: [FreezeBinding] = []
    public var trailingComment: String?

    public var isFrozen: Bool { !bindings.isEmpty }

    public func render(locale: ScriptLocale = .enGB) -> String {
        Renderer.statement(self, locale: locale)
    }
}
