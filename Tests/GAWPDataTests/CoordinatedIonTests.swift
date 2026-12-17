import Testing
import Foundation
@testable import GAWPData

/// **THE STIPPLE WAS OVER THE POINT OF THE STRUCTURE.**
///
/// `ModelHonesty.additives` is a list of three-letter codes, and a code
/// cannot tell a buffer salt from a selectivity filter. See
/// `ModelHonesty.coordinatedIons` for the measurements these pin.
@Suite("a coordinated ion is not a crystallisation additive")
struct CoordinatedIonTests {

    static func load(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    static func stippled(_ s: Structure) -> [String] {
        ModelHonesty.analyse(s)
            .filter { $0.flags.contains(.crystallisationAdditive) }
            .map { s.residues[$0.residueIndex].compID }
    }

    @Test("KcsA's three potassiums are the filter, not the drop")
    func kcsa() throws {
        let s = try Self.load("1bl8")
        let ks = Self.stippled(s).filter { $0 == "K" }
        let why = "1BL8's potassiums ARE the selectivity filter — two of "
            + "them have seven and eight protein contacts and the third "
            + "sits 3.30 Å away in the same pathway — and \(ks.count) "
            + "still carry the crystallisation-additive stipple"
        #expect(ks.isEmpty, "\(why)")
    }

    @Test("a zinc finger's zinc is not an additive", arguments:
            ["1chc", "1fbv", "2f6j"])
    func zincFingers(_ name: String) throws {
        let s = try Self.load(name)
        let zn = Self.stippled(s).filter { $0 == "ZN" }
        let why = "\(name) is a zinc finger and \(zn.count) of its zincs "
            + "are annotated as something added to the crystallisation drop"
        #expect(zn.isEmpty, "\(why)")
    }

    @Test("subtilisin's structural calcium and sodium are spared")
    func subtilisin() throws {
        let s = try Self.load("1sup")
        let ions = Self.stippled(s).filter { $0 == "CA" || $0 == "NA" }
        let why = "1sup's Ca and Na sites are coordinated by seven and "
            + "five protein atoms"
        #expect(ions.isEmpty, "\(why)")
    }

    /// **THE POSITIVE CONTROL, and it is the whole value of the change.**
    ///
    /// Sparing every ion would pass all four tests above and delete the
    /// feature. An ion the polymer does NOT hold must still be stippled.
    @Test("an uncoordinated ion is still flagged")
    func controlUncoordinated() throws {
        let s = try Self.load("1ehz")
        let mg = Self.stippled(s).filter { $0 == "MG" }
        let why = "1EHZ's magnesiums are mostly water-mediated — measured "
            + "0, 0, 2, 2 and 3 direct contacts — so most of them must "
            + "keep the flag, and \(mg.count) do"
        #expect(mg.count >= 3, "\(why)")
    }

    /// The other half of the control: the multi-atom additives are
    /// untouched by any of this, because the rule only looks at ions.
    @Test("glycerol and sulphate are untouched")
    func controlMolecules() throws {
        var seen = 0
        for name in ["1atp", "1hho", "2rh1", "5va2", "6lu7", "1n8z"] {
            guard let s = try? Self.load(name) else { continue }
            seen += Self.stippled(s).filter { $0.count == 3 }.count
        }
        let why = "no multi-atom additive was flagged anywhere in six "
            + "structures, so this control proves nothing"
        #expect(seen > 0, "\(why)")
    }
}
