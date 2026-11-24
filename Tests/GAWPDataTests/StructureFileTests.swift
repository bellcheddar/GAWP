import Testing
import Foundation
@testable import GAWPData

/// READING A STRUCTURE WHATEVER FORMAT IT IS IN.
///
/// `BinaryCIFReader` existed from the start and produced the same `Structure`
/// as the text reader. Nothing ever dispatched between them, so the app —
/// whose Info.plist **declared `.bcif` support** — called `MMCIFReader` on
/// every file and told the user a valid binary CIF "could not be read".
///
/// That is the worst shape a failure can take here: a working reader in the
/// tree, a file the program invited the user to open, and a message blaming
/// the file. Nothing in the code was broken; the two halves had simply never
/// been introduced, and no test looked.
@Suite("A structure file is read by format")
struct StructureFileTests {

    static func fixture(_ name: String, in dir: String = "cif") -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(dir)/\(name)")
    }

    /// The two formats of the same entry must give the same structure.
    ///
    /// Equal counts rather than merely "both parsed": dispatching to a reader
    /// that returns an empty structure would satisfy a liveness check and
    /// lose the molecule.
    @Test("text and binary CIF of one entry agree")
    func formatsAgree() throws {
        let text = try StructureFile.read(contentsOf: Self.fixture("1ubq.cif"))
        let binary = try StructureFile.read(
            contentsOf: Self.fixture("1ubq.bcif"))
        #expect(text.atomCount > 0, "the text reader returned nothing")
        #expect(binary.atomCount == text.atomCount,
                "bcif \(binary.atomCount) atoms vs cif \(text.atomCount)")
        #expect(binary.residueCount == text.residueCount,
                "bcif \(binary.residueCount) residues vs \(text.residueCount)")
        #expect(binary.chains.count == text.chains.count)
    }

    /// AND THE BINARY PATH IS REALLY TAKEN.
    ///
    /// `MMCIFReader` on a `.bcif` throws, so this fails if the dispatch ever
    /// collapses back to calling it for everything — which is the exact state
    /// the app was in.
    @Test("a binary CIF is not fed to the text reader")
    func binaryNeedsItsOwnReader() {
        #expect(throws: (any Error).self) {
            _ = try MMCIFReader().read(contentsOf: Self.fixture("1ubq.bcif"))
        }
    }

    /// The declared extensions are the ones that actually work.
    ///
    /// `readableExtensions` is what the Info.plist should say. If it ever
    /// gained a format with no reader behind it, that is the bug this whole
    /// suite exists for, one layer further up.
    /// **EVERY DECLARED EXTENSION, READ — not a hard-coded list of which
    /// ones exist.**
    ///
    /// This asserted `!readableExtensions.contains("pdb")` with the message
    /// "legacy PDB is listed as readable and GAWP has no PDB reader", which
    /// was true and became the thing standing in the way when a reader was
    /// added. A test that names the formats has to be edited whenever the
    /// formats change, and will be edited by whoever is adding one — so it
    /// defends the old state rather than the property.
    ///
    /// The property is in the test's own name: every extension GAWP says it
    /// reads must read. That is now checked by OPENING ONE OF EACH, which
    /// also means a new format cannot be declared without committing a
    /// fixture for it.
    @Test("every readable extension has a reader behind it")
    func declaredExtensionsRead() throws {
        var unreadable: [String] = []
        for ext in StructureFile.readableExtensions {
            // `.mmcif` and `.ent` are spellings of formats whose fixture is
            // committed under the other name; the reader is reached by the
            // extension either way, which `PDBReaderTests` covers directly.
            let name = ext == "mmcif" ? "cif" : ext == "ent" ? "pdb" : ext
            let url = name == "pdb"
                ? Self.fixture("1ubq.pdb", in: "pdb")
                : Self.fixture("1ubq.\(name)")
            guard FileManager.default.fileExists(atPath: url.path) else {
                unreadable.append(".\(ext) — no fixture to read")
                continue
            }
            guard let s = try? StructureFile.read(contentsOf: url),
                  s.atomCount > 0 else {
                unreadable.append(".\(ext) — declared readable, read nothing")
                continue
            }
        }
        #expect(unreadable.isEmpty,
                "extensions GAWP says it reads and does not: \(unreadable)")
    }
}
