import Testing
import Foundation
@testable import GAWPData
@testable import GAWPGrammar

/// **THE RECORDED KLIFS ANSWERS CAN BE REPLAYED, 2027-01-01.**
///
/// `fixtures/recorded` has held KLIFS's two answers for 1ATP since the
/// connector was written, and `RecordedTransport` could not find either:
/// it matches a recording by the URL's last path component, and KLIFS is
/// asked by QUERY (`structures_pdb_list?pdb-codes=1atp`). So the one
/// annotation the app fetches on every load was the one the offline path
/// could not serve, and `MotifRegionsTests` read the file by name instead.
@Suite("KLIFS, as recorded")
struct RecordedKlifsTests {

    static var recorded: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/recorded")
    }

    @Test("a request keyed by its query finds its recording", arguments: [
        ("https://klifs.net/api/structures_pdb_list?pdb-codes=1atp",
         "klifs.structures.1atp.json"),
        ("https://klifs.net/api/interactions_match_residues?structure_ID=5902",
         "klifs.residues.5902.json"),
    ])
    func replay(_ url: String, _ file: String) async throws {
        let transport = RecordedTransport(directory: Self.recorded)
        let got = try await transport.get(URL(string: url)!, headers: [:])
        let want = try Data(
            contentsOf: Self.recorded.appendingPathComponent(file))
        #expect(got == want, "\(url) was answered with something else")
    }

    /// The positive control's other half: a kinase nobody recorded is an
    /// error that names what is there — not some other file's bytes.
    @Test("a request nobody recorded is refused, not answered with another")
    func unrecorded() async {
        let transport = RecordedTransport(directory: Self.recorded)
        await #expect(throws: (any Error).self) {
            _ = try await transport.get(
                URL(string: "https://klifs.net/api/structures_pdb_list"
                    + "?pdb-codes=9zzz")!, headers: [:])
        }
    }

    /// End to end, through the same function the app and the tool call:
    /// 1ATP's pocket maps residue for residue, and the glycine-rich loop
    /// is the six residues G-T-G-S-F-G at 50 to 55 of chain E.
    @Test("1ATP's motifs come back from the recording")
    func motifs() async throws {
        let root = Self.recorded.deletingLastPathComponent()
            .deletingLastPathComponent()
        let s = try StructureFile.read(contentsOf:
            root.appendingPathComponent("fixtures/cif/1atp.cif"))
        let got = await FamilyAnnotations.klifsMotifs(
            for: s, pdb: "1atp",
            transport: RecordedTransport(directory: Self.recorded))
        let motifs = try #require(got)
        #expect(motifs.count == 85)
        let loop = motifs.filter { $0.value == "glycine-rich loop" }.keys
            .map { s.residues[$0] }
        #expect(loop.map(\.compID).sorted()
                == ["GLY", "GLY", "GLY", "PHE", "SER", "THR"])
        #expect(Set(loop.map(\.authSeqID)) == Set(50...55))
    }

    /// One-letter sequence of what a phrase selects, in residue order —
    /// the answer itself, not a count of it.
    private func letters(_ s: Structure, _ phrase: String) throws -> String {
        let st = try Canon.parse("select \(phrase)")
        let sel = try SelectionEngine(structure: s)
            .resolve(try #require(st.object))
        var seen: [Int] = []
        for (r, residue) in s.residues.enumerated()
        where residue.atoms.contains(where: { sel.contains($0) }) {
            seen.append(r)
        }
        return String(seen.compactMap {
            Aligner.oneLetter(s.residues[$0].compID)
        })
    }

    /// **`select the DFG motif`, the sentence `MotifNames` was written
    /// for.** KLIFS stores four positions as `xDFG`; the motif is the last
    /// three. On 1ATP that is Asp184-Phe185-Gly186, and the residue before
    /// them is Thr183.
    @Test("the DFG motif is the three, and xDFG is KLIFS's four")
    func dfg() async throws {
        let root = Self.recorded.deletingLastPathComponent()
            .deletingLastPathComponent()
        var s = try StructureFile.read(contentsOf:
            root.appendingPathComponent("fixtures/cif/1atp.cif"))
        // Without the annotation the phrase is refused, and says why.
        #expect(throws: (any Error).self) {
            _ = try letters(s, "the DFG motif")
        }
        s.motifs = try #require(await FamilyAnnotations.klifsMotifs(
            for: s, pdb: "1atp",
            transport: RecordedTransport(directory: Self.recorded)))
        #expect(try letters(s, "the DFG motif") == "DFG")
        #expect(try letters(s, "the xDFG motif") == "TDFG")
        #expect(try letters(s, "the glycine-rich loop") == "GTGSFG")
    }
}
