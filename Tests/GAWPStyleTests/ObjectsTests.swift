import Foundation
import simd
import Testing
import GAWPData
@testable import GAWPGrammar
@testable import GAWPStyle

/// Separate objects, Marc's decision of 2027-01-01: `split atoms by
/// chain`, `tile`, `combine`. The design is in `Objects`.
///
/// The fixtures: 1ATP, a kinase (chain E, 2899 atoms with its ATP, its
/// two manganese ions and its waters) and a 20-residue inhibitor (chain
/// I, 171); and 1BL8, the KcsA channel, four chains.
private func fixture(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/cif/\(name)"))
}

private func run(_ lines: [String], on s: Structure,
                 loaded: [String] = []) throws -> MutationDispatch.Outcome {
    MutationDispatch.apply(try lines.map { try Canon.parse($0) },
                           to: s, loaded: loaded)
}

/// The extent of some atoms along a direction.
private func span(_ sel: Selection, in s: Structure,
                  along d: SIMD3<Float>) -> ClosedRange<Float> {
    var lo = Float.greatestFiniteMagnitude, hi = -lo
    for a in sel.atomIndices {
        let u = simd_dot(SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a]), d)
        lo = min(lo, u); hi = max(hi, u)
    }
    return lo...hi
}

@Suite("separate objects: split, tile, combine")
struct ObjectsTests {

