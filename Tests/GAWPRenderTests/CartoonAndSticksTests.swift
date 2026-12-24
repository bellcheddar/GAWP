import Testing
import Foundation
import GAWPGrammar
@testable import GAWPRender
@testable import GAWPStyle
@testable import GAWPData

/// **CARTOONS ARE NEVER DISPLAYED AT THE SAME TIME AS STICKS.**
///
/// Marc's ruling, 2026-12-23, from a photograph of a guanine in 1BNA:
/// *"why is there an orange rod along side the bonds highlighted with
/// selection halos?"*
///
/// Clicking a residue in the figure writes `show residue N as sticks`, and
/// nothing took that residue out of the cartoon — so the base's filled
/// ring, its sugar plate and its glycosidic rung were all still drawn, in
/// the figure colour, over the element-coloured bonds underneath.
@Suite("a residue is drawn one way at a time")
struct CartoonAndSticksTests {

    static func read(_ id: String) throws -> Structure {
        let url = URL(fileURLWithPath: "fixtures/cif/\(id).cif")
        return try MMCIFReader().read(try Data(contentsOf: url), id: id)
    }

    static func gather(_ s: Structure, _ lines: [String]) throws -> Set<Int> {
        var scene = SceneState()
        for line in lines { scene.apply(try Canon.parse(line)) }
        let engine = SelectionEngine(structure: s)
        return SceneRenderer.bondStyledResidues(
            styles: scene.styles, structure: s,
            resolving: { key in
                guard let st = try? Canon.parse("select \(key)"),
                      let object = st.object else { return nil }
                return try? engine.resolve(object)
            })
    }

    /// **THE RESIDUE MARC CLICKED.** 1BNA's DG 4 of chain A, the guanine in
    /// the photograph, must leave the cartoon the moment it is sticks.
    @Test("a residue shown as sticks is reported as bond-styled")
    func theClickedResidueIsFound() throws {
        let s = try Self.read("1bna")
        let hit = try Self.gather(s, ["show the nucleic acid as cartoon",
                                      "show residue 4 as sticks"])
        let none = "show residue 4 as sticks leaves no residue in a bond"
            + " style, so nothing would be taken out of the cartoon and the"
            + " rod would draw over the bonds again"
        #expect(!hit.isEmpty, "\(none)")
        for r in hit {
            let wrong = "residue index \(r) was reported as bond-styled and"
                + " it is \(s.residues[r].compID)"
                + " \(s.residues[r].authSeqID ?? -1), not residue 4"
            #expect(s.residues[r].authSeqID == 4, "\(wrong)")
        }
    }

    /// **AND A CARTOON ALONE TAKES NOTHING OUT OF ITSELF**, which is the
    /// half that would turn every ribbon in the app into nothing.
    @Test("a cartoon-only scene reports no bond-styled residue")
    func cartoonAloneIsUntouched() throws {
        let s = try Self.read("1bna")
        let hit = try Self.gather(s, ["show the nucleic acid as cartoon"])
        let claimed = "a scene whose only style is a cartoon reports"
            + " \(hit.count) residues in a bond style"
        #expect(hit.isEmpty, "\(claimed)")
    }

    /// **THE COMMONEST FIGURE THERE IS MUST NOT CHANGE.** A protein as
    /// cartoon with its ligand as sticks is what the opening defaults
    /// write on every structure that has a ligand, and the ligand is not a
    /// polymer residue, so no cartoon residue may be lost to it.
    @Test("a ligand in sticks takes no polymer residue out of the cartoon")
    func theLigandDoesNotEatTheCartoon() throws {
        let s = try Self.read("1atp")
        let hit = try Self.gather(s, ["show the protein as cartoon",
                                      "show the small molecules as sticks"])
        var polymer = 0
        for r in hit where s.entities[s.residues[r].entityID]?.type == .polymer {
            polymer += 1
        }
        let eaten = "\(polymer) polymer residues of 1ATP would be taken out"
            + " of the cartoon by the small-molecule sticks default, which"
            + " every structure with a ligand opens with"
        #expect(polymer == 0, "\(eaten)")
    }

    /// **AND A SIDECHAIN IN STICKS LEAVES THE RIBBON ALONE.**
    ///
    /// `show the protein as cartoon` with `show the sidechains as sticks`
    /// is a figure every viewer makes. The first version of this rule took
    /// a residue out of the cartoon as soon as ANY of its atoms was in a
    /// bond style, and the sidechains of 1CRN touch 42 of its 46 residues
    /// — it would have deleted almost the whole ribbon from under them.
    ///
    /// Caught by resolving the selection and counting, before the change
    /// was committed and before any test ran on it.
    @Test("sidechains as sticks do not take the backbone out of the cartoon")
    func sidechainsKeepTheirRibbon() throws {
        let s = try Self.read("1crn")
        let hit = try Self.gather(s, ["show the protein as cartoon",
                                      "show the sidechains as sticks"])
        let gone = "\(hit.count) of 1CRN's 46 residues would leave the"
            + " cartoon because their sidechains are sticks, so the"
            + " commonest figure in structural biology loses its ribbon"
        #expect(hit.isEmpty, "\(gone)")
    }

    /// **AND THE BUILD ACTUALLY SUBTRACTS THEM.** The three tests above
    /// measure the set; this one is the wire between that set and the
    /// cartoon, which is the thing that was missing in the first place.
    @Test("the ribbon's residue set has the bond-styled ones taken out")
    func theSubtractionIsWired() throws {
        let src = try String(
            contentsOf: URL(fileURLWithPath:
                "Sources/GAWPRender/SceneRenderer.swift"), encoding: .utf8)
        let missing = "SceneRenderer computes the bond-styled residues and"
            + " never subtracts them from the ribbon's own set"
        #expect(src.contains("ribbonResidues = (ribbonResidues ?? keep)")
                && src.contains(".subtracting(inBondStyle)"), "\(missing)")
    }
}
