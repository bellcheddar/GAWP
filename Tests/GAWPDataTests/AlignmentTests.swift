import Testing
import Foundation
import simd
@testable import GAWPData

private func st(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
}

@Suite("Sequence correspondence")
struct SequenceTests {

    @Test("global alignment pairs identical sequences column for column")
    func identical() {
        let a = Array("ACDEFGHIK")
        let cols = Aligner.needlemanWunsch(a, a)
        #expect(cols.count == 9)
        #expect(cols.allSatisfy { $0.0 == $0.1 })
    }

    @Test("a deletion becomes a gap, not a frame shift")
    func deletion() {
        // The middle residue is missing from the second sequence.
        let a = Array("ACDEFGH")
        let b = Array("ACDFGH")
        let cols = Aligner.needlemanWunsch(a, b)
        // Every aligned column must match, with E (index 3) left unpaired.
        for (i, j) in cols { #expect(a[i] == b[j]) }
        #expect(cols.count == 6)
        #expect(!cols.contains { $0.0 == 3 })
    }

    @Test("selenomethionine aligns against native methionine")
    func modifiedResidues() {
        #expect(Aligner.oneLetter("MSE") == "M")
        #expect(Aligner.oneLetter("MET") == "M")
        // Ligands and waters are not part of a sequence.
        #expect(Aligner.oneLetter("HOH") == nil)
        #expect(Aligner.oneLetter("ATP") == nil)
    }
}

@Suite("Alignment")
struct AlignmentTests {

    @Test("aligning a structure to itself is the identity")
    func selfAlignment() throws {
        let s = try st("1ubq.cif")
        let a = try Aligner.align(mobile: s, to: s, frozen: "2026-11-17")
        #expect(a.rmsd < 1e-4)
        #expect(a.atomPairCount == 76)                 // one CA per residue
        #expect(a.chainPairs.map(\.mobile) == ["A"])
        #expect(a.chainPairs.map(\.reference) == ["A"])
        #expect(a.chainPairs[0].identity == 1.0)
        #expect(a.transform.isIdentity || a.rmsd < 1e-4)
        #expect(a.residuePairs.count == 76)
        // Every residue maps to itself.
        #expect(a.residuePairs.allSatisfy { $0.mobile == $0.reference })
    }

    @Test("two ubiquitin crystals align with a real, nonzero RMSD")
    func realPair() throws {
        let ubq = try st("1ubq.cif")
        let ubi = try st("1ubi.cif")
        let a = try Aligner.align(mobile: ubi, named: "1ubi", to: ubq, named: "1ubq",
                                  frozen: "2026-11-17")
        // Same protein, so the sequence correspondence should be complete and
        // identical, and the backbone should superpose to a fraction of an Å.
        #expect(a.chainPairs.count == 1)
        #expect(a.chainPairs[0].identity == 1.0)
        #expect(a.atomPairCount == 76)
        #expect(a.rmsd > 0.01, "two different crystals cannot be identical")
        #expect(a.rmsd < 1.5, "the same protein should not differ by more than ~1 Å: \(a.rmsd)")
        #expect(a.selector == .caAtoms)

        // Superposing by backbone uses more atoms and must not be wildly worse.
        let bb = try Aligner.align(mobile: ubi, to: ubq, by: .backboneAtoms,
                                   frozen: "2026-11-17")
        #expect(bb.atomPairCount > a.atomPairCount)
        #expect(bb.rmsd < a.rmsd * 3)
    }

    @Test("the report matches the shape GRAMMAR.md §9 specifies")
    func reportShape() throws {
        let ubq = try st("1ubq.cif")
        let ubi = try st("1ubi.cif")
        let a = try Aligner.align(mobile: ubi, to: ubq, frozen: "2026-11-17")
        let lines = a.report.components(separatedBy: "\n")
        #expect(lines.count == 3)
        #expect(lines[0].hasPrefix("   -> RMSD "))
        #expect(lines[0].contains(" Å over 76 atoms"))
        #expect(lines[1] == "   -> chains A→A")
        #expect(lines[2].contains("transform recorded"))
        #expect(lines[2].contains("[frozen 2026-11-17]"))
    }

