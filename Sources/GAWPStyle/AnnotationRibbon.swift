// Task 4.10 — the annotation ribbon. `ANNOTATION.md` §9.
//
// §9's opening line is the design argument:
//
//     "Annotation turns a structure into a Christmas tree unless its primary
//      surface is 2D. A genome-browser-style track ribbon under the viewport,
//      linked bidirectionally to the 3D view."
//
// And its closing claim: "essentially a genome browser applied to one sequence,
// which nobody has built properly."
//
// The acceptance criterion is three interactions — "hover highlights; click
// selects; drag selects" — and all three are the SAME operation underneath: a
// ribbon coordinate becomes a residue range, which becomes a selection. So the
// mapping is the thing to get right and the thing to test; the three gestures
// differ only in what they do with the result.
//
// "BIDIRECTIONALLY" is the part that is easy to half-build. A ribbon that
// highlights 3D on hover but does not light up when the 3D view's selection
// changes is a one-way control, and the user discovers the asymmetry by
// accident. Both directions are therefore one type with one source of truth.

import Foundation
import GAWPGrammar

/// A ribbon track. §9's figure names seven; the ones derivable now are built,
/// and the rest are declared rather than faked, because a track that renders
/// empty is indistinguishable from a track with nothing to show.
/// **WHAT THE CONFIDENCE ROW IS ACTUALLY SHOWING.**
///
/// Marc: "give the coverage band some useful information using text or
/// colors, if nothing available, remove it." It had neither — a row
/// labelled `confidence` on a band of colour, with nothing saying what
/// the colour was or which way was good.
///
/// B-factor and pLDDT are not the same quantity and do not run the
/// same way: a LOW B-factor is a well-ordered atom, a HIGH pLDDT is a
/// confident prediction. Calling both "confidence" and colouring them
/// identically inverts one of them, which is worse than saying nothing.
public enum ConfidenceKind: String, Sendable, CaseIterable {
    case bFactor, pLDDT

    /// What the row is called, in the units a reader knows.
    public var label: String {
        switch self {
        case .bFactor: "B-factor"
        case .pLDDT:   "pLDDT"
        }
    }

    /// Which end of the scale is the good end, said in words because
    /// the two run opposite ways.
    public var goodEnd: String {
        switch self {
        case .bFactor: "low = ordered"
        case .pLDDT:   "high = confident"
        }
    }

    /// **THE RAMP THE ROW IS DRAWN WITH — the one the FIGURE uses for the
    /// same quantity.**
    ///
    /// Here, three lines under the paragraph that already said what goes
    /// wrong without it, rather than in the view. For as long as both
    /// kinds existed the row's `label` and its tooltip switched on this
    /// enum and its COLOUR did not: `TrackRow` named `Ramps.bFactor`
    /// outright, so a predicted model drew its figure at the confident
    /// end of the pLDDT ramp and the band beneath it at the mobile end of
    /// the B-factor ramp. Both are 0–100 and nothing crashed; the window
    /// simply contradicted itself.
    ///
    /// A view that chooses its own ramp can drift from the molecule
    /// again. One that asks the quantity cannot.
    public var ramp: Ramp {
        switch self {
        case .bFactor: Ramps.bFactor
        case .pLDDT:   Ramps.pLDDT
        }
    }
}

