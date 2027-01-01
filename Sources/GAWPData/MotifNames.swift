import Foundation

/// **A MOTIF A DATABASE NAMED IS A MOTIF THE USER CAN SELECT.**
///
/// `ANNOTATION.md` §2 lists four sentences as the point of carrying several
/// numbering frames at once:
///
///     select 6.48                  # GPCRdb
///     select the DFG motif         # KLIFS
///     select CDR-H3                # IMGT
///     select switch II             # P-loop NTPase G3 motif
///
/// **On 2026-12-06 all four refused, and two of them refused on data the
/// app already had in hand.** KLIFS motifs and GPCRdb segments are fetched,
/// mapped onto residue indices, written to `Structure.motifs`, used to
/// colour the figure, used to orient the load, used to title the legend and
/// read back by `StructureFacts` to answer *"what motifs does this kinase
/// have"* in prose. The one thing they never reached was the selection
/// engine, so GAWP would tell a user in writing that 1ATP has a DFG motif
/// at Asp184 and then answer `nothing in this structure is called 'the DFG
/// motif'` when they asked for it. That is this project's commonest defect
/// — built, and wired on every path but one — and it is worth saying that
/// no test caught it because every test asked the panel, which was right.
///
/// This type is the matching rule, kept apart from the engine so it can be
/// tested on names alone.
/// Deliberately INTERNAL, and the reachability suite is why. It asked, on
/// 2026-12-06, which module outside `GAWPData` names this type, and the
/// answer is none: the feature reaches a user through `Structure.motifs`,
/// `Structure.motifSource` and the selection engine, all of which live
/// here. A `public` type nobody outside can name is either dead or a
/// feature with no path to it, and the right answer to that question was
/// not to invent a call site but to stop claiming it is API.
enum MotifNames {

    /// **ONE SPELLING, SO BOTH SIDES NORMALISE THE SAME WAY.**
    ///
    /// The stored names come from the databases and are not typeable: KLIFS
    /// answers `αC` and `g.l`, GPCRdb answers `TM3`, and nobody reaching for
    /// the αC helix types a Greek alpha. The query and the stored name go
    /// through this same function, so a match is symmetric by construction
    /// rather than by a table of spellings somebody has to maintain.
    ///
    /// What it does, and why each step is here:
    ///
    /// - `α`/`alpha` → `a` and `β`/`beta` → `b`, so `αC`, `aC` and `alpha-C`
    ///   are one name, and `β3`, `b3` and `beta3` are one name.
    /// - the words `motif`, `segment`, `region` and `helix` come off the
    ///   end, so `the DFG motif` matches the stored `DFG motif` and the bare
    ///   `DFG` matches both. `loop` does NOT come off: the glycine-rich loop
    ///   is not called `glycine-rich`.
    /// - a leading `the` comes off, because the grammar's own examples use
    ///   it on one line and not on the next.
    /// - all whitespace, hyphens, underscores and full stops go, so
    ///   `CDR-H3`, `CDR H3` and `CDRH3` are one name, and `g.l` is `gl`.
    static func normalise(_ raw: String) -> String {
        var t = raw.lowercased()
        // Greek before anything else: `α` is one character and `alpha` is
        // five, and a later space-strip would otherwise glue `alpha` to what
        // follows it in one spelling but not the other.
        for (from, to) in [("α", "a"), ("alpha", "a"),
                           ("β", "b"), ("beta", "b")] {
            t = t.replacingOccurrences(of: from, with: to)
        }
        if t.hasPrefix("the ") { t = String(t.dropFirst(4)) }
        for tail in [" motif", " segment", " region", " helix"] {
            if t.hasSuffix(tail) { t = String(t.dropLast(tail.count)) }
        }
        // Done last: the suffix tests above need the space to be there.
        t.removeAll { $0 == " " || $0 == "-" || $0 == "_" || $0 == "." }
        return t
    }

