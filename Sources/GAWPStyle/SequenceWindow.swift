// SequenceWindow.swift — what part of the chain the panel is showing.
//
// **THE LETTERS ARE UNREADABLE ON ANYTHING REAL.** The panel fits the whole
// chain across the window, so a 350-residue kinase gets about five points
// per residue and a 46-residue crambin gets forty. Marc asked for "actual
// sequences with numbering"; at five points there is no sequence to read,
// only a colour bar. Fable's step 4 pairs a zoom with "an overview minimap",
// Jalview's arrangement, and neither half works without the other: a zoom
// with no map loses you, and a map with no zoom shows what the panel already
// shows.
//
// **FIT IS THE DEFAULT AND COSTS NOTHING.** A chain that already fits at a
// readable size is never windowed, so crambin behaves exactly as before and
// only a chain long enough to need this gets it.
import Foundation

public struct SequenceWindow: Sendable, Equatable {

    /// How many residues are on screen.
    public let span: Int
    /// The first column shown.
    public let first: Int
    /// Total columns in the chain, so the minimap can draw the whole of it.
    public let total: Int

    public init(span: Int, first: Int, total: Int) {
        self.span = span
        self.first = first
        self.total = total
    }

    /// The columns actually drawn.
    public var range: ClosedRange<Int> {
        guard total > 0 else { return 0...0 }
        let lo = max(0, min(first, total - 1))
        let hi = min(total - 1, lo + max(1, span) - 1)
        return lo...hi
    }

    /// Whether the panel is showing all of it, in which case the minimap is
    /// absent: a map of the whole thing, under a view of the whole thing,
    /// is furniture claiming to be information.
    public var isWholeChain: Bool { range.count >= total }

    /// **THE WIDTH TO AIM FOR, WHICH IS NOT THE THRESHOLD.**
    ///
    /// `TrackRow` draws glyphs at six points or more and falls back to a
    /// coloured cell below that. Sizing the window AT six is how this was
    /// first written, and it produced a window of 176 residues on 1ATP at
    /// exactly 6.0 points per cell — which the row's own padding then took
    /// back under, so the panel windowed itself and still showed no
    /// letters. Measured with `--seqwindow`.
    ///
    /// Nine leaves room for the gutter, the spacing and the rounding, and
    /// gives a cell a letter sits in rather than fills.
    public static let readableCellWidth: CGFloat = 9

    /// How many residues fit at a readable size in `width` points.
    public static func readableSpan(in width: CGFloat) -> Int {
        max(1, Int(width / readableCellWidth))
    }

    /// The window to open with: the whole chain when it already fits at a
    /// readable size, else a readable window centred on `focus`.
    ///
    /// `focus` is the selection or the search match when there is one —
    /// opening a long chain in the middle of nowhere would be worse than
    /// opening it at the start, and opening it at the user's own site is
    /// better than either.
    public static func initial(total: Int, width: CGFloat,
                               focus: Int? = nil) -> SequenceWindow {
        let fits = readableSpan(in: width)
        guard total > fits else {
            return SequenceWindow(span: total, first: 0, total: total)
        }
        let centre = focus ?? total / 2
        return SequenceWindow(span: fits, total: total)
            .centred(on: centre)
    }

    private init(span: Int, total: Int) {
        self.init(span: span, first: 0, total: total)
    }

    /// The same span, moved so `column` sits in the middle, clamped so the
    /// window never runs off either end — a window showing blank space past
    /// the C-terminus is a window that has lost the thread.
    public func centred(on column: Int) -> SequenceWindow {
        let lo = max(0, min(total - span, column - span / 2))
        return SequenceWindow(span: span, first: max(0, lo), total: total)
    }

    /// Zoomed by `factor`, keeping the middle where it is.
    ///
    /// Clamped at both ends: never below eight residues, which is narrower
    /// than any motif worth looking at, and never beyond the whole chain.
    public func zoomed(by factor: Double) -> SequenceWindow {
        let middle = first + span / 2
        let wanted = Int((Double(span) * factor).rounded())
        let clamped = max(8, min(total, wanted))
        return SequenceWindow(span: clamped, total: total).centred(on: middle)
    }

