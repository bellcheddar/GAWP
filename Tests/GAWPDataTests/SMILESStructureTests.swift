import Testing
import Foundation
@testable import GAWPData

/// **A TYPED MOLECULE HAS TO BE A STRUCTURE LIKE ANY OTHER**, or every
/// verb downstream has a second case to handle.
@Suite("a SMILES becomes a structure", .serialized)
struct SMILESStructureTests {

    @Test("aspirin arrives with its atoms, a chain and a residue")
    func aspirin() throws {
        let s = try SMILES.structure("CC(=O)Oc1ccccc1C(=O)O")
        #expect(s.atomCount == 13, """
            aspirin is thirteen heavy atoms; the structure has \(s.atomCount)
            """)
        #expect(s.chains.count == 1, """
            a typed molecule is one chain; there are \(s.chains.count)
            """)
        #expect(s.residues.count == 1, """
            and one residue; there are \(s.residues.count)
            """)
        let residue = try #require(s.residues.first)
        #expect(residue.atoms.count == 13, """
            the residue has to own every atom, or a selection by residue \
            finds \(residue.atoms.count) of 13
            """)
    }

    @Test("it is a het group, so hiding the water does not hide it")
    func hetatm() throws {
        let s = try SMILES.structure("CCO")
        let het = (0..<s.atomCount).filter { s.atoms.isHetatm[$0] }
        #expect(het.count == s.atomCount, """
            a typed molecule is not part of a polymer, so every atom is \
            HETATM; \(het.count) of \(s.atomCount) are
            """)
    }

    @Test("the atoms are where the embedding put them")
    func coordinates() throws {
        let s = try SMILES.structure("CCO")
        var spread = 0.0
        for i in 0..<s.atomCount {
            for j in (i + 1)..<s.atomCount {
                let dx = Double(s.atoms.x[i] - s.atoms.x[j])
                let dy = Double(s.atoms.y[i] - s.atoms.y[j])
                let dz = Double(s.atoms.z[i] - s.atoms.z[j])
                spread = max(spread, (dx * dx + dy * dy + dz * dz).squareRoot())
            }
        }
        #expect(spread > 1.0 && spread < 10.0, """
            ethanol is about 2.4 A across; this one measures \
            \(String(format: "%.2f", spread)) A, which is either a heap of \
            atoms at the origin or not ethanol
            """)
    }

    @Test("the same string gives the same structure id")
    func stableID() throws {
        let a = try SMILES.structure("CCO")
        let b = try SMILES.structure("OCC")
        #expect(a.id == b.id, """
            two spellings of ethanol have to be one structure, or the same \
            molecule loads twice under two names: \(a.id) and \(b.id)
            """)
        #expect(a.id.hasPrefix("SMI"), """
            the id has to be distinguishable from a four-character \
            accession; it is \(a.id)
            """)
    }

    @Test("the element of each atom survived the round trip")
    func elements() throws {
        let s = try SMILES.structure("CCO")
        let z = (0..<s.atomCount).map { s.atoms.elementZ[$0] }.sorted()
        #expect(z == [6, 6, 8], """
            ethanol is two carbons and an oxygen; the structure says \(z)
            """)
    }
}

/// **THE CHAT BOX AND THE COMMAND BAR ARE THE SAME DOOR.**
///
/// Marc asked for SMILES in *"the chat and command window"*. They are not
/// two implementations — `submit` funnels both through `compile(); run()`
/// — but they ARE two front doors, and only one of them was looked at. The
/// risk is not the loading, it is `ChatRouting`: a line it reads as a
/// question never reaches the parser at all, and the reader gets an answer
/// about their molecule instead of their molecule.
@Suite("a SMILES typed into the chat box")
struct SMILESChatRoutingTests {

    private var verbs: Set<String> {
        ["load", "show", "colour", "hide", "select", "look", "turn"]
    }

    @Test("a SMILES line is a command, not a question")
    func routesAsCommand() {
        for line in ["load smiles CCO",
                     "load smiles CC(=O)Oc1ccccc1C(=O)O",
                     "load smiles c1ccccc1 as benzene"] {
            guard case .command(let text) = ChatRouting.route(line,
                                                              verbs: verbs)
            else {
                Issue.record("""
                    "\(line)" was routed to the model as a question, so it \
                    never reaches the parser and nothing is loaded
                    """)
                continue
            }
            #expect(text == line, """
                the line has to arrive at the parser exactly as typed, \
                brackets and case included: "\(text)"
                """)
        }
    }

    /// The brackets are the part most likely to break something, because
    /// `Parser.statement` refuses them everywhere else in the grammar.
    @Test("a question about a molecule is still a question")
    func questionsUnaffected() {
        guard case .question = ChatRouting.route("what is aspirin?",
                                                 verbs: verbs) else {
            Issue.record("a question stopped being routed to the model")
            return
        }
    }
}
