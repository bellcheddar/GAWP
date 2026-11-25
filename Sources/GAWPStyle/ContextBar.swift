// ContextBar.swift — what the bar under the title bar offers, right now.
//
// Marc chose interface concept C on 2026-11-22: "a slim bar under the title
// bar whose contents change with the active tool and selection". His words
// for the problem were "the GUI is a mess, screen overlays overlapping" and
// "more intuitive and context sensitive menus at the top".
//
// TWO RULES SHAPE EVERY ITEM HERE.
//
// §1: no state change without a script line. So a control does not "set the
// style" — it WRITES A STATEMENT, and the line it writes is the line the user
// could have typed. That is also what makes a menu legitimate in this app at
// all: the click is a way of typing, not a way around typing.
//
// §7.3 tell 1: "toolbars of 16px icons stacked three rows deep". A context
// bar is one row that changes, which is the opposite of that tell, and it
// stays one row only if the model refuses to grow. Hence a hard cap below,
// asserted by a test rather than left to judgement.
//
// The model is here and not in the view because `GAWPApp` is an executable
// target no test bundle can import — the defect this entire v1.2 audit is
// about, and the reason three other rules moved out of the view this week.
import Foundation
import GAWPData

public enum ContextBar {

    /// One menu: a label and the statements its options write.
    public struct Menu: Sendable, Equatable {
        public struct Option: Sendable, Equatable {
            public let label: String
            /// The statement this option writes, verbatim.
            public let statement: String
            public init(label: String, statement: String) {
                self.label = label
                self.statement = statement
            }
        }
        public let label: String
        public let options: [Option]
        public init(label: String, options: [Option]) {
            self.label = label
            self.options = options
        }
    }

    public struct Model: Sendable, Equatable {
        /// What the bar is about: the selection if there is one, otherwise
        /// the structure. Nil when nothing is loaded.
        public let subject: String?
        /// A short count beside it, or nil.
        public let detail: String?
        /// A note from the active tool — a half-finished measurement, say.
        public let note: String?
        /// **Where the figure came from**, which §9's model honesty requires
        /// be visible: the method, the extent, and anything unobserved.
        ///
        /// It lives in the bar because it used to be a floating overlay in
        /// the top-right corner, naming the structure a SECOND time while a
        /// badge in the top-left named it a third. Seen in a chrome render on
        /// 2026-11-22, which is what "the GUI is a mess, screen overlays
        /// overlapping" looks like when you finally take a picture of it.
        public let provenance: String?
        public let menus: [Menu]

        public var isEmpty: Bool {
            subject == nil && note == nil && provenance == nil && menus.isEmpty
        }
    }

    /// §2 keeps the rail to eight icons because "a rail that accepts a ninth
    /// item has already started down that road". The same argument applies
    /// here, so the bar carries at most this many menus.
    public static let maximumMenus = 3

    /// The styles offered in the bar: the ones a figure actually starts from.
    ///
    /// NOT all fourteen. The full set is in the language and in ⌘K; a menu
    /// listing fourteen items is a menu nobody reads, and §7.3's first tell
    /// is precisely the interface that offers everything at once.
    public static let offeredStyles = ["cartoon", "sticks", "spheres",
                                       "surface", "ribbon", "trace"]

    /// The colourings offered. Same argument: the common ones, not the
    /// eleven properties `colour by` accepts.
    public static let offeredColourings = ["chain", "element",
                                           "secondary structure", "rainbow",
                                           "B-factor"]

    /// **Contour levels, in sigma.**
    ///
    /// `show the map at 1.5 sigma` has parsed and worked since Phase 4 and
    /// there was no way to change the level without retyping the line.
    /// Nobody works with density that way: you turn the level up and down
    /// while looking at it, which is the one interaction a density viewer
    /// must have.
    ///
    /// 1.0 is noise on most maps and 3.0 is where a difference peak has to
    /// be taken seriously, so the set spans the range anyone actually uses
    /// rather than offering a continuum nobody reads.
    public static let offeredContours: [Double] = [1.0, 1.5, 2.0, 2.5, 3.0]

    /// Builds the bar.
    ///
    /// - `structure`: what is loaded, or nil.
    /// - `polymerSubject`: the noun this structure's figure is about — "the
    ///   protein" or "the nucleic acid". Passing the wrong one produces
    ///   statements that select nothing, which is the defect `Defaults`
    ///   already records for the Drew-Dickerson duplex.
    /// - `selection`: the phrase the user selected, if any.
    /// - `selectionDetail`: "76 residues", say.
    /// - `pendingMeasurement`: the first pick of a two-pick measurement.
    public static func model(structure: String?,
                             polymerSubject: String,
                             selection: String?,
                             selectionDetail: String?,
                             pendingMeasurement: String?,
                             provenance: String? = nil,
                             /// True once a density map is open, which is
                             /// when a contour control means anything.
                             hasMap: Bool = false) -> Model {
        guard let structure else {
            // NOTHING LOADED IS NOT AN EMPTY BAR WITH MENUS IN IT. Offering
            // "show as cartoon" with no structure writes a statement that
            // selects nothing and reports success.
            return Model(subject: nil, detail: nil, note: nil,
                         provenance: nil, menus: [])
        }
        // The statements apply to the SELECTION when there is one, which is
        // the whole point of a context bar: the same menu means "the protein"
        // or "residues 10 to 20 of chain A" depending on what you picked.
        let target = selection ?? polymerSubject
        // **"SHOW AS" AND "COLOUR BY" ARE NOT HERE ANY MORE.**
        //
        // They sat at the far right of the bar — the longest pointer trip
        // from the molecule — and nothing on screen said what they would
        // act on. Fable's fourth finding: "a verb with an invisible noun is
        // the opposite of the product's promise."
        //
        // Both verbs now have two homes that put them beside their object:
        // the Show and Colour MENUS in the menu bar, and the viewport's
        // CONTEXT MENU, whose titles name the subject ("Show residues 20 to
        // 40 of chain E As"). Keeping a third copy at the far right would
        // be the duplication §2 already removed from the structure badge.
        //
        // `Contour` stays: it appears only with a map, it has no menu-bar
        // home, and a sigma is a value you scrub rather than a verb.
        var menus: [Menu] = []
        // THE CONTOUR CONTROL APPEARS WITH THE MAP AND NOT BEFORE. A sigma
        // menu with no density behind it writes a statement about a map that
        // is not there, which `show the map` already did for the rail's tool
        // for an entire release.
        if hasMap {
            menus.append(Menu(label: "Contour", options: offeredContours.map {
                Menu.Option(label: String(format: "%.1f σ", $0),
                            statement: String(format: "show the map at %.1f sigma", $0))
            }))
        }
        return Model(subject: selection ?? structure,
                     detail: selectionDetail,
                     note: pendingMeasurement.map { "measuring from \($0)" },
                     // SHOWN ONLY WHEN THE BAR IS ABOUT THE STRUCTURE. With
                     // a selection the bar is about the selection, and the
                     // method of the whole file beside it is noise.
                     provenance: selection == nil ? provenance : nil,
                     menus: Array(menus.prefix(maximumMenus)))
    }
}

