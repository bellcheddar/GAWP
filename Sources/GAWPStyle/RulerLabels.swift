import CoreGraphics
import Foundation

/// **WHICH RESIDUES THE RULER NAMES, AND WHERE THE NUMBER SITS.**
///
/// Marc, 2026-12-26: *"I don't like the ticks, see if we can align the
/// first digit to identify the residue as PyMOL does."*
///
/// The ticks were a patch. On 2026-12-23 he reported *"SER 139 is residue
/// 140 according to the ruler (aligned with the 1 of 140)"* — a number
/// drawn CENTRED on its cell spans several cells at the widths this panel
/// uses, so its first digit lands on the residue before the one it names.
/// A full-height tick under the label answered that by marking the cell,
/// and a half-height tick at every fifth column let the eye count between
/// numbers. Two kinds of tick, to rescue a label that was not pointing at
/// anything.
///
/// PyMOL does not need them: it anchors the number by its FIRST DIGIT, so
/// the digit itself is the pointer. That is this file.
///
/// **IT IS A FREE FUNCTION IN `GAWPStyle`, DELIBERATELY.** The arithmetic
/// it replaces lived inside a `Canvas` closure in the app target, where no
/// test could call it — the same trap the Ramachandran's square sat in for
/// four reports and three repairs. Here the rule can be asked directly,
/// and `RulerLabelsTests` does.
public enum RulerLabels {

    /// One number the ruler will draw.
    public struct Label: Equatable, Sendable {
        /// Index into the array of shown columns.
        public let index: Int
        /// The digits, as drawn.
        public let text: String
        /// Where the text's LEADING edge goes, in the row's own space.
        ///
        /// Not its centre. The caller draws with a leading anchor, because
        /// the whole point is that the first digit — not the middle of the
        /// string — is what sits over the residue.
        public let x: CGFloat
        /// Whether this label names the first residue of the chain, or the
        /// first after a break in the numbering. Those are drawn even when
        /// they are not round, so the caller may want to mark them.
        public let isAnchor: Bool

        public init(index: Int, text: String, x: CGFloat, isAnchor: Bool) {
            self.index = index
            self.text = text
            self.x = x
            self.isAnchor = isAnchor
        }
    }

    /// The ladder a stride is chosen from. Round numbers, because round
    /// numbers are what a paper cites.
    public static let strides = [1, 2, 5, 10, 20, 50, 100, 200, 500]

    /// **HOW OFTEN TO LABEL**, given the cell width and the widest number
    /// in the chain.
    ///
    /// The smallest stride whose spacing holds the widest label plus one
    /// digit of clear space. Computed from the widest number in the WHOLE
    /// chain rather than the visible part, so the rhythm does not change
    /// as you pan across the 999/1000 boundary.
    public static func stride(cellWidth: CGFloat,
                              widestDigits: Int,
                              digitWidth: CGFloat) -> Int {
        let need = CGFloat(widestDigits + 1) * digitWidth
        for s in strides where CGFloat(s) * cellWidth >= need { return s }
        return strides.last ?? 500
    }

    /// **THE FIRST DIGIT'S OWN BOX, CENTRED ON THE CELL.**
    ///
    /// Not the string's centre, which is the bug. Not the cell's leading
    /// edge either: at a 3 pt cell and a 5.5 pt digit that puts the digit's
    /// centre 1.25 pt to the RIGHT of the cell centre — 0.4 of a cell —
    /// which is Marc's 139/140 complaint mirrored. Centring the digit's
    /// advance box leaves it overhanging symmetrically, so it still reads
    /// as pointing at its own cell at every width, and becomes PyMOL
    /// exactly once a cell is as wide as a digit.
    ///
    /// A minus sign hangs to the LEFT of the first digit, so a negative
    /// number's leading edge is one glyph further left again.
    public static func leadingX(centreOfCell c: CGFloat,
                                text: String,
                                digitWidth: CGFloat) -> CGFloat {
        let hang = text.hasPrefix("-") ? digitWidth : 0
        return c - digitWidth / 2 - hang
    }

