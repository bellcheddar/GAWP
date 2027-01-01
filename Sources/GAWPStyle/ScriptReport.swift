// ScriptReport.swift — what a statement DID, in a form both binaries emit.
//
// **EVERY ROUND OF THIS AUDIT HAS FOUND THE SAME SHAPE: the CLI works and the
// app does not.** `with shadows` drew nothing in the app. The lasso drew
// nothing. `align` never applied its transform. `compute` answered "Not
// understood" while the CLI printed the number. A failed measurement vanished
// in the app and was explained by the CLI. `load "x.cif" as the mutant` loaded
// nothing in the app and worked in the CLI.
//
// Each was found BY HAND, by running one script through both binaries and
// reading the two outputs side by side. That instrument has found more
// defects than anything else in the project and it has never been automated,
// because the two binaries describe themselves in different prose and a diff
// of prose is noise.
//
// So they describe themselves the SAME WAY here. One line per statement,
// naming only what is comparable:
//
//     applied   show the protein as cartoon            602
//     said      compute the solvent accessible surface
//     refused   colour the mutant by chain
//     silent    look at the ligand
//
// The classes are deliberately coarse. The CLI prints an SASA figure the app
// shows in a card, and insisting those match character for character would
// compare formatting rather than behaviour. What must match is WHETHER a
// statement did anything, whether it said anything, and how many atoms it
// touched -- the three facts every divergence found so far would have
// changed.
import Foundation
import GAWPGrammar

public enum ScriptReport {

    /// What became of one statement.
    public enum Outcome: String, Sendable, Equatable {
        /// Changed the scene.
        case applied
        /// **ENTERED THE SCRIPT WITHOUT TOUCHING ATOMS.**
        ///
        /// `applied` was carrying two meanings — *recorded in the script*
        /// and *changed the figure* — which coincide everywhere in GAWP
        /// except one place: a statement typed into an empty window reported
        /// `applied show the protein as cartoon` about a figure with no
        /// atoms in it. True of the script and false of the picture.
        ///
        /// Marc chose the third word on 2026-11-28 over keeping it or
        /// letting the atom count decide everywhere.
        ///
        /// **IT IS THE SAME CLASS AS `applied` FOR PARITY.** `Line.applied`
        /// below covers both, so what the two binaries are held to is
        /// unchanged; only what a reader is told is finer.
        case recorded
        /// Changed nothing, but reported something a user can read.
        case said
        /// Refused, with a reason.
        case refused
        /// Changed nothing and said nothing. The suspect class.
        case silent
    }

    public struct Line: Sendable, Equatable {
        public let outcome: Outcome
        public let statement: String
        /// Atoms the statement touched, when the binary can say.
        public let atoms: Int?

        public init(outcome: Outcome, statement: String, atoms: Int? = nil) {
            self.outcome = outcome
            self.statement = statement
            self.atoms = atoms
        }

        /// Whether the statement reached the scene. The one axis both
        /// binaries can report, and so the only one compared.
        /// **THE TAG COLUMN'S WIDTH, in ONE place.**
        ///
        /// Nine, because `recorded` is eight: at 8 the new word filled the
        /// column exactly and printed `recordedshow the protein as cartoon`
        /// with no space at all — a fixed-width column that stops separating
        /// anything the moment a word reaches its width.
        ///
        /// **AND `parse` BELOW MUST USE THE SAME NUMBER.** It hardcoded 8
        /// while this moved to 9, so every parsed line kept a leading space,
        /// no statement matched its twin, and the gate reported `show the
        /// ligand as spheres` as "the app did not report it at all". The
        /// two binaries agreed perfectly; the reader of their reports did
        /// not. Two copies of one layout, which is the defect this build
        /// keeps removing — so there is one copy and it is here.
        static let tagWidth = 9

        /// Both words mean the statement was accepted and journalled; see
        /// `Outcome.recorded` for why they are one class here and two words
        /// in the output.
        public var applied: Bool { outcome == .applied || outcome == .recorded }

        /// Fixed-width so a diff lines up and an eye can scan a column.
        public var rendered: String {
            let tag = outcome.rawValue.padding(toLength: Line.tagWidth,
                                               withPad: " ", startingAt: 0)
            let count = atoms.map { "  \($0)" } ?? ""
            return "\(tag)\(statement)\(count)"
        }
    }

