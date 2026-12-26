import Testing
import Foundation
@testable import GAWPData
@testable import GAWPGrammar
@testable import GAWPStyle

/// **EVERY LEGEND THE VIEWPORT CAN SHOW, EVERY ROW — 2026-12-25.**
///
/// Marc: *"make sure all buttons above the ruler and their resulting
/// legends produce a legend item that is selectable, for example b-factor
/// by range, acidic, motifs, domains etc etc"* — and, when I asked:
/// *"the button itself shouldn't lead to the selection, but the legend
/// click"*. So the unit under test is the ROW, not the button.
///
/// **THE LIST IS TAKEN FROM THE RENDERER, NOT FROM MEMORY.**
/// `SceneRenderer` assigns `pendingLegend` in exactly eight places, and
/// those eight are the legends a figure can ever carry. Each is covered
/// here. A ninth added without a case here is the gap this suite exists
/// to close, so `everyLegendSourceIsCovered` counts them in the source.
///
/// **AND A ROW MAY BE INERT, BUT ONLY ON PURPOSE.** Two rows name no
/// selectable set — chemistry's `other` and the termini — and carry no
/// phrase, so they offer no gesture rather than a misleading one. They are
/// listed by name below. Any OTHER row without a working phrase fails.
/// That list is the whole point: a new dead row cannot hide among the
/// deliberate ones.
struct EveryLegendRowTests {

    static func fixture(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/\(name).cif"))
    }

    /// 1ATP with a domain assigned the way the app assigns one, so the
    /// domain legend has rows to test without a network (`R7`).
    static func annotated() throws -> Structure {
        var s = try fixture("1atp")
        let chain = s.residues.first?.chainIndex
        var inChain: [Int] = []
        for (i, r) in s.residues.enumerated() where r.chainIndex == chain {
            inChain.append(i)
        }
        let span = inChain[(inChain.count / 10)...(inChain.count * 9 / 10)]
        var domains: [Int: String] = [:]
        for i in span { domains[i] = "Protein kinase domain" }
        s.domains = domains
        s.domainSource = "Pfam"
        return s
    }

    enum Outcome {
        case unparsed(String), refused(String), atoms(Int)
        var said: String {
            switch self {
            case .unparsed(let w): return "DID NOT PARSE (\(w))"
            case .refused(let w): return "REFUSED (\(w))"
            case .atoms(let n): return "\(n) atoms"
            }
        }
    }

    static func select(_ phrase: String, in s: Structure) -> Outcome {
        let st: Statement
        do { st = try Canon.parse("select \(phrase)") }
        catch { return .unparsed("\(error)") }
        guard let o = st.object else { return .unparsed("no object") }
        do { return .atoms(try SelectionEngine(structure: s)
                               .resolve(o).count) }
        catch { return .refused("\(error)") }
    }

    /// Rows that name no selectable set and must carry NO phrase.
    static let deliberatelyInert: Set<String> = [
        // The class a residue falls into by not being in the others.
        "other",
        // A terminus is a POINT on the chain, not a band of it: the row
        // says which end is which, and there is no set of residues it
        // means. `the N-terminus` would be a guess at a length.
        "N-terminus", "C-terminus",
    ]

    /// **TWO STRUCTURES, BECAUSE ONE DOES NOT CARRY EVERY KEY.**
    ///
    /// 1ATP has no motifs assigned offline -- measured, not assumed; the
    /// fixtures that do are 1BL8, 1IGT, 1N8Z, 3ERD, 6OIM, 6XOX, 7CN1 and
    /// 7RPZ. Built on 1ATP alone this suite reported "8 legends" and
    /// quietly skipped the motif key and the coloured-by-name key, which
    /// is the shape of gap it exists to catch. 7RPZ supplies both.
    ///
    /// Every legend the renderer can put on a figure, with the structure
    /// it is built from.
    /// A legend, and the structure its rows must be resolved AGAINST.
    /// A motif row taken from 7RPZ and asked of 1ATP would select
    /// nothing, and the failure would read as a dead row.
    struct Case { let which: String; let legend: Legend; let s: Structure }

