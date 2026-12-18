// The scene model: what is shown, in what style, in what colour.
//
// This is the bridge from the grammar to the GPU. A canonical statement goes in
// and per-atom style, colour and material come out — which is exactly what the
// renderer uploads. Keeping it here, on the CPU, and keeping it a value means
// the whole display state of a session is inspectable, diffable and testable
// without a window.
//
// The model is a painter's stack, not a set of flags. `show the protein as
// cartoon` then `show chain A as spheres` leaves chain A as spheres and the
// rest as cartoon, because the second layer paints over the first. That is how
// every script in the field already reads, and it makes statement order
// meaningful in the one way users expect.
//
// What it is NOT: stateful. `GRAMMAR.md` §7 bans hidden state, so a scene is
// rebuilt by replaying its statements. Replay is the only way a `.gawp` file
// can be the authoritative record of a figure.

import Foundation
import GAWPGrammar
import GAWPData
import GAWPStyle

public enum SceneError: Error, CustomStringConvertible, Equatable {
    case noStructure
    case unknownStyle(String)
    case unknownRamp(String)
    case verbNotDisplay(String)

    public var description: String {
        switch self {
        case .noStructure: "no structure is loaded"
        case .unknownStyle(let s):
            "'\(s)' is not one of GAWP's fourteen styles"
        case .unknownRamp(let p):
            // **THE LIST IS READ, NOT RETYPED.** This sentence named six
            // properties when `Ramps.default` knew thirteen — every one
            // added since it was written was missing, including the four
            // that started drawing the same afternoon. A refusal that
            // names half the answers reads as though the other half do not
            // exist, and sends somebody to ask for a feature that shipped.
            "no ramp is defined for '\(p)'. Name one explicitly, or pick a "
            + "property with a convention ("
            + Ramps.conventionalProperties.joined(separator: ", ") + ")."
        case .verbNotDisplay(let v):
            "'\(v)' does not change what is displayed"
        }
    }
}

/// One painted layer.
public struct SceneLayer: Sendable {
    /// Which verb produced the layer. Carried on the layer rather than in a
    /// parallel index list, so flattening cannot drift out of step with the
    /// stack it is flattening.
    public enum Kind: Sendable, Equatable { case show, hide, recolour }

    public let kind: Kind
    public let selection: Selection
    public var appearance: Appearance
    /// The canonical statement that produced it, kept so the scene can print
    /// itself back as a script.
    public let source: String
}

/// Per-atom display state, ready for upload.
public struct ResolvedScene: Sendable {
    /// nil means hidden. Hidden is the default: nothing is drawn until a `show`
    /// says so, which is why loading a structure also issues the default
    /// statements rather than relying on an implicit initial state.
    public let style: [Style?]
    public let colour: [Colour]
    public let material: [Material]
    public let transparency: [Float]
    /// Which ramp, if any, coloured each atom — needed for the legend.
    public let rampName: [String?]

    public var visibleCount: Int { style.lazy.filter { $0 != nil }.count }

    public func atomsVisible(as s: Style) -> [Int] {
        (0..<style.count).filter { style[$0] == s }
    }
    /// Every ramp in use, for `STYLE.md` §4 rule ② — a property-coloured
    /// figure must carry a scale.
    public var rampsInUse: [String] {
        var seen: [String] = []
        for r in rampName { if let r, !seen.contains(r) { seen.append(r) } }
        return seen
    }
}

public struct Scene: Sendable {
    public let structure: Structure
    public private(set) var layers: [SceneLayer] = []
    /// Named selections from `call that X` (`GRAMMAR.md` §4).
    public private(set) var named: [String: Selection] = [:]
    /// Cached intrinsic annotations, so a scene with many statements computes
    /// DSSP and SASA once rather than per statement.
    private let secondary: SecondaryStructure?
    private let sasa: SASA?

    public init(structure: Structure, secondary: SecondaryStructure? = nil,
                sasa: SASA? = nil) {
        self.structure = structure
        self.secondary = secondary
        self.sasa = sasa
    }

