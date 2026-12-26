import CoreGraphics
import Testing
@testable import GAWPStyle

/// **THE RULER NAMES THE RESIDUE IT POINTS AT.**
///
/// Marc reported the opposite on 2026-12-23 — *"SER 139 is residue 140
/// according to the ruler (aligned with the 1 of 140)"* — and the repair
/// was a tick under each label. On 2026-12-26 he asked for PyMOL's answer
/// instead: *"align the first digit to identify the residue"*, with no
/// ticks at all.
///
/// These ask the rule directly. The arithmetic it replaced lived inside a
/// `Canvas` closure in an executable target where nothing could call it,
/// which is how the Ramachandran's square survived three repairs.
@Suite("the ruler's first digit is the pointer")
struct RulerLabelsTests {

    /// 9 pt monospaced digits advance about this far. The exact number is
    /// measured from the font at draw time; these tests only need A width.
    static let digit: CGFloat = 5.5

    static func centres(cell: CGFloat) -> (Int) -> CGFloat {
        { k in CGFloat(k) * cell + cell / 2 }
    }

    @Test("the first digit's box is centred on the cell, not the string")
    func firstDigitAnchors() {
        let cell: CGFloat = 3
        let centre: CGFloat = 100
        let x = RulerLabels.leadingX(centreOfCell: centre, text: "140",
                                     digitWidth: Self.digit)
        // The digit's own box straddles the cell centre.
        let digitCentre = x + Self.digit / 2
        #expect(abs(digitCentre - centre) < 0.001,
                "the first digit's centre is \(digitCentre) and the cell's is \(centre)")
        // THE CONTROL, and the actual defect: centring the whole string
        // puts the first digit a cell and a half to the left at this width.
        let centredX = centre - CGFloat("140".count) * Self.digit / 2
        #expect(abs(centredX - x) > cell,
                "centring the string moves the first digit by \(abs(centredX - x)) pt, which should be more than one \(cell) pt cell")
    }

    @Test("a negative number hangs its minus sign to the left")
    func minusHangs() {
        let plain = RulerLabels.leadingX(centreOfCell: 100, text: "3",
                                         digitWidth: Self.digit)
        let signed = RulerLabels.leadingX(centreOfCell: 100, text: "-3",
                                          digitWidth: Self.digit)
        #expect(abs((plain - signed) - Self.digit) < 0.001,
                "the minus should hang exactly one glyph left, and it moved the box by \(plain - signed)")
    }

    @Test("the stride grows until the widest label fits with a gap")
    func strideLadder() {
        let cases: [(CGFloat, Int, Int)] = [
            (3, 3, 10),     // 350 residues, 3 pt cells, 3-digit numbers
            (3, 4, 10),     // 4-digit numbers at the same width
            (1.2, 3, 20),   // 900 residues squeezed
            (9, 3, 5),      // a comfortable panel
            (24, 3, 1),     // zoomed right in: every residue
        ]
        for (cell, digits, want) in cases {
            let got = RulerLabels.stride(cellWidth: cell,
                                         widestDigits: digits,
                                         digitWidth: Self.digit)
            #expect(got == want,
                    "at \(cell) pt cells with \(digits)-digit numbers the stride should be \(want) and it is \(got)")
        }
    }

    @Test("a chain starting at 237 says so, and 240 is dropped for it")
    func chainStartWins() {
        let cell: CGFloat = 3
        let numbers = (237...400).map { Optional($0) }
        let out = RulerLabels.labels(numbers: numbers,
                                     centreX: Self.centres(cell: cell),
                                     cellWidth: cell, digitWidth: Self.digit,
                                     width: CGFloat(numbers.count) * cell,
                                     widestDigits: 3)
        let texts = out.map(\.text)
        #expect(texts.first == "237",
                "the chain starts at 237 and the first label is \(texts.first ?? "none")")
        #expect(!texts.contains("240"),
                "240 starts inside 237's own box and must be dropped; labels were \(texts)")
        #expect(texts.contains("250"),
                "250 is the first round number that fits; labels were \(texts)")
    }

    @Test("a chain starting at 1 is labelled on round numbers, not 1-11-21")
    func roundNumbersNotPymolOffsets() {
        let cell: CGFloat = 3
        let numbers = (1...200).map { Optional($0) }
        let out = RulerLabels.labels(numbers: numbers,
                                     centreX: Self.centres(cell: cell),
                                     cellWidth: cell, digitWidth: Self.digit,
                                     width: CGFloat(numbers.count) * cell,
                                     widestDigits: 3)
        let texts = out.map(\.text)
        #expect(texts.contains("1"), "the first residue is always named; got \(texts)")
        #expect(texts.contains("20"), "20 is a round number and should be labelled; got \(texts)")
        #expect(!texts.contains("11"),
                "11 is PyMOL's offset rhythm; a paper cites round numbers. Got \(texts)")
    }

    @Test("a break in the numbering is labelled wherever it falls")
    func discontinuityIsNamed() {
        let cell: CGFloat = 3
        // 1...40, then the crystallographer's numbering jumps to 300.
        var numbers: [Int?] = (1...40).map { Optional($0) }
        numbers += (300...340).map { Optional($0) }
        let out = RulerLabels.labels(numbers: numbers,
                                     centreX: Self.centres(cell: cell),
                                     cellWidth: cell, digitWidth: Self.digit,
                                     width: CGFloat(numbers.count) * cell,
                                     widestDigits: 3)
        let texts = out.map(\.text)
        #expect(texts.contains("300"),
                "the first residue after the jump must be named, whatever its number; got \(texts)")
        let anchors = out.filter(\.isAnchor).map(\.text)
        #expect(anchors.contains("300"),
                "300 is an anchor, not a round-number label; anchors were \(anchors)")
    }

    @Test("an insertion code never takes a round-number label")
    func insertionsAreNotLabelled() {
        let cell: CGFloat = 9
        // 48, 49, 50, 50A, 50B, 51 ... the ribbon carries the number only,
        // so an insertion shows up as a repeat.
        var numbers: [Int?] = [48, 49, 50, 50, 50]
        numbers += (51...90).map { Optional($0) }
        let out = RulerLabels.labels(numbers: numbers,
                                     centreX: Self.centres(cell: cell),
                                     cellWidth: cell, digitWidth: Self.digit,
                                     width: CGFloat(numbers.count) * cell,
                                     widestDigits: 2)
        let fifties = out.filter { $0.text == "50" }
        #expect(fifties.count <= 1,
                "50 was drawn \(fifties.count) times, once per insertion column, and names none of them")
    }

    @Test("labels never overlap, at any width")
    func noOverlaps() {
        for cell in [CGFloat(1.2), 3, 6, 9, 24] {
            let numbers = (1...400).map { Optional($0) }
            let out = RulerLabels.labels(
                numbers: numbers, centreX: Self.centres(cell: cell),
                cellWidth: cell, digitWidth: Self.digit,
                width: CGFloat(numbers.count) * cell, widestDigits: 3)
            let boxes = out.map { ($0.x, $0.x + CGFloat($0.text.count) * Self.digit) }
                .sorted { $0.0 < $1.0 }
            for k in 1..<max(1, boxes.count) {
                #expect(boxes[k].0 >= boxes[k - 1].1,
                        "at \(cell) pt cells a label starts at \(boxes[k].0) while the one before ends at \(boxes[k - 1].1)")
            }
            #expect(!out.isEmpty, "no labels at all at \(cell) pt cells")
        }
    }

    @Test("nothing is drawn past either edge")
    func edgesAreRespected() {
        let cell: CGFloat = 3
        let numbers = (1...200).map { Optional($0) }
        let width = CGFloat(numbers.count) * cell
        let out = RulerLabels.labels(numbers: numbers,
                                     centreX: Self.centres(cell: cell),
                                     cellWidth: cell, digitWidth: Self.digit,
                                     width: width, widestDigits: 3)
        for l in out {
            #expect(l.x >= 0, "\(l.text) starts at \(l.x), left of the row")
            let right = l.x + CGFloat(l.text.count) * Self.digit
            #expect(right <= width, "\(l.text) ends at \(right), past \(width)")
        }
    }
}
