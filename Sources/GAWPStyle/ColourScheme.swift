// `colour NOUN by PROPERTY` — the half of the colour verb that drew nothing.
//
// The grammar accepts eighteen properties for `colour by`. Every one of them
// parsed, applied cleanly, recorded itself in the script, and **rendered a
// uniform grey**: nothing in either front end read `byProperty` back out.
//
// `colour the protein by chain` is among the most-used operations in the
// field, and a figure that claims to be coloured by chain while showing one
// colour is the R2 failure this project keeps rediscovering — the script says
// one thing, the image says another, and only the script is checked.
//
// WHAT IS COMPUTABLE FROM A STRUCTURE ALONE is implemented here. The rest need
// data a coordinate file does not carry — a conservation alignment, a PAE
// matrix, an electrostatics solve — and they say so rather than quietly
// colouring everything one colour, which is how this was missed in the first
// place.

import Foundation
import GAWPGrammar
import GAWPData

public enum ColourScheme {

    /// A palette index per atom, or nil if the property needs data that a
    /// structure does not carry.
    ///
    /// Index 0 is reserved for "unset" throughout the renderer, so every
    /// scheme starts at 1 — an off-by-one here would silently paint the first
    /// chain, or the first element, with the default grey and look like a
    /// rendering bug rather than an indexing one.
    /// The range a ramp WILL use, so a legend can state the truth.
    ///
    /// A legend built from the ramp's declared domain says 0…100 Å² while an
    /// auto-scaled figure spans whatever the data happened to contain. That
    /// is a legend lying about its own figure, which §4 rule ② exists to
    /// prevent — and worse than no legend, because a reader believes it.
    public static func effectiveRange(for property: String,
                                      in structure: Structure,
                                      range: ClosedRange<Float>?)
        -> ClosedRange<Float>? {
        if let range { return range }
        let column: [Float]
        switch normalise(property) {
        case "b-factor":  column = structure.atoms.bFactor
        case "occupancy": column = structure.atoms.occupancy
        case "plddt":     column = structure.atoms.bFactor
        // **THE NEW COLOURINGS AUTO-SCALE, SO THEIR KEYS MUST TOO**, which
        // is the whole argument this function's own header makes: `indices`
        // ramps across the figure's own span, so a key built from the
        // declared domain would state a range the picture does not have.
        // Added in the same edit as the colourings, because a key added
        // later is a key that was wrong in between.
        //
        // **BOTH DECLARE A DOMAIN NOW** — depth 0…15 Å, flexibility 0…1 —
        // which `legend()` draws and this function does not read. That is
        // two sources for one scale, and the invariant holding them
        // together is that the auto range must lie INSIDE the domain;
        // `ComputedColouringTests.theKeyAgreesWithThePicture` checks it,
        // after a negative control showed nothing else did.
        case "depth":
            guard let d = BurialDepth.perAtom(structure) else { return nil }
            column = d
        case "flexibility":
            guard let f = Flexibility.perAtom(structure) else { return nil }
            column = f
        default:          return nil
        }
        let n = structure.atomCount
        guard column.count >= n, n > 0 else { return nil }
        var lo = Float.greatestFiniteMagnitude
        var hi = -Float.greatestFiniteMagnitude
        for i in 0..<n { lo = min(lo, column[i]); hi = max(hi, column[i]) }
        return hi > lo ? lo...hi : nil
    }

    // **`scale(for:)` WAS A SECOND OWNER AND IS GONE.**
    //
    // Written here on 2026-12-08 to tell the renderer which ramp the scale
    // block should hold — and `Ramps.default(for:)` had answered that
    // question since Phase 2, for the legend. Two tables naming the ramp
    // for a property is precisely the drift that produced the defect this
    // change is about, added while fixing it. `SceneRenderer` uses the
    // ramp it draws the KEY from, so there is one.

    /// The single value a ramp property takes everywhere, when it takes
    /// only one. nil if the property is not a ramp over a column, or if
    /// the column actually varies. See `MissingInput.reason(for:in:)`.
    static func constantColumn(_ property: String,
                               in structure: Structure) -> Float? {
        let column: [Float]
        switch normalise(property) {
        case "b-factor", "plddt": column = structure.atoms.bFactor
        case "occupancy":         column = structure.atoms.occupancy
        default:                  return nil
        }
        let n = structure.atomCount
        guard n > 0, column.count >= n else { return nil }
        let first = column[0]
        for i in 1..<n where column[i] != first { return nil }
        return first
    }

    /// A property GAWP CALCULATES whose answer has no spread, and its one
    /// value. nil when the property is not one of those or does have a range.
    ///
    /// Separate from `constantColumn` because that one reads a column off the
    /// file and this one has to run the computation — see the note in
    /// `note(for:in:)` for the run that showed the gap between them.
    static func flatComputation(_ property: String,
                                in structure: Structure) -> Float? {
        guard normalise(property) == "rmsf" else { return nil }
        guard let r = RMSF.perResidue(structure) else { return nil }
        let values = r.perResidue.compactMap { $0 }
        guard let lo = values.min(), let hi = values.max(),
              hi - lo < 0.001 else { return nil }
        return lo
    }

    public static func indices(for property: String,
                               in structure: Structure,
                               range: ClosedRange<Float>? = nil) -> [UInt8]? {
        let n = structure.atomCount
        guard n > 0 else { return [] }
        switch normalise(property) {
        case "chain":       return byChain(structure)
        case "element":     return byElement(structure)
        // **THE SAME CPK COLOURS, AND THE RENDERER SKIPS THE CARBONS.**
        //
        // `colour by heteroatom` means what ChimeraX's `byhetero` and
        // PyMOL's `util.cnc` mean: every non-carbon takes its element
        // colour and carbons keep whatever they already had. The carbon
        // half is not expressed here because this function returns one
        // index PER ATOM with no way to say "leave this one"; the
        // renderer's scheme loop skips element 6 for this property, and
        // `ColourBoundaryTests` holds the two halves together.
        case "heteroatom":  return byElement(structure)
        case "b-factor":
            return ramp(structure.atoms.bFactor, count: n, range: range)
        case "occupancy":
            return ramp(structure.atoms.occupancy, count: n, range: range)
        case "charge":      return chargeRamp(structure, count: n)
        // RMSF OVER THE MODELS A FILE ALREADY HAS.
        //
        // This refused for needing a trajectory, and missed the case sitting
        // in the fixtures: `Structure.modelNumbers` is documented as "many
        // for NMR ensembles and for a trajectory read as models", and
        // `1d3z.cif` — the ten-model solution-NMR ubiquitin — has been
        // committed since Phase 1. An ensemble IS a sampled conformational
        // distribution.
        //
        // `nil` for a single model, so the refusal still fires where it is
        // true rather than colouring a crystal structure at RMSF 0 and
        // asserting a rigid protein.
        case "rmsf":
            guard let r = RMSF.perResidue(structure) else { return nil }
            var perAtom = [Float](repeating: 0, count: n)
            for i in 0..<n {
                let ri = Int(structure.atoms.residueIndex[i])
                guard ri >= 0, ri < r.perResidue.count,
                      let v = r.perResidue[ri] else { continue }
                perAtom[i] = v
            }
            return ramp(perAtom, count: n, range: range)
        case "plddt":       return banded(structure.atoms.bFactor, count: n,
                                          ramp: Ramps.pLDDT)
        // **THE TWO OF MARC'S FOUR THAT NEED ONLY COORDINATES**, 2026-12-18
        // (`props: build-four-drop-two`). Both were in `Vocab.properties`
        // and in neither this switch nor `ColourProperty.names`, so both
        // parsed, wrote themselves into the script, and answered *"is not a
        // colouring GAWP knows"* — a promise the grammar made and the
        // renderer did not keep.
        //
        // `BurialDepth` and `Flexibility` say what each one measures and,
        // more to the point, what it does NOT: depth here is a distance to
        // the nearest exposed atom rather than to bulk water, and
        // flexibility is predicted from packing rather than measured from
        // motion. Both legends carry the method for that reason.
        case "depth":
            guard let d = BurialDepth.perAtom(structure) else { return nil }
            return ramp(d, count: n, range: range)
        case "flexibility":
            guard let f = Flexibility.perAtom(structure) else { return nil }
            return ramp(f, count: n, range: range)
        // **COULOMB'S LAW OVER THE FORMAL CHARGES, 2026-12-31.** Refused
        // until now for wanting a Poisson–Boltzmann solve; `Coulomb` says
        // what this is instead and the legend carries the method. The
        // range is FIXED at ±10 kcal/(mol·e) rather than fitted, because a
        // potential scaled to its own extremes makes every protein look
        // equally charged.
        case "electrostatics":
            guard let v = Coulomb.perAtom(structure) else { return nil }
            return ramp(v, count: n, diverging: true,
                        range: range ?? (-Coulomb.limit)...Coulomb.limit)
        // **THE OTHER TWO OF MARC'S FOUR, and these two need a second
        // INPUT rather than a second calculation.**
        //
        // RSCC needs the observed map and RMSD needs an alignment, neither
        // of which this function is handed: it gets a `Structure`. So both
        // are computed ONCE where their input lands — the map load, the
        // `align` statement — and ride on the structure the way `motifs`
        // and `domains` do. Returning nil here when the annotation is
        // absent is what routes the sentence to `MissingInput.reason`,
        // which names the missing input rather than calling the property
        // unknown.
        //
        // **A RESIDUE WITH NO VALUE IS SKIPPED, NOT ZEROED.** Zero RSCC
        // reads as "the model disagrees with the map" and zero RMSD as "a
        // perfect match"; both are accusations about residues nobody
        // measured. `unscored` paints them in the ramp's own grey, which
        // is the colour `byMotif` already uses for a residue in no motif.
        case "rscc":
            guard let r = structure.rsccByResidue, !r.isEmpty else { return nil }
            return byResidueValue(r, structure: structure, range: range,
                                  ramp: Ramps.rscc)
        case "rmsd":
            guard let r = structure.rmsdByResidue, !r.isEmpty else { return nil }
            return byResidueValue(r, structure: structure, range: range,
                                  ramp: Ramps.rmsd)
        // BOTH OF THESE ARE IN THE COORDINATE FILE.
        //
        // They refused with *"needs data a coordinate file does not carry"*,
        // which is true of PAE and false of these two. Hydrophobicity is a
        // property of the residue TYPE, which every coordinate file carries;
        // secondary structure is computed by DSSP from coordinates alone,
        // which GAWP does and which the `dssp` command has been reporting
        // correctly all along — haemoglobin all-α with zero strand.
        //
        // A refusal that misstates what the data contains is worse than no
        // feature: it tells a user their file lacks something it has.
        // RAINBOW NEEDS NOTHING BUT THE CHAIN.
        //
        // It refused with "needs data a coordinate file does not carry",
        // alongside conservation (which needs an MSA) and RMSF (which needs a
        // trajectory) — but a spectrum from N-terminus to C-terminus is a
        // position along the chain, and every coordinate file has that.
        //
        // §4 rule ① is why it is offered only by name: never the default for
        // a sequential quantity, *"but reviewers sometimes want it"*.
        case "rainbow": return byRainbow(structure)
        case "hydrophobicity": return byHydrophobicity(structure)
        case "chemistry":   return byChemistry(structure)
        case "motif":       return byMotif(structure)
        // **ONE SPELLING REACHES HERE.** `domains`, `pfam` and `family`
        // are synonyms in `ColourProperty`, so the script says `domain`
        // whichever was typed — which is the rule every other property
        // follows, and the reason this switch is not a second vocabulary.
        case "domain":      return byDomain(structure)
        case "secondary structure": return bySecondaryStructure(structure)
        default:            return nil
        }
    }

