// The other half of Marc's ruling of 2026-12-18 (`props: build-four-drop-two`):
// RSCC and RMSD, which differ from depth and flexibility in needing a SECOND
// INPUT rather than a second calculation.
//
// **EVERY POSITIVE CONTROL HERE HAS A NEGATIVE ONE BESIDE IT**, because the
// failure mode of a correlation is to return a high number for the wrong
// reason: a function that always agrees, a sampling frame that never finds
// the map, an alignment that pairs every residue with itself.

import Testing
import Foundation
import simd
import GAWPGrammar
@testable import GAWPData

@Suite("RSCC and RMSD — the data half")
struct ValidationColouringTests {

    // MARK: the calculated map

    @Test("crambin correlates with density computed from its own coordinates")
    func thePositiveControl() throws {
        let s = try Self.structure("1crn")
        let map = try Self.map()
        let r = CalculatedDensity.rsccByResidue(structure: s, observed: map)
        #expect(!r.isEmpty, "no residue was scored at all, which means the sampling never found the map rather than that the model disagrees with it")
        let scored = r.values.sorted()
        let median = scored[scored.count / 2]
        #expect(median > 0.8, "median RSCC \(median) against a map computed from these very coordinates; anything but near-perfect means the calculated half is wrong")
        let fraction = Float(r.count) / Float(s.residues.count)
        #expect(fraction > 0.9, "only \(r.count) of \(s.residues.count) residues were judged reliable")
    }

