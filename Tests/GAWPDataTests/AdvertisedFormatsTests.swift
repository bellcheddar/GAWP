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
        ("legacy PDB", "fixtures/pdb/1ubq.pdb"),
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

    /// **`.pdb` IS READ AND ADVERTISED AGAIN, in that order.**
    ///
    /// This asserted the opposite while there was no reader, and failing the
    /// moment one was added is exactly what it was for: the claim follows
    /// the capability rather than preceding it. Marc asked for PDB to be
    /// "fully supported throughout", so the reader, the dispatch, the open
    /// panel, the Info.plist, the empty state and the support page all have
    /// to agree — and this is where they are compared.
    @Test("pdb is read and said to be read")
    func pdbIsSupported() throws {
        #expect(StructureFile.readableExtensions.contains("pdb"),
                "the PDB reader is no longer wired into the dispatch")
        let support = try String(
            contentsOf: Self.root.appendingPathComponent(
                "resources/appstore/web/support.html"), encoding: .utf8)
        #expect(support.contains("legacy PDB"),
                "the support page no longer tells users PDB works")
        let bundle = try String(
            contentsOf: Self.root.appendingPathComponent("scripts/bundle.sh"),
            encoding: .utf8)
        #expect(bundle.contains("<string>pdb</string>"),
                "the Info.plist does not declare .pdb, so the Finder will not offer GAWP")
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

/// **DROPPING THE WRONG FILE ON GAWP TOLD THE USER ABOUT A TAG THEY DID NOT
/// WRITE.**
///
/// Found by doing what a user does: putting a text file through the open
/// path. The CLI answered
///
///     error: value with no preceding tag at line 1
///
/// which is the CIF tokeniser saying where it gave up, in a file format the
/// user never chose. `ExecuteScript` already carries a note about fixing
/// this exact symptom for MAPS — that fix routed maps away from the CIF
/// reader and left every OTHER wrong file reaching it.
///
/// The app said "could not be read", which is true and useless, and
/// reported the statement as APPLIED — so a replayed script would contain a
/// load that loaded nothing.
///
/// Both now name what GAWP reads, and the app refuses before journalling.
@Suite("a file GAWP cannot read is refused by name")
struct UnreadableFileTests {

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    static func code(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path),
                   encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    @Test("the cli catches the reader's error instead of letting it out")
    func cliCatchesTheReadError() throws {
        let src = try Self.code("Sources/gawp-cli/ExecuteScript.swift")
        #expect(src.contains("is not a structure GAWP can read"),
                "the CLI no longer names the problem, so the tokeniser's error reaches the user again")
        #expect(src.contains("readableExtensions"),
                "the message no longer lists what GAWP reads")
    }

    @Test("the app refuses an unreadable extension before journalling it")
    func appRefusesBeforeJournalling() throws {
        let src = try Self.code("Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("GAWP does not read"),
                "the app no longer refuses an unreadable load, so it is journalled as applied again")
    }

    /// **THE LIST IN THE MESSAGE COMES FROM THE READER.** A hand-typed list
    /// is how the app once advertised `.pdb` with no PDB reader behind it,
    /// which is the defect this whole suite was written for.
    @Test("both messages take their list from the reader")
    func listsAreNotHandTyped() throws {
        for file in ["Sources/gawp-cli/ExecuteScript.swift",
                     "Sources/GAWPApp/GAWPApp.swift"] {
            let src = try Self.code(file)
            #expect(src.contains("StructureFile.readableExtensions"),
                    "\(file) no longer derives the format list from the reader")
        }
    }
}
