// Generator ③: PyMOL `.pml` → canonical GAWP → intent (task 3.4).
//
// HONEST LABELLING FIRST. BUILD.md task 3.4 says "mined", meaning scripts taken
// from the wild. These are not mined: they are SYNTHESISED in the idiom of real
// PyMOL scripts, because mining would mean fetching from GitHub and R7 keeps
// this corpus offline. What that costs is real — synthesised scripts cannot
// surprise me, and the long tail of what people actually write is exactly where
// a translator breaks. The ≥90% clean figure below therefore measures the
// translator against idioms I already knew to include, which is a weaker claim
// than the task intends, and it is recorded as such.
//
// What it still buys: the PyMOL reader is driven at scale against composed
// scripts rather than single lines, which is where the peephole merges
// (`set cartoon_transparency` folding into the preceding `show`, `elem C`
// becoming `with X carbons`) either work or do not.

import Foundation
import GAWPGrammar
import GAWPMigrate

public struct PymolCorpus {
    /// Seeded, so the corpus is reproducible. `SystemRandomNumberGenerator`
    /// made the SPLIT auditable while leaving the POOL that was split
    /// unauditable — two runs produced different pools, so the recorded
    /// leakage result belonged to a corpus that could not be rebuilt. For a
    /// project whose grammar freezes bindings to get byte-reproducible figures,
    /// an unreproducible training set is the wrong default.
    private var rng: SeededRNG
    public init(seed: UInt64 = 20_261_118) {
        self.rng = SeededRNG(seed: seed)
    }

    // MARK: the idiom pools

    static let accessions = ["1ubq", "1crn", "2rh1", "3eml", "1hhp", "4hhb",
                             "1ake", "2lyz", "6lu7", "1atp"]
    static let ligands = ["ATP", "ADP", "HEM", "NAD", "FAD", "CAU", "CLR",
                          "PLM", "GLC", "SAH", "GTP", "FMN"]
    static let chains = ["A", "B", "C", "D"]
    /// PyMOL colour names that GAWP can map. Deliberately includes the
    /// `grey80`/`gray80` numeric-suffix family, which is pure PyMOL.
    static let colours = ["red", "blue", "green", "yellow", "orange", "magenta",
                          "cyan", "purple", "salmon", "grey80", "gray70",
                          "white", "black", "wheat", "palecyan", "lightblue",
                          "slate", "firebrick", "forest", "teal"]
    static let reps = ["cartoon", "sticks", "spheres", "surface", "lines",
                       "mesh", "dots", "ribbon", "putty", "nb_spheres"]

    /// One generated script plus what it is expected to become.
    public struct Script: Sendable {
        public let pml: String
        public let lines: [String]
    }

    // MARK: script shapes

    /// The opening every figure script has.
    private mutating func preamble(_ acc: String) -> [String] {
        var l: [String] = []
        if Bool.random(using: &rng) {
            l.append("fetch \(acc), async=0")
        } else {
            l.append("load \(acc).pdb")
        }
        if Bool.random(using: &rng) { l.append("hide everything") }
        if Bool.random(using: &rng) { l.append("bg_color white") }
        return l
    }

    private mutating func pick<T>(_ a: [T]) -> T { a.randomElement(using: &rng)! }