    /// Parses a report back, for comparing two of them.
    public static func parse(_ text: String) -> [Line] {
        text.split(separator: "\n").compactMap { raw in
            let s = String(raw)
            guard let outcome = Outcome.allCases.first(where: {
                s.hasPrefix($0.rawValue)
            }) else { return nil }
            var rest = String(s.dropFirst(Line.tagWidth))
            var atoms: Int?
            // The count is the last whitespace-separated field when it is a
            // number. Statements do not end in a bare integer -- `show
            // residue 76` ends in one, so the separator is TWO spaces, which
            // `rendered` writes and a statement never contains.
            if let r = rest.range(of: "  ", options: .backwards),
               let n = Int(rest[r.upperBound...]) {
                atoms = n
                rest = String(rest[..<r.lowerBound])
            }
            return Line(outcome: outcome,
                        statement: rest.trimmingCharacters(in: .whitespaces),
                        atoms: atoms)
        }
    }

    private static func ordinal(_ n: Int) -> String {
        switch n {
        case 2: return "2nd"
        case 3: return "3rd"
        default: return "\(n)th"
        }
    }

    /// Where two reports disagree, as sentences.
    ///
    /// **THE ATOM COUNT IS COMPARED ONLY WHEN BOTH SIDES GIVE ONE.** One
    /// binary knowing a number the other does not is a gap worth closing and
    /// not a divergence in behaviour; reporting it as one would make the
    /// check noisy on the day it is most needed.
    public static func divergences(app: [Line], cli: [Line]) -> [String] {
        var out: [String] = []
        // **A STATEMENT SAID TWICE IS TWO LINES.** This keyed each report
        // by its statement and kept the first, so a script that asks the
        // same thing before and after a change — which is what a script
        // checking a change does — was compared on the first asking alone.
        // Found 2027-01-01: three identical counts, the middle one 354 in
        // one report and 171 in the other, and "3 statements agree". The
        // key is the statement and which time it is.
        let byStatement = { (ls: [Line]) -> [String: Line] in
            var seen: [String: Int] = [:]
            var out: [String: Line] = [:]
            for l in ls {
                let n = seen[l.statement, default: 0] + 1
                seen[l.statement] = n
                out[n == 1 ? l.statement
                           : "\(l.statement)` (asked a \(ordinal(n)) time) `"] = l
            }
            return out
        }
        let a = byStatement(app), c = byStatement(cli)
        for statement in Set(a.keys).union(c.keys).sorted() {
            switch (a[statement], c[statement]) {
            case let (x?, y?):
                // **COMPARED ON `applied` ALONE, not on all four words.**
                //
                // The CLI's reporter watches its scene and cannot see what
                // it PRINTED, so it only ever emits `applied` or `silent`.
                // The app knows whether it also said something, so it emits
                // `said` and `refused` too -- and comparing those against a
                // binary that cannot produce them reported three divergences
                // where both binaries refused the statement and explained
                // it, differing only in what my instrument could observe.
                //
                // An instrument that reports its own blind spot as a defect
                // in the subject is worse than no instrument. The finer
                // words stay in the output because a reader wants them; the
                // comparison uses the axis both binaries can actually
                // report.
                if x.applied != y.applied {
                    out.append("`\(statement)` — app \(x.outcome.rawValue), "
                               + "cli \(y.outcome.rawValue)")
                }
                if let ax = x.atoms, let ay = y.atoms, ax != ay {
                    out.append("`\(statement)` — app touched \(ax) atoms, "
                               + "cli \(ay)")
                }
            case (nil, _?):
                out.append("`\(statement)` — the app did not report it at all")
            case (_?, nil):
                out.append("`\(statement)` — the cli did not report it at all")
            case (nil, nil):
                break
            }
        }
        return out
    }
}

extension ScriptReport.Outcome: CaseIterable {}

public extension ScriptReport {