public enum RibbonTrack: String, Sendable, Equatable, CaseIterable {
    /// **THE AUTHOR-NUMBERING RULER**, first so it reads as the axis of the
    /// rows beneath it.
    ///
    /// Its own track rather than numbers drawn inside the sequence row,
    /// which is where they went first: at 14 pt a row holds a letter OR a
    /// number, and drawing both put "40" across the top of a tyrosine.
    case ruler
    /// **WHAT THE STRUCTURE SAYS ABOUT ITSELF**, computed on load:
    /// disulphides, metal sites, ligand contacts, sequence motifs,
    /// modified residues and unmodelled gaps.
    ///
    /// Shape-coded, not colour-coded — S, M, L, *, +, / — so a
    /// colour-blind reader loses nothing, which is the same rule the
    /// selection highlight follows.
    case sites
    case sequence
    case secondary
    case domains
    case motifs
    case conservation
    /// **WAS `observed`, A BOOLEAN THAT ALREADY HAD A HOME.**
    ///
    /// Marc: "Give the coverage band some useful information using text or
    /// colors, if nothing available, remove it." A whole track said only
    /// "these residues have coordinates" — which the sequence row says
    /// better, by dimming the letter of one that does not.
    ///
    /// It now carries the residue's mean B-FACTOR, or its pLDDT where the
    /// file is a predicted model. That is the number a reader of a figure
    /// actually wants from a per-residue band: which parts are ordered, and
    /// how much of the model to believe.
    case confidence
    case variants
    /// **Layer ④ — what the user asserted themselves.**
    ///
    /// `ANNOTATION.md` §2: "A structural biologist's most valuable
    /// annotations are the ones they worked out themselves, and no existing
    /// tool gives them anywhere to live except a lab-book photo." The verb
    /// existed, the model existed, and there was no lane to draw them in, so
    /// `annotate the catalytic triad as the nucleophile elbow` was invisible
    /// everywhere in the app.
    ///
    /// Intrinsic, because it needs no outside source: the assertion is in
    /// the script.
    case asserted

    /// Whether this track can be built from the coordinates alone
    /// (`ANNOTATION.md` §1 layer ①) or needs an outside source.
    public var isIntrinsic: Bool {
        switch self {
        case .ruler, .sequence, .secondary, .sites, .confidence, .asserted: true
        case .domains, .motifs, .conservation, .variants: false
        }
    }

    /// **WHAT THE ROW HOLDS, FOR A READER WHO DOES NOT ALREADY KNOW.**
    ///
    /// Marc, 2026-11-25: *"add hoverover/tooltips to ruler, sites,
    /// sequence, secondary, B-factor"*. Six rows of coloured band, labelled
    /// with the jargon — `sites`, `secondary`, `confidence` — and nothing
    /// anywhere saying what any of them is. The glyph codes are the worst
    /// of it: `S M L * + /` is unreadable without a key, and the key was in
    /// a source comment.
    ///
    /// Here rather than in the view because the view is at the
    /// type-checker's limit and because `DerivedAnnotations` owns the glyph
    /// alphabet — a second copy of it in a tooltip would drift from the one
    /// that draws.
    ///
    /// `confidence` takes the kind, because B-factor and pLDDT run opposite
    /// ways and one sentence for both would invert one of them. That is the
    /// sentence `goodEnd` used to put permanently under the row.
    public func tooltip(confidence: ConfidenceKind = .bFactor) -> String {
        switch self {
        case .ruler:
            return "Author numbering — the residue numbers a paper cites "
                 + "and the ones `residue 170 of chain E` means. Click or "
                 + "drag any row to select."
        case .sites:
            return "What the structure says about itself, computed on load. "
                 + "S disulphide · M metal site · L ligand contact · "
                 + "* sequence motif · + modified residue · / chain break. "
                 + "Shapes rather than colours, so nothing is lost to "
                 + "colour blindness."
        case .sequence:
            return "One letter per residue, in the author's numbering. A "
                 + "dimmed letter is a residue the file names and does not "
                 + "place — present in the construct, absent from the "
                 + "coordinates."
        case .secondary:
            return "Secondary structure from DSSP, computed from the "
                 + "coordinates rather than read from the file's own "
                 + "HELIX and SHEET records."
        case .confidence:
            switch confidence {
            case .bFactor:
                return "Mean B-factor per residue. LOW IS ORDERED: a small "
                     + "B is an atom the density placed confidently, a "
                     + "large one is a loop that moves or was modelled "
                     + "loosely."
            case .pLDDT:
                return "pLDDT per residue, from a predicted model. HIGH IS "
                     + "CONFIDENT: above 90 is reliable to the side chain, "
                     + "below 50 should not be read as a structure at all."
            }
        case .asserted:
            return "Your own annotations — whatever `annotate … as …` has "
                 + "claimed in this script. They travel in the script, so "
                 + "they survive export and reload."
        case .domains:
            return "Domain boundaries, when a Pfam or SIFTS mapping is "
                 + "loaded."
        case .motifs:
            return "Sequence motifs, when a motif resolver is configured."
        case .conservation:
            return "Per-residue conservation, when an alignment is loaded."
        case .variants:
            return "Known variants, when a variant source is loaded."
        }
    }

