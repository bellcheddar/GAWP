import Testing
import Foundation
@testable import GAWPData

@Suite("Asserted annotations · ANNOTATION.md §1 layer ④")
struct AssertedAnnotationTests {

    static func fixtureURL(_ rel: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif").appendingPathComponent(rel)
    }

    static func triad() -> AssertedAnnotation {
        AssertedAnnotation(
            structureID: "1ubq", frame: .author,
            text: "this is the catalytic triad",
            residues: [
                AssertedResidue(chain: "A", number: 23, expectedCompID: "ILE"),
                AssertedResidue(chain: "A", number: 45, expectedCompID: "PHE"),
            ],
            author: "a structural biologist")
    }

    /// THE ACCEPTANCE CRITERION: "survives save/load; shareable."
    @Test("an annotation set round-trips through its file format")
    func roundTrips() throws {
        var set = AnnotationSet(annotations: [Self.triad()])
        set.annotations[0].revise(
            text: "the catalytic triad, confirmed by mutagenesis",
            residues: Self.triad().residues)

        let data = try set.encoded()
        let back = try AnnotationSet.decoded(data)
        #expect(back == set, "the set did not survive save/load")
        #expect(back.annotations[0].version == 2)
        #expect(back.annotations[0].history.count == 2)
        #expect(back.annotations[0].text.contains("mutagenesis"))
    }

    /// §2: "versioned" means HISTORY, not a mutable field. A colleague must be
    /// able to see that the triad was called something else last month, and
    /// when it changed — that is the whole difference from a lab-book photo.
    @Test("a revision appends; the previous claim stays readable")
    func revisionIsHistory() {
        var a = Self.triad()
        let original = a.text
        a.revise(text: "actually only two of these are catalytic",
                 residues: [AssertedResidue(chain: "A", number: 23,
                                            expectedCompID: "ILE")])
        #expect(a.version == 2)
        #expect(a.history.count == 2)
        #expect(a.history[0].text == original,
                "the original claim was overwritten")
        #expect(a.history[0].residues.count == 2)
        #expect(a.residues.count == 1, "current should be the revision")
        // Versions are ordered and contiguous.
        #expect(a.history.map(\.version) == [1, 2])
    }

    /// THE ROT THIS FILE EXISTS TO PREVENT. An annotation says "Ser160 /
    /// Asp206 / His237". Those numbers are in SOME frame, and reopened against
    /// a construct numbered differently they point at three unrelated residues
    /// while still looking authoritative.
    @Test("an annotation records which numbering frame it used")
    func frameIsRecorded() throws {
        let authorFramed = Self.triad()
        #expect(authorFramed.frame == .author)
        // The frame survives the file, because an annotation that loses it is
        // the lab-book photo again in a different format.
        let data = try AnnotationSet(annotations: [authorFramed]).encoded()
        let back = try AnnotationSet.decoded(data)
        #expect(back.annotations[0].frame == .author)

        // And UniProt numbering is expressible, which is the most DURABLE
        // choice: it survives being reopened against a different construct of
        // the same protein.
        let uniprot = AssertedAnnotation(
            structureID: "1ubq", frame: .uniprot("P0CG48"),
            text: "the hydrophobic patch", residues: [])
        let d2 = try AnnotationSet(annotations: [uniprot]).encoded()
        #expect(try AnnotationSet.decoded(d2).annotations[0].frame
                == .uniprot("P0CG48"))
    }

    /// Rot must be DETECTABLE. If the residue at a recorded position is not
    /// the type the annotation expected, the annotation is about a different
    /// structure and must be able to say so.
    @Test("a mismatched residue type is detected")
    func rotIsDetectable() throws {
        let s = try MMCIFReader().read(contentsOf: Self.fixtureURL("1ubq.cif"))
        // Deliberately wrong: residue 23 of ubiquitin is not a tryptophan.
        let wrong = AssertedAnnotation(
            structureID: "1ubq", frame: .author,
            text: "a claim about the wrong structure",
            residues: [AssertedResidue(chain: "A", number: 23,
                                       expectedCompID: "TRP")])
        #expect(!wrong.residuesThatNoLongerMatch(in: s).isEmpty,
                "a wrong residue type went undetected")

        // An annotation with no expectations cannot be checked, and says
        // nothing rather than claiming validity.
        let silent = AssertedAnnotation(
            structureID: "1ubq", frame: .author, text: "no expectations",
            residues: [AssertedResidue(chain: "A", number: 23)])
        #expect(silent.residuesThatNoLongerMatch(in: s).isEmpty)
    }

    /// A UniProt- or scheme-numbered assertion cannot be checked against a
    /// file's intrinsic numbering without the resolver. Reporting "no
    /// mismatch" for one would be FALSE REASSURANCE, so it is skipped.
    @Test("an unresolvable frame is skipped, not passed")
    func unresolvableFrameIsNotReassuring() throws {
        let s = try MMCIFReader().read(contentsOf: Self.fixtureURL("1ubq.cif"))
        let uniprot = AssertedAnnotation(
            structureID: "1ubq", frame: .uniprot("P0CG48"),
            text: "claims in UniProt numbering",
            residues: [AssertedResidue(chain: "A", number: 9999,
                                       expectedCompID: "TRP")])
        // An absurd position with a wrong type returns nothing — because the
        // check does not APPLY, not because the annotation is sound. The
        // method name says "residues that no longer match", which is an
        // absence of evidence, not a validation.
        #expect(uniprot.residuesThatNoLongerMatch(in: s).isEmpty)
    }

    /// Deterministic bytes are not cosmetic: these files sit in a repo beside
    /// a paper, and a set whose bytes change when nothing changed produces
    /// diffs that hide the edits that matter.
    @Test("encoding is deterministic")
    func encodingIsStable() throws {
        let set = AnnotationSet(annotations: [Self.triad()])
        let a = try set.encoded()
        let b = try set.encoded()
        #expect(a == b, "two encodings of the same set differed")
        let text = String(decoding: a, as: UTF8.self)
        #expect(text.contains("catalytic triad"))
    }

    /// A future format must be REFUSED rather than misread. Guessing at a
    /// newer file's meaning is how institutional knowledge gets silently
    /// corrupted.
    @Test("a newer file format is refused")
    func futureFormatRefused() throws {
        var set = AnnotationSet(annotations: [Self.triad()])
        set.formatVersion = 99
        let data = try set.encoded()
        #expect(throws: AnnotationError.self) {
            _ = try AnnotationSet.decoded(data)
        }
    }

    @Test("an annotation always has a current version")
    func alwaysHasCurrent() {
        let a = AssertedAnnotation(structureID: "x", text: "t", residues: [])
        #expect(a.version == 1)
        #expect(a.history.count == 1)
        #expect(a.text == "t")
    }
}

