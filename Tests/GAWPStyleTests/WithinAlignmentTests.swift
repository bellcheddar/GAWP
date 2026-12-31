import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

/// **ONE PART OF A STRUCTURE ONTO ANOTHER PART OF IT.** Marc, 2026-12-31:
/// `align chain I to chain E`. See `MutationDispatch.within`.
///
/// The positive control is 1HVR, HIV protease: two copies of one 99-residue
/// chain related by a twofold axis. Chain B on chain A is a fit of a
/// protein onto itself and comes out at a few tenths of an ångström; the
/// same statement on 1ATP's kinase and its 20-residue inhibitor is a fit
/// of unlike sequences and comes out at many.
private func fixture(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/cif/\(name)"))
}

private func parsed(_ lines: [String]) throws -> [Statement] {
    try lines.map { try Canon.parse($0) }
}

private func atoms(_ phrase: String, in s: Structure) throws -> [Int] {
    let o = try #require(try Canon.parse("select \(phrase)").object)
    return try SelectionEngine(structure: s).resolve(o).atomIndices
}

private func position(_ i: Int, _ s: Structure) -> SIMD3<Float> {
    SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
}

@Suite("one chain aligned onto another of the same structure")
struct WithinAlignmentTests {
    @Test("chain B of the protease dimer lands on chain A")
    func dimer() throws {
        let s = try fixture("1hvr.cif")
        let out = MutationDispatch.apply(
            try parsed(["align chain B to chain A"]), to: s)
        #expect(out.refusals.isEmpty, "\(out.refusals)")
        let fit = try #require(out.fits.first)
        #expect(fit.alignment.atomPairCount == 99,
                "\(fit.alignment.atomPairCount) pairs")
        #expect(fit.alignment.rmsd < 0.5, "RMSD \(fit.alignment.rmsd)")
        #expect(fit.alignment.rmsd > 0.01,
                "RMSD \(fit.alignment.rmsd): two crystal copies are not identical")
        let b = try atoms("chain B", in: s)
        #expect(fit.moved == b.count, "\(fit.moved) moved of \(b.count)")

        // The RMSD, taken again from the coordinates that came out: the
        // CA of each paired residue of B against the CA of its partner.
        var sum: Float = 0, n = 0
        for p in fit.alignment.residuePairs {
            let m = s.residues[Int(p.mobile)].atoms
                .first { s.atomName($0) == "CA" }
            let r = s.residues[Int(p.reference)].atoms
                .first { s.atomName($0) == "CA" }
            guard let m, let r else { continue }
            let d = position(m, out.structure) - position(r, out.structure)
            sum += (d * d).sum(); n += 1
        }
        let again = (sum / Float(n)).squareRoot()
        #expect(n == 99, "\(n) CA pairs found")
        #expect(abs(again - fit.alignment.rmsd) < 0.01,
                "measured \(again) Å, reported \(fit.alignment.rmsd) Å")
    }

    @Test("only the mobile part moves, and nothing else about the structure changes")
    func onlyTheMobilePart() throws {
        let s = try fixture("1hvr.cif")
        let out = MutationDispatch.apply(
            try parsed(["align chain B to chain A"]), to: s).structure
        let b = Set(try atoms("chain B", in: s))
        var movedOutside = 0, stillInside = 0
        for i in 0..<s.atomCount {
            let same = position(i, s) == position(i, out)
            if b.contains(i) { if same { stillInside += 1 } }
            else if !same { movedOutside += 1 }
        }
        #expect(movedOutside == 0, "\(movedOutside) atoms outside chain B moved")
        #expect(stillInside == 0, "\(stillInside) atoms of chain B did not move")
        #expect(out.atomCount == s.atomCount)
        // Fields a rebuild field by field would have to remember.
        #expect(s.cell != nil, "the fixture states no cell; the check below is empty")
        #expect(out.cell == s.cell)
        #expect(out.spaceGroupName == s.spaceGroupName)
        #expect(out.method == s.method)
    }

    @Test("unalign puts the file's numbers back, exactly")
    func unalign() throws {
        let s = try fixture("1hvr.cif")
        let script = try parsed(["align chain B to chain A",
                                 "unalign chain B"])
        let replay = MutationDispatch.effective(script, loaded: [])
        #expect(replay.kept.isEmpty, "\(replay.kept.map { $0.render() })")
        #expect(replay.released == ["chain B"])
        let out = MutationDispatch.apply(script, to: s)
        #expect(!out.changed)
        #expect(out.structure.atoms.x == s.atoms.x)
        #expect(out.structure.atoms.y == s.atoms.y)
        #expect(out.structure.atoms.z == s.atoms.z)
        // And one that names something never aligned releases nothing.
        let other = MutationDispatch.effective(
            try parsed(["align chain B to chain A", "unalign chain A"]),
            loaded: [])
        #expect(other.kept.count == 1)
        #expect(other.released.isEmpty)
    }

    @Test("a mutation made in between is still there after the unalign")
    func mutationSurvives() throws {
        let s = try fixture("1hvr.cif")
        let mutate = "mutate residue 50 of chain A to alanine"
        let alone = MutationDispatch.apply(try parsed([mutate]), to: s)
        #expect(alone.changed, "the mutation did nothing: \(alone.refusals)")
        let both = MutationDispatch.apply(
            try parsed(["align chain B to chain A", mutate,
                        "unalign chain B"]), to: s)
        #expect(both.structure.atomCount == alone.structure.atomCount)
        #expect(both.structure.atoms.x == alone.structure.atoms.x)
        #expect(both.structure.atomCount != s.atomCount,
                "the mutation changed no atom count, so this compares nothing")
    }

    @Test("a part of a chain goes onto a part of another")
    func parts() throws {
        let s = try fixture("1hvr.cif")
        let out = MutationDispatch.apply(try parsed(
            ["align residues 1 to 50 of chain B to chain A"]), to: s)
        let fit = try #require(out.fits.first, "\(out.refusals)")
        #expect(fit.alignment.atomPairCount == 50,
                "\(fit.alignment.atomPairCount) pairs")
        // Half a chain onto the whole of an identical one is still a fit
        // of a protein onto itself. It was 5.12 Å while the sequence
        // alignment charged for the half the fragment does not reach and
        // so had no reason to keep the fragment in one piece.
        #expect(fit.alignment.rmsd < 0.5, "RMSD \(fit.alignment.rmsd)")
        // Residue for residue: 1 of B with 1 of A, 50 with 50.
        for p in fit.alignment.residuePairs {
            #expect(s.residues[Int(p.mobile)].authSeqID
                        == s.residues[Int(p.reference)].authSeqID)
        }
        let part = try atoms("residues 1 to 50 in chain B", in: s)
        #expect(fit.moved == part.count)
        let rest = try atoms("residues 51 to 99 in chain B", in: s)
        #expect(!rest.isEmpty)
        #expect(rest.allSatisfy { position($0, s) == position($0, out.structure) },
                "residues outside the part moved")
    }

    @Test("it is not this when either side is something loaded")
    func loadedNames() throws {
        let s = try fixture("1hvr.cif")
        let st = try Canon.parse("align chain B to chain A")
        #expect(MutationDispatch.within(st, in: s, loaded: []) != nil)
        #expect(MutationDispatch.within(st, in: s, loaded: ["chain B"]) == nil)
        #expect(MutationDispatch.within(st, in: s, loaded: ["Chain A"]) == nil)
        let two = try Canon.parse("align 1ubi to 1ubq")
        #expect(MutationDispatch.within(two, in: s, loaded: []) == nil,
                "a name that selects nothing is not a part of the structure")
        #expect(!MutationDispatch.concerns([two], in: s,
                                           loaded: ["1ubi", "1ubq"]))
        #expect(MutationDispatch.concerns([st], in: s, loaded: ["1hvr"]))
        // A chain the structure does not have.
        let absent = try Canon.parse("align chain Q to chain A")
        #expect(MutationDispatch.within(absent, in: s, loaded: []) == nil)
    }

    @Test("a thing is not fitted onto itself")
    func overlap() throws {
        let s = try fixture("1hvr.cif")
        let out = MutationDispatch.apply(
            try parsed(["align chain A to the protein"]), to: s)
        #expect(out.fits.isEmpty)
        #expect(out.refusals.first?.contains("share") == true,
                "\(out.refusals)")
        #expect(out.structure.atoms.x == s.atoms.x)
    }

    @Test("unlike sequences are fitted, and the number says what it was worth")
    func unlike() throws {
        let s = try fixture("1atp.cif")
        let out = MutationDispatch.apply(
            try parsed(["align chain I to chain E"]), to: s)
        let fit = try #require(out.fits.first, "\(out.refusals)")
        // The inhibitor is 20 residues. Most are paired; a gap is taken
        // where it buys identical letters further on.
        #expect((12...20).contains(fit.alignment.atomPairCount),
                "\(fit.alignment.atomPairCount) pairs")
        #expect(fit.alignment.rmsd > 5, "RMSD \(fit.alignment.rmsd)")
        #expect(fit.resolution.hasPrefix(String(
            format: "RMSD %.2f Å over %d CA atoms", fit.alignment.rmsd,
            fit.alignment.atomPairCount)), "\(fit.resolution)")
        #expect(fit.moved == 171, "\(fit.moved) atoms moved")
    }

    @Test("the atoms the fit is over are the ones the statement names")
    func bySubset() throws {
        let s = try fixture("1hvr.cif")
        let ca = MutationDispatch.apply(
            try parsed(["align chain B to chain A"]), to: s)
        let backbone = MutationDispatch.apply(try parsed(
            ["align chain B to chain A by their backbone atoms"]), to: s)
        let a = try #require(ca.fits.first?.alignment)
        let b = try #require(backbone.fits.first?.alignment,
                             "\(backbone.refusals)")
        #expect(b.atomPairCount > a.atomPairCount,
                "\(b.atomPairCount) backbone pairs, \(a.atomPairCount) CA")
    }

    @Test("every way of saying it is the one statement", arguments: [
        "align chain I to chain E",
        "superimpose chain I onto chain E",
        "superpose chain I on chain E",
        "align chain I, chain E",
    ])
    func spellings(said: String) throws {
        let got: String
        if let foreign = try ForeignCommand.read(said) {
            got = foreign.sentences.joined(separator: " ; ")
        } else {
            got = try Canon.parse(said).render()
        }
        #expect(got == "align chain I to chain E", "\(said) reads as \(got)")
    }
}
