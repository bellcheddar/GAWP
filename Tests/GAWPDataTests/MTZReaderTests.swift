import Testing
import Foundation
@testable import GAWPData

@Suite("Task 4.4 — reading an actual MTZ")
struct MTZReaderTests {

    /// **`MTZColumnDetector` has been thoroughly tested since Phase 4 began**
    /// — eight tests covering FWT/PHWT, DELFWT/PHDELWT, missing pairs,
    /// ambiguous pairs and column *types* rather than just labels.
    ///
    /// **Every one of them constructs an `MTZFile` by hand.** Nothing could
    /// read one, so the detector that makes "the wrong-column class of error
    /// impossible" could not be pointed at a file — which is the only place
    /// that class of error occurs.
    @Test("a real file reads")
    func fileReads() throws {
        let f = try MTZReaderTests.file()
        #expect(f.reflectionCount == 1286, "\(f.reflectionCount)")
        #expect(f.columns.count == 8, "\(f.columnLabels)")
        // 1CRN's own cell, so the fixture is a plausible crystal rather than
        // arbitrary numbers.
        #expect(abs(f.cellLengths.a - 40.96) < 0.01, "\(f.cellLengths.a)")
        #expect(abs(f.cellAngles.beta - 90.77) < 0.01, "\(f.cellAngles.beta)")
    }

    /// **The detector, finally pointed at bytes.** This is the acceptance:
    /// "FWT/PHWT detected and recorded".
    @Test("FWT/PHWT is detected from the file")
    func detectionFromFile() throws {
        let f = try MTZReaderTests.file()
        let choice = try MTZColumnDetector.detect(in: f, wanting: .twoFoFc)
        #expect(choice.amplitude == "FWT", "\(choice.amplitude)")
        #expect(choice.phase == "PHWT", "\(choice.phase)")

        // And the difference map is kept distinct, which is the half that
        // matters: showing a 2mFo-DFc map where the user asked for mFo-DFc
        // produces a figure that looks right and says the opposite thing.
        let diff = try MTZColumnDetector.detect(in: f, wanting: .difference)
        #expect(diff.amplitude == "DELFWT", "\(diff.amplitude)")
        #expect(diff.phase == "PHDELWT", "\(diff.phase)")
    }

    /// The choice describes itself, so it can enter the frozen record — task
    /// 4.4's "stated and frozen".
    @Test("the detected columns are recordable")
    func choiceIsRecordable() throws {
        let f = try MTZReaderTests.file()
        let choice = try MTZColumnDetector.detect(in: f, wanting: .twoFoFc)
        let text = choice.describe(resolution: f.resolutionRange.high,
                                   gridSpacing: nil)
        #expect(text.contains("FWT"), "\(text)")
        #expect(text.contains("PHWT"), "\(text)")
    }

    /// **The header location is one-indexed and in WORDS**, which is two
    /// chances to be off by a factor of four and one to be off by one. All
    /// three are checked against the file's length rather than trusted.
    @Test("a corrupt header location is refused, not followed")
    func corruptHeaderRefused() throws {
        var data = try MTZReaderTests.data()
        // Point the header past the end of the file.
        let bogus = Int32(data.count)
        withUnsafeBytes(of: bogus.littleEndian) { raw in
            data.replaceSubrange(4..<8, with: raw)
        }
        #expect(throws: MTZError.self) { _ = try MTZReader().read(data) }
    }

    /// A file that is not an MTZ is refused by its stamp, not by failing
    /// later in a way that looks like a corrupt MTZ.
    @Test("a non-MTZ is refused by its stamp")
    func nonMTZRefused() {
        let notAnMTZ = Data("CCP4 or anything else at all".utf8)
            + Data(repeating: 0, count: 200)
        #expect(throws: MTZError.self) { _ = try MTZReader().read(notAnMTZ) }
    }

    /// The reflection table reads back the values that were written.
    @Test("the reflections are the reflections")
    func reflectionsRead() throws {
        let data = try MTZReaderTests.data()
        let f = try MTZReader().read(data)
        let rows = try MTZReader().reflections(data, columns: f.columns.count,
                                               count: f.reflectionCount)
        #expect(rows.count == 1286, "\(rows.count)")
        // H, K, L are integers held as floats; every row must have them.
        for row in rows.prefix(50) {
            #expect(row[0] == row[0].rounded(), "H is not integral: \(row[0])")
            #expect(row[3] > 0, "a zero amplitude: \(row[3])")
            #expect(row[4] >= 0 && row[4] <= 360, "phase \(row[4])")
        }
    }

    static func data() throws -> Data {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try Data(contentsOf: root
            .appendingPathComponent("fixtures/maps/synthetic.mtz"))
    }

    static func file() throws -> MTZFile {
        try MTZReader().read(data())
    }
}
