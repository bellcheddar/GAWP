import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

/// **`compute` moved out of `gawp-cli` so the app can run it.**
///
/// `ShrakeRupley`, `DSSP` and `Ramachandran` all live in `GAWPData`, which
/// the app already links — and `compute` was not even in the app's runnable
/// verb set, so the app said "not applied in the viewport" about arithmetic
/// sitting one dispatch away.
///
/// The numbers below are the CLI's, measured before the move. If the two ever
/// disagree about what a `compute` line means, a figure and a terminal print
/// different numbers for the same script.
@Suite("compute, shared by both binaries")
struct ComputeDispatchTests {

    static func ubiquitin() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    static func run(_ line: String) throws -> ComputeDispatch.Result? {
        let st = try Canon.parse(line)
        return ComputeDispatch.evaluate(st, in: try ubiquitin())
    }

    /// 4873 Å² is what `gawp-cli` printed before the extraction.
    @Test("SASA matches what the CLI computed")
    func sasa() throws {
        let r = try #require(try Self.run("compute the solvent accessible surface"))
        #expect(r.summary.contains("4873"), "SASA changed: \(r.summary)")
        #expect(r.method.contains("Shrake–Rupley"),
                "the method is not stated: \(r.method)")
        // §9: the method travels WITH the number, because 4873 Å² means
        // nothing without the probe radius beside it.
        #expect(r.method.contains("1.4"), "the probe radius is missing: \(r.method)")
    }

    @Test("secondary structure matches what the CLI computed")
    func secondary() throws {
        let r = try #require(try Self.run("compute the secondary structure"))
        #expect(r.summary.contains("11 helix"), "\(r.summary)")
        #expect(r.summary.contains("24 strand"), "\(r.summary)")
        #expect(r.method.contains("DSSP"), "the method is not stated: \(r.method)")
    }

    @Test("Ramachandran is computed and summarised")
    func ramachandran() throws {
        let r = try #require(try Self.run("compute the ramachandran"))
        #expect(r.summary.contains("favoured"), "\(r.summary)")
        #expect(r.summary.contains("outlier"), "\(r.summary)")
    }

    /// **A VOLUME IS A NUMBER OF CUBIC ÅNGSTRÖMS, AND SAYS HOW IT WAS
    /// COUNTED.** 2027-01-01. The arithmetic is `MolecularVolumeTests`';
    /// this is that the statement reaches it, for the scope it names, and
    /// that a smaller scope is a smaller number.
    @Test("a volume is computed, for the scope the statement names")
    func volume() throws {
        func cubic(_ text: String) throws -> Double {
            let r = try #require(try Self.run(text), "\(text) was not run")
            #expect(r.summary.contains("Å³") && r.summary.contains("molecular surface"),
                    "\(r.summary)")
            #expect(r.method.contains("1.4 Å probe") && r.method.contains("van der Waals"),
                    "the method is not stated: \(r.method)")
            let words = r.summary.split(separator: " ")
            let k = try #require(words.firstIndex(of: "Å³"))
            return try #require(Double(words[k - 1]))
        }
        // Small scopes, because the count is over a grid and a debug
        // build takes minutes over a whole protein. Residue 1 is inside
        // residues 1 to 3, so its volume is the smaller; a methionine is
        // some 160 Å³ and three residues cannot be under twice one.
        let one = try cubic("compute the volume of residue 1")
        let three = try cubic("compute the volume of residues from 1 to 3")
        #expect(one > 100 && one < 250, "\(one)")
        #expect(three > 1.5 * one, "\(three) against \(one)")
    }

    /// A KIND v1 HAS NO ANSWER FOR RETURNS NIL, so the caller can say so.
    /// Returning an empty result instead would print a blank line where a
    /// number should be, which reads as a computation that came out zero.
    /// **`compute hydrogens` MOVED FROM THIS LIST TO THE ONE BELOW.** It was
    /// the unsupported example here until riding-hydrogen placement was
    /// built on 2026-11-23, which is the fifth time in this release a test
    /// of mine encoded a limitation rather than a requirement. The kind used
    /// now is one v1 genuinely does not compute.
    @Test("an unsupported kind returns nothing, with a reason available")
    func unsupported() throws {
        #expect(try Self.run("compute the enthalpy") == nil,
                "an unsupported kind produced a result")
        let why = ComputeDispatch.unsupported("compute the enthalpy",
                                              kind: "the enthalpy")
        #expect(why.contains("NOT RUN"), "\(why)")
        #expect(why.contains("measure"),
                "it does not point at the verb that does freeze criteria: \(why)")
    }

    /// **HYDROGENS ARE PLACED, AND THE TWO KINDS ARE REPORTED APART.**
    ///
    /// A hydrogen on an atom with enough heavy neighbours is determined by
    /// geometry; one on a hydroxyl, thiol, methyl or terminal amine is a
    /// torsion nobody has measured. A single total hides exactly the
    /// distinction a reader doing hydrogen-bond geometry needs.
    @Test("compute hydrogens reports determined and rotatable separately")
    func hydrogens() throws {
        let r = try #require(try Self.run("compute hydrogens"))
        #expect(r.summary.contains("determined by geometry"),
                "the determined count is not reported: \(r.summary)")
        #expect(r.summary.contains("rotatable"),
                "the rotatable count is not reported: \(r.summary)")
        // §9: and it says what it is NOT.
        #expect(r.method.contains("flip"),
                "the basis does not disclaim Asn/Gln/His flips: \(r.method)")
    }

    /// `for <noun>` ARRIVES AS A DURATION, the same modifier kind that
    /// `spin for 2 seconds` gets. Reading only `.forTarget` finds nothing and
    /// reports "over everything" while the user has named a scope — the
    /// number right, the scope silently wrong, which is the most quotable
    /// kind of error this tool can make.
    @Test("a named scope is honoured, not silently widened")
    func scopeIsRead() throws {
        let r = try #require(try Self.run(
            "compute the solvent accessible surface for chain A"))
        #expect(r.scope == "chain A", "scope: \(String(describing: r.scope))")
        #expect(!r.summary.contains("over everything"),
                "a named scope was reported as everything: \(r.summary)")
    }
}

