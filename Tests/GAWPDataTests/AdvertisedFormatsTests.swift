import Testing
import Foundation
@testable import GAWPData

/// **THE APP TOLD USERS IT READ `.pdb` AND IT DOES NOT.**
///
/// The empty state read `.cif · .mmcif · .pdb`, typed by hand, at the one
/// moment a user with nothing loaded is deciding what to drag in. A dropped
/// `.pdb` answers "could not be read". The support page on mdeller.com said
/// the same — I wrote it, from the app's own text rather than from the
/// reader.
///
/// `presentOpenPanel` had it right all along, and says why: offering an
/// extension the app cannot read is "the Info.plist's false claim repeated
/// at the one moment the user is choosing". Three places made the claim;
/// one of them was honest.
///
/// Found by writing one file of each advertised format and opening it,
/// which nothing had done: there is no `.pdb` fixture in the repo, so
/// nothing could have caught this.
@Suite("every advertised format can be read")
struct AdvertisedFormatsTests {

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// **The formats, and a committed file of each.** A claim with no
    /// fixture behind it is a claim nothing can check.
    static let advertised: [(format: String, fixture: String)] = [
        ("mmCIF", "fixtures/cif/1ubq.cif"),
        ("BinaryCIF", "fixtures/cif/1ubq.bcif"),
        ("CCP4 map", "fixtures/maps/1crn_calc.ccp4"),
        ("MTZ", "fixtures/maps/synthetic.mtz"),
        ("PyMOL", "fixtures/pml/figure3.pml"),
        ("DCD trajectory", "fixtures/traj/1ubq-3frames.dcd"),
    ]

    @Test("each advertised format has a fixture on disk")
    func fixturesExist() {
        var missing: [String] = []
        for a in Self.advertised
        where !FileManager.default.fileExists(
            atPath: Self.root.appendingPathComponent(a.fixture).path) {
            missing.append("\(a.format) — no \(a.fixture)")
        }
        #expect(missing.isEmpty,
                "advertised formats with nothing to test them on: \(missing)")
    }

    @Test("a structure fixture reads")
    func structuresRead() throws {
        for name in ["fixtures/cif/1ubq.cif", "fixtures/cif/1ubq.bcif"] {
            let s = try StructureFile.read(
                contentsOf: Self.root.appendingPathComponent(name))
            #expect(s.atomCount > 0, "\(name) read \(s.atomCount) atoms")
        }
    }

    @Test("the committed trajectory reads")
    func trajectoryReads() throws {
        let url = Self.root.appendingPathComponent(
            "fixtures/traj/1ubq-3frames.dcd")
        let traj = try DCDReader.read(Data(contentsOf: url))
        #expect(traj.frames.count == 3, "frames: \(traj.frames.count)")
        #expect(traj.atomCount == 660, "atoms: \(traj.atomCount)")
    }

    /// **`.pdb` IS NOT ADVERTISED, because it is not read.** If a reader is
    /// ever added, this test fails and the claims can go back — which is the
    /// right order.
    @Test("pdb is neither read nor claimed")
    func pdbIsNotClaimed() throws {
        #expect(!StructureFile.readableExtensions.contains("pdb"),
                "a PDB reader exists now, so the support page and the app's empty state should say so again")
        let support = try String(
            contentsOf: Self.root.appendingPathComponent(
                "resources/appstore/web/support.html"), encoding: .utf8)
        #expect(!support.contains("BinaryCIF, PDB"),
                "the support page claims PDB again")
    }

    /// **The app's empty state is taken FROM the reader**, not typed. That
    /// is what stops the two drifting a second time.
    @Test("the app lists the reader's own extensions")
    func emptyStateMatchesReader() throws {
        let src = try String(
            contentsOf: Self.root.appendingPathComponent(
                "Sources/GAWPApp/GAWPApp.swift"), encoding: .utf8)
        #expect(src.contains("StructureFile.readableExtensions"),
                "the app no longer takes its extension list from the reader")
        let code = src.components(separatedBy: "\n").filter {
            !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//")
        }.joined(separator: "\n")
        #expect(!code.contains("\".cif · .mmcif · .pdb\""),
                "the hand-typed extension list is back")
    }
}