    private var engine: SelectionEngine {
        SelectionEngine(structure: structure, named: named,
                        secondary: secondary, sasa: sasa)
    }

    // MARK: - applying statements

    /// Applies one canonical statement. Verbs that do not affect display are
    /// ignored rather than rejected, so a whole script can be replayed through
    /// here without the caller filtering it first.
    @discardableResult
    public mutating func apply(_ statement: Statement) throws -> Bool {
        switch statement.verb {
        case .show: try show(statement); return true
        case .hide: try hide(statement); return true
        case .colour: try recolour(statement); return true
        case .call: try name(statement); return true
        default: return false
        }
    }

    public mutating func apply(script: String) throws {
        for line in try Script.parse(script).statements {
            _ = try apply(line)
        }
    }

    private func resolve(_ statement: Statement) throws -> Selection {
        guard let object = statement.object else { throw SceneError.noStructure }
        return try engine.resolve(object)
    }

    private mutating func show(_ statement: Statement) throws {
        let sel = try resolve(statement)
        var appearance = try appearance(from: statement.modifiers)
        // A `show` with no style named keeps whatever style those atoms already
        // have, or falls back to the structure's default. Re-stating a style
        // the user did not ask for would silently override an earlier layer.
        if !statement.modifiers.contains(where: { $0.kind == .asStyle }),
           let existing = lastStyle(for: sel) {
            appearance.style = existing
        }
        layers.append(SceneLayer(kind: .show, selection: sel,
                                 appearance: appearance,
                                 source: statement.render()))
    }

    private mutating func hide(_ statement: Statement) throws {
        let sel = try resolve(statement)
        // Hiding is a layer too, not a removal: it must be able to paint over
        // an earlier show, and a later show must be able to paint over it.
        layers.append(SceneLayer(kind: .hide, selection: sel,
                                 appearance: Appearance(style: .cartoon),
                                 source: statement.render()))
    }

    private mutating func recolour(_ statement: Statement) throws {
        let sel = try resolve(statement)
        var appearance = try appearance(from: statement.modifiers)
        // `colour` changes colour only. Carrying the style forward is the whole
        // difference between recolouring and redrawing.
        appearance.style = lastStyle(for: sel) ?? appearance.style
        layers.append(SceneLayer(kind: .recolour, selection: sel,
                                 appearance: appearance,
                                 source: statement.render()))
    }

    private mutating func name(_ statement: Statement) throws {
        guard let object = statement.object,
              case .literal(let label, _) = object else {
            // `call that X` names the previous result; without a resolved
            // previous selection there is nothing to name.
            return
        }
        if let last = layers.last {
            named[label.lowercased()] = last.selection
        }
    }

    /// The style most recently painted onto any atom of `sel`.
    private func lastStyle(for sel: Selection) -> Style? {
        for layer in layers.reversed()
        where layer.kind != .hide && !layer.selection.intersection(sel).isEmpty {
            return layer.appearance.style
        }
        return nil
    }

    private func appearance(from modifiers: [Modifier]) throws -> Appearance {
        var style: Style = .cartoon
        var colour: Colour? = nil
        var ramp: Ramp? = nil
        var material: Material = .default
        var decorations: [Decoration] = []

        for m in modifiers {
            switch m.kind {
            case .asStyle:
                guard let s = Style.named(m.operands.first ?? "") else {
                    throw SceneError.unknownStyle(m.operands.first ?? m.canonical)
                }
                style = s
            case .inColour:
                let phrase = m.operands.first ?? ""
                // A material may ride along: `in waxy deep blue` (STYLE.md §6).
                let words = phrase.split(separator: " ").map(String.init)
                if let first = words.first, let mat = Material(rawValue: first) {
                    material = mat
                    colour = try? ColourParser.parse(words.dropFirst().joined(separator: " "))
                } else {
                    colour = try ColourParser.parse(phrase)
                }
            case .byProperty:
                let property = m.operands.first ?? ""
                guard let r = Ramps.default(for: property) else {
                    throw SceneError.unknownRamp(property)
                }
                // An explicit range freezes the domain (STYLE.md §4 rule ③).
                if m.operands.count >= 3,
                   let lo = Float(m.operands[1]), let hi = Float(m.operands[2]) {
                    ramp = r.withDomain(min: lo, max: hi)
                } else {
                    ramp = r
                }
            case .transparency:
                if let v = Float(m.operands.first?
                        .replacingOccurrences(of: "%", with: "") ?? "") {
                    decorations.append(.transparency(v / 100))
                }
            case .withDecoration:
                decorations.append(contentsOf: Self.decorations(m))
            default:
                break
            }
        }
        return Appearance(style: style, colour: colour, ramp: ramp,
                          material: material, decorations: decorations)
    }