    @Test("a split makes an object of each chain, and moves nothing")
    func split() throws {
        let s = try fixture("1atp.cif")
        let out = try run(["split atoms by chain"], on: s)
        #expect(out.refusals.isEmpty, "\(out.refusals)")
        #expect(out.objects.map(\.chain) == ["E", "I"],
                "\(out.objects.map(\.chain))")
        // Known values, by name: the whole of 1ATP is 3070 atoms.
        #expect(out.objects.map(\.atoms.count) == [2899, 171],
                "\(out.objects.map(\.atoms.count))")
        #expect(out.objects.map(\.atoms.count).reduce(0, +) == s.atomCount)
        #expect(out.structure.atoms.x == s.atoms.x, "a split moved atoms")
        #expect(!out.tiled)
        #expect(out.applied.first?.contains("chain E (2899 atoms)") == true,
                "\(out.applied)")
    }

    @Test("an object is the chain's atoms, the ones `chain E` selects")
    func sameAsTheChain() throws {
        let s = try fixture("1atp.cif")
        let out = try run(["split atoms by chain"], on: s)
        let engine = SelectionEngine(structure: s)
        for part in out.objects {
            let o = try #require(
                try Canon.parse("select \(part.phrase)").object)
            let chain = try engine.resolve(o)
            #expect(chain.atomIndices == part.atoms.atomIndices,
                    "\(part.phrase): \(chain.count) against \(part.atoms.count)")
        }
    }

    @Test("a tiling moves every object but leaves each one's shape alone")
    func tile() throws {
        let s = try fixture("1atp.cif")
        let out = try run(["split atoms by chain", "tile"], on: s)
        #expect(out.refusals.isEmpty, "\(out.refusals)")
        #expect(out.tiled)
        let t = out.structure
        // One rigid shift per object: every atom of it moved by the same
        // vector.
        for part in out.objects {
            let first = try #require(part.atoms.atomIndices.first)
            let shift = SIMD3(t.atoms.x[first] - s.atoms.x[first],
                              t.atoms.y[first] - s.atoms.y[first],
                              t.atoms.z[first] - s.atoms.z[first])
            #expect(simd_length(shift) > 1, "\(part.phrase) did not move")
            var worst: Float = 0
            for a in part.atoms.atomIndices {
                let d = SIMD3(t.atoms.x[a] - s.atoms.x[a],
                              t.atoms.y[a] - s.atoms.y[a],
                              t.atoms.z[a] - s.atoms.z[a]) - shift
                worst = max(worst, simd_length(d))
            }
            #expect(worst < 1e-3, "\(part.phrase) was bent by \(worst) Å")
        }
    }

    /// The point of a tiling, measured on what came out and not on the
    /// grid that was asked for: along the direction the two were moved
    /// apart in, their extents no longer meet.
    @Test("tiled objects do not overlap, and before it they did")
    func apart() throws {
        let s = try fixture("1atp.cif")
        let out = try run(["split atoms by chain", "tile"], on: s)
        let e = out.objects[0].atoms, i = out.objects[1].atoms
        func middle(_ sel: Selection, _ st: Structure) -> SIMD3<Float> {
            var c = SIMD3<Float>.zero
            for a in sel.atomIndices {
                c += SIMD3(st.atoms.x[a], st.atoms.y[a], st.atoms.z[a])
            }
            return c / Float(sel.count)
        }
        let along = simd_normalize(middle(i, out.structure)
                                   - middle(e, out.structure))
        let before = (span(e, in: s, along: along),
                      span(i, in: s, along: along))
        let after = (span(e, in: out.structure, along: along),
                     span(i, in: out.structure, along: along))
        #expect(before.0.overlaps(before.1),
                "the inhibitor was not in the kinase to begin with")
        #expect(!after.0.overlaps(after.1), "\(after)")
        let gap = after.1.lowerBound - after.0.upperBound
        #expect(gap > 3, "only \(gap) Å between them")
    }

    @Test("combine puts back the file's numbers, bit for bit")
    func combine() throws {
        let s = try fixture("1atp.cif")
        let out = try run(["split atoms by chain", "tile", "combine"], on: s)
        #expect(out.structure.atoms.x == s.atoms.x)
        #expect(out.structure.atoms.y == s.atoms.y)
        #expect(out.structure.atoms.z == s.atoms.z)
        #expect(out.objects.isEmpty, "\(out.objects.map(\.chain))")
        #expect(!out.tiled)
        // And the positive control: without the combine they differ.
        let tiled = try run(["split atoms by chain", "tile"], on: s)
        #expect(tiled.structure.atoms.x != s.atoms.x)
    }

    @Test("four chains make a two by two grid, one pitch apart")
    func four() throws {
        let s = try fixture("1bl8.cif")
        let out = try run(["split atoms by chain"], on: s)
        #expect(out.objects.count == 4, "\(out.objects.map(\.chain))")
        let grid = try #require(Objects.grid(out.objects, in: s))
        #expect(grid.columns == 2 && grid.rows == 2,
                "\(grid.columns) by \(grid.rows)")
        // The pitch is a tenth more than the widest object in the face,
        // so it is wider than any of them.
        // The grid's own directions. Worked out a second time from the
        // atoms in another order they came out 1.5 Å different: KcsA is
        // four-fold symmetric, so it has no one widest direction.
        let face = (across: grid.across, up: grid.up)
        #expect(abs(simd_dot(face.across, face.up)) < 1e-4)
        #expect(abs(simd_length(face.across) - 1) < 1e-4)
        for part in out.objects {
            let u = span(part.atoms, in: s, along: face.across)
            let v = span(part.atoms, in: s, along: face.up)
            #expect(u.upperBound - u.lowerBound < grid.pitch)
            #expect(v.upperBound - v.lowerBound < grid.pitch)
        }
        // After the tiling, neighbours' middles are one pitch apart.
        let t = try run(["split atoms by chain", "tile"], on: s).structure
        func middle(_ p: Objects.Part, _ d: SIMD3<Float>) -> Float {
            let r = span(p.atoms, in: t, along: d)
            return (r.lowerBound + r.upperBound) / 2
        }
        let across = abs(middle(out.objects[1], face.across)
                         - middle(out.objects[0], face.across))
        let down = abs(middle(out.objects[2], face.up)
                       - middle(out.objects[0], face.up))
        #expect(abs(across - grid.pitch) < 0.01,
                "across \(across) against a pitch of \(grid.pitch)")
        #expect(abs(down - grid.pitch) < 0.01,
                "down \(down) against a pitch of \(grid.pitch)")
    }

    /// The order a grid is read in: the first object top left, the
    /// second to its right, the next row below. Asked of where the atoms
    /// went, along the directions the figure is then shown by.
    @Test("the first object is top left, and the grid reads like a page")
    func readingOrder() throws {
        let s = try fixture("1bl8.cif")
        let out = try run(["split atoms by chain", "tile"], on: s)
        let face = try #require(out.face)
        func at(_ i: Int) -> (x: Float, y: Float) {
            let p = out.objects[i].atoms
            let u = span(p, in: out.structure, along: face.across)
            let v = span(p, in: out.structure, along: face.up)
            return ((u.lowerBound + u.upperBound) / 2,
                    (v.lowerBound + v.upperBound) / 2)
        }
        let a = at(0), b = at(1), c = at(2), d = at(3)
        #expect(b.x > a.x + 10 && abs(b.y - a.y) < 0.01, "A \(a), B \(b)")
        #expect(c.y < a.y - 10 && abs(c.x - a.x) < 0.01, "A \(a), C \(c)")
        #expect(d.x > c.x + 10 && abs(d.y - c.y) < 0.01, "C \(c), D \(d)")
        // And the face is gone when the objects are one again.
        let back = try run(["split atoms by chain", "tile", "combine"], on: s)
        #expect(back.face == nil)
        #expect(try run(["split atoms by chain"], on: s).face == nil)
    }

    @Test("five objects are three across and two down")
    func fiveCells() throws {
        let s = try fixture("1bl8.cif")
        let four = try run(["split atoms by chain"], on: s).objects
        let five = four + [four[0]]
        let grid = try #require(Objects.grid(five, in: s))
        #expect(grid.columns == 3 && grid.rows == 2,
                "\(grid.columns) by \(grid.rows)")
        #expect(grid.shifts.count == 5)
    }

    @Test("what cannot be done is said", arguments: [
        (["tile"], "there is one object"),
        (["combine", "tile"], "there is one object"),
        (["split the ligand by chain"], "is one chain"),
        (["split residue 9999 by chain"], "not in this structure"),
        (["split atoms by chain", "tile", "tile"], "already tiled"),
        (["split atoms by chain", "combine", "tile"], "there is one object"),
    ])
    func refused(_ lines: [String], _ reason: String) throws {
        let s = try fixture("1atp.cif")
        let out = try run(lines, on: s)
        #expect(out.refusals.count == 1, "\(out.refusals)")
        #expect(out.refusals.first?.contains(reason) == true,
                "\(out.refusals)")
    }

    @Test("several loaded structures are not objects of this kind")
    func several() throws {
        let s = try fixture("1atp.cif")
        let out = try run(["split atoms by chain", "tile"], on: s,
                          loaded: ["1atp", "the mutant"])
        #expect(out.refusals.count == 2, "\(out.refusals)")
        #expect(out.structure.atoms.x == s.atoms.x)
        #expect(out.objects.isEmpty)
    }

    /// The list is replayed from the file, so a mutation made between a
    /// split and a tiling is there after both — and after the combine.
    @Test("a mutation in between survives the tiling and the combine")
    func mutation() throws {
        let s = try fixture("1atp.cif")
        let lines = ["split atoms by chain",
                     "mutate residue 72 of chain E to alanine", "tile"]
        let mutated = try run([lines[1]], on: s)
        #expect(mutated.structure.atomCount != s.atomCount,
                "the mutation changed no atom count; pick another residue")
        let tiled = try run(lines, on: s)
        #expect(tiled.refusals.isEmpty, "\(tiled.refusals)")
        #expect(tiled.structure.atomCount == mutated.structure.atomCount)
        #expect(tiled.objects.map(\.atoms.count).reduce(0, +)
                    == mutated.structure.atomCount)
        let back = try run(lines + ["combine"], on: s)
        #expect(back.structure.atoms.x == mutated.structure.atoms.x)
        #expect(back.structure.atomCount == mutated.structure.atomCount)
    }

    @Test("one step says what that statement did, and nothing earlier")
    func step() throws {
        let s = try fixture("1atp.cif")
        let split = try Canon.parse("split atoms by chain")
        let tile = try Canon.parse("tile")
        let combine = try Canon.parse("combine")
        let a = MutationDispatch.step(split, after: [], from: s)
        #expect(a.said.count == 1 && a.refused.isEmpty, "\(a.said)")
        let b = MutationDispatch.step(tile, after: [split], from: s)
        #expect(b.said.count == 1, "\(b.said)")
        #expect(b.said.first?.contains("grid of 2 by 1") == true,
                "\(b.said)")
        let c = MutationDispatch.step(combine, after: [split, tile], from: s)
        #expect(c.said.first?.contains("back where the file has them") == true,
                "\(c.said)")
        #expect(c.structure.atoms.x == s.atoms.x)
        let d = MutationDispatch.step(combine, after: [], from: s)
        #expect(d.said.isEmpty && d.refused.count == 1, "\(d.refused)")
        // A split alone is combined without a word about the file.
        let e = MutationDispatch.step(combine, after: [split], from: s)
        #expect(e.said.first == "2 objects are one again", "\(e.said)")
    }

    @Test("the coordinates are concerned by a split and a tiling only")
    func concerns() throws {
        let s = try fixture("1atp.cif")
        func asks(_ lines: [String]) throws -> Bool {
            MutationDispatch.concerns(try lines.map { try Canon.parse($0) },
                                      in: s, loaded: [])
        }
        #expect(try asks(["split atoms by chain"]))
        #expect(try asks(["split atoms by chain", "tile"]))
        #expect(try !asks(["split atoms by chain", "tile", "combine"]))
        #expect(try !asks(["show the protein as cartoon"]))
    }
}