    /// Properties this version can draw. Anything else is reported rather than
    /// drawn wrong.
    public static let supported = ["chain", "element", "heteroatom",
                                   "b-factor", "occupancy", "rmsf",
                                   "charge", "plddt", "hydrophobicity",
                                   "secondary structure", "rainbow",
                                   "chemistry", "motif", "domain",
                                   "depth", "flexibility",
                                   "electrostatics",
                                   // Supported CONDITIONALLY: both need a
                                   // second input, and `indices` returns nil
                                   // without it. They belong here because
                                   // this list answers "is this a colouring
                                   // GAWP has", not "can it draw it on this
                                   // file" — which is `MissingInput`'s
                                   // question and has a different answer.
                                   "rscc", "rmsd"]

    /// Kyte–Doolittle, the scale every reader of a hydrophobicity figure
    /// already knows.
    ///
    /// Banded rather than continuous: the eye cannot rank twenty hues, and
    /// the question a hydrophobicity figure answers is "which face is
    /// greasy", not "is this −3.2 or −3.5".
    /// **THE SEQUENCE RULER'S OWN PALETTE, on the molecule.**
    ///
    /// Marc, 2026-12-03: *"clicking the 'chemistry' and 'Figure color'
    /// buttons on the ruler should update the structure color to match"*.
    /// "Match" is the whole requirement, so this reads the same table the
    /// ruler reads — `ResidueColouring.chemistry(of:)` — rather than a
    /// second scheme that happens to look similar. A ruler and a figure
    /// disagreeing about what colour a tryptophan is would be worse than
    /// either being wrong alone.
    /// **NIL WHEN NOTHING HAS A SIDE-CHAIN CHEMISTRY.**
    ///
    /// `colour the nucleic acid by chemistry` painted all 486 atoms of a
    /// B-DNA duplex the `.other` grey and reported `1 distinct over 486
    /// atoms` — a success line for a figure in one colour. Every base is
    /// `.other` because the classes ARE side-chain classes, so there was
    /// nothing wrong with the arithmetic and nothing right about the
    /// answer.
    ///
    /// Returning nil puts it on the same loud path as a property this
    /// version cannot compute, where `MissingInput.reason` says what is
    /// actually missing. R2: a figure that looks deliberate and means
    /// nothing is worse than a refusal.
    static func byChemistry(_ s: Structure) -> [UInt8]? {
        var out = [UInt8](repeating: 0, count: s.atomCount)
        var classified = false
        for i in 0..<s.atomCount {
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, r < s.residues.count else { continue }
            let kind = ResidueColouring.chemistry(of: s.residues[r].compID)
            if kind != .other { classified = true }
            out[i] = nearestPaletteIndex(ResidueColouring.colour(kind))
        }
        return classified ? out : nil
    }

    /// **ONE BAND RULE, READ BY THE FIGURE AND BY THE SEQUENCE RULER.**
    ///
    /// Marc, 2026-12-23: *"Add a 'Hydrophobicity' button to the right of
    /// the 'Chemistry' button that colors according to Kyte-Doolittle as
    /// we have in the menu."* The menu's sentence already existed; what
    /// did not was a way for the ROW to colour a cell the same way, and
    /// every other mode in that row states the same rule in its own
    /// comment — the figure decides, and a panel that worked the colour
    /// out a second time would come to disagree with the picture it sits
    /// under. So the bands live here once and both callers read them.
    ///
    /// Three bands, not a ramp: the eye cannot rank twenty hues, and the
    /// question a hydrophobicity figure answers is "which face is greasy",
    /// not "is this −3.2 or −3.5". The cut-offs are the ones the scale
    /// itself suggests — above +1.5 is reliably buried, below −1.5
    /// reliably exposed.
    public static func hydrophobicityBand(_ kd: Float) -> Colour {
        kd > 1.5 ? Palette.colour(hue: "orange")!
            : (kd < -1.5 ? Palette.colour(hue: "blue")!
                         : Palette.grey(percent: 80))
    }

    /// The same band for a one-letter code, which is what the ruler holds.
    ///
    /// Nil where Kyte–Doolittle says nothing: a nucleotide, a ligand, an
    /// unknown residue. The caller draws its own default rather than being
    /// handed a grey that claims "neutral" about something the scale was
    /// never defined for.
    public static func hydrophobicity(ofOneLetter one: Character) -> Colour? {
        guard let three = ResidueColouring.threeLetter[one],
              let kd = Self.kyteDoolittle[three] else { return nil }
        return hydrophobicityBand(kd)
    }