    /// A realistic body: the things people actually type.
    private mutating func body(_ acc: String) -> [String] {
        var l: [String] = []
        let lig = pick(Self.ligands)
        let ch = pick(Self.chains)
        let col = pick(Self.colours)
        let rep = pick(Self.reps)

        switch Int.random(in: 0..<10, using: &rng) {
        case 0:
            l.append("show \(rep), polymer")
            l.append("color \(col), polymer")
        case 1:
            l.append("show cartoon")
            l.append("show sticks, organic")
            l.append("color \(col), organic")
        case 2:
            l.append("select lig, resn \(lig)")
            l.append("show sticks, lig")
            l.append("color \(col), lig and elem C")
        case 3:
            l.append("show cartoon, chain \(ch)")
            l.append("color \(col), chain \(ch)")
        case 4:
            l.append("select pocket, byres (polymer within 5 of resn \(lig))")
            l.append("show sticks, pocket")
            l.append("color \(col), pocket")
        case 5:
            l.append("show surface, polymer")
            l.append("set transparency, 0.5")
            l.append("color \(col), polymer")
        case 6:
            l.append("show cartoon, polymer")
            l.append("set cartoon_transparency, 0.6")
        case 7:
            l.append("util.cbc")
            l.append("show cartoon")
        case 8:
            l.append("show sticks, sidechain and not hydro")
            l.append("color \(col), sidechain")
        default:
            l.append("hide everything")
            l.append("show \(rep), resn \(lig)")
            l.append("color \(col), resn \(lig)")
        }

        // Things people append, in roughly the frequency they append them.
        if Int.random(in: 0..<3, using: &rng) == 0 {
            l.append("remove solvent")
        }
        if Int.random(in: 0..<4, using: &rng) == 0 {
            l.append(pick(["orient", "zoom organic", "center polymer",
                           "zoom chain \(ch)", "orient polymer"]))
        }
        if Int.random(in: 0..<6, using: &rng) == 0 {
            l.append("dss")
        }
        if Int.random(in: 0..<8, using: &rng) == 0 {
            l.append("ray 1600, 1200")
            l.append("png figure.png, dpi=300")
        }
        return l
    }

    public mutating func script() -> Script {
        let acc = pick(Self.accessions)
        var l = preamble(acc)
        l += body(acc)
        return Script(pml: l.joined(separator: "\n"), lines: l)
    }

    // MARK: driving the translator

    public struct Translation: Sendable {
        public let pml: String
        public let gawp: String
        public let skipped: [String]
        /// Every emitted statement parses AND is canonical.
        public let clean: Bool
        public let problems: [String]
    }

    /// Translates one script and checks the result against the real parser.
    /// "Clean" means every emitted line parses as canonical GAWP — not merely
    /// that the reader produced output.
    public func translate(_ s: Script) -> Translation {
        let reader = PymolReader()
        do {
            let r = try reader.convert(s.pml)
            var problems: [String] = []
            for line in r.script.components(separatedBy: "\n") {
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.isEmpty || t.hasPrefix("#") { continue }
                do {
                    let canonical = try Canon.parse(t).render()
                    if canonical != t {
                        problems.append("not canonical: \"\(t)\" → \"\(canonical)\"")
                    }
                } catch {
                    problems.append("does not parse: \"\(t)\" — \(error)")
                }
            }
            // THE STAMP IS STRIPPED from the training target.
            //
            // The reader emits a complete `.gawp` file, header included, which
            // is right for file conversion. As a training label it is wrong,
            // and quietly dangerous: it teaches the model to emit
            // `# gawp 0.1 · locale en-GB` as part of its output, and a stamp
            // with no `authored with` is a POSITIVE CLAIM of deterministic
            // replay (LLM.md §7). A model-authored script carrying that claim
            // inverts the exact distinction the stamp exists to make. The
            // application owns the stamp — `Script.stamped` was built for it in
            // task 3.12 — and the model must never write one.
            let body = r.script.components(separatedBy: "\n")
                .filter { ScriptStamp.parse($0) == nil }
                .joined(separator: "\n")
            return Translation(pml: s.pml, gawp: body, skipped: r.skipped,
                               clean: problems.isEmpty, problems: problems)
        } catch {
            return Translation(pml: s.pml, gawp: "", skipped: [],
                               clean: false,
                               problems: ["reader threw: \(error)"])
        }
    }

    public struct Report: Sendable {
        public let scripts: Int
        public let clean: Int
        public let pairs: Int
        public let skippedCommands: [String: Int]
        public let problems: [String: Int]

        public var cleanRate: Double {
            scripts == 0 ? 0 : Double(clean) / Double(scripts)
        }

