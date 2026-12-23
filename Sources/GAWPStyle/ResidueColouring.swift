// ResidueColouring.swift — colouring a sequence by what the residue IS.
//
// **WHY NOT BLOSUM.** Marc asked for "one of the scoring schemes, not sure
// which is best? Blosum?" BLOSUM62 is a SUBSTITUTION matrix: S(a,b) scores
// replacing residue a with b. Jalview's BLOSUM62 scheme colours a residue by
// how it scores against the CONSENSUS of its alignment column — so it needs
// an alignment. One structure has no column and no consensus, and there is
// nothing to score against. It becomes meaningful the moment `align` or
// `compare` puts two structures side by side, and that is where it belongs.
//
// What a sequence beside a structure is actually read for is two questions:
// "what kind of residue is this?" and "where is the hydrophobic core?" So
// CHEMISTRY is the scheme here.
//
// **THE CLASSES COME FROM THE GRAMMAR, NOT FROM A SECOND LIST.**
// `ResidueChemistry` already defines hydrophobic, charged, positive,
// negative, polar and aromatic, because `GRAMMAR.md` §5 lets a user SELECT
// by them — `show the hydrophobic residues as sticks`. A panel that coloured
// by its own definitions would disagree with the selection the user then
// made from it, which is the quiet kind of wrong this project exists to
// avoid.
//
// **THEY OVERLAP, SO PRECEDENCE IS STATED.** Cysteine is hydrophobic AND
// polar; histidine is charged AND polar AND aromatic. The order below is the
// conventional one — charge first, because it is what a reader scans for at
// an interface, then aromatics, then the hydrophobic core, then the polar
// remainder.
//
// **AND IT IS COLOUR-VISION SAFE.** Six classes, chosen from the palette so
// that no two adjacent classes rely on a red–green distinction: ~8% of men
// cannot make that one, and this panel's whole job is to be read at a
// glance.
import Foundation
import GAWPData

/// **WHAT THE SEQUENCE ROW IS COLOURED BY.**
///
/// Two different questions, and the panel can only answer one at a time:
///
///   - `.chemistry` — "what KIND of residue is this?" Independent of the
///     figure, so it still reads when everything is grey.
///   - `.figure` — "what colour is this residue IN MY FIGURE?" The row then
///     doubles as a legend, which is what PyMOL's does and what Fable's
///     design asks for.
///
/// **CHROME, NOT SCENE.** It changes how the panel is read and not what the
/// figure is, so by the scene-versus-chrome test it writes no sentence: the
/// exported figure and the reloaded session are identical either way.
public enum SequenceColouring: String, Sendable, CaseIterable {
    /// **`motif` FIRST, because Marc asked for it to the LEFT of
    /// Chemistry** and `allCases` is what draws the row.
    ///
    /// Marc, 2026-12-04: *"add a 'Motifs' button to the left of the
    /// 'Chemistry' button which loads this view and color"*. It is the
    /// scheme a kinase already opens in, so the button is the way back
    /// to it after reading the sequence by chemistry.
    /// **`bfactor` FIRST, because Marc asked for it to the LEFT of the
    /// button he asked for to the left of Motifs.**
    ///
    /// Marc, 2026-12-11: *"Add a 'B-factor' button to the left of the new
    /// button that colors the protein according to B-factor"* — the new
    /// button being `Domains`, which is still to come. `allCases` order is
    /// what draws the row, so the row reads left to right in declaration
    /// order and this case has to be first.
    ///
    /// **THE SENTENCE FOR IT ALREADY WORKED.** `colour the protein by
    /// B-factor` has been in `ColourScheme.supported` since Phase 2, and
    /// measured on 1ATP it puts 2,934 atoms into 64 distinct colours. So
    /// this button is the panel catching up with the command box, which is
    /// the opposite of the usual direction and the reason it was built
    /// first: nothing had to be invented to test it.
    /// **`domain` SECOND, to the LEFT of Motifs**, which is where Marc
    /// asked for it on 2026-12-11: *"Add a 'Domains' button to the left
    /// of the 'Motifs' button"*.
    ///
    /// **PFAM, NOT CDD.** He wrote *"Use NCBI's Conserved Domain Database
    /// (CDD) or similar available data"*, and the similar available data
    /// is already here: `Connectors.pfam` is EMBL-EBI's InterPro
    /// endpoint, CC0, audited, and the app has been calling it on every
    /// load since 2026-11-29 for the annotations panel's domain chips —
    /// then throwing the ranges away as far as the figure was concerned.
    /// CDD would be a new host, a new audit and a new licence for an
    /// answer one of GAWP's own connectors was already giving.
    /// **`hydrophobicity` TO THE RIGHT OF CHEMISTRY**, where Marc asked
    /// for it on 2026-12-23: *"Add a 'Hydrophobicity' button to the right
    /// of the 'Chemistry' button that colors according to Kyte-Doolittle
    /// as we have in the menu."* `allCases` draws the row in declaration
    /// order, so right of Chemistry means immediately after it here.
    ///
    /// **THE SENTENCE ALREADY WORKED**, like B-factor's before it:
    /// `colour the protein by hydrophobicity` has been in
    /// `ColourScheme.supported` all along, so this button is the panel
    /// catching up with the command box and nothing had to be invented
    /// for the figure to obey it.
    case bfactor, domain, motif, chemistry, hydrophobicity, secondary, figure

