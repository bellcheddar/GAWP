import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

/// **SEVEN SELECTIONS THE OTHER VIEWERS HAVE WORDS FOR**, 2026-12-31:
/// the donors and the acceptors, the carboxylates, the first atom of each
/// residue, residues by how many atoms they have, what is bonded to
/// something, one bond further out, and up to whole residues.
///
/// The counts on 1ATP are the file's, taken with `awk` and written in
/// BENCHMARKS.md beside the commands: 462 residues, 891 atoms in residues
/// of more than nine atoms, 193 in residues of fewer than five, 141
/// carboxylate atoms.
private func fixture(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/cif/\(name)"))
}

private func atoms(_ phrase: String, in s: Structure) throws -> [Int] {
    let o = try #require(try Canon.parse("select \(phrase)").object)
    return try SelectionEngine(structure: s).resolve(o).atomIndices
}

private func reads(_ said: String) throws -> String {
    if let foreign = try ForeignCommand.read(said) {
        return foreign.sentences
            .map { (try? Canon.parse($0).render()) ?? $0 }
            .joined(separator: " ; ")
    }
    return try Canon.parse(said).render()
}

/// How many atoms the selection holds after a script.
private func selected(after script: [String], in s: Structure) throws -> Int {
    let answer = try #require(CountDispatch.evaluate(
        try Canon.parse("count atoms in selection"), in: s,
        after: try script.map { try Canon.parse($0) }))
    return try #require(Int(answer.sentence.split(separator: " ").first ?? ""),
                        "it says \(answer.sentence)")
}

@Suite("donors, acceptors and carboxylates")
struct ChemistrySelectionTests {
    @Test("the carboxylates are the carbon and two oxygens of each")
    func carboxylates() throws {
        let s = try fixture("1atp.cif")
        let got = try atoms("the carboxylates", in: s)
        #expect(got.count == 141, "\(got.count) atoms")
        let allowed: [String: Set<String>] = [
            "ASP": ["CG", "OD1", "OD2", "C", "O", "OXT"],
            "GLU": ["CD", "OE1", "OE2", "C", "O", "OXT"],
        ]
        for a in got {
            let r = s.residue(ofAtom: a)
            let name = s.atomName(a)
            let ok = allowed[r.compID]?.contains(name)
                ?? ["C", "O", "OXT"].contains(name)
            #expect(ok, "\(r.compID) \(name) is not a carboxylate atom")
        }
        // Three to a group.
        #expect(got.count % 3 == 0)
        // The ligand's are not claimed: its chemistry is not read.
        let ligand = Set(try atoms("the ligand", in: s))
        #expect(got.allSatisfy { !ligand.contains($0) })
    }

    @Test("a donor is what the hydrogen-bond finder donates from")
    func donorsAndAcceptors() throws {
        let s = try fixture("1atp.cif")
        let d = Set(try atoms("the donors", in: s))
        let a = Set(try atoms("the acceptors", in: s))
        #expect(!d.isEmpty && !a.isEmpty)
        #expect(d != a)

        func atom(_ comp: String, _ name: String) throws -> Int {
            try #require((0..<s.atomCount).first {
                s.residue(ofAtom: $0).compID == comp && s.atomName($0) == name
            }, "no \(comp) \(name) in the fixture")
        }
        // A lysine's NZ gives and does not take; an aspartate's OD1 takes
        // and does not give; a backbone N gives, except proline's; a
        // backbone O takes; water does both.
        let nz = try atom("LYS", "NZ")
        #expect(d.contains(nz) && !a.contains(nz))
        let od1 = try atom("ASP", "OD1")
        #expect(a.contains(od1) && !d.contains(od1))
        #expect(d.contains(try atom("ALA", "N")))
        #expect(!d.contains(try atom("PRO", "N")))
        #expect(a.contains(try atom("ALA", "O")))
        let water = try atom("HOH", "O")
        #expect(d.contains(water) && a.contains(water))
        // No carbon is either.
        #expect(d.union(a).allSatisfy { s.atoms.elementZ[$0] != 6 })

        // And every bond the finder reports is from one to the other.
        let everything = s.selection { _ in true }
        let bonds = Measure.hydrogenBonds(s, between: everything,
                                          and: everything).pairs
        #expect(bonds.count > 100, "\(bonds.count) hydrogen bonds found")
        for p in bonds {
            #expect((d.contains(p.a) && a.contains(p.b))
                        || (d.contains(p.b) && a.contains(p.a)),
                    "bond \(p.a)–\(p.b) is not donor to acceptor")
        }
    }

    @Test("the two join with `and`, on either side")
    func union() throws {
        let s = try fixture("1atp.cif")
        let d = Set(try atoms("the donors", in: s))
        let a = Set(try atoms("the acceptors", in: s))
        let both = try atoms("the donors and the acceptors", in: s)
        #expect(Set(both) == d.union(a))
        // On the right of the `and`, where a literal name could not stand.
        let ligand = Set(try atoms("the ligand", in: s))
        let right = try atoms("the ligand and the donors", in: s)
        #expect(Set(right) == ligand.union(d))
    }
}

