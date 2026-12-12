// Task 4.4 — MTZ reading and column auto-detection. `SYMMETRY_MAPS.md` §2.1.
//
// §2.1 is titled "The silent-wrong-map trap" and states the problem exactly:
//
//     "MTZ is not [straightforward] — it holds reflections, so a map needs an
//      FFT, which needs amplitude and phase columns. `FWT/PHWT` gives
//      2mFo-DFc; `DELFWT/PHDELWT` gives the difference map. Choose wrong and
//      you are looking at a different map WITH NO INDICATION."
//
//     "Auto-detect conventional PHENIX/REFMAC column names, state the choice,
//      freeze it."
//
// So the acceptance criterion is not "MTZ loads" — it is that the
// wrong-column class of error becomes IMPOSSIBLE. Three things make that true,
// and all three are necessary:
//
//   1. The pairing is a CLOSED TABLE of known conventions, not a heuristic.
//      A guess that usually works is exactly the failure mode §2.1 describes.
//   2. The choice is RETURNED, with what it means in words ("2mFo-DFc"), so it
//      can be shown and frozen into the script. A choice nobody sees is a
//      choice nobody can check.
//   3. An AMBIGUOUS file is refused rather than resolved by preference order.
//      If a file carries both FWT and an unconventional alternative, the user
//      is asked. Picking the more common one silently is how the trap is set.

import Foundation

/// What a pair of columns produces when Fourier-transformed.
public enum MapKind: String, Sendable, Equatable {
    /// Maximum-likelihood weighted 2mFo−DFc: the map you fit a model into.
    case twoFoFc = "2mFo-DFc"
    /// mFo−DFc residual: the map you look for unmodelled density in.
    case difference = "mFo-DFc"
    /// An anomalous difference map.
    case anomalous = "anomalous difference"
    /// Plain Fo, unweighted.
    case observed = "Fo"
    /// A calculated map from the model alone.
    case calculated = "Fc"

    /// §2.2 decision 2 keys on this: a residual gets signed paired contours.
    public var isResidual: Bool {
        self == .difference || self == .anomalous
    }

    /// **THE CONTOUR A CRYSTALLOGRAPHER EXPECTS WHEN THEY DID NOT SAY.**
    ///
    /// Marc's table, 2026-12-12: 1.0 σ for 2mFo-DFc (common range
    /// 0.8–1.5), ±3.0 σ for mFo-DFc (2.5–3.5), 3.0 σ for an omit or polder
    /// map. σ is the map's rms deviation from its mean.
    ///
    /// **±3.0 σ IS ONE NUMBER, NOT TWO.** A residual is contoured at +3
    /// and −3 together — the sign pair is the whole point, and showing one
    /// side is how a model gets confirmed instead of tested. `isResidual`
    /// is what says so, and §2.2 decision 2 already keyed on it.
    ///
    /// Here rather than in `SceneState` because the kind lives here: a
    /// second copy of this number beside the enum it belongs to is the
    /// two-sources defect this repository keeps paying for.
    public var defaultSigma: Float { isResidual ? 3.0 : 1.0 }
}

/// An amplitude/phase pairing that is known, not guessed.
public struct ColumnPairing: Sendable, Equatable {
    public let amplitude: String
    public let phase: String
    public let kind: MapKind
    /// Which program's convention this is, for the frozen record.
    public let convention: String

    /// THE CLOSED TABLE. Conventional PHENIX and REFMAC names, in the order
    /// §2.1 names them. Nothing here is inferred from column-name shape —
    /// a rule like "starts with F and there is a matching PH" would match
    /// user-invented columns and reintroduce the trap.
    public static let known: [ColumnPairing] = [
        ColumnPairing(amplitude: "FWT", phase: "PHWT",
                      kind: .twoFoFc, convention: "PHENIX/REFMAC"),
        ColumnPairing(amplitude: "2FOFCWT", phase: "PH2FOFCWT",
                      kind: .twoFoFc, convention: "PHENIX"),
        ColumnPairing(amplitude: "DELFWT", phase: "PHDELWT",
                      kind: .difference, convention: "PHENIX/REFMAC"),
        ColumnPairing(amplitude: "FOFCWT", phase: "PHFOFCWT",
                      kind: .difference, convention: "PHENIX"),
        ColumnPairing(amplitude: "ANOM", phase: "PHANOM",
                      kind: .anomalous, convention: "PHENIX"),
        ColumnPairing(amplitude: "FC_ALL", phase: "PHIC_ALL",
                      kind: .calculated, convention: "PHENIX"),
        ColumnPairing(amplitude: "FC", phase: "PHIC",
                      kind: .calculated, convention: "REFMAC"),
    ]