/// **`spin` is the verb only the app can honour.**
///
/// `gawp-cli` refuses it with "a still figure cannot spin" — true of a PNG,
/// false of a viewport. The app held the camera and repeated the other
/// binary's refusal.
@Suite("spin")
struct SpinTests {

    static func parse(_ s: String) throws -> Statement { try Canon.parse(s) }

    @Test("y is the default axis")
    func defaultAxis() throws {
        let a = try #require(Spin.axis(of: try Self.parse("spin the protein")))
        #expect(a == SIMD3<Float>(0, 1, 0), "axis: \(a)")
        #expect(Spin.name(of: a) == "y")
    }

    @Test("an axis can be named")
    func namedAxis() throws {
        let x = try #require(Spin.axis(of: try Self.parse("spin the protein about x")))
        #expect(x == SIMD3<Float>(1, 0, 0), "x gave \(x)")
        let z = try #require(Spin.axis(of: try Self.parse("spin the protein about z")))
        #expect(z == SIMD3<Float>(0, 0, 1), "z gave \(z)")
    }

    /// `spin nothing` STOPS IT, because `select nothing` already clears a
    /// selection. A second spelling would be a word §4's closed verb list
    /// does not have.
    @Test("spin nothing stops")
    func stop() throws {
        #expect(Spin.axis(of: try Self.parse("spin nothing")) == nil,
                "`spin nothing` did not stop the spin")
    }

    @Test("a statement that is not a spin is ignored")
    func notASpin() throws {
        #expect(Spin.axis(of: try Self.parse("show the protein as cartoon")) == nil,
                "a show statement was read as a spin")
    }

    /// THE RATE IS PER SECOND, not per frame. A fixed step per frame turns at
    /// whatever rate the renderer achieves, so the same script spins at one
    /// speed on a cartoon and another on a capsid, and a caption describing
    /// the rotation is unreproducible.
    @Test("the rate is per second, not per frame")
    func ratePerSecond() {
        let oneSecond = Double(Spin.radians(forFrameOf: 1.0)) * 180 / .pi
        #expect(abs(oneSecond - Spin.degreesPerSecond) < 0.001,
                "one second of spin turned \(oneSecond)°")
        let half = Double(Spin.radians(forFrameOf: 0.5)) * 180 / .pi
        #expect(abs(half - Spin.degreesPerSecond / 2) < 0.001,
                "half a second turned \(half)°")
    }
}

