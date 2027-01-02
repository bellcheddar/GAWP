import Testing
import Foundation
@testable import GAWPData

/// `rename chain I to chain P` and `renumber chain I from 1`, 2027-01-01,
/// on 1ATP: chain E the kinase, chain I the 20-residue inhibitor peptide
/// numbered from 5.
@Suite("a chain's name and its numbering can change; what the file called them is kept")
struct RenamingTests {

    static func atp() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    static func residues(of chain: String, in s: Structure) -> Set<Int> {
        Set(s.residues.indices.filter {
            s.chains[s.residues[$0].chainIndex].authAsymID == chain
        })
    }

    @Test("a renamed chain is reached by its new name and not by its old one")
    func rename() throws {
        let s = try Self.atp()
        let before = Self.residues(of: "I", in: s)
        #expect(!before.isEmpty)
        let (out, said) = try Renaming.chain("I", to: "P", in: s)
        #expect(Self.residues(of: "P", in: out) == before)
        #expect(Self.residues(of: "I", in: out).isEmpty)
        // Nothing else moved.
        #expect(Self.residues(of: "E", in: out) == Self.residues(of: "E", in: s))
        #expect(out.atomCount == s.atomCount)
        #expect(said.contains("chain I is chain P"), "\(said)")
    }

    @Test("the file's name is kept, for everything looked up by it")
    func fileNameKept() throws {
        let s = try Self.atp()
        let (out, _) = try Renaming.chain("I", to: "P", in: s)
        for (i, c) in s.chains.enumerated() {
            #expect(out.fileChainID(i) == c.authAsymID)
        }
        #expect(out.fileChainName(said: "P") == "I")
        #expect(out.fileChainName(said: "E") == "E")
        #expect(out.renamed(fileChain: "I") == "P")
        #expect(out.renamed(fileChain: "E") == nil)
        // And through a second renaming: still the FILE's name.
        let (again, _) = try Renaming.chain("P", to: "Q", in: out)
        #expect(again.fileChainName(said: "Q") == "I")
        #expect(again.renamed(fileChain: "I") == "Q")
        // An untouched structure answers with what it has.
        #expect(s.fileChainName(said: "I") == "I")
        #expect(s.renamed(fileChain: "I") == nil)
    }

    @Test("a renaming that would hide a chain, or name nothing, is refused",
          arguments: [
            ("I", "E", "already a chain E"),
            ("Q", "Z", "no chain Q"),
            ("I", "I", "already"),
            ("I", "too-long", "letters"),
            ("I", "", "letters"),
          ])
    func renameRefused(from: String, to: String, why: String) throws {
        let s = try Self.atp()
        do {
            _ = try Renaming.chain(from, to: to, in: s)
            Issue.record("rename \(from) to '\(to)' was not refused")
        } catch let e as Renaming.Refusal {
            #expect(e.reason.contains(why), "\(e.reason)")
        }
    }

    @Test("renumbering is one shift: the lowest becomes the start and a gap stays a gap")
    func renumber() throws {
        let s = try Self.atp()
        let chain = Self.residues(of: "I", in: s)
        let numbered = chain.filter { s.residues[$0].authSeqID != nil }
        let low = try #require(numbered.compactMap { s.residues[$0].authSeqID }.min())
        let (out, said) = try Renaming.residues(chain, from: 1, in: s)
        for i in numbered {
            #expect(out.residues[i].authSeqID
                    == s.residues[i].authSeqID! - low + 1)
            // The file's number is what it was.
            #expect(out.fileSeqID(i) == s.residues[i].authSeqID)
        }
        // Every other residue is untouched.
        for i in s.residues.indices where !chain.contains(i) {
            #expect(out.residues[i].authSeqID == s.residues[i].authSeqID)
        }
        #expect(said.contains("moved by"), "\(said)")
        // A negative start is a number like any other.
        let (neg, _) = try Renaming.residues(chain, from: -5, in: s)
        #expect(numbered.compactMap { neg.residues[$0].authSeqID }.min() == -5)
    }

    @Test("a renumbering that lands on a residue it did not name is refused, the same way each run")
    func renumberCollides() throws {
        let s = try Self.atp()
        let e = Self.residues(of: "E", in: s)
        let part = e.filter {
            (15...40).contains(s.residues[$0].authSeqID ?? -1)
        }
        #expect(!part.isEmpty)
        var reasons = Set<String>()
        for _ in 0..<4 {
            do {
                _ = try Renaming.residues(part, from: 41, in: s)
                Issue.record("a colliding renumbering was not refused")
            } catch let r as Renaming.Refusal {
                reasons.insert(r.reason)
            }
        }
        #expect(reasons.count == 1, "\(reasons)")
        #expect(reasons.first?.contains("already has a residue") == true,
                "\(reasons)")
        // The same residues to somewhere free are moved.
        let (out, _) = try Renaming.residues(part, from: 1041, in: s)
        #expect(part.compactMap { out.residues[$0].authSeqID }.min() == 1041)
    }

    /// **THE INVARIANT THE FILE NAMES EXIST FOR.** KLIFS numbers a
    /// kinase by the deposited file. After the chain is renamed and
    /// renumbered, the same positions must land on the same residues —
    /// and would land on nothing, or on the wrong ones, read by the new
    /// names.
    @Test("a database position lands on the same residue after both")
    func lookupsSurvive() throws {
        let s = try Self.atp()
        let positions = [
            KlifsPosition(label: "III.17", residue: 72),
            KlifsPosition(label: "DFG.81", residue: 184),
            KlifsPosition(label: "g.l.4", residue: 52),
        ]
        let before = MotifGrouping.map(klifs: positions, in: s, chain: "E")
        #expect(!before.isEmpty)
        let (renamed, _) = try Renaming.chain("E", to: "K", in: s)
        let (both, _) = try Renaming.residues(
            Self.residues(of: "K", in: renamed), from: 1001, in: renamed)
        // Still asked for by the file's chain, still the file's numbers.
        let after = MotifGrouping.map(klifs: positions, in: both, chain: "E")
        #expect(after == before)
        // The positive control: read by what the script now calls them,
        // the lookup finds nothing, which is the defect this prevents.
        var naive: [Int: Int] = [:]
        for (i, r) in both.residues.enumerated() {
            if let n = r.authSeqID,
               both.chains[r.chainIndex].authAsymID == "E" { naive[n] = i }
        }
        #expect(naive[72] == nil)
    }
}