@Suite("residues by how many atoms they have")
struct AtomCountFilterTests {
    @Test("the counts are the file's")
    func counts() throws {
        let s = try fixture("1atp.cif")
        #expect(try atoms("residues with atom count above 9", in: s).count == 891)
        #expect(try atoms("residues with atom count below 5", in: s).count == 193)
        #expect(try atoms("atoms with atom count above 9", in: s).count == 891)
        // Waters and the two manganese ions.
        #expect(try atoms("residues with atom count below 2", in: s).count == 105)
    }

    /// The clause was a decoration before it was a filter, and a
    /// decoration narrows nothing: every threshold selected everything.
    @Test("a threshold nothing reaches selects nothing")
    func control() throws {
        let s = try fixture("1atp.cif")
        #expect(try atoms("residues with atom count above 9000", in: s).isEmpty)
        #expect(try atoms("residues with atom count below 1", in: s).isEmpty)
        #expect(try atoms("residues with atom count above 0", in: s).count
                    == s.atomCount)
    }

    /// Any two words before a comparator are a property's name. One
    /// nobody has is refused by the engine, by name; it was a decoration,
    /// and `select residues with banana count above 9` selected the whole
    /// structure.
    @Test("a property nobody has is refused, not waved through")
    func unknownProperty() throws {
        let s = try fixture("1atp.cif")
        for phrase in ["residues with banana count above 9",
                       "residues with heavy atoms above 9"] {
            do {
                let got = try atoms(phrase, in: s)
                Issue.record("`\(phrase)` selected \(got.count) atoms")
            } catch {
                #expect("\(error)".contains("carries no"), "it said: \(error)")
            }
        }
        // And the decorations that begin with `with` are still decorations.
        #expect(try Canon.parse("show the ligand with yellow carbons")
                    .render() == "show the ligand with yellow carbons")
        #expect(try Canon.parse("show the protein as cartoon with shadows")
                    .render() == "show the protein as cartoon with shadows")
    }

    @Test("every way of saying it is the filter", arguments: [
        ("select the residues with 10 or more atoms",
         "select the residues with atom count above 9"),
        ("select residues with at least 10 atoms",
         "select residues with atom count above 9"),
        ("select residues with more than 10 atoms",
         "select residues with atom count above 10"),
        ("select residues with fewer than 5 atoms",
         "select residues with atom count below 5"),
        ("select residues with 4 or fewer atoms",
         "select residues with atom count below 5"),
        ("select residues with at most 4 atoms",
         "select residues with atom count below 5"),
        ("select ::num_atoms>=10", "select atoms with atom count above 9"),
        ("select ::num_atoms>10", "select atoms with atom count above 10"),
        ("select ::num_atoms<=4", "select atoms with atom count below 5"),
        ("select ::num_atoms<5", "select atoms with atom count below 5"),
        ("show the residues with at least 20 atoms as sticks",
         "show the residues with atom count above 19 as sticks"),
    ])
    func spellings(said: String, want: String) throws {
        let got = try reads(said)
        #expect(got == want, "\(said) reads as \(got)")
    }

    @Test("another residue attribute is still refused, by name")
    func refused() {
        #expect(throws: ForeignLineRefused.self) {
            _ = try ForeignCommand.read("select ::foo>3")
        }
    }
}

