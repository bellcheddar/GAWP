import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

/// **"ALL SMALL MOLECULES, LIGANDS, CO-FACTORS AND CRYSTALLIZATION
/// COMPONENTS SHOULD LOAD AS STICKS BY DEFAULT UNLESS INSTRUCTED
/// OTHERWISE."** Marc, 2026-11-29.
///
/// They loaded as full van der Waals spheres, which is the wrong default for
/// the thing a reader is usually looking AT: ATP in a kinase site opened as a
/// grey blob with its bonds buried inside it. `Defaults.ligandAppearance` has
/// said `.sticks` since Phase 2 and only a test ever called it.
@Suite("small molecules open as sticks")
struct SmallMoleculeDefaultTests {

    static func cif(_ name: String) throws -> Structure {
        var dir = URL(fileURLWithPath: #filePath)
        dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
        dir.deleteLastPathComponent()
        return try MMCIFReader().read(
            contentsOf: dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
    }

    /// Resolves a phrase the way the app will.
    static func atoms(_ text: String, _ s: Structure) throws -> Int {
        let st = try Canon.parse(text)
        guard let object = st.object else { return 0 }
        return try SelectionEngine(structure: s).resolve(object).count
    }

    @Test("a structure with a ligand opens it as sticks")
    func emitted() {
        let lines = Defaults.scriptLines(chainCount: 1, isPredicted: false,
                                         hasSmallMolecules: true)
        #expect(lines.contains("show the small molecules as sticks"), "\(lines)")
    }

    /// **A DEFAULT THAT RESOLVES TO NOTHING IS NOT A DEFAULT.** 1UBQ is
    /// ubiquitin and ordered water and nothing else; a line about small
    /// molecules there would select no atoms, which GRAMMAR.md stopped
    /// counting as a success on 2026-11-26.
    @Test("a structure with none does not get the line")
    func notEmittedWhenThereAreNone() {
        let lines = Defaults.scriptLines(chainCount: 1, isPredicted: false,
                                         hasSmallMolecules: false)
        #expect(!lines.contains { $0.contains("small molecules") }, "\(lines)")
    }

    /// **THE LOAD-TIME PREDICATE AND THE SELECTION ENGINE MUST AGREE**, or
    /// the default is emitted for structures it then selects nothing in, or
    /// withheld from structures that needed it.
    ///
    /// They were written separately at first, and this test found them
    /// disagreeing on `synth-pred.cif` within the run: the predicate asked
    /// only whether a residue was non-polymer and not water, while the engine
    /// also requires a HETATM record, which a synthetic file does not set.
    /// The predicate now resolves the real phrase through the real engine, so
    /// the agreement is by construction — and this still runs, over every
    /// fixture, because "by construction" is a claim and not a measurement.
    @Test("hasSmallMolecules agrees with what the phrase selects")
    func thePredicateAgreesWithTheGrammar() throws {
        var checked = 0, withAny = 0
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("fixtures/cif")
        for name in try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter({ $0.hasSuffix(".cif") }).sorted() {
            guard let s = try? Self.cif(name) else { continue }
            checked += 1
            let predicted = LoadDefaults.hasSmallMolecules(s)
            let selected = (try? Self.atoms("select the small molecules", s)) ?? 0
            #expect(predicted == (selected > 0), "\(name): hasSmallMolecules said \(predicted) and the phrase selects \(selected) atoms")
            if predicted { withAny += 1 }
        }
        #expect(checked >= 10, "only \(checked) fixtures were read")
        #expect(withAny > 0, "no fixture has any small molecules, so this proves nothing")
    }

    /// **THE WATER IS NOT IN THE SET.** A hundred ordered waters drawn as
    /// sticks is a white hedge where the figure was, and the renderer's own
    /// PyMOL-sized solvent handling stays in charge of them.
    @Test("the phrase excludes water and includes the ions")
    func whatItCovers() throws {
        let s = try Self.cif("1atp.cif")
        let small = try Self.atoms("select the small molecules", s)
        let ligand = try Self.atoms("select the ligand", s)
        let metals = try Self.atoms("select the metal ions", s)
        let water = try Self.atoms("select water", s)
        #expect(water > 50, "1ATP has 103 waters; the phrase for them selects \(water)")
        // ATP and the two manganese, and nothing else.
        #expect(small == ligand + metals, "the small molecules are \(small) atoms; the ligand is \(ligand) and the ions \(metals)")
        #expect(small > 0 && ligand > 0 && metals > 0, "one of the three selects nothing")
    }

    /// **A MODIFIED RESIDUE IS NOT A SMALL MOLECULE**, and 1ATP is where I
    /// found that out: `heteroatoms` is 157 atoms, the water is 103, and the
    /// small molecules are 33 — not 54. The missing 21 are TPO 197 and SEP
    /// 338, a phosphothreonine and a phosphoserine written as HETATM records
    /// **inside the polymer chain**. They are the protein, they are drawn by
    /// the cartoon, and styling them as sticks would put two spurs of atoms
    /// through the ribbon.
    ///
    /// So the set is heteroatoms, minus the solvent, minus the parts of the
    /// polymer that happen to be recorded as HETATM. That is what the engine
    /// does; the arithmetic in the first version of this test was mine and
    /// was wrong.
    @Test("the set is heteroatoms minus water minus the polymer's own HETATMs")
    func whatIsLeftOut() throws {
        let s = try Self.cif("1atp.cif")
        let het = try Self.atoms("select heteroatoms", s)
        let small = try Self.atoms("select the small molecules", s)
        let water = try Self.atoms("select water", s)
        #expect(het == 157 && water == 103 && small == 33, "1ATP: heteroatoms \(het), water \(water), small molecules \(small)")
        // 21 atoms short of `het - water`: TPO 197 (11) and SEP 338 (10).
        #expect(het - water - small == 21, "1ATP's polymer HETATMs are \(het - water - small) atoms, not the 21 of TPO 197 and SEP 338")
        // And on a structure with no modified residues the simple arithmetic
        // does hold, which is what makes the 1ATP shortfall meaningful.
        for name in ["2rh1.cif", "1hho.cif"] {
            let s = try Self.cif(name)
            let het = try Self.atoms("select heteroatoms", s)
            let small = try Self.atoms("select the small molecules", s)
            let water = try Self.atoms("select water", s)
            #expect(small == het - water, "\(name): heteroatoms \(het) − water \(water) = \(het - water), but the small molecules select \(small)")
        }
    }

    /// **"UNLESS INSTRUCTED OTHERWISE."** The author's own line wins, and the
    /// default is dropped rather than laid over it — which is what
    /// `notOverwriting` already does for every other default.
    @Test("an explicit style for the same subject suppresses the default")
    func theAuthorWins() throws {
        let stated = [try Canon.parse("show the small molecules as spheres")]
        let look = Defaults.scriptLines(chainCount: 1, isPredicted: false,
                                        hasSmallMolecules: true,
                                        notOverwriting: stated)
        #expect(!look.emit.contains { $0.contains("small molecules") }, "emitted \(look.emit)")
        #expect(look.kept.contains("show the small molecules as sticks"), "kept \(look.kept)")
    }
}
