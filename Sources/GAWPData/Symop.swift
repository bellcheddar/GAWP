// Crystallographic symmetry operators (`SYMMETRY_MAPS.md` §1.1).
//
// A space group's operators are written as xyz triplets — the same strings a
// CIF puts in `_space_group_symop.operation_xyz` and that
// `SpaceGroupTable` carries:
//
//     x,y,z
//     -x+1/2,-y,z+1/2
//     -y,x-y,z+2/3
//
// Each is a 3×3 matrix of 0, ±1 over the fractional axes plus a fractional
// translation. **PARSED RATHER THAN TABULATED AS MATRICES**, so the table
// stays readable by a crystallographer: a wrong operator is visible as text,
// where a wrong matrix element is not.
//
// The translations are kept as exact rationals until the last moment.
// `1/3` written as a Float and multiplied out by a 3-fold axis drifts, and a
// symmetry copy half an angstrom from where it belongs is the kind of error
// that looks like a real contact.

import Foundation
import simd

/// One symmetry operator in FRACTIONAL coordinates.
public struct Symop: Sendable, Equatable {
    /// Rows of the rotation part, each over (x, y, z).
    public let rows: [SIMD3<Double>]
    /// The fractional translation, as exact numerator/denominator pairs.
    public let translation: [Rational]

    public struct Rational: Sendable, Equatable {
        public let num: Int
        public let den: Int
        public var value: Double { Double(num) / Double(den) }
        public init(_ num: Int, _ den: Int) {
            precondition(den != 0, "a translation with no denominator")
            self.num = num
            self.den = den
        }
        /// Reduced into [0, 1), which is what a lattice translation means:
        /// `y+3/2` and `y+1/2` differ by a whole cell.
        public var wrapped: Rational {
            var n = num % den
            if n < 0 { n += abs(den) }
            return Rational(n, abs(den))
        }

        /// **IN LOWEST TERMS, for printing.** Parsing works over a common
        /// denominator of 12, which represents every denominator the tables
        /// use (2, 3, 4, 6) exactly — but `6/12` is not how a CIF writes a
        /// half, and `triplet` has to print back what it read or it cannot
        /// be compared with the table it came from.
        public var reduced: Rational {
            let w = wrapped
            guard w.num != 0 else { return Rational(0, 1) }
            var a = abs(w.num), b = abs(w.den)
            while b != 0 { (a, b) = (b, a % b) }
            return Rational(w.num / a, w.den / a)
        }
    }

    public var isIdentity: Bool {
        rows == [SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1)]
            && translation.allSatisfy { $0.wrapped.num == 0 }
    }

    /// The triplet as a CIF writes it, so a parsed operator can be printed
    /// back and compared with the table it came from.
    public var triplet: String {
        let axes = ["x", "y", "z"]
        return (0..<3).map { i -> String in
            var s = ""
            for j in 0..<3 {
                let c = rows[i][j]
                guard c != 0 else { continue }
                if c > 0 { s += s.isEmpty ? "" : "+" } else { s += "-" }
                s += axes[j]
            }
            let t = translation[i].reduced
            if t.num != 0 { s += "+\(t.num)/\(t.den)" }
            return s.isEmpty ? "0" : s
        }.joined(separator: ",")
    }

    /// Applies the operator to a fractional position.
    public func apply(fractional p: SIMD3<Double>) -> SIMD3<Double> {
        SIMD3(simd_dot(rows[0], p) + translation[0].value,
              simd_dot(rows[1], p) + translation[1].value,
              simd_dot(rows[2], p) + translation[2].value)
    }

    /// **COMPOSITION, for the one invariant that needs no external table:**
    /// a space group's operators are closed under composition modulo lattice
    /// translations. A typo almost always breaks closure, so the generated
    /// table can be checked without consulting another copy of it.
    public func composed(with inner: Symop) -> Symop {
        var rows: [SIMD3<Double>] = []
        var trans: [Rational] = []
        for i in 0..<3 {
            var row = SIMD3<Double>(0, 0, 0)
            for j in 0..<3 where self.rows[i][j] != 0 {
                row += self.rows[i][j] * inner.rows[j]
            }
            rows.append(row)
            // this.t + this.R · inner.t, kept rational: the denominators in
            // the tables are 2, 3, 4 and 6, so a common denominator of 12
            // represents every one of them exactly.
            var num = self.translation[i].num * (12 / self.translation[i].den)
            for j in 0..<3 where self.rows[i][j] != 0 {
                let t = inner.translation[j]
                num += Int(self.rows[i][j]) * t.num * (12 / t.den)
            }
            trans.append(Rational(num, 12).wrapped)
        }
        return Symop(rows: rows, translation: trans)
    }

    public init(rows: [SIMD3<Double>], translation: [Rational]) {
        precondition(rows.count == 3 && translation.count == 3)
        self.rows = rows
        self.translation = translation
    }
}

