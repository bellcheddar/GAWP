// Cartoon options that are not the style word itself (`STYLE.md` §3).
//
// **THREE DECORATIONS WERE PARSED AND NONE OF THEM REACHED THE MESH.**
// `with flat sheets` and `without arrows` are both in §3's own list, both had
// a `Decoration` case, both were mapped in `Scene.decorations` — and nothing
// anywhere read either one. `RibbonMesh.build` took `arrows: Bool = true` and
// every one of its five call sites used the default. The decoration was a word
// the parser accepted and the renderer could not hear.
//
// That is the session's commonest defect in its purest form, so the fix is
// not another parameter beside `arrows:`. It is ONE value carried from the
// script to the mesh, so that a new cartoon option cannot be half-wired: it
// either travels in here or it does not exist.

import Foundation

/// How a nucleotide base is drawn, matching the option the other three
/// packages offer under their own names.
///
/// See `Decoration.filledBases` for the table of equivalents. The cases are
/// ordered as a reader would rank them by how much they claim: a filled ring
/// is the base's real outline, a block is a stand-in for it, a rung says only
/// that a base is attached here, and `hidden` says nothing at all.
public enum BaseStyle: String, Sendable, Equatable, CaseIterable {
    /// The ring's own atoms, filled, with the sugar ring filled too —
    /// PyMOL `cartoon_ring_mode 3` with the default `cartoon_ring_finder 1`,
    /// and ChimeraX `nucleotides fill`, whose documentation says "filled
    /// rings (base and ribose)".
    case filled
    /// A rectangular slab in the base plane: ChimeraX `nucleotides slab
    /// shape box`, Mol*'s nucleotide block.
    case blocks
    /// One rung from the backbone to the glycosidic nitrogen and no fill:
    /// PyMOL `cartoon_ring_mode 0` with `cartoon_ladder_mode 1`.
    case ladder
    /// One rod per nucleotide, from the backbone to its own base, and
    /// none spanning a pair: ChimeraX `nucleotides stubs`. What `ladder`
    /// already draws for a base with no partner, drawn for every base.
    case stubs
    /// No bases. PyMOL's two zeroes, ChimeraX `nucleotides atoms`.
    case hidden

    /// How a figure's own report names this option.
    public var describing: String {
        switch self {
        case .filled: "as filled rings"
        case .blocks: "as blocks"
        case .ladder: "as rungs"
        case .stubs: "as stubs"
        case .hidden: "hidden"
        }
    }

    /// Whether this option fills a ring polygon at all.
    public var fillsRings: Bool { self == .filled || self == .blocks }

    /// The rung's radius in Å.
    ///
    /// **PyMOL overrides its own setting here and the override is the number
    /// that matters.** `cartoon_ladder_radius` defaults to 0.25, but
    /// `RepCartoon.cpp` sets `ladder_radius = ring_width * 3` when
    /// `ring_mode == 3`, and `ring_width` has already been halved to 0.0625 —
    /// so a filled-ring cartoon draws its rungs at 0.1875, the same radius as
    /// the ring's own rim cylinders. The rung and the rim being one thickness
    /// is why PyMOL's bases look attached rather than pinned on.
    public var rungRadius: Float {
        switch self {
        case .filled: 0.1875      // ring_width * 3, ring_width = 0.0625
        case .blocks, .ladder, .stubs: 0.25   // cartoon_ladder_radius
        case .hidden: 0
        }
    }

    /// Half the slab's thickness in Å.
    ///
    /// `filled` is PyMOL's `cartoon_ring_width` 0.125 after its own
    /// `ring_width *= 0.5F`. `blocks` is ChimeraX's `thickness` default of
    /// 0.5 Å, halved. A filled ring is thin because its rim cylinders give it
    /// the body; a block has no rim, so it carries its own depth.
    public var halfThickness: Float {
        switch self {
        case .filled: 0.0625
        case .blocks: 0.25
        case .ladder, .stubs, .hidden: 0
        }
    }
}

/// Everything a cartoon needs beyond its style word and its colours.
public struct RibbonOptions: Sendable, Equatable {
    /// Strand arrowheads. `STYLE.md` §3 lists `without arrows`, so this is
    /// not a setting GAWP invented — it is one the grammar could not say and
    /// the mesh could not hear.
    public var arrows: Bool = true

    public var bases: BaseStyle = .filled

    /// **`flatSheets` IS NOT HERE, and leaving it out is the point.**
    /// `with flat sheets` is in §3's list and sheets are already flattened —
    /// smoothed at 0.55, which is PyMOL's `cartoon_flat_sheets` being on by
    /// default — so the decoration asks for what it already gets. A field
    /// here would be read by nothing, which is the dead weight this file
    /// exists to delete, and §3 gives no `without flat sheets` to make it
    /// a real switch. It stays a word the executor can explain truthfully.
    public init(arrows: Bool = true, bases: BaseStyle = .filled) {
        self.arrows = arrows
        self.bases = bases
    }

    /// Reads the options out of a statement's decorations.
    ///
    /// The LAST base option wins, for the same reason the last polymer style
    /// in a script wins: a style sheet applied over a figure is meant to
    /// override it, not to be ambiguous with it.
    public init(decorations: [Decoration]) {
        self.init()
        apply(decorations)
    }

    /// The same options, said later and on their own: `show the nucleic
    /// acid with base blocks` after the statement that drew the cartoon.
    /// In the order said, so the last still wins.
    public mutating func apply(_ decorations: [Decoration]) {
        for d in decorations {
            switch d {
            case .withoutArrows: arrows = false
            case .filledBases: bases = .filled
            case .baseBlocks: bases = .blocks
            case .baseLadder: bases = .ladder
            case .baseStubs: bases = .stubs
            case .withoutBases: bases = .hidden
            default: break
            }
        }
    }

    /// The same, from the decoration WORDS the command layer keeps.
    ///
    /// Two representations of one fact, which is how `additives` drifted into
    /// stippling structural water — so this one defers to the other rather
    /// than matching on phrases a second time.
    public init(decorationWords: Set<String>) {
        self.init(decorations: decorationWords.compactMap {
            Decoration(decorationWord: $0)
        })
    }
}

extension Decoration {
    /// The decoration a `with …` / `without …` phrase names, matched by
    /// substring so that the article in `with a base ladder` and the hue in
    /// `with yellow carbons` do not each need their own spelling.
    ///
    /// Only the cartoon options are recognised here; the rest already have
    /// their own paths and adding them would be a second mapping to drift
    /// against `Scene.decorations`.
    public init?(decorationWord word: String) {
        let w = word.lowercased()
        // THE NEGATIVES FIRST. `without flat sheets` contains `flat sheets`,
        // so testing the positive first would read a negation as its own
        // opposite — the substring trap that has now cost four bugs in this
        // repository, most recently a legend that survived being overruled.
        if w.hasPrefix("without ") {
            if w.contains("arrows") { self = .withoutArrows }
            else if w.contains("base") { self = .withoutBases }
            else { return nil }
            return
        }
        if w.contains("filled base") || w.contains("ring fill") {
            self = .filledBases
        } else if w.contains("base block") || w.contains("base slab") {
            self = .baseBlocks
        } else if w.contains("base ladder") || w.contains("ladder rung") {
            self = .baseLadder
        } else if w.contains("base stub") {
            self = .baseStubs
        } else { return nil }
    }
}