    /// Every label the ruler should draw, already filtered for collisions.
    ///
    /// - Parameters:
    ///   - numbers: author numbers of the SHOWN columns, in order. Nil
    ///     where a column stands for no residue.
    ///   - centreX: the centre of each shown column, in the row's space.
    ///   - cellWidth: one column's width.
    ///   - digitWidth: the advance of one digit in the ruler's font. The
    ///     font is monospaced, so one number is all that is needed.
    ///   - width: the row's width. A label that would clip is dropped.
    ///   - widestDigits: digits in the widest author number of the whole
    ///     chain, for the stride.
    public static func labels(numbers: [Int?],
                              centreX: (Int) -> CGFloat,
                              cellWidth: CGFloat,
                              digitWidth: CGFloat,
                              width: CGFloat,
                              widestDigits: Int) -> [Label] {
        guard !numbers.isEmpty, digitWidth > 0 else { return [] }
        let step = stride(cellWidth: cellWidth,
                          widestDigits: widestDigits,
                          digitWidth: digitWidth)

        // **AN INSERTION CODE SHOWS UP AS A REPEATED NUMBER.** 52, 52A and
        // 52B are three columns all answering 52, and the ribbon carries no
        // code to tell them apart. A repeated number is therefore never
        // given a round-number label: three identical strings stacked on
        // three cells would name none of them.
        var isInsertion = [Bool](repeating: false, count: numbers.count)
        for i in numbers.indices where i > 0 {
            if let a = numbers[i], let b = numbers[i - 1], a == b {
                isInsertion[i] = true
            }
        }

        // **THE PRIORITY ORDER**, which is what makes the collision rule
        // produce a sensible answer rather than an arbitrary one.
        //
        //   ① the first residue of the chain
        //   ② the first residue after a break in the numbering
        //   ③ residues on the stride
        //
        // A chain that starts at 237 says so; `240` would land inside that
        // label and is dropped, so `250` is the first round number. A chain
        // starting at 1 says `1, 10, 20`, not PyMOL's `1, 11, 21`.
        var anchors: [Int] = []
        var rounds: [Int] = []
        for (i, n) in numbers.enumerated() {
            guard let n else { continue }
            if i == 0 {
                anchors.append(i)
                continue
            }
            if let prev = numbers[i - 1], prev + 1 != n, prev != n {
                anchors.append(i)
                continue
            }
            if numbers[i - 1] == nil {
                anchors.append(i)
                continue
            }
            if !isInsertion[i], n % step == 0 { rounds.append(i) }
        }

        var placed: [(lo: CGFloat, hi: CGFloat)] = []
        var out: [Label] = []

        func offer(_ i: Int, anchor: Bool) {
            guard let n = numbers[i] else { return }
            let text = String(n)
            var x = leadingX(centreOfCell: centreX(i), text: text,
                             digitWidth: digitWidth)
            // **THE ONE PLACE A LABEL MAY BE MOVED, AND ONLY LEFTWARDS TO
            // THE EDGE.**
            //
            // The first column's centre is half a cell from the row's
            // start, and the first digit wants half a digit to the left of
            // that, so on a 3 pt cell the chain's own opening number has
            // nowhere to go. Dropping it would leave a panel that never
            // says where the chain starts -- which is the one number a
            // reader of a 237-numbered construct most needs.
            //
            // Clamping it to the edge shifts the digit right by at most
            // (digit - cell) / 2, and there is no residue to the LEFT of
            // the first one for it to be mistaken for. That is why this is
            // safe here and nowhere else: a round-number label in the
            // middle of the row has neighbours on both sides, so moving it
            // would make it name the wrong residue, which is the whole
            // defect this rule exists to fix.
            if anchor, i == 0, x < 0 { x = 0 }
            let right = x + CGFloat(text.count) * digitWidth
            // Otherwise clipping at either edge drops the label outright.
            // It is never shifted to fit: **a moved label is a lying
            // label.**
            guard x >= 0, right <= width else { return }
            // One digit of clear space between neighbours, measured on the
            // boxes rather than on the cells, because a 4-digit number is
            // wider than a 3-digit one at the same stride.
            let gap = digitWidth
            for p in placed where x < p.hi + gap && right + gap > p.lo {
                return
            }
            placed.append((x, right))
            out.append(Label(index: i, text: text, x: x, isAnchor: anchor))
        }

        for i in anchors { offer(i, anchor: true) }
        for i in rounds { offer(i, anchor: false) }
        return out.sorted { $0.index < $1.index }
    }
}
