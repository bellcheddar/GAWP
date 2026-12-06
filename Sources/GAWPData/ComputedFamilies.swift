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

    /// Every name a computed family can put in `Structure.motifSource`.
    public static let all: Set<String> = [gDomain, fv]

    /// Whether an assignment came from the sequence rather than a lookup.
    ///
    /// Asked of `Structure.motifSource`, which is `nil` on a structure with
    /// no assignment at all, so the optional is taken here rather than at
    /// four call sites.
    public static func isComputed(_ source: String?) -> Bool {
        guard let source else { return false }
        return all.contains(source)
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
        default:
            return nil
        }
    }
}