    /// The whole chain, which is what "Fit Chain" means.
    /// **THE SAME WINDOW AT A NEW PANEL WIDTH.**
    ///
    /// `initial` was consulted once, when the panel first appeared, and a
    /// width change after that was ignored unless there was no window at
    /// all. So a window opened narrow stayed narrow however wide the app
    /// was made: at 1440 x 900 the panel had room for 113 columns and
    /// showed 60 of 1UBQ's 76 — this file's own contract, "a chain that
    /// already fits at a readable size is never windowed", failing in the
    /// one direction nobody resized to check. The minimap sat under it
    /// advertising the 16 residues it was hiding for no reason.
    ///
    /// Measured with `--seqwindow` across three window sizes, 2026-12-11.
    /// 1ATP never showed the fault because its 350 columns do not fit at
    /// any size, so the stale span and the correct one agreed.
    ///
    /// Keeps the middle of what is on screen, so a resize does not move
    /// the reader somewhere else in the chain.
    public func refitted(to width: CGFloat) -> SequenceWindow {
        let fits = Self.readableSpan(in: width)
        guard total > fits else { return fitted() }
        let middle = first + span / 2
        return SequenceWindow(span: fits, total: total).centred(on: middle)
    }

    public func fitted() -> SequenceWindow {
        SequenceWindow(span: total, first: 0, total: total)
    }

    /// Where a fraction along the MINIMAP lands in the chain, for a click.
    public func column(atFraction f: Double) -> Int {
        max(0, min(total - 1, Int((Double(total) * f).rounded())))
    }

    /// Where the window sits in the minimap, as fractions of its width.
    public var mapFraction: (start: Double, width: Double) {
        guard total > 0 else { return (0, 1) }
        return (Double(range.lowerBound) / Double(total),
                Double(range.count) / Double(total))
    }
}

/// **ONE GEOMETRY FOR THE RIBBON'S ROWS, because there were four.**
///
/// The sequence panel drew its colour band, its glyphs and its ruler in three
/// separate loops and hit tested clicks in a fourth place. Three of them were
/// window-relative and one was not, which is a bug you cannot see by reading
/// any one of them: Marc found it from the outside — *"in the ruler i clicked
/// on residue 50 and residue 81 is selected"* — and the offset was exactly
/// the window's first column.
///
/// So the mapping lives here, once, with a test that walks every column in a
/// window and asserts the hit test returns the column the drawing put there.
/// That assertion is the one nothing was making.
public enum SequenceRowGeometry {

    /// The centre of a column's cell, in the row's own coordinates.
    ///
    /// Relative to the window's first column: a windowed panel draws its
    /// window across the whole row, so column `shown.lowerBound` sits at
    /// x = 0 and not at its absolute index.
    public static func centreX(ofColumn i: Int, shown: ClosedRange<Int>,
                              width: CGFloat) -> CGFloat {
        let w = cellWidth(shown: shown, width: width)
        return CGFloat(i - shown.lowerBound) * w + w / 2
    }

    /// The left edge of a column's cell.
    public static func leadingX(ofColumn i: Int, shown: ClosedRange<Int>,
                               width: CGFloat) -> CGFloat {
        CGFloat(i - shown.lowerBound) * cellWidth(shown: shown, width: width)
    }

    /// One cell's width. The WINDOW's share of the row, never the chain's:
    /// dividing by the whole chain keeps the cells unreadable and draws only
    /// the window's fraction of the row, which looks like a panel that has
    /// lost most of its data.
    public static func cellWidth(shown: ClosedRange<Int>,
                                width: CGFloat) -> CGFloat {
        width / CGFloat(max(1, shown.count))
    }

    /// Which column a point falls in, or nil when the row has no columns.
    ///
    /// Clamped to the window rather than to the chain, so a click at the
    /// extreme right edge lands on the last VISIBLE column and not on the
    /// last one in the file.
    public static func column(atX x: CGFloat, shown: ClosedRange<Int>,
                             columns: Int, width: CGFloat) -> Int? {
        guard width > 0, columns > 0 else { return nil }
        let fraction = max(0, min(x / width, 0.999))
        let inWindow = Int(fraction * CGFloat(shown.count))
        return min(columns - 1, min(shown.upperBound,
                                    shown.lowerBound + inWindow))
    }
}