        /// **THE PROVENANCE LINE IS PART OF THE REPORT, not a comment in a
        /// source file nobody reading the number will open.** The rate below
        /// was quoted in BENCHMARKS.md and in BUILD.md's status as though it
        /// measured conversion of scripts found in the wild; it measures
        /// conversion of scripts this generator wrote, from pools of idioms the
        /// reader already handles. Marc's ruling of 2026-12-07 was to make the
        /// specs describe what the code does, and a number that travels needs
        /// its provenance travelling with it.
        public var provenance: String {
            "provenance  SYNTHESISED PyMOL idiom — "
            + "\(PymolCorpus.accessions.count) accessions, "
            + "\(PymolCorpus.ligands.count) ligands, "
            + "\(PymolCorpus.chains.count) chains, "
            + "\(PymolCorpus.reps.count) representations, seed 20261118; "
            + "not mined usage, so the rate is the translator against idioms "
            + "it was built for"
        }

        public var text: String {
            var l: [String] = []
            l.append("scripts \(scripts)  clean \(clean)  "
                     + String(format: "%.1f%%", cleanRate * 100)
                     + "  pairs \(pairs)")
            l.append(provenance)
            if !skippedCommands.isEmpty {
                let top = skippedCommands.sorted { $0.value > $1.value }.prefix(8)
                    .map { "\($0.key):\($0.value)" }.joined(separator: " ")
                l.append("skipped (no GAWP equivalent)  \(top)")
            }
            if !problems.isEmpty {
                l.append("problems:")
                for (p, n) in problems.sorted(by: { $0.value > $1.value }).prefix(12) {
                    l.append("  \(n)×  \(p)")
                }
            }
            return l.joined(separator: "\n")
        }
    }

    /// Generates `count` scripts, translates each, and returns the pairs whose
    /// translation is clean along with a report over ALL of them.
    public mutating func generate(scripts count: Int) -> ([Pair], Report) {
        var pairs: [Pair] = []
        var seen = Set<String>()
        var clean = 0
        var skippedCounts: [String: Int] = [:]
        var problemCounts: [String: Int] = [:]

        for _ in 0..<count {
            let s = script()
            let t = translate(s)
            for cmd in t.skipped {
                let head = cmd.split(separator: " ").first.map(String.init) ?? cmd
                skippedCounts[head, default: 0] += 1
            }
            for p in t.problems {
                // Collapse the identifier so the counts group by kind.
                problemCounts[Self.generalise(p), default: 0] += 1
            }
            guard t.clean else { continue }
            clean += 1
            // The pair is PyMOL in, canonical GAWP out: this teaches the model
            // the migration mapping, which is a real product feature as well as
            // training data.
            let key = t.pml
            guard seen.insert(key).inserted else { continue }
            pairs.append(Pair(input: t.pml, target: t.gawp,
                              templateID: "pymol.script"))
        }
        return (pairs, Report(scripts: count, clean: clean, pairs: pairs.count,
                              skippedCommands: skippedCounts,
                              problems: problemCounts))
    }

    /// Replaces the varying parts of a problem message so counts group by kind
    /// rather than by identifier.
    static func generalise(_ s: String) -> String {
        // WORD boundaries. Plain substring replacement turned "translate" into
        // "tran<COL>", because "slate" is a substring of it, which made the
        // failure report actively misleading.
        let subs: [(Set<String>, String)] = [(Set(ligands), "<LIG>"),
                                             (Set(accessions), "<ACC>"),
                                             (Set(colours), "<COL>")]
        return s.split(separator: " ", omittingEmptySubsequences: false)
            .map { word -> String in
                let w = String(word)
                let trailing = w.last.map { ",.;:\"".contains($0) ? String($0) : "" } ?? ""
                let core = trailing.isEmpty ? w : String(w.dropLast())
                for (set, token) in subs where set.contains(core) {
                    return token + trailing
                }
                return w
            }
            .joined(separator: " ")
    }
}
