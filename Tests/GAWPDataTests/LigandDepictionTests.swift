import Testing
import Foundation
@testable import GAWPData

/// **A LIGAND DRAWN FLAT, AND THE THINGS A COUNT CANNOT SEE.**
///
/// Marc, 2026-12-02, with a card from his BoltzMaker, and then: *"not on
/// white, transparent background to match glass"*. GAWP draws the molecule
/// rather than fetching a picture of one — RCSB's ready-made ligand SVGs
/// are black on a white rectangle, and a fetched image has no atoms to
/// click, which the PLIP table needs.
///
/// **FOUR DEFECTS IN THIS FILE WERE FOUND BY LOOKING AT THE PICTURE**, and
/// not one of them would have failed an assertion about counts or
/// connectivity: every atom was present, every bond correct, every ring
/// regular and every bond the same length, in all four.
///
///   1. all four of dasatinib's ring systems drawn on the origin;
///   2. a ring hung straight along its bond, over the ring it hangs from;
///   3. a fused ring placed on the NEAR side of the shared bond, so
///      caffeine's bicycle sat one ring on top of the other;
///   4. the layout non-deterministic — three runs, three pictures —
///      because it walked a Swift Dictionary, whose order is randomised
///      per process.
///
/// So this suite asserts the things that CAN be measured, and the honest
/// note is that passing it is necessary and not sufficient: the drawing
/// still has to be looked at. `gawp-cli component <file> --depict out.json`
/// is how.
///
/// **ONE PART OF "GOOD" TURNED OUT TO BE MEASURABLE AFTER ALL**, and it
/// is the part caffeine failed: `noCrossings` below. Defect (3) drew two
/// fused rings one on top of the other with bonds running through the
/// middle, and every other assertion here passed on that picture —
/// uniform bonds, regular rings, no overlapping atoms. A crossing bond
/// is not a matter of taste, so it did not belong in the "has to be
/// looked at" bucket where it sat for a day. Zero crossings over all 39
/// components.
@Suite("a ligand drawn flat")
struct LigandDepictionTests {