    /// What a track needs when it is not intrinsic. Shown to the user instead
    /// of an empty lane, so "nothing here" and "not loaded" are distinguishable
    /// — which §10's "never silently pick" principle demands of absence too.
    public var requires: String? {
        switch self {
        case .domains: "a Pfam or SIFTS domain mapping"
        case .motifs: "a motif resolver (ANNOTATION.md §3)"
        case .conservation: "an alignment or a ConSurf run"
        case .variants: "a variant source"
        case .ruler, .sequence, .secondary, .sites, .confidence, .asserted: nil
        }
    }
}

/// One residue column in the ribbon. The ribbon is indexed by SEQUENCE
/// position, not by array index, because unobserved residues occupy a column
/// and have no coordinates — which the sequence row shows by dimming the
/// letter, since the `observed` track became `confidence`.
public struct RibbonColumn: Sendable, Equatable {
    /// Position along the ribbon, 0-based and contiguous.
    public let column: Int
    /// The residue this column stands for, if it exists in the model.
    public let residueIndex: Int?
    public let oneLetter: Character
    /// DSSP class, or nil where there is no structure to assign.
    public let secondary: Character?
    public let isObserved: Bool
    /// Author numbering, for a tooltip — the number a paper would quote.
    public let authorNumber: Int?
    /// Mean B-factor, or pLDDT for a predicted model.
    public let confidence: Float?
    /// The site marker for this residue, if the structure has one here.
    /// A single character so the row stays one line at any zoom.
    public let site: Character?
    /// What the marker IS, and the criterion that found it — "SG–SG
    /// 2.03 Å ≤ 2.5 Å". Shown in the margin when the marker is clicked,
    /// so the claim arrives with its basis rather than on its own.
    public let siteLabel: String?

    /// **WHICH MOTIF THIS RESIDUE IS IN**, where a database said so.
    ///
    /// Marc, 2026-12-04 asked for a Motifs button on the ruler. The row
    /// needs the same assignment the figure is coloured by, and the
    /// ribbon is where the row's other per-residue facts already live —
    /// the one-letter code, the secondary structure, the site. Nil for
    /// every structure KLIFS and GPCRdb have no opinion about, which is
    /// most of them.
    public var motif: String? = nil

    /// The colour that motif takes on the figure, carried beside the name
    /// so the row does not have to be handed a table of its own. It comes
    /// from `ColourScheme.motifColours`, which the figure and the legend
    /// also read.
    public var motifColour: Colour? = nil

    /// **WHICH DOMAIN THIS RESIDUE IS IN**, where Pfam said so.
    ///
    /// Marc, 2026-12-11, asked for a Domains button to the left of
    /// Motifs. It sits beside `motif` rather than replacing it because
    /// the two answer different questions about the same residue — a DFG
    /// is inside a protein kinase domain — and a reader switching between
    /// the two buttons is comparing them.
    public var domain: String? = nil

    /// The colour that domain takes on the figure, carried beside the
    /// name for the reason `motifColour` is: the row does not have to be
    /// handed a table of its own, and cannot hold a different one.
    public var domainColour: Colour? = nil
    /// The second level, when one applies. Always inside `domain`.
    public var subdomain: String? = nil


