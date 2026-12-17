import Testing
import Foundation
@testable import GAWPData
@testable import GAWPGrammar

/// **A CLICK ON THE DEPICTION, ASSERTED AWAY FROM THE VIEW.**
///
/// Marc asked for the ligand panel's 2-D drawing to be clickable and chose
/// what a click does: the atom selected in the figure, and the interactions
/// it makes highlighted with it. The part worth checking is not that a
/// gesture fires — it is that a click on the γ-phosphate of 1ATP's ATP
/// names THAT phosphate and the residues it actually touches, which is a
/// question about a structure and a contact list and needs no window.
@Suite("a click on a depiction atom")
struct LigandClickTests {
    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    /// 1ATP: the catalytic subunit of PKA with ATP and two manganese.
    static func atpContacts(_ s: Structure) -> [Interactions.Contact] {
        var ligand = Selection(universe: s.atomCount)
        var environment = Selection(universe: s.atomCount)
        for a in 0..<s.atomCount {
            let r = s.residues[Int(s.atoms.residueIndex[a])]
            if r.compID == "ATP" { ligand.insert(a) }
            else if s.entities[r.entityID]?.type == .polymer {
                environment.insert(a)
            }
        }
        return Interactions.profile(s, subject: ligand,
                                    environment: environment)
            .flatMap { $0.contacts }
    }

    /// The sentence the click writes resolves to exactly the atom clicked.
    @Test("the phrase it writes selects one atom")
    func onePhrase() throws {
        let s = try Self.structure("1atp")
        let engine = SelectionEngine(structure: s)
        for name in ["PG", "PA", "N1", "C5'"] {
            let p = LigandClick.phrase(atomNamed: name, residue: 355,
                                       chain: "E")
            let n = try engine.resolve(Canon.parse("select \(p)").object!).count
            #expect(n == 1, "\(p) selected \(n), not one atom")
        }
    }

    /// **THE γ-PHOSPHATE'S OXYGENS, NOT ITS PHOSPHORUS.**
    ///
    /// Written first as a click on `PG` and it reported zero, which looked
    /// like broken matching and was chemistry: a hydrogen bond or a salt
    /// bridge is made by the phosphate's OXYGENS, and the phosphorus they
    /// surround touches nothing. Of ATP's 31 atoms, 16 carry a contact in
    /// 1ATP and `PG`, `PA` and `PB` are not among them.
    ///
    /// So this asserts on `O2G` — an oxygen of the phosphate PKA transfers,
    /// held by the catalytic machinery. If it ever reads zero the matching
    /// is broken, whatever the gesture does.
    @Test("the phosphate it touches names its partners")
    func partnersAreNamed() throws {
        let s = try Self.structure("1atp")
        let contacts = Self.atpContacts(s)
        #expect(!contacts.isEmpty, "no interactions were computed at all")
        let t = try #require(LigandClick.target(
            atomNamed: "O2G", residue: 355, chain: "E", in: s,
            contacts: contacts), "the O2G of ATP 355 E was not found")
        #expect(t.phrases.first == LigandClick.phrase(
            atomNamed: "O2G", residue: 355, chain: "E"),
            "the atom clicked is not the first phrase: \(t.phrases)")
        #expect(t.interactions > 0, """
            the γ-phosphate of ATP in PKA reported \(t.interactions) \
            interactions, which would leave a click highlighting nothing
            """)
        #expect(t.phrases.count > 1, """
            \(t.interactions) interactions and \(t.phrases.count) phrase: \
            the partners were counted and not named
            """)
        // Every partner phrase resolves, or the click writes a sentence
        // the engine will refuse in front of the reader.
        let engine = SelectionEngine(structure: s)
        for p in t.phrases {
            let n = try engine.resolve(Canon.parse("select \(p)").object!).count
            #expect(n > 0, "\(p) selected nothing")
        }
    }

    /// **AND AN ATOM THAT TOUCHES NOTHING SELECTS ITSELF.** Most of a
    /// bound ligand makes no interaction; a click there must select the
    /// atom and highlight nothing, not fall back to the whole ligand.
    @Test("an atom with no interactions still selects itself")
    func loneAtom() throws {
        let s = try Self.structure("1atp")
        let contacts = Self.atpContacts(s)
        var lone: LigandClick.Target?
        for name in ["PG", "PA", "PB", "C1'", "N3"] {
            if let t = LigandClick.target(atomNamed: name, residue: 355,
                                          chain: "E", in: s,
                                          contacts: contacts),
               t.interactions == 0 { lone = t; break }
        }
        let t = try #require(lone, """
            every atom tried makes an interaction, so this cannot tell \
            a lone atom from a touching one — pick another
            """)
        #expect(t.phrases.count == 1,
                "\(t.atomName) touches nothing and wrote \(t.phrases)")
        #expect(t.statement.hasPrefix("select atoms named "),
                "the statement was \(t.statement)")
    }

    /// A hydrogen in the dictionary that the file has not got. R2: say so,
    /// rather than selecting something else.
    @Test("an atom the file has not got refuses")
    func absentAtom() throws {
        let s = try Self.structure("1atp")
        #expect(LigandClick.target(atomNamed: "HZZ", residue: 355,
                                   chain: "E", in: s, contacts: []) == nil,
                "an atom that is not in the file returned a target")
    }
}