    @Test("the same map sampled 6 Å away stops agreeing")
    func theNegativeControl() throws {
        // **MOVE THE CAUSE, NOT THE THEORY.** A correlation's failure mode
        // is to return a high number for the wrong reason — a sampling frame
        // that never finds the map, a calculated field that is nearly
        // uniform, a formula that returns 1. The only way to tell a working
        // correlation from one of those is to BREAK the agreement on purpose
        // and watch the number follow.
        //
        // Six ångströms is `BENCHMARKS.md`'s own control for this fixture,
        // from the day the map was committed. It is a translation rather
        // than a second structure deliberately: 1UBQ's coordinate box
        // OVERLAPS 1CRN's by about ten ångströms in every axis, so "a map
        // for another entry" would have sampled real density by accident and
        // measured nothing.
        let s = try Self.structure("1crn")
        let map = try Self.map()
        let calc = CalculatedDensity(s)
        let shifted = DensitySupport.perResidue(
            structure: s,
            observed: { map.value(at: $0 + SIMD3<Float>(6, 6, 6)) },
            calculated: { calc.value(at: $0) })
        let aligned = CalculatedDensity.rsccByResidue(structure: s,
                                                      observed: map)
        let moved = shifted.filter(\.isReliable).map(\.rscc).sorted()
        try #require(!moved.isEmpty && !aligned.isEmpty,
                     "one of the two sides scored nothing, so the comparison is empty")
        let here = aligned.values.sorted()[aligned.count / 2]
        let there = moved[moved.count / 2]
        #expect(there < here - 0.3,
                "median RSCC is \(here) in place and \(there) six ångströms away; a correlation that does not move when its cause moves is measuring something else")
    }

    @Test("the calculated map is not a constant")
    func itIsNotFlat() throws {
        // The cheapest way to pass `thePositiveControl` with broken code is
        // to return the same number everywhere: a constant correlates with
        // nothing, so `correlation` would return nil and the residue would
        // be dropped — but a near-constant with a trickle of noise could
        // still score. This asserts the field has real structure: the
        // sulphurs are peaks.
        let s = try Self.structure("1crn")
        let calc = CalculatedDensity(s)
        var values: [Float] = []
        for i in 0..<s.atomCount {
            let p = SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
            if let v = calc.value(at: p) { values.append(v) }
        }
        let lo = values.min() ?? 0, hi = values.max() ?? 0
        #expect(hi > lo * 1.5, "the calculated density runs \(lo) to \(hi), which is nearly uniform; an electron-weighted sum should put sulphur far above carbon")
        // Far from every atom it must say NOTHING rather than zero.
        let away = SIMD3<Float>(900, 900, 900)
        #expect(calc.value(at: away) == nil, "the calculated map answered away from every atom, so solvent would be fed into the correlation as agreement")
    }

    // MARK: the selection that was built and never wired

    @Test("`residues well supported by density` works from the structure")
    func theSelectionIsWired() throws {
        var s = try Self.structure("1crn")
        let map = try Self.map()

        // Before: the refusal, which is what BOTH front ends gave for every
        // structure ever loaded, because nothing in `Sources/` assigned
        // `densitySupport`.
        let bare = SelectionEngine(structure: s)
        #expect(throws: (any Error).self) {
            _ = try bare.resolve(Canon.parse(
                "select residues well supported by density").object!)
        }

        s.annotateRSCC(from: map, named: "1crn_calc.ccp4")
        let wired = SelectionEngine(structure: s)
        let good = try wired.resolve(Canon.parse(
            "select residues well supported by density").object!)
        #expect(!good.atomIndices.isEmpty, "the selection is empty on a structure whose own calculated map it was correlated against")
        let bad = try wired.resolve(Canon.parse(
            "select residues not well supported by density").object!)
        #expect(Set(good.atomIndices).isDisjoint(with: Set(bad.atomIndices)),
                "a residue cannot be both well and not well supported")
    }

    // MARK: the deviation after an alignment

    @Test("a structure aligned to itself deviates nowhere")
    func alignedToItself() throws {
        let s = try Self.structure("1ubq")
        let a = try Aligner.align(mobile: s, named: "a", to: s, named: "b")
        let d = AlignmentDeviation.perResidue(alignment: a, mobile: s,
                                              reference: s)
        #expect(!d.isEmpty, "no residue was paired at all")
        let worst = d.values.max() ?? 99
        #expect(worst < 0.01, "the worst residue deviates \(worst) Å from ITSELF, so either the transform or the pairing is wrong")
    }

    @Test("two real structures deviate, and the spread is not uniform")
    func twoStructures() throws {
        // **1UBI AND 1UBQ WERE THE WRONG PAIR, and the control said so.**
        // They are the two crystal forms the §9 examples use, and they are
        // deposited in the SAME FRAME — centroids 0.2 Å apart, superposing
        // at 0.09 Å RMSD over all 76 CAs. So the transform is very nearly
        // the identity, the worst transformed pair came out at 0.205 Å, the
        // worst UNTRANSFORMED pair at 0.196 Å, and the control that was
        // supposed to show the transform mattering showed it not mattering:
        // it cannot discriminate on this pair, and the spread assertion
        // above it was reading noise at the second decimal place.
        //
        // 1D3Z is the NMR ensemble of the same protein, placed 115 Å away
        // and superposing at 0.52 Å. The alignment pairs its FIRST MODEL —
        // 76 residues, not 760 — which is what `align` reports, so the
        // ensemble hazard of the 2026-11-27 rows does not arise here.
        let m = try Self.structure("1d3z")
        let r = try Self.structure("1ubq")
        let a = try Aligner.align(mobile: m, named: "1d3z", to: r,
                                  named: "1ubq")
        let d = AlignmentDeviation.perResidue(alignment: a, mobile: m,
                                              reference: r)
        #expect(d.count > 50, "only \(d.count) residues were paired between two forms of the same protein")
        let lo = d.values.min() ?? 0, hi = d.values.max() ?? 0
        #expect(hi > lo * 2, "every residue deviates by about \(lo) Å, so this is the global RMSD wearing a per-residue costume")
        #expect(hi < 20, "a \(hi) Å deviation after superposition means the transform was not applied")
        // **THE MOVE-THE-CAUSE CONTROL.** Deviations measured WITHOUT the
        // transform must be far larger, or the transform is doing nothing
        // and the numbers above are measuring the files' placements.
        var untransformed: Float = 0
        for pair in a.residuePairs {
            let mi = Int(pair.mobile), ri = Int(pair.reference)
            guard mi < m.residues.count, ri < r.residues.count,
                  let ma = m.residues[mi].atoms.first(where: {
                      m.atomName($0) == "CA" }),
                  let ra = r.residues[ri].atoms.first(where: {
                      r.atomName($0) == "CA" }) else { continue }
            let p = SIMD3(m.atoms.x[ma], m.atoms.y[ma], m.atoms.z[ma])
            let q = SIMD3(r.atoms.x[ra], r.atoms.y[ra], r.atoms.z[ra])
            untransformed = max(untransformed, simd_length(p - q))
        }
        #expect(untransformed > hi * 10, "untransformed the worst pair is \(untransformed) Å and transformed it is \(hi) Å; if the transform does not move the number by an order of magnitude on files 115 Å apart, it is not being applied")
    }

    @Test("a residue with no partner is absent, not zero")
    func gapsAreAbsent() throws {
        let m = try Self.structure("1ubi")
        let r = try Self.structure("1ubq")
        let a = try Aligner.align(mobile: m, named: "1ubi", to: r,
                                  named: "1ubq")
        let d = AlignmentDeviation.perResidue(alignment: a, mobile: m,
                                              reference: r)
        // Both files carry waters and 1UBI has more residues than the
        // alignment pairs, so some index must be missing. Zero for those
        // would paint them as perfect matches.
        #expect(d.count < m.residues.count, "every residue in the file got a deviation, including the ones the alignment never paired")
        for (_, v) in d { #expect(v >= 0, "a negative deviation \(v)") }
    }

    @Test("unaligning drops the deviation with the transform")
    func unalignDropsIt() throws {
        var set = StructureSet()
        set.add(try Self.structure("1ubi"), as: "mutant")
        set.add(try Self.structure("1ubq"), as: "wild type")
        _ = try set.align("mutant", to: "wild type")
        #expect(set.structure("mutant")?.structure.rmsdByResidue != nil,
                "aligning recorded no per-residue deviation, so `colour the mutant by RMSD` would refuse right after an alignment succeeded")
        set.unalign("mutant")
        #expect(set.structure("mutant")?.structure.rmsdByResidue == nil,
                "the deviation survived `unalign`, so the figure would be coloured by distances to a superposition that no longer exists")
    }

    // MARK: fixtures

    static func map() throws -> VolumeMap {
        try MapReader().read(contentsOf: root
            .appendingPathComponent("fixtures/maps/1crn_calc.ccp4"))
    }

    static func structure(_ name: String) throws -> Structure {
        try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/\(name).cif"))
    }

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}