public extension ContextBar {
    /// **Where the figure came from, in one line.**
    ///
    /// §9's model honesty asks that the method and the extent be visible.
    ///
    /// AUTHOR CHAINS, AND WATERS COUNTED SEPARATELY. The first version of
    /// this used the label-chain count and the raw residue count, and a
    /// chrome render of 1UBQ read "2 chains · 134 residues". 1UBQ is
    /// ubiquitin: ONE protein chain of 76 residues, plus 58 waters the file
    /// carries as a second label chain under the same author chain. Both
    /// numbers were true of the file and both were wrong about the molecule.
    ///
    /// It is in `GAWPStyle` because arithmetic a reader will believe needs a
    /// test, and `GAWPApp` is an executable target no test bundle can import.
    /// **AND THE LENS, WHEN ONE IS ON.**
    ///
    /// `simulating deuteranopia — not the figure` used to be drawn by
    /// `ProvenanceOverlay`, a view NOTHING EVER COMPOSED. A test asserted
    /// the sentence was in the source and it was — inside dead code. So the
    /// one caveat that says "the picture you are judging is not the figure"
    /// had been unprintable for as long as the overlay has been unreachable,
    /// and the test guarding it could not fail.
    ///
    /// Found by deleting the dead view and watching that test go red, which
    /// is the only thing that could have found it: every other route reads
    /// the source, and the source was right.
    ///
    /// Here because this is the surface that already carries the caveats of
    /// the same family — `not modelled`, the predicted-model note — and
    /// because a lens left on is exactly the thing that goes unsaid until
    /// a figure has been tuned against a picture nobody else will see.
    static func provenance(_ s: Structure,
                           simulating lens: String? = nil) -> String {
        var parts = [s.method.displayLabel]
        let chains = Set(s.chains.map(\.authAsymID)).count
        parts.append(chains == 1 ? "1 chain" : "\(chains) chains")
        let waters = s.residues.lazy
            .filter { ["HOH", "DOD", "WAT"].contains($0.compID) }.count
        parts.append("\(s.residueCount - waters) residues")
        if waters > 0 { parts.append("\(waters) waters") }
        parts.append("\(s.atomCount) atoms")
        let unobserved = s.residues.filter { !$0.isObserved }.count
        // **"NOT MODELLED"** — Marc's ruling, 2026-11-24. One term for one
        // concept: this said "unobserved", the margin said "honesty",
        // the renderer said "ghosted" and the gap annotations said "not
        // modelled", for the same residues.
        if unobserved > 0 {
            parts.append("\(unobserved) not modelled")
        }
        // LAST, because it is about the PICTURE and everything before it is
        // about the molecule, and because a reader scanning for the lens
        // should find it in the same place every time.
        if let lens {
            parts.append("simulating \(lens) — not the figure")
        }
        return parts.joined(separator: " · ")
    }
}


public extension ContextBar {

    /// **What the floating inspector may still say once the bar has spoken.**
    ///
    /// Concept C put a context bar under the title bar carrying the subject
    /// and its size. The floating inspector in the top-right corner went on
    /// saying the same thing: a chrome render of a selected patch read
    /// `residues from 44 to 50 of chain A · 54 atoms` in the bar and
    /// `7 residues / 54 atoms` in the corner, 1,900 pixels apart, with the
    /// atom count in both.
    ///
    /// That is "screen overlays overlapping" in its purest form — not two
    /// panels fighting for a position, but two panels saying one fact twice.
    /// The bar is the one the user chose, so the bar wins and the corner
    /// keeps only what the bar does NOT carry.
    ///
    /// Returns nil when the inspector should not appear at all.
    static func inspectorDetail(subject: String?, detail: String?,
                                barSubject: String?,
                                barDetail: String?) -> (subject: String,
                                                        detail: String?)? {
        guard let subject, !subject.isEmpty else { return nil }
        // Same subject AND same detail: the bar has said all of it.
        let sameSubject = barSubject == subject
        let sameDetail = detail != nil && barDetail == detail
        if sameSubject && (detail == nil || sameDetail) { return nil }
        // The detail alone duplicates: keep the subject, drop the repeat.
        // `7 residues` beside the bar's phrase is genuinely more than the
        // bar carries, because the bar names the SELECTION and this counts
        // what it resolved to.
        return (subject, sameDetail ? nil : detail)
    }
}