    /// **What the two binaries actually BUILT, in one line.**
    ///
    /// A pixel comparison of the two figures measures the wrong thing: the
    /// CLI's export adds a legend and a scale bar and frames for a journal
    /// column, while the app renders a viewport. Those are legitimate
    /// differences in PRESENTATION, and a diff of them reports 18% on a
    /// figure where both binaries drew the same molecule in the same colour
    /// -- verified by rendering both and looking at them.
    ///
    /// What must agree is the GEOMETRY: the same atoms visible, the same
    /// ribbon built, the same colours assigned. Both binaries reach it
    /// through `SceneRenderer.build`, so both can report it, and a style
    /// applied to the wrong selection or a ramp scaled to the wrong range
    /// moves these numbers.
    struct Geometry: Sendable, Equatable {
        public let atoms: Int
        public let visible: Int
        public let ribbonTriangles: Int
        public let colours: Int
        /// Atoms contributed by COMPOSED PEERS — the other structures a
        /// multi-structure script draws beside the primary one.
        ///
        /// Without this the comparison reads only the primary geometry, and
        /// the two binaries disagree about WHICH structure that is after a
        /// second `load`: the app makes the new one primary, the CLI keeps
        /// the first and composes the rest. Reporting only the primary says
        /// "app 683, cli 660" for a figure that may contain the same 1343
        /// atoms either way — a divergence in bookkeeping reported as one in
        /// what was drawn.
        public let composedAtoms: Int

        public init(atoms: Int, visible: Int, ribbonTriangles: Int,
                    colours: Int, composedAtoms: Int = 0) {
            self.atoms = atoms
            self.visible = visible
            self.ribbonTriangles = ribbonTriangles
            self.colours = colours
            self.composedAtoms = composedAtoms
        }

        /// Every atom the figure contains, whichever structure is primary.
        public var totalAtoms: Int { atoms + composedAtoms }

        public var rendered: String {
            "geometry atoms=\(atoms) visible=\(visible) "
            + "ribbon=\(ribbonTriangles) colours=\(colours) "
            + "composed=\(composedAtoms)"
        }

        public static func parse(_ text: String) -> Geometry? {
            guard let line = text.split(separator: "\n")
                .first(where: { $0.hasPrefix("geometry ") }) else { return nil }
            func field(_ k: String) -> Int? {
                for part in line.split(separator: " ")
                where part.hasPrefix(k + "=") {
                    return Int(part.dropFirst(k.count + 1))
                }
                return nil
            }
            guard let a = field("atoms"), let v = field("visible"),
                  let r = field("ribbon"), let c = field("colours")
            else { return nil }
            return Geometry(atoms: a, visible: v, ribbonTriangles: r,
                            colours: c, composedAtoms: field("composed") ?? 0)
        }
    }

    /// Where two geometries disagree.
    static func divergences(app: Geometry?, cli: Geometry?) -> [String] {
        guard let app, let cli else {
            // Only one side reporting is itself worth saying: a binary that
            // cannot describe what it built cannot be compared.
            if app == nil && cli == nil { return [] }
            return ["only one binary reported its geometry"]
        }
        var out: [String] = []
        // **WITH PEERS, ONLY THE TOTALS ARE COMPARABLE.**
        //
        // `visible` and `colours` are counted from a peer's own scene build,
        // and the two binaries build peers through different call sites with
        // different arguments -- so they reported "visible: app 58, cli 683"
        // for a figure that is demonstrably correct in both. I rendered it
        // and looked: two superposed cartoons, one light grey and one light
        // pink, exactly as GRAMMAR.md §12.2 asks. The numbers differed; the
        // figures did not.
        //
        // I had already recorded that difference as evidence of `show both
        // as cartoon` failing to style the peer. It was not. Rebuilding a
        // peer to count it is not the same as composing it to draw it, and a
        // measurement that reconstructs its subject measures the
        // reconstruction.
        //
        // So with peers present this compares what both binaries agree on
        // by construction -- the atoms in the figure and the ribbon drawn --
        // and leaves the per-build counts to the single-structure case,
        // where there is no second build to disagree with.
        let composed = app.composedAtoms > 0 || cli.composedAtoms > 0
        // **THE TOTAL, not the primary.** Which structure a binary calls
        // primary is bookkeeping; what the figure CONTAINS is the question.
        if app.totalAtoms != cli.totalAtoms {
            out.append("atoms in the figure: app \(app.totalAtoms) "
                       + "(\(app.atoms) + \(app.composedAtoms) composed), "
                       + "cli \(cli.totalAtoms) "
                       + "(\(cli.atoms) + \(cli.composedAtoms) composed)")
        }
        if !composed, app.visible != cli.visible {
            out.append("visible atoms: app \(app.visible), cli \(cli.visible)")
        }
        if app.ribbonTriangles != cli.ribbonTriangles {
            out.append("ribbon triangles: app \(app.ribbonTriangles), "
                       + "cli \(cli.ribbonTriangles)")
        }
        if !composed, app.colours != cli.colours {
            out.append("distinct colours: app \(app.colours), "
                       + "cli \(cli.colours)")
        }
        return out
    }
}
