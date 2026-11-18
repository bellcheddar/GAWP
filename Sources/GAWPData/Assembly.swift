// Assembly expansion (`SYMMETRY_MAPS.md` §1).
//
// All three symmetry sources — biological assembly, crystallographic symops,
// helical — reduce to the same thing: a list of transforms attached to a
// structure, each carrying its own provenance. §1.2 is explicit that instances
// are an orthogonal axis rather than a third hierarchy level, so an instance is
// a transform plus a label, never a new structure.
//
// The piece that needs real care is `oper_expression`. It is not a number; it
// is a product of sets written in mmCIF's own notation, and getting it wrong is
// how a viewer shows a 60-mer capsid as a monomer or a 1-mer as 60 copies
// stacked in one place:
//
//   "1"                a single operator
//   "(1-60)"           sixty operators
//   "(1-60)(61-88)"    a PRODUCT: every operator of the first set composed
//                      with every operator of the second — 60 x 28 = 1680
//   "(1,2,6,10,23)"    an explicit list

import Foundation
import simd

/// One generated copy, with its provenance.
public struct AssemblyInstance: Sendable, Equatable {
    public let transform: Transform
    /// The asym ids this instance applies to. An assembly may transform only
    /// part of the deposited model.
    public let asymIDs: [String]
    /// Human-readable provenance, for the frozen record and the UI.
    public let provenance: String
    public var isIdentity: Bool { transform.isIdentity }

    public init(transform: Transform, asymIDs: [String], provenance: String) {
        self.transform = transform
        self.asymIDs = asymIDs
        self.provenance = provenance
    }
}

public enum AssemblyError: Error, CustomStringConvertible, Equatable {
    case unknownAssembly(String)
    case unknownOperator(String)
    case malformedExpression(String)

    public var description: String {
        switch self {
        case .unknownAssembly(let id): "this structure declares no assembly '\(id)'"
        case .unknownOperator(let id):
            "the assembly references operator '\(id)', which the file does not define"
        case .malformedExpression(let e):
            "could not read the operator expression '\(e)'"
        }
    }
}

public enum AssemblyExpander {

    /// Parses an `oper_expression` into the operator-id sequences it denotes.
    /// Each element of the result is one instance: a list of operator ids to
    /// compose, in order.
    public static func parse(_ expression: String) throws -> [[String]] {
        let text = expression.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { throw AssemblyError.malformedExpression(expression) }

        // A bare id, with no parentheses.
        if !text.contains("(") {
            let ids = try expand(group: text, original: expression)
            return ids.map { [$0] }
        }

        // One or more parenthesised groups, multiplied together.
        var groups: [[String]] = []
        var depth = 0
        var current = ""
        for ch in text {
            if ch == "(" {
                depth += 1
                if depth == 1 { current = ""; continue }
            }
            if ch == ")" {
                depth -= 1
                if depth == 0 {
                    groups.append(try expand(group: current, original: expression))
                    continue
                }
            }
            if depth >= 1 { current.append(ch) }
        }
        guard depth == 0, !groups.isEmpty else {
            throw AssemblyError.malformedExpression(expression)
        }

        // Cartesian product, first group outermost so the order matches the
        // order wwPDB lists the generated chains in.
        var result: [[String]] = groups[0].map { [$0] }
        for g in groups.dropFirst() {
            var next: [[String]] = []
            next.reserveCapacity(result.count * g.count)
            for prefix in result {
                for id in g { next.append(prefix + [id]) }
            }
            result = next
        }
        return result
    }