    static func byHydrophobicity(_ s: Structure) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: s.atomCount)
        for i in 0..<s.atomCount {
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, r < s.residues.count else { continue }
            let kd = Self.kyteDoolittle[s.residues[r].compID]
            guard let kd else { continue }
            out[i] = nearestPaletteIndex(hydrophobicityBand(kd))
        }
        return out
    }

    /// **A HUE PER MOTIF, IN A STABLE ORDER.**
    ///
    /// Marc, 2026-12-03: *"a kinase should be loaded and coloured using
    /// KLIFS motifs by default, each motif in a different colour"*, and
    /// the same for a GPCR's transmembrane segments.
    ///
    /// The order is the motifs' first appearance along the chain, so a
    /// kinase reads β1, glycine-rich loop, β2 … down the sequence rather
    /// than alphabetically — and so two structures of the same protein
    /// get the same colours, which an alphabetical order would also give
    /// but a dictionary's order would not.
    ///
    /// **A RESIDUE IN NO MOTIF KEEPS THE DEFAULT GREY.** Most of a kinase
    /// is not in the KLIFS pocket, and colouring the remainder would
    /// claim a membership the database did not assert.
    /// **THE MOTIFS IN ORDER, AND THE COLOUR EACH ONE GETS — one table,
    /// read by the figure, the legend and the sequence ruler.**
    ///
    /// The ordering rule was written out three times once the ruler
    /// gained a Motifs button, and a rule written three times is a rule
    /// that gets repaired once: the figure and the ruler would have
    /// drifted into disagreeing about what colour the DFG motif is,
    /// which is the same defect as the secondary-structure palettes on
    /// 2026-12-03 and the chemistry table before them.
    public static func motifOrder(_ s: Structure) -> [String] {
        guard let motifs = s.motifs, !motifs.isEmpty else { return [] }
        var order: [String] = []
        for r in 0..<s.residues.count {
            guard let m = motifs[r] else { continue }
            if !order.contains(m) { order.append(m) }
        }
        return order
    }

    /// The palette slot a motif takes, by its place in that order.
    public static func motifSlot(_ index: Int) -> UInt8 {
        PaletteSlots.hue(index % Palette.hueAngles.count, step: .base)
    }

    /// Motif name to colour, for anything drawing beside the figure.
    public static func motifColours(_ s: Structure) -> [String: Colour] {
        var out: [String: Colour] = [:]
        for (i, m) in motifOrder(s).enumerated() {
            out[m] = Palette.all[Int(motifSlot(i))].colour
        }
        return out
    }

    /// The order domains take their colours in: first appearance along the
    /// chain, so an N-terminal domain is always the first hue whichever
    /// structure it is in.
    public static func domainOrder(_ s: Structure) -> [String] {
        guard let domains = s.domains, !domains.isEmpty else { return [] }
        var order: [String] = []
        for r in 0..<s.residues.count {
            guard let d = domains[r] else { continue }
            if !order.contains(d) { order.append(d) }
        }
        return order
    }

    /// Domain name to colour, for anything drawing beside the figure.
    ///
    /// **THE SAME HUE WHEEL THE MOTIFS USE**, through `motifSlot`, because
    /// the two buttons sit next to each other in the ruler and a reader
    /// switching between them is comparing two assignments of the same
    /// chain. Two wheels would make that comparison a colour-matching
    /// exercise instead of a reading.
    public static func domainColours(_ s: Structure) -> [String: Colour] {
        var out: [String: Colour] = [:]
        for (i, d) in domainOrder(s).enumerated() {
            out[d] = Palette.all[Int(motifSlot(i))].colour
        }
        return out
    }

    /// What the ruler and the legend paint a SUB-domain, keyed by its label
    /// and carrying its parent domain's hue.
    public static func subdomainColours(_ s: Structure) -> [String: Colour] {
        guard let subs = s.subdomains, let order = s.subdomainOrder,
              let domains = s.domains else { return [:] }
        let slots = domainSlots(s)
        var out: [String: Colour] = [:]
        for label in order {
            // A sub-label's parent is whichever domain its residues are in,
            // and they are all in one: the assignment is filtered to a
            // domain's own residues before it is ever adopted.
            guard let r = subs.filter({ $0.value == label }).keys.min(),
                  let d = domains[r], let slot = slots[d]?[label]
            else { continue }
            out[label] = Palette.all[Int(slot)].colour
        }
        return out
    }

    /// **NIL WHEN NOTHING WAS ASSIGNED, so the refusal stays honest.**
    ///
    /// `Structure.domains` is nil until Pfam has been asked and has
    /// answered. A figure that painted everything one colour here would be
    /// indistinguishable from the bug this file exists to fix, and the
    /// renderer's "NOT DRAWN" notice is the correct answer for a structure
    /// InterPro has no opinion about — which is many of them.
    /// **A SUB-LEVEL SHIFTS HUE, IT DOES NOT SHIFT LIGHTNESS — AND THAT
    /// WAS MEASURED, NOT ASSUMED.**
    ///
    /// Marc asked for the drill-down to live inside the Domains colouring,
    /// so the first version did the obvious thing: same hue, three
    /// lightness steps from the palette's own `light / base / deep`. In the
    /// sequence ruler it was perfect — three flat bands, (235,183,143),
    /// (214,124,45) and (161,91,31), read straight off the screenshot.
    ///
    /// **IN THE 3D FIGURE IT WAS INVISIBLE.** Sampled off the same window
    /// on 2RH1: the extracellular end of the bundle averaged (228,146,132)
    /// and the cytoplasmic end (221,129,116) — a difference of about 17 —
    /// while the lighting swung each end across a luma range of about 200.
    /// The signal was an order of magnitude under the noise.
    ///
    /// The reason is not a bug anywhere. **Lightness is the channel the
    /// renderer's own shading uses.** Encoding data in lightness inside a
    /// lit scene puts the data and the lighting in one channel, and the
    /// lighting wins; a ribbon curving away from the key light darkens by
    /// far more than one palette step. Hue is untouched by diffuse
    /// shading, which is why every tone sampled off that figure held the
    /// same r > g > b ratio across the whole 200-unit range.
    ///
    /// So a sub-level takes the NEXT HUE ALONG at the same step. Adjacent
    /// hues are about 30° apart, which is near enough to read as one
    /// family and far enough to survive being lit. Each domain takes a
    /// block of hues as wide as the sub-level, so two domains cannot land
    /// on each other's shades.
    ///
    /// **AND WITH NO SUB-LEVEL THE BLOCK IS ONE WIDE**, which is exactly
    /// the allocation `motifSlot` has always made — so a plain domain
    /// figure is unchanged by any of this.
    static func domainSlots(_ s: Structure) -> [String: [String: UInt8]] {
        let order = domainOrder(s)
        let subs = s.subdomainOrder ?? []
        let block = max(1, subs.count)
        var out: [String: [String: UInt8]] = [:]
        for (i, d) in order.enumerated() {
            let first = i * block
            var table = ["": PaletteSlots.hue(first, step: .base)]
            for (j, sub) in subs.enumerated() {
                table[sub] = PaletteSlots.hue(first + j, step: .base)
            }
            out[d] = table
        }
        return out
    }

    static func byDomain(_ s: Structure) -> [UInt8]? {
        guard let domains = s.domains, !domains.isEmpty else { return nil }
        let slots = domainSlots(s)
        let subs = s.subdomains ?? [:]
        var out = [UInt8](repeating: 0, count: s.atomCount)
        for i in 0..<s.atomCount {
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, let d = domains[r], let table = slots[d] else {
                continue
            }
            // **THE SUB-LEVEL ONLY EVER SUBDIVIDES A DOMAIN.** A residue
            // outside every Pfam domain stays unpainted even where UniProt
            // has an opinion about which side of the membrane it is on.
            // This is a finer drill down ON the domain, which is what was
            // asked for; a band that escaped its domain would make the
            // first level unreadable.
            out[i] = table[subs[r] ?? ""] ?? table[""] ?? 0
        }
        return out
    }

    static func byMotif(_ s: Structure) -> [UInt8]? {
        guard let motifs = s.motifs, !motifs.isEmpty else { return nil }
        let order = motifOrder(s)
        var hueOf: [String: UInt8] = [:]
        for (i, m) in order.enumerated() { hueOf[m] = motifSlot(i) }
        var out = [UInt8](repeating: 0, count: s.atomCount)
        for i in 0..<s.atomCount {
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, let m = motifs[r], let slot = hueOf[m] else {
                continue
            }
            out[i] = slot
        }
        return out
    }

    /// **THE CHEMISTRY KEY.**
    ///
    /// `colour the protein by chemistry` arrived with the ruler's buttons
    /// and carried no legend, because the legend block runs only for
    /// properties `Ramps` names and chemistry is not one — the same gap
    /// the comment above `hydrophobicity` describes. A figure in six
    /// colours with nothing saying what they mean is what §4 rule ②
    /// exists to stop.
    ///
    /// The colours come from `ResidueColouring.colour`, the table the
    /// figure and the sequence row both read, so the key cannot drift
    /// from either.
    public static func chemistryLegend() -> Legend {
        let classes: [(ResidueColouring.Chemistry, String)] = [
            (.positive, "positive"), (.negative, "negative"),
            (.aromatic, "aromatic"), (.hydrophobic, "hydrophobic"),
            (.polar, "polar"), (.other, "other"),
        ]
        // **THE ROW'S PHRASE IS ITS OWN CLASS, PLURALISED.**
        //
        // `select the positive residues`, `the aromatic residues` and the
        // rest already resolve — checked, not assumed, by
        // `LegendSelectionTests`. **`other` carries none**: it is the
        // class a residue falls into by not being in the other five, and
        // GAWP has no noun for "none of the above". A row with no phrase
        // offers no gesture, which is the honest answer; giving it one
        // that selects nothing would be a control that looks alive.
        return Legend(
            title: "chemistry",
            entries: classes.map {
                Legend.Entry(label: $0.1,
                             colour: ResidueColouring.colour($0.0),
                             selection: $0.1 == "other"
                                 ? nil : "the \($0.1) residues")
            },
            note: nil)
    }

    /// The legend Marc asked to have back: one row per motif, in the same
    /// order and the same colours the figure uses.
    /// **A MOTIF COLOURED BY NAME NEEDS A KEY TOO.**
    ///
    /// `colour the charge-relay triad in magenta` over a figure coloured by
    /// chain puts a magenta region on screen and leaves the legend saying
    /// `chain`, because the legend is chosen by the colour PROPERTY and a
    /// flat colour has none. Measured on 6VXX and 1FBV: the triad and the
    /// zinc brace each drew magenta with nothing anywhere to say what the
    /// magenta was.
    ///
    /// `ANNOTATION.md` §2 asks that the four annotation layers be "visually
    /// distinguishable at all times", and a colour with no key is the one
    /// thing a reader cannot distinguish. §4 rule ② says the same of a
    /// property-coloured figure: without a scale it is uninterpretable.
    ///
    /// **ONLY MOTIFS, and that is deliberate.** Giving every flat colour an
    /// entry would put one under `colour wild type in light grey`, which is
    /// what the defaults emit for every single-chain structure — a key
    /// nobody asked for on almost every figure. A motif is a named thing
    /// the user asked for by name, which is exactly the case §2 is about.
    public static func withNamedMotifs(
        _ base: Legend?,
        _ named: [(label: String, colour: Colour)]) -> Legend? {
        guard !named.isEmpty else { return base }
        // **AND THESE ROWS SELECT TOO.** The label is the motif's
        // CANONICAL name -- `SceneRenderer` puts it through
        // `structure.motifNamed` before adding it here -- so `the
        // <label>` is the same phrase the motif key's own rows use, and
        // resolves by the same path.
        let extra = named.map {
            Legend.Entry(label: $0.label, colour: $0.colour,
                         selection: "the \($0.label)")
        }
        guard let base else {
            return Legend(title: "coloured by name", entries: extra,
                          note: "the rest of the figure keeps its colours")
        }
        // Short on purpose: the swatch already carries the name, so the
        // note's whole job is to say that the last entries are not more
        // of whatever the scheme is listing.
        let names = named.map(\.label)
        let sentence = names.count == 1
            ? "\(names[0]) is a motif, not a \(base.title)"
            : "the last \(names.count) are motifs, not \(base.title)"
        // **A KEY THAT KEYS NOTHING, unless it says so.**
        //
        // `colour the cross-brace zinc module in magenta` on a 1FBV
        // coloured by chain gives the motif (197, 113, 194) and gives
        // chain C (197, 113, 194): measured off the figure, not guessed.
        // The legend then carried TWO entries of one colour, so a magenta
        // ribbon could be read as either and the key resolved nothing --
        // the one thing a legend exists to do.
        //
        // The colour is NOT changed. The user asked for magenta by name
        // and gets magenta; silently nudging it would make the figure
        // disagree with the sentence that produced it, which is the
        // defect this whole surface is about. GAWP says what it cannot
        // resolve instead of resolving it on the reader's behalf.
        let hits = named.compactMap { n in
            base.entries.first { $0.colour == n.colour }
                .map { (motif: n.label, entry: $0.label) }
        }
        // The sentence above has already said the motif's name when there
        // is one of it, so this does not say it again: the note is capped
        // at half the figure's width and a repeated 23-character name is
        // what pushes it into the cap on a narrow export.
        let clash: String?
        switch (hits.count, names.count) {
        case (0, _):  clash = nil
        case (1, 1):  clash = "and the same colour as \(hits[0].entry)"
        case (1, _):  clash = "\(hits[0].motif) and \(hits[0].entry) "
                            + "are the same colour"
        default:      clash = "\(hits.count) pairs here are the same colour"
        }
        return Legend(
            title: base.title,
            entries: base.entries + extra,
            note: [base.note, sentence, clash].compactMap { $0 }
                  .joined(separator: " \u{2014} "))
    }

    public static func motifLegend(_ s: Structure) -> Legend? {
        let order = motifOrder(s)
        guard !order.isEmpty else { return nil }
        let entries = order.enumerated().map { i, m in
            // **THE LABEL IS ALREADY THE PHRASE.** A motif's name is what
            // the grammar calls it — `select the glycine-rich loop` has
            // always worked — so the row's selection is its own label with
            // an article, and NOT a residue range computed here. A range
            // computed at legend-build time would be a second answer to a
            // question the selection engine already answers, and the two
            // would drift the first time a motif definition changed.
            Legend.Entry(label: m,
                         colour: Palette.all[Int(motifSlot(i))].colour,
                         selection: "the \(m)")
        }
        return Legend(
            title: s.motifSource.map { "\($0) motifs" } ?? "motifs",
            entries: entries,
            // **NO NOTE — Marc, 2026-12-25: "Remove the text
                  // 'residues outside these keep...'".** It said the same
                  // thing under every key, and a reader works it out from
                  // the figure: an uncoloured residue is not in the key.
                  note: nil)
    }

    /// **THE DOMAIN KEY, for the same reason the motifs have one.**
    ///
    /// Marc asked for the motif legend back *"showing the colour for each
    /// motif"*, and a domain figure needs it more, not less: 1ATP comes
    /// back with ONE Pfam domain, so without a key the figure says
    /// "salmon" and never says that salmon is the protein kinase domain.
    /// A one-colour figure with no legend is the only kind that cannot be
    /// read at all.
    ///
    /// The note is not boilerplate. The white in that figure is the
    /// N-terminal tail and the linkers, which Pfam is RIGHT to say nothing
    /// about — and a reader who took uncoloured for unresolved would be
    /// reading a gap in the model where there is a gap in the annotation.
    public static func domainLegend(_ s: Structure) -> Legend? {
        let order = domainOrder(s)
        guard !order.isEmpty else { return nil }
        let base = s.domainSource.map { "\($0) domains" } ?? "domains"

        // **WITH A SUB-LEVEL, THE KEY IS THE SUB-LEVEL.** Listing the
        // domain at its base step as well would put a fourth swatch beside
        // three shades of itself, one of which IS the base step — a key
        // that has to be decoded before it can be read.
        if let subs = s.subdomainOrder, !subs.isEmpty {
            let slots = domainSlots(s)
            var entries: [Legend.Entry] = []
            for d in order {
                guard let table = slots[d] else { continue }
                for sub in subs {
                    guard let slot = table[sub] else { continue }
                    // One domain names the sub-levels alone; several have
                    // to say which domain each shade belongs to, because
                    // the same three words appear under every hue.
                    let label = order.count == 1 ? sub : "\(d) · \(sub)"
                    // **AND THIS BRANCH'S ROWS SELECT TOO — 2026-12-25.**
                    //
                    // Marc: *"B-factor and Domains legend does NOT have
                    // the row icons."* The icons appear when a row has a
                    // phrase, and the domain key has TWO branches: this
                    // one, for a domain split into sub-levels, and the
                    // plain one below. Only the one below was wired, so
                    // whether the key acted depended on whether the
                    // structure happened to have subdomains.
                    //
                    // The label may read `<domain> · <sub-level>`, which
                    // is a caption rather than a name, so the phrase is
                    // built from the SUB-LEVEL alone -- that is what the
                    // swatch colours.
                    entries.append(Legend.Entry(
                        label: label,
                        colour: Palette.all[Int(slot)].colour,
                        selection: "residues in the \(sub)"))
                }
            }
            if !entries.isEmpty {
                let title = order.count == 1
                    ? order[0] : base
                return Legend(
                    title: s.subdomainSource.map { "\(title), by \($0)" }
                        ?? title,
                    entries: entries,
                    note: nil)   // removed with the others; see above
            }
        }

        let entries = order.enumerated().map { i, d in
            // **`residues in X`, NOT `the X` — 2026-12-25.**
            //
            // A domain's name is its phrase, but `the Protein kinase
            // domain` does not PARSE: `protein` is a noun, so the object
            // reading finishes after two words and the sentence comes
            // back *Expected end of statement, found "kinase"*. Pfam
            // names start with an ordinary word constantly, so these rows
            // shipped in builds 93 and 94 writing a sentence the grammar
            // rejected -- dead controls.
            //
            // The fix is NOT to widen the object position. I tried that:
            // letting a failed noun-phrase reading fall back to a literal
            // name made the literal path a catch-all, and fifteen tests
            // failed on sentences GAWP exists to refuse -- `the zinc
            // module`, `count waters are lovely`, `hide water above`.
            // Making a sentence parse without making it mean anything
            // moves it from refused to WRONG.
            //
            // `in` is a filter head, and `consumeName` after one takes
            // the whole run greedily, so this spelling has always worked
            // and needs no grammar change at all.
            Legend.Entry(label: d,
                         colour: Palette.all[Int(motifSlot(i))].colour,
                         selection: "residues in the \(d)")
        }
        return Legend(
            title: base,
            entries: entries,
            note: nil)   // removed with the others; see above
    }

    /// **ONE SECONDARY-STRUCTURE PALETTE, FOR THE FIGURE AND THE RULER.**
    ///
    /// The figure drew helices red and loops teal; the sequence row drew
    /// them magenta and grey. Only the strands agreed. With Marc's third
    /// ruler button putting both into this scheme at once, the two sat
    /// side by side under the same heading disagreeing about what a helix
    /// looks like — which is worse than either being wrong alone, because
    /// a reader assumes the difference means something.
    ///
    /// The names are hues from the palette, so the ruler can ask for the
    /// same three without importing the renderer.
    public static let helixHue = "red"
    public static let strandHue = "yellow"
    public static let loopHue = "teal"

    /// DSSP's assignment, reduced to the three classes a cartoon shows.
    static func bySecondaryStructure(_ s: Structure) -> [UInt8] {
        let ss = DSSP.assign(s)
        var out = [UInt8](repeating: 0, count: s.atomCount)
        for i in 0..<s.atomCount {
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, r < s.residues.count else { continue }
            let kind = ss.kind(r)
            let hue: String
            switch kind {
            case .alphaHelix, .helix310, .piHelix: hue = Self.helixHue
            case .betaStrand, .isolatedBridge:     hue = Self.strandHue
            default:                               hue = Self.loopHue
            }
            if let c = Palette.colour(hue: hue) {
                out[i] = nearestPaletteIndex(c)
            }
        }
        return out
    }

    /// The legend for `colour by secondary structure`.
    ///
    /// `Ramps.categorical` is shared by chain and secondary structure, so
    /// this fell through to the same twelve numbered entries that made a
    /// two-chain figure claim twelve chains. The fix for `by chain` keyed on
    /// the property name and did not cover its sibling — the same bug, one
    /// case along.
    ///
    /// Three classes, because that is what a cartoon draws: a reader cannot
    /// tell a 3-10 helix from an α-helix in a ribbon, and a legend naming
    /// distinctions the figure does not make is worse than none.
    public static func secondaryStructureLegend() -> Legend {
        Legend(title: "secondary structure",
               entries: [
                // The plural is the phrase GAWP takes: `select the
                // helices` resolves, `select the helix` happens to as
                // well, and the plural is what a key row means.
                .init(label: "helix", colour: Palette.colour(hue: "red")!,
                      selection: "the helices"),
                .init(label: "strand",
                      colour: Palette.colour(hue: "yellow")!,
                      selection: "the strands"),
                .init(label: "loop", colour: Palette.colour(hue: "teal")!,
                      selection: "the loops"),
               ],
               note: nil)
    }

    /// The legend for `colour by hydrophobicity`.
    ///
    /// Kyte–Doolittle, banded. The labels name the CUT-OFFS rather than
    /// saying "high" and "low", because a reader comparing two figures needs
    /// to know where the line was drawn.
    public static func hydrophobicityLegend() -> Legend {
        Legend(title: "hydrophobicity (Kyte–Doolittle)",
               entries: [
                // **THE ROW'S PHRASE IS ITS OWN BAND, NOT A CHEMISTRY
                // CLASS.**
                //
                // Marc asked for the hydrophobicity key to be clickable
                // along with the others. The tempting phrase is `the
                // hydrophobic residues` – it already resolved, and it
                // is the wrong set: that is the CHEMISTRY class, while
                // this row is coloured by a Kyte–Doolittle cut at
                // +1.5. A row that selects a different set from the one
                // it is coloured by points the reader at the wrong
                // atoms, which is worse than a row that cannot be
                // clicked at all.
                //
                // So the phrase is the band itself. That needed two
                // things that did not exist this morning: the selection
                // engine had no `hydrophobicity` property (the table was
                // in this module, which `GAWPData` cannot import), and
                // the `with a hydrophobicity above` spelling was parsed
                // as a DECORATION and silently selected the whole
                // structure. Both fixed; see `Hydrophobicity` and
                // `GRAMMAR.md`.
                //
                // **`neutral` HAS a phrase now.** It is the band BETWEEN
                // the two cuts, and this morning the language had no way
                // to say that -- the row carried nothing rather than a
                // single-sided filter that would select most of the
                // protein and claim to mean neutral.
                //
                // `between <lo> and <hi>` was added the same day, for the
                // B-factor key's rows, which have the same shape: a tick
                // on a continuous ramp means the band to the next tick.
                // The inert row was the first thing it fixed.
                .init(label: "greasy, > +1.5",
                      colour: Palette.colour(hue: "orange")!,
                      selection:
                        "residues with a hydrophobicity above 1.5"),
                .init(label: "neutral", colour: Palette.grey(percent: 80),
                      selection:
                        "residues with a hydrophobicity between -1.5 and 1.5"),
                .init(label: "polar, < −1.5",
                      colour: Palette.colour(hue: "blue")!,
                      selection:
                        "residues with a hydrophobicity below -1.5"),
               ],
               note: nil)
    }

    /// N-terminus to C-terminus, PER CHAIN.
    ///
    /// Restarting at each chain is the point: a spectrum run across a whole
    /// multimer makes chain B start where chain A left off, so two identical
    /// protomers come out different colours and the figure implies a
    /// difference that is not there.
    static func byRainbow(_ s: Structure) -> [UInt8] {
        // Residue ordinal within its chain, and the chain's length.
        var ordinal = [Int](repeating: 0, count: s.residues.count)
        var lengthOf: [Int: Int] = [:]
        for (i, r) in s.residues.enumerated() {
            ordinal[i] = lengthOf[Int(r.chainIndex), default: 0]
            lengthOf[Int(r.chainIndex), default: 0] += 1
        }
        let stops = Ramps.rainbow.stops
        var out = [UInt8](repeating: 0, count: s.atomCount)
        guard !stops.isEmpty else { return out }
        for i in 0..<s.atomCount {
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, r < ordinal.count,
                  let n = lengthOf[Int(s.residues[r].chainIndex)], n > 1
            else { continue }
            let t = Float(ordinal[r]) / Float(n - 1)
            // SMOOTH, not snapped to the nearest stop.
            //
            // This read `Int(t * (stops.count - 1) + 0.5)` and then
            // `nearestPaletteIndex`, so five stops gave **five bands of ~15
            // residues** on a 76-residue chain, quantised again into the
            // twelve named hues. PyMOL gives a continuous spectrum and so does
            // this now: the palette texture carries a 64-step rainbow block,
            // and `rainbowSlot` indexes straight into it.
            //
            // `stops` is still read above so the ramp remains the single
            // source of the spectrum; it is sampled rather than chosen from.
            out[i] = PaletteSlots.rainbowSlot(t) ?? out[i]
        }
        return out
    }

    /// The legend for `colour by rainbow`.
    ///
    /// It fell through to the sequential-ramp legend and came out as **two
    /// entries of an auto-scaled numeric range** — meaningless for a
    /// spectrum, whose axis is position along the chain and has no units.
    ///
    /// Names the ENDS, because that is the only thing a reader needs: which
    /// end is the N-terminus.
    public static func rainbowLegend() -> Legend {
        let stops = Ramps.rainbow.stops
        guard let first = stops.first?.colour,
              let last = stops.last?.colour else {
            return Legend(title: "rainbow", entries: [], note: nil)
        }
        return Legend(title: "position in chain",
                      entries: [.init(label: "N-terminus", colour: first),
                                .init(label: "C-terminus", colour: last)],
                      // Said because it changes what the figure means: a
                      // spectrum run across a whole multimer would make two
                      // identical protomers different colours.
                      note: "restarts at each chain",
                      // **NOT IN THE VIEWPORT.** Marc, 2026-11-25:
                      // *"remove the position in chain box"*. A single-chain
                      // structure loads with `colour the protein by
                      // rainbow`, so this box appeared over every figure
                      // anyone opened — three lines of chrome saying what a
                      // blue-to-red ramp down a chain already says.
                      //
                      // It stays in the EXPORT, because the two have
                      // different readers: the person at the viewport chose
                      // the ramp a second ago and can see the script line
                      // that set it, and a reader of a published figure has
                      // neither.
                      isSelfEvident: true)
    }

    /// Kyte–Doolittle hydropathy indices.
    /// **THE TABLE MOVED TO `GAWPData.Hydrophobicity` — 2026-12-25.**
    ///
    /// Not copied: forwarded. `GAWPStyle` depends on `GAWPData` and not
    /// the reverse, so while these twenty numbers lived here the
    /// SELECTION ENGINE could not see them — `colour the protein by
    /// hydrophobicity` worked and `select residues with hydrophobicity
    /// above 1.5` answered "hydrophobicity is not loaded". One property
    /// with two answers, decided by which module held a table.
    ///
    /// Kept as a name here because the colouring and its tests read it,
    /// and because two tables of the same numbers is one table that gets
    /// corrected and one that does not.
    public static var kyteDoolittle: [String: Float] {
        Hydrophobicity.kyteDoolittle
    }

    /// A BANDED ramp — pLDDT's four AlphaFold bins, not a continuous scale.
    ///
    /// `STYLE.md` §4: the AlphaFold colours and the AlphaFold cut points,
    /// *"read instantly by everyone; deviating is harmful"*. A band is a hard
    /// edge on purpose: 89 and 91 mean different things about whether to
    /// believe a loop, and a smooth ramp between them hides exactly that.
    ///
    /// pLDDT lives in the B-factor column of a predicted model, which is why
    /// this needs no new data — and why it must only be offered when the file
    /// IS a prediction. A crystal structure's B-factors in these bands would
    /// be meaningless, so `load` asks for pLDDT only when `exptl.method` says
    /// the model was computed.
    static func banded(_ values: [Float], count n: Int,
                       ramp: Ramp) -> [UInt8]? {
        guard values.count >= n, n > 0, !ramp.bands.isEmpty else { return nil }
        // **THE BAND'S OWN COLOUR, through the scale block.**
        //
        // This read `nearestPaletteIndex(band.colour)`, so AlphaFold's
        // four pLDDT colours were drawn as the nearest palette hues to
        // them — while the key, built from `ramp.legend()`, showed the
        // real ones. STYLE.md §4 says those cut points and colours are
        // *"read instantly by everyone; deviating is harmful"*, and a
        // figure whose blue is not AlphaFold's blue is a deviation
        // nobody declared.
        //
        // The block is sampled across the ramp's domain, and a banded
        // ramp's `colour(for:)` returns the band's exact colour, so a
        // slot at any t inside a band holds that band — which makes
        // the figure and the key the same four colours.
        // **THE BAND FIRST, THEN ITS CENTRE SLOT — not the value's.**
        //
        // Mapping the VALUE to a slot quantises pLDDT to 64 steps
        // across 0…100, which is 1.56 units a slot, and AlphaFold's
        // cut points are 50, 70 and 90. A slot spanning 49.2…50.8
        // straddles the first of them, so 49.9 and 50.1 — different
        // bands — could be drawn the same colour, and 55 and 65 —
        // the SAME band — different ones.
        //
        // `LoadDefaultsTests` caught both halves of that within one
        // gate run: *"55 and 65 are both 'low' and must match"*. §4
        // calls these cut points *"read instantly by everyone;
        // deviating is harmful"*, and blurring an edge by 0.8 of a
        // unit is a deviation no reader could see.
        //
        // So the value chooses a BAND, and the band's own centre
        // chooses the slot. Every value in a band gets one index,
        // the edges stay exactly where the ramp puts them, and the
        // slot holds the band's exact colour because a banded ramp
        // is flat across it.
        let d = ramp.domain ?? (min: 0, max: 1)
        let span = d.max - d.min
        func slot(of band: RampBand) -> UInt8 {
            guard span > 0 else { return PaletteSlots.scaleSlot(0) ?? 0 }
            let lo = max(band.lower, d.min), hi = min(band.upper, d.max)
            let mid = (lo + hi) / 2
            return PaletteSlots.scaleSlot((mid - d.min) / span) ?? 0
        }
        var out = [UInt8](repeating: 0, count: n)
        for i in 0..<n {
            let v = values[i]
            let band = ramp.bands.first { v >= $0.lower && v < $0.upper }
                ?? ramp.bands.last!
            out[i] = slot(of: band)
        }
        return out
    }

    /// Formal charge per residue, as a DIVERGING ramp about zero.
    ///
    /// Not a Poisson–Boltzmann solve — that is `electrostatics`, which needs
    /// data a coordinate file does not carry and still reports as undrawable.
    /// This is the residue-level charge every structural biologist counts by
    /// hand: Asp and Glu negative, Lys and Arg positive, His half.
    static func chargeRamp(_ s: Structure, count n: Int) -> [UInt8]? {
        var charges = [Float](repeating: 0, count: n)
        var any = false
        for i in 0..<n {
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, r < s.residues.count else { continue }
            let q = Self.residueCharge[s.residues[r].compID] ?? 0
            charges[i] = q
            if q != 0 { any = true }
        }
        guard any else { return nil }
        return ramp(charges, count: n, diverging: true)
    }

    static let residueCharge: [String: Float] = [
        "ASP": -1, "GLU": -1, "LYS": 1, "ARG": 1, "HIS": 0.5,
    ]

    public static func canDraw(_ property: String) -> Bool {
        supported.contains(normalise(property))
    }

    static func normalise(_ p: String) -> String {
        let t = p.lowercased().trimmingCharacters(in: .whitespaces)
        if t == "bfactor" { return "b-factor" }
        return t
    }

    /// One hue per chain, in the order the chains first appear.
    ///
    /// Appearance order rather than alphabetical: a two-chain complex should
    /// get the same two colours whether its chains are A/B or H/L, and a
    /// reader comparing two panels cares that chain 1 is chain 1, not that H
    /// sorts before L.
    /// The legend for `colour by chain`, built from the CHAINS THAT EXIST.
    ///
    /// **`Ramps.categorical` holds twelve fixed stops, and the categorical
    /// legend enumerated all twelve, labelled "1"…"12".** On 1ATP — two
    /// chains, E and I — the figure carried a legend claiming twelve chains
    /// with numbers for names. The colouring itself was right: it reported
    /// "by chain → 2 distinct over 2934 atoms" on the line above.
    ///
    /// A legend is the one part of a figure a reader trusts without checking,
    /// which is why §4 rule ② required one at all. One that invents ten
    /// chains and renames the other two is worse than none.
    public static func chainLegend(_ s: Structure) -> Legend {
        var order: [String] = []
        var colourOf: [String: UInt8] = [:]
        var next: UInt8 = 0
        // The same walk `byChain` does, so the legend's colours are the
        // figure's colours by construction rather than by coincidence.
        for i in 0..<s.atomCount {
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, r < s.residues.count else { continue }
            let chain = s.residues[r].chainIndex
            let id = chain >= 0 && chain < s.chains.count
                ? s.chains[chain].authAsymID : "?"
            if colourOf[id] == nil {
                colourOf[id] = Self.chainHue(next)
                order.append(id)
                next = next &+ 1
            }
        }
        // `chainHue` returns a PALETTE INDEX, 1-based, with 0 reserved for
        // "the style's default colour" — the same convention
        // `PaletteTexture.indices()` builds the shader's 1-D texture from. So
        // index n is `Palette.all[n - 1]`, and getting that off by one would
        // give a legend whose swatches are each one hue from the figure's.
        return Legend(
            title: "chain",
            entries: order.map { id in
                let slot = Int(colourOf[id] ?? 0)
                let colour = slot >= 1 && slot <= Palette.all.count
                    ? Palette.all[slot - 1].colour
                    : Palette.grey(percent: 80)
                // The chain key's label is the bare author id, "A", and
                // `select A` is not a sentence. `chain A` is, so the
                // phrase is built rather than reused — the one place in
                // the three keys where the label is not already a phrase.
                return Legend.Entry(label: id, colour: colour,
                                    selection: "chain \(id)")
            },
            // THE WHEEL WRAPS AT TWELVE, and the legend must say so.
            //
            // The SARS-CoV-2 spike has 18 author chains, so six pairs of them
            // get the same hue. A legend listing eighteen entries where six
            // pairs look identical is not interpretable, and a reader would
            // reasonably conclude the figure was mislabelled rather than that
            // the palette ran out.
            //
            // Said in the legend rather than fixed by inventing more colours:
            // twelve is as many as the OKLCH wheel supports at equal
            // lightness, and a thirteenth that was merely *different* would
            // break the property §1 of `STYLE.md` built the palette for.
            note: {
                if order.count == 1 { return "one chain" }
                let used = Set(order.compactMap { colourOf[$0] })
                return used.count < order.count
                    ? "\(order.count) chains, \(used.count) colours — "
                      + "the palette wraps at 12, so some share a hue"
                    : nil
            }())
    }

    static func byChain(_ s: Structure) -> [UInt8] {
        var seen: [String: UInt8] = [:]
        var next: UInt8 = 0
        var out = [UInt8](repeating: 0, count: s.atomCount)
        for i in 0..<s.atomCount {
            // Atoms carry a residue index and residues carry the chain, so the
            // chain of an atom is one hop. Reading it per atom rather than
            // caching per residue keeps this honest about missing rows: an
            // atom whose residue index is out of range gets the default
            // rather than silently inheriting its neighbour's colour.
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, r < s.residues.count else { continue }
            // THE AUTHOR CHAIN, not the asym unit.
            //
            // `label_asym_id` gives every entity its own chain, so a
            // glycoprotein has one per sugar: the SARS-CoV-2 spike trimer has
            // **51 of them** for three protomers. Coloured by that, the three
            // chains a reader can see landed on near-identical hues after the
            // twelve-colour wheel wrapped, and the trimer came out one colour.
            //
            // `auth_asym_id` is what a crystallographer means by "chain A",
            // and it is what the caption will say.
            let chain = s.residues[r].chainIndex
            let id = chain >= 0 && chain < s.chains.count
                ? s.chains[chain].authAsymID : "?"
            if let c = seen[id] { out[i] = c; continue }
            seen[id] = Self.chainHue(next)
            out[i] = Self.chainHue(next)
            next = next &+ 1
        }
        return out
    }

    /// Successive chains get hues that are FAR APART on the wheel.
    ///
    /// Walking 1, 2, 3 gave the first three chains red, orange and yellow —
    /// adjacent hues that read as one colour on a cartoon. The SARS-CoV-2
    /// spike trimer came out essentially monochrome, which is the one thing
    /// `colour by chain` exists to prevent.
    ///
    /// A stride of 5 is coprime with 12, so it visits every hue exactly once
    /// before repeating — 1, 6, 11, 4, 9, 2, 7, 12, 5, 10, 3, 8 — and no two
    /// consecutive chains are neighbours. Beyond twelve chains it wraps:
    /// repeated colour is better than running out, and interpolating would
    /// give neighbouring chains indistinguishable shades.
    public static func chainHue(_ n: UInt8) -> UInt8 {
        // THE `base` STEP, NOT THE PALEST.
        //
        // This returned `(n * 5) % 12 + 1`, and slots 1…12 are the PALE step
        // — `Palette.all` walks steps outside and hues inside, with `.pale`
        // first. So every `colour by chain` figure used L 0.93, C 0.045: on
        // the white export ground, 1HHO's two chains came out pale pink and
        // pale mint, barely distinguishable from the page.
        //
        // The ×5 stride stays: consecutive chains land five hues apart rather
        // than adjacent, so A and B differ by more than a shade.
        PaletteSlots.hue(Int(n) * 5, step: .base)
    }

    /// CPK by element: the convention every reader already knows. Carbon grey,
    /// oxygen red, nitrogen blue, sulfur yellow, phosphorus orange.
    static func byElement(_ s: Structure) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: s.atomCount)
        for i in 0..<s.atomCount {
            // Metals and anything unlisted fall to magenta rather than to
            // carbon's grey: an unrecognised element should look unusual,
            // not blend into the backbone.
            // THE base STEP, for the same reason `chainHue` needed it.
            //
            // `cpk` holds slots 1…12, which are the PALE step — twelve hues
            // at L 0.93, C 0.045. So `colour by element` drew ATP almost
            // entirely WHITE on a white page: pale-pink oxygen, pale-blue
            // nitrogen, pale-yellow sulfur. CPK is a convention whose whole
            // value is that a reader recognises the colours instantly, and at
            // that lightness there is nothing to recognise.
            //
            // Slot 0 is the style's grey default and stays as it is: carbon
            // and hydrogen are meant to recede.
            let slot = cpk[s.atoms.elementZ[i]] ?? 11
            out[i] = slot == 0 ? 0 : PaletteSlots.hue(Int(slot) - 1,
                                                      step: .base)
        }
        return out
    }

    /// **THE SAME ELEMENT COLOUR THE FIGURE USES, for anything that is
    /// not the figure.**
    ///
    /// The ligand card draws a nitrogen label and it has to be the blue
    /// the molecule's nitrogens are. Two element palettes in one window
    /// is a rule written twice, and the one that gets corrected is
    /// whichever the next bug report happens to name.
    ///
    /// Nil for carbon and hydrogen, which CPK deliberately leaves as the
    /// unremarkable colour so the heteroatoms carry the signal: a caller
    /// uses its own ink for those.
    public static func elementColour(_ z: Int) -> Colour? {
        guard z >= 0, z <= Int(UInt8.max) else { return nil }
        guard let slot = cpk[UInt8(z)], slot != 0 else { return nil }
        // The same hue wheel the figure resolves through, at the same
        // step, so the two cannot drift.
        return Palette.all[Int(PaletteSlots.hue(Int(slot) - 1, step: .base))].colour
    }

    /// Palette indices matching CPK as closely as twelve hues allow.
    ///
    /// Index `p` is `Palette.all[p - 1]`, and the first twelve are the hue
    /// wheel in order: red, orange, yellow, lime, green, teal, cyan, blue,
    /// indigo, violet, magenta, pink. **Index 0 is the renderer's default
    /// grey**, which is what CPK wants for carbon — the convention makes
    /// carbon the unremarkable atom precisely so the heteroatoms carry the
    /// signal.
    ///
    /// The first version of this table wrote oxygen as `1 + 0`, which is 1 —
    /// carbon's index. Oxygen and carbon rendered identically and the whole
    /// protein came out red. Three distinct colours were reported for a
    /// scheme that should give five, and the count was right there in the
    /// output; looking at the figure is what caught it.
    static let cpk: [UInt8: UInt8] = [
        6: 0,    // carbon — grey
        1: 0,    // hydrogen — grey
        7: 8,    // nitrogen — blue
        8: 1,    // oxygen — red
        16: 3,   // sulfur — yellow
        15: 2,   // phosphorus — orange
        9: 4,    // fluorine — lime
        17: 5,   // chlorine — green
        35: 2,   // bromine — orange, darker in CPK but orange is the family
        53: 10,  // iodine — violet
    ]

    /// A continuous property mapped across the twelve hues.
    ///
    /// Returns nil when the column is absent or constant: a B-factor ramp over
    /// a structure with no B-factors would paint everything one colour, which
    /// is indistinguishable from the bug this file exists to fix.
    static func ramp(_ values: [Float], count n: Int,
                     diverging: Bool = false,
                     range: ClosedRange<Float>? = nil) -> [UInt8]? {
        guard values.count >= n, n > 0 else { return nil }
        var lo = Float.greatestFiniteMagnitude
        var hi = -Float.greatestFiniteMagnitude
        for i in 0..<n { lo = min(lo, values[i]); hi = max(hi, values[i]) }
        // AN EXPLICIT RANGE OVERRIDES THE DATA, which is the entire point:
        // §4 rule ③ exists so two figures can be compared, and a range that
        // quietly widened to fit an outlier would defeat it. Values outside
        // it clamp to the end stops rather than being dropped — a residue
        // beyond the stated range is still there, at the extreme.
        if let range { lo = range.lowerBound; hi = range.upperBound }
        guard hi > lo else { return nil }

        // **STRAIGHT ONTO THE SCALE BLOCK, NOT ONTO NINE GUESSES.**
        //
        // This read `diverging ? divergingStops : sequentialStops` —
        // nine (or eight) samples of the ramp, each pushed through
        // `nearestPaletteIndex`. Measured on 1UBQ by B-factor as a
        // surface: 6 distinct colours over 602 atoms, with magenta in
        // the low-B core under a key that has no magenta in it.
        //
        // `PaletteSlots.scaleSlot` indexes the 64-slot block that
        // holds THIS figure's ramp, so the figure and the legend are
        // the same numbers rather than two readings of them. The
        // caller is told which ramp to put there — see `rampUsed`.
        var out = [UInt8](repeating: 0, count: n)
        // CLAMPED AT BOTH ENDS.
        //
        // The comment above says values outside an explicit range clamp to
        // the end stops. The code clamped only the top, with `min`. A
        // B-factor below the stated lower bound gave a negative index and
        // **crashed the exporter** — exit 133, a Swift trap, from a figure
        // script that was perfectly legal.
        //
        // Auto-scaling hid it completely: t is in 0…1 by construction when
        // the range comes from the data, so the bug could only appear once
        // §4 rule ③ was honoured.
        // Clamped at BOTH ends still: the note above is about a
        // B-factor below an explicit lower bound, which gave a
        // negative index and crashed the exporter with a Swift trap
        // from a perfectly legal figure script. `scaleSlot` clamps
        // too, and this keeps the explicit clamp so the reason stays
        // written where the arithmetic is.
        func stop(_ t: Float) -> UInt8 {
            PaletteSlots.scaleSlot(max(0, min(t, 1))) ?? 0
        }

        if diverging {
            // SYMMETRIC ABOUT ZERO. §4: "asymmetric scaling on signed data
            // lies" — a charge ramp whose white sits anywhere but zero puts
            // neutral residues in the red or the blue, which is a claim about
            // the chemistry.
            let extent = max(abs(lo), abs(hi))
            guard extent > 0 else { return nil }
            for i in 0..<n {
                out[i] = stop((values[i] / extent + 1) / 2)
            }
        } else {
            for i in 0..<n {
                out[i] = stop((values[i] - lo) / (hi - lo))
            }
        }
        return out
    }

    /// **A RAMP OVER A SPARSE PER-RESIDUE ANNOTATION.**
    ///
    /// `ramp` needs a value for every atom. RSCC and RMSD have a value for
    /// SOME residues: one the density sampling could not judge, one with no
    /// partner in the alignment. The distinction is the whole point of the
    /// two colourings — a validation figure exists to show where the
    /// evidence is thin — so this cannot fall back on `ramp` with zeroes.
    ///
    /// **UNSCORED ATOMS KEEP SLOT 0**, the same grey `byMotif` leaves a
    /// residue in no motif, and the legend says what it means. The scale is
    /// taken from the SCORED values only: letting absent residues read as
    /// zero would drag an auto-scaled lower bound down to a number nothing
    /// measured.
    static func byResidueValue(_ byResidue: [Int: Float],
                               structure s: Structure,
                               range: ClosedRange<Float>?,
                               ramp r: Ramp) -> [UInt8]? {
        guard !byResidue.isEmpty else { return nil }
        var lo = Float.greatestFiniteMagnitude
        var hi = -Float.greatestFiniteMagnitude
        for v in byResidue.values { lo = min(lo, v); hi = max(hi, v) }
        // An explicit range wins, then the ramp's declared domain, then the
        // data — §4 rule ③'s order, and the reason RSCC does not auto-scale
        // to the span of one structure: 0…1 is what the number MEANS, and a
        // figure whose worst residue is 0.82 should not paint it red.
        if let range { lo = range.lowerBound; hi = range.upperBound }
        else if let d = r.domain { lo = d.min; hi = d.max }
        guard hi > lo else { return nil }

        var out = [UInt8](repeating: 0, count: s.atomCount)
        for i in 0..<s.atomCount {
            let ri = Int(s.atoms.residueIndex[i])
            guard ri >= 0, let v = byResidue[ri] else { continue }
            let t = max(0, min((v - lo) / (hi - lo), 1))
            out[i] = PaletteSlots.scaleSlot(t) ?? 0
        }
        return out
    }

    /// THE RAMPS THAT ALREADY EXISTED.
    ///
    /// `Ramp.swift` has carried `Ramp.bFactor` — real viridis stops, #440154
    /// through #FDE725 — along with AlphaFold's pLDDT bands, ConSurf
    /// conservation, a symmetric charge ramp and a `Legend` model, since
    /// Phase 2. I built a second set by hand out of palette indices without
    /// opening the file: **the fifth thing rebuilt in this session that was
    /// already there.**
    ///
    /// The GPU path colours by an index into the 60-entry palette, so a ramp
    /// reaches it by finding the nearest palette entry to each sample. That
    /// loses a little precision against the true viridis and keeps the whole
    /// renderer unchanged; the alternative is a per-figure palette texture,
    /// which is worth doing and is not worth doing today.
    // **`stops(of:count:)` IS GONE**, with `sequentialStops` and
    // `divergingStops`. It sampled a ramp nine times and pushed each sample
    // through `nearestPaletteIndex`; its own comment said the alternative
    // "is worth doing and is not worth doing today", and 2026-12-08 was the
    // day. Deleted rather than left unused: a path nobody calls is a path
    // the next change can reach for, and this one produced the banding and
    // the magenta.
    //
    // `nearestPaletteIndex` below STAYS. It answers a different question —
    // which named palette colour a WRITTEN colour means, as in `in pale
    // blue` — and that is a nearest-match by nature.

    /// The palette entry closest to a colour, in OKLab, because nearest in
    /// sRGB is not nearest to the eye.
    public static func nearestPaletteIndex(_ target: Colour) -> UInt8 {
        // PLAIN sRGB DISTANCE, not a mixture.
        //
        // The first version added an OKLab lightness term to squared sRGB
        // differences — two quantities on different scales, summed. The
        // lightness term dominated and matched viridis's teal midpoint to a
        // MAGENTA of similar lightness, which viridis does not contain and a
        // reader would notice immediately.
        //
        // Hue and lightness both matter and sRGB distance already carries
        // both; weighting one of them by hand needs a reason, and I had
        // asserted one ("a hue mismatch costs less than a lightness
        // inversion") without checking what it did.
        var best = 1, bestDistance = Float.greatestFiniteMagnitude
        for (i, entry) in Palette.all.enumerated() {
            let c = entry.colour
            let dr = c.r - target.r, dg = c.g - target.g, db = c.b - target.b
            let d = dr * dr + dg * dg + db * db
            if d < bestDistance { bestDistance = d; best = i + 1 }
        }
        // **AND THE GREYS, WHICH ARE IN THE TABLE FOR EXACTLY THIS.**
        //
        // `PaletteTexture.indices()` appends them and says why: "A
        // desaturated colour has no near hue, so it landed on green. The
        // figure came out green while the script said light grey, which is
        // worse than the silent no-op it replaced: a wrong answer that looks
        // deliberate."
        //
        // The block was added and THIS SEARCH WAS NOT CHANGED TO SEE IT, so
        // the defect it was added to fix was still live everywhere this
        // function is the one that chooses: `colour the protein by
        // hydrophobicity` drew its neutral band at slot 17, r0.60 g0.84
        // b0.63, a green, under a legend whose own swatch is grey. Marc met
        // it on 1ATP on 2026-12-07. Measured the same day: grey 0% resolved
        // to a dark green at slot 53, and every published grey missed.
        //
        // Slot 0 is deliberately NOT a candidate. It holds grey 80% too, but
        // it means "whatever the style's default is", so resolving a written
        // grey onto it would make a figure that follows the style rather
        // than the sentence the moment the style changed.
        let greyBase = 1 + Palette.all.count
        for (i, percent) in PaletteSlots.greys.enumerated() {
            let c = Palette.grey(percent: percent)
            let dr = c.r - target.r, dg = c.g - target.g, db = c.b - target.b
            let d = dr * dr + dg * dg + db * db
            if d < bestDistance { bestDistance = d; best = greyBase + i }
        }
        return UInt8(min(best, 255))
    }



    /// A palette index on GAWP's sequential scale, for a normalised value.
    ///
    /// Exposed so a density slice reads on the SAME scale as every other
    /// continuous quantity in a figure. A slice that invented its own ramp
    /// would be a second scale in one image with nothing to say which is
    /// which — §4 rule ③'s subject exactly.
    public static func sequentialIndex(_ t: Float) -> UInt8 {
        // **THE SCALE BLOCK, like every other continuous quantity.**
        //
        // This walked `sequentialStops` — nine approximations — so a
        // density slice was banded in the same way a B-factor figure
        // was, and for the same reason. §4 rule ③ allows one
        // continuous scale in a figure, so the slice and the
        // colouring share this block by the rule that says they must
        // share a scale at all.
        PaletteSlots.scaleSlot(max(0, min(t, 1))) ?? 0
    }

}