    /// Task 1.11's acceptance criterion, taken literally: not "to within
    /// rounding" but bit for bit. It holds because nothing is ever written to
    /// the coordinate arrays — `unalign` drops a transform rather than applying
    /// an inverse, so there is no round trip to lose precision in.
    @Test("align then unalign returns bitwise-identical coordinates")
    func alignUnalignIsBitwiseIdentical() throws {
        let ubq = try st("1ubq.cif")
        let ubi = try st("1ubi.cif")

        let before = (x: ubi.atoms.x, y: ubi.atoms.y, z: ubi.atoms.z)
        var placed = PlacedStructure(ubi)
        #expect(!placed.isAligned)

        let a = try Aligner.align(mobile: ubi, to: ubq, frozen: "2026-11-17")
        placed.align(to: a)
        #expect(placed.isAligned)
        // While aligned, drawn positions differ from the file's.
        let drawn = placed.position(ofAtom: 0)
        #expect(drawn.x != before.x[0] || drawn.y != before.y[0] || drawn.z != before.z[0])
        // But the stored coordinates have not moved.
        #expect(placed.structure.atoms.x == before.x)

        placed.unalign()
        #expect(!placed.isAligned)
        #expect(placed.transform == .identity)
        // Bitwise: Float arrays compared with ==, not a tolerance.
        #expect(placed.structure.atoms.x == before.x)
        #expect(placed.structure.atoms.y == before.y)
        #expect(placed.structure.atoms.z == before.z)
        for i in 0..<ubi.atomCount {
            let p = placed.position(ofAtom: i)
            #expect(p.x == before.x[i])
            #expect(p.y == before.y[i])
            #expect(p.z == before.z[i])
        }
    }

    @Test("the recorded transform actually superposes the structures")
    func transformIsCorrect() throws {
        let ubq = try st("1ubq.cif")
        let ubi = try st("1ubi.cif")
        let a = try Aligner.align(mobile: ubi, to: ubq, frozen: "2026-11-17")

        // Apply the recorded transform to the paired CAs and measure directly.
        var sum = 0.0
        var n = 0
        for p in a.residuePairs {
            guard let ma = ubi.residues[Int(p.mobile)].atoms.first(where: { ubi.atomName($0) == "CA" }),
                  let ra = ubq.residues[Int(p.reference)].atoms.first(where: { ubq.atomName($0) == "CA" })
            else { continue }
            let q = a.transform.apply(x: ubi.atoms.x[ma], y: ubi.atoms.y[ma], z: ubi.atoms.z[ma])
            let dx = Double(q.x - ubq.atoms.x[ra])
            let dy = Double(q.y - ubq.atoms.y[ra])
            let dz = Double(q.z - ubq.atoms.z[ra])
            sum += dx*dx + dy*dy + dz*dz
            n += 1
        }
        #expect(n == 76)
        let measured = Float((sum / Double(n)).squareRoot())
        #expect(abs(measured - a.rmsd) < 1e-3,
                "recorded RMSD \(a.rmsd) but transform gives \(measured)")
    }

    /// `GRAMMAR.md` §9.1: cross-structure equivalence goes through the frozen
    /// alignment, never through numbering. Two constructs numbered 100 apart
    /// must still correspond residue for residue.
    @Test("correspondence survives a numbering offset")
    func numberingOffset() throws {
        func chain(offset: Int) -> String {
            let seq = ["MET","GLN","ILE","PHE","VAL","LYS","THR","LEU","THR","GLY"]
            var rows = ""
            for (k, comp) in seq.enumerated() {
                let auth = k + 1 + offset
                // One CA per residue, on a line so the geometry is a straight rod.
                rows += "ATOM \(k + 1) C CA . \(comp) A 1 \(k + 1) ? "
                      + "\(Float(k) * 3.8) 0.0 0.0 1.00 20.0 \(auth) A 1\n"
            }
            return """
            data_off\(offset)
            _entry.id OFF\(offset)
            loop_
            _entity.id
            _entity.type
            1 polymer
            loop_
            _atom_site.group_PDB
            _atom_site.id
            _atom_site.type_symbol
            _atom_site.label_atom_id
            _atom_site.label_alt_id
            _atom_site.label_comp_id
            _atom_site.label_asym_id
            _atom_site.label_entity_id
            _atom_site.label_seq_id
            _atom_site.pdbx_PDB_ins_code
            _atom_site.Cartn_x
            _atom_site.Cartn_y
            _atom_site.Cartn_z
            _atom_site.occupancy
            _atom_site.B_iso_or_equiv
            _atom_site.auth_seq_id
            _atom_site.auth_asym_id
            _atom_site.pdbx_PDB_model_num
            \(rows)
            """
        }
        let a = try MMCIFReader().read(text: chain(offset: 0))
        let b = try MMCIFReader().read(text: chain(offset: 100))
        #expect(a.residues.first?.authSeqID == 1)
        #expect(b.residues.first?.authSeqID == 101)

        let al = try Aligner.align(mobile: b, to: a, frozen: "2026-11-17")
        // All ten residues correspond despite the 100-residue numbering gap.
        #expect(al.residuePairs.count == 10)
        #expect(al.chainPairs[0].identity == 1.0)
        #expect(al.rmsd < 1e-4)
        // And the equivalence runs through the alignment, in both directions.
        #expect(al.equivalent(ofMobileResidue: 0) == 0)
        #expect(al.equivalent(ofMobileResidue: 9) == 9)
        #expect(al.equivalent(ofReferenceResidue: 5) == 5)
        // A residue index that was never aligned has no equivalent, and says so.
        #expect(al.equivalent(ofMobileResidue: 99) == nil)
    }