    /// How this reads in the frozen record (§2.1's own example format).
    public func describe(resolution: Float?, gridSpacing: Float?) -> String {
        var s = "\(amplitude)/\(phase) → \(kind.rawValue)"
        if let r = resolution { s += String(format: ", %.1f Å", r) }
        if let g = gridSpacing { s += String(format: ", grid %.1f Å", g) }
        return s
    }
}

public struct MTZColumn: Sendable, Equatable {
    public let label: String
    /// MTZ column type: F amplitude, P phase, Q sigma, H index, and so on.
    public let type: Character
    public init(label: String, type: Character) {
        self.label = label
        self.type = type
    }
}

public struct MTZFile: Sendable {
    public let columns: [MTZColumn]
    public let cellLengths: (a: Float, b: Float, c: Float)
    public let cellAngles: (alpha: Float, beta: Float, gamma: Float)
    public let resolutionRange: (low: Float, high: Float)
    public let spaceGroupNumber: Int
    public let reflectionCount: Int

    public var columnLabels: [String] { columns.map(\.label) }
}

public enum MTZError: Error, CustomStringConvertible {
    case notAnMTZ
    case truncated(String)
    case noUsablePairing(available: [String])
    case ambiguous(candidates: [ColumnPairing])

    public var description: String {
        switch self {
        case .notAnMTZ:
            return "No \"MTZ \" stamp: this is not an MTZ file."
        case .truncated(let what):
            return "MTZ is truncated: \(what)."
        case .noUsablePairing(let available):
            return """
                No conventional amplitude/phase pair found. Columns present: \
                \(available.joined(separator: ", ")). Name the pair explicitly \
                — guessing would risk showing a different map with no \
                indication (SYMMETRY_MAPS.md §2.1).
                """
        case .ambiguous(let candidates):
            let names = candidates
                .map { "\($0.amplitude)/\($0.phase) (\($0.kind.rawValue))" }
                .joined(separator: ", ")
            return """
                Several conventional pairs of the same kind are present: \
                \(names). Choose one explicitly rather than have the viewer \
                pick — "choose wrong and you are looking at a different map \
                with no indication".
                """
        }
    }
}

public enum MTZColumnDetector {

    /// Every known pairing whose columns are both present, with the amplitude
    /// typed `F` and the phase typed `P`.
    ///
    /// The type check is what stops a file that happens to contain a column
    /// called `FWT` of some other type from being read as amplitudes.
    public static func candidates(in file: MTZFile) -> [ColumnPairing] {
        let byLabel = Dictionary(
            file.columns.map { ($0.label.uppercased(), $0) },
            uniquingKeysWith: { a, _ in a })
        return ColumnPairing.known.filter { pair in
            guard let amp = byLabel[pair.amplitude.uppercased()],
                  let ph = byLabel[pair.phase.uppercased()] else { return false }
            return amp.type == "F" && ph.type == "P"
        }
    }

    /// Picks the pairing for a given kind of map, or explains why it cannot.
    ///
    /// Preference between DIFFERENT KINDS is legitimate — asking for a
    /// difference map and getting the difference map is not a guess. Preference
    /// between two candidates of the SAME kind is not legitimate, because
    /// there is no basis for it beyond which convention the author happened to
    /// list first, so that case is refused.
    public static func detect(in file: MTZFile,
                              wanting kind: MapKind = .twoFoFc)
        throws -> ColumnPairing {
        let all = candidates(in: file)
        guard !all.isEmpty else {
            throw MTZError.noUsablePairing(available: file.columnLabels)
        }
        let matching = all.filter { $0.kind == kind }
        if matching.count == 1 { return matching[0] }
        if matching.count > 1 { throw MTZError.ambiguous(candidates: matching) }
        // The wanted kind is absent. Report what IS available rather than
        // substituting a different map — substitution is the trap.
        throw MTZError.noUsablePairing(
            available: all.map { "\($0.amplitude)/\($0.phase)" })
    }

    /// Grid spacing for an FFT at a given resolution.
    ///
    /// A third of the resolution is the conventional choice and it is stated
    /// rather than hidden: it determines how the map looks, so it belongs in
    /// the frozen record beside the column choice.
    public static func gridSpacing(forResolution d: Float,
                                   sampling: Float = 3.0) -> Float {
        guard d > 0, sampling > 0 else { return 0 }
        return d / sampling
    }
}
