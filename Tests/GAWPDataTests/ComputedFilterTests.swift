import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

@Suite("A filter GAWP cannot compute must not select everything")
struct ComputedFilterTests {

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    /// **SASA is computed, not carried.**
    ///
    /// `select residues with SASA above 50` threw *"this structure carries no
    /// SASA values"* — false in the same way the rainbow refusal was.
    /// Shrake–Rupley needs nothing but coordinates and radii, and `buried` /
    /// `exposed` in the same file already called it on demand.
    @Test("SASA thresholds select, and are monotonic")
    func sasaThresholds() throws {
        let s = try Self.structure("1ubq")
        let engine = SelectionEngine(structure: s)
        var counts: [Int] = []
        for t in [30, 50, 100] {
            let sel = try engine.resolve(
                Canon.parse("select residues with SASA above \(t)").object!)
            counts.append(sel.count)
        }
        #expect(counts[0] > counts[1], "\(counts)")
        #expect(counts[1] > counts[2], "\(counts)")
        #expect(counts[2] > 0, "the highest threshold selected nothing")
    }

    /// **SASA SUMS over a residue; it does not average.**
    ///
    /// A residue's accessible area IS the sum of its atoms' — that is what
    /// the number means and what every table in the literature reports. The
    /// mean orders residues identically, so I nearly left it; but a user who
    /// writes `above 50` means 50 Å² of residue, and against a per-atom mean
    /// that selected NOTHING, because single atoms rarely reach 50 Å².
    ///
    /// A reduction that silently rescales the user's number is a wrong
    /// answer dressed as an empty one.
    @Test("a residue's SASA is its sum, not its mean")
    func sasaSums() throws {
        let s = try Self.structure("1ubq")
        let engine = SelectionEngine(structure: s)
        let sel = try engine.resolve(
            Canon.parse("select residues with SASA above 50").object!)
        // 1UBQ's total is ~4871 Å² over 76 residues, so the mean residue is
        // about 64 Å² and "above 50" must take a large fraction of them.
        // A per-atom mean would take none.
        #expect(sel.count > 200, "\(sel.count) atoms — the mean is back")
    }

    /// `buried` and `exposed` must partition the protein, which is the
    /// cheapest available check that the computation is not double-counting
    /// or dropping residues.
    @Test("buried and exposed partition the protein")
    func buriedExposedPartition() throws {
        let s = try Self.structure("1ubq")
        let engine = SelectionEngine(structure: s)
        let buried = try engine.resolve(
            Canon.parse("select buried residues").object!)
        let exposed = try engine.resolve(
            Canon.parse("select exposed residues").object!)
        let protein = try engine.resolve(
            Canon.parse("select the protein").object!)
        let why = "buried \(buried.count) + exposed \(exposed.count) "
            + "≠ protein \(protein.count)"
        #expect(buried.count + exposed.count == protein.count, "\(why)")
    }

    /// 1UBQ has **no Ramachandran outliers** — `gawp-cli rama` reports 67
    /// favoured, 7 allowed, 0 outlier. So a filter for them must select
    /// nothing or refuse, and `select residues with poor Ramachandran`
    /// selected all 660 atoms.
    ///
    /// `with X` falls through to a catch-all decoration for any unrecognised
    /// name, and `select` never read those, so the filter was discarded and
    /// the unfiltered noun resolved. The refusal lives in the executor,
    /// which is where a statement's modifiers are available.
    @Test("the Ramachandran truth for 1UBQ is zero outliers")
    func ramachandranTruth() throws {
        let s = try Self.structure("1ubq")
        let r = Ramachandran.summarise(Ramachandran.analyse(s))
        #expect(r.outliers == 0, "\(r.outliers) outliers in 1UBQ")
        #expect(r.favoured > 60, "\(r.favoured) favoured")
    }
}

@Suite("An unrecognised `with` clause must not style everything")
struct DecorationVocabularyTests {