/// WHAT A REFUSED COLOUR SCHEME IS ACTUALLY MISSING.
///
/// All five refusals read *"needs data a coordinate file does not carry"*.
/// True of three of them, misleading about one, and simply wrong about
/// another:
///
///  · `electrostatics` is not missing DATA. It is missing a
///    Poisson–Boltzmann solve, which GAWP does not do. Telling a user the
///    file lacks something sends them looking for a file.
///  · `RMSF` needs a trajectory, and GAWP's grammar ALREADY LOADS ONE —
///    `load petase.pdb with petase_md.xtc`. The generic message hides a
///    capability the tool has.
///  · `PAE` needs a file the user very likely already has, sitting beside
///    the model they downloaded.
///
/// §4 rule ②: a missing feature must be loud. Loud about the wrong reason is
/// its own kind of quiet — the user believes they have been told why.
public enum MissingInput {
    /// Every colouring `colour … by …` understands, drawable or not.
    ///
    /// The drawable ones are the cases `indices(for:)` handles; the rest are
    /// named in `reason(for:)` with the data each would need. Together they
    /// are what the tool KNOWS, which is what lets an unknown word be told
    /// apart from an unavailable one.
    /// **ONE OWNER, IN `GAWPGrammar`.** The parser needs the same list, to
    /// tell `colour rainbow` from `colour <a selection called rainbow>`, and
    /// this module depends on that one rather than the other way about.
    public static let known = ColourProperty.names

