import Testing
import Foundation
@testable import GAWPData

/// **THE NUMBERS IN `AminoAcidGeometry` ARE MEASURED, AND THIS IS WHERE THAT
/// IS CHECKED.**
///
/// Marc chose "ideal geometry, commonest rotamer" for `mutate` on
/// 2026-11-27. I told him in asking that bond lengths, angles and rotamer chi
/// values written from memory would be the plausible-looking answer R2
/// forbids, because nobody could check them offline. This suite is the answer
/// to that: the table is re-measured from the structures in the checkout on
/// every run, and the construction is checked by rebuilding real residues and
/// comparing every atom to where it actually is.
@Suite("the sidechain geometry is measured, not recalled")
struct AminoAcidGeometryTests {

    static func structure(_ name: String) throws -> Structure {
        try StructureFile.read(contentsOf: URL(fileURLWithPath:
            FileManager.default.currentDirectoryPath + "/" + name))
    }

    /// Atoms of one residue, by name — **ONE ALTERNATE CONFORMATION
    /// ONLY.**
    ///
    /// The first version took the last atom of each name whatever its
    /// altloc, which mixes conformer A's CB with conformer B's CG. Arg 134
    /// of 1ATP rebuilt 4.2 Å from itself, starting with a CB 1.2 Å out —
    /// and the CB is built from the backbone alone, so a wrong CB meant the
    /// backbone it was given was not one residue's backbone.
    ///
    /// This matters beyond the test: `Mutation` builds on a backbone too,
    /// and a sidechain placed on a mixed backbone would be in a place no
    /// conformer of that residue occupies.
    static func atoms(of r: Int, in s: Structure) -> [String: SIMD3<Float>] {
        var out: [String: SIMD3<Float>] = [:]
        for a in s.residues[r].atoms {
            let alt = s.atoms.altLoc[a]
            guard alt == 0 || alt == UInt8(ascii: "A") else { continue }
            out[s.atomName(a)] = SIMD3(s.atoms.x[a], s.atoms.y[a],
                                       s.atoms.z[a])
        }
        return out
    }

    /// **`place` AND `torsion` ARE INVERSES.** A sign error in either makes
    /// every sidechain a mirror image of itself, which looks entirely
    /// reasonable in a picture — so it is checked directly, over torsions
    /// all the way round the circle.
    @Test("an atom placed at a torsion measures back at that torsion")
    func placeAndMeasureAgree() {
        let a = SIMD3<Float>(1.2, -0.4, 0.3)
        let b = SIMD3<Float>(0, 0, 0)
        let c = SIMD3<Float>(1.5, 0.2, -0.1)
        for want in stride(from: Float(-180), through: 170, by: 10) {
            let d = AminoAcidGeometry.place(a: a, b: b, c: c, bond: 1.52,
                                            angle: 113.5, torsion: want)
            let got = AminoAcidGeometry.torsion(a, b, c, d)
            let diff = abs(((got - want + 540).truncatingRemainder(
                dividingBy: 360)) - 180)
            #expect(diff < 0.05, "placed at \(want), measured \(got)")
            // And the bond and angle come back too.
            let bond = (d - c).squareRoot0()
            #expect(abs(bond - 1.52) < 0.001, "bond came back \(bond)")
        }
    }

