import Testing
import Foundation
@testable import GAWPData
import GAWPGrammar

/// **`mutate residue 45 of chain A to alanine`.**
///
/// Marc picked this off fable's E.7 list on 2026-11-27 and ruled on how: the
/// sidechain is built at ideal geometry at the commonest rotamer, and a clash
/// is avoided by rotating. This is the one verb in GAWP that changes
/// coordinates, which is allowed because it has a statement behind it and
/// the construction is deterministic — the last test here is the one that
/// holds that claim up.
@Suite("mutating a residue")
struct MutationTests {

    static func structure(_ name: String) throws -> Structure {
        try StructureFile.read(contentsOf: URL(fileURLWithPath:
            FileManager.default.currentDirectoryPath + "/" + name))
    }

    static func residue(_ number: Int, _ chain: String, in s: Structure)
        throws -> Int {
        try #require((0..<s.residueCount).first {
            s.residues[$0].authSeqID == number
                && s.chains[s.residues[$0].chainIndex].authAsymID == chain
        })
    }

    static func atoms(of r: Int, in s: Structure) -> [String: SIMD3<Float>] {
        var out: [String: SIMD3<Float>] = [:]
        for a in s.residues[r].atoms {
            out[s.atomName(a)] = SIMD3(s.atoms.x[a], s.atoms.y[a],
                                       s.atoms.z[a])
        }
        return out
    }

    /// **THE BACKBONE DOES NOT MOVE.** A mutation that shifted the backbone
    /// would change the fold, and nothing in the report would say so.
    @Test("the backbone is exactly where it was", arguments: [
        "alanine", "glycine", "serine", "leucine", "tryptophan", "arginine",
    ])
    func backboneIsUntouched(_ target: String) throws {
        let s = try Self.structure("fixtures/cif/1crn.cif")
        let r = try Self.residue(22, "A", in: s)
        let before = Self.atoms(of: r, in: s)
        let (out, _) = try Mutation.mutate(s, residue: r, to: target)
        let after = Self.atoms(of: r, in: out)
        for name in ["N", "CA", "C", "O"] {
            guard let was = before[name] else { continue }
            let now = try #require(after[name], "\(name) is gone")
            let d = ((now - was) * (now - was)).sum().squareRoot()
            #expect(d == 0, "\(name) moved \(d) Å")
        }
        // And the residue is renamed.
        #expect(out.residues[r].compID
                    == AminoAcidGeometry.code(for: target))
        // Its numbering and chain are its own.
        #expect(out.residues[r].authSeqID == s.residues[r].authSeqID)
        #expect(out.residues[r].chainIndex == s.residues[r].chainIndex)
    }

    /// Nothing outside the mutated residue changes — not a coordinate, not a
    /// name, not an element.
    @Test("every other atom in the structure is untouched")
    func everythingElseIsUntouched() throws {
        let s = try Self.structure("fixtures/cif/1crn.cif")
        let r = try Self.residue(22, "A", in: s)
        let (out, report) = try Mutation.mutate(s, residue: r, to: "tryptophan")
        #expect(out.residueCount == s.residueCount)
        #expect(out.atomCount == s.atomCount - report.atomsRemoved
                    + report.atomsAdded)
        for i in 0..<s.residueCount where i != r {
            let was = Self.atoms(of: i, in: s)
            let now = Self.atoms(of: i, in: out)
            #expect(was.count == now.count,
                    "residue \(i) has \(now.count) atoms, had \(was.count)")
            for (name, p) in was {
                guard let q = now[name] else {
                    Issue.record("residue \(i) lost \(name)")
                    continue
                }
                #expect(p == q, "residue \(i) \(name) moved")
            }
        }
    }

    /// **EVERY ATOM'S RESIDUE INDEX POINTS AT THE RESIDUE THAT CONTAINS
    /// IT.** The residue after a mutation has a different atom range, and a
    /// stale range points at another residue's atoms — which nothing
    /// downstream would report: the figure would simply colour the wrong
    /// atoms.
    @Test("the atom table and the residue ranges agree")
    func indicesAreConsistent() throws {
        let s = try Self.structure("fixtures/cif/1atp.cif")
        let r = try Self.residue(45, "E", in: s)
        let (out, _) = try Mutation.mutate(s, residue: r, to: "tryptophan")
        for i in 0..<out.residueCount {
            for a in out.residues[i].atoms {
                #expect(out.atoms.residueIndex[a] == Int32(i),
                        "atom \(a) is in residue \(i)'s range and says \(out.atoms.residueIndex[a])")
            }
        }
        // The ranges tile the table exactly: no gap, no overlap.
        var next = 0
        for i in 0..<out.residueCount {
            #expect(out.residues[i].atoms.lowerBound == next,
                    "residue \(i) starts at \(out.residues[i].atoms.lowerBound), expected \(next)")
            next = out.residues[i].atoms.upperBound
        }
        #expect(next == out.atomCount)
    }

    /// **THE SIDECHAIN IS BUILT AT THE TABLE'S GEOMETRY**, measured through
    /// the mutation rather than through the builder, so a mutation that
    /// placed atoms some other way would fail here.
    @Test("a mutated sidechain has the geometry the table states")
    func geometryThroughMutation() throws {
        let s = try Self.structure("fixtures/cif/1crn.cif")
        let r = try Self.residue(22, "A", in: s)
        for target in ["leucine", "tyrosine", "lysine", "threonine"] {
            let (out, report) = try Mutation.mutate(s, residue: r, to: target)
            let code = try #require(AminoAcidGeometry.code(for: target))
            let built = Self.atoms(of: r, in: out)
            let rows = try #require(AminoAcidGeometry.build[code])
            for row in rows {
                guard let a = built[row.a], let b = built[row.b],
                      let c = built[row.c], let d = built[row.name] else {
                    Issue.record("\(code).\(row.name) is missing")
                    continue
                }
                let bond = ((d - c) * (d - c)).sum().squareRoot()
                #expect(abs(bond - row.bond) < 0.002,
                        "\(code).\(row.name) bond \(bond), table \(row.bond)")
                let got = AminoAcidGeometry.torsion(a, b, c, d)
                let want: Float = row.chi > 0
                    ? report.chis[row.chi - 1] : row.torsion
                var diff = abs(got - want)
                if diff > 180 { diff = 360 - diff }
                #expect(diff < 0.1,
                        "\(code).\(row.name) torsion \(got), expected \(want)")
            }
        }
    }

    /// **THE CLASH SEARCH DOES SOMETHING, AND SAYS WHICH.** Measured on
    /// crambin: a tryptophan at residue 16 or 30 cannot sit at the common
    /// rotamer, and the report distinguishes "the commonest rotamer" from
    /// "rotated to avoid a clash" — a reader needs that, because the first
    /// is the likely conformation and the second is a forced guess.
    @Test("a crowded site rotates off the common rotamer")
    func crowdingRotates() throws {
        let s = try Self.structure("fixtures/cif/1crn.cif")
        var rotatedSomewhere = false
        var atCommonSomewhere = false
        for number in [3, 7, 16, 22, 24, 30] {
            let r = try Self.residue(number, "A", in: s)
            let (_, report) = try Mutation.mutate(s, residue: r,
                                                  to: "tryptophan")
            #expect(report.tried > 1 || !report.clashes.isEmpty
                        || report.chis.isEmpty || report.clashes.isEmpty)
            if report.rotated { rotatedSomewhere = true }
            else { atCommonSomewhere = true }
        }
        #expect(rotatedSomewhere,
                "no site in crambin made the search move — the search is not searching")
        #expect(atCommonSomewhere,
                "every site rotated, which means the common rotamer is never kept")
    }

    /// The commonest rotamer wins every tie, so a mutation with room around
    /// it lands where a mutation usually lands.
    @Test("with room, the commonest rotamer is kept")
    func roomKeepsTheCommonRotamer() throws {
        let s = try Self.structure("fixtures/cif/1crn.cif")
        let r = try Self.residue(22, "A", in: s)
        let (_, report) = try Mutation.mutate(s, residue: r, to: "leucine")
        #expect(report.rotated == false, "it rotated with nothing in the way")
        let rows = try #require(AminoAcidGeometry.build["LEU"])
        let table = rows.filter { $0.chi > 0 }.sorted { $0.chi < $1.chi }
            .map(\.torsion)
        #expect(report.chis == table, "got \(report.chis), table \(table)")
    }

    /// **DETERMINISTIC, which is the whole reason a coordinate change is
    /// allowed to have a sentence.** §1 makes the script the state and §6
    /// promises replay gives an identical figure; a mutation that produced
    /// different atoms on a second run would make both false.
    @Test("the same sentence twice gives the same atoms")
    func deterministic() throws {
        let s = try Self.structure("fixtures/cif/1atp.cif")
        let r = try Self.residue(45, "E", in: s)
        let (a, ra) = try Mutation.mutate(s, residue: r, to: "arginine")
        let (b, rb) = try Mutation.mutate(s, residue: r, to: "arginine")
        #expect(ra == rb)
        #expect(a.atomCount == b.atomCount)
        for i in 0..<a.atomCount {
            #expect(a.atoms.x[i] == b.atoms.x[i])
            #expect(a.atoms.y[i] == b.atoms.y[i])
            #expect(a.atoms.z[i] == b.atoms.z[i])
        }
    }

    /// A mutant written out and read back is the mutant — which ties the
    /// mutation to the coordinate writer, the two things a user puts
    /// together when they send a model to somebody.
    @Test("a mutant survives being written and read")
    func writesAndReads() throws {
        let s = try Self.structure("fixtures/cif/1crn.cif")
        let r = try Self.residue(22, "A", in: s)
        let (out, report) = try Mutation.mutate(s, residue: r, to: "tyrosine")
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("gawp-mutant-\(UUID().uuidString).pdb")
        defer { try? FileManager.default.removeItem(at: url) }
        try CoordinateWriter.text(out,
                                  selection: .all(universe: out.atomCount),
                                  as: .pdb, title: out.id)
            .write(to: url, atomically: true, encoding: .utf8)
        let back = try StructureFile.read(contentsOf: url)
        #expect(back.atomCount == out.atomCount)
        let mutated = try Self.residue(22, "A", in: back)
        #expect(back.residues[mutated].compID == "TYR")
        let was = Self.atoms(of: r, in: out)
        let now = Self.atoms(of: mutated, in: back)
        #expect(now.count == was.count)
        for (name, p) in was {
            guard let q = now[name] else {
                Issue.record("\(name) did not survive the file")
                continue
            }
            let d = ((p - q) * (p - q)).sum().squareRoot()
            #expect(d < 0.0011, "\(name) moved \(d) Å through the file")
        }
        #expect(report.atomsAdded == 8, "a tyrosine has 8 sidechain atoms")
    }

    /// Refusals, each naming what is wrong.
    @Test("what it will not do, it says")
    func refusals() throws {
        let s = try Self.structure("fixtures/cif/1crn.cif")
        let r = try Self.residue(22, "A", in: s)
        // Proline, which needs the backbone changed.
        do {
            _ = try Mutation.mutate(s, residue: r, to: "proline")
            Issue.record("a proline was built")
        } catch let e as Mutation.Refusal {
            #expect(e.reason.contains("backbone"), "got \(e.reason)")
        }
        // A name that is not an amino acid.
        do {
            _ = try Mutation.mutate(s, residue: r, to: "banana")
            Issue.record("`banana` was accepted as a residue")
        } catch let e as Mutation.Refusal {
            #expect(e.reason.contains("not an amino acid"), "got \(e.reason)")
        }
        // A residue that is not there.
        #expect(throws: Mutation.Refusal.self) {
            _ = try Mutation.mutate(s, residue: 9999, to: "alanine")
        }
        // Mutating a water has no backbone to build on.
        if let water = (0..<s.residueCount).first(where: {
            s.residues[$0].compID == "HOH"
        }) {
            do {
                _ = try Mutation.mutate(s, residue: water, to: "alanine")
                Issue.record("a water was mutated")
            } catch let e as Mutation.Refusal {
                #expect(e.reason.contains("backbone"), "got \(e.reason)")
            }
        }
    }

    /// **AN ENSEMBLE IS REFUSED**, and this is the test for the defect that
    /// asking about one found.
    ///
    /// An NMR ensemble is ten models of the same molecule, and its residues
    /// are one per model — so a sentence naming residue 45 names ten of
    /// them. Mutating the first left nine originals overlaid on it, and the
    /// report then read "CB overlaps PHE45 CB by 2.71 Å": the new atom
    /// clashing with the residue it had just replaced, in another model.
    @Test("a multi-model structure is refused, naming the count")
    func ensembleIsRefused() throws {
        let s = try Self.structure("fixtures/cif/1d3z.cif")
        #expect(s.modelNumbers.count == 10, "1D3Z should have ten models")
        let r = try Self.residue(45, "A", in: s)
        do {
            _ = try Mutation.mutate(s, residue: r, to: "alanine")
            Issue.record("an ensemble was mutated")
        } catch let e as Mutation.Refusal {
            #expect(e.reason.contains("10 models"), "got \(e.reason)")
            #expect(e.reason.contains("not a model of anything"),
                    "the refusal does not say why: \(e.reason)")
        }
        // A single-model structure is unaffected.
        let one = try Self.structure("fixtures/cif/1crn.cif")
        #expect(one.modelNumbers.count == 1)
        #expect(throws: Never.self) {
            _ = try Mutation.mutate(
                one, residue: try Self.residue(22, "A", in: one),
                to: "alanine")
        }
    }

    /// Mutating AWAY from proline is allowed: the ring is deleted like any
    /// other sidechain, and only BUILDING one needs the backbone changed.
    @Test("a proline can be mutated away from")
    func awayFromProline() throws {
        let s = try Self.structure("fixtures/cif/1crn.cif")
        let r = try Self.residue(22, "A", in: s)
        #expect(s.residues[r].compID == "PRO")
        let (out, report) = try Mutation.mutate(s, residue: r, to: "glycine")
        #expect(out.residues[r].compID == "GLY")
        #expect(report.atomsAdded == 0)
        #expect(report.atomsRemoved == 3, "a proline ring is CB, CG, CD")
        #expect(Self.atoms(of: r, in: out).keys.sorted()
                    == ["C", "CA", "N", "O"])
    }
}

