import Foundation

/// **THE PAE MATRIX AlphaFold SHIPS BESIDE A MODEL.**
///
/// Marc, 2026-12-02, listing the margin panel's third tab: *"Matrix:
/// Aligned residue vs Scored residue matrix plot from alphafold.com for
/// modeled structures"*. That is this: for every ordered pair of residues,
/// how far the predicted position of one would be from its true position
/// if the structure were aligned on the other. Low off-diagonal values mean
/// two domains are confidently placed with respect to each other; a bright
/// block means they are not, however confident each is on its own.
///
/// **IT CLOSES A REFUSAL THAT HAS STOOD SINCE PHASE 2.**
/// `ColourScheme.MissingInput` answers `colour the protein by PAE` with
/// *"needs the pairwise PAE matrix, which AlphaFold ships beside the model
/// as *_predicted_aligned_error.json — not in the coordinate file, and v1
/// cannot read it yet"*. It ships it under the same accession and the same
/// egress class as the model, so one endpoint serves both the tab and the
/// statement.
///
/// **THE SHAPE WAS READ FROM A REAL RESPONSE, not assumed.** AlphaFold has
/// published two different layouts for this file over the years — an older
/// one with `residue1`/`residue2`/`distance` arrays, and the current one
/// with a square matrix. The fixture is v6 of P69905, fetched through
/// GAWP's audited path, and both shapes are read because an older model
/// sitting in somebody's folder is not a reason to fail.
public struct PredictedAlignedError: Sendable, Equatable {

    /// Residue count: the matrix is `count × count`.
    public let count: Int
    /// Row-major, `value(aligned:scored:)` reads it.
    public let values: [Float]
    /// The file's own stated ceiling, for scaling a plot the same way
    /// AlphaFold's own viewer does.
    public let maximum: Float

    public init(count: Int, values: [Float], maximum: Float) {
        self.count = count
        self.values = values
        self.maximum = maximum
    }

    /// Ångströms. **The matrix is not symmetric** — aligning on residue i
    /// and scoring j is a different question from the reverse — so which
    /// index is which is named rather than left to the caller's memory.
    public func value(aligned: Int, scored: Int) -> Float? {
        guard aligned >= 0, aligned < count, scored >= 0, scored < count
        else { return nil }
        return values[aligned * count + scored]
    }

    /// The worst value anywhere, for a reader who wants one number.
    public var worst: Float { values.max() ?? 0 }

    public enum Failure: Error, CustomStringConvertible, Equatable {
        case notJSON
        case noMatrix
        case ragged(expected: Int, got: Int)

        public var description: String {
            switch self {
            case .notJSON: "this file is not JSON"
            case .noMatrix:
                "this JSON carries no predicted_aligned_error matrix"
            case .ragged(let e, let g):
                "the matrix is ragged: a row of \(g) in a \(e)-residue matrix"
            }
        }
    }

    public static func read(_ data: Data) throws -> PredictedAlignedError {
        guard let any = try? JSONSerialization.jsonObject(with: data)
        else { throw Failure.notJSON }
        // The file is a one-element array in every version AlphaFold has
        // shipped; a bare object is read too, because nothing is gained by
        // refusing one.
        let object: [String: Any]
        if let list = any as? [[String: Any]], let first = list.first {
            object = first
        } else if let one = any as? [String: Any] {
            object = one
        } else {
            throw Failure.noMatrix
        }
        let maximum = (object["max_predicted_aligned_error"] as? NSNumber)?
            .floatValue ?? 31.75

        // The current layout: a square matrix.
        if let rows = object["predicted_aligned_error"] as? [[NSNumber]] {
            let n = rows.count
            guard n > 0 else { throw Failure.noMatrix }
            var values: [Float] = []
            values.reserveCapacity(n * n)
            for row in rows {
                guard row.count == n else {
                    throw Failure.ragged(expected: n, got: row.count)
                }
                values.append(contentsOf: row.map(\.floatValue))
            }
            return PredictedAlignedError(count: n, values: values,
                                         maximum: maximum)
        }

        // **THE OLDER LAYOUT**, three parallel arrays. Kept because a
        // model downloaded two years ago is still a model, and refusing it
        // would look like a defect in the panel rather than in the file.
        if let a = object["residue1"] as? [NSNumber],
           let b = object["residue2"] as? [NSNumber],
           let d = (object["distance"] as? [NSNumber])
            ?? (object["predicted_aligned_error"] as? [NSNumber]),
           a.count == b.count, a.count == d.count, !a.isEmpty {
            let n = a.map(\.intValue).max() ?? 0
            guard n > 0 else { throw Failure.noMatrix }
            var values = [Float](repeating: 0, count: n * n)
            for k in 0..<a.count {
                // These arrays are 1-based.
                let i = a[k].intValue - 1, j = b[k].intValue - 1
                guard i >= 0, i < n, j >= 0, j < n else { continue }
                values[i * n + j] = d[k].floatValue
            }
            return PredictedAlignedError(count: n, values: values,
                                         maximum: maximum)
        }
        throw Failure.noMatrix
    }
}