    /// **ONE REGION, SEVERAL NAMES PEOPLE ACTUALLY USE.**
    ///
    /// `ANNOTATION.md` §2 asks for `select switch II` and glosses it *"P-loop
    /// NTPase G3 motif"* — the spec itself treats the two as one thing, and a
    /// structural biologist will type either. The same region cannot be
    /// stored under two names without the figure having to choose one, so
    /// the stored name is the canonical one and the rest resolve through
    /// here.
    ///
    /// An alias is a SPELLING, never a definition: nothing in this table
    /// widens what a region covers, and adding a row cannot change a figure.
    /// Both sides are already normalised, so the keys are written through
    /// `normalise` rather than by hand.
    static let aliases: [String: String] = aliasTable.table

    /// **THE SPELLINGS, KEPT BECAUSE A TEST NEEDS THEM AND THE KEYS NO
    /// LONGER HAVE THEM.**
    ///
    /// `aliases` is keyed by `normalise`d text, so `cross-brace zinc
    /// module` is stored as `crossbracezincmodule` and the human spelling
    /// is gone. That is fine for lookup and useless for the one check
    /// that matters: can a user actually TYPE this? Three times now a
    /// name has shipped that the grammar rejects before any table is
    /// consulted — `helix 12`, `zinc module`, `zinc brace` — and each
    /// time the entry was a guard that could not fire, invisible to every
    /// test because the test spelled the phrase the same wrong way.
    /// `GAWPGrammarTests` parses every string in here.
    static let aliasSpellings: [String] = aliasTable.spellings

    private static let aliasTable:
        (table: [String: String], spellings: [String]) = {
        var table: [String: String] = [:]
        var spellings: [String] = []
        /// Records one spelling. The `precondition` is here because a
        /// duplicate key in a dictionary LITERAL traps at startup with
        /// no clue which key it was: `LxxLL motif` and `LxxLL` collapse
        /// to the same key once the suffix is stripped, and finding that
        /// out cost a debugger session. This names the offender.
        func alias(_ spelling: String, _ canonical: String) {
            let key = normalise(spelling)
            precondition(table[key] == nil, """
                two aliases normalise to \(key): \(spelling) is already                 taken. `normalise` strips a trailing " motif", " segment",                 " region" and " helix", so two spellings that differ only                 in a suffix are one key.
                """)
            table[key] = normalise(canonical)
            spellings.append(spelling)
        }

        alias("G3 box", "switch II")
        alias("G3", "switch II")
        alias("DxxG", "switch II")
        alias("P-loop", "G1 box")
        alias("G1", "G1 box")
        alias("Walker A", "G1 box")
        alias("G4", "G4 box")
        alias("NKxD", "G4 box")
        alias("G5", "G5 box")
        alias("SAK", "G5 box")
        // Doyle 1998 calls the filter's five residues the *signature
        // sequence*, and that is still what channel people say.
        alias("signature sequence", "selectivity filter")
        alias("selectivity gate", "selectivity filter")
        alias("K+ channel signature", "selectivity filter")
        // What the field calls it. `LxxLL motif` is NOT a separate entry:
        // `normalise` strips a trailing " motif", so it already arrives
        // here as `lxxll` — and writing both was a duplicate key that
        // trapped at startup rather than at compile time.
        alias("LxxLL", "NR box")
        alias("coactivator motif", "NR box")
        // **`catalytic triad` IS AN ALIAS, NOT THE STORED NAME.** The
        // stored name is `charge-relay triad`, because that is what two
        // hydrogen bonds across a histidine measure — the spike
        // glycoprotein has one and is no enzyme. An alias is a SPELLING:
        // somebody who types `the catalytic triad` gets the residues, and
        // the legend and the panel still say what was actually measured.
        // Blow's own 1969 term for it is kept too.
        alias("catalytic triad", "charge-relay triad")
        alias("triad", "charge-relay triad")
        alias("charge-relay system", "charge-relay triad")
        // Spellings for the zinc module. `RING` and `PHD finger` are NOT
        // here: they are not spellings of this, they are the two folds
        // this measurement cannot tell apart, and they are refused by
        // name in `FamilyMotifs.unplaceable`.
        // **`zinc module` AND `zinc brace` ARE NOT HERE, and the reason
        // is the grammar, not the chemistry.** `zinc` is an element
        // token: `select zinc` means the ZN atoms, correctly, and
        // `select the zinc module` dies with *Expected end of statement,
        // found "module"* before any alias is consulted. Both entries
        // were written, both were unreachable, and an alias that cannot
        // be reached is a guard that cannot fail — this project has
        // deleted three of those already. The spellings below are the
        // ones measured to parse.
        alias("cross-brace", "cross-brace zinc module")
        alias("cross-brace module", "cross-brace zinc module")
        return (table, spellings)
    }()

