// FigureSize.swift — the sizes a figure has one of.
import Foundation

/// **A SIZE THE WHOLE FIGURE SHARES.** `show atoms with stick radius 0.3`,
/// `show atoms with sphere scale 0.5`.
///
/// The renderer draws every stick at one radius and every sphere at one
/// fraction of its van der Waals radius — `BondGeometry.write(radius:)`
/// takes a single number, and so does `renderAttributes(radiusScale:)`. A
/// sentence that promised the ligand its own would be a sentence the
/// figure cannot keep, so the size is said of `atoms` and the translators
/// say when a narrower selection was not used.
///
/// Named once, here, because five places have to agree on the words: the
/// parser's clause, the English rewrite, the scene that stores the number,
/// the check that the clause is read, and the renderer.
public struct FigureSize: Sendable, Equatable {
    /// The two words after `with`, and the first operand of the modifier.
    public let name: String
    /// What is still a stick, or a sphere.
    public let least: Double
    public let most: Double
    /// What the figure draws when the script says nothing.
    public let usual: Double
    let ångströms: Bool
    let wants: String
    /// What follows the number when it is said back: ` Å`, ` pt`.
    let unit: String
    /// The thing it is the size of, singular: `stick`, `sphere`, `label`.
    let noun: String
    /// A number to offer in a note.
    let example: String
    /// The words a number may be followed by, besides nothing.
    let unitWords: [String]

    /// Under 0.02 Å a stick is a line, and over 1.5 Å the cylinders
    /// swallow the atoms they join.
    public static let stickRadius = FigureSize(
        name: "stick radius", least: 0.02, most: 1.5, usual: 0.18,
        ångströms: true, wants: "a radius in ångströms, such as 0.3",
        unit: " Å", noun: "stick", example: "0.3",
        unitWords: ["angstroms", "angstrom"])
    /// A fraction of the van der Waals radius: 1 is a space-filling
    /// sphere, 0.28 the ball of a ball and stick.
    public static let sphereScale = FigureSize(
        name: "sphere scale", least: 0.05, most: 2, usual: 1,
        ångströms: false,
        wants: "a fraction of the van der Waals radius, such as 0.5",
        unit: " of the van der Waals radius", noun: "sphere",
        example: "0.5", unitWords: [])
    /// **THE SIZE LABELS ARE SET AT, IN POINTS ON THE PAGE — 2026-12-30.**
    /// Every label in the figure, and the arrows with them. 5 pt is §8's
    /// own floor for type at final size, so a script cannot ask for a
    /// label the exporter would then have to warn about; 36 is a poster's
    /// heading and past it a label is no longer beside what it names.
    public static let labelSize = FigureSize(
        name: "label size", least: 5, most: 36, usual: 7,
        ångströms: false, wants: "a size in points, such as 9",
        unit: " pt", noun: "label", example: "9",
        unitWords: ["pt", "pts", "point", "points"])

    /// **THE WEIGHT OF A MAP'S LINES**, 2027-01-01. In points on the
    /// page, as a label's size is. The usual is 0.24 of a point, which
    /// is one pixel at 300 to the inch: what the lines were when nothing
    /// could be said about them, and still are when nothing is.
    public static let meshWidth = FigureSize(
        name: "mesh width", least: 0.05, most: 4, usual: 0.24,
        ångströms: false, wants: "a width in points, such as 0.5",
        unit: " pt", noun: "mesh line", example: "0.5",
        unitWords: ["pt", "pts", "point", "points"])

    /// **A LABEL AS TALL AS SOMETHING IN THE SCENE**, 2027-01-02. In
    /// ångströms, so the label is the same size against the molecule
    /// whatever the page: what ChimeraX's label height is. The other way
    /// to say a label's size, and the last of the two said is the one.
    public static let labelHeight = FigureSize(
        name: "label height", least: 0.2, most: 50, usual: 2,
        ångströms: true, wants: "a height in ångströms, such as 1.5",
        unit: " Å", noun: "label", example: "1.5",
        unitWords: ["angstroms", "angstrom"])

    public static let all = [stickRadius, sphereScale, labelSize, meshWidth,
                             labelHeight]

    /// What stands before `thicker` when this size is meant: `make the
    /// sticks thicker`, `make the mesh lines thinner`.
    func isMeant(by words: [String]) -> Bool {
        guard words.count >= 2 else { return false }
        let before = words[words.count - 2]
        let first = name.split(separator: " ").first.map(String.init) ?? ""
        // `make the labels bigger` is the label SIZE, in points: a word
        // has one reading, and a height in ångströms is said in numbers.
        if self == .labelHeight { return false }
        if self == .meshWidth {
            // `lines` alone is atoms drawn as lines; a map's are named.
            if ["mesh", "meshes"].contains(before) { return true }
            return ["lines", "wires"].contains(before)
                && words.contains { ["mesh", "map", "density", "contour"]
                    .contains($0) }
        }
        return before == first + "s"
    }

    static func named(_ first: String?, _ second: String?) -> FigureSize? {
        guard let first, let second else { return nil }
        return all.first { $0.name == "\(first) \(second)" }
    }

    /// The size a modifier carries, and its number.
    public static func read(_ m: Modifier) -> (FigureSize, Float)? {
        guard m.kind == .withDecoration, m.operands.count == 2,
              let size = all.first(where: { $0.name == m.operands[0] }),
              let value = Float(m.operands[1]) else { return nil }
        return (size, value)
    }

    /// `thicker`, `smaller`: a word with no number is given one, absolute
    /// so that saying it twice is the same figure. `Canon` says which.
    public func from(word: String) -> Double? {
        let more = ["thicker", "fatter", "wider", "bigger", "larger",
                    "thick", "big", "large"]
        let less = ["thinner", "narrower", "smaller", "finer", "thin",
                    "small"]
        if self == .labelHeight { return nil }
        if more.contains(word) {
            if self == .labelSize { return 10 }
            if self == .meshWidth { return usual * 2 }
            return self == .stickRadius ? usual * 1.5 : usual * 1.25
        }
        // Half of 7 pt is under §8's floor, so a smaller label is the
        // floor: the smallest a figure may carry.
        if less.contains(word) {
            return self == .labelSize ? least : usual * 0.5
        }
        return nil
    }
}
