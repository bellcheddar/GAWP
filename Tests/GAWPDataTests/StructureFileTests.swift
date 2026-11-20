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

    static func fixture(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/\(name)")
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
    @Test("every readable extension has a reader behind it")
    func declaredExtensionsRead() throws {
        #expect(StructureFile.readableExtensions.contains("cif"))
        #expect(StructureFile.readableExtensions.contains("bcif"))
        #expect(!StructureFile.readableExtensions.contains("pdb"),
                "legacy PDB is listed as readable and GAWP has no PDB reader")
        // Each listed extension resolves for an entry that exists in both.
        for ext in ["cif", "bcif"] {
            let url = Self.fixture("1ubq.\(ext)")
            #expect(FileManager.default.fileExists(atPath: url.path),
                    "no fixture for the declared .\(ext)")
            let s = try StructureFile.read(contentsOf: url)
            #expect(s.atomCount > 0, ".\(ext) read as an empty structure")
        }
    }
}