    /// Expands one group's contents: "1-60", "1,2,6", "1-5,9", or "1".
    private static func expand(group: String, original: String) throws -> [String] {
        var out: [String] = []
        for piece in group.split(separator: ",") {
            let token = piece.trimmingCharacters(in: .whitespaces)
            guard !token.isEmpty else { continue }
            // A range, but only when both ends are integers: operator ids are
            // not required to be numeric, and "P-1" is a plausible id that must
            // not be read as a range.
            if let dash = token.firstIndex(of: "-"), dash != token.startIndex {
                let lo = String(token[token.startIndex..<dash])
                let hi = String(token[token.index(after: dash)...])
                if let a = Int(lo), let b = Int(hi), a <= b {
                    out.append(contentsOf: (a...b).map(String.init))
                    continue
                }
            }
            out.append(token)
        }
        guard !out.isEmpty else { throw AssemblyError.malformedExpression(original) }
        return out
    }

    /// The instances of one assembly.
    public static func instances(of structure: Structure,
                                 assembly id: String? = nil) throws
        -> [AssemblyInstance] {
        let target: Assembly
        if let id {
            guard let a = structure.assemblies.first(where: { $0.id == id }) else {
                throw AssemblyError.unknownAssembly(id)
            }
            target = a
        } else {
            // `SYMMETRY_MAPS.md`: the default view is assembly 1.
            guard let a = structure.defaultAssembly else { return [identity()] }
            target = a
        }

        var out: [AssemblyInstance] = []
        for gen in target.gens {
            for sequence in try parse(gen.operExpression) {
                var combined = Transform.identity
                // Composed right to left, so "(A)(B)" means apply B then A —
                // matching how wwPDB generates the coordinates.
                for opID in sequence.reversed() {
                    guard let op = structure.operations[opID] else {
                        throw AssemblyError.unknownOperator(opID)
                    }
                    combined = combined.concatenated(with: transform(op))
                }
                out.append(AssemblyInstance(
                    transform: combined, asymIDs: gen.asymIDs,
                    provenance: "assembly \(target.id) op \(sequence.joined(separator: "×"))"))
            }
        }
        return out.isEmpty ? [identity()] : out
    }

    public static func identity() -> AssemblyInstance {
        AssemblyInstance(transform: .identity, asymIDs: [],
                         provenance: "identity")
    }

    public static func transform(_ op: SymmetryOperation) -> Transform {
        let m = op.matrix
        return Transform(rotation: [m[0], m[1], m[2],
                                    m[4], m[5], m[6],
                                    m[8], m[9], m[10]],
                         translation: SIMD3(m[3], m[7], m[11]))
    }
}

public extension Structure {

    /// The default view's instances (`SYMMETRY_MAPS.md`: assembly 1).
    func assemblyInstances(_ id: String? = nil) throws -> [AssemblyInstance] {
        try AssemblyExpander.instances(of: self, assembly: id)
    }

    /// Whether the default assembly differs from what was deposited.
    ///
    /// This is the ASU discrepancy the spec requires be STATED rather than
    /// silently applied. A user who measures a distance in a 60-mer capsid and
    /// does not know the file holds one subunit will publish a wrong number,
    /// and the reverse — showing one chain of a biological dimer — hides the
    /// interface the paper is about.
    var assemblyDiffersFromDeposited: Bool {
        guard let a = defaultAssembly else { return false }
        if a.gens.count != 1 { return true }
        guard let gen = a.gens.first else { return false }
        if let n = try? AssemblyExpander.parse(gen.operExpression), n.count > 1 {
            return true
        }
        // A single operator that is not the identity still moves the model.
        if let op = operations[gen.operExpression.trimmingCharacters(
            in: CharacterSet(charactersIn: "() "))] {
            return !AssemblyExpander.transform(op).isIdentity
        }
        return false
    }

    /// The sentence the UI shows beside the badge.
    var assemblyNote: String? {
        guard let a = defaultAssembly else { return nil }
        let count = (try? assemblyInstances().count) ?? 1
        if count <= 1 && !assemblyDiffersFromDeposited { return nil }
        let mer = a.oligomericCount.map { "\($0)-mer" } ?? "\(count) copies"
        return "showing biological assembly \(a.id) — \(mer), "
             + "generated from the deposited coordinates by \(count) operation"
             + (count == 1 ? "" : "s")
    }
}