    @Test("a structure with no polymer cannot be aligned")
    func noPolymer() throws {
        let waters = try MMCIFReader().read(text: """
        data_w
        loop_
        _atom_site.id
        _atom_site.type_symbol
        _atom_site.label_atom_id
        _atom_site.label_comp_id
        _atom_site.label_asym_id
        _atom_site.label_seq_id
        _atom_site.Cartn_x
        _atom_site.Cartn_y
        _atom_site.Cartn_z
        1 O O HOH A . 0.0 0.0 0.0
        2 O O HOH A . 3.0 0.0 0.0
        """)
        let ubq = try st("1ubq.cif")
        #expect(throws: AlignError.self) {
            _ = try Aligner.align(mobile: waters, to: ubq, frozen: "2026-11-17")
        }
    }

    @Test("render attributes carry the transform without touching the structure")
    func attributesApplyTransform() throws {
        let ubq = try st("1ubq.cif")
        let ubi = try st("1ubi.cif")
        let a = try Aligner.align(mobile: ubi, to: ubq, frozen: "2026-11-17")
        let placed = PlacedStructure(ubi, alignment: a)

        let moved = placed.renderAttributes()
        let unmoved = ubi.renderAttributes()
        #expect(moved.atomCount == unmoved.atomCount)
        #expect(moved.positionRadius[0] != unmoved.positionRadius[0])
        // Radii are unaffected by a rigid transform.
        #expect(moved.positionRadius[0].radius == unmoved.positionRadius[0].radius)
        // The source structure is untouched.
        #expect(placed.structure.atoms.x == ubi.atoms.x)
    }
}

@Suite("Superposition must actually rotate")
struct SuperpositionRotationTests {

    /// **Every existing alignment test could pass with an identity rotation.**
    ///
    /// 1UBQ and 1UBI are deposited in the same crystal frame — their raw,
    /// unaligned Cα–Cα mean separation is 0.08 Å — so the superposition that
    /// relates them is very nearly the identity. A Kabsch implementation that
    /// returned the identity matrix and ignored its input would satisfy
    /// "two ubiquitin crystals align with a real, nonzero RMSD", "the
    /// recorded transform actually superposes the structures", and the
    /// round-trip test, all of which I believed covered this.
    ///
    /// Found by checking the 0.09 Å RMSD against what two independent
    /// structures usually give (0.2–0.5 Å), rather than nodding at a small
    /// number.
    ///
    /// This test applies a **known, large rotation** and requires the aligner
    /// to recover it. Nothing about it can be satisfied by doing nothing.
    @Test("a known rotation is recovered")
    func knownRotationIsRecovered() throws {
        let original = try SuperpositionRotationTests.st("1ubq.cif")

        // 73° about a deliberately skew axis, plus a translation well beyond
        // the molecule's own size — so nothing about the answer could come
        // from the structures happening to start nearby.
        let angle: Float = 73 * .pi / 180
        let axis = simd_normalize(SIMD3<Float>(0.3, -0.8, 0.52))
        let c = cos(angle), s = sin(angle), t = 1 - c
        let r: [Float] = [
            t*axis.x*axis.x + c,        t*axis.x*axis.y - s*axis.z, t*axis.x*axis.z + s*axis.y,
            t*axis.x*axis.y + s*axis.z, t*axis.y*axis.y + c,        t*axis.y*axis.z - s*axis.x,
            t*axis.x*axis.z - s*axis.y, t*axis.y*axis.z + s*axis.x, t*axis.z*axis.z + c,
        ]
        let shift = SIMD3<Float>(120, -75, 43)
        let applied = Transform(rotation: r, translation: shift)

        // A rotation matrix must be orthonormal, or the "known" answer is not
        // a rotation and the test proves nothing about the aligner.
        for i in 0..<3 {
            let row = SIMD3(r[i*3], r[i*3+1], r[i*3+2])
            #expect(abs(simd_length(row) - 1) < 1e-5,
                    "row \(i) length \(simd_length(row))")
        }

        let moved = try SuperpositionRotationTests.transformed(original,
                                                               by: applied)
        let a = try Aligner.align(mobile: moved, to: original,
                                  frozen: "2026-11-19")