    /// **`show residues with clashes as sticks` styled all 660 atoms** while
    /// reporting "with clashes: not applied in v1" — which a user reads as a
    /// skipped visual flourish, not as *your selection was ignored and the
    /// figure now shows the whole protein*.
    @Test("the recognised decorations are a closed set")
    func decorationsAreClosed() {
        let d = GrammarVocabulary.decorations
        // Recognised is not the same as DRAWN: `arrows` is recognised and
        // explained ("strand arrows are drawn by the cartoon itself"). The
        // set exists so an unrecognised word can be refused rather than
        // becoming a silent no-op.
        for word in ["outlines", "carbons", "carve", "probe", "hydrogens",
                     "labels", "arrows", "sidechains", "shadows"] {
            #expect(d.contains(word), "\(word) is not recognised")
        }
        for word in ["clashes", "gribbly bits", "purple spots",
                     "poor Ramachandran"] {
            #expect(!d.contains(word), "\(word) is treated as a decoration")
        }
    }

    /// **The LAST operand, not the first.** `with yellow carbons` parses to
    /// operands `["yellow", "carbons"]`, so checking `.first` refused it —
    /// breaking the one decoration §12.1's own migration example depends on.
    ///
    /// Caught by running all nine legitimate decorations rather than the one
    /// I had just changed.
    @Test("a coloured decoration keeps its noun last")
    func colouredDecorationNounIsLast() throws {
        let st = try Canon.parse("show ATP as sticks with yellow carbons")
        let m = try #require(st.modifiers.first { $0.kind == .withDecoration })
        #expect(m.operands.first == "yellow", "\(m.operands)")
        #expect(m.operands.last == "carbons", "\(m.operands)")
        #expect(GrammarVocabulary.decorations.contains(m.operands.last ?? ""),
                "the noun is not in the recognised set")
    }
}

@Suite("§2.3 — sharpen the map by −50 Å²")
struct SharpeningTests {

    /// Four reflections on an orthogonal cell, enough to see the weighting
    /// act: the high-resolution term is the one sharpening moves.
    static func reflections()
        -> [(h: Int, k: Int, l: Int, amplitude: Float, phase: Float)] {
        [(1, 0, 0, 100, 0), (0, 1, 0, 80, 0),
         (2, 0, 0, 60, 0), (4, 0, 0, 40, 0)]
    }

    /// **`sharpen the map by −50 Å²` is §2.3's own example and it did
    /// nothing** — the verb parsed and the statement was discarded, so the
    /// figure was the unsharpened map with nothing said.
    ///
    /// The refusal I wrote in its place explained the maths, exp(−B·s²/4),
    /// which made it obvious the maths was one factor inside a loop that
    /// already ran.
    @Test("negative B sharpens, positive B blurs")
    func signConvention() throws {
        let cell = (a: Float(30), b: Float(30), c: Float(30))
        let n = (x: 12, y: 12, z: 12)
        var sigmas: [Float] = []
        for b in [Float(-50), 0, 50] {
            let m = try StructureFactors.transform(
                reflections: Self.reflections(), cell: cell,
                sampling: n, sharpenB: b)
            sigmas.append(m.sigma)
        }
        // SHARPENING RAISES CONTRAST. A negative B up-weights the
        // high-resolution terms, so the peaks get taller and σ grows. This
        // is the check that catches an INVERTED SIGN, which would otherwise
        // produce a perfectly plausible map — just the wrong one.
        let why = "σ went \(sigmas) for B = −50, 0, +50"
        #expect(sigmas[0] > sigmas[1], "\(why)")
        #expect(sigmas[1] > sigmas[2], "\(why)")
    }

    /// Zero must leave the amplitudes exactly as they are, not multiply them
    /// by one — so the unsharpened path is provably unchanged.
    @Test("zero sharpening is the unsharpened map")
    func zeroIsIdentity() throws {
        let cell = (a: Float(30), b: Float(30), c: Float(30))
        let n = (x: 10, y: 10, z: 10)
        let plain = try StructureFactors.transform(
            reflections: Self.reflections(), cell: cell, sampling: n)
        let zero = try StructureFactors.transform(
            reflections: Self.reflections(), cell: cell, sampling: n,
            sharpenB: 0)
        #expect(plain.samples == zero.samples, "zero changed the map")
    }
}