    /// **WHICH STORED MOTIF A PHRASE NAMES, or nil.**
    ///
    /// Returns the name as the DATABASE spelled it, not as the user typed
    /// it, so everything downstream — the legend row, the freeze record, the
    /// `note` the panel prints — says what the source says. A selection that
    /// renamed its own motif on the way through would put a name in a
    /// published figure that no database uses.
    static func match(_ query: String,
                             in motifs: [Int: String]) -> String? {
        let typed = normalise(query)
        guard !typed.isEmpty else { return nil }
        let want = aliases[typed] ?? typed
        // Sorted, so two stored names that normalise alike resolve to the
        // same one on every load. They should not exist, but a selection
        // that silently depended on dictionary order would be a defect that
        // only shows up in someone else's session.
        for name in Set(motifs.values).sorted() where normalise(name) == want {
            return name
        }
        return nil
    }

    /// **THE DFG MOTIF, WHERE THE SOURCE STORES `xDFG`.**
    ///
    /// The header of this file gives `select the DFG motif` as the
    /// sentence the whole type exists for, and on 1ATP with KLIFS loaded
    /// it answered *nothing in this structure is called 'the DFG motif'*
    /// — seen on 2027-01-01, the first time the offline path could load
    /// the annotation and so the first time anything but the app could
    /// ask. KLIFS numbers the pocket `xDFG.80` to `xDFG.83`: four
    /// positions under one name, the residue before the motif and then
    /// the three. So no stored motif is called DFG, and the match failed.
    ///
    /// The three are the last three of the four. When the structure does
    /// not model all four the run cannot be counted off, and the whole of
    /// what KLIFS named is returned rather than a guess at which went
    /// missing. Nil when the phrase is not the DFG motif or there is no
    /// `xDFG` to read it from.
    static func dfg(_ query: String, in motifs: [Int: String]) -> [Int]? {
        guard normalise(query) == normalise("DFG motif"),
              let stored = Set(motifs.values).sorted()
                .first(where: { normalise($0) == normalise("xDFG") })
        else { return nil }
        let all = residues(named: stored, in: motifs)
        return all.count == 4 ? Array(all.dropFirst()) : all
    }

    /// The residue indices one stored motif covers.
    static func residues(named name: String,
                                in motifs: [Int: String]) -> [Int] {
        motifs.filter { $0.value == name }.keys.sorted()
    }

    /// **NAMES A SOURCE WOULD KNOW, AND WHICH SOURCE KNOWS THEM.**
    ///
    /// This exists so a refusal can be true. Without it, asking for the DFG
    /// motif on a kinase loaded with no network gets `nothing in this
    /// structure is called 'the DFG motif'`, which is false twice over: the
    /// structure has one, and GAWP knows which database would name it. R2
    /// says a missing feature must be loud, and "loud" here means naming the
    /// source that was not asked rather than denying the motif exists.
    ///
    /// Only names that are MEANINGLESS outside their family belong here. A
    /// generic word would make the refusal claim a family the file may not
    /// be in.
    /// **NAMED ONE BY ONE, NOT FILTERED OUT OF A TABLE.**
    ///
    /// The first version of this looped over `MotifGrouping.klifsNames` and
    /// dropped the entries beginning `b` to keep β1–β8 out. `β` is not `b`,
    /// so it dropped nothing and the list silently included every generic
    /// word in the table — a guard that could not fail, in a type whose job
    /// is to make a refusal true.
    ///
    /// `hinge`, `linker`, `β1`–`β8` and `β-sheet linker` are deliberately
    /// absent. A β3 is a β3 in any fold and `the hinge` is `GRAMMAR.md` §6
    /// vague; claiming KLIFS would name either, in a file that may be no
    /// kinase at all, trades one false sentence for another.
    static let vocabulary: [String: String] = [
        normalise("DFG motif"): "KLIFS",
        normalise("xDFG"): "KLIFS",
        normalise("glycine-rich loop"): "KLIFS",
        normalise("αC helix"): "KLIFS",
        normalise("gatekeeper"): "KLIFS",
        normalise("TM1"): "GPCRdb", normalise("TM2"): "GPCRdb",
        normalise("TM3"): "GPCRdb", normalise("TM4"): "GPCRdb",
        normalise("TM5"): "GPCRdb", normalise("TM6"): "GPCRdb",
        normalise("TM7"): "GPCRdb", normalise("H8"): "GPCRdb",
        normalise("ICL1"): "GPCRdb", normalise("ICL2"): "GPCRdb",
        normalise("ICL3"): "GPCRdb", normalise("ECL1"): "GPCRdb",
        normalise("ECL2"): "GPCRdb", normalise("ECL3"): "GPCRdb",
    ]