    /// **WHAT TO SAY WHEN THE POINTER IS ON THIS COLUMN.**
    ///
    /// Marc's fifth ruling of 2026-11-25: pointing beats the selection, so
    /// this is what the one line shows while a pointer is over the row. Here
    /// rather than in the view because the viewport's pointer will want the
    /// same sentence for the same residue, and two of them would drift.
    ///
    /// A site wins the label when there is one: `disulphide 6–127` is more
    /// use than `CYS 6`, and the residue number is in it either way.
    public func pointed(inChain chain: String) -> (label: String,
                                                   evidence: String?) {
        let number = authorNumber.map(String.init) ?? "?"
        let residue = "\(oneLetter)\(number) of chain \(chain)"
        if let siteLabel { return (siteLabel, residue) }
        var parts: [String] = []
        if !isObserved { parts.append("not modelled") }
        switch secondary {
        case "H": parts.append("helix")
        case "E": parts.append("strand")
        default: break
        }
        if let c = confidence { parts.append(String(format: "%.0f", c)) }
        return (residue, parts.isEmpty ? nil
                : parts.joined(separator: " · "))
    }
    /// **WHAT A CLICK ON THE MARKER SELECTS**: the whole annotation, as a
    /// sentence. Clicking one cysteine of a disulphide selects both,
    /// because the annotation is the pair — selecting half of it would be
    /// answering a different question.
    public let siteSelection: String?
    /// **What the user called this residue**, if they asserted anything about
    /// it — `ANNOTATION.md` layer ④. Nil where they did not.
    ///
    /// The text rather than a flag, because the lane shows the NAME: "the
    /// nucleophile elbow" is the annotation, and a coloured block that does
    /// not say what it is would be a worse answer than no lane.
    public let assertedAs: String?

    public init(column: Int, residueIndex: Int?, oneLetter: Character,
                secondary: Character?, isObserved: Bool, authorNumber: Int?,
                confidence: Float? = nil, site: Character? = nil,
                siteLabel: String? = nil, siteSelection: String? = nil,
                assertedAs: String? = nil) {
        self.column = column
        self.residueIndex = residueIndex
        self.oneLetter = oneLetter
        self.secondary = secondary
        self.isObserved = isObserved
        self.authorNumber = authorNumber
        self.confidence = confidence
        self.site = site
        self.siteLabel = siteLabel
        self.siteSelection = siteSelection
        self.assertedAs = assertedAs
    }
}

/// A span of ribbon, which is what every gesture produces.
public struct RibbonSpan: Sendable, Equatable {
    public let from: Int
    public let to: Int

    public init(from: Int, to: Int) {
        // Normalised, because a drag runs in either direction and a span that
        // can be backwards means every consumer has to remember to sort it.
        self.from = min(from, to)
        self.to = max(from, to)
    }

    public var columns: ClosedRange<Int> { from...to }
    public var count: Int { to - from + 1 }
}

public struct AnnotationRibbon: Sendable {
    public var columns: [RibbonColumn]

    /// **THE SAME RIBBON WITH ITS MOTIFS FILLED IN.**
    ///
    /// The ribbon is built from the sequence; the motif assignment comes
    /// from KLIFS or GPCRdb a second or two later, over the network. So
    /// it arrives afterwards rather than being a parameter, and this is
    /// where it lands — keyed by residue index, which is what
    /// `Structure.motifs` is keyed by and what a column already carries.
    public func withMotifs(_ map: [Int: String],
                           colours: [String: Colour]) -> AnnotationRibbon {
        var copy = self
        copy.columns = columns.map { column in
            var c = column
            let name = column.residueIndex.flatMap { map[$0] }
            c.motif = name
            c.motifColour = name.flatMap { colours[$0] }
            return c
        }
        return copy
    }
    /// **THE SAME RIBBON WITH ITS DOMAINS FILLED IN.**
    ///
    /// Pfam arrives over the network after the ribbon is built, exactly as
    /// the motifs do, so it lands the same way and by the same key. See
    /// `withMotifs` — this is its sibling and not its replacement: a
    /// residue has a domain and a motif, and the ruler's two buttons ask
    /// about one each.
    /// **THE SEQUENCE ROW TAKES THE SHADE, NOT JUST THE HUE.**
    ///
    /// The sub-level is optional and defaults to absent, so every existing
    /// caller keeps the plain domain colouring. When it is supplied the
    /// column keeps BOTH names — the parent for anything that wants to say
    /// what domain this is, the sub-label for the drill-down — and the
    /// colour is the sub-shade, falling back to the domain's own base when
    /// a residue is in a domain that this sub-level does not subdivide.
    public func withDomains(_ map: [Int: String],
                            colours: [String: Colour],
                            subdomains: [Int: String] = [:],
                            subColours: [String: Colour] = [:])
    -> AnnotationRibbon {
        var copy = self
        copy.columns = columns.map { column in
            var c = column
            let name = column.residueIndex.flatMap { map[$0] }
            let sub = column.residueIndex.flatMap { subdomains[$0] }
            c.domain = name
            c.subdomain = sub
            c.domainColour = sub.flatMap { subColours[$0] }
                ?? name.flatMap { colours[$0] }
            return c
        }
        return copy
    }

