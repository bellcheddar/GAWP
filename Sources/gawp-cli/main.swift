import Foundation
import GAWPGrammar
import GAWPMigrate
import GAWPData

// gawp-cli — headless driver (BUILD.md task 1.15).
// Subcommands: canon, parse, run, convert, bench, --version

let args = Array(CommandLine.arguments.dropFirst())

func usage() -> Never {
    print("""
    gawp-cli — GAWP spec \(GAWPGrammar.specVersion)

      canon <statement>        canonicalise one statement
      parse <statement>        print the parsed AST
      run <file.gawp>          parse a script (use --dry-run to print canonical text)
      diff <file.gawp>         show where round-trip differs from the source
      validate                 read statements on stdin, verify each is canonical
      convert <file.pml>       translate a PyMOL script to canonical GAWP
      automaton [out.json]     export the decoding automaton (LLM.md §2)
      cif <file.cif|.bcif>     parse a structure and report what was read
      select <file> <phrase>   resolve a selection against a structure
      align <mobile> <ref>     superpose without moving coordinates (GRAMMAR.md §9)
      --version
    """)
    exit(args.isEmpty ? 1 : 0)
}

guard let cmd = args.first else { usage() }
let rest = Array(args.dropFirst())

do {
    switch cmd {
    case "--version":
        print("gawp-cli — GAWP spec \(GAWPGrammar.specVersion)")

    case "canon":
        print(try Canon.statement(rest.joined(separator: " ")))

    case "parse":
        let st = try Canon.parse(rest.joined(separator: " "))
        print("verb      \(st.verbPhrase ?? st.verb.canonical)")
        if let o = st.object {
            print("object    \(o.text)")
            if let n = o.nounPhrase {
                print("  entity  \(n.entity) (plural: \(n.plural))")
                if !n.list.isEmpty { print("  list    \(n.list) union:\(n.listIsUnion)") }
                for f in n.adjectives { print("  adj     \(f.kind) \(f.render())") }
                for f in n.postFilters { print("  filter  \(f.kind) \(f.render())") }
            }
        }
        for m in st.modifiers { print("modifier  \(m.kind) \(m.canonical)") }
        print("render    \(st.render())")

    case "run":
        guard let path = rest.first else { usage() }
        let text = try String(contentsOfFile: path, encoding: .utf8)
        let script = try Script.parse(text)
        if rest.contains("--dry-run") { print(script.text) }
        print("ok — \(script.statements.count) statements, locale \(script.locale.rawValue), "
              + "\(script.statements.filter(\.isFrozen).count) frozen", to: &stdErr)

    case "validate":
        // Reads statements from stdin, one per line. Exits non-zero if any fails,
        // so a generator can prove every label it produced is canonical.
        var checked = 0, bad = 0
        while let line = readLine(strippingNewline: true) {
            let l = line.trimmingCharacters(in: .whitespaces)
            if l.isEmpty || l.hasPrefix("#") { continue }
            checked += 1
            do {
                let canon = try Canon.statement(l)
                if canon != l {
                    bad += 1
                    print("NOT-CANONICAL  \(l)\n           ->  \(canon)")
                }
            } catch {
                bad += 1
                print("INVALID        \(l)\n           ->  \(error)")
            }
        }
        print("checked \(checked), \(bad) problem(s)")
        if bad > 0 { exit(1) }

    case "convert":
        guard let path = rest.first else { usage() }
        let pml = try String(contentsOfFile: path, encoding: .utf8)
        let r = try GAWPMigrate.fromPymol(pml)
        print(r.script)
        if !r.skipped.isEmpty {
            FileHandle.standardError.write(
                "skipped \(r.skipped.count) command(s):\n  \(r.skipped.joined(separator: "\n  "))\n"
                    .data(using: .utf8)!)
        }

    case "automaton":
        let a = Automaton.build()
        if let out = rest.first(where: { !$0.hasPrefix("-") }) {
            try a.json().write(toFile: out, atomically: true, encoding: .utf8)
            print("wrote \(out) — \(a.states.count) states, "
                  + "\(a.states.reduce(0) { $0 + $1.transitions.count }) transitions")
        } else {
            print(try a.json())
        }

    case "cif":
        guard let path = rest.first else { usage() }
        let url = URL(fileURLWithPath: path)
        let isBinary = ["bcif", "bin"].contains(url.pathExtension.lowercased())
        let s = isBinary
            ? try BinaryCIFReader().read(contentsOf: url)
            : try MMCIFReader().read(contentsOf: url)
        print("\(s.id)\(s.title.map { " — " + $0 } ?? "")")
        print("  container      \(isBinary ? "BinaryCIF" : "mmCIF")")
        print("  atoms          \(s.atomCount)")
        print("  residues       \(s.residueCount) "
              + "(\(s.observedResidueCount) observed, \(s.unobservedResidueCount) unobserved)")
        print("  chains         \(s.chains.count) "
              + "[\(Set(s.chains.map(\.authAsymID)).sorted().joined(separator: " "))]")
        print("  entities       \(s.entities.count)")
        print("  components     \(s.components.count)")
        print("  models         \(s.modelNumbers.count)")
        if let a = s.defaultAssembly {
            print("  assembly       \(a.id)"
                  + (a.oligomericCount.map { " (\($0)-mer)" } ?? "")
                  + " — \(a.gens.count) generator(s)")
        }
        if let first = s.residues.first, let last = s.residues.last {
            // Author numbering is the default frame (GRAMMAR.md §9.1).
            print("  author range   \(first.compID)\(first.authSeqID.map(String.init) ?? "?")"
                  + " .. \(last.compID)\(last.authSeqID.map(String.init) ?? "?")")
        }

    case "select":
        guard rest.count >= 2 else { usage() }
        let url = URL(fileURLWithPath: rest[0])
        let structure = ["bcif", "bin"].contains(url.pathExtension.lowercased())
            ? try BinaryCIFReader().read(contentsOf: url)
            : try MMCIFReader().read(contentsOf: url)
        let phrase = rest.dropFirst().joined(separator: " ")
        // Accept either a bare noun phrase or a whole statement.
        let statement = try Canon.parse(
            phrase.hasPrefix("select ") ? phrase : "select " + phrase)
        guard let object = statement.object else { usage() }
        let engine = SelectionEngine(structure: structure)
        let sel = try engine.resolve(object)
        let residues = structure.residueIndices(of: sel)
        print("\(statement.render())")
        print("  atoms          \(sel.count) of \(structure.atomCount)")
        print("  residues       \(residues.count) of \(structure.residueCount)")
        let attrs = structure.renderAttributes(visible: sel)
        print("  GPU resident   \(attrs.residentBytes) bytes "
              + "(\(String(format: "%.1f", Double(attrs.residentBytes) / Double(max(structure.atomCount, 1)))) B/atom)")
        let shown = residues.prefix(8).map {
            structure.residues[$0].label(
                chainID: structure.chains[structure.residues[$0].chainIndex].authAsymID)
        }
        if !shown.isEmpty {
            print("  first          \(shown.joined(separator: " "))"
                  + (residues.count > 8 ? " …" : ""))
        }

    case "align":
        guard rest.count >= 2 else { usage() }
        func load(_ path: String) throws -> Structure {
            let u = URL(fileURLWithPath: path)
            return ["bcif", "bin"].contains(u.pathExtension.lowercased())
                ? try BinaryCIFReader().read(contentsOf: u)
                : try MMCIFReader().read(contentsOf: u)
        }
        let mobile = try load(rest[0]), reference = try load(rest[1])
        let selector: AtomSelector = rest.contains("--backbone") ? .backboneAtoms
            : rest.contains("--all") ? .allAtoms : .caAtoms
        let al = try Aligner.align(mobile: mobile, to: reference, by: selector)
        print("align \(mobile.id) to \(reference.id) by their \(selector.rawValue)")
        print(al.report)
        for c in al.chainPairs {
            print(String(format: "   -> chain %@→%@  %.0f%% identity over %d residues",
                         c.mobile, c.reference, c.identity * 100, c.alignedResidues))
        }
        // Prove the claim the task is built on.
        var placed = PlacedStructure(mobile, alignment: al)
        let before = placed.structure.atoms.x
        placed.unalign()
        print("   -> unalign: coordinates "
              + (placed.structure.atoms.x == before ? "bitwise identical" : "CHANGED"))

    case "diff":
        guard let path = rest.first else { usage() }
        let text = try String(contentsOfFile: path, encoding: .utf8)
        let out = try Script.parse(text).text
        let a = text.components(separatedBy: "\n"), b = out.components(separatedBy: "\n")
        var clean = true
        for n in 0..<max(a.count, b.count) {
            let l = n < a.count ? a[n] : "<missing>"
            let r = n < b.count ? b[n] : "<missing>"
            if l != r { clean = false; print("line \(n + 1):\n  src: \(l)\n  out: \(r)") }
        }
        print(clean ? "round-trip clean" : "round-trip differs")

    default:
        usage()
    }
} catch {
    FileHandle.standardError.write("error: \(error)\n".data(using: .utf8)!)
    exit(2)
}

// Minimal stderr sink so `run` keeps stdout clean for piping.
struct StdErr: TextOutputStream {
    mutating func write(_ string: String) {
        FileHandle.standardError.write(string.data(using: .utf8)!)
    }
}
var stdErr = StdErr()
