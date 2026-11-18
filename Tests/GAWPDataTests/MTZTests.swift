import Testing
import Foundation
@testable import GAWPData

@Suite("MTZ columns · the silent-wrong-map trap · SYMMETRY_MAPS.md §2.1")
struct MTZTests {

    static func file(_ labels: [(String, Character)]) -> MTZFile {
        MTZFile(columns: labels.map { MTZColumn(label: $0.0, type: $0.1) },
                cellLengths: (60, 70, 80), cellAngles: (90, 90, 90),
                resolutionRange: (40, 1.9), spaceGroupNumber: 19,
                reflectionCount: 25_000)
    }

    /// A typical PHENIX refinement output.
    static let phenix: [(String, Character)] = [
        ("H", "H"), ("K", "H"), ("L", "H"),
        ("FOBS", "F"), ("SIGFOBS", "Q"),
        ("FWT", "F"), ("PHWT", "P"),
        ("DELFWT", "F"), ("PHDELWT", "P"),
        ("FOM", "W"),
    ]

    /// §2.1's own worked example: `FWT/PHWT → 2mFo-DFc, 1.9 Å, grid 0.3 Å`.
    @Test("FWT/PHWT is detected as 2mFo-DFc and reads as the spec writes it")
    func detectsTwoFoFc() throws {
        let f = Self.file(Self.phenix)
        let pair = try MTZColumnDetector.detect(in: f, wanting: .twoFoFc)
        #expect(pair.amplitude == "FWT")
        #expect(pair.phase == "PHWT")
        #expect(pair.kind == .twoFoFc)
        let grid = MTZColumnDetector.gridSpacing(forResolution: 1.9)
        #expect(abs(grid - 0.6333) < 0.01, "grid \(grid)")
        let described = pair.describe(resolution: 1.9, gridSpacing: grid)
        #expect(described.contains("FWT/PHWT"))
        #expect(described.contains("2mFo-DFc"))
        #expect(described.contains("1.9 Å"))
    }

