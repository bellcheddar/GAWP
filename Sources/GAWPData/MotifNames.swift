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
    static let aliases: [String: String] = [
        normalise("G3 box"): normalise("switch II"),
        normalise("G3"): normalise("switch II"),
        normalise("DxxG"): normalise("switch II"),
        normalise("P-loop"): normalise("G1 box"),
        normalise("G1"): normalise("G1 box"),
        normalise("Walker A"): normalise("G1 box"),
        normalise("G4"): normalise("G4 box"),
        normalise("NKxD"): normalise("G4 box"),
        normalise("G5"): normalise("G5 box"),
        normalise("SAK"): normalise("G5 box"),
        // Doyle 1998 calls the filter's five residues the *signature
        // sequence*, and that is still what channel people say.
        normalise("signature sequence"): normalise("selectivity filter"),
        normalise("selectivity gate"): normalise("selectivity filter"),
        normalise("K+ channel signature"): normalise("selectivity filter"),
        // What the field calls it. `LxxLL motif` is NOT a separate entry:
        // `normalise` strips a trailing " motif", so it already arrives
        // here as `lxxll` — and writing both was a duplicate key that
        // trapped at startup rather than at compile time.
        normalise("LxxLL"): normalise("NR box"),
        normalise("coactivator motif"): normalise("NR box"),
        // **`catalytic triad` IS AN ALIAS, NOT THE STORED NAME.** The
        // stored name is `charge-relay triad`, because that is what two
        // hydrogen bonds across a histidine measure — the spike
        // glycoprotein has one and is no enzyme. An alias is a SPELLING:
        // somebody who types `the catalytic triad` gets the residues, and
        // the legend and the panel still say what was actually measured.
        // Blow's own 1969 term for it is kept too.
        normalise("catalytic triad"): normalise("charge-relay triad"),
        normalise("triad"): normalise("charge-relay triad"),
        normalise("charge-relay system"): normalise("charge-relay triad"),
    ]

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
