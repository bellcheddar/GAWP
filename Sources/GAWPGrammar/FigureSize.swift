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

    /// Under 0.02 Å a stick is a line, and over 1.5 Å the cylinders
    /// swallow the atoms they join.
    public static let stickRadius = FigureSize(
        name: "stick radius", least: 0.02, most: 1.5, usual: 0.18,
        ångströms: true, wants: "a radius in ångströms, such as 0.3")
    /// A fraction of the van der Waals radius: 1 is a space-filling
    /// sphere, 0.28 the ball of a ball and stick.
    public static let sphereScale = FigureSize(
        name: "sphere scale", least: 0.05, most: 2, usual: 1,
        ångströms: false,
        wants: "a fraction of the van der Waals radius, such as 0.5")

    public static let all = [stickRadius, sphereScale]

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
        if more.contains(word) {
            return self == .stickRadius ? usual * 1.5 : usual * 1.25
        }
        if less.contains(word) { return usual * 0.5 }
        return nil
    }
}
