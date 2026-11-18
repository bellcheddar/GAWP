import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

@Suite("Every real structure, against the §2 budget · task 2.4")
struct RealStructureBudgetTests {

    static func fixtures() -> [URL] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        var urls: [URL] = []
        for dir in ["fixtures/cif", "fixtures/pdb"] {
            let d = root.appendingPathComponent(dir)
            let names = (try? FileManager.default
                .contentsOfDirectory(atPath: d.path)) ?? []
            for n in names.sorted() where n.hasSuffix(".cif") {
                urls.append(d.appendingPathComponent(n))
            }
        }
        return urls
    }

    /// TASK 2.4's CRITERION ON REAL DATA: "≤20 bytes/atom measured".
    ///
    /// It was previously measured on four single-chain fixtures and on
    /// synthetic benchmarks. There are now 110 real entries spanning enzymes,
    /// kinases, GPCRs, nucleic acids, membrane proteins, metalloproteins,
    /// antibodies and virus capsids — so the figure can be a standing
    /// guarantee rather than a one-off measurement.
    ///
    /// The same argument that found the `.pml` converter's article bug: a
    /// criterion checked against four convenient cases is weaker than it
    /// looks, and the awkward structures are the informative ones.
    @Test("no real structure exceeds 20 bytes per atom")
    func budgetHoldsEverywhere() throws {
        let urls = Self.fixtures()
        #expect(urls.count > 100, "only \(urls.count) fixtures found")

        var worst = 0.0, worstName = "", checked = 0
        for url in urls {
            guard let s = try? MMCIFReader().read(contentsOf: url) else {
                continue
            }
            guard s.atomCount > 0 else { continue }
            let statement = try Canon.parse("show the protein as cartoon")
            guard let object = statement.object else { continue }
            let sel = try SelectionEngine(structure: s).resolve(object)
            let attrs = s.renderAttributes(visible: sel)
            let perAtom = Double(attrs.residentBytes) / Double(s.atomCount)
            checked += 1
            if perAtom > worst {
                worst = perAtom
                worstName = url.lastPathComponent
            }
            let why = "\(url.lastPathComponent): "
                    + "\(String(format: "%.1f", perAtom)) B/atom"
            #expect(perAtom <= 20.0, "\(why)")
        }
        #expect(checked > 100, "only \(checked) structures measured")
        // Reported so a regression shows up as a number, not just a pass.
        let summary = "worst: \(String(format: "%.1f", worst)) B/atom "
                    + "(\(worstName)) over \(checked) structures"
        #expect(worst > 0, "\(summary)")
    }

    /// Every real structure must also RESOLVE the common selections. A parser
    /// that accepts a phrase but an engine that cannot resolve it against real
    /// data is the "parsing is not executability" gap the command layer exists
    /// to catch — worth checking against structures nobody chose for
    /// convenience.
    @Test("common selections resolve on every real structure")
    func selectionsResolveEverywhere() throws {
        let phrases = ["the protein", "water", "the ligand", "metals",
                       "sidechains"]
        var failures: [String] = []
        for url in Self.fixtures() {
            guard let s = try? MMCIFReader().read(contentsOf: url) else {
                continue
            }
            let engine = SelectionEngine(structure: s)
            for phrase in phrases {
                guard let object = try? Canon.parse("show \(phrase)").object
                else {
                    failures.append("\(phrase) did not parse")
                    continue
                }
                // An EMPTY selection is fine — not every entry has a ligand.
                // Throwing is not: it means the engine could not answer.
                if (try? engine.resolve(object)) == nil {
                    failures.append("\(url.lastPathComponent)/\(phrase)")
                }
            }
        }
        let report = "\(failures.count) unresolved: "
                   + failures.prefix(5).joined(separator: ", ")
        #expect(failures.isEmpty, "\(report)")
    }
}
