import Testing
import Foundation
@testable import GAWPStyle
@testable import GAWPGrammar

/// **THE EXPORT PANEL'S FOUR CONTROLS, as a value.**
///
/// Marc, 2026-12-17: *"On the export figure popup, let's build out the
/// options: pulldown for resolutions, pulldown for common layouts, radio
/// buttons to show legend, and scale bar (off by default)."*
///
/// The view is AppKit inside an `NSSavePanel` and the app target is not
/// testable, so every rule the panel follows lives here instead: what the
/// defaults are, what the pulldowns offer, what pixel width the two of them
/// compose to, and what sentence the choice writes. The view reads and
/// writes this value and decides nothing.
@Suite("what the export panel asks for")
struct FigureOptionsTests {

    @Test("the scale bar is off and the legend is on")
    func defaults() {
        let o = FigureOptions()
        #expect(o.scaleBar == false, "Marc asked for the scale bar off by default")
        #expect(o.legend, "a figure coloured by chain needs its legend named")
    }

    /// **THE DEFECT THIS WAS WRITTEN FOR.** `pixelWidth(dpi:)` has taken a
    /// resolution since Phase 4 and the app called it as `pixelWidth()`, so
    /// the parameter existed, parsed, round-tripped and did nothing.
    @Test("the two pulldowns compose into a pixel width")
    func composes() {
        let single = FigureOptions(preset: .natureSingle, dpi: 300)
        let fine = FigureOptions(preset: .natureSingle, dpi: 600)
        #expect(fine.pixelWidth == single.pixelWidth * 2,
                "600 dpi over the same 89 mm is twice the pixels of 300")
        let double = FigureOptions(preset: .natureDouble, dpi: 300)
        #expect(double.pixelWidth > single.pixelWidth,
                "a double column is wider on the page at the same resolution")
    }

    @Test("no resolution chosen means the layout's own minimum")
    func fallsBackToTheMinimum() {
        for p in JournalPreset.allCases {
            let o = FigureOptions(preset: p, dpi: nil)
            let why = "\(p.rawValue) silently changed width when no dpi is given"
            #expect(o.effectiveDPI == p.minimumDPI, "\(why)")
            #expect(o.pixelWidth == p.pixelWidth(), "\(why)")
        }
    }

    /// Said, not refused — the rule the legibility warning in the same
    /// exporter already follows.
    @Test("a resolution below the layout's minimum is flagged, not refused")
    func belowMinimum() {
        let p = JournalPreset.natureSingle
        #expect(FigureOptions(preset: p, dpi: 150).isBelowPresetMinimum
                == (150 < p.minimumDPI))
        #expect(!FigureOptions(preset: p, dpi: p.minimumDPI)
                .isBelowPresetMinimum)
        #expect(!FigureOptions(preset: p, dpi: nil).isBelowPresetMinimum,
                "the default can never be below itself")
    }

    @Test("every resolution the pulldown offers is a real number of dots")
    func resolutionsAreSane() {
        #expect(FigureOptions.resolutions.count >= 3,
                "a pulldown with two entries is a radio button")
        #expect(FigureOptions.resolutions == FigureOptions.resolutions.sorted(),
                "the pulldown reads out of order")
        #expect(FigureOptions.resolutions.contains(300),
                "§8's floor for a journal figure is not on the menu")
        #expect(FigureOptions.resolutions.contains(600),
                "§8's figure for line art is not on the menu")
        for d in FigureOptions.resolutions {
            #expect(d > 0 && d <= 2400, "\(d) dpi is not a resolution")
        }
    }

    /// **EVERY LAYOUT IN THE PULLDOWN IS ONE THE EXPORTER CAN WRITE.** The
    /// view fills itself from `allCases`, so a preset added later appears
    /// without anyone touching the view — and would appear broken here first
    /// if its width or minimum were wrong.
    @Test("every layout the pulldown offers has a width and a minimum")
    func layoutsAreSane() {
        #expect(JournalPreset.allCases.count >= 6,
                "the layout pulldown is too short to be the twelve presets")
        for p in JournalPreset.allCases {
            let why = "\(p.rawValue) has no usable page width or minimum"
            #expect(p.widthMillimetres > 0, "\(why)")
            #expect(p.minimumDPI >= 72, "\(why)")
            #expect(p.pixelWidth(dpi: 600) > p.pixelWidth(dpi: 300), "\(why)")
        }
    }

    // ------------------------------------------------------------ §1

    @Test("the choice is a sentence, and the sentence parses")
    func sentenceParses() throws {
        for p in JournalPreset.allCases {
            for d in FigureOptions.resolutions {
                let line = FigureOptions(preset: p, dpi: d).sentence
                let dead = "a panel choice writes `\(line)`, which does not parse"
                #expect((try? Canon.parse(line)) != nil, "\(dead)")
            }
        }
    }

    /// **AND THE SENTENCE COMES BACK AS THE SAME CHOICE.** A line that parses
    /// and reads back as something else is worse than one that fails: the
    /// script would say 600 dpi and the next export would be at 300.
    @Test("the sentence round-trips through the clause reader")
    func roundTrips() {
        for p in JournalPreset.allCases {
            for d in FigureOptions.resolutions {
                let o = FigureOptions(preset: p, dpi: d)
                let back = FigureOptions.read([o.sentence])
                let lost = "`\(o.sentence)` reads back as "
                    + "\(back.preset.rawValue) at \(back.effectiveDPI) dpi"
                #expect(back.preset == p, "\(lost)")
                #expect(back.dpi == d, "\(lost)")
            }
        }
    }

    @Test("a script that says nothing about the figure gets the defaults")
    func silentScript() {
        let o = FigureOptions.read(["load \"1atp\"", "show the protein as cartoon"])
        #expect(o == FigureOptions(), "a silent script moved the defaults")
    }

    /// The LAST export wins, as `ExportClause` already decides for the preset
    /// and the format — a second clause is the user changing their mind.
    @Test("the last export clause wins")
    func lastWins() {
        let o = FigureOptions.read([
            "export as a Nature single column at 300 dpi",
            "export as a Cell double column at 600 dpi",
        ])
        #expect(o.dpi == 600)
        #expect(o.preset == .cellDouble)
    }

    /// **THE FURNITURE IS NOT IN THE `export` SENTENCE BECAUSE IT HAS
    /// SENTENCES OF ITS OWN — 2026-12-30.** This was a test that the
    /// grammar had no word for a legend or a scale bar, written to fail the
    /// day somebody added one and forgot to put it in. They are `show the
    /// scale bar` and `hide the legend` now — statements, not decorations,
    /// so `Vocab.decorations` still has neither — and what replaces the
    /// marker is the round trip it was standing in for: what is ticked is
    /// written, and what is written reads back as what was ticked.
    @Test("what the panel ticks is in the script, and reads back")
    func furnitureRoundTrips() {
        let script = ["show the protein as cartoon"]
        let before = FigureOptions.read(script)
        var ticked = before
        ticked.legend = false
        ticked.scaleBar = true
        let after = FigureOptions.read(
            script + ticked.statements(changedFrom: before))
        #expect(after.legend == false, "the legend did not round-trip")
        #expect(after.scaleBar == true, "the scale bar did not round-trip")
        #expect(!ticked.sentence.contains("scale bar")
                    && !ticked.sentence.contains("legend"),
                "the export sentence grew furniture: \(ticked.sentence)")
    }
}