    /// **A FLAT COLUMN IS NOT AN UNKNOWN PROPERTY.**
    ///
    /// `colour the protein by occupancy` on 1ATP answered *"is not a
    /// colouring GAWP knows. Try: chain, element, B-factor, occupancy,
    /// …"* — a rejection whose own suggestion list contains the thing it
    /// rejected. Occupancy is implemented, in `indices(for:)` and in
    /// `rangeFor`; what happened is that every atom in 1ATP has
    /// occupancy 1.00, so `ramp` hit `guard hi > lo` and returned nil,
    /// and nil means "unknown" to the caller.
    ///
    /// The distinction matters because the two answers send the reader
    /// to different places: one to the documentation to find the right
    /// word, the other to the file to see that it is uniform — which is
    /// itself worth knowing about an entry, and is the answer to the
    /// question they asked.
    ///
    /// Takes the structure, because flatness is a property of the data
    /// and not of the word.
    public static func reason(for property: String,
                              in structure: Structure?) -> String {
        note(for: property, in: structure).reason
    }

    /// The whole line, prefix included, because **the prefix is a claim
    /// too.** "NOT DRAWN in v1" blames the version, which is right for
    /// electrostatics and wrong for a uniform occupancy column: that one
    /// is drawn perfectly well in v1, by any file that has a range in
    /// it. Saying "in v1" there sends the reader to wait for a release
    /// that will not change anything.
    public static func note(for property: String, in structure: Structure?)
        -> (prefix: String, reason: String) {
        if let s = structure,
           let v = ColourScheme.constantColumn(property, in: s) {
            return ("NOT DRAWN", String(format:
                "every atom in this entry has %@ %.2f, so there is no "
                + "range to ramp — the figure would be one colour",
                property, v))
        }
        // **AND A COMPUTED PROPERTY THAT CAME OUT FLAT, 2026-12-22.**
        //
        // `constantColumn` reads STORED columns — B-factor, occupancy — so a
        // property GAWP calculates could not reach that branch however flat
        // its answer was, and fell through to a reason about missing input.
        // Found by wiring `load X with Y.dcd`: the run then printed two lines
        // that contradicted each other —
        //
        //     load   1ubq · 1980 atoms · 3 models, all drawn
        //     colour by RMSF NOT DRAWN in v1 — needs at least two models to
        //            fluctuate between, and this file has one
        //
        // — for a structure with three. `RMSF.perResidue` had succeeded;
        // every residue simply fluctuated by the SAME amount, because the
        // committed trajectory displaces every atom identically, so the ramp
        // had no range and returned nil. The input was not missing at all.
        //
        // This is the `rmsf` comment's own lesson once more: a refusal is a
        // claim about the tool, and this one denied having data it was
        // holding.
        if let s = structure,
           let v = ColourScheme.flatComputation(property, in: s) {
            return ("NOT DRAWN", String(format:
                "%@ was computed and came out the same everywhere — %.2f for "
                + "every residue — so there is no range to ramp and the "
                + "figure would be one colour. The data is here; it is flat",
                property, v))
        }
        return ("NOT DRAWN in v1", reason(for: property))
    }

