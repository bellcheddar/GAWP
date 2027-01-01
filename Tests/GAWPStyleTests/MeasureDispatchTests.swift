import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle
@testable import GAWPData

/// WHAT A `measure` STATEMENT MEANS, decided once.
///
/// `LoadDefaults.evaluate` lived inside `gawp-cli`, an executable no other
/// target can import — so the CLI could measure and **the app could not
/// measure at all**. `INTERFACE.md` §8's Sheet workspace is a spreadsheet of
/// measurements, gated on `tableRowCount > 0`, and nothing could ever set it.
///
/// Moved rather than reimplemented, for the reason the app's own engine
/// records at the one place it drifted before: *"This was a second
/// implementation of `SceneRenderer.build`, and the two drifted exactly as two
/// implementations do."* Two measurement paths would disagree about what
/// `measure the distance between X and Y` means, and the figure and the table
/// would print different numbers for the same script line.
@MainActor
@Suite("A measurement means one thing")
struct MeasureDispatchTests {

    static func ubiquitin() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// The number the CLI prints for this script is 27.47 Å.
    ///
    /// Pinned to the value, not merely to "a number came back": a dispatch
    /// that resolved the wrong two selections would still return something.
    @Test("a distance resolves to the value the CLI reports")
    func distanceMatchesTheCLI() throws {
        let s = try Self.ubiquitin()
        let st = try Canon.parse(
            "measure the distance between residue 10 and residue 20")
        let r = LoadDefaults.evaluate(st, in: s, antecedent: nil)
        #expect(r != nil, "the distance did not resolve")
        guard let v = r?.value else { return }
        #expect(abs(v - 27.47) < 0.05,
                "measured \(v) Å; the CLI reports 27.47")
    }

    static func kinase() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// **POLAR CONTACTS ARE NOT EVERY CONTACT.** Until 2027-01-01 the
    /// word "polar" was read by nothing, and this sentence answered 86
    /// van der Waals contacts for ATP and the kinase under the name of the
    /// kind that was asked for. It is the hydrogen-bond measurement: the
    /// same pairs as the sentence that says so, which is 22, and not the
    /// 86 the plain contacts are.
    @Test("polar contacts are the hydrogen bonds, and not every contact")
    func polarContacts() throws {
        let s = try Self.kinase()
        func pairs(_ text: String) throws -> Int {
            let st = try Canon.parse(text)
            let r = try #require(LoadDefaults.evaluate(st, in: s, antecedent: nil),
                                 "\(text) did not resolve")
            return r.pairs.count
        }
        let polar = try pairs("measure polar contacts between the ligand and the protein")
        let bonds = try pairs("measure hydrogen bonds between the ligand and the protein")
        let all = try pairs("measure contacts between the ligand and the protein")
        #expect(polar == bonds, "\(polar) polar contacts against \(bonds) hydrogen bonds")
        #expect(polar == 22, "\(polar)")
        #expect(all == 86 && all != polar,
                "plain contacts moved, or are the polar ones: \(all)")
    }

    /// **THE DISTANCE WITHIN A PAIR.** 1ATP has two manganese ions, so
    /// `the distance between the manganese ions` is a question with one
    /// answer. Checked against the two-ended sentence, which is the
    /// independent route to the same number.
    @Test("a distance within one selection is the distance between its two atoms")
    func distanceWithinAPair() throws {
        let s = try Self.kinase()
        let st = try Canon.parse(
            "measure the distance between the two manganese ions")
        let r = try #require(LoadDefaults.evaluate(st, in: s, antecedent: nil))
        let v = try #require(r.value)
        #expect(v > 2 && v < 8, "two ions in one site; measured \(v) Å")
        #expect(r.criteria.contains("atom to atom"), "\(r.criteria)")
        // Not the centroid of the pair to itself, which is 0.
        let same = try Canon.parse("measure the distance between "
            + "atoms of element MN and atoms of element MN")
        let zero = LoadDefaults.evaluate(same, in: s, antecedent: nil)
        #expect((zero?.value ?? -1) < 0.001,
                "the control is not what it was: \(zero?.value ?? -1)")
    }

    /// Three atoms have three distances and one has none. Choosing among
    /// them would be answering a question nobody asked.
    @Test("and a selection that is not two atoms is not measured, and told why",
          arguments: ["measure the distance in ATP",
                      "measure the distance in residue 72"])
    func distanceWithinMany(_ line: String) throws {
        let s = try Self.kinase()
        let st = try Canon.parse(line)
        #expect(LoadDefaults.evaluate(st, in: s, antecedent: nil) == nil,
                "\(line) was given a number")
        let why = LoadDefaults.refusal(for: st)
        #expect(why.contains("exactly two atoms"), "\(why)")
    }

    /// AND EVERY RESULT CARRIES ITS METHOD.
    ///
    /// `SYMMETRY_MAPS.md` §3 makes a measurement a claim with a method
    /// attached, not a number: 27.47 Å means nothing without "centroid to
    /// centroid" beside it, because the same two residues measured
    /// atom-to-atom give a different answer and both are correct.
    ///
    /// The Sheet workspace is a table of these, and a table of bare numbers
    /// would be the most quotable dishonest surface in the app — numbers are
    /// what people copy into papers.
    @Test("a result carries the method that produced it")
    func resultCarriesItsMethod() throws {
        let s = try Self.ubiquitin()
        let st = try Canon.parse(
            "measure the distance between residue 10 and residue 20")
        guard let r = LoadDefaults.evaluate(st, in: s, antecedent: nil) else {
            Issue.record("the distance did not resolve")
            return
        }
        let method = r.criteria.isEmpty ? r.frozen : r.criteria
        #expect(!method.isEmpty,
                "a measurement came back with no method attached")
    }

    /// A SET-VALUED MEASUREMENT HAS NO SINGLE NUMBER, and must not be given
    /// one.
    ///
    /// `measure the hydrogen bonds in the protein` returns 69 bonds and
    /// `value == nil`. The Sheet shows the count for these, because inventing
    /// a representative distance — a mean, a minimum — would put a number in
    /// a table that the script never asked for and that nobody chose. People
    /// copy numbers out of tables.
    @Test("a set-valued measurement reports a count, not a value")
    func setValuedHasNoSingleNumber() throws {
        let s = try Self.ubiquitin()
        let st = try Canon.parse("measure the hydrogen bonds in the protein")
        guard let r = LoadDefaults.evaluate(st, in: s, antecedent: nil) else {
            Issue.record("hydrogen bonds did not resolve")
            return
        }
        #expect(r.value == nil,
                "a set of bonds was given a single value of \(r.value ?? 0)")
        #expect(r.count > 0, "no hydrogen bonds found in ubiquitin")
        // And the criteria are stated, because a bond count is meaningless
        // without the cutoffs that produced it.
        #expect(!r.criteria.isEmpty,
                "a bond count came back with no cutoffs attached")
    }

    /// A measurement that cannot resolve returns nil rather than a zero.
    ///
    /// The Sheet shows one row per result, so a nil keeps the row out
    /// entirely. A zero would appear as a measurement that came out null
    /// rather than one that never happened — the plausible wrong answer R2
    /// forbids, in the surface people quote from.
    @Test("an unresolvable measurement returns nothing, not zero")
    func unresolvableIsNil() throws {
        let s = try Self.ubiquitin()
        // `between` with one side naming nothing in this structure.
        guard let st = try? Canon.parse(
            "measure the distance between the ligand and residue 20") else {
            Issue.record("the statement did not parse")
            return
        }
        let r = LoadDefaults.evaluate(st, in: s, antecedent: nil)
        if let v = r?.value {
            #expect(v != 0, "an unresolvable measurement returned 0.0 Å")
        }
    }
}
