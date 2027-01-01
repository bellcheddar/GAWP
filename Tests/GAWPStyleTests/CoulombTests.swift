import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

/// **`colour the surface by electrostatics`**, 2026-12-31: Coulomb's law
/// over the formal charges, which is what the other viewers draw for the
/// same words. Refused until now for wanting a Poisson–Boltzmann solve.
///
/// Every number here is `scripts/coulomb_check.py`'s — numpy over the
/// mmCIF, sharing no code with `Coulomb.swift` — and the net charge was
/// counted a third way, by residue name: 33 Lys, 18 Arg, 24 Glu, 21 Asp,
/// two C-termini, two phospho-residues, ATP and two manganese add to
/// zero, and chain I's true N-terminus makes it +1.
@Suite("electrostatics is a Coulomb potential of the formal charges")
struct CoulombTests {

    private func structure(_ name: String) throws -> Structure {
        var dir = URL(fileURLWithPath: #filePath)
        dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
        dir.deleteLastPathComponent()
        return try MMCIFReader().read(
            contentsOf: dir.appendingPathComponent("fixtures/cif/\(name).cif"))
    }

    private func atom(_ s: Structure, _ comp: String, _ seq: Int,
                      _ name: String) throws -> Int {
        for r in s.residues where r.compID == comp && r.authSeqID == seq {
            for a in r.atoms where s.atomName(a) == name { return a }
        }
        throw NSError(domain: "no \(comp) \(seq) \(name)", code: 1)
    }

    private func charge(_ s: Structure, _ q: [Float], of comp: String) -> Float {
        var sum: Float = 0
        for r in s.residues where r.compID == comp {
            for a in r.atoms { sum += q[a] }
        }
        return sum
    }

    @Test("the charges are the ones anyone would count")
    func theCharges() throws {
        let s = try structure("1atp")
        let q = Coulomb.charges(s)
        let census = Coulomb.census(s)
        #expect(census.atoms == 197, "\(census.atoms) charged atoms")
        #expect(abs(census.net - 1) < 1e-3, "net \(census.net)")
        #expect(abs(charge(s, q, of: "ATP") + 4) < 1e-3)
        #expect(abs(charge(s, q, of: "MN") - 4) < 1e-3)
        #expect(abs(charge(s, q, of: "TPO") + 2) < 1e-3)
        // **THE ONE THAT WAS WRONG.** Two of this residue's phosphate
        // oxygens are 1.78 Å apart in the model; at a 1.85 Å bond limit
        // they were bonded to each other and the group was neutral.
        #expect(abs(charge(s, q, of: "SEP") + 2) < 1e-3,
                "\(charge(s, q, of: "SEP"))")
        #expect(abs(charge(s, q, of: "HIS")) < 1e-6, "histidine is neutral")
        #expect(abs(charge(s, q, of: "HOH")) < 1e-6)
    }

    /// Chain E's first modelled residue is position 15 of its sequence,
    /// so it has no terminus to charge; chain I's is position 1.
    @Test("a chain whose start was not observed has no N-terminus")
    func theTerminus() throws {
        let s = try structure("1atp")
        let q = Coulomb.charges(s)
        #expect(q[try atom(s, "VAL", 15, "N")] == 0)
        #expect(q[try atom(s, "THR", 5, "N")] == 1)
        // Ubiquitin: eleven acids, eleven bases, both termini: nothing.
        let ubq = try structure("1ubq")
        let census = Coulomb.census(ubq)
        #expect(census.atoms == 44, "\(census.atoms)")
        #expect(abs(census.net) < 1e-3, "net \(census.net)")
    }

    @Test("the potential is numpy's", arguments: [
        ("LYS", 72, "NZ", -2.0338), ("GLU", 91, "OE1", -4.9279),
        ("ATP", 355, "PG", -8.8867), ("ATP", 355, "O1G", -6.2398),
        ("MN", 351, "MN", -0.9547), ("ASP", 184, "OD1", -5.3644),
        ("ARG", 18, "NH1", 1.2416), ("GLY", 50, "CA", 0.0057),
    ])
    func thePotential(_ comp: String, _ seq: Int, _ name: String,
                      _ want: Double) throws {
        let s = try structure("1atp")
        let phi = try #require(Coulomb.perAtom(s))
        let got = Double(phi[try atom(s, comp, seq, name)])
        #expect(abs(got - want) < 0.01, "\(got) against \(want)")
    }

    @Test("the whole of it is numpy's, end to end")
    func theExtent() throws {
        let s = try structure("1atp")
        let phi = try #require(Coulomb.perAtom(s))
        #expect(abs(Double(phi.min()!) + 16.942) < 0.01, "\(phi.min()!)")
        #expect(abs(Double(phi.max()!) - 15.643) < 0.01, "\(phi.max()!)")
        let mean = Double(phi.reduce(0, +)) / Double(phi.count)
        #expect(abs(mean + 0.182) < 0.01, "\(mean)")
    }

    /// The range is fixed at ±10 and not fitted: a potential scaled to its
    /// own extremes makes every protein look equally charged. So the
    /// strongest negative atom and one past the limit take the same slot,
    /// and zero sits in the middle.
    @Test("it is drawn on a fixed scale, and the key says what it is")
    func theScale() throws {
        let s = try structure("1atp")
        #expect(ColourScheme.canDraw("electrostatics"))
        let idx = try #require(ColourScheme.indices(for: "electrostatics",
                                                    in: s))
        let phi = try #require(Coulomb.perAtom(s))
        let lowest = try #require(phi.indices.min { phi[$0] < phi[$1] })
        let highest = try #require(phi.indices.max { phi[$0] < phi[$1] })
        let beyond = try #require(phi.indices.first {
            phi[$0] < -Coulomb.limit && $0 != lowest
        })
        #expect(idx[lowest] == idx[beyond])
        #expect(idx[lowest] != idx[highest])
        #expect(Set(idx).count > 20, "\(Set(idx).count) colours")
        let key = try #require(Ramps.default(for: "electrostatics"))
        #expect(key.name == "Coulomb potential")
        #expect(key.domain?.min == -10 && key.domain?.max == 10)
        #expect(key.units == "kcal/(mol·e)")
        #expect(key.convention?.contains("formal charges") == true)
        // And `charge` keeps its own key: they are different things.
        #expect(Ramps.default(for: "charge")?.name == "charge")
    }

    @Test("ChimeraX's command is the one sentence", arguments: [
        ("coulombic protein", "show the protein as surface by electrostatics"),
        ("coulombic protein key true",
         "show the protein as surface by electrostatics"),
        ("coulombic /E range -5,5",
         "show chain E as surface by electrostatics from -5 to 5"),
    ])
    func chimeraX(_ said: String, _ want: String) throws {
        #expect(try Canon.parse(said).render() == want)
    }

    @Test("and an option that changes the calculation is refused by name")
    func anOption() {
        #expect(throws: (any Error).self) {
            try Canon.parse("coulombic protein dielectric 10")
        }
    }
}
