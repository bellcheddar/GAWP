import Foundation

/// **THE FAMILY NAMES THAT ARE NOT A DATABASE'S NAME.**
///
/// `Structure.motifSource` holds one string, and until now every value it
/// could hold was a database: `KLIFS`, `GPCRdb`, and the four
/// `MotifPrecedence.order` reserves. The panel grouped by that string, the
/// legend titled itself from it, and the chip row named it — so a source
/// that is *not* a database had nowhere to appear.
///
/// `FamilyMotifs` added two such sources. On 1N8Z the figure was coloured
/// `CDR-H1`…`CDR-L3` and the legend read `Fv (IMGT)`, and the annotations
/// panel showed four pending database headers and no row for the source
/// that had actually answered. **That is this project's commonest defect:
/// built, and wired on one path only** — the same shape as the four dead
/// §2 selections it was written to fix.
///
/// This is the one place the names live, so the matcher that emits them and
/// the panel that groups by them cannot drift apart. It is public because
/// the panel is in another module; it is a list of strings rather than an
/// enum with cases because `Structure.motifSource` is a `String` and a
/// round trip through a second representation is a second thing to keep in
/// step.
public enum ComputedFamilies {

    /// The P-loop NTPase G domain: `G1 box`, `switch II`, `G4 box`,
    /// `G5 box`, called only as an ordered set at G-domain spacing.
    public static let gDomain = "G domain"

    /// The antibody variable domain, numbered the way IMGT numbers it:
    /// `CDR-H1`, `CDR-H3`, `CDR-L1`, `CDR-L3`. CDR2 is refused by name —
    /// see `FamilyMotifs.unplaceable`.
    public static let fv = "Fv (IMGT)"

    /// The potassium channel pore: `selectivity filter`, called only when
    /// four copies of the signature ring one axis. `ANNOTATION.md` §6
    /// spells it `K⁺ channel work`, so this spells it the same way.
    public static let pore = "K⁺ channel pore"

    /// The nuclear receptor coactivator interface: `NR box`, called only
    /// for an `LxxLL` on a short chain bound to a long one. `ANNOTATION.md`
    /// §6 asks for *"NucleaRDB generic numbering, AF-2, helix 12"*; this is
    /// the one of the three that an anchor brackets.
    public static let nuclearReceptor = "nuclear receptor"
    /// **THE ONE FAMILY WITH NO SEQUENCE PATTERN, AND THE ONE WHOSE NAME
    /// IS DELIBERATELY NOT THE FAMILY THE USER ASKED FOR.**
    ///
    /// Marc's ruling of 2026-12-06 is `triad-only`, and the triad is what
    /// this finds. It is NOT called `protease`, because the measurement
    /// does not support that word. Two hydrogen bonds across a histidine
    /// are a charge-relay arrangement, and the SARS-CoV-2 spike
    /// glycoprotein has one — Ser1051, His1064 and Glu725, at 2.89 Å and
    /// 2.90 Å in all three protomers of 6VXX, a structure already
    /// committed as a fixture. The spike is not a protease.
    ///
    /// Two discriminators were measured and BOTH failed. The nucleophile's
    /// position relative to the imidazole plane does not separate them:
    /// papain's thiolate is 2.6 Å out of plane and the spike's serine is
    /// 0.12 Å, so the false positive is the more ideal of the two. Solvent
    /// accessibility does not separate them either: subtilisin's catalytic
    /// Ser221 OG is 0.0 % accessible and so is the spike's Ser1051.
    ///
    /// So the name is the arrangement, which is true of all of them, and
    /// the family claim is left to MEROPS, which `DATASOURCES.md` already
    /// carries a row for. R2 forbids the plausible wrong answer, and a
    /// figure of the spike titled `protease` is exactly that.
    public static let chargeRelay = "charge-relay triad"