    /// **THE SIGN CONVENTION IS IUPAC, pinned against an α-helix.**
    ///
    /// φ ≈ −57° and ψ ≈ −47° in a helix. The script that measured the table
    /// had the opposite sign on its first run and reported +60/+43 for
    /// 1CRN's helix, which is how this came to be checked rather than
    /// assumed. If this test ever passes with positive numbers, every
    /// torsion in the table is mirrored.
    @Test("a helix reads negative phi and negative psi")
    func helixSignsAreNegative() throws {
        let s = try Self.structure("fixtures/cif/1crn.cif")
        var negative = 0, measured = 0
        for r in 1..<(s.residueCount - 1) {
            let prev = Self.atoms(of: r - 1, in: s)
            let this = Self.atoms(of: r, in: s)
            let next = Self.atoms(of: r + 1, in: s)
            guard let cPrev = prev["C"], let n = this["N"],
                  let ca = this["CA"], let c = this["C"],
                  let nNext = next["N"] else { continue }
            let phi = AminoAcidGeometry.torsion(cPrev, n, ca, c)
            let psi = AminoAcidGeometry.torsion(n, ca, c, nNext)
            // Helical: phi about -60, psi about -45.
            if abs(phi + 60) < 25, abs(psi + 45) < 25 { negative += 1 }
            measured += 1
        }
        #expect(measured > 30, "only \(measured) residues measured")
        // 1CRN is two short helices and a sheet: a quarter of it is helical.
        #expect(negative > 8,
                "\(negative) of \(measured) residues read as right-handed helical — if this is 0 the torsion sign is inverted")
    }

    /// **THE CONSTRUCTION IS EXACT, and this is the test that says so.**
    ///
    /// Every built atom is measured back against its three parents: the bond
    /// to the third, the angle at the third, the torsion about the second.
    /// All three must equal what the table asked for, to a thousandth of an
    /// angstrom and a twentieth of a degree. That is what catches a wrong
    /// parent, a transposed row, or the frame error this found on its first
    /// run — `place` used `a - b` where the construction needs `b - a`,
    /// which negates two axes and maps every torsion to torsion + 180. The
    /// bond and the angle were exactly right, so every atom was in a
    /// perfectly plausible place and every rotamer was the wrong one.
    ///
    /// Run from a REAL backbone, and at chi angles that are not the table's,
    /// so the test cannot pass by the table agreeing with itself.
    @Test("every built atom sits at exactly the internal coordinates asked for")
    func constructionIsExact() throws {
        let s = try Self.structure("fixtures/cif/1atp.cif")
        // Any complete backbone will do; the construction is independent of
        // which residue was there before.
        var backbone: [String: SIMD3<Float>]?
        for r in 0..<s.residueCount {
            let a = Self.atoms(of: r, in: s)
            if a["N"] != nil, a["CA"] != nil, a["C"] != nil {
                backbone = a
                break
            }
        }
        let bb = try #require(backbone)
        var checked = 0
        for (res, rows) in AminoAcidGeometry.build where !rows.isEmpty {
            for chiSet in [[1: Float(-60), 2: 180, 3: 60, 4: -170],
                           [1: Float(177), 2: -65, 3: -175, 4: 62]] {
                guard let built = AminoAcidGeometry.sidechain(
                    residue: res, backbone: bb, chis: chiSet) else {
                    Issue.record("\(res) would not build")
                    continue
                }
                var at = bb
                for atom in built { at[atom.name] = atom.position }
                for row in rows {
                    guard let a = at[row.a], let b = at[row.b],
                          let c = at[row.c], let d = at[row.name] else {
                        Issue.record("\(res).\(row.name) has no parents")
                        continue
                    }
                    let bond = ((d - c) * (d - c)).sum().squareRoot()
                    #expect(abs(bond - row.bond) < 0.001,
                            "\(res).\(row.name) bond \(bond), asked \(row.bond)")
                    let u = AminoAcidGeometry.normalise(b - c)
                    let v = AminoAcidGeometry.normalise(d - c)
                    let ang = acos(max(-1, min(1, AminoAcidGeometry.dot(u, v))))
                        * 180 / .pi
                    #expect(abs(ang - row.angle) < 0.05,
                            "\(res).\(row.name) angle \(ang), asked \(row.angle)")
                    let want = row.chi > 0
                        ? (chiSet[row.chi] ?? row.torsion) : row.torsion
                    let got = AminoAcidGeometry.torsion(a, b, c, d)
                    var diff = abs(got - want)
                    if diff > 180 { diff = 360 - diff }
                    #expect(diff < 0.05,
                            "\(res).\(row.name) torsion \(got), asked \(want)")
                    checked += 1
                }
            }
        }
        #expect(checked > 120, "only \(checked) atoms built")
    }

    /// **AND IT LANDS ON REAL ATOMS, measured where that question is
    /// answerable.**
    ///
    /// Rebuilt at a residue's OWN chi angles, the shallow atoms — CB and the
    /// first sidechain atom — depend on little more than one bond, one angle
    /// and one torsion, so they must land close. Deeper atoms legitimately
    /// do not: mean geometry tilts the frame, and a 3° error at CB is 0.4 Å
    /// by the time it reaches arginine's NH2 six bonds later. The first
    /// version of this test failed on exactly that and called it a defect.
    ///
    /// It also found a real one, in the data rather than the code:
    /// **arginine 134 of 1ATP has a CB improper of −173° where every other
    /// residue in 66,847 has −122°**, and an N–CA–CB angle of 120° against
    /// 110.5°. That residue is misbuilt in the deposition, which is why the
    /// worst case is reported rather than asserted on.
    @Test("a rebuilt CB and chi-1 atom land on the real ones",
          arguments: ["fixtures/cif/1atp.cif", "fixtures/cif/1crn.cif"])
    func shallowAtomsMatchReality(_ path: String) throws {
        let s = try Self.structure(path)
        var shallow: [Float] = []
        var worst: (String, Float) = ("", 0)
        for r in 0..<s.residueCount {
            let res = s.residues[r]
            guard let rows = AminoAcidGeometry.build[res.compID],
                  !rows.isEmpty else { continue }
            let real = Self.atoms(of: r, in: s)
            guard real["N"] != nil, real["CA"] != nil, real["C"] != nil
            else { continue }
            var chis: [Int: Float] = [:]
            var complete = true
            for row in rows {
                guard let a = real[row.a], let b = real[row.b],
                      let c = real[row.c], let d = real[row.name] else {
                    complete = false
                    break
                }
                if row.chi > 0 {
                    chis[row.chi] = AminoAcidGeometry.torsion(a, b, c, d)
                }
            }
            guard complete, let built = AminoAcidGeometry.sidechain(
                residue: res.compID, backbone: real, chis: chis) else {
                continue
            }
            // CB, and the atom that chi-1 places.
            for atom in built.prefix(2) {
                guard let want = real[atom.name] else { continue }
                let d = ((atom.position - want) * (atom.position - want))
                    .sum().squareRoot()
                shallow.append(d)
                if d > worst.1 {
                    worst = ("\(res.compID)\(res.authSeqID ?? -1).\(atom.name)", d)
                }
            }
        }
        #expect(shallow.count > 60, "only \(shallow.count) atoms compared")
        let sorted = shallow.sorted()
        let median = sorted[sorted.count / 2]
        let p90 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.9))]
        // **THE BAR IS THE COORDINATE ERROR OF THE STRUCTURES BEING
        // COMPARED, not a number tuned until this passed.** 1ATP is a 2.2 Å
        // structure deposited in 1993; its atoms are themselves uncertain by
        // 0.2–0.3 Å, so a median agreement of 0.16 Å is the table agreeing
        // with the data as closely as the data knows itself. A systematic
        // error — a wrong angle, a flipped sign, the wrong parent — moves
        // this to half an angstrom and beyond, which is what it is here to
        // catch.
        #expect(median < 0.25, "the median shallow atom is \(median) Å out")
        #expect(p90 < 0.5, "the 90th percentile shallow atom is \(p90) Å out")
        // Reported, not asserted: the worst case is a misbuilt deposition.
        if worst.1 > 0.6 {
            print("note: worst shallow atom is \(worst.0) at "
                  + "\(worst.1) Å — check the deposition, not the table")
        }
    }

    /// **THE TABLE AGREES WITH THE FILES IT CAME FROM.** Bonds, angles and
    /// the rigid torsions, re-measured here. A number edited by hand without
    /// the data behind it fails this.
    @Test("every bond, angle and rigid torsion matches a fresh measurement")
    func tableMatchesTheFixtures() throws {
        let files = ["fixtures/cif/1atp.cif", "fixtures/cif/6vxx.cif",
                     "fixtures/cif/1crn.cif", "fixtures/cif/2rh1.cif"]
        // (residue, atom) -> samples
        var bonds: [String: [Float]] = [:]
        var angles: [String: [Float]] = [:]
        var rigid: [String: [Float]] = [:]
        for path in files {
            let s = try Self.structure(path)
            for r in 0..<s.residueCount {
                let res = s.residues[r]
                guard let rows = AminoAcidGeometry.build[res.compID]
                else { continue }
                let real = Self.atoms(of: r, in: s)
                for row in rows {
                    guard let a = real[row.a], let b = real[row.b],
                          let c = real[row.c], let d = real[row.name]
                    else { continue }
                    let key = "\(res.compID).\(row.name)"
                    bonds[key, default: []].append((d - c).squareRoot0())
                    let u = AminoAcidGeometry.normalise(b - c)
                    let v = AminoAcidGeometry.normalise(d - c)
                    angles[key, default: []].append(
                        acos(max(-1, min(1, AminoAcidGeometry.dot(u, v))))
                        * 180 / .pi)
                    if row.chi == 0 {
                        rigid[key, default: []]
                            .append(AminoAcidGeometry.torsion(a, b, c, d))
                    }
                }
            }
        }
        var compared = 0
        for (res, rows) in AminoAcidGeometry.build {
            for row in rows {
                let key = "\(res).\(row.name)"
                guard let bs = bonds[key], bs.count >= 5 else { continue }
                compared += 1
                let bm = bs.reduce(0, +) / Float(bs.count)
                #expect(abs(bm - row.bond) < 0.1,
                        "\(key) bond: table \(row.bond), measured \(bm)")
                let a = angles[key]!
                let am = a.reduce(0, +) / Float(a.count)
                #expect(abs(am - row.angle) < 5,
                        "\(key) angle: table \(row.angle), measured \(am)")
                if row.chi == 0, let t = rigid[key], t.count >= 5 {
                    // Circular mean, since a rigid torsion sits near 0 or 180.
                    let sy = t.reduce(Float(0)) { $0 + sin($1 * .pi / 180) }
                    let cx = t.reduce(Float(0)) { $0 + cos($1 * .pi / 180) }
                    let tm = atan2(sy, cx) * 180 / .pi
                    var diff = abs(tm - row.torsion)
                    if diff > 180 { diff = 360 - diff }
                    // Arginine's NH1 is excluded by name and by reason: the
                    // guanidinium is symmetric and refinement names its two
                    // nitrogens either way round, so the spread is naming.
                    if key == "ARG.NH1" { continue }
                    #expect(diff < 20,
                            "\(key) torsion: table \(row.torsion), measured \(tm)")
                }
            }
        }
        #expect(compared > 60, "only \(compared) rows had data to check")
    }

    /// **THE CHI VALUES ARE A COMMON ROTAMER, not a number in the middle of
    /// nowhere.** Checked by population: at least a twentieth of the real
    /// residues of that type sit within 25° of the table's value. A chi
    /// invented or mistyped lands in an empty region and fails.
    @Test("each table chi is a populated rotamer in the fixtures")
    func chisArePopulated() throws {
        let files = ["fixtures/cif/1atp.cif", "fixtures/cif/6vxx.cif",
                     "fixtures/cif/2rh1.cif", "fixtures/pdb/1a36.cif"]
        var samples: [String: [Float]] = [:]
        for path in files {
            let s = try Self.structure(path)
            for r in 0..<s.residueCount {
                let res = s.residues[r]
                guard let rows = AminoAcidGeometry.build[res.compID]
                else { continue }
                let real = Self.atoms(of: r, in: s)
                for row in rows where row.chi > 0 {
                    guard let a = real[row.a], let b = real[row.b],
                          let c = real[row.c], let d = real[row.name]
                    else { continue }
                    samples["\(res.compID).\(row.chi)", default: []]
                        .append(AminoAcidGeometry.torsion(a, b, c, d))
                }
            }
        }
        var checked = 0
        for (res, rows) in AminoAcidGeometry.build {
            for row in rows where row.chi > 0 {
                let key = "\(res).\(row.chi)"
                guard let v = samples[key], v.count >= 20 else { continue }
                checked += 1
                let near = v.filter {
                    var d = abs($0 - row.torsion)
                    if d > 180 { d = 360 - d }
                    return d < 25
                }
                let share = Float(near.count) / Float(v.count)
                #expect(share > 0.05,
                        "\(key): the table says \(row.torsion)°, and only \(near.count) of \(v.count) real ones are within 25° of it")
            }
        }
        #expect(checked > 15, "only \(checked) chi angles had enough data")
    }

    /// Proline is refused rather than built, and the refusal is in the type
    /// so every caller inherits it.
    @Test("proline is not buildable, and glycine is")
    func prolineAndGlycine() {
        #expect(AminoAcidGeometry.notBuildable.contains("PRO"))
        #expect(AminoAcidGeometry.build["PRO"] == nil)
        // Glycine is present and EMPTY, which is different from absent:
        // absent would send `mutate … to glycine` to the refusal path.
        #expect(AminoAcidGeometry.build["GLY"]?.isEmpty == true)
        // Every other standard residue builds.
        for code in ["ALA", "ARG", "ASN", "ASP", "CYS", "GLN", "GLU", "HIS",
                     "ILE", "LEU", "LYS", "MET", "PHE", "SER", "THR", "TRP",
                     "TYR", "VAL"] {
            #expect(AminoAcidGeometry.build[code]?.isEmpty == false,
                    "\(code) has no build table")
        }
    }

    @Test("a name a person types resolves to a code")
    func names() {
        #expect(AminoAcidGeometry.code(for: "alanine") == "ALA")
        #expect(AminoAcidGeometry.code(for: "ALA") == "ALA")
        #expect(AminoAcidGeometry.code(for: "Tryptophan") == "TRP")
        #expect(AminoAcidGeometry.code(for: "glutamate") == "GLU")
        #expect(AminoAcidGeometry.code(for: "glutamic acid") == "GLU")
        #expect(AminoAcidGeometry.code(for: "proline") == "PRO")
        #expect(AminoAcidGeometry.code(for: "banana") == nil)
    }
}

extension SIMD3 where Scalar == Float {
    /// Length. Named so it cannot be mistaken for a component-wise root.
    func squareRoot0() -> Float { (self * self).sum().squareRoot() }
}
