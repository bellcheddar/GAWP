import Testing
import Foundation
import simd
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

/// **A LABEL SAYS WHAT ITS STATEMENT ASKED FOR.**
///
/// Until 2026-12-30 the clause after a label's object was read by one
/// substring test — does it contain `names` — and everything else drew
/// the default label: `with their element`, `with their B-factor` and
/// `with residue name` were all the same picture, and all scored
/// *understood* because the object resolved. These hold the content, on
/// the fixture, against the atoms themselves.
@Suite("what a label says")
struct LabelContentTests {

    static func kinase() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    static func atoms(_ phrase: String, in s: Structure) throws -> [Int] {
        let st = try Canon.parse("show \(phrase)")
        let sel = try SelectionEngine(structure: s).resolve(
            try #require(st.object))
        return Array(sel.atomIndices)
    }

    @Test("each clause is read as the content it names", arguments: [
        ("label residue 72", LabelContent.residue(each: false)),
        ("label residues 70 to 73 with their names", .residue(each: true)),
        ("label atoms named CA with residue name", .residue(each: true)),
        ("label residues with name with number", .residue(each: true)),
        ("label the manganese ions with their element", .element),
        ("label ATP with their B-factor", .bFactor),
        ("label ATP by atom name", .atomName),
        ("label atoms in the ligand with their names", .atomName),
        ("label the chains with their chain", .chain),
        ("label residue 72 as catalytic lysine", .text("catalytic lysine")),
        ("label residue 72 as \"Catalytic Lys, K72\"",
         .text("Catalytic Lys, K72")),
    ])
    func contentIsRead(_ line: String, _ expected: LabelContent) throws {
        let st = try Canon.parse(line)
        #expect(LabelContent.read(st) == expected, "\(st.render())")
        // What was written reads back as the same content.
        let again = try Canon.parse(st.render())
        #expect(LabelContent.read(again) == expected,
                "`\(st.render())` read back as something else")
        // And the scene holds it under the key the drawing loops use.
        var scene = SceneState()
        _ = scene.apply(st)
        let key = try #require(scene.labelled.last)
        #expect(scene.labelContent[key] == expected)
    }

    /// The clause used to be dropped. It is refused, by the function both
    /// binaries ask before applying a statement.
    @Test("a clause that names no content is refused, not dropped",
          arguments: ["label residue 72 with wibble",
                      "label ATP with their charge",
                      "label the protein with outlines"])
    func unknownIsRefused(_ line: String) throws {
        let st = try Canon.parse(line)
        #expect(LabelContent.read(st) == nil)
        let why = try #require(UnknownClause.refusal(for: st))
        #expect(why.contains("not something a label can say"), "\(why)")
    }

    /// And a statement with no clause, or a clause that is read, is not.
    @Test("and a label that can be drawn is not refused", arguments: [
        "label residue 72", "label ATP with their element",
        "label residue 72 as catalytic lysine",
    ])
    func knownIsNotRefused(_ line: String) throws {
        #expect(UnknownClause.refusal(for: try Canon.parse(line)) == nil)
    }

    @Test("an element label is each atom's own element, at the atom")
    func elementPerAtom() throws {
        let s = try Self.kinase()
        let atoms = try Self.atoms("the manganese ions", in: s)
        #expect(atoms.count == 2, "the control: 1ATP has two")
        guard case .notes(let notes) = LabelContent.notes(
            .element, atoms: atoms, in: s) else {
            Issue.record("not notes"); return
        }
        #expect(notes.map(\.text) == ["MN", "MN"])
        for (note, i) in zip(notes, atoms) {
            let p = SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
            #expect(simd_length(note.position - p) < 1e-5)
        }
    }

    @Test("an atom-name label and a B-factor label read the atom table")
    func atomFields() throws {
        let s = try Self.kinase()
        let atoms = try Self.atoms("ATP", in: s)
        guard case .notes(let names) = LabelContent.notes(
            .atomName, atoms: atoms, in: s),
              case .notes(let bs) = LabelContent.notes(
            .bFactor, atoms: atoms, in: s) else {
            Issue.record("not notes"); return
        }
        #expect(names.count == atoms.count)
        #expect(names.map(\.text).contains("PG"))
        #expect(Set(names.map(\.text)).count == atoms.count,
                "ATP's atom names are distinct; these are not")
        #expect(bs.first?.text == String(format: "%.1f",
                                         s.atoms.bFactor[atoms[0]]))
        #expect(names.map(\.text) != bs.map(\.text),
                "two contents wrote the same labels")
    }

    /// 1ATP's chain table has several rows for author chain E. A label
    /// per row wrote `chain E` five times.
    @Test("a chain label is one per chain the author named")
    func chainPerAuthorChain() throws {
        let s = try Self.kinase()
        let atoms = try Self.atoms("atoms", in: s)
        guard case .notes(let notes) = LabelContent.notes(
            .chain, atoms: atoms, in: s) else {
            Issue.record("not notes"); return
        }
        #expect(notes.map(\.text) == ["chain E", "chain I"])
    }

    @Test("the author's words are written once, at the centre of the selection")
    func ownWords() throws {
        let s = try Self.kinase()
        let atoms = try Self.atoms("residue 72", in: s)
        guard case .notes(let notes) = LabelContent.notes(
            .text("catalytic lysine"), atoms: atoms, in: s) else {
            Issue.record("not notes"); return
        }
        #expect(notes.count == 1)
        #expect(notes.first?.text == "catalytic lysine")
    }

    @Test("more labels than a figure can carry are counted, not drawn")
    func tooMany() throws {
        let s = try Self.kinase()
        let atoms = try Self.atoms("the protein", in: s)
        #expect(LabelContent.notes(.element, atoms: atoms, in: s)
                    == .tooMany(atoms.count))
        // The residue label is not this function's to draw.
        #expect(LabelContent.notes(.residue(each: true), atoms: atoms, in: s)
                    == .residueLabels(each: true))
    }
}