/// **The freezing rules, which lived in `gawp-cli` and nowhere else.**
///
/// The model above was complete and tested from the day it was written. What
/// did not exist outside the CLI was the step that turns a selection into
/// one: author numbering, the unnumbered residue skipped and counted rather
/// than given a label-sequence number, and `expectedCompID` on every entry.
/// So `annotate the catalytic triad as the nucleophile elbow` worked in a
/// script and was invisible in the app — the model was reachable and the rule
/// was not.
@Suite("freezing a selection into an assertion")
struct AssertionFreezingTests {

    static func structure() throws -> Structure {
        try MMCIFReader().read(contentsOf:
            AssertedAnnotationTests.fixtureURL("1ubq.cif"))
    }

    /// Atoms of one residue, picked without the grammar — this bundle has no
    /// parser, and the rule under test is about freezing, not selecting.
    static func atoms(ofResidue r: Int, in s: Structure) -> [Int] {
        (0..<s.atomCount).filter { Int(s.atoms.residueIndex[$0]) == r }
    }

    @Test("a selection freezes to author-numbered residues with their types")
    func freezesToAuthorNumbers() throws {
        let s = try Self.structure()
        let sel = Selection(universe: s.atomCount,
                            atoms: Self.atoms(ofResidue: 9, in: s))
        let frozen = AssertedAnnotation.freeze(
            selection: sel, text: "the beta turn", in: s, structureID: "1UBQ")
        #expect(frozen.annotation.residues.count == 1,
                "froze \(frozen.annotation.residues.count) residues for one")
        #expect(frozen.annotation.residues.first?.number == s.residues[9].authSeqID,
                "the author number was not carried")
        #expect(frozen.annotation.residues.first?.expectedCompID == s.residues[9].compID,
                "no expected composition, so a renumbering would be silent")
        #expect(frozen.annotation.text == "the beta turn", "the text was lost")
        #expect(frozen.unnumbered == 0,
                "\(frozen.unnumbered) residues were reported unnumbered")
    }

    /// AND IT RESOLVES BACK. Freezing is half the job: the ribbon has to find
    /// the residues again to draw layer ④'s lane.
    @Test("a frozen annotation finds its residues again")
    func resolvesBack() throws {
        let s = try Self.structure()
        var atoms: [Int] = []
        for r in 9...13 { atoms += Self.atoms(ofResidue: r, in: s) }
        let a = AssertedAnnotation.freeze(
            selection: Selection(universe: s.atomCount, atoms: atoms),
            text: "the loop", in: s, structureID: "1UBQ").annotation
        #expect(a.residueIndices(in: s) == Set(9...13),
                "five residues froze, \(a.residueIndices(in: s).sorted()) came back")
    }

    /// AN ASSERTION OVER NOTHING IS RETURNED EMPTY, NOT HIDDEN. R2: the user
    /// believes they have recorded something and have not, and the caller has
    /// to be able to say so.
    @Test("an empty selection freezes to nothing")
    func emptyIsEmpty() throws {
        let s = try Self.structure()
        let frozen = AssertedAnnotation.freeze(
            selection: Selection(universe: s.atomCount, atoms: []),
            text: "nothing at all", in: s, structureID: "1UBQ")
        #expect(frozen.annotation.residues.isEmpty,
                "an empty selection froze \(frozen.annotation.residues.count) residues")
        #expect(frozen.annotation.residueIndices(in: s).isEmpty,
                "an empty annotation resolved to residues")
    }
}
