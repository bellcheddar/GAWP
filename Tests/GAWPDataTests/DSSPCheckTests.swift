import Testing
import Foundation
@testable import GAWPData

@Suite("DSSP on a known fold")
struct DSSPCheckTests {

    /// Ubiquitin's fold is textbook: a **five-stranded mixed β-sheet** wrapped
    /// around one α-helix, with a short 3-10 helix and a flexible C-terminal
    /// tail. Any secondary-structure assignment that does not find the sheet
    /// is wrong, and the cartoon that renders from it will show tubes where
    /// the sheet should be — which is exactly what the first GAWP cartoon of
    /// 1UBQ looked like next to PyMOL's.
    @Test("1UBQ has a helix and a five-stranded sheet")
    func ubiquitinFold() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let s = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1ubq.cif"))
        let ss = DSSP.assign(s)

        var helix = 0, strand = 0, other = 0
        for kind in ss.codes {
            switch kind {
            case .alphaHelix, .helix310, .piHelix: helix += 1
            case .betaStrand, .isolatedBridge: strand += 1
            default: other += 1
            }
        }
        let summary = "helix \(helix), strand \(strand), other \(other)"

        // The α-helix is residues 23–34: about a dozen residues.
        #expect(helix >= 8, "too little helix — \(summary)")
        // The sheet is five strands totalling roughly 25 residues. Anything
        // near zero means the sheet was not found at all.
        #expect(strand >= 15, "the β-sheet was not found — \(summary)")
        // And it is not assigning everything as structure either.
        #expect(other > 10, "implausibly little loop — \(summary)")
    }
}
