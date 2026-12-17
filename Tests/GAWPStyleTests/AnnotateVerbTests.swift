import Testing
import Foundation
import GAWPData
@testable import GAWPGrammar

@Suite("Task 4.8 — layer ④, the user's own assertion")
struct AnnotateVerbTests {

    /// **`ANNOTATION.md` §2 on why this layer is the one that matters:**
    ///
    /// > "A structural biologist's most valuable annotations are the ones they
    /// > worked out themselves, and no existing tool gives them anywhere to
    /// > live except a lab-book photo."
    ///
    /// The other three layers are computed — DSSP, a UniProt transfer, a
    /// PROSITE hit — so losing one costs time. **Layer ④ cannot be recomputed
    /// by anyone**, which is why it is the layer that has to survive.
    @Test("annotate parses and round-trips")
    func annotateParses() throws {
        let line = "annotate the ligand as the nucleotide pocket"
        let s = try Canon.parse(line)
        #expect(s.verb == .annotate, "\(s.verb)")
        #expect(s.render() == line, "\(s.render())")
        let name = s.modifiers.first { $0.kind == .asName }?.operands.first
        #expect(name == "the nucleotide pocket", "\(name ?? "nil")")
    }

    /// `note` and `assert` are what a user reaches for first; both mean
    /// annotate. §2 of `GRAMMAR.md` makes synonyms input-only, so they
    /// canonicalise away rather than becoming a second spelling in the script.
    @Test("note and assert canonicalise to annotate")
    func synonymsCanonicalise() throws {
        for input in ["note the ligand as the pocket",
                      "assert the ligand as the pocket"] {
            let s = try Canon.parse(input)
            #expect(s.verb == .annotate, "\(input) → \(s.verb)")
            #expect(s.render() == "annotate the ligand as the pocket",
                    "\(s.render())")
        }
    }

    /// **Frozen to AUTHOR chain and number, with the residue type recorded.**
    ///
    /// Internal indices would make the freeze worthless the moment the file
    /// is re-read, which is the one thing an assertion has to survive. The
    /// `expectedCompID` is what makes renumbering DETECTABLE rather than
    /// silent: `residuesThatNoLongerMatch` reports the residues whose type
    /// changed under them.
    @Test("an assertion detects renumbering under it")
    func renumberingIsDetectable() throws {
        let s = try AnnotateVerbTests.structure("1atp")
        // Assert over a residue that exists, and one that does not.
        let real = AssertedAnnotation(
            structureID: "1atp", text: "the nucleotide pocket",
            residues: [AssertedResidue(chain: "E", number: 355,
                                       expectedCompID: "ATP")])
        #expect(real.residuesThatNoLongerMatch(in: s).isEmpty,
                "a correct assertion was reported as drifted")

        let wrong = AssertedAnnotation(
            structureID: "1atp", text: "the nucleotide pocket",
            residues: [AssertedResidue(chain: "E", number: 355,
                                       expectedCompID: "GTP")])
        #expect(wrong.residuesThatNoLongerMatch(in: s).count == 1,
                "a residue that changed type was not detected")
    }

    /// Versioned: the previous text stays readable. That is what §2's
    /// "versioned" buys over a mutable note — a colleague can see the triad
    /// was called something else last month, and when it changed.
    @Test("revising keeps the earlier version")
    func revisionKeepsHistory() {
        var a = AssertedAnnotation(
            structureID: "1atp", text: "the pocket",
            residues: [AssertedResidue(chain: "E", number: 355)])
        #expect(a.version == 1, "\(a.version)")
        a.revise(text: "the nucleotide pocket",
                 residues: [AssertedResidue(chain: "E", number: 355)])
        #expect(a.version == 2, "\(a.version)")
        #expect(a.text == "the nucleotide pocket", "\(a.text)")
        #expect(a.history.first?.text == "the pocket",
                "the first version was overwritten")
    }

    /// Exportable and shareable: an `AnnotationSet` encodes and decodes, so
    /// a set survives save and load as a file of its own as well as inside a
    /// figure's embedded script.
    @Test("a set survives encoding")
    func setRoundTrips() throws {
        let set = AnnotationSet(annotations: [
            AssertedAnnotation(structureID: "1atp", text: "the pocket",
                               residues: [AssertedResidue(chain: "E",
                                                          number: 355)]),
        ])
        let back = try AnnotationSet.decoded(set.encoded())
        #expect(back == set, "an annotation set did not survive a round trip")
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }
}