    /// **FAMILIES SIX AND SEVEN SHARE ONE NAME, and that is the finding.**
    ///
    /// Marc's ruling of 2026-12-06 is `zinc-anchors-only` for the fold
    /// families, and the zinc module at the heart of an E3 ligase and of
    /// an epigenetic reader is the same module. 1FBV is a Cbl RING and
    /// 2F6J is a BPTF PHD finger, and the measurement returns the
    /// identical answer for both: two zincs, eight Cys/His ligands, and
    /// the cross-brace interleaving. What separates a RING from a PHD is
    /// the spacing register, which is a family assignment and InterPro's
    /// to make — so the name is the topology, the same conclusion the
    /// charge-relay triad reached from the spike glycoprotein.
    public static let zincBrace = "cross-brace zinc module"

    /// Every name a computed family can put in `Structure.motifSource`.
    public static let all: Set<String> =
        [gDomain, fv, pore, nuclearReceptor, chargeRelay, zincBrace]

    /// **A STRUCTURE CAN MATCH TWO FAMILIES, AND THEN ITS SOURCE IS BOTH
    /// NAMES.** `FamilyMotifs.assignment` ends with
    /// `families.joined(separator: " + ")`, so a structure answering to
    /// two rules carries `Fv (IMGT) + charge-relay triad` — one string
    /// that is in no set of single names.
    public static let separator = " + "

    /// Whether an assignment came from the sequence rather than a lookup.
    ///
    /// Asked of `Structure.motifSource`, which is `nil` on a structure with
    /// no assignment at all, so the optional is taken here rather than at
    /// four call sites.
    ///
    /// **AND IT SPLITS, BECAUSE A COMPOUND SOURCE IS STILL COMPUTED.**
    /// This was `all.contains(source)` against a set of single names, so
    /// every structure matching two rules answered FALSE. Measured on
    /// 6XOX, the GPCR built-in: its source is
    /// `Fv (IMGT) + charge-relay triad` — the scFv16 and Nb35 that the
    /// cryo-EM construct carries, plus an arrangement on the Gβ subunit —
    /// and it was reported as not computed, so `computedAnswer` never
    /// offered it to `MotifPrecedence` and the figure lost every CDR it
    /// had already found. One structure in the fixtures hits this.
    ///
    /// **IT WAS one of the six on the opening screen; since 2026-12-29 it
    /// is not.** 6XOX was replaced by 4AMJ, a receptor with no Fab in it,
    /// so no built-in carries a compound motif source any more. The bug is
    /// still real and `6xox.cif` still covers it — but it is now covered
    /// only by the fixture, which is worth knowing before anyone drops
    /// that fixture on the grounds that nothing on the splash loads it.
    ///
    /// Every part must be computed, not merely one: a source that mixed a
    /// database answer with a sequence one is not "from the sequence", and
    /// saying so would put `no lookup` under something that was looked up.
    public static func isComputed(_ source: String?) -> Bool {
        guard let source, !source.isEmpty else { return false }
        let parts = source.components(separatedBy: separator)
        return parts.allSatisfy { all.contains($0) }
    }

    /// **WHY THERE IS NO DATABASE TO CITE**, in the panel's own words.
    ///
    /// Shown in the chip's place rather than a count, because a reader who
    /// sees `Fv (IMGT)` beside `KLIFS` and `Pfam` will reasonably assume
    /// IMGT was asked. It was not: nothing was asked, and the measurement
    /// behind that decision is in `BENCHMARKS.md`.
    public static func provenance(_ source: String) -> String? {
        switch source {
        case gDomain:
            return "from the sequence · no lookup"
        case fv:
            return "from the sequence · no database names a CDR"
        case pore:
            return "from the sequence · four filters on one axis"
        case nuclearReceptor:
            return "from the sequence · an LxxLL peptide in the groove"
        case chargeRelay:
            return "from the geometry · two bonds; MEROPS names the family"
        case zincBrace:
            return "from the ions · interleaved; InterPro names the fold"
        default:
            return nil
        }
    }
}