@Suite("the first of something in each of something")
struct InEachTests {
    @Test("the first atom of each residue is one atom a residue, and its first")
    func firstAtom() throws {
        let s = try fixture("1atp.cif")
        let occupied = s.residues.filter { !$0.atoms.isEmpty }
        let first = try atoms("the first atom of each residue", in: s)
        #expect(first.count == occupied.count,
                "\(first.count) atoms, \(occupied.count) residues")
        #expect(first.count == 462)
        #expect(Set(first) == Set(occupied.map { $0.atoms.lowerBound }))
        let last = try atoms("the last atom of each residue", in: s)
        #expect(Set(last) == Set(occupied.map { $0.atoms.upperBound - 1 }))
        #expect(Set(first) != Set(last))
    }

    @Test("a number is taken in each, and a short residue gives what it has")
    func firstTwo() throws {
        let s = try fixture("1atp.cif")
        let want = s.residues.reduce(0) { $0 + min(2, $1.atoms.count) }
        #expect(try atoms("the first 2 atoms of each residue", in: s).count
                    == want)
    }

    /// 1ATP has two chains, E and I, and the file keeps them as seven
    /// pieces. Grouped on the pieces this was twelve atoms.
    @Test("a chain is the author's, not one of the file's pieces of it")
    func authorChains() throws {
        let s = try fixture("1atp.cif")
        let last = try atoms("the last 2 atoms of every chain", in: s)
        #expect(last.count == 4, "\(last.count) atoms")
        let names = Set(last.map {
            s.chains[s.residues[Int(s.atoms.residueIndex[$0])].chainIndex]
                .authAsymID
        })
        #expect(names == ["E", "I"])
    }

    @Test("the group can be a chain, and the thing a residue")
    func perChain() throws {
        let s = try fixture("1hvr.cif")
        let first = try atoms("the first residue of each chain", in: s)
        let residues = Set(first.map { Int(s.atoms.residueIndex[$0]) })
        let chains = Set(residues.map { s.residues[$0].chainIndex })
        #expect(residues.count == chains.count,
                "\(residues.count) residues in \(chains.count) chains")
        #expect(chains.count >= 2)
        // Whole residues.
        for r in residues {
            #expect(s.residues[r].atoms.allSatisfy(first.contains))
        }
    }

    @Test("a filter after it still narrows")
    func narrowed() throws {
        let s = try fixture("1atp.cif")
        let inI = try atoms("the first atom of each residue in chain I", in: s)
        let all = try atoms("the first atom of each residue", in: s)
        let chainI = Set(try atoms("chain I", in: s))
        #expect(Set(inI) == Set(all).intersection(chainI))
        #expect(!inI.isEmpty && inI.count < all.count)
    }

    /// Without a count the words pass everything, which is what they say.
    @Test("`atoms in each residue` is the atoms")
    func noCount() throws {
        let s = try fixture("1atp.cif")
        #expect(try atoms("atoms in each residue", in: s).count == s.atomCount)
    }
}

@Suite("bonded to it, one bond further, and up to whole residues")
struct BondedSelectionTests {
    @Test("each is a sentence GAWP already had", arguments: [
        ("select the neighbors of the ligand",
         "select atoms within 2 Å of the ligand not in the ligand"),
        ("select the neighbours of chain I",
         "select atoms within 2 Å of chain I not in chain I"),
        ("select atoms bonded to the ligand",
         "select atoms within 2 Å of the ligand not in the ligand"),
        ("select neighbor resn ATP",
         "select atoms within 2 Å of ATP not in ATP"),
        ("extend the selection by one bond",
         "select atoms within 2 Å of the selection"),
        ("broaden the selection", "select residues in selection"),
    ])
    func spellings(said: String, want: String) throws {
        let got = try reads(said)
        #expect(got == want, "\(said) reads as \(got)")
    }

    /// The 2 Å the PyMOL reader chose for `neighbor` and `bound_to`,
    /// against the bond table: for an alpha carbon they are the same
    /// atoms.
    @Test("one bond out from an alpha carbon is its bonded neighbours")
    func oneBond() throws {
        let s = try fixture("1atp.cif")
        let start = "select atoms named CA in residue 100 of chain E"
        let ca = try #require(
            try atoms("atoms named CA in residue 100 of chain E", in: s).first)
        let bonded = BondInference.infer(s).neighbours(of: ca)
        #expect(bonded.count >= 2, "\(bonded.count) bonds to the CA")
        #expect(try selected(after: [start], in: s) == 1)
        #expect(try selected(
            after: [start, "select atoms within 2 Å of the selection"],
            in: s) == 1 + bonded.count)
    }

    @Test("broadening one atom gives its residue")
    func broaden() throws {
        let s = try fixture("1atp.cif")
        let start = "select atoms named CA in residue 100 of chain E"
        let residue = try atoms("residue 100 of chain E", in: s)
        #expect(residue.count > 1)
        #expect(try selected(
            after: [start, "select residues in selection"],
            in: s) == residue.count)
        // `of` narrows and does not widen, which is why it is not the
        // sentence: the residues OF one atom are that atom.
        #expect(try selected(
            after: [start, "select residues of the selection"], in: s) == 1)
    }

    @Test("what is bonded to a thing is not the thing")
    func excludesItself() throws {
        let s = try fixture("1atp.cif")
        let ligand = Set(try atoms("the ligand", in: s))
        let near = try atoms(
            "atoms within 2 Å of the ligand not in the ligand", in: s)
        #expect(!near.isEmpty)
        #expect(near.allSatisfy { !ligand.contains($0) })
    }
}