    static func allLegends(_ s: Structure,
                           motifs: Structure? = nil) -> [Case] {
        let m = motifs ?? s
        var out: [Case] = [
            .init(which: "chain", legend: ColourScheme.chainLegend(s), s: s),
            .init(which: "secondary structure",
                  legend: ColourScheme.secondaryStructureLegend(), s: s),
            .init(which: "chemistry",
                  legend: ColourScheme.chemistryLegend(), s: s),
            .init(which: "hydrophobicity",
                  legend: ColourScheme.hydrophobicityLegend(), s: s),
            .init(which: "rainbow",
                  legend: ColourScheme.rainbowLegend(), s: s),
            .init(which: "B-factor ramp",
                  legend: Ramps.bFactor.legend(), s: s),
            .init(which: "pLDDT ramp", legend: Ramps.pLDDT.legend(), s: s),
            // **AND THE REBOUND COPIES, WHICH ARE WHAT THE APP DRAWS.**
            //
            // `SceneRenderer` calls `withDomain` to put the ramp on the
            // structure's measured range before it builds a legend, so the
            // two cases above describe an object no figure contains. They
            // passed through the whole of 1.96 while the B-factor key on
            // screen offered no row gesture at all, because `withDomain`
            // dropped `selectProperty`. See `RampDomainSelectionTests`.
            .init(which: "B-factor ramp, domain rebound",
                  legend: Ramps.bFactor.withDomain(min: 1, max: 100)
                      .legend(), s: s),
            .init(which: "pLDDT ramp, domain rebound",
                  legend: Ramps.pLDDT.withDomain(min: 0, max: 100)
                      .legend(), s: s),
        ]
        if let ml = ColourScheme.motifLegend(m) {
            out.append(.init(which: "motif", legend: ml, s: m))
        }
        if let d = ColourScheme.domainLegend(s) {
            out.append(.init(which: "domain", legend: d, s: s))
        }
        // The ninth: rows added for motifs the script coloured BY NAME,
        // over whatever legend the figure already had. `SceneRenderer`
        // puts the label through `motifNamed` first, so it is a canonical
        // motif name and `the <label>` resolves.
        if let ml = ColourScheme.motifLegend(m),
           let first = ml.entries.first,
           let named = ColourScheme.withNamedMotifs(
               nil, [(label: first.label, colour: first.colour)]) {
            out.append(.init(which: "coloured by name", legend: named, s: m))
        }
        return out
    }

    @Test("every row of every legend either selects or is inert on purpose")
    func everyRow() throws {
        let s = try Self.annotated()
        let whole = Self.select("all the atoms", in: s)
        guard case .atoms(let total) = whole else {
            Issue.record("`all the atoms` did not resolve")
            return
        }
        var broken: [String] = []
        var rows = 0, live = 0, inert = 0
        let motifs = try Self.fixture("7rpz")
        let cases = Self.allLegends(s, motifs: motifs)
        for c in cases {
            let which = c.which, legend = c.legend
            for e in legend.entries {
                rows += 1
                guard let phrase = e.selection else {
                    inert += 1
                    if !Self.deliberatelyInert.contains(e.label) {
                        broken.append("\(which)/\(e.label): NO PHRASE, and"
                                      + " it is not on the inert list")
                    }
                    continue
                }
                if Self.deliberatelyInert.contains(e.label) {
                    broken.append("\(which)/\(e.label): on the inert list"
                                  + " but carries `\(phrase)`")
                    continue
                }
                let got = Self.select(phrase, in: c.s)
                switch got {
                case .atoms(let n) where n > 0 && n < c.s.atomCount:
                    live += 1
                // **THE TOP ROW OF A FROZEN RAMP MAY BE EMPTY, and that
                // is a fact about the FILE rather than a dead control.**
                //
                // `Ramps.bFactor` has a fixed 0...100 domain -- a
                // convention, so two figures can be compared, not a
                // measurement of this structure. 1ATP's highest B-factor
                // is below 100, so `above 100` correctly selects nothing.
                // Narrowed to the LAST row of a ramp whose phrase is
                // open-ended, so an empty row anywhere else still fails.
                // `contains`, not `hasSuffix`: the rebound copies are
                // named "... ramp, domain rebound" and are ramps for this
                // purpose too.
                case .atoms(0) where phrase.contains(" above ")
                    && e.label == legend.entries.last?.label
                    && which.contains("ramp"):
                    inert += 1
                case .atoms(let n) where n == c.s.atomCount:
                    broken.append("\(which)/\(e.label): `\(phrase)` selects"
                                  + " the WHOLE structure — a"
                                  + " filter that failed open")
                default:
                    broken.append("\(which)/\(e.label): `\(phrase)` → "
                                  + got.said)
                }
            }
        }
        let counted = "\(rows) rows across"
            + " \(cases.count) legends: \(live) select,"
            + " \(inert) inert by design"
        #expect(rows > 20, "only \(counted) — the legends did not build")
        let said = "\(broken.count) broken row(s) of \(counted)\n"
            + broken.joined(separator: "\n")
        #expect(broken.isEmpty, "\(said)")
    }

    /// **THE LIST ABOVE MUST STAY THE RENDERER'S LIST.**
    ///
    /// `SceneRenderer` is where a figure's legend is chosen. If a ninth
    /// `pendingLegend` assignment appears there, this suite is no longer
    /// testing every legend a figure can show, and a new key could ship
    /// with rows that do nothing — which is exactly what happened to the
    /// domain key in build 93.
    @Test("the renderer has no legend this suite does not cover")
    func everyLegendSourceIsCovered() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let src = try String(contentsOf: root.appendingPathComponent(
            "Sources/GAWPRender/SceneRenderer.swift"), encoding: .utf8)
        // Assignments that put a legend on the figure. `nil` and the
        // restore-the-previous-one line are not new legends.
        var found: Set<String> = []
        for line in src.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("pendingLegend = ") else { continue }
            let rhs = String(t.dropFirst("pendingLegend = ".count))
            if rhs == "nil" || rhs == "previousLegend" { continue }
            found.insert(rhs)
        }
        let covered = 9
        let said = "`SceneRenderer` builds \(found.count) distinct legends"
            + " and this suite covers \(covered):"
            + " \(found.sorted().joined(separator: " | "))"
        #expect(found.count == covered, "\(said)")
    }
}