    /// Which tracks have data, and which are declared missing.
    public let availableTracks: Set<RibbonTrack>
    /// Which quantity the confidence row carries, so the row names it and
    /// says which end is the good end. B-factor and pLDDT run opposite
    /// ways, so one label for both would invert one of them.
    public var confidenceKind: ConfidenceKind = .bFactor

    public var columnCount: Int { columns.count }

    public init(columns: [RibbonColumn],
                availableTracks: Set<RibbonTrack> = [.ruler, .sequence,
                                                     .secondary, .confidence]) {
        self.columns = columns
        self.availableTracks = availableTracks
    }

    /// Builds the ribbon for one chain.
    ///
    /// One chain, not the whole structure: §9's figure is a single sequence
    /// with tracks under it, and concatenating chains would make a drag across
    /// a boundary select residues in two different proteins.
    /// `asserted` maps a residue index to what the user called it, so layer
    /// ④ gets a lane. Empty by default, and an empty map means the track is
    /// not offered at all rather than offered blank — §9's own rule, since
    /// "a track that renders empty is indistinguishable from a track with
    /// nothing to show".
    public static func build(_ s: ChainSequence,
                             asserted: [Int: String] = [:],
                             confidenceKind: ConfidenceKind = .bFactor)
        -> AnnotationRibbon {
        var columns: [RibbonColumn] = []
        for (i, r) in s.residues.enumerated() {
            columns.append(RibbonColumn(
                column: i,
                residueIndex: r.residueIndex,
                oneLetter: r.oneLetter,
                secondary: r.secondary,
                isObserved: r.isObserved,
                authorNumber: r.authorNumber,
                confidence: r.confidence,
                site: r.site,
                siteLabel: r.siteLabel,
                siteSelection: r.siteSelection,
                assertedAs: r.residueIndex.flatMap { asserted[$0] }))
        }
        // `.ruler` first: the author numbering is the axis the rows below
        // it are read against, and §9.1 makes the author number the frame
        // everything else cites.
        var tracks: Set<RibbonTrack> = [.ruler, .sequence, .secondary,
                                        .sites, .confidence]
        if columns.contains(where: { $0.assertedAs != nil }) {
            tracks.insert(.asserted)
        }
        var r = AnnotationRibbon(columns: columns, availableTracks: tracks)
        r.confidenceKind = confidenceKind
        return r
    }

    // MARK: the one mapping all three gestures share

    /// Residues a ribbon span refers to.
    ///
    /// Unobserved columns contribute NOTHING, because they have no atoms — and
    /// silently including them would produce a selection whose count does not
    /// match what the user dragged over. The count is reported separately so
    /// the interface can say "12 residues, 3 unobserved" rather than quietly
    /// losing three.
    public func residues(in span: RibbonSpan) -> (indices: [Int],
                                                  unobserved: Int) {
        var indices: [Int] = []
        var unobserved = 0
        for c in span.columns where c >= 0 && c < columns.count {
            if let i = columns[c].residueIndex, columns[c].isObserved {
                indices.append(i)
            } else {
                unobserved += 1
            }
        }
        return (indices, unobserved)
    }

    /// The span a set of residues occupies — THE OTHER DIRECTION.
    ///
    /// §9 says "linked bidirectionally", and a ribbon that highlights 3D on
    /// hover but does not light up when the 3D selection changes is a one-way
    /// control whose asymmetry the user finds by accident. Returning the
    /// columns rather than a single span is deliberate: a 3D selection is
    /// frequently discontiguous, and collapsing it to a bounding span would
    /// highlight residues that are not selected.
    public func columns(forResidues indices: Set<Int>) -> [Int] {
        columns.compactMap { c in
            if let i = c.residueIndex, indices.contains(i) { return c.column }
            return nil
        }
    }