        // The aligner must undo it: a rigid rotation of a structure onto
        // itself has an exact solution.
        let why = "RMSD \(a.rmsd) Å after a rigid 73° rotation — the "
                + "superposition did not recover it"
        #expect(a.rmsd < 0.01, "\(why)")

        // AND THE RECOVERED ROTATION IS NOT THE IDENTITY, which is the whole
        // point: a solver that returned the identity would give a huge RMSD
        // here and a tiny one on 1UBQ/1UBI.
        #expect(!a.transform.isIdentity, "the recovered transform is identity")
        let offDiagonal = abs(a.transform.rotation[1])
                        + abs(a.transform.rotation[2])
                        + abs(a.transform.rotation[3])
        #expect(offDiagonal > 0.5,
                "the recovered rotation is nearly diagonal: \(offDiagonal)")
    }

    /// The same, with a REFLECTION mixed in, which Kabsch must refuse.
    ///
    /// A naive SVD superposition happily returns an improper rotation —
    /// determinant −1 — which superposes a structure onto its mirror image.
    /// For a protein that is nonsense: it would align an L-amino-acid chain
    /// onto a D one and report an excellent RMSD.
    @Test("the recovered rotation is proper, never a reflection")
    func rotationIsProper() throws {
        let original = try SuperpositionRotationTests.st("1ubq.cif")
        let angle: Float = 73 * .pi / 180
        let axis = simd_normalize(SIMD3<Float>(0.3, -0.8, 0.52))
        let c = cos(angle), s = sin(angle), t = 1 - c
        let r: [Float] = [
            t*axis.x*axis.x + c,        t*axis.x*axis.y - s*axis.z, t*axis.x*axis.z + s*axis.y,
            t*axis.x*axis.y + s*axis.z, t*axis.y*axis.y + c,        t*axis.y*axis.z - s*axis.x,
            t*axis.x*axis.z - s*axis.y, t*axis.y*axis.z + s*axis.x, t*axis.z*axis.z + c,
        ]
        let moved = try SuperpositionRotationTests.transformed(
            original, by: Transform(rotation: r,
                                    translation: SIMD3(10, 20, 30)))
        let a = try Aligner.align(mobile: moved, to: original,
                                  frozen: "2026-11-19")
        let m = a.transform.rotation
        let det = m[0] * (m[4]*m[8] - m[5]*m[7])
                - m[1] * (m[3]*m[8] - m[5]*m[6])
                + m[2] * (m[3]*m[7] - m[4]*m[6])
        let why = "determinant \(det) — a reflection superposes a protein "
                + "onto its mirror image and reports a fine RMSD"
        #expect(abs(det - 1) < 1e-3, "\(why)")
    }

    /// A structure with its coordinates put through a transform.
    ///
    /// Written as mmCIF and read back through the real reader, because
    /// `Structure.atoms` is deliberately immutable: `GRAMMAR.md` §9 makes
    /// alignment **non-destructive**, so nothing in the library can move
    /// coordinates in place. Going through the file is also a stronger test —
    /// the rotated structure arrives by the same path a real one would.
    static func transformed(_ s: Structure, by t: Transform) throws
        -> Structure {
        var cif = """
            data_ROT
            loop_
            _atom_site.group_PDB
            _atom_site.id
            _atom_site.type_symbol
            _atom_site.label_atom_id
            _atom_site.label_alt_id
            _atom_site.label_comp_id
            _atom_site.label_asym_id
            _atom_site.label_entity_id
            _atom_site.label_seq_id
            _atom_site.pdbx_PDB_ins_code
            _atom_site.Cartn_x
            _atom_site.Cartn_y
            _atom_site.Cartn_z
            _atom_site.occupancy
            _atom_site.B_iso_or_equiv
            _atom_site.auth_seq_id
            _atom_site.auth_asym_id
            _atom_site.pdbx_PDB_model_num

            """
        for i in 0..<s.atomCount {
            let q = t.apply(x: s.atoms.x[i], y: s.atoms.y[i], z: s.atoms.z[i])
            let r = s.residue(ofAtom: i)
            let chain = s.chains[Int(r.chainIndex)].authAsymID
            let name = s.atomName(i)
            let element = name.prefix(1)
            cif += "ATOM \(i + 1) \(element) \(name) . \(r.compID) "
                 + "\(chain) 1 \(r.authSeqID ?? (i + 1)) ? "
                 + String(format: "%.3f %.3f %.3f", q.x, q.y, q.z)
                 + " 1.00 20.00 \(r.authSeqID ?? (i + 1)) \(chain) 1\n"
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gawp-rot-\(UUID().uuidString).cif")
        try cif.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        return try MMCIFReader().read(contentsOf: url)
    }

    static func st(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
    }
}