    public static func reason(for property: String) -> String {
        switch property.lowercased() {
        case "pae":
            // **THIS USED TO SAY "v1 cannot read it yet", AND THAT STOPPED
            // BEING TRUE.** `PredictedAlignedError` reads the matrix and
            // the `afdb` connector fetches it. What is still missing is
            // not the data but a way to ASK: PAE is pairwise, so a colour
            // needs a reference residue — "colour by PAE relative to
            // residue 50" — and the grammar has no phrase for that. A
            // refusal that names the wrong obstacle sends someone to fix
            // something that already works.
            return "PAE is pairwise: every value is about a PAIR of "
                 + "residues, so colouring one residue needs a reference "
                 + "to measure it against, and the grammar has no way to "
                 + "name one yet. The matrix itself is read — the margin "
                 + "panel's matrix tab draws it"
        case "domain":
            // **THE SAME SHAPE AS THE MOTIF REFUSAL, for the same
            // reason.** "No Pfam annotation is loaded" is not "GAWP
            // cannot colour by domain", and the difference decides
            // whether a reader goes and opens the file in the app or
            // gives up on the feature. Named: Pfam through InterPro,
            // keyed by the UniProt accession SIFTS gives for the chain.
            return "domains come from Pfam through InterPro, keyed by "
                 + "the UniProt accession SIFTS maps this chain to, and "
                 + "no domain annotation is loaded for this structure. "
                 + "That is not the same as this structure having none: "
                 + "GAWP has not asked. Open it in the app, where the "
                 + "annotation fetch runs on load"
        case "conservation":
            return "needs a multiple sequence alignment; a single structure "
                 + "cannot say what is conserved across a family"
        // **THE TWO THAT NEED A SECOND INPUT, 2026-12-18.** Both draw;
        // neither draws from coordinates alone. These messages name the
        // INPUT and the statement that supplies it, because the whole
        // lesson of the `rmsf` comment above is that a refusal which
        // misnames the obstacle sends somebody to fix the wrong thing.
        case "rscc":
            return "real-space correlation needs the OBSERVED MAP to "
                 + "correlate the model against, and none is loaded. "
                 + "`show the map` or `load 1ubq with its map` fetches "
                 + "one; an MTZ works too, through the transform. The "
                 + "calculated half GAWP makes itself"
        case "rmsd":
            return "per-residue RMSD is a deviation BETWEEN two "
                 + "structures, and this figure has one. `align the "
                 + "mutant to wild type` first — the colouring reads the "
                 + "frozen correspondence that alignment produced, which "
                 + "is §9's rule that cross-structure equivalence only "
                 + "ever goes through a frozen alignment"
        case "rmsf":
            // THE MESSAGE WENT STALE THE MOMENT RMSF WORKED. It still said
            // "v1 computes no per-residue fluctuation", which was true when
            // written and false an hour later. A refusal is as much a claim
            // about the tool as a result is, and it ages the same way.
            return "needs at least two models to fluctuate between, and "
                 + "this file has one. An NMR ensemble or a multi-model file "
                 + "works — `fixtures/cif/1d3z.cif` has ten. A trajectory "
                 + "read as models counts; v1 has no .xtc reader"
        case "electrostatics":
            // **IT DRAWS NOW, so this is only read for a structure with
            // nothing charged in it** — a hydrocarbon, a lone sugar.
            return "is a Coulomb potential of the formal charges, and "
                 + "nothing here carries one: no acidic or basic side "
                 + "chain, no phosphate or sulfate, no terminus, no ion. "
                 + "That is a missing CHARGE, not a missing file"
        case "local resolution":
            return "needs a local-resolution map from cryo-EM processing, "
                 + "a separate volume from the one being displayed"
        case "motif":
            // **"NO DATA FOR THIS STRUCTURE" IS NOT "NO SUCH FEATURE".**
            //
            // This fell through to the default below, so asking for
            // motifs on a structure KLIFS and GPCRdb do not know was told
            // that motif colouring is not something GAWP does -- a
            // plausible wrong answer of the kind R2 exists to stop, and
            // the worse for being told to somebody whose kinase lookup
            // had merely failed.
            return "needs a motif assignment, which comes from KLIFS for "
                 + "a kinase and GPCRdb for a GPCR. Neither recognises "
                 + "this entry, or the lookup has not answered yet"
        case "chemistry":
            return "needs a polymer with amino acids in it: the classes "
                 + "are side-chain chemistry, and a nucleic acid or a "
                 + "lone ligand has none"
        default:
            // **A TYPO IS NOT A FEATURE AWAITING DATA.**
            //
            // This branch answered every unrecognised word with "needs data
            // a coordinate file does not carry", so `colour the protein by
            // unicorn` was told it had asked for a real property that v1
            // cannot compute yet. That is a plausible wrong answer: the
            // reader goes looking for the file that would supply it.
            //
            // The ones this tool genuinely cannot compute are named above
            // and each says WHY. Anything else it has simply never heard of,
            // and the useful reply is the list of what it does know.
            return "is not a colouring GAWP knows. Try: "
                + known.joined(separator: ", ")
        }
    }
}
