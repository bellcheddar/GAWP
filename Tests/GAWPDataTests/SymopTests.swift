import Testing
import simd
@testable import GAWPData
// `Canon` for the selection refusal's own sentence.
@testable import GAWPGrammar

/// **THE OPERATORS ARE REFERENCE DATA AND DO NOT COME FROM MEMORY.**
///
/// `SYMMETRY_MAPS.md` §1.1's crystallographic source is "space group + cell
/// → symops + lattice translations". GAWP reads the cell and the group name
/// from the file; no deposited mmCIF in the tree states its own operators,
/// so the expansion needs a table GAWP carries.
///
/// Marc chose gemmi over a hand-written subset on 2026-11-28, so
/// `scripts/make-spacegroup-table.py` generates the table from the IUCr
/// tables gemmi carries and the result is COMMITTED — tests read the Swift
/// file, never gemmi, so R7's no-network rule is untouched.
///
/// What these tests add is the checking the generator cannot do for itself:
/// the operators must parse, round-trip, and form a GROUP.
@Suite("space group operators")
struct SymopTests {

    @Test("the identity parses as the identity")
    func identity() throws {
        let op = try Symop.parse("x,y,z")
        #expect(op.isIdentity, "\(op.triplet)")
    }

    /// 1ATP's own group. Four operators, three of them with half-cell
    /// translations.
    @Test("P 21 21 21 has its four operators, however the name is spelled")
    func p212121() throws {
        for spelling in ["P 21 21 21", "P212121", "p 21 21 21"] {
            let ops = try Symop.operators(ofSpaceGroup: spelling)
            #expect(ops.count == 4, "\(spelling): \(ops.count) operator(s)")
            #expect(ops.filter(\.isIdentity).count == 1,
                    "\(spelling): \(ops.filter(\.isIdentity).count) identities")
        }
    }

    /// **A TRANSLATION IS AN EXACT RATIONAL.** `1/3` as a Double, multiplied
    /// out by a 3-fold axis, drifts — and a symmetry copy half an angstrom
    /// out of place reads as a real crystal contact.
    @Test("thirds stay exact")
    func thirdsAreExact() throws {
        let op = try Symop.parse("-y,x-y,z+2/3")
        #expect(op.translation[2] == Symop.Rational(8, 12),
                "2/3 became \(op.translation[2].num)/\(op.translation[2].den)")
        // Three applications of a 3-fold screw return to a whole cell.
        let thrice = op.composed(with: op).composed(with: op)
        #expect(thrice.translation[2].wrapped.num == 0,
                "three turns of a 3_2 screw left \(thrice.triplet)")
    }

    @Test("an operator prints back as the triplet it came from")
    func roundTrip() throws {
        for t in ["x,y,z", "-x+1/2,-y,z+1/2", "-x,y+1/2,-z", "y,x,-z"] {
            let op = try Symop.parse(t)
            #expect(op.triplet == t, "`\(t)` printed back as `\(op.triplet)`")
        }
    }

    /// **THE ONE INVARIANT THAT NEEDS NO SECOND COPY OF THE TABLE.** A space
    /// group's operators are closed under composition modulo lattice
    /// translations. A typo in a generated operator almost always breaks
    /// closure, so this checks the table against mathematics rather than
    /// against another table that could be wrong the same way.
    ///
    /// Run over every setting the table carries, not a sample: a table is
    /// exactly the kind of thing where the one entry nobody checked is the
    /// one that is wrong.
    @Test("every space group in the table is closed under composition")
    func everyGroupIsAGroup() throws {
        var checked = 0
        var failures: [String] = []
        for (name, triplets) in SpaceGroupTable.operators {
            let ops = try triplets.map { try Symop.parse($0) }
            let keys = Set(ops.map { canonical($0) })
            outer: for a in ops {
                for b in ops {
                    if !keys.contains(canonical(a.composed(with: b))) {
                        failures.append("\(name): \(a.triplet) ∘ \(b.triplet)")
                        break outer
                    }
                }
            }
            checked += 1
        }
        #expect(failures.isEmpty,
                "\(failures.count) of \(checked) settings are not closed: \(failures.prefix(3))")
        #expect(checked > 500, "only \(checked) settings checked")
    }

    /// A composed operator's identity, for set membership: the rotation part
    /// and the translation reduced into one cell.
    private func canonical(_ op: Symop) -> String {
        let r = (0..<3).map { i in
            (0..<3).map { j in String(Int(op.rows[i][j])) }.joined(separator: " ")
        }.joined(separator: " | ")
        let t = op.translation.map { "\($0.wrapped.num)/\($0.wrapped.den)" }
            .joined(separator: " ")
        return "\(r) + \(t)"
    }

    /// **AN UNKNOWN GROUP IS NAMED, never read as "no symmetry".** That is
    /// the silent wrong answer: a crystal silently treated as having one
    /// operator would show no mates and say nothing.
    @Test("a group the table lacks is refused by name")
    func unknownGroupIsLoud() throws {
        do {
            _ = try Symop.operators(ofSpaceGroup: "P 99 99 99")
            Issue.record("an unknown group resolved")
        } catch let e as SymopError {
            #expect(e.description.contains("P 99 99 99"), "\(e.description)")
            #expect(e.description.contains("no operators"), "\(e.description)")
        }
    }

    /// And a malformed triplet is refused rather than read as zeroes.
    @Test("a malformed operator is refused")
    func malformedIsRefused() throws {
        #expect(throws: SymopError.self) { try Symop.parse("x,y") }
        #expect(throws: SymopError.self) { try Symop.parse("x,y,q") }
    }

    /// **THE GROUPS THE FIXTURES ACTUALLY NEED**, resolved from the names
    /// the files state rather than from a spelling chosen here.
    @Test("every crystal fixture's own group name resolves")
    func fixtureGroupsResolve() throws {
        for id in ["1atp", "1crn", "1ubq", "1bna"] {
            let s = try VagueTermTests.structure(id)
            let name = try #require(s.spaceGroupName, "\(id) states no group")
            let ops = try Symop.operators(ofSpaceGroup: name)
            #expect(!ops.isEmpty, "\(id) (\(name)) expanded to nothing")
        }
    }
}