/// **The status overlay keeps answers over commentary.**
@Suite("what a glance lands on")
struct OverlayCardTests {

    struct C: Equatable { let title: String; let n: Int }
    static func notice(_ c: C) -> Bool { c.title == "Renderer" }

    /// THE CASE THAT WAS WRONG: three renderer notices after a computed
    /// answer pushed the answer off the panel entirely.
    @Test("an answer survives three notices after it")
    func answerSurvives() {
        let cards = [C(title: "Data", n: 1), C(title: "Renderer", n: 2),
                     C(title: "Renderer", n: 3), C(title: "Renderer", n: 4)]
        let kept = Shell.overlayCards(cards, limit: 3, isNotice: Self.notice)
        #expect(kept.count == 3, "kept \(kept.count)")
        #expect(kept.contains(C(title: "Data", n: 1)),
                "the answer was buried by commentary: \(kept)")
    }

    /// ORDER IS PRESERVED, so the panel still reads the way the script ran.
    @Test("script order survives the ranking")
    func orderPreserved() {
        let cards = [C(title: "Data", n: 1), C(title: "Renderer", n: 2),
                     C(title: "Renderer", n: 3), C(title: "Data", n: 4)]
        let kept = Shell.overlayCards(cards, limit: 3, isNotice: Self.notice)
        #expect(kept.map(\.n) == kept.map(\.n).sorted(),
                "cards came back out of order: \(kept.map(\.n))")
    }

    /// POSITIVE CONTROL: with room for everything nothing is dropped, so the
    /// rule is not quietly hiding the renderer's notices.
    @Test("nothing is dropped when everything fits")
    func nothingDropped() {
        let cards = [C(title: "Renderer", n: 1), C(title: "Renderer", n: 2)]
        #expect(Shell.overlayCards(cards, limit: 3, isNotice: Self.notice).count == 2,
                "cards were dropped although they fit")
    }

    /// More answers than room: the most recent ones win.
    @Test("with only answers, recency decides")
    func recencyAmongAnswers() {
        let cards = (1...5).map { C(title: "Data", n: $0) }
        let kept = Shell.overlayCards(cards, limit: 3, isNotice: Self.notice)
        #expect(kept.map(\.n) == [3, 4, 5], "kept \(kept.map(\.n))")
    }
}

/// **A receipt is commentary; a result is not.**
///
/// `Shell.overlayCards` first counted only the renderer's narration as a
/// notice, so three "Applied" receipts — one per statement, which every
/// script produces — buried the computed answer exactly as the renderer's
/// chatter had. The fix is the same rule applied to both.
@Suite("an answer outranks a receipt")
struct ReceiptRankingTests {

    struct C: Equatable { let title: String; let n: Int }
    static func notice(_ c: C) -> Bool {
        c.title == "Renderer" || c.title == "Applied"
    }

    @Test("a computed answer survives three statement receipts")
    func answerSurvivesReceipts() {
        let cards = [C(title: "Data", n: 1), C(title: "Applied", n: 2),
                     C(title: "Applied", n: 3), C(title: "Applied", n: 4)]
        let kept = Shell.overlayCards(cards, limit: 3, isNotice: Self.notice)
        #expect(kept.contains(C(title: "Data", n: 1)),
                "the answer was buried by receipts: \(kept)")
    }

    /// A PROBLEM outranks a receipt too — the reason you did not get an
    /// answer is as much what a glance needs as the answer itself.
    @Test("a refusal survives three receipts")
    func refusalSurvives() {
        let cards = [C(title: "Not understood", n: 1), C(title: "Applied", n: 2),
                     C(title: "Applied", n: 3), C(title: "Renderer", n: 4)]
        let kept = Shell.overlayCards(cards, limit: 3, isNotice: Self.notice)
        #expect(kept.contains(C(title: "Not understood", n: 1)),
                "the refusal was buried: \(kept)")
    }

    /// POSITIVE CONTROL: receipts still show when there is room, so this has
    /// not quietly hidden what a script did.
    @Test("receipts still appear when nothing outranks them")
    func receiptsStillShow() {
        let cards = [C(title: "Applied", n: 1), C(title: "Applied", n: 2)]
        #expect(Shell.overlayCards(cards, limit: 3, isNotice: Self.notice).count == 2,
                "receipts were dropped although they fit")
    }
}