    /// The other half of the trap: DELFWT/PHDELWT is the DIFFERENCE map, and
    /// asking for one must not quietly yield the other.
    @Test("DELFWT/PHDELWT is the difference map and is kept distinct")
    func detectsDifference() throws {
        let f = Self.file(Self.phenix)
        let diff = try MTZColumnDetector.detect(in: f, wanting: .difference)
        #expect(diff.amplitude == "DELFWT")
        #expect(diff.kind == .difference)
        #expect(diff.kind.isResidual, "§2.2 decision 2 keys on this")
        let main = try MTZColumnDetector.detect(in: f, wanting: .twoFoFc)
        #expect(main.amplitude != diff.amplitude,
                "the two maps must not resolve to the same columns")
        #expect(!main.kind.isResidual)
    }

    /// THE WHOLE POINT OF THE TASK. §2.1: "Choose wrong and you are looking at
    /// a different map with no indication." A file carrying no conventional
    /// pair must be REFUSED, with the available columns named, rather than have
    /// something plausible picked from it.
    @Test("a file with no conventional pair is refused, not guessed at")
    func refusesUnknownColumns() {
        // Columns that a shape-based heuristic ("starts with F, find a
        // matching PH") would happily pair — and must not.
        let f = Self.file([
            ("H", "H"), ("K", "H"), ("L", "H"),
            ("FMINE", "F"), ("PHMINE", "P"),
            ("F_SOMETHING", "F"), ("PH_SOMETHING", "P"),
        ])
        #expect(MTZColumnDetector.candidates(in: f).isEmpty,
                "an unconventional pair was treated as known")
        #expect(throws: MTZError.self) {
            _ = try MTZColumnDetector.detect(in: f)
        }
        // And the error names what IS there, so the user can choose.
        do {
            _ = try MTZColumnDetector.detect(in: f)
        } catch let e as MTZError {
            #expect("\(e)".contains("FMINE"), "\(e)")
            #expect("\(e)".contains("§2.1") || "\(e)".contains("no indication"),
                    "the refusal should say why")
        } catch {
            Issue.record("wrong error type")
        }
    }

    /// Asking for a map the file does not contain must report that, not
    /// substitute a different map. Substitution IS the trap.
    @Test("a missing kind is reported rather than substituted")
    func missingKindNotSubstituted() {
        // 2mFo-DFc only — no difference map present.
        let f = Self.file([
            ("H", "H"), ("K", "H"), ("L", "H"),
            ("FWT", "F"), ("PHWT", "P"),
        ])
        #expect(throws: MTZError.self) {
            _ = try MTZColumnDetector.detect(in: f, wanting: .difference)
        }
        // The one that IS present still works.
        #expect(throws: Never.self) {
            _ = try MTZColumnDetector.detect(in: f, wanting: .twoFoFc)
        }
    }

    /// Two conventional pairs of the SAME kind have no basis for preference
    /// beyond which the author happened to list first, so that case is
    /// refused. Preference between different KINDS is legitimate and is not.
    @Test("two pairs of the same kind are ambiguous and refused")
    func ambiguityIsRefused() {
        // PHENIX sometimes writes both FWT/PHWT and 2FOFCWT/PH2FOFCWT.
        let f = Self.file([
            ("H", "H"), ("K", "H"), ("L", "H"),
            ("FWT", "F"), ("PHWT", "P"),
            ("2FOFCWT", "F"), ("PH2FOFCWT", "P"),
        ])
        #expect(MTZColumnDetector.candidates(in: f).count == 2)
        do {
            _ = try MTZColumnDetector.detect(in: f, wanting: .twoFoFc)
            Issue.record("an ambiguous file was resolved silently")
        } catch let e as MTZError {
            guard case .ambiguous(let c) = e else {
                Issue.record("wrong error: \(e)"); return
            }
            #expect(c.count == 2)
            #expect("\(e)".contains("Choose one explicitly"), "\(e)")
        } catch {
            Issue.record("wrong error type")
        }
    }

    /// A column named FWT that is not an amplitude must not be read as one.
    /// Without the type check, a label collision would reintroduce the trap.
    @Test("column types are checked, not just labels")
    func typesAreChecked() {
        let f = Self.file([
            ("H", "H"), ("K", "H"), ("L", "H"),
            ("FWT", "Q"), ("PHWT", "P"),       // FWT typed as a sigma
        ])
        #expect(MTZColumnDetector.candidates(in: f).isEmpty,
                "a mistyped FWT was accepted as an amplitude")
    }

    @Test("detection is case-insensitive on labels")
    func caseInsensitive() throws {
        let f = Self.file([
            ("H", "H"), ("K", "H"), ("L", "H"),
            ("fwt", "F"), ("phwt", "P"),
        ])
        let pair = try MTZColumnDetector.detect(in: f)
        #expect(pair.kind == .twoFoFc)
    }

    /// The choice must be STATEABLE, because §2.1 requires it to be stated and
    /// frozen: "Auto-detect conventional PHENIX/REFMAC column names, state the
    /// choice, freeze it." A choice nobody sees is a choice nobody can check.
    @Test("the choice describes itself for the frozen record")
    func choiceIsStateable() throws {
        let pair = try MTZColumnDetector.detect(in: Self.file(Self.phenix))
        #expect(pair.convention == "PHENIX/REFMAC")
        let line = pair.describe(resolution: 1.9, gridSpacing: 0.63)
        // §2.1's example shape: FWT/PHWT → 2mFo-DFc, 1.9 Å, grid 0.6 Å
        #expect(line.hasPrefix("FWT/PHWT → 2mFo-DFc"), "\(line)")
        #expect(line.contains("grid"))
    }

    @Test("grid spacing is a third of the resolution, and says so")
    func gridSpacing() {
        #expect(abs(MTZColumnDetector.gridSpacing(forResolution: 3.0) - 1.0) < 1e-5)
        #expect(abs(MTZColumnDetector.gridSpacing(forResolution: 1.5) - 0.5) < 1e-5)
        // Finer sampling on request.
        #expect(abs(MTZColumnDetector.gridSpacing(forResolution: 3.0,
                                                  sampling: 4) - 0.75) < 1e-5)
        // Degenerate input does not produce a nonsense grid.
        #expect(MTZColumnDetector.gridSpacing(forResolution: 0) == 0)
        #expect(MTZColumnDetector.gridSpacing(forResolution: -1) == 0)
    }

    /// Every known pairing must be internally consistent, or the closed table
    /// itself becomes a source of the error it exists to prevent.
    @Test("the known table is well formed")
    func tableIsWellFormed() {
        for p in ColumnPairing.known {
            #expect(!p.amplitude.isEmpty)
            #expect(!p.phase.isEmpty)
            #expect(p.amplitude != p.phase)
            #expect(!p.convention.isEmpty, "\(p.amplitude) has no convention")
        }
        // No amplitude label appears twice: a duplicate would make detection
        // depend on table order.
        let amps = ColumnPairing.known.map(\.amplitude)
        #expect(Set(amps).count == amps.count, "duplicate amplitude labels")
    }
}