    /// The canonical statement a gesture compiles to.
    ///
    /// `INTERFACE.md` §1's invariant again: a gesture that changed the scene
    /// without writing a script line would be invisible state. A drag across
    /// the ribbon is exactly as auditable as typing the range.
    /// **A CLICK ON A SITE SELECTS THE WHOLE ANNOTATION.**
    ///
    /// Clicking one cysteine of a disulphide selects both, and clicking one
    /// contact residue of a ligand site selects the site. The annotation is
    /// the thing the marker stands for; selecting a part of it would answer
    /// a different question from the one the click asked.
    ///
    /// Nil when the column carries no marker, which is most of them — the
    /// caller then falls back to the ordinary span selection.
    public func siteStatement(atColumn c: Int) -> String? {
        guard c >= 0, c < columns.count,
              let phrase = columns[c].siteSelection else { return nil }
        return "select \(phrase)"
    }

    public func statement(for span: RibbonSpan, chain: String) -> String? {
        let (indices, _) = residues(in: span)
        guard !indices.isEmpty else { return nil }
        let numbers = span.columns.compactMap { c -> Int? in
            guard c >= 0, c < columns.count, columns[c].isObserved else {
                return nil
            }
            return columns[c].authorNumber
        }
        guard let lo = numbers.min(), let hi = numbers.max() else { return nil }
        return lo == hi
            ? "select residue \(lo) in chain \(chain)"
            : "select residues from \(lo) to \(hi) in chain \(chain)"
    }
}

/// One chain's worth of ribbon input, so `build` does not depend on the whole
/// data layer and can be tested from values.
public struct ChainSequence: Sendable {
    public struct Entry: Sendable {
        public let residueIndex: Int?
        public let oneLetter: Character
        public let secondary: Character?
        public let isObserved: Bool
        public let authorNumber: Int?
        /// **THE MEAN B-FACTOR OF THE RESIDUE'S ATOMS**, or its pLDDT where
        /// the file is a predicted model. Nil where there are no
        /// coordinates. Replaces the old "observed" row, which spent a
        /// whole track on a boolean the sequence row already shows by
        /// dimming the letter.
        public let confidence: Float?
        /// The site marker for this residue, and what it is.
        public let site: Character?
        public let siteLabel: String?

    /// **WHAT TO SAY WHEN THE POINTER IS ON THIS COLUMN.**
    ///
    /// Marc's fifth ruling of 2026-11-25: pointing beats the selection, so
    /// this is what the one line shows while a pointer is over the row. Here
    /// rather than in the view because the viewport's pointer will want the
    /// same sentence for the same residue, and two of them would drift.
    ///
    /// A site wins the label when there is one: `disulphide 6–127` is more
    /// use than `CYS 6`, and the residue number is in it either way.
    public func pointed(inChain chain: String) -> (label: String,
                                                   evidence: String?) {
        let number = authorNumber.map(String.init) ?? "?"
        let residue = "\(oneLetter)\(number) of chain \(chain)"
        if let siteLabel { return (siteLabel, residue) }
        var parts: [String] = []
        if !isObserved { parts.append("not modelled") }
        switch secondary {
        case "H": parts.append("helix")
        case "E": parts.append("strand")
        default: break
        }
        if let c = confidence { parts.append(String(format: "%.0f", c)) }
        return (residue, parts.isEmpty ? nil
                : parts.joined(separator: " · "))
    }
        public let siteSelection: String?

        public init(residueIndex: Int?, oneLetter: Character,
                    secondary: Character? = nil, isObserved: Bool,
                    authorNumber: Int?, confidence: Float? = nil,
                    site: Character? = nil, siteLabel: String? = nil,
                    siteSelection: String? = nil) {
            self.residueIndex = residueIndex
            self.oneLetter = oneLetter
            self.secondary = secondary
            self.isObserved = isObserved
            self.authorNumber = authorNumber
            self.confidence = confidence
            self.site = site
            self.siteLabel = siteLabel
            self.siteSelection = siteSelection
        }
    }
    public let chain: String
    public let residues: [Entry]

    public init(chain: String, residues: [Entry]) {
        self.chain = chain
        self.residues = residues
    }
}

