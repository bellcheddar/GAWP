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