    static func decorations(_ m: Modifier) -> [Decoration] {
        let text = m.canonical.lowercased()
        // ONE MAPPING FOR THE CARTOON OPTIONS, not a second copy here.
        //
        // `Decoration(decorationWord:)` is where `with filled bases` and
        // `without arrows` are spelled, because `CommandLayer` keeps
        // decorations as WORDS and this keeps them as cases, and two tables
        // of the same phrases is exactly how `additives` drifted until
        // structural water was being stippled as crystallisation chemistry.
        if let d = Decoration(decorationWord: text) { return [d] }
        if text.contains("carbons") {
            // "with yellow carbons" — the hue is the first operand word.
            let hue = m.operands.first.map {
                $0.replacingOccurrences(of: " carbons", with: "")
            } ?? ""
            return [.carbons(hue)]
        }
        if text.contains("outline") { return [.outlines] }
        if text.contains("shadow") { return [.shadows] }
        if text.contains("ambient occlusion") { return [.ambientOcclusion] }
        if text.contains("flat sheets") { return [.flatSheets] }
        if text.contains("without arrows") { return [.withoutArrows] }
        if text.contains("hydrogens") { return [.hydrogens] }
        if text.contains("sidechains") { return [.sidechains] }
        if text.contains("labels") { return [.labels] }
        if text.contains("carve") {
            let v = m.operands.compactMap { Float($0.split(separator: " ").first.map(String.init) ?? "") }.first
            return [.carve(v ?? 2)]
        }
        if text.contains("probe") {
            let v = m.operands.compactMap { Float($0.split(separator: " ").first.map(String.init) ?? "") }.first
            return [.probe(v ?? 1.4)]
        }
        return []
    }

    // MARK: - resolution

    /// Flattens the layer stack to per-atom state.
    public func resolved() -> ResolvedScene {
        let n = structure.atomCount
        var style = [Style?](repeating: nil, count: n)
        var colour = [Colour](repeating: Palette.grey(percent: 80), count: n)
        var material = [Material](repeating: .default, count: n)
        var transparency = [Float](repeating: 0, count: n)
        var rampName = [String?](repeating: nil, count: n)

        for layer in layers {
            for a in layer.selection.atomIndices {
                if layer.kind == .hide {
                    style[a] = nil
                    rampName[a] = nil
                    continue
                }
                // A recolour leaves an atom hidden if it was hidden: colouring
                // something invisible must not reveal it.
                if layer.kind == .recolour, style[a] == nil {
                    continue
                }
                style[a] = layer.appearance.style
                material[a] = layer.appearance.material
                transparency[a] = layer.appearance.transparency
                if let r = layer.appearance.ramp {
                    // Property colour: look the value up per atom.
                    if let values = structure.rampValues(r.name) {
                        colour[a] = r.colour(for: values[a])
                    } else if r.kind == .categorical {
                        let chain = structure.residue(ofAtom: a).chainIndex
                        let stops = r.stops
                        colour[a] = stops[chain % stops.count].colour
                    }
                    rampName[a] = r.name
                } else if let c = layer.appearance.colour {
                    colour[a] = c
                    rampName[a] = nil
                }
            }
        }
        return ResolvedScene(style: style, colour: colour, material: material,
                             transparency: transparency, rampName: rampName)
    }

    /// The scene printed back as the script that would recreate it. Replay
    /// equivalence is what makes a `.gawp` file authoritative.
    public var script: String {
        layers.map(\.source).joined(separator: "\n")
    }
}