/// The three gestures §9's acceptance criterion names. They differ only in
/// what they do with the span, which is why they are one enum rather than
/// three code paths.
public enum RibbonGesture: Sendable, Equatable {
    /// Highlight in 3D, change nothing.
    case hover(RibbonSpan)
    /// Select, and the row it was aimed at.
    ///
    /// **THE TRACK IS PART OF THE GESTURE**, because one of the rows means
    /// something different from the others. A click on the SITES row is a
    /// click on an annotation and selects what that annotation stands for —
    /// one cysteine of a disulphide selects both, because the annotation is
    /// the pair. A click on the sequence, the ruler or the B-factor band is
    /// a click on a RESIDUE and must select that residue.
    ///
    /// Without the track, the sites rule applied to every row: clicking
    /// residue 50 in the RULER of a structure where 50 is half a disulphide
    /// selected 50 and 81, and clicking a ligand-contact residue selected
    /// the whole site. Marc, twice: *"clicking on a residue in the ruler is
    /// off register"*. It was not a geometry error the second time; the
    /// geometry was repaired and the symptom stayed, because the click was
    /// landing on the right column and being widened afterwards.
    case click(Int, RibbonTrack)
    /// Select a range.
    case drag(RibbonSpan)

    /// **A VERB AIMED AT A SPAN FROM THE ROW'S OWN MENU — 2026-12-25.**
    ///
    /// Marc: *"Add more right click or hoverover functionality to the
    /// ruler sequence, so we have pallete, show/hide, center and select
    /// like we have on the legend rows."*
    ///
    /// The verb travels, not the sentence. The row knows which COLUMNS
    /// the pointer is over and nothing else: turning columns into
    /// `residue 50 of chain A` needs the structure, and the handler that
    /// owns the structure already does it for clicks and drags. A menu
    /// that wrote its own phrases would be a second place where a span
    /// becomes English, and the two would drift -- which is the defect
    /// this project keeps producing.
    case command(RibbonSpan, RibbonCommand)

    public var span: RibbonSpan {
        switch self {
        case .hover(let s), .drag(let s): s
        case .click(let c, _): RibbonSpan(from: c, to: c)
        case .command(let s, _): s
        }
    }

    /// Whether this gesture changes scene state. Hover does not, and that
    /// distinction has to be explicit: a hover that wrote a script line would
    /// fill the script with noise as the pointer moved.
    public var mutatesState: Bool {
        switch self {
        case .hover: false
        // A menu verb is a deliberate act and always writes a sentence.
        case .click, .drag, .command: true
        }
    }
}

/// **WHAT THE RULER'S CONTEXT MENU CAN ASK FOR.**
///
/// The same four verbs the legend rows carry, so a reader who learns the
/// key already knows the ruler. `colour` names a PALETTE NAME rather than
/// a colour value for the reason the legend's menu does: GAWP's sentences
/// take names, and a hex code in a script defeats a language whose point
/// is that it reads as English.
public enum RibbonCommand: Sendable, Equatable {
    case select
    case colour(String)
    case hide
    case show
    case look

    /// **THE SENTENCE THIS VERB WRITES, FOR AN ALREADY-BUILT PHRASE.**
    ///
    /// Here rather than in the view for two reasons. A test can call it,
    /// which the first version of `RulerMenuTests` could not -- it
    /// RETYPED the five sentences and so proved only that the strings I
    /// typed twice parse, the exact shape of test this project has been
    /// burned by. And `ReachabilityTests` caught that nothing outside
    /// this module ever named `RibbonCommand`: every use was an inferred
    /// `.hide`, so the type could have been deleted and the build would
    /// have stood. A type is not a feature.
    ///
    /// `select` returns nil on purpose: selecting from the ruler goes
    /// through the click-and-drag path, which also opens the residues in
    /// the margin and frames them. A bare `select` sentence here would be
    /// a second, quieter kind of selecting.
    public func sentence(for phrase: String) -> String? {
        switch self {
        case .select:           nil
        case .colour(let name): "colour \(phrase) in \(name)"
        case .hide:             "hide \(phrase)"
        case .show:             "show \(phrase)"
        case .look:             "look at \(phrase)"
        }
    }
}