    /// The database that would name this phrase, when GAWP can tell.
    static func sourceThatNames(_ query: String) -> String? {
        vocabulary[normalise(query)]
    }
}

extension Structure {

    /// **REGIONS AND SITES, WHICH IS WHAT "THE MOTIFS" MEANS HERE.**
    ///
    /// `MotifRegions.split` sends a residue into `sites` when it is not
    /// part of a run of three, so a family of scattered residues lives
    /// there and not in `motifs`: the charge-relay triad is three
    /// residues that are not adjacent, and the cross-brace zinc module is
    /// eight. Anything asking "does this structure have a motif called X"
    /// has to look at both, and `motifs` wins a residue both name — the
    /// same precedence `MotifPrecedence` applies between sources, because
    /// a region is the better answer where one exists.
    ///
    /// **THIS EXISTS BECAUSE THE ASSUMPTION HAS BEEN WRONG FOUR TIMES.**
    /// `MMCIFReader` records three: the selection engine had it right, the
    /// annotation panel did not, and nor did the line setting
    /// `motifSource`. The fourth was `motifNamed` below, written against
    /// `motifs` alone, which found nothing for either computed family and
    /// shipped a legend with no key for the colour it was meant to
    /// explain.
    ///
    /// **"ONE PROPERTY NOW, NAMED ONCE" IS WHAT THIS COMMENT SAID WHILE
    /// TWO MORE COPIES WERE STILL THERE.** The merge was written out in
    /// FIVE places, not three; the first consolidation converted the
    /// three it had found and declared the job done. `computedAnswer` in
    /// GAWPApp and the family-order loop in `StructureFacts` were still
    /// spelling it inline an hour later, both of them correct, which is
    /// exactly why nothing complained.
    ///
    /// A count of the copies you found is not a count of the copies there
    /// are. Grep for the shape, not for the ones you remember editing.
    public var assignedMotifs: [Int: String] {
        (motifs ?? [:]).merging(sites ?? [:]) { a, _ in a }
    }

    /// **THE MOTIF A TYPED PHRASE NAMES, IN THIS STRUCTURE'S SPELLING.**
    ///
    /// The renderer needs this to give a motif coloured by name a key in
    /// the legend, and it cannot do the matching itself: `MotifNames` is
    /// internal on purpose, because a matching rule that two modules each
    /// implement is two matching rules. The comment on that type says a
    /// `public` type nobody outside can name is either dead or a feature
    /// with no path to it; the answer to needing it outside is this
    /// method, not making the rule public.
    ///
    /// It asks `MotifNames.match`, so it honours the aliases and the
    /// normalisation every other surface honours: `cross-brace` finds the
    /// cross-brace zinc module, as typing it into the command bar does.
    public func motifNamed(_ phrase: String) -> String? {
        let assigned = assignedMotifs
        guard !assigned.isEmpty else { return nil }
        return MotifNames.match(phrase, in: assigned)
    }
}