    static func component(_ path: String) throws -> ChemComponent {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(path)
        return try #require(try ChemComponent.read(
            text: try String(contentsOf: url, encoding: .utf8)))
    }

    /// Every committed component, so this is about the molecules GAWP
    /// opens rather than about one that was drawn well.
    static func all() throws -> [(String, ChemComponent)] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("fixtures/ccd")
        var out: [(String, ChemComponent)] = []
        for directory in [root, root.appendingPathComponent("ref")] {
            let files = (try? FileManager.default
                .contentsOfDirectory(atPath: directory.path)) ?? []
            for file in files.sorted() where file.hasSuffix(".cif") {
                let text = try String(
                    contentsOf: directory.appendingPathComponent(file),
                    encoding: .utf8)
                if let c = try ChemComponent.read(text: text) {
                    out.append((file, c))
                }
            }
        }
        return out
    }

    /// **THE SAME MOLECULE IS DRAWN THE SAME WAY EVERY TIME.**
    ///
    /// It was not: the layout walked a Dictionary, Swift randomises that
    /// order per process, and three runs of dasatinib gave three different
    /// pictures. Worse than a bad layout, because nothing about it is
    /// reproducible and no two figures can be compared.
    @Test("a layout is deterministic")
    func deterministic() throws {
        for (name, c) in try Self.all() {
            let a = LigandDepiction.place(c)
            let b = LigandDepiction.place(c)
            #expect(a.atoms == b.atoms,
                    "\(name) was drawn differently on two runs")
            #expect(a.bonds == b.bonds,
                    "\(name)'s bonds differed on two runs")
        }
    }

    /// **EVERY BOND IS THE SAME LENGTH.** A drawing with long and short
    /// bonds reads as a mistake before it reads as anything else.
    /// Measured over all 39 committed components: the spread is 1.0000.
    @Test("every bond in a drawing is the same length")
    func uniformBonds() throws {
        for (name, c) in try Self.all() {
            let layout = LigandDepiction.place(c)
            guard layout.refusal == nil, layout.bonds.count > 1 else { continue }
            var lengths: [Double] = []
            for b in layout.bonds {
                let p = layout.atoms[b.a], q = layout.atoms[b.b]
                // **A COORDINATION BOND IS NOT A BOND LENGTH.**
                //
                // Haem's iron sits in the middle of four pyrrole
                // nitrogens, and in every drawn porphyrin — ChemDraw's,
                // PubChem's, a textbook's — those four lines are longer
                // than the ring bonds, because the ring geometry decides
                // where the nitrogens are and the metal goes between
                // them. Holding them to the covalent bond length would
                // mean drawing the macrocycle wrong instead.
                if Element.isCoordinatingMetal(p.elementZ)
                    || Element.isCoordinatingMetal(q.elementZ) { continue }
                lengths.append(((p.x - q.x) * (p.x - q.x)
                                + (p.y - q.y) * (p.y - q.y)).squareRoot())
            }
            let low = lengths.min() ?? 0, high = lengths.max() ?? 0
            #expect(low > 0, "\(name) has a bond of no length")
            #expect(high / max(low, 1e-9) < 1.02,
                    "\(name)'s bonds run \(low) to \(high)")
        }
    }

    /// **NO TWO ATOMS ON TOP OF EACH OTHER.** Measured over every
    /// component: the closest pair anywhere is 0.720 bond lengths, which
    /// is the relaxation's own floor hit exactly.
    @Test("no two atoms are closer than the relaxation allows")
    func noOverlaps() throws {
        for (name, c) in try Self.all() {
            let layout = LigandDepiction.place(c)
            guard layout.refusal == nil, layout.atoms.count > 1,
                  let first = layout.bonds.first else { continue }
            let p = layout.atoms[first.a], q = layout.atoms[first.b]
            let unit = ((p.x - q.x) * (p.x - q.x)
                        + (p.y - q.y) * (p.y - q.y)).squareRoot()
            for i in layout.atoms.indices {
                for j in (i + 1)..<layout.atoms.count {
                    let a = layout.atoms[i], b = layout.atoms[j]
                    let d = ((a.x - b.x) * (a.x - b.x)
                             + (a.y - b.y) * (a.y - b.y)).squareRoot()
                    #expect(d / unit > 0.7,
                            "\(name): \(a.element)\(a.atom) and \(b.element)\(b.atom) are \(d / unit) bonds apart")
                }
            }
        }
    }

    /// **NO TWO BONDS CROSS, which is the thing caffeine failed.**
    ///
    /// This suite opened by saying that passing it is necessary and not
    /// sufficient, because four defects passed every assertion in it —
    /// and it named the honest reason: nothing here measured whether the
    /// drawing was GOOD rather than merely correct.
    ///
    /// A crossing bond is the part of "good" that is measurable. It is
    /// exactly what made the caffeine layout wrong — its two fused rings
    /// sat one on top of the other with bonds running through the middle,
    /// while every bond length was uniform, both rings were perfectly
    /// regular and no atom overlapped. Every assertion above passed on
    /// that picture. This one would not have.
    ///
    /// Measured over all 39 committed components: **zero crossings**.
    @Test("no two bonds cross in any committed component")
    func noCrossings() throws {
        /// Proper intersection: segments that genuinely cross, not ones
        /// meeting at a shared atom, which every pair of bonded atoms
        /// does by construction.
        func crosses(_ p1: (Double, Double), _ p2: (Double, Double),
                     _ p3: (Double, Double), _ p4: (Double, Double)) -> Bool {
            func side(_ a: (Double, Double), _ b: (Double, Double),
                      _ c: (Double, Double)) -> Int {
                let v = (b.0 - a.0) * (c.1 - a.1) - (b.1 - a.1) * (c.0 - a.0)
                return abs(v) < 1e-9 ? 0 : (v > 0 ? 1 : -1)
            }
            let a = side(p1, p2, p3), b = side(p1, p2, p4)
            let c = side(p3, p4, p1), d = side(p3, p4, p2)
            guard a != 0, b != 0, c != 0, d != 0 else { return false }
            return a != b && c != d
        }

        for (name, component) in try Self.all() {
            let layout = LigandDepiction.place(component)
            guard layout.refusal == nil, layout.bonds.count > 1 else { continue }
            var at: [Int: LigandDepiction.Placed] = [:]
            for p in layout.atoms { at[p.atom] = p }
            let bonds = layout.bonds.filter {
                at[$0.a] != nil && at[$0.b] != nil
            }
            for i in bonds.indices {
                for j in (i + 1)..<bonds.count {
                    let one = bonds[i], two = bonds[j]
                    // Bonds sharing an atom meet there by construction.
                    let atoms = Set([one.a, one.b, two.a, two.b])
                    guard atoms.count == 4 else { continue }
                    let p1 = at[one.a]!, p2 = at[one.b]!
                    let p3 = at[two.a]!, p4 = at[two.b]!
                    #expect(!crosses((p1.x, p1.y), (p2.x, p2.y),
                                     (p3.x, p3.y), (p4.x, p4.y)),
                            "\(name): the bond \(one.a)-\(one.b) crosses \(two.a)-\(two.b)")
                }
            }
        }
    }

    /// **THE DRAWING CHECKS ITSELF, and haem is why.**
    ///
    /// HEM is in thousands of PDB entries — haemoglobin, the
    /// cytochromes, every P450 — and it came out with EIGHT crossing
    /// bonds. It is a porphyrin: four pyrroles fused into a
    /// sixteen-membered macrocycle, past `largestRing`, with an iron
    /// bonded to all four nitrogens at once. The ring finder sees four
    /// separate five-rings joined by bridges and the layout cannot
    /// satisfy the constraint.
    ///
    /// **IT WAS FOUND BY LOOKING AT A REAL STRUCTURE, not by this
    /// suite.** `noCrossings` passes on all 40 committed components and
    /// HEM was not one of them until now — the corpus was dictionary
    /// entries chosen to exercise cLogP, not the ligands people actually
    /// open. A tangled picture is a wrong answer about connectivity with
    /// nothing on it to say so, so the layout now measures its own
    /// crossings and refuses rather than shipping one.
    /// **HAEM IS NO LONGER THE EXAMPLE**, because on 2026-12-03 it
    /// became one of the molecules that draws. The invariant it was
    /// standing in for is the one that matters and does not depend on
    /// any particular molecule failing:
    ///
    /// **NOTHING IS EVER RETURNED DRAWN AND TANGLED.** A drawing with
    /// crossing bonds is a wrong answer about connectivity with nothing
    /// on it to say so. Either the layout is clean or it refuses in
    /// words — never a third thing.
    ///
    /// Checked across every fixture, so it cannot quietly stop holding
    /// for a molecule nobody thought to list.
    @Test("a molecule that cannot be laid out cleanly is refused, not drawn")
    func refusesATangle() throws {
        var drawn = 0
        for (name, c) in try Self.all() {
            let layout = LigandDepiction.place(c)
            let crossings = LigandDepiction.countCrossings(layout.atoms,
                                                           layout.bonds)
            if let refusal = layout.refusal {
                #expect(crossings > 0,
                        "\(name) was refused with no crossings: \(refusal)")
                #expect(refusal.contains("bonds cross"),
                        "\(name)'s refusal does not say what is wrong: \(refusal)")
                // The atoms are still returned, so a caller can show the
                // tangle for diagnosis — `gawp-cli component --depict`
                // does.
                #expect(!layout.atoms.isEmpty,
                        "\(name) was refused with no atoms to diagnose with")
            } else {
                drawn += 1
                #expect(crossings == 0,
                        "\(name) was drawn with \(crossings) bonds crossing")
            }
        }
        #expect(drawn > 0, "no fixture drew at all")
    }

    /// And the detector itself finds a crossing that is really there —
    /// otherwise the check above passes by never firing.
    @Test("the crossing detector sees a crossing")
    func detectorWorks() {
        // Two bonds through the middle of a unit square, corner to
        // opposite corner: they cross at the centre and share no atom.
        let atoms = [
            LigandDepiction.Placed(atom: 0, x: 0, y: 0, element: "C",
                                   elementZ: 6, charge: 0, hydrogens: 0,
                                   label: "C"),
            LigandDepiction.Placed(atom: 1, x: 1, y: 1, element: "C",
                                   elementZ: 6, charge: 0, hydrogens: 0,
                                   label: "C"),
            LigandDepiction.Placed(atom: 2, x: 1, y: 0, element: "C",
                                   elementZ: 6, charge: 0, hydrogens: 0,
                                   label: "C"),
            LigandDepiction.Placed(atom: 3, x: 0, y: 1, element: "C",
                                   elementZ: 6, charge: 0, hydrogens: 0,
                                   label: "C"),
        ]
        let bonds = [
            LigandDepiction.Line(a: 0, b: 1, order: .single, isAromatic: false),
            LigandDepiction.Line(a: 2, b: 3, order: .single, isAromatic: false),
        ]
        #expect(LigandDepiction.countCrossings(atoms, bonds) == 1,
                "the detector missed two bonds crossing at the centre")
    }

    /// **A RING IS A REGULAR POLYGON**, which is the first thing a
    /// chemist's eye checks. Every atom of a ring equidistant from the
    /// ring's own centroid.
    @Test("every ring is drawn as a regular polygon")
    func ringsAreRegular() throws {
        for (name, c) in try Self.all() {
            let layout = LigandDepiction.place(c)
            guard layout.refusal == nil else { continue }
            var at: [Int: LigandDepiction.Placed] = [:]
            for p in layout.atoms { at[p.atom] = p }
            for ring in MolecularRings.smallest(in: c) {
                // **A MACROCYCLE IS NOT DRAWN AS A REGULAR POLYGON.**
                //
                // A porphyrin's pyrroles each share TWO edges with its
                // sixteen-membered ring, and a regular pentagon cannot
                // sit on two edges of a regular sixteen-gon. Something
                // has to give, and in every drawn porphyrin it is the
                // macrocycle: the small rings are regular and the big
                // one comes out square-ish. Holding the macrocycle to a
                // circle would distort all four pyrroles to do it.
                guard ring.count <= MolecularRings.largestRing else {
                    continue
                }
                let points = ring.compactMap { at[$0] }
                guard points.count == ring.count else { continue }
                let cx = points.map(\.x).reduce(0, +) / Double(points.count)
                let cy = points.map(\.y).reduce(0, +) / Double(points.count)
                let radii = points.map {
                    (($0.x - cx) * ($0.x - cx)
                     + ($0.y - cy) * ($0.y - cy)).squareRoot()
                }
                let low = radii.min() ?? 0, high = radii.max() ?? 0
                #expect(high / max(low, 1e-9) < 1.02,
                        "\(name) has a ring whose radii run \(low) to \(high)")
            }
        }
    }

    /// Everything lands inside the unit square, so a view can draw it
    /// without measuring it first.
    @Test("every atom is inside the unit square")
    func inUnitSquare() throws {
        for (name, c) in try Self.all() {
            let layout = LigandDepiction.place(c)
            guard layout.refusal == nil else { continue }
            #expect(layout.atoms.count == c.heavyAtoms.count,
                    "\(name) drew \(layout.atoms.count) of \(c.heavyAtoms.count) heavy atoms")
            for p in layout.atoms {
                #expect(p.x >= 0 && p.x <= 1 && p.y >= 0 && p.y <= 1,
                        "\(name) put \(p.element)\(p.atom) at (\(p.x), \(p.y))")
            }
        }
    }

    /// **SKELETAL: a carbon is a corner and everything else is written.**
    /// A depiction that labelled every carbon would be a different drawing
    /// from the one Marc sent.
    @Test("carbons are corners and heteroatoms carry their hydrogens")
    func labels() throws {
        let c = try Self.component("fixtures/ccd/1N1.cif")
        let layout = LigandDepiction.place(c)
        for p in layout.atoms where p.elementZ == 6 && p.charge == 0 {
            #expect(p.label == nil,
                    "a neutral carbon is labelled `\(p.label ?? "")`")
        }
        let labels = Set(layout.atoms.compactMap(\.label))
        #expect(labels.contains("S"), "dasatinib's thiazole sulfur is unlabelled")
        #expect(labels.contains("Cl"), "its chlorine is unlabelled")
        #expect(labels.contains("OH"), "its hydroxyl reads as \(labels.sorted())")
        #expect(labels.contains("NH"), "its amide N-H reads as \(labels.sorted())")
        #expect(labels.contains("N"), "its aromatic nitrogens are unlabelled")
    }

    /// **A CLICK FINDS THE ATOM UNDER IT**, which is what makes the card
    /// interactive with the PLIP table beside it.
    @Test("an atom can be hit by a click at its own position")
    func hitTesting() throws {
        let layout = LigandDepiction.place(
            try Self.component("fixtures/ccd/ATP.cif"))
        let target = try #require(layout.atoms.first { $0.label == "OH" })
        let hit = try #require(LigandDepiction.hit(x: target.x, y: target.y,
                                                   in: layout))
        #expect(hit.atom == target.atom,
                "a click on \(target.atom) found \(hit.atom)")
        #expect(LigandDepiction.hit(x: -1, y: -1, in: layout) == nil,
                "a click off the card found an atom")
    }

    /// **R2: A DRAWING THAT CANNOT BE MADE SAYS SO.** A blank card and a
    /// card for a molecule with nothing in it look identical.
    @Test("a two-fragment entry refuses and says why")
    func refusesSalt() throws {
        let text = """
        data_SLT
        _chem_comp.id SLT
        loop_
        _chem_comp_atom.comp_id
        _chem_comp_atom.atom_id
        _chem_comp_atom.type_symbol
        _chem_comp_atom.charge
        _chem_comp_atom.pdbx_aromatic_flag
        SLT C1 C 0 N
        SLT C2 C 0 N
        SLT NA NA 1 N
        loop_
        _chem_comp_bond.comp_id
        _chem_comp_bond.atom_id_1
        _chem_comp_bond.atom_id_2
        _chem_comp_bond.value_order
        _chem_comp_bond.pdbx_aromatic_flag
        SLT C1 C2 SING N
        """
        let c = try #require(try ChemComponent.read(text: text))
        let layout = LigandDepiction.place(c)
        #expect(layout.atoms.isEmpty, "it drew one fragment of a salt")
        #expect(layout.refusal?.contains("more than one molecule") == true,
                "it said: \(layout.refusal ?? "nothing")")
    }
}