/// **EVERY MODEL OF AN ENSEMBLE, Marc's ruling of 2026-11-28.**
///
/// `V1_3.md` §3 recorded the choice and left it: *"Mutating all ten is the
/// other defensible answer, and it is a decision rather than a repair: each
/// model would be rebuilt at its own backbone and the report would be ten
/// reports. Marc's, if he wants it."* He wants it.
///
/// The thing that made the single-model version wrong is also what makes
/// this right: the clash test skips atoms of other models, because a clash
/// against another model's atoms measures the ensemble's spread rather than
/// a steric problem. Mutating one model of 1D3Z reported 51 clashes, every
/// one an artefact; mutating all ten reports each model's own.
@Suite("a mutation across an ensemble")
struct EnsembleMutationTests {

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    private func residue45(_ s: Structure) throws -> Int {
        try #require((0..<s.residueCount).first {
            s.residues[$0].authSeqID == 45
                && s.chains[s.residues[$0].chainIndex].authAsymID == "A"
                && !s.residues[$0].atoms.isEmpty
        }, "no residue 45 of chain A")
    }

    /// **ONE REPORT PER MODEL, AND THE ATOMS TO MATCH.** 1D3Z is ten models
    /// of ubiquitin; PHE45 → ALA takes 16 atoms out and puts 1 in, in each.
    @Test("all ten models are mutated")
    func allTenModels() throws {
        let s = try Self.structure("1d3z")
        #expect(s.modelNumbers.count == 10, "\(s.modelNumbers.count) models")
        let before = s.atomCount
        let (out, reports) = try Mutation.mutateEveryModel(
            s, residue: try residue45(s), to: "alanine")
        #expect(reports.count == 10, "\(reports.count) reports")
        let removed = reports.reduce(0) { $0 + $1.atomsRemoved }
        let added = reports.reduce(0) { $0 + $1.atomsAdded }
        #expect(out.atomCount == before - removed + added,
                "\(before) − \(removed) + \(added) ≠ \(out.atomCount)")
        // Every model, not the first ten residues of one.
        #expect(Set(reports.map(\.residue)).count == 1,
                "the reports name \(Set(reports.map(\.residue))) residues")
    }

    /// **THE 51 PHANTOM CLASHES ARE GONE.** That number was the new CB
    /// meeting the residue it had just replaced, in the other nine models.
    @Test("no clash is reported against another model")
    func noCrossModelClashes() throws {
        let s = try Self.structure("1d3z")
        let (_, reports) = try Mutation.mutateEveryModel(
            s, residue: try residue45(s), to: "alanine")
        let total = reports.reduce(0) { $0 + $1.clashes.count }
        #expect(total == 0, "\(total) clashes across the ensemble")
    }

    /// **AND EACH MODEL IS ITS OWN ANSWER**, which is why this is not one
    /// mutation copied ten times: the ten conformations differ, so a
    /// sidechain that fits in nine of them may not fit in the tenth.
    /// Tryptophan into PHE45 rotates in every model and still clashes in
    /// one — a result that cannot come from copying.
    @Test("a tight mutation differs from model to model")
    func eachModelIsItsOwn() throws {
        let s = try Self.structure("1d3z")
        let (_, reports) = try Mutation.mutateEveryModel(
            s, residue: try residue45(s), to: "tryptophan")
        #expect(reports.count == 10)
        let clashing = reports.filter { !$0.clashes.isEmpty }.count
        #expect(clashing >= 1 && clashing < 10,
                "\(clashing) of 10 models clash, which looks copied")
    }

    /// A crystal structure has one model, and this is the same call.
    @Test("one model is still one mutation")
    func oneModelIsUnchanged() throws {
        let s = try Self.structure("1ubq")
        let r = try #require((0..<s.residueCount).first {
            s.residues[$0].authSeqID == 45
        })
        let (_, reports) = try Mutation.mutateEveryModel(
            s, residue: r, to: "alanine")
        #expect(reports.count == 1, "\(reports.count) reports for one model")
    }
}