    public var label: String {
        switch self {
        case .bfactor: "B-factor"
        case .domain: "Domains"
        case .motif: "Motifs"
        case .chemistry: "Chemistry"
        case .hydrophobicity: "Hydrophobicity"
        case .secondary: "Secondary Structure"
        case .figure: "Figure Colours"
        }
    }

    /// **THE SENTENCE THAT MAKES THE FIGURE MATCH THE RULER.**
    ///
    /// Marc, 2026-12-03: *"clicking the 'chemistry' and 'Figure color'
    /// buttons on the ruler should update the structure color to match;
    /// also add a 'Secondary Structure' button which colours the sequence
    /// ruler and the structure"*.
    ///
    /// The buttons changed the ruler alone, so the two rows of colour
    /// under the figure described a scheme the figure was not using.
    /// Each mode now carries the statement that puts the molecule in the
    /// same scheme — a script line, because §1 makes the script the
    /// state and a colour that vanished on reload would be chrome
    /// pretending to be a figure.
    ///
    /// `figure` writes nothing by design: it means "mirror whatever the
    /// script already says", so there is nothing to impose.
    public var structureStatement: String? {
        switch self {
        case .bfactor: "colour the protein by B-factor"
        case .domain: "colour the protein by domain"
        case .motif: "colour the protein by motif"
        case .chemistry: "colour the protein by chemistry"
        case .hydrophobicity: "colour the protein by hydrophobicity"
        case .secondary: "colour the protein by secondary structure"
        case .figure: nil
        }
    }
}

public enum ResidueColouring {

    public enum Chemistry: String, Sendable, CaseIterable {
        case positive, negative, aromatic, hydrophobic, polar, other

        /// What to call it in a legend.
        public var label: String {
            switch self {
            case .positive: "positive"
            case .negative: "negative"
            case .aromatic: "aromatic"
            case .hydrophobic: "hydrophobic"
            case .polar: "polar"
            case .other: "other"
            }
        }
    }

    /// The class a three-letter residue code falls in, by the precedence
    /// above. Unknown codes — ligands, modified residues — are `.other`.
    public static func chemistry(of compID: String) -> Chemistry {
        let c = compID.uppercased()
        if ResidueChemistry.positive.contains(c) { return .positive }
        if ResidueChemistry.negative.contains(c) { return .negative }
        if ResidueChemistry.aromatic.contains(c) { return .aromatic }
        if ResidueChemistry.hydrophobic.contains(c) { return .hydrophobic }
        if ResidueChemistry.polar.contains(c) { return .polar }
        return .other
    }

    /// The same, from a one-letter code, for callers that only have the
    /// sequence. `X` and anything unrecognised is `.other`.
    public static func chemistry(ofOneLetter letter: Character) -> Chemistry {
        guard let three = threeLetter[Character(letter.uppercased())] else {
            return .other
        }
        return chemistry(of: three)
    }

    /// The colour for a class.
    ///
    /// Blue/orange carries the positive–hydrophobic distinction and
    /// vermillion/teal the negative–polar one, so the two pairs a reader
    /// most needs to tell apart never depend on red against green.
    public static func colour(_ k: Chemistry) -> Colour {
        switch k {
        case .positive:    Palette.colour(hue: "blue", step: .base) ?? Palette.white
        case .negative:    Palette.colour(hue: "red", step: .base) ?? Palette.white
        // **DEEP violet against LIGHT teal.** At the base step these two
        // differed only along the red–green axis, which is the one ~8% of
        // men lose — `colourVisionSafe` refused them. Separating them in
        // LIGHTNESS as well means a deuteranope still sees two classes.
        case .aromatic:    Palette.colour(hue: "violet", step: .deep) ?? Palette.white
        case .hydrophobic: Palette.colour(hue: "orange", step: .base) ?? Palette.white
        case .polar:       Palette.colour(hue: "teal", step: .light) ?? Palette.white
        case .other:       Palette.grey(percent: 55)
        }
    }

    /// One-letter to three-letter, for the twenty.
    public static let threeLetter: [Character: String] = [
        "A": "ALA", "R": "ARG", "N": "ASN", "D": "ASP", "C": "CYS",
        "Q": "GLN", "E": "GLU", "G": "GLY", "H": "HIS", "I": "ILE",
        "L": "LEU", "K": "LYS", "M": "MET", "F": "PHE", "P": "PRO",
        "S": "SER", "T": "THR", "W": "TRP", "Y": "TYR", "V": "VAL",
    ]
}