/// **SELECTING THE MATES IS REFUSED BY NAME, with the count.**
///
/// The word is in the vocabulary now, so a user who says it deserves better
/// than "not an atom selection": `SYMMETRY_MAPS.md` §1.2 is the reason —
/// an instance is a transform plus a label — and the number of mates is the
/// thing that makes the refusal useful rather than merely correct.
@Suite("a mate is not atoms, and the refusal says why")
struct SymmetryMateSelectionTests {

    @Test("selecting them is refused, and says how many there are")
    func selectingIsRefused() throws {
        let s = try VagueTermTests.structure("1atp")
        do {
            _ = try SelectionEngine(structure: s)
                .resolve(Canon.parse("select the symmetry mates").object!)
            Issue.record("the mates resolved to atoms")
        } catch let e as SelectionError {
            let said = e.description
            #expect(said.contains("8 of them"), "\(said)")
            #expect(said.contains("transform rather than atoms"), "\(said)")
        }
    }

    /// A file with no cell says so instead of claiming zero mates.
    @Test("a prediction's refusal does not claim a count it cannot have")
    func predictionRefusal() throws {
        let s = try VagueTermTests.structure("synth-pred")
        do {
            _ = try SelectionEngine(structure: s)
                .resolve(Canon.parse("select the symmetry mates").object!)
            Issue.record("a prediction resolved symmetry mates")
        } catch let e as SelectionError {
            #expect(e.description.contains("0 of them"),
                    "a model with no cell reported mates: \(e.description)")
        }
    }
}