/// **The spec's own shape for `spin`, which nothing tested.**
///
/// `GRAMMAR.md` §4: `spin [about AXIS] [for N seconds]` -- no noun. Every
/// test in `SpinTests` used `spin the protein`, a form §4 does not list, so
/// the objectless form went unexercised and `Spin.axis(of:)` treated its
/// empty object as `nothing`. The app answered `spin about y` with "Stopped
/// spinning." and never turned.
@Suite("spin, in the shape the grammar gives it")
struct SpinSpecFormTests {

    static func parse(_ s: String) throws -> Statement { try Canon.parse(s) }

    @Test("the spec's objectless form spins")
    func objectlessSpins() throws {
        let a = try #require(Spin.axis(of: try Self.parse("spin about y")),
                             "`spin about y` was read as a stop")
        #expect(a == SIMD3<Float>(0, 1, 0), "axis: \(a)")
    }

    @Test("an objectless spin honours a named axis")
    func objectlessNamedAxis() throws {
        let x = try #require(Spin.axis(of: try Self.parse("spin about x")))
        #expect(x == SIMD3<Float>(1, 0, 0), "x gave \(x)")
        let z = try #require(Spin.axis(of: try Self.parse("spin about z")))
        #expect(z == SIMD3<Float>(0, 0, 1), "z gave \(z)")
    }

    /// A bare `spin` is `spin [about AXIS]` with the bracket empty.
    @Test("a bare spin turns about y")
    func bareSpin() throws {
        let a = try #require(Spin.axis(of: try Self.parse("spin")),
                             "a bare `spin` was read as a stop")
        #expect(a == SIMD3<Float>(0, 1, 0), "axis: \(a)")
    }

    /// **THE CONTROL**: `nothing` must still stop it, or the fix has simply
    /// removed the stop.
    @Test("spin nothing still stops")
    func nothingStillStops() throws {
        #expect(Spin.axis(of: try Self.parse("spin nothing")) == nil,
                "`spin nothing` no longer stops the spin")
    }
}

/// **`nothing` is a keyword, and the app refused it as an unknown name.**
///
/// `select nothing` clears the selection; `spin nothing` stops the spin.
/// Neither worked in the app: "nothing" is a literal object, is not in the
/// set of known names, and `CommandLayer.resolves` fell through to "I do not
/// know what that refers to" -- so the statement was dropped with no scene
/// change and nothing said.
///
/// The app's own message pointed at the dead command: `spin about y` replies
/// "Spinning about y. `spin nothing` stops it." A user following that
/// instruction got silence, and the only way to stop a spin was to quit.
///
/// `gawp-cli` never hit it, because nothing in the CLI consults `resolves`.
/// It is exactly the app-only defect class this project keeps finding, and
/// it was found by running the grammar's own verb shapes through the app's
/// command path.
@Suite("nothing resolves")
struct NothingKeywordTests {

    static func parse(_ s: String) throws -> Statement { try Canon.parse(s) }

    @Test("select nothing resolves with no names known")
    func selectNothing() throws {
        #expect(CommandLayer.resolves(try Self.parse("select nothing"), known: []),
                "`select nothing` was refused as an unknown name")
    }

    @Test("spin nothing resolves with no names known")
    func spinNothing() throws {
        #expect(CommandLayer.resolves(try Self.parse("spin nothing"), known: []),
                "`spin nothing` was refused as an unknown name")
    }

    @Test("case does not matter")
    func caseInsensitive() throws {
        #expect(CommandLayer.resolves(try Self.parse("select Nothing"), known: []),
                "`select Nothing` was refused")
    }

    /// **THE CONTROL.** A genuinely unknown name must STILL be refused, or
    /// the fix has simply switched the check off.
    @Test("an unknown name is still refused")
    func unknownStillRefused() throws {
        #expect(!CommandLayer.resolves(try Self.parse("show the mutant as cartoon"),
                                       known: []),
                "an unknown name now resolves, so the check is doing nothing")
        #expect(CommandLayer.resolves(try Self.parse("show the mutant as cartoon"),
                                      known: ["the mutant"]),
                "a known name stopped resolving")
    }
}
