import Testing
import Foundation
@testable import GAWPStyle

/// **EVERY PRESET PINNED TO THE WIDTH ITS JOURNAL PUBLISHES.**
///
/// Found by mutation: changing `scienceSingle` from 55 mm to 155 mm passed
/// all 1,655 tests. So did breaking ACS and IUCr. Nature's two widths were
/// guarded, because `ExportTests` computes a scale from 89 mm — so the
/// presets anyone had reason to use were covered and the rest were not,
/// which is the usual shape of a coverage gap.
///
/// **A WRONG WIDTH IS NOT A WRONG PICTURE, WHICH IS WHY IT IS DANGEROUS.**
/// The figure still renders. What changes is the physical basis the type
/// check runs against: `ExportCheck` scales composed point sizes by
/// `final / composed` millimetres and refuses a figure whose labels would
/// be illegible in the column. Give it the wrong column and it happily
/// clears a figure whose 7 pt labels land at 3 pt in print — the one check
/// that exists to stop exactly that.
///
/// The numbers come from the journals, not from GAWP:
///
///   Nature       89 mm single, 183 mm double
///   Science      55 mm single column
///   Cell         85 mm single, 174 mm double
///   PNAS         87 mm one column
///   eLife        85 mm
///   ACS          83 mm (3.25 inches, 82.55 mm, published as 3.25")
///   IUCr         85 mm
///
/// and the three non-journal presets are a 16:9 slide at 254 mm (10 inches)
/// and an A0 poster panel at 841 mm, with a thesis figure at 150 mm.
@Suite("journal widths are the published ones")
struct JournalWidthTests {

    static let published: [(preset: JournalPreset, mm: Double, who: String)] = [
        (.natureSingle, 89, "Nature single column"),
        (.natureDouble, 183, "Nature double column"),
        (.scienceSingle, 55, "Science single column"),
        (.cellSingle, 85, "Cell single column"),
        (.cellDouble, 174, "Cell double column"),
        (.pnasSingle, 87, "PNAS one column"),
        (.eLifeSingle, 85, "eLife"),
        (.acsSingle, 83, "ACS single column, 3.25 inches"),
        (.iucrSingle, 85, "IUCr single column"),
        (.slide, 254, "a 16:9 slide, 10 inches"),
        (.poster, 841, "A0 width"),
        (.thesis, 150, "a thesis figure"),
    ]

    @Test("each preset is its journal's published width")
    func widthsArePublished() {
        var wrong: [String] = []
        for (preset, mm, who) in Self.published
        where preset.widthMillimetres != mm {
            wrong.append("\(preset): \(preset.widthMillimetres) mm, "
                + "but \(who) is \(mm) mm")
        }
        #expect(wrong.isEmpty, "widths that do not match the journal: \(wrong)")
    }

    /// Every preset the type has must be listed above, so adding one
    /// without recording what it is fails here rather than shipping a width
    /// nobody checked.
    @Test("no preset is left without a published width")
    func everyPresetListed() {
        let listed = Set(Self.published.map(\.preset))
        let missing = JournalPreset.allCases.filter { !listed.contains($0) }
        #expect(missing.isEmpty,
                "presets with no published width recorded: \(missing)")
    }

    /// **AND THE WIDTHS MUST BE DISTINCT WHERE THE JOURNALS DIFFER.** Cell,
    /// eLife and IUCr genuinely share 85 mm; Nature's two must not collapse
    /// into one, which is the mutation that started this.
    @Test("single and double columns differ")
    func columnsDiffer() {
        #expect(JournalPreset.natureSingle.widthMillimetres
                != JournalPreset.natureDouble.widthMillimetres,
                "Nature's single and double columns are the same width")
        #expect(JournalPreset.cellSingle.widthMillimetres
                != JournalPreset.cellDouble.widthMillimetres,
                "Cell's single and double columns are the same width")
    }

    /// §8's dpi floors, which travel with the widths and decide whether a
    /// requested resolution is refused.
    @Test("the dpi floors are 300 for print and 150 for screen")
    func dpiFloors() {
        for (preset, _, who) in Self.published {
            let screen = preset == .slide || preset == .poster
            let want = screen ? 150 : 300
            #expect(preset.minimumDPI == want,
                    "\(who): \(preset.minimumDPI) dpi, expected \(want)")
        }
    }
}