public enum SymopError: Error, CustomStringConvertible, Equatable {
    case wrongPartCount(String, Int)
    case unreadableTerm(String, String)
    case unknownSpaceGroup(String)

    public var description: String {
        switch self {
        case .wrongPartCount(let s, let n):
            "`\(s)` has \(n) comma-separated part(s); an operator has three"
        case .unreadableTerm(let s, let term):
            "could not read `\(term)` in the operator `\(s)`"
        case .unknownSpaceGroup(let name):
            "GAWP carries no operators for space group `\(name)`"
        }
    }
}

extension Symop {

    /// Parses one xyz triplet.
    ///
    /// **THE DENOMINATORS ARE EXACT.** `1/3` as a `Double` and then
    /// multiplied by a 3-fold axis drifts; a symmetry copy half an angstrom
    /// out of place reads as a real crystal contact, which is the error this
    /// whole path exists to avoid making.
    public static func parse(_ triplet: String) throws -> Symop {
        let parts = triplet.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 3 else {
            throw SymopError.wrongPartCount(triplet, parts.count)
        }
        var rows: [SIMD3<Double>] = []
        var trans: [Rational] = []
        for part in parts {
            var row = SIMD3<Double>(0, 0, 0)
            var num = 0
            let den = 12
            // Split into signed terms without losing the sign.
            var term = ""
            var terms: [String] = []
            for ch in part.filter({ !$0.isWhitespace }) {
                if (ch == "+" || ch == "-"), !term.isEmpty {
                    terms.append(term)
                    term = String(ch)
                } else {
                    term.append(ch)
                }
            }
            if !term.isEmpty { terms.append(term) }
            for t in terms {
                let negative = t.hasPrefix("-")
                let body = t.drop(while: { $0 == "+" || $0 == "-" })
                if body == "x" || body == "y" || body == "z" {
                    let i = body == "x" ? 0 : (body == "y" ? 1 : 2)
                    row[i] = negative ? -1 : 1
                } else if body.contains("/") {
                    let f = body.split(separator: "/")
                    guard f.count == 2, let n = Int(f[0]), let d = Int(f[1]),
                          d != 0, den % d == 0 else {
                        throw SymopError.unreadableTerm(triplet, t)
                    }
                    num += (negative ? -n : n) * (den / d)
                } else if let whole = Int(body) {
                    num += (negative ? -whole : whole) * den
                } else if body.isEmpty || body == "0" {
                    continue
                } else {
                    throw SymopError.unreadableTerm(triplet, t)
                }
            }
            rows.append(row)
            trans.append(Rational(num, den).wrapped)
        }
        return Symop(rows: rows, translation: trans)
    }

    /// Every operator of a space group, by the name a file states.
    ///
    /// Throws rather than returning an empty list: a group GAWP does not
    /// carry must be reported by name, never read as "this crystal has no
    /// symmetry", which is the silent wrong answer R2 forbids.
    public static func operators(ofSpaceGroup name: String) throws -> [Symop] {
        guard let triplets = SpaceGroupTable.triplets(for: name) else {
            throw SymopError.unknownSpaceGroup(name)
        }
        return try triplets.map { try parse($0) }
    }
}
