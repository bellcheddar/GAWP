import Foundation
import simd
import Metal
import GAWPGrammar
import GAWPMigrate
import GAWPData
import GAWPStyle
import GAWPRender
import GAWPCorpus
import GAWPEval

// gawp-cli — headless driver (BUILD.md task 1.15).
// Subcommands: canon, parse, run, convert, bench, --version

let args = Array(CommandLine.arguments.dropFirst())

/// Value of a `--flag value` pair on the command line.
func flagValue(_ name: String) -> String? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
    return a[i + 1]
}

/// Every `--flag` this build understands, anywhere.
///
/// **A MISSPELLED FLAG WAS SILENTLY IGNORED.** `--materail clay` rendered
/// matte; `--sample 999` rendered one sample; `--probe 1.8` used the default
/// probe. The command succeeded, printed a figure, and the figure was not the
/// one asked for.
///
/// For a tool whose output gets published, that is the worst shape of error in
/// this project: the user states a parameter, the tool appears to comply, and
/// the difference is invisible until someone reproduces the figure and cannot.
///
/// One flat set rather than a table per command: a flag that means the same
/// thing everywhere should be spelled the same everywhere, and checking
/// against the union still catches every typo. A flag passed to the wrong
/// command is caught by that command ignoring it, which is a smaller error
/// than a silent default.
// NO COMMENTS INSIDE THIS ARRAY. `CLIUsageTests` reads it by splitting the
// literal on commas and trimming quotes and whitespace, so a comment line
// stays attached to the entry after it and that entry stops matching. Adding
// one here made `--simulate` invisible to the allowlist while it sat plainly
// in the source — and the test correctly reported a flag the code reads and
// the allowlist omits.
//
// `--simulate <protanopia|deuteranopia|tritanopia>` writes the figure as a
// colour-blind reader sees it: a CHECK, never the figure, and the export line
// says so.
// `--no-denoise` turns the trace path's denoiser OFF. It is read in
// `ExecuteScript.swift` and was NEVER LISTED HERE, so typing it got
// "unknown flag --no-denoise — did you mean --denoise?" — recommending a
// flag that does the opposite and belongs to another subcommand.
// `allowlistCoversTheSource` exists to catch exactly that and scanned
// `main.swift` alone; it now reads the whole target.
//
// The comment lives OUTSIDE the literal because that test parses this
// array, and prose naming a flag inside it is read as an entry.
/// What `parse --as-typed` says about an action the command bar performs
/// instead of parsing. See that branch.
func describe(_ action: CommandLayer.TypedAction) -> String {
    switch action {
    case .undo:  return "the command bar drops the last line; no statement"
    case .redo:  return "the command bar puts it back; no statement"
    case .pan(let d):
        return "the command bar pans \(d) a fifth of the view and writes "
            + "the absolute `pan the view to X Y Z`"
    case .sequence(let shown):
        return "the command bar \(shown ? "opens" : "closes") the sequence "
            + "panel; chrome, so no statement"
    case .reset:
        return "the command bar resets the session, as File ▸ Reset does; "
            + "no statement"
    }
}

let knownFlags: Set<String> = [
    "--air-gap", "--all", "--annotate", "--ao", "--as-typed", "--at-seconds", "--backbone",
    "--bare", "--bounces",
    "--check", "--cli", "--denoise", "--depict", "--dpi", "--dry-run",
    "--frame",
    "--no-denoise", "--endpoint", "--export", "--grid", "--ground", "--help", "--lighting", "--simulate",
    "--material", "--model", "--offline", "--out", "--outliers", "--preset", "--print", "--report", "--resolution", "--sample", "--samples", "--sigma",
    "--trace", "--version", "--json", ]

/// Flags that take a VALUE, as opposed to the boolean ones.
///
/// Needed because six subcommands extracted their positional arguments with
/// `rest.filter { !$0.hasPrefix("--") }` — which strips the flags and keeps
/// their values. So `gawp-cli raymarch in.cif --lighting flat --out x.png`
/// took "flat" as the output path and wrote a file called `flat` into the
/// repository root, while `--out` was ignored entirely.
///
/// The symptom was a figure that did not appear where it was asked for and
/// three junk files named after lighting presets. Nothing errored.
let valueFlags: Set<String> = [
    "--ao", "--at-seconds", "--bounces", "--dpi", "--endpoint", "--export",
    "--frame", "--grid", "--ground", "--lighting", "--material", "--model", "--out", "--preset",
    "--resolution", "--sample", "--samples", "--sigma", ]

/// The positional arguments, with flags AND their values removed.
///
/// One function, used by every subcommand that needs positionals, so the six
/// copies of the flawed filter cannot drift apart — or be fixed one at a
/// time, which is how five of them would have stayed broken.
func positionals(_ args: [String]) -> [String] {
    var out: [String] = []
    var skip = false
    for a in args {
        if skip { skip = false; continue }
        if a.hasPrefix("--") {
            skip = valueFlags.contains(a)
            continue
        }
        out.append(a)
    }
    return out
}

/// Which flags each subcommand actually honours.
///
/// **THE ALLOWLIST IS GLOBAL AND THE IMPLEMENTATIONS ARE PER-COMMAND**,
/// which is how `--dpi`, `--ground`, `--material` and eight others came to
/// be accepted by `run` and silently dropped. Each was written for one
/// subcommand, added to the global list so that subcommand would accept it,
/// and thereby made silent everywhere else:
///
///     gawp-cli run fig.gawp --export slide --ao 0.9    identical figure
///     gawp-cli run fig.gawp --export slide --sample 8  identical figure
///
/// Eight more refusals would have fixed those eight. This fixes the shape:
/// a command refuses a flag it does not read, so the NEXT flag written for
/// one subcommand cannot be silent in the others.
///
/// A command absent from this table accepts anything in `knownFlags`, which
/// is the old behaviour and the honest default for the ones not yet
/// audited — a wrong entry here would refuse a flag that works, which is
/// worse than the silence it replaces.
let commandFlags: [String: Set<String>] = [
    // The figure path. `--ground` and `--material` are listed because `run`
    // REFUSES them by name with an explanation, which is more useful than
    // "unknown flag", and it can only do that if they reach it.
    // One frame of a movie, written out to be looked at.
    "movie-info": ["--frame", "--out"],
    "run": ["--export", "--out", "--samples", "--dpi", "--lighting",
            "--report", "--trace", "--simulate", "--ground", "--material",
            "--air-gap", "--offline", "--print", "--check", "--dry-run",
            // **`--annotate` FETCHES A KINASE'S MOTIFS.** Off by default
            // so the gate stays offline; see `FamilyAnnotations`.
            "--bounces", "--no-denoise", "--annotate", "--at-seconds",
            // **`--bare` DRAWS NO SCALE BAR.** For a figure that will be
            // composited into something that draws its own.
            "--bare"],

    // The rest, read from each command's own `case` block. These do NOT
    // delegate to `ExecuteScript` — only `run` and `regenerate` do — so
    // what the block reads is the whole of what the command honours.
    //
    // Deliberately partial: a command absent here keeps the old global
    // behaviour. A WRONG ENTRY REFUSES A FLAG THAT WORKS, which is worse
    // than the silence it replaces, so only the commands whose flag use is
    // self-contained are listed.
    // `connectors` reads one flag and nothing else: the site generator asks
    // for JSON, Marc asks for the table.
    "connectors": ["--json"],
    "align": ["--all", "--backbone"],
    "mtz": ["--grid"],
    "rama": ["--outliers"],
    "omit": ["--sigma"],
    "density": ["--ao", "--resolution", "--samples", "--sigma"],
    "pathtrace": ["--bounces", "--denoise", "--samples"],
    "raymarch": ["--ao", "--lighting", "--material", "--samples"],
    // `--annotate` and `--offline` as `run` reads them: see
    // `AnnotationSource`.
    "render": ["--ground", "--preset", "--annotate", "--offline"],
    "fetch": ["--air-gap", "--endpoint", "--offline", "--out"],
    "plan": ["--model", "--offline"],
    "constrain": ["--print"],
    // `parse --as-typed` asks what the COMMAND BAR would do with the
    // sentence, not what the parser does. See the `parse` case.
    "parse": ["--as-typed"],
    "corpus": ["--out"],
]

/// Refuses an unrecognised `--flag` rather than ignoring it.
@MainActor
func checkFlags(command: String? = nil) {
    // A flag this BUILD does not know at all, and then a flag this COMMAND
    // does not read. The two messages differ because the remedies differ:
    // one is a typo, the other is the right flag on the wrong subcommand.
    // **`--help` AND `--version` BELONG TO EVERY COMMAND.** The first
    // version of this check left them out and `gawp-cli run --help` exited
    // 2 — caught immediately by `HelpAndErrorTests`, which asserts all
    // twenty-five subcommands answer `--help` with status 0. A usage check
    // that refuses the request for usage is the worst possible one.
    let universal: Set<String> = ["--help", "--version"]
    if let command, let accepted = commandFlags[command] {
        let misplaced = CommandLine.arguments.dropFirst().filter {
            $0.hasPrefix("--") && knownFlags.contains($0)
                && !accepted.contains($0) && !universal.contains($0)
        }
        for flag in misplaced {
            print("\(flag) is not read by `\(command)`, so it would have no "
                  + "effect. It belongs to another subcommand; `gawp-cli "
                  + "--help` lists them.", to: &stdErr)
        }
        if !misplaced.isEmpty { exit(2) }
    }
    let unknown = CommandLine.arguments.dropFirst().filter {
        $0.hasPrefix("--") && !knownFlags.contains($0)
    }
    guard !unknown.isEmpty else { return }
    // Nearest known flag by edit distance, because the whole point is that
    // these are typos and a user wants to be told which one they meant.
    func distance(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        var row = Array(0...y.count)
        for i in 1...x.count {
            var next = [i] + [Int](repeating: 0, count: y.count)
            for j in 1...y.count {
                next[j] = x[i-1] == y[j-1] ? row[j-1]
                    : min(row[j-1], row[j], next[j-1]) + 1
            }
            row = next
        }
        return row[y.count]
    }
    for flag in unknown {
        let near = knownFlags.map { ($0, distance(flag, $0)) }
            .filter { $0.1 <= 3 }.sorted { $0.1 < $1.1 }.first?.0
        print("unknown flag \(flag)"
              + (near.map { " — did you mean \($0)?" } ?? ""), to: &stdErr)
    }
    exit(2)
}

/// Why the usage text is being printed, which decides the exit code.
///
/// **ONE FUNCTION WAS SERVING THREE CASES WITH ONE EXIT CODE, and two of
/// them were wrong.** `exit(args.isEmpty ? 1 : 0)` gave 0 to every
/// invocation that had a command word — including `gawp-cli nosuchcommand`
/// and `gawp-cli compare a b` with an argument missing. A typo'd command
/// REPORTED SUCCESS, so no script calling this tool could detect misuse:
///
///     gawp-cli nosuchthing && echo "ok"      → ok
///
/// The 0 was deliberate for `--help`, which is not an error. It was never
/// meant for the other two, and they shared the function.
enum UsageReason {
    /// `gawp-cli <cmd> --help` — a successful request for help.
    case helpRequested
    /// A command that does not exist, or one missing its arguments.
    case misuse
}

func usage(_ why: UsageReason = .misuse) -> Never {
    print("""
    gawp-cli — GAWP spec \(GAWPGrammar.specVersion)

      canon <statement>        canonicalise one statement
      parse <statement>        print the parsed AST
      run <file.gawp>          parse a script (use --dry-run to print canonical text)
      map <file.ccp4> [sigma]  a map's grid, σ basis, and what a contour resolves to
      diff <file.gawp>         show where round-trip differs from the source
      validate                 read statements on stdin, verify each is canonical
      convert <file.pml>       translate a PyMOL script to canonical GAWP
      automaton [out.json]     export the decoding automaton (LLM.md §2)
      constrain [n]            sample n parser-constrained statements (task 3.1)
      allowed <prefix…>        words that may legally follow a prefix
      generate [n=10k] [out]   generator ① with a diversity report (task 3.2)
      cif <file.cif|.bcif>     parse a structure and report what was read
      fetch <src> <accession>  fetch through the audited path (--air-gap, --out)
      plan "<request>"         plan a multi-step figure (needs the planner model)
      translate "<English>"    freeform English to a canonical statement, run nothing
      suggestion-guard         request<tab>suggestion lines on stdin: which would be offered
      typed <line> [<line>…]   what the command bar does with lines typed in order
      parity <app> <cli>       compare two script reports, fail on divergence
      select <file> <phrase>   resolve a selection against a structure
      count <file> <phrase>    how many — in the unit the noun asks about
      write <in> <phrase> <out.pdb|out.cif>   coordinates of a selection
      mutate <in> <n> <chain> <to> [out]      mutate one residue
      align <mobile> <ref>     superpose without moving coordinates (GRAMMAR.md §9)
      resolve <cif> <sifts>    map chains to UniProt, offline (DATASOURCES.md §1.4)
      connectors [--json]      list connectors with their egress class and licence
      grammar                  every verb with a working example, as JSON
      compare <a> <b> <phrase> align two structures and run a §9.2 comparison
      dssp <file>              secondary structure from coordinates alone
      sasa <file>              solvent-accessible surface area
      measure <file> <kind> <A> [<B>]   §3 measurement with frozen criteria
      regenerate <figure.png|.svg> [<out>]  rebuild a figure from its metadata
      palette                  print the OKLCH palette (STYLE.md §1)
      ramps                    print every ramp with its legend (STYLE.md §4)
      bench [atoms]            measure the RENDERER.md §9 raster line
      bonds <file>             infer connectivity and report valences
      component <file.cif>     a dictionary entry: MW, TPSA, cLogP, atoms, bonds
      matrix <file>            a PAE matrix (.json) or RSRZ per residue (.xml)
      ask <file> [question]    facts about a structure, each with its source
      contacts <file>          the ligand contact table: kinds, atoms, distances
      ligands <file>           which ligand the card opens on, and why
                               --depict <out.json> writes its 2-D layout

      -- figures (Phase 4) --
      render <cif> <out.png> <statement…>   one-shot raster figure
      raymarch <cif> <out.png> surface by raymarching (task 4.1)
                               --material/--lighting name a §6 preset
      pathtrace <cif> <out.png>  tier C path trace (task 4.13)
      movie-info <file.mp4>    what a movie `run` wrote holds: frames, size,
                               how much moves; --frame N --out writes one
      density <cif> <out.png>  Gaussian density map and contour (task 4.3)
      omit <cif> <out.png>     omit-map difference contours (task 4.5)
      honesty <cif>            model-honesty flags from the file (task 4.9)
      mtz <file.mtz>           read an MTZ, state the columns, transform
      rama <cif>               Ramachandran outliers (task 4.7)

      -- model and corpus (Phase 3) --
      corpus [n=250k] [out]    generator ② from real structures
      grounded [n=20k] [out]   generator ③, grounded in a structure
      ambiguity [n=30k] [out]  ambiguous + 20k multi-turn pairs (task 3.5)
      pymol-corpus [n] [out]   SYNTHESISE n PyMOL-idiom scripts, convert
      mask-server [port]       constrained-decoding mask service (task 3.1)
      eval <predictions.jsonl> score predictions against the grammar
      viability <statement>    the mask's verdict on each prefix
      --version
    """)
    // 2 for misuse, which is the convention and what a shell script tests.
    // 0 only when help was asked for.
    exit(why == .helpRequested ? 0 : 2)
}

guard let cmd = args.first else { usage() }
// `gawp-cli --help` with no subcommand is a help request too, not a misuse:
// it is the first thing anyone types, and answering it with exit 2 tells a
// script the tool failed.
if cmd == "--help" || cmd == "-h" { usage(.helpRequested) }
let rest = Array(args.dropFirst())

// Before anything runs: a misspelled flag must not become a silent default,
// and a flag the chosen subcommand does not read must not become one either.
checkFlags(command: cmd)

// `--help` ON ANY SUBCOMMAND, HANDLED ONCE.
//
// BUILD.md 1.15's acceptance is "each has `--help` and a test". Ten of
// twenty-nine responded. The other nineteen read `--help` as an ARGUMENT:
//
//   gawp-cli canon --help  → error: "--help" is not one of the 19 verbs
//   gawp-cli cif --help    → error: Error Domain=NSCocoaErrorDomain Code=260
//                            "The file “--help” couldn’t be opened …"
//                            UserInfo={NSFilePath=/Users/…/GAWP/--help, …}
//
// The second is the worse of the two twice over: a raw `NSError` with an
// absolute path, from a tool whose design is careful about what leaves the
// machine, in answer to the one flag a user types when they are already
// lost.
//
// Handled here rather than in twenty-nine places, because nineteen of them
// would have stayed missing.
if rest.contains("--help") {
    // `usage(_:)` is `-> Never` and decides its own exit code: 0 for a help
    // request, 2 for misuse. It used to end `exit(args.isEmpty ? 1 : 0)`,
    // which gave 0 to every invocation carrying a command word -- including
    // an unknown command and one missing its arguments. My `exit(0)` after
    // this call was unreachable and
    // the compiler said so; removing it leaves the exit code decided in one
    // place rather than two that could disagree.
    usage(.helpRequested)
}

do {
    switch cmd {
    case "--version":
        print("gawp-cli — GAWP spec \(GAWPGrammar.specVersion)")

    case "canon":
        // **THE NOTE IS PRINTED, NOT JUST RECORDED.** Marc's
        // `default-not-refusal` ruling has three parts — a default, a
        // canonical form that records it, and the user being TOLD — and for
        // a day the third was a field on `Statement` that only
        // `SuppliedDefaultsTests` ever read. Six defaults were supplied,
        // the tests asserted the note existed, and NO USER COULD EVER SEE
        // ONE: not from `canon`, not from a script run, not in the app.
        //
        // That is this repository's commonest defect wearing its own
        // ruling's clothes, and it was found by asking who reads the field
        // rather than whether the tests pass.
        let canonical = try Canon.parse(rest.joined(separator: " "))
        print(canonical.render())
        for note in canonical.supplied {
            FileHandle.standardError.write(Data("note      \(note)\n".utf8))
        }

    case "parse":
        // **`--as-typed` ASKS WHAT THE COMMAND BAR WOULD DO**, which is not
        // always what the parser does.
        //
        // Two sentences are resolved by `CommandLayer` before the parser
        // ever sees them, because neither can be ONE statement: `show only
        // the ligand` is a hide and a show, and `zoom in` is relative to a
        // camera a file does not have. `gawp-cli parse` refuses both, which
        // is correct for a file and wrong as a measure of what GAWP
        // understands — and `scripts/language-coverage.sh` was measuring
        // exactly that, so the published coverage number UNDERSTATED the
        // app by every sentence of those two shapes.
        //
        // The nominal camera is 40 Å: a relative zoom has to be relative to
        // something, and the number does not matter to the question being
        // asked, which is whether the sentence has a meaning at all.
        if rest.first == "--as-typed" {
            let said = rest.dropFirst().joined(separator: " ")
            // **AN ACTION IS SOMETHING THE COMMAND BAR DOES**, and this
            // flag asks what the command bar does. `undo`, `pan left` and
            // `show the sequence` are answered before the parser and write
            // no statement, so `compile` has nothing to say about them and
            // this reported them as refusals — which is how
            // `language-coverage.sh` came to count `show the sequence` dead
            // on the day it was built.
            //
            // The same error this evening started with: measuring one
            // binary and publishing the number as if it were about the
            // other. There is no `render` line because there is no
            // statement; the harness reads `action` and counts it
            // understood.
            if let action = CommandLayer.typedAction(said) {
                print("action    \(said) — \(describe(action))")
                exit(0)
            }
            let echo = CommandLayer.compile(said, cameraDistance: 40)
            if case .answered(let text)? = echo.problem {
                // `help` is an answer, not a failure. Reported as one here
                // too, or `scripts/language-coverage.sh` would count it
                // among the sentences GAWP does not understand.
                print(text)
                exit(0)
            }
            if let p = echo.problem {
                print("error: \(p)", to: &stdErr)
                exit(1)
            }
            for line in echo.lines { print("render    \(line)") }
            exit(0)
        }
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
        _ = path
        // With the scripts it names in their place: `ScriptInclusion`.
        let text = try expandedScriptText(path: path)
        let script = try Script.parse(text)
        if rest.contains("--dry-run") { print(script.text) }
        print("ok — \(script.statements.count) statements, locale \(script.locale.rawValue), "
              + "\(script.statements.filter(\.isFrozen).count) frozen", to: &stdErr)

        // **WHAT THIS RUN ASSUMED, SAID ON EVERY RUN.**
        //
        // Marc's `default-not-refusal` ruling is a default, a canonical form
        // that records it, AND the user being told. For a day the third part
        // was a field only `SuppliedDefaultsTests` read: `rotate 180
        // degrees` silently became a turn about y on every path, and the
        // script — which §1 calls the state — carried the assumption with
        // nothing said.
        //
        // Printed with the LINE NUMBER, because a script is read as a file:
        // "the interface was not qualified" is useless without knowing which
        // of nine selections it was about.
        for (n, st) in script.statements.enumerated() where !st.supplied.isEmpty {
            for note in st.supplied {
                print("note      line \(n + 1): \(note)", to: &stdErr)
            }
        }

        // **WHAT THIS RUN WILL NOT APPLY, SAID ON EVERY RUN.**
        //
        // These notices used to live inside `executeScript`, which runs only
        // when a figure is written, so `gawp-cli run spin.gawp` answered
        // "ok — 2 statements" and said nothing about the `spin` a still
        // figure cannot do. Checking a script WITHOUT an export is the
        // common case and it was the silent one. Here, right after the line
        // every `run` reaches, whatever flags follow.
        // **`--at-seconds` MAKES A STILL OF A MOVING THING**, so the
        // notice that a still cannot spin would be false for this run.
        // See `CameraSpin.swift` for why the flag exists.
        let atSeconds = flagValue("--at-seconds").flatMap(Double.init)
        if flagValue("--at-seconds") != nil, atSeconds == nil {
            print("--at-seconds takes a number of seconds: `--at-seconds 2`",
                  to: &stdErr)
            exit(2)
        }
        for line in UnappliedStatements.lines(
                UnappliedStatements.forStill(statements: script.statements,
                                             animating: atSeconds != nil)) {
            print(line, to: &stdErr)
        }
        // **AND A FRAME SCOPE v1 DOES NOT APPLY.** Same place and same
        // reason as the block above: this is the run someone makes to find
        // out whether a script is sound, and it was silent about a clause
        // that changes what the figure claims to be of.
        for line in UnappliedStatements.lines(
                UnappliedStatements.forFrameScope(statements: script.statements)) {
            print(line, to: &stdErr)
        }

        // **AND WHAT EXECUTION WILL REFUSE.** `UnknownClause` is the rule
        // both the app and `executeScript` apply before a statement runs: a
        // `with <something>` GAWP neither draws nor computes is refused,
        // because applied as written it styles everything. A plain `run`
        // never asked it, so
        //
        //     $ gawp-cli run banana.gawp
        //     ok — 2 statements, locale en-GB, 0 frozen
        //
        // for a script whose second line the same binary refuses the moment
        // `--export` is added. The check that needs no figure is the one
        // people run to find out whether a script is sound.
        for st in script.statements {
            if let why = UnknownClause.refusal(for: st) {
                let tag = st.verb.rawValue.padding(
                    toLength: max(9, st.verb.rawValue.count),
                    withPad: " ", startingAt: 0)
                print("\(tag) not applied — `\(st.render())` — \(why)",
                      to: &stdErr)
            }
        }

        // **AND WHAT RESOLVED TO NOTHING**, which was the other silence.
        // Marc's ruling of 2026-11-26.
        //
        //     $ gawp-cli run dead.gawp
        //     ok — 5 statements, locale en-GB, 0 frozen
        //
        // for a script in which three of the five selected no atoms. "ok"
        // and a count, for a figure that did not change — the same shape as
        // the `spin` silence immediately above, and fable measured it as
        // the largest band in the language: 21.4% of 323 plausible
        // sentences parsed and then did nothing.
        //
        // This needs the STRUCTURE, which a plain `run` does not otherwise
        // load. It is one read of a committed fixture, and a script whose
        // `load` names something unfindable says nothing here rather than
        // guessing — `executeScript` reports that case itself.
        if let name = script.statements.first(where: { $0.verb == .load })?
                .object?.text,
           let url = locateStructure(name),
           var s = try? StructureFile.read(contentsOf: url) {
            // The motifs the export would have fetched: see
            // `AnnotationSource`. Nothing is printed here — this engine
            // only answers for the report, and the export says it.
            _ = AnnotationSource.annotate(&s, at: url)
            // **WITH ITS NAMED COLOURS WRITTEN OUT**, for this pass
            // only. It resolves every statement's object before the
            // script runs, and said nothing in the structure was called
            // `sky` about a line that went on to paint it. The run
            // itself is handed the script as written: it writes the
            // colour out statement by statement, and reports each line
            // in the author's words, as the app does.
            let script = NamedColour.resolved(script).script
            // And under the names the script gives it, which hold for
            // the whole script: see `MutationDispatch.effective`.
            s = MutationDispatch.apply(
                MutationDispatch.renamings(in: script.statements),
                to: s).structure
            // **AND THE MAP THE SCRIPT LOADS, 2026-12-19 — the third time
            // this report has not known something the run did.**
            //
            // The pronoun was replayed here because `run` answered *nothing
            // in this structure is called 'it'* for a sentence GAWP had
            // composed; the bound names on 2026-12-18 because it said
            // *nothing is called 'the site'* beside a `colour` line that had
            // just coloured 31 atoms. Same shape again: `select residues not
            // well supported by density` reported **'needs a density map,
            // and none is loaded'** for a script whose SECOND line loads
            // one, because this engine read a fresh structure whose
            // `rsccByResidue` is nil.
            //
            // The verdict was not wrong — with 1CRN's calculated map every
            // residue IS well supported, so the selection is empty — but the
            // REASON was, and it sent the author to load a map they had
            // already loaded. R2: a loud wrong answer is the one to fix.
            //
            // MTZ is left out on purpose: its route to a map runs through
            // `mapFromMTZ` and the executor's own sharpening setting, and a
            // report that guessed at either would be the second source this
            // comment is about. Where the map cannot be read here, the
            // notice is dropped rather than asserted — see below.
            var mapWasLoadedByScript = false
            for st in script.statements where st.verb == .load {
                guard let obj = st.object?.text else { continue }
                let ext = (obj as NSString).pathExtension.lowercased()
                guard ["mtz", "ccp4", "map", "mrc"].contains(ext) else {
                    continue
                }
                mapWasLoadedByScript = true
                guard ext != "mtz", let mapURL = locateStructure(obj),
                      let volume = try? MapReader().read(contentsOf: mapURL)
                else { continue }
                s.annotateRSCC(from: volume, named: obj)
            }
            let engine = SelectionEngine(structure: s)
            // What `it` refers to, as the script walks forward. Nil until
            // something is selected, which is what makes the refusal for a
            // pronoun with no antecedent reachable.
            var pronoun: Selection?
            // What `select` set, which is what `the selection` names. Kept
            // apart from `pronoun` deliberately; see the binding below.
            var selection: Selection?
            // **AND THE NAMES, 2026-12-18.** The pronoun below carries
            // forward and `call that <name>` did not, so `run` printed
            // *"nothing in this structure is called 'the site'"* beside a
            // `colour` line that had just coloured 31 atoms — a report
            // false in exactly the case it matters, which §14 calls worse
            // than silence beside `unalign`. `ScriptNames` is the walk
            // `SceneState` and `Planner` were already each doing.
            let bound = ScriptNames.bound(in: script.statements)
            // **AND A NAME INSIDE A FILTER, 2026-12-29.** `ScriptNames`
            // answers `show the site`; `count atoms in the site` names the
            // site inside a clause, where only the engine looks, so this
            // reporter printed "nothing in this structure is called 'the
            // site'" above the count that had just counted it. The names
            // are bound as atoms, at the point `call that …` gave them —
            // the same walk as `ScriptContext`, kept incremental here
            // because a 1,500-line script cannot afford it per statement.
            var givenNames: [String: Selection] = [:]
            // What the hides so far have left in the figure, for a phrase
            // that asks (`select the visible atoms`). The rules are
            // `SceneState.onShow`'s; this walk is incremental and that
            // one is not, which is the only reason they are two.
            var onShowNow = [Bool](repeating: true, count: s.atomCount)
            var cursor = 0
            let loadedNames = Set(script.statements
                .filter { $0.verb == .load }
                .compactMap { $0.object?.text }
                .map { (($0 as NSString).lastPathComponent as NSString)
                    .deletingPathExtension.lowercased() })
            for line in UnappliedStatements.lines(
                    UnappliedStatements.forEmptyResolution(
                        statements: script.statements,
                        // The opening look is applied by the executor and
                        // is not in the file, so this report never saw it:
                        // `hide the sticks of the small molecules` was
                        // called NOT APPLIED beside a figure that had
                        // lost them. The same call the executor makes.
                        defaults: { horizon in
                            Defaults.scriptLines(
                                chainCount: LoadDefaults.polymerChainCount(s),
                                isPredicted: LoadDefaults.looksPredicted(s),
                                subject: LoadDefaults.polymerSubject(s),
                                hasSmallMolecules:
                                    LoadDefaults.hasSmallMolecules(s),
                                hasMetals: LoadDefaults.hasMetals(s),
                                hasWater: LoadDefaults.hasWater(s),
                                hasBasePairs: LoadDefaults.hasBasePairs(s),
                                notOverwriting: horizon
                            ).emit.compactMap { try? Canon.parse($0) }
                        },
                        // Whether taking `b` out of `a` leaves fewer
                        // atoms. A phrase this engine cannot resolve — a
                        // name the script gave — is taken on trust.
                        overlaps: { a, b in
                            guard let whole = (try? Canon.parse(
                                      "select \(a)"))?.object,
                                  let rest = (try? Canon.parse("select "
                                      + SceneState.excluding(b, from: a)))?
                                      .object,
                                  let w = try? engine.resolve(whole),
                                  let r = try? engine.resolve(rest)
                            else { return true }
                            return r.count < w.count
                        },
                        // **THE PRONOUN CARRIES FORWARD**, so the sentences
                        // the parser itself writes — `select atoms not in it`
                        // from `invert the selection` — resolve here exactly
                        // as the user meant them. Without it, `run` answered
                        // "nothing in this structure is called 'it'" for a
                        // sentence GAWP had composed.
                        //
                        // The selection travels, not the phrase: a chain of
                        // two (`invert`, then `expand … by 4 Å`) needs the
                        // ATOMS the first one came to, and re-resolving its
                        // phrase would need the antecedent before it.
                        resolve: { st, object, record in
                            if let at = script.statements[cursor...]
                                .firstIndex(of: st) {
                                for earlier in script.statements[cursor..<at] {
                                    // What is on show starts again at a
                                    // `use the opening look`.
                                    if OpeningLookStatement.names(earlier) {
                                        onShowNow = [Bool](
                                            repeating: true,
                                            count: s.atomCount)
                                    }
                                    guard earlier.verb == .call else {
                                        continue
                                    }
                                    if let name = earlier.object?.text,
                                       let pronoun {
                                        givenNames[name.lowercased()] = pronoun
                                    }
                                }
                                cursor = at + 1
                            }
                            // **ANOTHER STRUCTURE THIS SCRIPT LOADED IS NOT
                            // A SELECTION IN THIS ONE.** `hide 1ubq` hid all
                            // 660 of its atoms — `1ubq: hide 1ubq → 660
                            // atoms`, three lines below — while this
                            // reporter, which resolves against the first
                            // structure only, printed "nothing in this
                            // structure is called '1ubq'" above it.
                            if loadedNames.contains(object.text.lowercased()) {
                                return .count(1)
                            }
                            do {
                                // **NIL BINDS NOTHING.** Binding an empty
                                // selection instead would make `it` resolve
                                // to zero atoms and report "selects no
                                // atoms", hiding the one message that says
                                // what `it` means.
                                var bound0 = pronoun.map {
                                    engine.binding(pronounsTo: $0)
                                } ?? engine
                                // **AND `the selection` IS A SECOND CHAIN,
                                // FED ONLY BY `select` — Marc's ruling of
                                // 2026-12-24.**
                                //
                                // `pronoun` above is the ANTECEDENT: it is
                                // reassigned after every statement that
                                // resolves, `show` and `colour` included.
                                // Binding this word to it would make `invert
                                // the selection` invert whatever was last
                                // coloured, which is the defect the ruling
                                // was about — so it is bound from
                                // `selection`, which only a `select`
                                // statement sets, and left unbound until one
                                // does.
                                if let selection {
                                    bound0 = bound0.binding(selectionTo: selection)
                                }
                                for (name, atoms) in givenNames {
                                    bound0.named[name] = atoms
                                }
                                // **AND THE STATEMENT'S OWN RECORD ANSWERS
                                // WHERE THE RESOLVER REFUSES** — §6, so this
                                // report agrees with the figure the same
                                // script produces.
                                // A NAME STANDS FOR THE PHRASE IT BOUND,
                                // so the static walk resolves what the
                                // running script would have.
                                let asked = ScriptNames.phrase(
                                    for: object.text, in: bound)
                                    .flatMap { try? Canon.parse(
                                        "select " + $0).object } ?? object
                                if SelectionEngine.mentionsVisibility(
                                    asked.text) {
                                    bound0.onShow = Selection(
                                        universe: s.atomCount,
                                        atoms: (0..<s.atomCount).lazy
                                            .filter { onShowNow[$0] })
                                }
                                let sel = try bound0.resolve(
                                    asked, honouringRecord: record)
                                pronoun = sel
                                if st.verb == .select { selection = sel }
                                if st.verb == .hide {
                                    for i in 0..<s.atomCount
                                    where sel.contains(i) {
                                        onShowNow[i] = false
                                    }
                                } else if st.verb == .show,
                                          !SceneState.isFigureStatement(st) {
                                    for i in 0..<s.atomCount
                                    where sel.contains(i) {
                                        onShowNow[i] = true
                                    }
                                }
                                return .count(sel.count)
                            } catch let e as SelectionError {
                                return .refused(e.description)
                            } catch {
                                return .count(1)   // not this check's business
                            }
                        })) {
                // **A REASON THIS REPORT CANNOT STAND BEHIND IS NOT
                // PRINTED.** When the script loads a map that was not read
                // here — an MTZ, whose route runs through the executor's own
                // sharpening setting — the engine has no correlation, and
                // `needsDensityMap` would assert *none is loaded* about a
                // script that loads one. Silence is the honest half of that
                // pair: the figure's own run reports the true outcome, and
                // §6 prefers no claim to a false one.
                if mapWasLoadedByScript,
                   line.contains("needs a density map, and none is loaded") {
                    continue
                }
                print(line, to: &stdErr)
            }
        }

        // `BUILD.md` §7's Phase 4 demo: `run <script> --export nature-single`.
        //
        // The flag plans a real export rather than printing a reassurance. It
        // reports the figure's own background (`STYLE.md` §7), the hybrid
        // layer split (§8), and the provenance that will be embedded
        // (`GRAMMAR.md` §11) — and it REFUSES when a label would be
        // illegible, because §8's whole argument is that a 4 pt label is
        // wasted work and a warning clicked through at the end of an
        // afternoon is barely better than no check.
        // `--out` WITHOUT `--export` WROTE NOTHING AND SAID NOTHING.
        //
        // `run script.gawp --out figure.png` exited 0 and produced no file. A
        // user naming an output path and getting silent success is the same
        // shape as the dropped statements: the command agreed and did not do
        // it.
        //
        // Refused rather than guessing a preset, because the preset decides
        // the physical size and dpi of a figure someone will submit — picking
        // one for them is exactly the kind of invisible decision §8 exists to
        // stop.
        // THE SCRIPT MAY NAME THE PRESET ITSELF.
        //
        // STYLE.md §8 writes `export as a Nature single column`, and once
        // that parsed, this refusal became false in exactly the case it
        // mattered: the script HAD given a preset and the message said none
        // was given. §1 makes the script the state, so the script's own
        // statement wins and `--export` is the override.
        var scriptPreset: String?
        // **AND IT MAY NAME THE SIZE IN PIXELS INSTEAD — 2026-12-31.**
        // `export at 1024x768` with no journal page is the author choosing
        // the page. See `PixelPage`. A `--export` flag still overrides it,
        // as it overrides a preset the script names.
        var scriptPixels: PixelPage.Size?
        if let text = try? String(contentsOfFile: path, encoding: .utf8),
           let parsed = try? Script.parse(text) {
            // **NOT ON `--dry-run`, which asks for the canonical text and
            // nothing else** — the second time this command has had to be
            // told so; the first is recorded further down. Once a size in
            // pixels became a page, `run fixtures/figure3.gawp --dry-run`
            // wrote `fixtures/figure3.png` beside the fixture and printed
            // the figure's size into the text it was asked for, so the
            // saved script no longer parsed. The phase-1 audit's
            // save/load/save check said so. A journal page named by the
            // script did the same before that and nothing had asked.
            let dry = rest.contains("--dry-run")
            if !rest.contains("--export"), !dry {
                scriptPixels = PixelPage.asked(in: parsed.statements)
            }
            // In either spelling — `as a …` or `for …`. See
            // `PixelPage.journalPage`.
            for st in parsed.statements where !dry {
                if let page = PixelPage.journalPage(namedBy: st) {
                    scriptPreset = page
                }
            }
            // **A MOVIE HAS NO JOURNAL PAGE.** A figure with no page is
            // refused, because the page decides its width in print. A
            // movie is never printed, so one that names no size gets
            // the ordinary one, and is told.
            if !dry, !rest.contains("--export"), scriptPreset == nil,
               scriptPixels == nil,
               SpinMovie.plan(in: parsed.statements) != nil {
                scriptPixels = SpinMovie.defaultSize
                print("export    the script names no size for its movie, "
                      + "so it is \(SpinMovie.defaultSize.width) by "
                      + "\(SpinMovie.defaultSize.height). `export a spin "
                      + "movie at 1920x1080` names one.")
            }
        }
        if rest.contains("--out"), !rest.contains("--export"),
           scriptPreset == nil, scriptPixels == nil {
            print("""
                --out names a file but no --export preset was given, so there \
                is nothing to write it from.

                  gawp-cli run \(path) --export nature-single-column \
                --out <file>

                The preset decides the figure's physical width and dpi, so \
                GAWP will not choose one for you.
                """, to: &stdErr)
            exit(2)
        }

        // The flag overrides the script, and says so when it does — a
        // figure exported at a size its own script does not state would be
        // the §8 invisible decision in reverse.
        // `rest` is a `let`, so the preset is spliced into a local copy
        // rather than mutated in place.
        var args = rest
        if let p = scriptPreset {
            if rest.contains("--export") {
                print("export    the script says `as a \(p)` and --export "
                      + "overrides it; the flag wins", to: &stdErr)
            } else {
                args.append("--export")
                args.append(p)
            }
        } else if scriptPixels != nil {
            // A page for the type to be set against; its width is not
            // used. The plan below is resized to the script's pixels.
            args.append("--export")
            args.append(JournalPreset.natureSingle.rawValue)
        }

        // **A SCRIPT THAT ASKS FOR ATOMS AND NO PICTURE**, 2026-12-31.
        // `export chain I as pdb` and nothing else: no page is needed,
        // because nothing is drawn, and none is asked for. Before this
        // the run printed `ok` and wrote nothing — or, given a page,
        // wrote a PNG of the whole figure and no coordinates.
        let atomsOnly = !args.contains("--export")
            && !rest.contains("--dry-run")
            && script.statements.contains { CoordinateExport.ask($0) != nil }
            && ImpliedExport.path(for: script, scriptAt: path) == nil
        if atomsOnly {
            let request = ExportRequest(
                preset: .natureSingle,
                composedWidthMillimetres:
                    JournalPreset.natureSingle.widthMillimetres,
                labelPoints: [], dpi: nil, contents: [.cartoon])
            // Names the coordinate files and is never itself written.
            let beside = (path as NSString).deletingPathExtension + ".png"
            try executeScript(script, to: flagValue("--out") ?? beside,
                              plan: try Exporter.plan(request),
                              preset: .natureSingle,
                              figure: FigureAppearance(),
                              stamp: ScriptStamp(locale: script.locale,
                                                 authoredWith: nil),
                              atomsOnly: true)
        } else if let i = args.firstIndex(of: "--export") {
            // `args` THROUGHOUT, not `rest`. I appended the script's preset
            // to a local copy and then matched against the original, so the
            // preset was found by index and read from the wrong array —
            // which is how the end-to-end test produced nothing at all while
            // every parse test passed.
            //
            // The preset from a script is spelled as §8 spells it ("Nature
            // single column") and the flag form is hyphenated
            // ("nature-single-column"), so both spellings are accepted here.
            let wanted = args[i + 1].lowercased()
                .replacingOccurrences(of: " ", with: "-")
            guard i + 1 < args.count,
                  let preset = JournalPreset.allCases.first(where: {
                      $0.rawValue.lowercased()
                          .replacingOccurrences(of: " ", with: "-")
                          .hasPrefix(wanted)
                  })
            else {
                let names = JournalPreset.allCases.map {
                    $0.rawValue.lowercased()
                        .replacingOccurrences(of: " ", with: "-")
                }
                print("unknown export preset; try one of: "
                      + names.joined(separator: ", "), to: &stdErr)
                exit(2)
            }

            var figure = FigureAppearance()
            // Journals want white, and §7 makes the ground the FIGURE's
            // property — so it is composed white and exports white, with the
            // app's dark chrome never entering the file.
            //
            // **`--ground` IS REFUSED HERE, AND I TRIED HONOURING IT FIRST.**
            //
            // It was read by `render` and ignored by `run`: the allowlist
            // admitting a flag is GLOBAL while the code honouring it is
            // PER-COMMAND, the same shape as `--dpi`. So I wired it, watched
            // the pixels go from 75% rgb(255,255,255) to 75% rgb(13,13,13),
            // then asked `regenerate` what it made of the result.
            //
            // **IT CAME BACK WHITE.** A figure carries its own script so a
            // reviewer can reproduce it, and `FigureProvenance` carries the
            // script, the stamp, the application and the date — not the
            // ground. A flag that changes the figure and not the script
            // breaks the one promise §3 makes about a GAWP figure, and
            // breaks it silently: the regeneration succeeds, and differs.
            //
            // The grammar cannot say it either: `colour the background
            // black` parses and resolves to nothing, because `the
            // background` is not a selection. There is no spelling that
            // keeps the figure reproducible, so refusing is the honest
            // answer until the language gains one.
            figure.background = "white"
            // **`--material` IS REFUSED TOO, FOR THE OPPOSITE REASON.**
            //
            // It has the same per-command gap — `--material clay` and
            // `--material metal` produce BYTE-IDENTICAL figures from `run`,
            // because only `raymarch` reads it. But where `--ground` has no
            // spelling in the language, this one does: the material is a
            // decoration on a `show`, so `show the protein as cartoon in
            // waxy deep blue` sets it and `in metallic deep blue` sets the
            // other, with specular 0.25 and 0.90 respectively.
            //
            // So the figure can carry its own material and stay
            // reproducible, and the flag is not needed here — it is needed
            // on `raymarch`, which renders without a script. Naming the
            // sentence form in the refusal is the point: a user who typed
            // the flag wants the material, and the message should leave them
            // able to get it.
            if flagValue("--material") != nil {
                print("material  --material is not available on `run`: the "
                      + "material belongs to the figure's script, so it is "
                      + "written as a decoration — `show the protein as "
                      + "cartoon in waxy deep blue`. That way the figure "
                      + "still reproduces from the script embedded in it. "
                      + "`gawp-cli raymarch` takes --material.", to: &stdErr)
                exit(2)
            }
            if flagValue("--ground") != nil {
                // **THIS MESSAGE SAID THE SCRIPT COULD NOT SAY ITS
                // GROUND, AND THAT STOPPED BEING TRUE.**
                //
                // It was written on 2026-11-24, when the refusal was the
                // whole answer: `colour the background in black` parsed and
                // resolved to nothing, so the flag was refused and the
                // language gap recorded in GRAMMAR.md as an open item for
                // the author. The noun was given a ground some time after
                // that, and nothing came back to this message — so for
                // weeks the refusal has told users a falsehood about the
                // tool they are holding, and told it in the one place they
                // look when they want the feature.
                //
                // Verified before rewriting rather than assumed: the
                // statement reports `ground black · #000000` and the
                // exported corner pixels of a black and a white ground
                // differ, so it reaches the figure and not just the log.
                //
                // Named the way `--material` above names its sentence,
                // because a user who typed the flag wants the ground and
                // the message should leave them able to get it.
                print("ground    --ground is not available on `run`: the "
                      + "ground belongs to the figure's script, so it is "
                      + "written as a statement — `colour the background "
                      + "in black`. That way the figure still reproduces "
                      + "from the script embedded in it. Journals want "
                      + "white, which is what an unset ground writes. "
                      + "`gawp-cli render` takes --ground and makes no "
                      + "reproducibility claim.", to: &stdErr)
                exit(2)
            }

            // The figure is composed at the preset's own width here, so
            // nothing is scaled and no label is silently shrunk. A composed
            // width wider than the column is where §8's check earns its
            // keep, and `ExportTests` covers that case.
            let labels = script.statements.contains { $0.verb == .label }
                ? [7.0] : []
            // **`export the figure at 300 dpi` — THE SCRIPT'S OWN
            // RESOLUTION, and it beats the flag.**
            //
            // One of Fable's eleven sentences, and the refusal was oddly
            // precise: `export the figure at 1200x900` parsed and `at 300
            // dpi` came back *Expected end of statement, found "dpi"*, so
            // the construction looked built. §1 makes the script the state,
            // and a figure printed at a resolution only a flag knows is a
            // figure that does not reproduce from its own provenance —
            // which is the same argument that keeps `--ground` refused.
            //
            // So the script wins over `--dpi` and says so. `--dpi` is kept
            // because it is what makes `ExportError.dpiBelowPreset`
            // reachable at all, and because a one-off higher-resolution
            // render of someone else's script is a reasonable thing to want.
            let scriptDPI = script.statements.compactMap { st -> Int? in
                guard st.verb == .export else { return nil }
                return st.modifiers
                    .first(where: { $0.kind == .atResolution })?
                    .operands.first.flatMap(Int.init)
            }.last
            let flagDPI = Int(flagValue("--dpi") ?? "")
            if let scriptDPI, let flagDPI, scriptDPI != flagDPI {
                print("dpi       the script says \(scriptDPI) dpi and --dpi "
                      + "says \(flagDPI); the script wins, because the "
                      + "figure has to reproduce from it", to: &stdErr)
            }
            let request = ExportRequest(
                preset: preset,
                composedWidthMillimetres: preset.widthMillimetres,
                labelPoints: labels,
                // On a pixel page the resolution is not the preset's to
                // refuse: it changes how large the figure prints, not how
                // many pixels it has.
                dpi: scriptPixels == nil ? (scriptDPI ?? flagDPI) : nil,
                contents: [.cartoon, .label, .surface])
            let plan: ExportPlan
            do {
                let planned = try Exporter.plan(request)
                plan = scriptPixels.map {
                    planned.sized(pixelWidth: $0.width,
                                  dpi: scriptDPI ?? flagDPI)
                } ?? planned
            } catch {
                print("\(error)", to: &stdErr)
                exit(1)
            }

            let stamp = ScriptStamp(locale: script.locale, authoredWith: nil)
            let provenance = FigureProvenance(script: script.text,
                                              stamp: stamp)

            if let px = scriptPixels {
                // **THE SIZE THE SCRIPT NAMES.** No journal page was
                // named, so none is claimed: the millimetres are what
                // these pixels print at, not a column width.
                print("export    \(px.text) px, "
                      + (PixelPage.asked(in: script.statements) == nil
                         ? "a movie's size when none is named"
                         : "the size the script names") + " · "
                      + "\(plan.dpi) dpi · "
                      + String(format: "%.1f mm wide in print",
                               PixelPage.millimetres(pixels: px.width,
                                                     dpi: plan.dpi))
                      + " · no journal page")
            } else {
                print("export    \(preset.rawValue) · "
                      + "\(Int(preset.widthMillimetres)) mm · \(plan.dpi) dpi · "
                      + "\(plan.pixelWidth) px")
            }
            // THE SCRIPT ASKED FOR A SIZE AND THE PRESET OVERRODE IT.
            //
            // `export at 1200x900` is GRAMMAR.md §12.1's own worked example,
            // and with a preset the figure came out 1051×788 with nothing
            // said. The preset is the right winner — it is what a journal
            // requires — but §1 makes the script the state, so a script
            // saying one size and a file being another has to be stated.
            if scriptPixels == nil,
               let sized = script.statements.first(where: { st in
                st.verb == .export && st.modifiers.contains { $0.kind == .atSize }
            }), let asked = sized.modifiers
                .first(where: { $0.kind == .atSize })?.operands.first,
               !asked.hasPrefix("\(plan.pixelWidth)x") {
                print("          the script asks for \(asked); the preset "
                      + "wins, because it is what the journal requires")
            }
            // **WHAT THE SCRIPT WILL SET, not the default.** This printed
            // `ground white` unconditionally, and once the language could
            // say `colour the background in light grey` that line
            // contradicted the figure built two seconds later. Through
            // `SceneState.declaredGround`, the same predicate `apply` uses,
            // so the report and the figure cannot disagree.
            let declared = script.statements
                .compactMap(SceneState.declaredGround).last
            // And not at all when the script asks for none: the line
            // that says so is printed where the figure is made, with the
            // share of the frame that came out clear.
            if !TransparentGround.asked(in: script.statements) {
                print("ground    \(declared ?? figure.background) "
                      + "(app chrome \(FigureAppearance.appChrome), "
                      + "not exported)")
            }
            // WHAT THE CONTAINER CAN CARRY, not what this figure contains.
            //
            // This line read `vector: cartoon, label` on every export,
            // including PNG exports, which have no vector layers at all —
            // a PNG is pixels. The split is a property of the CONTAINER, so
            // the line now says which container is being written, and the
            // executor reports the figure's actual layers after it has built
            // them.
            let wantsPDF = (flagValue("--out") ?? "")
                .lowercased().hasSuffix(".pdf")
            if wantsPDF {
                print("layers    vector: "
                      + plan.vectorContents.map(\.rawValue).sorted()
                          .joined(separator: ", ")
                      + " · raster: "
                      + plan.rasterContents.map(\.rawValue).sorted()
                          .joined(separator: ", ")
                      + "  (PDF)")
            } else {
                print("layers    raster only — a PNG has no vector layer; "
                      + "export to .pdf for "
                      + plan.vectorContents.map(\.rawValue).sorted()
                          .joined(separator: ", "))
            }
            print("type      minimum legible "
                  + "\(Int(TypeLegibility.minimumPoints)) pt · "
                  + (plan.warnings.isEmpty ? "all labels legible"
                                           : "\(plan.warnings.count) too small"))
            print("provenance \(provenance.frozenBindingCount) frozen "
                  + "binding(s), script "
                  + (provenance.scriptIsRunnable ? "regenerable"
                                                 : "NOT runnable"))

            // AND THEN WRITE THE FIGURE.
            //
            // Everything above planned one and produced no file. `run`
            // reported "ok — 4 statements" and wrote nothing, `render` took a
            // single statement, and so **the workflow the whole tool exists
            // for — a .gawp script in, a figure out — did not exist.** §3
            // calls the script "the artifact handed to a reviewer"; a
            // reviewer cannot hand it back through anything.
            // **A SCRIPT THAT SAYS `export` IS ASKING FOR A FILE.**
            //
            // Until 2026-12-29 the statement decided the FORMAT and the
            // flag decided WHETHER: `--out` wrote a figure from any script
            // at all, and a script ending `export figure.png` wrote nothing
            // without it — "(no --out given; nothing written)". So the
            // verb did nothing a check could see. The coverage harness
            // excused fourteen export sentences as "the png this check
            // already writes", which was true of the check and meant the
            // one verb whose whole effect is a file arriving had never
            // been asked whether one arrived.
            //
            // Now the statement is enough. The name is the one it gives
            // (`export figure.png`, `… to out.tiff`), or the script's own
            // stem beside the script, with the extension of the format
            // the statement asked for and `.png` where it asked for none
            // (`ImpliedExport`, in GAWPStyle, where it is tested). `--out`
            // still wins.
            // The page size still has to come from `--export` or from the
            // script: that refusal is above and has not moved.
            let implied = flagValue("--out") == nil
                ? ImpliedExport.path(for: script, scriptAt: path) : nil
            if let out = flagValue("--out") ?? implied {
                let movieAsked = atSeconds == nil
                    && SpinMovie.plan(in: script.statements) != nil
                if implied != nil {
                    print("export    the script asks for a "
                          + (movieAsked ? "movie" : "figure") + " and no "
                          + "--out was given, so it is written to "
                          + (movieAsked ? SpinMovie.path(beside: out) : out),
                          to: &stdErr)
                }
                // **A MOVIE, WHEN THAT IS WHAT THE SCRIPT EXPORTS.** Not
                // with `--at-seconds`: that asks for one frame of a spin,
                // as a still.
                if atSeconds == nil,
                   let movie = SpinMovie.plan(in: script.statements) {
                    try writeSpinMovie(
                        movie, script: script, besideFigure: out,
                        plan: plan, preset: preset, figure: figure,
                        stamp: stamp,
                        reportParity: rest.contains("--report"),
                        annotate: rest.contains("--annotate"),
                        bare: rest.contains("--bare"),
                        pixelPage: scriptPixels)
                } else {
                try executeScript(script, to: out, plan: plan,
                                  preset: preset, figure: figure,
                                  stamp: stamp,
                                  reportParity: rest.contains("--report"),
                                  annotate: rest.contains("--annotate"),
                                  bare: rest.contains("--bare"),
                                  atSeconds: atSeconds,
                                  pixelPage: scriptPixels)
                }
            } else {
                print("      (no --out given and the script exports "
                      + "nothing; nothing written)", to: &stdErr)
            }
        } else if !rest.contains("--dry-run"),
                  let wanted = ImpliedExport.path(for: script, scriptAt: path) {
            // The script says `export` and names no page. Said rather than
            // skipped: before this branch the run printed `ok` and wrote
            // nothing, which reads as success.
            //
            // **NOT ON `--dry-run`, which asks for the canonical text and
            // nothing else.** This branch refused BUILD.md §7's own Phase 1
            // demo — `run fixtures/figure3.gawp --dry-run` — with exit 2
            // for not naming a page it had not been asked to write, and
            // only the full gate noticed, forty minutes in.
            // The script DID name a size, and it is one nothing prints:
            // "names no page size" would be false of it.
            if let why = PixelPage.refusal(in: script.statements) {
                print("export    NOT WRITTEN — \(why).", to: &stdErr)
                exit(2)
            }
            print("export    NOT WRITTEN — the script asks for a figure "
                  + "(\(wanted)) and names no page size. Say which: "
                  + "`export for Nature single column` or `export at "
                  + "1200x900` in the script, or `--export nature-single` "
                  + "here. The page decides the figure's width, so GAWP "
                  + "will not choose one for you.", to: &stdErr)
            exit(2)
        }

    // **WHAT A MOVIE FILE HOLDS.** `gawp-cli movie-info tumble.mp4`: the
    // frames, the size, the length, how much of the picture differs
    // between the first frame and the middle one, and whether it
    // carries its script. What `export a spin movie` is checked by.
    case "movie-info":
        guard let file = positionals(rest).first else {
            print("usage: gawp-cli movie-info <file.mp4> "
                  + "[--frame N --out frame.png]", to: &stdErr)
            exit(2)
        }
        do {
            let m = try MovieInfo.read(URL(fileURLWithPath: file))
            print("movie     \(m.frames) frames · \(m.width)×\(m.height) · "
                  + String(format: "%.2f s", m.seconds))
            print("moved     " + String(format: "%.1f%%", 100 * m.moved)
                  + " of the picture differs between the first frame and "
                  + "the middle one")
            print("script    " + (m.script.map {
                "\($0.split(separator: "\n").count) statements carried"
            } ?? "none carried"))
            // `--frame 60 --out middle.png`: one frame, to look at.
            if let n = flagValue("--frame").flatMap(Int.init),
               let out = flagValue("--out") {
                let f = try MovieInfo.frame(n, of: URL(fileURLWithPath: file))
                try RasterExport.writePNG(
                    rgba: f.pixels, width: f.width, height: f.height,
                    dpi: 72, order: .bgra, provenance: nil,
                    container: .png, to: out)
                print("wrote     \(out)  frame \(n), \(f.width)×\(f.height)")
            }
        } catch {
            print("error: \(file) could not be read as a movie: \(error)",
                  to: &stdErr)
            exit(1)
        }

    case "typed":
        // **WHAT THE COMMAND BAR DOES WITH LINES TYPED IN ORDER.**
        //
        // `undo`, `redo`, `pan left`, `show the sequence` and `start over`
        // are answered by the command bar BEFORE the parser: they are
        // about the session, not the molecule, so no script can carry
        // them and `gawp-cli run` cannot be asked about them. The
        // coverage harness therefore listed them as "answered by the
        // command bar, so a script cannot carry it" and counted them
        // understood on `typedAction`'s word.
        //
        // This runs the same three things the app's `submit` runs —
        // `CommandLayer.typedAction`, `ScriptWorkspace` and
        // `CommandLayer.relativePan` — over an empty session, and prints
        // the script that results. So `undo` can be asked the only
        // question that matters about it: is the line gone?
        //
        // What it is NOT: the app. The window, the panel and the camera
        // the app holds are not here; the pan is taken from a camera at
        // the origin looking down −z, which is enough to show that a
        // sentence is written and which way it goes.
        guard !rest.isEmpty else {
            print("usage: gawp-cli typed <line> [<line>…]", to: &stdErr)
            exit(2)
        }
        var workspace = ScriptWorkspace()
        var redo: [Statement] = []
        var sequenceOpen = false
        for said in rest {
            let word = said.trimmingCharacters(in: .whitespaces)
            switch CommandLayer.typedAction(word.lowercased()) {
            case .undo:
                if let undone = workspace.undoLast() {
                    redo.append(undone)
                    print("undo      dropped `\(undone.render())`")
                } else {
                    print("undo      nothing to undo")
                }
                continue
            case .redo:
                if let again = redo.popLast() {
                    _ = workspace.append(again)
                    print("redo      put back `\(again.render())`")
                } else {
                    print("redo      nothing to redo")
                }
                continue
            case .sequence(let shown):
                sequenceOpen = shown
                print("chrome    the sequence panel is "
                      + (shown ? "open" : "closed") + " · no statement")
                continue
            case .reset:
                let dropped = workspace.cards.count
                workspace = ScriptWorkspace()
                redo = []
                sequenceOpen = false
                print("reset     a fresh session · \(dropped) line(s) dropped")
                continue
            case .pan(let direction):
                guard let line = CommandLayer.relativePan(
                        word, target: SIMD3<Float>(0, 0, 0),
                        right: SIMD3<Float>(1, 0, 0),
                        up: SIMD3<Float>(0, 1, 0), halfHeight: 20),
                      let st = try? Canon.parse(line) else {
                    print("pan       \(direction) wrote nothing")
                    continue
                }
                _ = workspace.append(st)
                redo = []
                print("pan       \(direction) → `\(st.render())`")
                continue
            case .none:
                break
            }
            let echo = CommandLayer.compile(word, cameraDistance: 40)
            if let problem = echo.problem {
                print("refused   \(word) — \(problem)")
                continue
            }
            for line in echo.lines {
                guard let st = try? Canon.parse(line) else {
                    print("refused   \(line) — did not parse")
                    continue
                }
                _ = workspace.append(st)
                redo = []
                print("typed     \(st.render())")
            }
        }
        print("script    \(workspace.cards.filter(\.enabled).count) line(s)"
              + (sequenceOpen ? " · sequence panel open" : ""))
        for card in workspace.cards where card.enabled {
            print("        | \(card.line)")
        }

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
        let text = try String(contentsOfFile: path, encoding: .utf8)
        // **THE FORMAT IS CHOSEN BY EXTENSION, not by sniffing.** A `.cxc`
        // handed to the PyMOL reader does not fail — it skips every line it
        // does not recognise and returns an empty script with a list of
        // skips, which reads like a file full of unsupported commands
        // rather than the wrong reader.
        let script: String
        let skipped: [String]
        if ChimeraXReader.readableExtensions
            .contains((path as NSString).pathExtension.lowercased()) {
            let r = try GAWPMigrate.fromChimeraX(text)
            script = r.script; skipped = r.skipped
        } else {
            let r = try GAWPMigrate.fromPymol(text)
            script = r.script; skipped = r.skipped
        }
        print(script)
        if !skipped.isEmpty {
            FileHandle.standardError.write(
                "skipped \(skipped.count) command(s):\n  \(skipped.joined(separator: "\n  "))\n"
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
        let s = try StructureFile.read(contentsOf: url)
        print("\(s.id)\(s.title.map { " — " + $0 } ?? "")")
        // THE CONTAINER IT ACTUALLY IS. This read `isBinary ? "BinaryCIF"
        // : "mmCIF"`, which called a legacy PDB entry mmCIF the moment the
        // reader could open one -- a one-word lie in the line whose whole
        // job is to say what was read.
        let container = isBinary ? "BinaryCIF"
            : PDBReader.readableExtensions
                .contains(url.pathExtension.lowercased()) ? "PDB" : "mmCIF"
        print("  container      \(container)")
        print("  atoms          \(s.atomCount)")
        print("  residues       \(s.residueCount) "
              + "(\(s.observedResidueCount) modelled, "
              + "\(s.unobservedResidueCount) not modelled)")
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
        // **THE CELL AND GROUP, said out loud in the one place that reports
        // what was read.** They were read into `Structure` and shown
        // nowhere, which is this project's own commonest defect; the report
        // that lists the assembly is the report that should list these.
        if let g = s.spaceGroupName {
            print("  space group    \(g)")
        }
        if let c = s.cell {
            print("  cell           \(c.described)")
        }
        // **AND THE MATES, counted.** `SYMMETRY_MAPS.md` §1.5 says what
        // symmetry is actually for — "is this interface real?" and "is my
        // ligand at a crystal contact?" — and both start from knowing how
        // many copies come near this one. The expansion is reported here
        // because this is the command that says what was read.
        if let g = s.spaceGroupName, s.cell != nil {
            if let ops = try? Symop.operators(ofSpaceGroup: g) {
                let mates = (try? SymmetryExpander.mates(of: s, within: 5))
                    ?? []
                print("  symmetry       \(ops.count) operators, "
                      + "\(max(0, mates.count - 1)) mate(s) within 5 Å")
            } else {
                // Named, never silent: a group GAWP lacks must be said.
                print("  symmetry       space group \(g) is not in GAWP's table")
            }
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
            : try StructureFile.read(contentsOf: url)
        let phrase = rest.dropFirst().joined(separator: " ")
        // Accept either a bare noun phrase or a whole statement.
        let statement = try Canon.parse(
            phrase.hasPrefix("select ") ? phrase : "select " + phrase)
        guard let object = statement.object else { usage() }
        // The ranking property, from the statement's own `by …` modifier:
        // the engine sees only the noun phrase, so a superlative cannot know
        // what to rank by unless the caller says.
        var engine = SelectionEngine(structure: structure)
        // One statement and no script: nothing has been hidden, so
        // everything loaded is on show. `run` is where a script's hides
        // are read, and the coverage harness asks the question there.
        engine.onShow = structure.selection { _ in true }
        engine.rankingProperty = statement.modifiers
            .first { $0.kind == .byProperty }?
            .canonical.replacingOccurrences(of: "by ", with: "")
        let sel = try engine.resolve(object)
        let residues = structure.residueIndices(of: sel)
        print("\(statement.render())")
        print("  atoms          \(sel.count) of \(structure.atomCount)")
        print("  residues       \(residues.count) of \(structure.residueCount)")
        // **A CLASSIFICATION STATES ITS AUTHORITY.**
        //
        // `SYMMETRY_MAPS.md` §1.5 and `ANNOTATION.md` §7 both say
        // "PISA-style", meaning buried area and interaction energy. This is
        // not that: GAWP sorts the contacts by whether the DEPOSITOR's own
        // assembly generates the copy that makes them. That is an authority
        // rather than a measurement, and a user writing "biological
        // interface" in a legend is owed its source — so the source is
        // printed beside the count rather than left in a doc comment.
        if phrase.contains("crystal contact")
            || phrase.contains("biological interface") {
            // **THE TYPE IS NAMED, not inferred.** `ReachabilityTests`
            // refused this build: `NeighbourContacts` was public and no
            // module outside `GAWPData` mentioned it, which is that suite's
            // definition of a feature nothing can reach — and it was right
            // that nothing NAMED it, because `try? engine.neighbourContacts()`
            // reaches the feature by inference and leaves no trace of the
            // type. Writing the annotation is the fix rather than an
            // exemption: the call site now says what it gets.
            let split: NeighbourContacts? = try? engine.neighbourContacts()
            if let split {
                let bio = split.biologicalMates
                print("  source         the deposited assembly, not a "
                      + "PISA-style calculation")
                // **THE OPERATOR, NOT JUST ITS INDEX.** `symop 8` is
                // GAWP's numbering and 1HHO's own CIF calls that operation
                // `7_555`; a bare index is a number the reader would look
                // up in the wrong table. `SymmetryExpander.spelled` adds
                // the triplet, which neither numbering can make ambiguous.
                let named = bio.map { SymmetryExpander.spelled($0, of: structure) }
                print("  copies         \(split.crystalMates.count) lattice, "
                      + "\(bio.count) in the assembly"
                      + (named.isEmpty ? "" : " (\(named.joined(separator: ", ")))"))
            }
        }
        let attrs = structure.renderAttributes(visible: sel)
        print("  GPU resident   \(attrs.residentBytes) bytes "
              + "(\(String(format: "%.1f", Double(attrs.residentBytes) / Double(max(structure.atomCount, 1)))) B/atom)")
        let shown = residues.prefix(20).map {
            structure.residues[$0].label(
                chainID: structure.chains[structure.residues[$0].chainIndex].authAsymID)
        }
        if !shown.isEmpty {
            print("  first          \(shown.joined(separator: " "))"
                  + (residues.count > 20 ? " …" : ""))
        }

    // **`count the waters` — A QUESTION, ANSWERED IN THE RIGHT UNIT.**
    //
    // See `Tally`: the unit comes from the NOUN, because "how many waters"
    // is not a question about atoms. A water is one oxygen in most files and
    // three atoms in a neutron structure, so answering in atoms would be
    // arithmetically correct and useless.
    //
    // Here as well as in the app so that the number has a route that does
    // not involve a window — which is also how it is tested.
    case "count":
        guard rest.count >= 2 else { usage() }
        let url = URL(fileURLWithPath: rest[0])
        let structure = ["bcif", "bin"].contains(url.pathExtension.lowercased())
            ? try BinaryCIFReader().read(contentsOf: url)
            : try StructureFile.read(contentsOf: url)
        let phrase = rest.dropFirst().joined(separator: " ")
        let statement = try Canon.parse(
            phrase.hasPrefix("count ") ? phrase : "count " + phrase)
        guard statement.object != nil else { usage() }
        // Shared with the app and the script path since 2026-12-18; see
        // `CountDispatch`, which exists because the script path had no
        // `count` at all while these two each had their own copy.
        guard let r = CountDispatch.evaluate(statement, in: structure) else {
            usage()
        }
        print("\(statement.render())")
        print("  \(r.sentence)")

    // **COORDINATES OUT — `export the ligand as pdb` without a window.**
    //
    // The app writes these through a save panel; this is the same writer
    // with a path, which is how it is tested and how a pipeline uses it.
    // See `CoordinateWriter`: PDB's fixed columns cannot hold every
    // structure, and what cannot be written is refused by name rather than
    // truncated into a file that reads correctly and says something else.
    case "write":
        guard rest.count >= 3 else { usage() }
        let url = URL(fileURLWithPath: rest[0])
        let structure = ["bcif", "bin"].contains(url.pathExtension.lowercased())
            ? try BinaryCIFReader().read(contentsOf: url)
            : try StructureFile.read(contentsOf: url)
        let out = URL(fileURLWithPath: rest[rest.count - 1])
        let phrase = rest[1..<(rest.count - 1)].joined(separator: " ")
        guard let format = CoordinateWriter.Format(
                rawValue: out.pathExtension.lowercased() == "mmcif"
                    ? "cif" : out.pathExtension.lowercased()) else {
            print("error: write needs a .pdb, .cif or .fasta output path, not "
                  + "`.\(out.pathExtension)`", to: &stdErr)
            exit(2)
        }
        let statement = try Canon.parse(
            phrase.hasPrefix("select ") ? phrase : "select " + phrase)
        guard let object = statement.object else { usage() }
        var engine = SelectionEngine(structure: structure)
        // One statement and no script: nothing has been hidden, so
        // everything loaded is on show. `run` is where a script's hides
        // are read, and the coverage harness asks the question there.
        engine.onShow = structure.selection { _ in true }
        engine.rankingProperty = statement.modifiers
            .first { $0.kind == .byProperty }?
            .canonical.replacingOccurrences(of: "by ", with: "")
        let sel = try engine.resolve(object)
        guard sel.count > 0 else {
            print("error: `\(object.text)` selects no atoms, and an empty "
                  + "coordinate file is not a file anybody wants",
                  to: &stdErr)
            exit(1)
        }
        do {
            let text = try CoordinateWriter.text(
                structure, selection: sel, as: format, title: structure.id)
            try text.write(to: out, atomically: true, encoding: .utf8)
        } catch let r as CoordinateWriter.Refusal {
            print("REFUSED: \(r.reason)", to: &stdErr)
            exit(1)
        }
        print("wrote \(out.lastPathComponent) — \(sel.count) atom(s) of "
              + "\(structure.atomCount), \(format.rawValue)")

    // **`mutate residue 45 of chain A to alanine`, without a window.**
    //
    // The same builder the app uses. Here so the geometry can be measured
    // against reality by a script rather than looked at, and so a pipeline
    // can make a mutant without a display.
    case "mutate":
        guard rest.count >= 4 else { usage() }
        let url = URL(fileURLWithPath: rest[0])
        let structure = ["bcif", "bin"].contains(url.pathExtension.lowercased())
            ? try BinaryCIFReader().read(contentsOf: url)
            : try StructureFile.read(contentsOf: url)
        guard let number = Int(rest[1]) else {
            print("error: `\(rest[1])` is not a residue number", to: &stdErr)
            exit(2)
        }
        let wantChain = rest[2]
        let target = rest[3]
        guard let r = (0..<structure.residueCount).first(where: {
            structure.residues[$0].authSeqID == number
                && structure.chains[structure.residues[$0].chainIndex]
                    .authAsymID == wantChain
        }) else {
            print("error: \(structure.id) has no residue \(number) in chain "
                  + "\(wantChain)", to: &stdErr)
            exit(1)
        }
        do {
            // **ALL THE MODELS, Marc's ruling of 2026-11-28.** On a single
            // model this is the same call it always was: `mutateEveryModel`
            // finds the peers of the named residue, and a crystal structure
            // has exactly one.
            let (out, reports) = try Mutation.mutateEveryModel(
                structure, residue: r, to: target)
            guard let report = reports.first else {
                print("error: nothing to mutate", to: &stdErr)
                exit(1)
            }
            if reports.count > 1 {
                let rotated = reports.filter(\.rotated).count
                let clashing = reports.filter { !$0.clashes.isEmpty }.count
                print("\(report.from)\(report.residue) → \(report.to) in "
                      + "each of \(reports.count) models · \(rotated) "
                      + "rotated off the commonest rotamer · clashes remain "
                      + "in \(clashing) of \(reports.count)")
                for (i, each) in reports.enumerated() {
                    print("  model \(i + 1)  \(each.summary)")
                }
            } else {
                print(report.summary)
            }
            print("basis     \(Mutation.basis)")
            if report.clashes.count > 1 {
                for c in report.clashes.dropFirst().prefix(5) {
                    print(String(format: "  also    %@ overlaps %@ by %.2f Å",
                                 c.atom, c.with, c.overlap))
                }
            }
            if rest.count >= 5 {
                let dest = URL(fileURLWithPath: rest[4])
                let format = CoordinateWriter.Format(
                    rawValue: dest.pathExtension.lowercased() == "mmcif"
                        ? "cif" : dest.pathExtension.lowercased()) ?? .cif
                let text = try CoordinateWriter.text(
                    out, selection: Selection.all(universe: out.atomCount),
                    as: format, title: out.id)
                try text.write(to: dest, atomically: true, encoding: .utf8)
                print("wrote     \(dest.lastPathComponent) — "
                      + "\(out.atomCount) atoms")
            }
        } catch let r as Mutation.Refusal {
            print("REFUSED: \(r.reason)", to: &stdErr)
            exit(1)
        }

    case "align":
        guard rest.count >= 2 else { usage() }
        func load(_ path: String) throws -> Structure {
            let u = URL(fileURLWithPath: path)
            return ["bcif", "bin"].contains(u.pathExtension.lowercased())
                ? try BinaryCIFReader().read(contentsOf: u)
                : try StructureFile.read(contentsOf: u)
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

    case "connectors":
        // **JSON WHEN A BUILD SCRIPT ASKS.**
        //
        // The `grammar` case below says why, and this is the second
        // consumer of that reasoning: *"the consumer is a build script and
        // a column-aligned table is a parser nobody wants to write twice"*.
        //
        // The site's "Every claim carries its source" row was eight
        // hand-written `<div>`s in `make-site.py` while GAWP shipped twelve
        // connectors — the same drift class as the hand-written support
        // page beside a privacy policy that had already gone stale. The row
        // is now built from this, so a connector cannot ship without
        // appearing on the site and the site cannot name one that is not
        // wired.
        //
        // The human table stays the default: `connectors` is a thing Marc
        // types, and JSON is what a script asks for.
        if rest.contains("--json") {
            let payload = Connectors.all.map { c -> [String: Any] in
                [
                    "id": c.id,
                    "name": c.name,
                    "host": c.host,
                    "summary": c.summary,
                    "licence": c.licence,
                    "version": c.version,
                    // The row on the site shows every source that can make a
                    // request. The local filesystem connector is declared
                    // like the rest so the ledger sees it, and it asks
                    // nothing of anybody — the consumer filters on this
                    // rather than on the connector's id, because a filter
                    // written as `id != "local"` is a rule about a name.
                    // The CLASSES, not one per endpoint: PDBe validation
                    // has three endpoints and all three send an accession,
                    // and a consumer reading `["accession", "accession",
                    // "accession"]` learns nothing a set does not say.
                    "egress": Set(c.endpoints.map(\.egress.rawValue)).sorted(),
                    "requests": c.endpoints.contains {
                        $0.egress != .local
                    },
                ]
            }
            let json = try JSONSerialization.data(
                withJSONObject: payload,
                options: [.prettyPrinted, .sortedKeys,
                          .withoutEscapingSlashes])
            print(String(decoding: json, as: UTF8.self))
        } else {
            // Manual padding: String(format:) %s takes a C string, and
            // handing it a Swift String segfaults rather than failing to
            // compile.
            func pad(_ s: String, _ n: Int) -> String {
                s.count >= n ? s : s + String(repeating: " ",
                                              count: n - s.count)
            }
            print(pad("connector", 16) + pad("host", 27) + pad("endpoint", 11)
                  + pad("egress", 13) + pad("licence", 13) + "version")
            for c in Connectors.all {
                for e in c.endpoints {
                    print(pad(c.id, 16) + pad(c.host, 27) + pad(e.id, 11)
                          + pad(e.egress.rawValue, 13) + pad(c.licence, 13)
                          + c.version)
                }
            }
            print("\nSequence and coordinate endpoints need explicit per-action consent")
            print("naming the destination (DATASOURCES.md §1.2). Air-gap mode blocks all.")
        }

    case "grammar":
        // **THE HELP PAGE, AS DATA.** `HelpContent` is what the app's own
        // help screen draws, and it derives the list from `Verb.allCases`
        // and the menu catalogue rather than from a written list. Printing
        // it here is what lets the web site's grammar page be GENERATED
        // from the shipping grammar instead of being a third copy that
        // goes stale the next time a verb is added.
        //
        // JSON, not a table, because the consumer is a build script and a
        // column-aligned table is a parser nobody wants to write twice.
        let rows = HelpContent.grammar().map { row -> [String: Any] in
            var out: [String: Any] = ["verb": row.verb]
            // A verb with no menu sentence is listed WITH ITS GAP, never
            // dropped — the page says "no example yet" and a reader can
            // see the language is wider than the examples.
            if let example = row.example { out["example"] = example }
            return out
        }
        let payload: [String: Any] = [
            "spec": GAWPGrammar.specVersion,
            "introduction": HelpContent.introduction,
            "chat": HelpContent.chat,
            "verbs": rows,
            "panels": HelpContent.panels.map {
                ["title": $0.title, "says": $0.says]
            },
            // **THE GESTURES, for the same reason as the verbs above.**
            //
            // `NavigationBindings.helpRows()` is the one table the app's
            // help page renders, and it lists only rows whose status is
            // `.works` — so a gesture reaches this output by being BUILT,
            // never by being written down. The site generates its table
            // from this and `ci.sh` holds the README's against it, which
            // is what lets both say what the gestures are without either
            // becoming a copy that goes stale the next time one lands.
            "bindings": NavigationBindings.helpRows().map {
                ["action": $0.action, "gestures": $0.gestures]
            },
            // **THE LENSES, so the site's accessibility section is
            // GENERATED.** Same reason as `bindings` above and as the verb
            // list below it: a page that spells the lenses itself can
            // advertise one the viewer does not have, and nothing would
            // say so. `ColourVision.allCases` is the only list.
            "vision": VisionStatements.allNames.map { name -> [String: String] in
                let label = ColourVision(rawValue: name)?.displayLabel
                    ?? "normal vision — the lens off"
                return ["statement": "use \(name) vision", "label": label]
            },
        ]
        let json = try JSONSerialization.data(
            withJSONObject: payload,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        print(String(decoding: json, as: UTF8.self))

    case "resolve":
        guard rest.count >= 2 else { usage() }
        let sURL = URL(fileURLWithPath: rest[0])
        let structure = ["bcif", "bin"].contains(sURL.pathExtension.lowercased())
            ? try BinaryCIFReader().read(contentsOf: sURL)
            : try StructureFile.read(contentsOf: sURL)
        let siftsData = try Data(contentsOf: URL(fileURLWithPath: rest[1]))

        // Air-gapped: this runs entirely on the file given, to show that the
        // resolver works with the network off (DATASOURCES.md §1.1).
        let ledger = EgressLedger()
        let resolver = EntityResolver(fetcher: Fetcher(
            cache: try ContentCache(root: FileManager.default.temporaryDirectory
                .appendingPathComponent("gawp-cache")),
            ledger: ledger, policy: .airGap))
        let mapping = try await resolver.seed(siftsData, pdbID: structure.id,
                                              sourceVersion: Connectors.sifts.version)
        print("resolve \(structure.id)   [air-gapped]")
        for chain in Set(structure.chains.map(\.authAsymID)).sorted() {
            let frozen = FrozenResolution(subject: structure.id, mapping: mapping)
            let report = frozen.report(authorChain: chain)
            if !report.isEmpty, mapping.accessions(authorChain: chain).count > 0 {
                print(report)
            }
        }
        // The numbering hop, on real residues.
        print("   -- numbering frames --")
        var shown = 0
        for (i, r) in structure.residues.enumerated()
        where r.isObserved && r.labelSeqID != nil && shown < 4 {
            let chain = structure.chains[r.chainIndex].authAsymID
            guard let hit = mapping.uniprotNumber(labelSeq: r.labelSeqID!,
                                                  authorChain: chain) else { continue }
            print(String(format: "   %@%@/%@  author %@  label %@  →  %@ %d",
                         r.compID, r.authSeqID.map(String.init) ?? "?", chain,
                         r.authSeqID.map(String.init) ?? "?",
                         r.labelSeqID.map(String.init) ?? "?",
                         hit.accession, hit.number))
            _ = i
            shown += 1
        }
        print("   -> egress: \(ledger.departed.count) request(s) left this machine")

    case "compare":
        guard rest.count >= 3 else { usage() }
        func read(_ path: String) throws -> Structure {
            let u = URL(fileURLWithPath: path)
            return ["bcif", "bin"].contains(u.pathExtension.lowercased())
                ? try BinaryCIFReader().read(contentsOf: u)
                : try StructureFile.read(contentsOf: u)
        }
        let mob = try read(rest[0]), ref = try read(rest[1])
        let phrase = rest.dropFirst(2).joined(separator: " ")
        var scene = StructureSet()
        scene.add(ref, as: ref.id)
        scene.add(mob, as: mob.id)
        let al = try scene.align(mob.id, to: ref.id)
        print("align \(mob.id) to \(ref.id) by their \(al.selector.rawValue)")
        print(al.report)
        let eng = SelectionEngine(structure: mob, peers: scene, selfName: mob.id)
        let statement = try Canon.parse(
            phrase.hasPrefix("select ") ? phrase : "select " + phrase)
        guard let object = statement.object else { usage() }
        let picked = try eng.resolve(object)
        print("\n\(statement.render())")
        print("  atoms          \(picked.count) of \(mob.atomCount)")
        print("  residues       \(mob.residueIndices(of: picked).count) of \(mob.residueCount)")
        let names = mob.residueIndices(of: picked).prefix(10).map {
            mob.residues[$0].label(chainID: mob.chains[mob.residues[$0].chainIndex].authAsymID)
        }
        if !names.isEmpty { print("  first          \(names.joined(separator: " "))") }

    // TASK 4.4, REACHABLE. The detector was tested from Phase 4's start and
    // every test built an `MTZFile` by hand; nothing could read one, so the
    // check that makes "the wrong-column class of error impossible" could not
    // be pointed at a file — which is the only place that error occurs.
    // `gawp-cli map` DID NOT EXIST. I reached for it to inspect a fixture
    // early today and got the usage banner, then worked around it.
    //
    // The reachability test then caught `MapIsosurface` as a public type no
    // other module mentions — "either dead or a feature nothing can reach".
    // Both gaps have the same answer: a user wants to ask what a map
    // contours to WITHOUT making a figure, and that is exactly the call the
    // renderer makes.
    case "map":
        guard let path = rest.first else {
            print("usage: gawp-cli map <file.ccp4|.mrc> [sigma]"); exit(2)
        }
        let level = Float(rest.count > 1 ? rest[1] : "1.5") ?? 1.5

        // **AN MTZ HANDED TO `map` SAID `No "MAP " stamp at word 53`.**
        //
        // GAWP advertises MTZ and reads it correctly -- `gawp-cli mtz` gets
        // the cell, the columns and the transform right on real files. But
        // MTZ holds structure factors a crystallographer calls map data, so
        // `map` is the command they reach for, and the answer was a
        // byte-offset complaint that names neither the format they gave nor
        // the command that would have worked.
        //
        // A wrong format is not a parse failure to report at the byte that
        // noticed it. It is a question GAWP can answer: the stamp says which
        // format this is.
        if let head = try? FileHandle(forReadingFrom:
                                        URL(fileURLWithPath: path)),
           let magic = try? head.read(upToCount: 4),
           String(decoding: magic, as: UTF8.self) == "MTZ " {
            try? head.close()
            print("""
                  this is an MTZ (reflections), not a CCP4 or MRC map grid. \
                  Read it with `gawp-cli mtz \(path)`, which states its \
                  columns and transform; `map` reads a sampled grid.
                  """)
            exit(2)
        }

        let vol: VolumeMap
        do { vol = try MapReader().read(
            contentsOf: URL(fileURLWithPath: path)) } catch {
            print("\(error)"); exit(1)
        }
        print("grid      \(vol.columns)×\(vol.rows)×\(vol.sections)")
        let cellText = String(format: "%.2f %.2f %.2f  %.2f %.2f %.2f",
                              vol.cellLengths.a, vol.cellLengths.b,
                              vol.cellLengths.c, vol.cellAngles.alpha,
                              vol.cellAngles.beta, vol.cellAngles.gamma)
        print("cell      \(cellText)")
        let statsText = String(format: "min %.3f  max %.3f  mean %.3f  σ %.3f",
                               vol.minValue, vol.maxValue, vol.meanValue,
                               vol.sigma)
        print("values    \(statsText)")
        // §2.2 decision 3: state what σ is computed over, because it changes
        // the number and nobody says which they used.
        print("sigma     over the \(vol.sigmaBasis)")
        print("difference \(vol.looksLikeDifferenceMap ? "yes — signed, paired contours apply" : "no")")
        if let (m, contour) = MapIsosurface.mesh(from: vol, sigmaLevel: level) {
            print("contour   \(contour.describe)")
            print("mesh      \(m.triangleCount) triangles, "
                  + "\(m.positions.count) vertices")
        } else {
            print("contour   none at \(level)σ — σ is \(vol.sigma)")
        }
        exit(0)

    case "mtz":
        guard let path = rest.first else {
            print("usage: gawp-cli mtz <file.mtz> [--grid N]"); exit(2)
        }
        let mtzData = try Data(contentsOf: URL(fileURLWithPath: path))
        let mtz: MTZFile
        do { mtz = try MTZReader().read(mtzData) } catch {
            print("\(error)"); exit(1)
        }
        // Hoisted: a multi-line String(format:) inside an interpolation
        // does not parse, and the error it gives names the line rather than
        // the cause.
        let cellText = String(format: "%.2f %.2f %.2f  %.2f %.2f %.2f",
                              mtz.cellLengths.a, mtz.cellLengths.b,
                              mtz.cellLengths.c, mtz.cellAngles.alpha,
                              mtz.cellAngles.beta, mtz.cellAngles.gamma)
        print("cell      \(cellText)")
        print("columns   \(mtz.columnLabels.joined(separator: " "))")
        print("reflections \(mtz.reflectionCount)")

        // STATED AND FROZEN, which is task 4.4's actual requirement: the
        // columns used are reported, not chosen silently.
        for kind in [MapKind.twoFoFc, .difference] {
            if let pairing = try? MTZColumnDetector.detect(in: mtz,
                                                           wanting: kind) {
                print("detect    \(kind.rawValue): "
                      + pairing.describe(resolution: mtz.resolutionRange.high,
                                         gridSpacing: nil))
            } else {
                // LOUD. A map kind GAWP cannot find columns for is named, so
                // a user knows which of the two is missing rather than
                // getting one map and assuming it was the one they wanted.
                print("detect    \(kind.rawValue): no usable column pair")
            }
        }

        if let pairing = try? MTZColumnDetector.detect(in: mtz,
                                                       wanting: .twoFoFc) {
            let rows = try MTZReader().reflections(
                mtzData, columns: mtz.columns.count,
                count: mtz.reflectionCount)
            let reflections = StructureFactors.reflections(
                from: rows, columns: mtz.columns, pairing: pairing)
            let n = rest.firstIndex(of: "--grid")
                .flatMap { $0 + 1 < rest.count ? Int(rest[$0 + 1]) : nil } ?? 24
            let sampling = (x: n,
                            y: max(4, Int(Float(n) * mtz.cellLengths.b
                                          / mtz.cellLengths.a)),
                            z: max(4, Int(Float(n) * mtz.cellLengths.c
                                          / mtz.cellLengths.a)))
            let t0 = Date()
            do {
                let map = try StructureFactors.transform(
                    reflections: reflections, cell: mtz.cellLengths,
                    sampling: sampling, spaceGroup: mtz.spaceGroupNumber)
                print(String(format:
                    "transform %d×%d×%d from %d reflections in %.2fs "
                    + "(direct summation, not an FFT)",
                    sampling.x, sampling.y, sampling.z,
                    reflections.count, Date().timeIntervalSince(t0)))
                print(String(format: "map       min %.3f max %.3f mean %.3f "
                             + "sigma %.3f", map.minValue, map.maxValue,
                             map.meanValue, map.sigma))
            } catch {
                print("transform \(error)")
                exit(1)
            }
        }
        exit(0)

    case "honesty":
        let url = URL(fileURLWithPath: rest.first ?? "fixtures/cif/2rh1.cif")
        let st = try StructureFile.read(contentsOf: url)
        let flagged = ModelHonesty.analyse(st)
        print(ModelHonesty.summarise(flagged).text)

    case "rama":
        let url = URL(fileURLWithPath: rest.first ?? "fixtures/cif/1ubq.cif")
        let st = try StructureFile.read(contentsOf: url)
        let pts = Ramachandran.analyse(st)
        let sum = Ramachandran.summarise(pts)
        print("n=\(sum.total) favoured=\(sum.favoured) allowed=\(sum.allowed) outlier=\(sum.outliers)")
        if rest.contains("--outliers") {
            for p in pts where p.region != .favoured {
                print(String(format: "  %@ %@ φ=%7.1f ψ=%7.1f  %@",
                             st.residues[p.residueIndex].compID,
                             p.category.rawValue, p.phi, p.psi,
                             p.region.rawValue))
            }
        }

    case "dssp":
        guard let path = rest.first else { usage() }
        let u = URL(fileURLWithPath: path)
        let sx = ["bcif", "bin"].contains(u.pathExtension.lowercased())
            ? try BinaryCIFReader().read(contentsOf: u)
            : try StructureFile.read(contentsOf: u)
        let ss = DSSP.assign(sx)
        print("\(sx.id)  \(ss.summary)   \(ss.hbonds.count) backbone H-bonds")
        // One line per chain: sequence over assignment, author-numbered.
        for ci in 0..<sx.chains.count {
            let range = sx.chains[ci].residues
            let residues = range.filter { Aligner.oneLetter(sx.residues[$0].compID) != nil }
            guard residues.count > 2 else { continue }
            let seq = String(residues.map { Aligner.oneLetter(sx.residues[$0].compID) ?? "X" })
            let code = String(residues.map { ss.kind($0).rawValue })
            let first = sx.residues[residues.first!].authSeqID.map(String.init) ?? "?"
            print("chain \(sx.chains[ci].authAsymID) from \(first)")
            var k = 0
            while k < seq.count {
                let hi = min(k + 60, seq.count)
                let a = seq.index(seq.startIndex, offsetBy: k)
                let b = seq.index(seq.startIndex, offsetBy: hi)
                print("  seq  " + String(seq[a..<b]))
                print("  ss   " + String(code[a..<b]))
                k = hi
            }
        }
        // The runs, which is what a cartoon draws.
        let runs = ss.segments(in: sx).filter { !$0.kind.isLoop && $0.range.count >= 2 }
        print("segments:")
        for r in runs.prefix(14) {
            let a = sx.residues[r.range.lowerBound]
            let b = sx.residues[r.range.upperBound - 1]
            print("  \(r.kind.describing.padding(toLength: 10, withPad: " ", startingAt: 0))"
                  + " \(a.compID)\(a.authSeqID.map(String.init) ?? "?")"
                  + "–\(b.compID)\(b.authSeqID.map(String.init) ?? "?")")
        }

    case "sasa":
        guard let path = rest.first else { usage() }
        let u = URL(fileURLWithPath: path)
        let sy = ["bcif", "bin"].contains(u.pathExtension.lowercased())
            ? try BinaryCIFReader().read(contentsOf: u)
            : try StructureFile.read(contentsOf: u)
        for pts in [64, 256, 960] {
            let a = ShrakeRupley.compute(sy, points: pts)
            let withW = ShrakeRupley.compute(sy, points: pts, includeSolvent: true)
            print(String(format: "  %4d points  total %.0f Å²  (with solvent %.0f Å²)",
                         pts, a.total, withW.total))
        }
        let area = ShrakeRupley.compute(sy)
        let buried = (0..<sy.residueCount).filter { area.isBuried(residue: $0) == true }
        let exposed = (0..<sy.residueCount).filter { area.isBuried(residue: $0) == false }
        print("  buried \(buried.count)  exposed \(exposed.count)  "
              + "unscored \(sy.residueCount - buried.count - exposed.count)")
        let ranked = buried.sorted { (area.relative[$0] ?? 1) < (area.relative[$1] ?? 1) }
        print("  most buried:")
        for i in ranked.prefix(8) {
            let r = sy.residues[i]
            print(String(format: "    %@%@  %.1f Å²  rel %.3f", r.compID,
                         r.authSeqID.map(String.init) ?? "?", area.perResidue[i],
                         area.relative[i] ?? 0))
        }

    // TASK 4.17's ACCEPTANCE, AS A THING YOU CAN DO: "a reviewer can
    // regenerate from the figure."
    //
    // Metadata being present is not the claim. The claim is that someone
    // holding only the PNG — no script, no session, no email thread — can
    // reproduce it. So that has to be one command, and it has to be run in
    // CI, or it is an assertion rather than a capability.
    case "regenerate":
        guard rest.count >= 1 else {
            print("usage: gawp-cli regenerate <figure.png> [<out.png>]")
            exit(2)
        }
        let figure = rest[0]
        let entries: [String: String]
        // **THE CONTAINER DECIDES HOW THE SCRIPT IS READ**, and until task
        // 4b.6 there was one: `PNGTextChunks.read` was called on whatever
        // path was given, so `regenerate figure.svg` failed with a PNG
        // parser's complaint about a file that carries the script in plain
        // text. A format that embeds provenance and cannot be regenerated
        // from is 4.17's promise half-kept.
        let ext = (figure as NSString).pathExtension.lowercased()
        do {
            switch ext {
            case "svg": entries = try VectorExport.readSVGProvenance(figure)
            case "pdf":
                // LOUD, PER R2, rather than a PNG parser's error about a
                // PDF. `writePDF` puts the script in the document
                // information dictionary and nothing here reads it back,
                // so the honest answer names the formats that work.
                print("""
                    \(figure) is a PDF, and `regenerate` reads PNG and SVG.
                    The script IS embedded in it — `writePDF` puts it in the \
                    document information dictionary — and nothing in GAWP \
                    reads that back yet. Export the same script to .png or \
                    .svg to regenerate from the figure.
                    """)
                exit(1)
            default: entries = try PNGTextChunks.read(figure)
            }
        } catch {
            print("cannot read \(figure): \(error)"); exit(2)
        }
        guard let embedded = entries[FigureProvenance.Key.script.rawValue] else {
            // LOUD, per R2. A figure without provenance is not regenerable,
            // and saying so is the whole point of embedding it.
            print("""
                \(figure) carries no GAWP script.
                Nothing in it says how it was made, so it cannot be \
                regenerated — which is exactly what the embedded provenance \
                exists to prevent.
                """)
            exit(1)
        }
        if let stamp = entries[FigureProvenance.Key.stamp.rawValue] {
            print("stamp     \(stamp)")
        }
        let lines = embedded.components(separatedBy: "\n")
        print("script    \(lines.count) line(s) recovered from the figure")
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("gawp-regen-\(UUID().uuidString).gawp")
        try embedded.write(to: tmp, atomically: true, encoding: .utf8)
        // THE REGENERATION KEEPS THE FIGURE'S OWN FORMAT. Replacing
        // `.png` in the name left an SVG regenerating to a file called
        // `figure.svg` — the original, overwritten by its own
        // regeneration, which is the one outcome a reviewer must not get.
        let out = rest.count > 1 ? rest[1]
            : (figure as NSString).deletingPathExtension
                + "-regenerated." + (ext.isEmpty ? "png" : ext)
        // Re-entered through `run` rather than reimplemented here. Building a
        // second export path would be the sixth duplication of this session,
        // and a regeneration that took a DIFFERENT path to the original would
        // prove nothing about the original.
        // **THE SHAPE COMES FROM THE FIGURE NOW, NOT FROM A LITERAL.**
        //
        // This passed `exportPreset: "nature-single"` whatever it was
        // handed. Measured 2026-12-16: a figure exported at
        // `nature-double` — 2161x1620 — regenerated as 1051x788, a
        // different journal's column and under half the linear size. Task
        // 4.17 is *"a reviewer can regenerate from the figure"*, and a
        // reviewer who cannot put the result back in the slot it came from
        // has not been given that.
        //
        // The gate could not see it either: its `regenerate` stage exports
        // with the very preset this literal named, so the stage and the
        // defect agreed. It exports at `nature-double` now.
        //
        // A figure from before `gawp:canvas` existed has no preset to
        // restore, and so does one the app exported at its window's aspect.
        // Both still regenerate — the script is what 4.17 is about — but
        // the shape is then THIS tool's choice and says so, rather than
        // arriving silently.
        let canvas = FigureProvenance.read(entries)?.canvas
        let preset = canvas?.preset ?? "nature-single"
        if let canvas {
            print("canvas    \(canvas.rendered)")
        }
        // A figure written at a size its script names records no preset
        // and needs none: the script says the size again.
        let scriptSized = canvas?.preset == nil
            && ((try? Script.parse(String(contentsOf: tmp, encoding: .utf8)))
                    .flatMap { PixelPage.asked(in: $0.statements) }) != nil
        if canvas?.preset == nil, !scriptSized {
            print("canvas    the figure records no preset, so this "
                  + "regeneration is nature-single — its shape is GAWP's "
                  + "choice, not the original's")
        }
        print("regenerate → \(out)")
        try runScript(path: tmp.path, exportPreset: preset,
                      outPath: out, obeyScriptPixels: scriptSized)
        try? FileManager.default.removeItem(at: tmp)
        exit(0)

    case "measure":
        guard rest.count >= 3 else { usage() }
        // Said once, because it is printed from two refusals below and a
        // list that disagrees with itself is worse than no list. Pointing
        // at `gawp-cli allowed measure` instead was tried and is not a
        // help: it prints 370 continuations, every noun in the language
        // among them.
        let measurableKinds = "hydrogen bonds, contacts, clashes, buried "
            + "area, distance, the radius of gyration, the centre of "
            + "mass, hydrophobic contacts, salt bridges, water bridges, "
            + "metal coordination, π-stacking, π-cation, halogen bonds, "
            + "or interactions for every kind at once"
        let mu = URL(fileURLWithPath: rest[0])
        let mz = ["bcif", "bin"].contains(mu.pathExtension.lowercased())
            ? try BinaryCIFReader().read(contentsOf: mu)
            : try StructureFile.read(contentsOf: mu)
        let eng2 = SelectionEngine(structure: mz)
        func pick(_ phrase: String) throws -> Selection {
            let st = try Canon.parse("select " + phrase)
            guard let o = st.object else { throw SelectionError.unresolvedReference(phrase) }
            return try eng2.resolve(o)
        }
        let kindWord = rest[1]
        let selA = try pick(rest[2])
        let selB = rest.count > 3 ? try pick(rest[3]) : selA
        // **SIX KINDS HERE AND TEN IN THE SCRIPT, which is the same
        // defect this repository keeps finding: one rule, two copies, and
        // the copy a person reaches is the lesser one.**
        //
        // This switch was written before the PLIP kinds existed and never
        // grew. `measure salt bridges`, `π-stacking`, `water bridges`,
        // `metal coordination`, `halogen bonds`, `π-cation`,
        // `hydrophobic` and `interactions` all work in a script — each
        // with its own criteria and its own number, measured on 1ATP on
        // 2026-12-16 — and every one of them came back
        // "kinds: hbonds contacts clashes buried distance rg" from the
        // command whose entire job is to measure one.
        //
        // So the words go to the GRAMMAR now, and the measurement to the
        // same `LoadDefaults.evaluate` the script executor calls. A kind
        // added to the language is reachable here the day it is added,
        // because there is nothing here to add it to.
        //
        // The six old words are kept as aliases, because they are in
        // BENCHMARKS.md and in muscle memory, and nothing is served by
        // breaking a diagnostic someone is in the middle of typing.
        let phrase: String
        switch kindWord {
        case "hbonds", "hydrogen": phrase = "hydrogen bonds"
        case "rg": phrase = "the radius of gyration"
        case "buried": phrase = "the buried area"
        default: phrase = kindWord
        }
        let sentence = rest.count > 3
            ? "measure \(phrase) between \(rest[2]) and \(rest[3])"
            : "measure \(phrase) of \(rest[2])"
        guard let statement = try? Canon.parse(sentence) else {
            print("measure   GAWP does not take `\(sentence)`. The kinds "
                  + "are: " + measurableKinds + ".")
            exit(2)
        }
        // **AN EMPTY SIDE IS NOT A ZERO, and it read as one.**
        //
        // `measure metal coordination between the protein and the metals`
        // on 1UBQ — which has no metals — printed its criteria line and a
        // dash, exactly as 1ATP's genuine zero does. A reader sees a
        // measurement with stated criteria and concludes the protein
        // coordinates no metal, when nothing was ever compared. That is
        // R2's plausible wrong answer in the one place a caption quotes.
        if selA.isEmpty || selB.isEmpty {
            let which = selA.isEmpty && selB.isEmpty
                ? "neither side resolved to an atom"
                : (selA.isEmpty ? "`\(rest[2])` resolved to no atoms"
                                : "`\(rest[3])` resolved to no atoms")
            print("measure   NOT MEASURED — \(which), so there was nothing "
                  + "to compare. This is not a zero: a zero means the test "
                  + "ran and found none.")
            exit(2)
        }
        guard let m = LoadDefaults.evaluate(statement, in: mz) else {
            // Says both possibilities and asserts neither. A kind the
            // grammar parses but cannot measure and a measurement that
            // genuinely resolves to nothing arrive here the same way, and
            // claiming one of them would be a guess printed as a finding.
            print("measure   NOT MEASURED — GAWP parsed `\(sentence)` and "
                  + "produced no result. Either `\(kindWord)` is not a "
                  + "kind it measures, or the two sides resolved to "
                  + "nothing comparable (\(selA.count) and \(selB.count) "
                  + "atoms). The kinds are: " + measurableKinds + ".")
            exit(2)
        }
        print("measure \(kindWord) — \(selA.count) vs \(selB.count) atoms")
        print(m.report)
        for p in m.pairs.prefix(10) {
            let ra = mz.residue(ofAtom: p.a), rb = mz.residue(ofAtom: p.b)
            print(String(format: "     %@%@/%@ %@ ··· %@%@/%@ %@   %.2f Å%@",
                         ra.compID, ra.authSeqID.map(String.init) ?? "?",
                         mz.chains[ra.chainIndex].authAsymID, mz.atomName(p.a),
                         rb.compID, rb.authSeqID.map(String.init) ?? "?",
                         mz.chains[rb.chainIndex].authAsymID, mz.atomName(p.b),
                         p.value, p.usedHydrogen ? "  (H)" : ""))
        }
        if m.pairs.count > 10 { print("     … \(m.pairs.count - 10) more") }

    case "palette":
        func pad(_ t: String, _ n: Int) -> String {
            t.count >= n ? t : t + String(repeating: " ", count: n - t.count)
        }
        print(pad("step", 8) + Palette.hues.map { pad($0, 9) }.joined())
        for step in Palette.Step.allCases {
            var line = pad(step.rawValue, 8)
            for h in Palette.hues {
                line += pad(Palette.colour(hue: h, step: step)!.hex, 9)
            }
            print(line)
        }
        print("\nmeasured OKLab lightness per step (must be equal across hues):")
        for step in Palette.Step.allCases {
            let ls = Palette.hues.map { Palette.colour(hue: $0, step: step)!.measuredLightness }
            let spread = (ls.max() ?? 0) - (ls.min() ?? 0)
            let mapped = Palette.hues.filter { Palette.colour(hue: $0, step: step)!.gamutMapped }
            // Never %s with a Swift String in String(format:) — it expects a
            // C string and segfaults rather than failing to compile.
            print("  " + pad(step.rawValue, 7)
                  + String(format: "target %.3f  measured %.4f–%.4f  spread %.5f  ",
                           step.lightness, ls.min() ?? 0, ls.max() ?? 0, spread)
                  + "gamut-mapped \(mapped.count)/12")
        }
        print("\ngreys: " + [0, 20, 50, 80, 100].map {
            "\($0)%=\(Palette.grey(percent: Float($0)).hex)" }.joined(separator: " "))

    case "ramps":
        for r in Ramps.all {
            // Monotonicity is only a claim about sequential ramps; a diverging
            // ramp is meant to be non-monotonic, so labelling it either way
            // misleads.
            let mono = r.kind == .sequential
                ? (r.isLightnessMonotonic() ? ", monotonic" : ", NOT monotonic")
                : ""
            print("\(r.name)  [\(r.kind.rawValue)\(mono)]"
                  + (r.convention.map { "  — \($0)" } ?? ""))
            print(r.legend().text.split(separator: "\n")
                    .dropFirst().joined(separator: "\n"))
            print()
        }
        print("Rule ①: sequential ramps must be monotonic in perceived lightness.")
        print("`rainbow` is the counter-example, which is why it is never a default.")

    case "bench":
        let counts = rest.compactMap { Int($0) }
        let sizes = counts.isEmpty ? [100_000, 500_000, 1_000_000, 2_000_000] : counts
        print("RENDERER.md §9 — impostor raster, GPU time for the pass alone")
        print("(excludes presentation, SSAO and UI composite; see Benchmark.swift)")
        print("")
        for n in sizes {
            let filled = try RenderBenchmark.impostorRaster(
                atoms: n, width: 1920, height: 1080, frames: 30,
                label: "filled sphere")
            print("  " + filled.line)
        }
        print("")
        print("§9 SSAO line (budget ~1.0 ms):")
        do {
            let rr = try ImpostorRenderer()
            let ao = try SSAOPass(device: rr.device)
            let n = 500_000
            let gg = try GPUGeometry(device: rr.device, atomCount: n)
            let cl = RenderBenchmark.syntheticAssembly(atoms: n)
            let pp = gg.positionRadius.contents()
                .bindMemory(to: Float.self, capacity: n * 4)
            for (i, a) in cl.enumerated() {
                pp[i*4] = a.0.x; pp[i*4+1] = a.0.y
                pp[i*4+2] = a.0.z; pp[i*4+3] = a.1
            }
            gg.write(colourIndices: [UInt8](repeating: 20, count: n))
            gg.write(visible: [Bool](repeating: true, count: n))
            let bb = Camera.boundingSphere(cl.map { SIMD4($0.0.x, $0.0.y, $0.0.z, $0.1) })
            var cc = Camera(isOrthographic: false)
            cc.frame(centre: bb.centre, radius: bb.radius)
            _ = try rr.render(geometry: gg, camera: cc, width: 1920, height: 1080)
            if let dt = rr.lastDepthTexture {
                var none: [UInt8]? = nil
                var ts: [Double] = []
                for _ in 0..<20 {
                    ts.append(try ao.run(depth: dt, camera: cc, readBack: &none).milliseconds)
                }
                ts.sort()
                print(String(format: "  ssao %d samples @ 1920x1080  median %.2f ms  min %.2f ms",
                             ao.sampleCount, ts[ts.count/2], ts[0]))
                // And at the interactive resolution the policy drops to.
                let d = ResolutionPolicy.default.dimensions(width: 1920, height: 1080,
                                                            interacting: true)
                _ = try rr.render(geometry: gg, camera: cc, width: d.width, height: d.height)
                if let dt2 = rr.lastDepthTexture {
                    var ts2: [Double] = []
                    for _ in 0..<20 {
                        ts2.append(try ao.run(depth: dt2, camera: cc, readBack: &none).milliseconds)
                    }
                    ts2.sort()
                    print(String(format: "  ssao at 0.7x (%dx%d)            median %.2f ms",
                                 d.width, d.height, ts2[ts2.count/2]))
                }
            }
        }
        print("")
        print("SYMMETRY_MAPS.md §1.1: a capsid as 35k atoms × 60 instances:")
        let inst = try RenderBenchmark.instancedAssembly()
        print("  " + inst.result.line)
        print(String(format: "  geometry %.1f MB instanced vs %.1f MB duplicated "
                     + "(%.0fx smaller)",
                     Double(inst.geometryBytes) / 1_048_576,
                     Double(inst.duplicatedBytes) / 1_048_576,
                     Double(inst.duplicatedBytes) / Double(max(inst.geometryBytes, 1))))
        print("")
        print("§9's named case is a capsid, which is a SHELL — far less overdraw:")
        for n in sizes {
            let shell = try RenderBenchmark.impostorRaster(
                atoms: n, width: 1920, height: 1080, frames: 30,
                label: "capsid shell ", shell: true)
            print("  " + shell.line)
        }

    case "ligands":
    // **WHICH LIGAND THE CARD OPENS ON, headless.** Marc: *"the main
    // ligand or cofactor (not crystallisation artifacts, use
    // navigation to switch if there are multiple)"*. The ranking is
    // in `GAWPData` so it can be checked without a window; this
    // prints it with the evidence each place rests on.
    guard let path = rest.first else { usage() }
    let url = URL(fileURLWithPath: path)
    let s = ["bcif", "bin"].contains(url.pathExtension.lowercased())
        ? try BinaryCIFReader().read(contentsOf: url)
        : try StructureFile.read(contentsOf: url)
    let ranked = LigandChoice.rank(in: s)
    guard !ranked.isEmpty else {
        print("nothing bound: no non-polymer component outside the solvent")
        break
    }
    print("\(ranked.count) candidate\(ranked.count == 1 ? "" : "s"), best first:")
    for (i, c) in ranked.enumerated() {
        let mark = i == 0 ? "->" : "  "
        print("\(mark) \(c.label)  \(c.name ?? "")")
        print("     \(c.reason)  (score \(Int(c.score)))")
    }

    case "contacts":
        // **THE SIXTH MARGIN TAB, HEADLESS.** Marc: *"Full PLIP table with
        // interaction types, atoms, distances, etc."*. The counts have
        // been in the margin panel since it was built and the rows behind
        // them were computed, passed in and dropped at the point of
        // drawing. This prints them.
        guard let path = rest.first else { usage() }
        let url = URL(fileURLWithPath: path)
        let s = ["bcif", "bin"].contains(url.pathExtension.lowercased())
            ? try BinaryCIFReader().read(contentsOf: url)
            : try StructureFile.read(contentsOf: url)
        var ligand = Selection(universe: s.atomCount)
        var environment = Selection(universe: s.atomCount)
        for i in 0..<s.atomCount {
            let r = s.residue(ofAtom: i)
            let polymer = s.entities[r.entityID]?.type == .polymer
            let water = ["HOH", "DOD", "WAT"].contains(r.compID.uppercased())
            if polymer || water { environment.insert(i) } else { ligand.insert(i) }
        }
        guard ligand.count > 0 else {
            print("no ligand, so there are no ligand contacts to table")
            break
        }
        let kinds = Interactions.profile(s, subject: ligand,
                                         environment: environment)
        let rows = ContactTable.rows(of: kinds, in: s)
        print("\(rows.count) contacts in \(kinds.count) kinds")
        var lastKind = ""
        for row in rows {
            if row.kind != lastKind {
                print("\n\(row.kind):")
                lastKind = row.kind
            }
            let detail = row.detail.map { "  [\($0)]" } ?? ""
            print(String(format: "  %-26s %-26s %5.2f A",
                         (row.subject as NSString).utf8String!,
                         (row.environment as NSString).utf8String!,
                         row.distance) + detail)
        }

    case "ask":
        // **THE CHAT TAB'S FACT HALF, HEADLESS.** Marc's first margin tab
        // answers two different kinds of question: ones that drive the
        // structure, which `translate` already compiles into grammar, and
        // ones that ask ABOUT it, which this answers. The split matters
        // because only the second kind needs a citation.
        //
        // With no question it prints the whole index, which is the honest
        // way to show what the panel can and cannot answer.
        guard let file = rest.first else { usage() }
        let asked = Array(rest.dropFirst()).joined(separator: " ")
        let fileURL = URL(fileURLWithPath: file)
        let structure = ["bcif", "bin"].contains(
            fileURL.pathExtension.lowercased())
            ? try BinaryCIFReader().read(contentsOf: fileURL)
            : try StructureFile.read(contentsOf: fileURL)
        // **THE STRUCTURE ALREADY CARRIES ITS HEADER.** `MMCIFReader`
        // sets `structure.header` as it reads the file, so re-parsing it
        // here would be a second reader of the same bytes — and the first
        // version of this command did exactly that before checking.
        // A .pdb file has no header read behind it and leaves this nil,
        // which is the honest outcome: `absent` then names the header as
        // the thing to fetch.
        let index = StructureFacts.build(structure: structure,
                                         header: structure.header)

        if asked.isEmpty {
            print("\(index.facts.count) facts about \(structure.id):")
            for f in index.facts {
                let shown = f.value.count > 72
                    ? String(f.value.prefix(69)) + "..." : f.value
                print("  \(f.key.padding(toLength: 18, withPad: " ", startingAt: 0))  \(shown)")
                print("  \(String(repeating: " ", count: 18))  via \(f.source.label)")
            }
            if !index.absent.isEmpty {
                print("\nnot loaded:")
                for a in index.absent { print("  \(a)") }
            }
        } else if let answer = index.answer(asked) {
            print(answer.sentence)
        } else {
            // **R2: LOUD.** A question this index cannot answer gets a
            // refusal naming the source that would have carried it, not a
            // nearest-fact guess dressed up as an answer.
            print(index.missing(for: asked))
            exit(3)
        }

    case "matrix":
        // **THE THIRD MARGIN TAB, HEADLESS.** Marc: *"Aligned residue vs
        // Scored residue matrix plot from alphafold.com for modeled
        // structures, for experimental structures, this will display RSRZ
        // vs residue"*. Two different files, so two different readings,
        // and the command tells them apart by what it is handed.
        guard let path = rest.first else { usage() }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        if path.lowercased().hasSuffix(".xml") {
            let report = try ValidationReport.read(data)
            let trace = report.rsrzTrace
            print("entry           : \(report.entryID ?? "unnamed")")
            print("residues        : \(report.residues.count) modelled")
            print("carrying RSRZ   : \(trace.count)")
            guard !trace.isEmpty else {
                print("RSRZ            : none, so there is nothing to plot")
                break
            }
            let values = trace.compactMap(\.rsrz)
            let low = values.min() ?? 0, high = values.max() ?? 0
            let mean = values.reduce(0, +) / Float(values.count)
            print("RSRZ range      : \(low) to \(high), mean \(mean)")
            print("outliers (> 2)  : \(report.outlierCount)")
            let rscc = report.residues.compactMap(\.rscc)
            if !rscc.isEmpty {
                let m = rscc.reduce(0, +) / Float(rscc.count)
                print("RSCC            : \(rscc.count) residues, mean \(m)")
            }
            print("worst five:")
            let worst = trace.sorted { ($0.rsrz ?? 0) > ($1.rsrz ?? 0) }
            for r in worst.prefix(5) {
                // One interpolated literal: a `+` chain of these, or a
                // bare `String.init` on an optional Float, is what the
                // type checker gave up on rather than diagnosed.
                let rsrz = r.rsrz ?? 0
                let rscc = r.rscc.map { String(describing: $0) } ?? "none"
                print("  \(r.name) \(r.number) of chain \(r.chain)  RSRZ \(rsrz)  RSCC \(rscc)")
            }
        } else {
            let pae = try PredictedAlignedError.read(data)
            print("residues        : \(pae.count)")
            print("matrix          : \(pae.count) x \(pae.count)")
            print("stated maximum  : \(pae.maximum) A")
            print("worst value     : \(pae.worst) A")
            // **THE DIAGONAL IS THE CHECK.** Aligning on a residue and
            // scoring that same residue is zero by construction, so a
            // non-zero diagonal means the matrix was read transposed,
            // ragged, or into the wrong indices.
            var diagonal: Float = 0
            for i in 0..<pae.count {
                diagonal = max(diagonal, pae.value(aligned: i, scored: i) ?? 99)
            }
            print("worst diagonal  : \(diagonal) A (0 if read correctly)")
            let corner = pae.value(aligned: 0, scored: pae.count - 1) ?? 0
            let mirror = pae.value(aligned: pae.count - 1, scored: 0) ?? 0
            print("first vs last   : \(corner) A aligned on the first, \(mirror) A aligned on the last")
        }

    case "component":
        // **THE LIGAND CARD, HEADLESS.** Marc's fifth margin tab wants a
        // depiction with `MW · cLogP · TPSA` under it. This is the half a
        // terminal can check: the same numbers, from the same dictionary
        // entry, with each method named beside its figure.
        //
        // It takes a path to a Chemical Component Dictionary file rather
        // than a three-letter code: a code would fetch, and a command that
        // reaches the network to print a number is one nobody can run on a
        // committed fixture. `gawp-cli fetch ccd ATP --out x.cif` is the
        // step before this one, and it writes the egress ledger.
        guard let path = rest.first else { usage() }
        let cu = URL(fileURLWithPath: path)
        guard let comp = try ChemComponent.read(
            text: try String(contentsOf: cu, encoding: .utf8)) else {
            FileHandle.standardError.write(Data(
                "component  \(path) carries no _chem_comp_atom loop, so it is not a dictionary entry\n".utf8))
            exit(1)
        }
        print("component \(comp.id)  \(comp.name ?? "(unnamed)")")
        if let f = comp.formula { print("formula   \(f)") }
        // The entry's own weight first, the computed one as the check —
        // see `ComponentRef.formulaWeight`.
        if let w = comp.formulaWeight {
            print(String(format: "MW        %.2f Da  (the entry's own figure)", w))
        } else if let w = comp.formula.flatMap({
            ChemicalFormula($0)?.molecularWeight }) {
            print(String(format: "MW        %.2f Da  (computed; the entry states none)", w))
        } else {
            print("MW        not computed — the entry states no formula")
        }
        let tpsa = PolarSurfaceArea.of(comp)
        if tpsa.unmatched.isEmpty {
            print(String(format: "TPSA      %.2f A^2  (%@)", tpsa.value,
                         tpsa.method))
            print(String(format: "          %.2f A^2 with S and P, which is what PubChem publishes",
                         tpsa.includingSulfurAndPhosphorus))
        } else {
            print("TPSA      not computed — Ertl's table does not cover "
                  + tpsa.unmatched.prefix(6).joined(separator: ", "))
        }
        let logp = CrippenLogP.of(comp)
        if let v = logp.value {
            print(String(format: "cLogP     %.2f  (%@)", v, logp.method))
        } else {
            print("cLogP     not computed — \(logp.absence ?? "no reason given")")
        }
        print("atoms     \(comp.atoms.count) (\(comp.heavyAtoms.count) heavy), "
              + "\(comp.bonds.count) bonds")
        let aromatic = comp.atoms.filter(\.isAromatic).count
        if aromatic > 0 { print("aromatic  \(aromatic) atoms") }
        // **THE DRAWING, AS DATA.** `--depict <out.json>` writes the 2-D
        // layout the margin's ligand card draws: unit coordinates with y
        // down, the label at each vertex, and the bonds between them. The
        // panel draws the same `LigandDepiction.Layout` natively; this is
        // how it can be checked without a window, and how a drawing can be
        // LOOKED at rather than asserted about.
        if let out = flagValue("--depict") {
            let layout = LigandDepiction.place(comp)
            if let why = layout.refusal {
                print("depict    not drawn — \(why)")
            } else {
                let rings = MolecularRings.smallest(in: comp)
                print("depict    \(layout.atoms.count) atoms, "
                      + "\(layout.bonds.count) bonds, \(rings.count) ring(s) "
                      + "in \(MolecularRings.systems(rings).count) system(s)")
                var json = "{\n  \"id\": \"\(comp.id)\",\n  \"atoms\": [\n"
                json += layout.atoms.map { a in
                    "    {\"x\": \(a.x), \"y\": \(a.y), \"element\": "
                        + "\"\(a.element)\", \"label\": "
                        + (a.label.map { "\"\($0)\"" } ?? "null") + "}"
                }.joined(separator: ",\n")
                json += "\n  ],\n  \"bonds\": [\n"
                json += layout.bonds.map { b in
                    "    {\"a\": \(b.a), \"b\": \(b.b), \"order\": "
                        + "\"\(b.order.rawValue)\", \"aromatic\": \(b.isAromatic)}"
                }.joined(separator: ",\n")
                json += "\n  ]\n}\n"
                try json.write(toFile: out, atomically: true, encoding: .utf8)
                print("wrote     \(out)")
            }
        }

    case "bonds":
        guard let path = rest.first else { usage() }
        let bu = URL(fileURLWithPath: path)
        let bs = ["bcif", "bin"].contains(bu.pathExtension.lowercased())
            ? try BinaryCIFReader().read(contentsOf: bu)
            : try StructureFile.read(contentsOf: bu)
        let bt = bs.inferBonds()
        print("\(bs.id)  \(bt.count) bonds over \(bs.atomCount) atoms")
        let inter = bt.bonds.filter(\.interResidue).count
        print("  inter-residue  \(inter)   intra-residue \(bt.count - inter)")
        // Valence histogram by element, which is where bad inference shows.
        var bad: [String] = []
        var hist: [String: [Int: Int]] = [:]
        let limits: [UInt8: Int] = [1: 1, 6: 4, 7: 4, 8: 2, 16: 2]
        for i in 0..<bs.atomCount {
            let z = bs.atoms.elementZ[i]
            let v = bt.valence(of: i)
            let sym = ["1": "H", "6": "C", "7": "N", "8": "O", "16": "S"]["\(z)"] ?? "Z\(z)"
            hist[sym, default: [:]][v, default: 0] += 1
            if let lim = limits[z], v > lim {
                let r = bs.residue(ofAtom: i)
                if bad.count < 6 {
                    bad.append("\(r.compID)\(r.authSeqID.map(String.init) ?? "?")"
                               + " \(bs.atomName(i)) valence \(v) > \(lim)")
                }
            }
        }
        for sym in ["H", "C", "N", "O", "S"] where hist[sym] != nil {
            let h = hist[sym]!.sorted { $0.key < $1.key }
                .map { "\($0.key):\($0.value)" }.joined(separator: " ")
            print("  \(sym) valences  \(h)")
        }
        print(bad.isEmpty ? "  no over-valent atoms"
                          : "  OVER-VALENT: " + bad.joined(separator: ", "))
        // Disulfides.
        let ss = bt.bonds.filter {
            bs.atoms.elementZ[Int($0.a)] == 16 && bs.atoms.elementZ[Int($0.b)] == 16
        }
        print("  disulfides     \(ss.count)")
        // Waters must be unbonded.
        let wat = (0..<bs.atomCount).filter { bs.residue(ofAtom: $0).compID == "HOH" }
        print("  water bonds    \(wat.reduce(0) { $0 + bt.valence(of: $1) }) (must be 0)")

    case "allowed":
        let prefix = rest
        let words = Continuations.allowed(after: prefix).sorted()
        print("prefix: \(prefix.joined(separator: " ").isEmpty ? "<empty>" : prefix.joined(separator: " "))")
        print("may end here: \(Continuations.mayEnd(prefix))")
        print("\(words.count) continuation(s): \(words.joined(separator: " · "))")

    case "omit":
        // TASK 4.5 — an omit difference map with automatic signed contours.
        // The canonical reason to look at one: leave the ligand out of the
        // calculation and positive density appears exactly where it sits.
        let oargs = positionals(rest)
        guard oargs.count >= 2 else {
            print("usage: gawp-cli omit <structure.cif> <out.png> "
                  + "[--sigma <n>]", to: &stdErr)
            exit(2)
        }
        let ost = try StructureFile.read(
            contentsOf: URL(fileURLWithPath: oargs[0]))
        let oEngine = SelectionEngine(structure: ost)
        let allAtoms = Array(0..<ost.atomCount)
        let ligand = try oEngine.resolve(
            Canon.parse("show the ligand").object!)
        let omitted = Set((0..<ost.atomCount).filter(ligand.contains))
        guard !omitted.isEmpty else {
            print("this structure has no ligand to omit", to: &stdErr)
            exit(2)
        }
        guard let diff = DensityField.omit(for: ost, all: allAtoms,
                                           omitted: omitted) else {
            print("could not compute an omit map", to: &stdErr); exit(1)
        }
        let dstats = DensityField.statistics(diff.samples)
        let contours = DifferenceContours(
            level: Float(flagValue("--sigma") ?? "") ?? 3.0)
        print(String(format: "omit      %d atoms omitted, sigma %.3f",
                     omitted.count, dstats.sigma), to: &stdErr)
        // §1 APPLIES TO AUTOMATIC BEHAVIOUR TOO. The contours were not asked
        // for, so the script is the only place a user can find out what was
        // drawn.
        for line in DifferenceMapStyling.scriptLines(
            contours, map: "the difference map",
            carvedAround: "the ligand") {
            print("script    \(line)", to: &stdErr)
        }
        // The error, not a guess at it — see the note in ExecuteScript.
        let orend: ImpostorRenderer
        do { orend = try ImpostorRenderer() } catch {
            print("renderer unavailable: \(error)", to: &stdErr)
            print("  (a Metal shader that fails to compile arrives here too)",
                  to: &stdErr)
            exit(1)
        }
        let omarch = try SurfaceRaymarch(device: orend.device)
        guard try omarch.upload(samples: diff.samples,
                                dimensions: diff.dimensions,
                                origin: diff.origin,
                                spacing: diff.spacing) else {
            print("volume too large", to: &stdErr); exit(1)
        }
        var ocam = Camera(isOrthographic: true)
        var olo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var ohi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for i in omitted {
            let q = SIMD3(ost.atoms.x[i], ost.atoms.y[i], ost.atoms.z[i])
            olo = simd_min(olo, q); ohi = simd_max(ohi, q)
        }
        // Framed on the OMITTED atoms, because they are the subject: a map
        // framed on the whole protein shows a speck.
        ocam.frame(centre: (olo + ohi) * 0.5,
                   radius: simd_length(ohi - olo) * 0.5 + 4)
        let oframe = try orend.renderSurface(
            omarch, camera: ocam, width: 900, height: 700,
            occlusionRays: 4, samples: 4,
            signed: contours, sigma: dstats.sigma)
        try RasterExport.writePNG(oframe, dpi: 300, to: oargs[1])
        print("wrote \(oargs[1])")

    case "density":
        // TASK 4.3. A raymarched isosurface over a density volume, with the
        // contour as a UNIFORM — so a slider costs one shader parameter and
        // not a rebuild, which is the task's whole acceptance criterion.
        let dargs = positionals(rest)
        guard dargs.count >= 2 else {
            print("usage: gawp-cli density <structure.cif> <out.png> "
                  + "[--sigma <n>] [--resolution <A>]", to: &stdErr)
            exit(2)
        }
        let dst = try StructureFile.read(
            contentsOf: URL(fileURLWithPath: dargs[0]))
        let dsel = try SelectionEngine(structure: dst)
            .resolve(Canon.parse("show the protein").object!)
        let dAtoms = (0..<dst.atomCount).filter(dsel.contains)
        let resolution = Float(flagValue("--resolution") ?? "") ?? 2.0
        let dt0 = Date()
        guard let grid = DensityField.compute(for: dst, atoms: dAtoms,
                                              resolution: resolution) else {
            print("could not compute a density", to: &stdErr); exit(1)
        }
        let stats = DensityField.statistics(grid.samples)
        let sigma = Float(flagValue("--sigma") ?? "") ?? 1.5
        let level = stats.mean + sigma * stats.sigma
        print(String(format: "density   %dx%dx%d voxels, mean %.3f sigma "
                     + "%.3f, contour %.1f sigma = %.3f, in %.2fs",
                     grid.dimensions.x, grid.dimensions.y, grid.dimensions.z,
                     stats.mean, stats.sigma, sigma, level,
                     Date().timeIntervalSince(dt0)), to: &stdErr)

        guard let dr = try? ImpostorRenderer() else {
            print("no Metal device", to: &stdErr); exit(1)
        }
        let dmarch = try SurfaceRaymarch(device: dr.device)
        guard try dmarch.upload(samples: grid.samples,
                                dimensions: grid.dimensions,
                                origin: grid.origin,
                                spacing: grid.spacing) else {
            print("volume too large to upload", to: &stdErr); exit(1)
        }
        var dcam = Camera(isOrthographic: true)
        let centre = grid.origin + SIMD3<Float>(
            Float(grid.dimensions.x), Float(grid.dimensions.y),
            Float(grid.dimensions.z)) * grid.spacing * 0.5
        dcam.frame(centre: centre,
                   radius: Float(max(grid.dimensions.x, grid.dimensions.z))
                           * grid.spacing * 0.5)
        let dframe = try dr.renderSurface(
            dmarch, camera: dcam, width: 900, height: 700,
            occlusionRays: Int(flagValue("--ao") ?? "") ?? 0,
            samples: Int(flagValue("--samples") ?? "") ?? 1,
            isDensity: true, isoLevel: level)
        try RasterExport.writePNG(dframe, dpi: 300, to: dargs[1])
        print("wrote \(dargs[1])")

    case "pathtrace":
        // TIER C. Traced through Metal RT custom intersection functions over
        // the same analytic spheres tier A draws — §1's "one geometry, two
        // renderers" — and accumulated by the same means tier B settles with.
        let pargs = positionals(rest)
        guard pargs.count >= 2 else {
            print("usage: gawp-cli pathtrace <structure.cif> <out.png> "
                  + "[--samples <n>] [--bounces <n>]", to: &stdErr)
            exit(2)
        }
        let pst = try StructureFile.read(
            contentsOf: URL(fileURLWithPath: pargs[0]))
        let psel = try SelectionEngine(structure: pst)
            .resolve(Canon.parse("show the protein").object!)
        let pattrs = pst.renderAttributes(visible: psel)
        guard let pr = try? ImpostorRenderer() else {
            print("no Metal device", to: &stdErr); exit(1)
        }
        let tracer: RayTracedTierC
        do { tracer = try RayTracedTierC(device: pr.device) } catch {
            // REPORTED, not worked around. Falling back to tessellation would
            // change a sphere's silhouette into something resolution-
            // dependent and the user would never learn which they got.
            print("this device cannot ray trace: \(error)", to: &stdErr)
            exit(1)
        }
        var pSpheres: [SIMD4<Float>] = []
        var pColours: [UInt8] = []
        for (i, v) in pattrs.positionRadius.enumerated()
        where psel.contains(i) {
            pSpheres.append(SIMD4(v.x, v.y, v.z, v.radius))
            pColours.append(i < pattrs.colourIndex.count
                            ? pattrs.colourIndex[i] : 0)
        }
        try tracer.build(positionRadius: pSpheres, colourIndices: pColours)

        var pcam = Camera(isOrthographic: false)
        var plo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var phi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for v in pSpheres {
            plo = simd_min(plo, SIMD3(v.x, v.y, v.z))
            phi = simd_max(phi, SIMD3(v.x, v.y, v.z))
        }
        pcam.frame(centre: (plo + phi) * 0.5,
                   radius: simd_length(phi - plo) * 0.5 + 2)
        let pSamples = Int(flagValue("--samples") ?? "") ?? 64
        let pBounces = Int(flagValue("--bounces") ?? "") ?? 3
        let pt0 = Date()
        let pframe = try pr.renderTraced(tracer, camera: pcam,
                                         width: 900, height: 700,
                                         samples: pSamples,
                                         bounces: pBounces,
                                         denoise: rest.contains("--denoise"))
        print(String(format: "pathtrace %d atoms, %d samples x %d bounces "
                     + "in %.2fs", pSpheres.count, pSamples, pBounces,
                     Date().timeIntervalSince(pt0)))
        try RasterExport.writePNG(pframe, dpi: 300, to: pargs[1])
        print("wrote \(pargs[1])")

    case "raymarch":
        // Renders a surface through TASK 4.1's raymarcher rather than the
        // mesher, so the interactive path can be looked at rather than only
        // measured. `--ao <n>` adds tier C's secondary rays.
        let qargs = positionals(rest)
        guard qargs.count >= 2 else {
            print("usage: gawp-cli raymarch <structure.cif> <out.png> "
                  + "[--ao <rays>] [--samples <n>]", to: &stdErr)
            exit(2)
        }
        let st = try StructureFile.read(
            contentsOf: URL(fileURLWithPath: qargs[0]))
        let sel = try SelectionEngine(structure: st)
            .resolve(Canon.parse("show the protein").object!)
        let atomList = (0..<st.atomCount).filter(sel.contains)
        guard let sdf = SurfaceBuilder.field(for: st, atoms: atomList) else {
            print("no field", to: &stdErr); exit(1)
        }
        guard let r = try? ImpostorRenderer() else {
            print("no Metal device", to: &stdErr); exit(1)
        }
        let march = try SurfaceRaymarch(device: r.device)
        guard try march.upload(sdf) else {
            print("field too large to upload", to: &stdErr); exit(1)
        }
        let rays = Int(flagValue("--ao") ?? "") ?? 0
        let shots = Int(flagValue("--samples") ?? "") ?? 1
        var cam = Camera(isOrthographic: true)
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for i in atomList {
            let q = SIMD3(st.atoms.x[i], st.atoms.y[i], st.atoms.z[i])
            lo = simd_min(lo, q); hi = simd_max(hi, q)
        }
        let centre = (lo + hi) * 0.5
        cam.frame(centre: centre, radius: simd_length(hi - lo) * 0.5 + 3)
        let t0 = Date()
        // §6's material, named on the command line so the difference can be
        // seen rather than argued about.
        let materialName = flagValue("--material") ?? "matte"
        let material = Material(rawValue: materialName) ?? .matte
        // §6's lighting preset, named on the command line for the same
        // reason the material is: so the difference can be SEEN rather than
        // argued about. Three point is §6's own default.
        let lightingName = flagValue("--lighting") ?? "three point"
        guard let lighting = Lighting(rawValue: lightingName) else {
            // LOUD. A misspelled preset silently falling back to the default
            // would produce a figure that looks fine and is not the one asked
            // for, which is the whole class of error §6's named presets exist
            // to remove.
            let names = Lighting.allCases.map(\.rawValue)
            print("unknown lighting '\(lightingName)'; §6 names: "
                  + names.joined(separator: ", "), to: &stdErr)
            exit(2)
        }
        let frame = try r.renderSurface(march, camera: cam,
                                        width: 900, height: 700,
                                        occlusionRays: rays, samples: shots,
                                        material: material,
                                        lighting: lighting)
        // "0 rays" WAS TRUE AND READ AS FALSE.
        //
        // `rays` counts AMBIENT-OCCLUSION rays, which default to none — so a
        // raymarch that marched 630,000 primary rays and produced a correct
        // surface reported "0 rays x 1 samples". Literally accurate, and it
        // says the work did not happen.
        //
        // A statistic that reads as the opposite of what it measures is the
        // same failure as a status written from types, in one line of
        // output: the number was right and the sentence was wrong.
        print(String(format:
            "raymarch  %d primary rays · %d AO rays · %d samples in %.2fs",
            900 * 700, rays, shots, Date().timeIntervalSince(t0)))
        try RasterExport.writePNG(frame, dpi: 300, to: qargs[1])
        print("wrote \(qargs[1])")

    case "render":
        // GAWP producing an actual figure — the half of task 4.16 that was
        // planned but never written. `Exporter.plan` decided the width, dpi,
        // layer split and type legibility and produced no file, so "export"
        // was a correctly-reasoned intention. G4's side-by-side comparison
        // against PyMOL is what made that visible: GAWP could describe the
        // figure it would make and could not make one.
        let rargs = positionals(rest)
        guard rargs.count >= 2 else {
            print("usage: gawp-cli render <structure.cif> <out.png> "
                  + "[\"<statement>\"] [--preset <name>]", to: &stdErr)
            exit(2)
        }
        var structure = try StructureFile.read(
            contentsOf: URL(fileURLWithPath: rargs[0]))
        if let note = AnnotationSource.annotate(
            &structure, at: URL(fileURLWithPath: rargs[0])) {
            print(note, to: &stdErr)
        }
        let outPath = rargs[1]
        // **THE DEFAULT SUBJECT, named once.** A camera-only statement
        // falls back to exactly this, so `render … "look at the ligand"`
        // draws what `render …` with no statement at all draws.
        let defaultSubject = "show the protein as spheres"
        let phrase = rargs.count > 2 ? rargs[2] : defaultSubject

        // EXTRA STATEMENTS ARE REFUSED, NOT IGNORED.
        //
        // `render` takes ONE statement. Given two, it rendered the first and
        // dropped the second without a word — so
        //
        //   render x.cif out.png "show the protein as cartoon" \
        //                        "colour the protein by B-factor"
        //
        // produced an uncoloured figure, byte-identical to the same command
        // without the colour line. Every `colour … by …` scheme appeared to
        // do nothing, when in fact none of them was ever read.
        //
        // A silently dropped statement is the exact shape R2 forbids: the
        // command succeeded, printed a figure, and the script said something
        // the image did not.
        let extra = positionals(Array(rargs.dropFirst(3)))
        if !extra.isEmpty {
            print("""
                render takes ONE statement and was given \(extra.count + 1).
                It rendered the first and would have dropped: \
                \(extra.joined(separator: " · "))

                A figure built from several statements is a script, so use:
                  gawp-cli run <file.gawp> --export <preset> --out <file>
                """, to: &stdErr)
            exit(2)
        }

        // The selection comes from the grammar, so what is rendered is what a
        // script says — not a separate code path that happens to agree.
        var statement = try Canon.parse(phrase)

        // **THE GROUND IS THE FOURTH PATH, and it was the one still
        // refusing.** `colour the background in white` is honoured by the
        // app, by `executeScript` on export, and (since tonight) by `run`.
        // `render` answered
        //
        //   error: 'the background' is not an atom selection … `colour the
        //   background in white` sets it.
        //
        // naming the sentence that had just produced it. One sentence, four
        // paths, and the count of paths is why "fixed" meant nothing: each
        // was fixed where it was found.
        //
        // A ground statement renders the DEFAULT subject on that ground,
        // which is what `render` does for any statement that is not a style.
        var declaredGround: String?
        if let g = SceneState.declaredGround(statement) {
            declaredGround = g
            // The subject is the default one, because the statement named no
            // atoms — and it is SAID, so nobody reads the figure as proof
            // that `colour the background` draws a cartoon.
            statement = try Canon.parse("show the protein as cartoon")
            print("ground    \(g) · with \(statement.render())")
        }
        // **A CAMERA STATEMENT IS NOT AN ATOM SELECTION, and `render`
        // handed it to the engine anyway.**
        //
        // `turn the view 90 degrees about y` came back as
        //
        //     'the view' is not an atom selection: it is the camera.
        //     `turn the view 90 degrees about y` ... move and name it
        //
        // which recommends, inside its own refusal, the very sentence
        // that produced it. The engine's message is right about the
        // language -- `ViewStatements.apply` executes that sentence, and
        // `gawp-cli run` has always done so. It was right about every
        // path but the one it was printed on, which is the same shape as
        // `colour the background in white` above.
        //
        // So `render` takes it too. It is one statement, a camera
        // statement is one statement, and the subject is the default one
        // because the sentence named no atoms. Applied after the framing
        // below: turning a camera that has not been pointed anywhere yet
        // turns nothing.
        let cameraLine: String? =
            ViewStatements.isCameraStatement(statement)
                ? statement.render() : nil
        // **ALWAYS the default subject, not only when the sentence named
        // none.** `turn the view ...` HAS an object -- `the view` -- and
        // that object is the camera, which is exactly what the engine
        // refuses. The figure is the default subject; the sentence moves
        // the camera over it. `look at the ligand` keeps its noun, which
        // `ViewStatements.apply` resolves through the closure below.
        //
        // **AND THE DEFAULT SUBJECT IS THE ORDINARY ONE**, which shows
        // the small molecules along with the protein. Marc, 2026-12-04:
        // *"'look at the ligand' should show both components unless one
        // is explicitly asked to be hidden, make this logic so
        // throughout."* The first version substituted `show the protein
        // as cartoon`, so looking at the ligand hid it -- a camera verb
        // deciding what is visible, which is not its job.
        if cameraLine != nil {
            statement = try Canon.parse(defaultSubject)
        }
        guard let object = statement.object else {
            print("that statement selects nothing", to: &stdErr); exit(2)
        }
        // THE RANKING PROPERTY, from the statement's own `by …` modifier.
        //
        // The engine sees only the noun phrase, so a superlative has no way
        // to know what to rank by unless the caller says. Without it `the top
        // 5 residues by B-factor` selected all 134 residues of ubiquitin.
        var engine = SelectionEngine(structure: structure)
        // One statement and no script: nothing has been hidden, so
        // everything loaded is on show. `run` is where a script's hides
        // are read, and the coverage harness asks the question there.
        engine.onShow = structure.selection { _ in true }
        engine.rankingProperty = statement.modifiers
            .first { $0.kind == .byProperty }?
            .canonical.replacingOccurrences(of: "by ", with: "")
        let selection = try engine.resolve(object)
        let attrs = structure.renderAttributes(visible: selection)
        // ORIENTED, not merely centred. Without this the view is whatever
        // orientation the coordinates were deposited in — which put the
        // camera straight down a B-DNA helix axis and rendered the duplex as
        // two concentric circles.
        var oriented: [SIMD3<Float>] = []
        for (i, v) in attrs.positionRadius.enumerated()
        where selection.contains(i) {
            oriented.append(SIMD3(v.x, v.y, v.z))
        }

        // The preset decides the pixel width and the dpi, through the same
        // `Exporter.plan` the export command uses — one place deciding what a
        // Nature column is.
        let presetName = { () -> String in
            if let i = rest.firstIndex(of: "--preset"), i + 1 < rest.count {
                return rest[i + 1]
            }
            return "nature-single"
        }()
        // **A MISSPELLED PRESET USED TO FALL BACK SILENTLY.** The `?? 
        // .natureSingle` here meant `--preset natrue-double` wrote a
        // single-column figure and said nothing, while `--export` on the same
        // names refuses and lists them. Two paths choosing the same preset,
        // one honest and one quiet; the quiet one is the kind of thing this
        // app exists not to do. The name is now checked the same way
        // `--export` checks it, with the same message.
        guard let preset = (JournalPreset.allCases.first {
            $0.rawValue.lowercased().replacingOccurrences(of: " ", with: "-")
                .hasPrefix(presetName.lowercased())
        }) else {
            let names = JournalPreset.allCases.map {
                $0.rawValue.lowercased()
                    .replacingOccurrences(of: " ", with: "-")
            }
            print("unknown export preset; try one of: "
                  + names.joined(separator: ", "), to: &stdErr)
            exit(2)
        }
        let plan = try Exporter.plan(ExportRequest(
            preset: preset,
            composedWidthMillimetres: preset.widthMillimetres,
            contents: [.impostorSpheres]))

        let renderer = try ImpostorRenderer()
        let geometry = try GPUGeometry(device: renderer.device,
                                       atomCount: attrs.atomCount)
        let pr = geometry.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: attrs.atomCount * 4)
        for (i, v) in attrs.positionRadius.enumerated() {
            pr[i * 4] = v.x; pr[i * 4 + 1] = v.y
            pr[i * 4 + 2] = v.z; pr[i * 4 + 3] = v.radius
        }
        // APPLY THE STATEMENT'S COLOUR, not just its selection.
        //
        // The render path resolved the selection from the grammar and threw
        // the styling away, so `show ATP as spheres with yellow carbons`
        // produced exactly the same grey image as `show ATP as spheres`. Found
        // by rendering both for G4's comparison and seeing identical files —
        // a figure that ignores half the statement that asked for it is not a
        // figure of that statement.
        //
        // The palette texture is `[grey 80] + Palette.all`, so an entry's
        // index is its position in `Palette.all` plus one. Read from the live
        // palette rather than a table, so adding a colour cannot leave the
        // renderer behind.
        var colours = attrs.colourIndex
        let colourWords = statement.modifiers
            .filter { $0.kind == .inColour || $0.kind == .withDecoration }
            .flatMap { $0.canonical.split(separator: " ").map(String.init) }
        if let name = colourWords.first(where: { w in
            Palette.all.contains { $0.name == w }
        }), let idx = Palette.all.firstIndex(where: { $0.name == name }) {
            let paletteIndex = UInt8(min(idx + 1, 255))
            for i in 0..<colours.count where attrs.visible.contains(i) {
                colours[i] = paletteIndex
            }
            print("colour    \(name) → palette index \(paletteIndex)",
                  to: &stdErr)
        }

        // `colour NOUN by PROPERTY` — the half of the colour verb that drew
        // nothing. Every one of the eighteen properties parsed, applied, and
        // rendered a UNIFORM GREY, because nothing read `byProperty` back out.
        for m in statement.modifiers where m.kind == .byProperty {
            let word = m.canonical.hasPrefix("by ")
                ? String(m.canonical.dropFirst(3)) : m.canonical
            // `by <property> from N to M` carries its range in the same
            // modifier; the property is the first word of it.
            let property = word.components(separatedBy: " from ")[0]
            if let scheme = ColourScheme.indices(for: property,
                                                 in: structure) {
                var painted = 0
                for i in 0..<colours.count
                where attrs.visible.contains(i) && i < scheme.count {
                    colours[i] = scheme[i]
                    painted += 1
                }
                let distinct = Set(scheme.prefix(colours.count)).count
                print("colour    by \(property) → \(distinct) distinct "
                      + "over \(painted) atoms", to: &stdErr)
            } else {
                // LOUD, per R2. A property this version cannot compute must
                // not silently leave the figure one colour — that is exactly
                // how `colour by chain` went unnoticed.
                let n = MissingInput.note(for: property, in: structure)
                print("colour    by \(property) \(n.prefix) — \(n.reason)",
                      to: &stdErr)
            }
        }
        geometry.write(colourIndices: colours)
        geometry.write(visible: (0..<attrs.atomCount).map {
            attrs.visible.contains($0)
        })

        var camera = Camera(isOrthographic: false)
        // FRAMED ON WHAT IS SELECTED, not on the whole file: a figure of the
        // ATP site should not be framed on the crystal. Computed here from the
        // selected atoms, because `RenderAttributes` deliberately carries no
        // camera logic.
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for i in 0..<attrs.atomCount where attrs.visible.contains(i) {
            let a = attrs.positionRadius[i]
            lo = simd_min(lo, SIMD3(a.x, a.y, a.z))
            hi = simd_max(hi, SIMD3(a.x, a.y, a.z))
        }
        let centre = (lo + hi) * 0.5
        // The BOUNDING SPHERE of the atoms, not half the box diagonal.
        //
        // Half the diagonal is the bounding sphere of the BOX, which
        // over-estimates for anything non-cubic — a protein is not a cube, so
        // the first render came out with the subject at about 70% of the frame
        // and wide empty margins. Side by side with PyMOL, whose `orient` fills
        // the canvas, that reads as a worse figure for no reason other than
        // arithmetic.
        var r2: Float = 0
        for i in 0..<attrs.atomCount where attrs.visible.contains(i) {
            let a = attrs.positionRadius[i]
            let d = SIMD3(a.x, a.y, a.z) - centre
            r2 = max(r2, simd_length_squared(d) )
        }
        let radius = max(r2.squareRoot(), 1)
        // Orient BEFORE framing: the extent a camera must cover does not
        // depend on the direction it looks from, but reading it the other way
        // round would be a trap to leave for later.
        camera.orient(oriented)
        // On the SCREEN extents; `centre` and `radius` above stay because the
        // export plan reports them.
        var spheres: [SIMD4<Float>] = []
        for (i, v) in attrs.positionRadius.enumerated()
        where selection.contains(i) {
            spheres.append(SIMD4(v.x, v.y, v.z, v.radius))
        }
        camera.frame(points: spheres, aspect: 4.0 / 3.0)
        // **AND THEN THE CAMERA STATEMENT, if that is what this was.**
        //
        // After the framing, not before: `turn the view 90 degrees about
        // y` composes onto where the camera is pointing, and a camera
        // that has not been pointed anywhere yet turns nothing visible.
        // The same order the app uses, and the same `ViewStatements.apply`
        // the app and `gawp-cli run` both call -- so one sentence cannot
        // mean three things.
        if let cameraLine {
            let said = ViewStatements.apply(
                [cameraLine], to: &camera, aspect: 4.0 / 3.0
            ) { phrase in
                // **`Camera.spheres(of:in:)`, the same helper the script
                // path uses.**
                //
                // The first version built these from
                // `renderAttributes(visible:)`, which returns the WHOLE
                // structure with visibility carried another way: `look at
                // the ligand` resolved 31 atoms and handed the camera
                // 3070 spheres, so it framed the protein and reported
                // `look at the ligand` while doing nothing of the sort.
                // The report was true and described the wrong data.
                var engine = SelectionEngine(structure: structure)
                guard let sel = try? engine.resolve(phrase),
                      sel.count > 0 else { return nil }
                return Camera.spheres(of: Array(sel.atomIndices),
                                      in: structure)
            }
            for line in said { print("view      \(line)") }
            if said.isEmpty {
                // R2: a camera sentence that changed nothing says so,
                // rather than writing a figure that looks like a refusal
                // nobody reported.
                FileHandle.standardError.write(Data(
                    "render    `\(cameraLine)` moved no camera\n".utf8))
                exit(1)
            }
        }
        _ = (centre, radius)

        // THE FIGURE OWNS ITS BACKGROUND (`STYLE.md` §7). `FigureAppearance`
        // has modelled this since task 4.15 and the render path ignored it,
        // so the first figure GAWP ever produced came out on a BLACK ground —
        // in a Nature single column, which is exactly what §7 exists to
        // prevent. Found by rendering it next to PyMOL's, which is what G4's
        // comparison is for.
        var figure = FigureAppearance()
        if let i = rest.firstIndex(of: "--ground"), i + 1 < rest.count {
            figure.background = rest[i + 1]
        }
        // **THE STATEMENT OUTRANKS THE FLAG**, because the script is the
        // state (§1) and `--ground` is a convenience for a structure with no
        // script at all. A figure whose script says white and whose flag says
        // black is a figure that cannot be reproduced from its own script.
        if let g = declaredGround { figure.background = g }
        // `white` and `black` are the journal/slide grounds §7 names; anything
        // else goes through the same hue table the grammar uses, so a figure's
        // ground cannot be a colour the language cannot say.
        let ground: Colour = {
            switch figure.background {
            case "white": return Palette.white
            case "black": return Palette.black
            default:
                return Palette.colour(hue: figure.background)
                    ?? Palette.white
            }
        }()

        // CARTOON, through the same RibbonBuilder/RibbonMesh path the app
        // uses. Wiring it in the app without ever looking at one would have
        // been the same mistake as every other gap today: correct code, no
        // evidence.
        var ribbonMesh: RibbonMesh?
        // EVERY polymer style, through the same exact lookup the app uses.
        //
        // This read `styleWord.contains("cartoon")`, which drew a cartoon for
        // `as cartoon` and nothing for tube, worm or trace — all three already
        // implemented in `RibbonProfile`. The `contains` also hid that
        // `canonical` renders the whole modifier ("as cartoon", not
        // "cartoon"), a bug an exact lookup surfaced immediately. Substring
        // matching has been the wrong instrument four times today.
        let canonical = statement.modifiers
            .first { $0.kind == .asStyle }?.canonical ?? ""
        let styleWord = canonical.hasPrefix("as ")
            ? String(canonical.dropFirst(3)) : canonical
        let polymerStyle = Style(rawValue: styleWord).flatMap {
            $0.group == .polymer ? $0 : nil
        }
        // SURFACE. Shares the ribbon's pipeline and buffers — same vertex
        // layout, same shader — so drawing one needed no renderer change.
        if Style(rawValue: styleWord) == .surface
            || Style(rawValue: styleWord) == .mesh {
            let t0 = Date()
            // THE COLOUR OF A SURFACED ATOM, not of atom zero.
            //
            // `colours.first` is the palette index of the first atom in the
            // structure, which is usually NOT in the selection — so
            // `show the ligand as surface in orange` rendered grey, silently.
            // Asked for one colour, given another, with nothing to say so: a
            // plausible wrong answer, and in a figure the one nobody checks
            // because the shape is right.
            let surfaced = (0..<attrs.atomCount).filter(selection.contains)
            let surfaceColour = surfaced.first { colours[$0] != 0 }
                .map { colours[$0] } ?? 0
            // PER VERTEX, from the nearest surfaced atom. One colour for the
            // whole mesh made `colour the protein by hydrophobicity` draw a
            // three-entry legend over a uniformly greasy haemoglobin.
            // `surfaceColour` survives as the fallback for a vertex with no
            // atom near it, which should not happen and is not worth a crash.
            let t = structure.atoms
            let field = SurfaceBuilder.AtomColourField(
                positions: surfaced.map { SIMD3(t.x[$0], t.y[$0], t.z[$0]) },
                colours: surfaced.map { colours[$0] },
                fallback: surfaceColour)
            let mesh = SurfaceBuilder.mesh(
                for: structure, atoms: surfaced,
                colourFor: { field.colour(at: $0) })
            if mesh.vertexCount > 0,
               let m = try? RibbonMesh(device: renderer.device),
               m.upload(vertices: mesh.vertices, indices: mesh.indices) {
                ribbonMesh = m
                geometry.write(visible: [Bool](repeating: false,
                                               count: attrs.atomCount))
                print(String(format: "surface   %d vertices, %d triangles, "
                             + "%d colours in %.2fs", mesh.vertexCount,
                             mesh.triangleCount,
                             SurfaceBuilder.distinctColours(in: mesh),
                             Date().timeIntervalSince(t0)),
                      to: &stdErr)
            }
        } else if let polymerStyle {
            let geo = RibbonBuilder.build(structure)
            // THE SECOND PATH THAT DRAWS A CARTOON, and it had to be told.
            //
            // `gawp-cli render` parses one statement and draws it; the script
            // path goes through `SceneRenderer`. Both reach `RibbonMesh`, and
            // a base option wired into one of them is the defect this whole
            // day has been about — correct code reachable from one of the
            // paths that produce the same picture.
            let options = RibbonOptions(decorations: statement.modifiers
                .filter { $0.kind == .withDecoration }
                .compactMap { Decoration(decorationWord: $0.canonical) })
            // **A RESIDUE INDEX, NOT AN ATOM INDEX — THE SECOND TIME.**
            //
            // `RibbonMesh.build` documents its closure as "maps a RESIDUE
            // index to a palette index" and calls it with
            // `sample.residueIndex`. This read `colours[atom]`, and
            // `colours` is `attrs.colourIndex`, one entry PER ATOM. So
            // residue 0..n took the colour of ATOMS 0..n — the first few
            // hundred atoms, all in the first chain.
            //
            // `SceneRenderer` carries that same paragraph, about its own
            // copy of this closure, with the symptom that found it: the
            // SARS-CoV-2 spike trimer came out monochrome under `colour by
            // chain`, because every residue index landed inside chain A.
            // The fix went into the script path and never reached here —
            // and the comment ten lines up calls this "THE SECOND PATH THAT
            // DRAWS A CARTOON, and it had to be told", which is the defect
            // this file already knew it was prone to.
            //
            // `RibbonResidueColour` is the shared answer, so both paths now
            // choose a residue's colour the same way: by the atom the
            // ribbon actually follows.
            let residueColour = RibbonResidueColour.table(
                residueCount: structure.residues.count,
                residueIndex: structure.atoms.residueIndex,
                nameID: structure.atoms.nameID,
                atomNames: structure.atomNames,
                colours: colours)
            if let m = try? RibbonMesh(device: renderer.device),
               (try? m.build(geo, style: polymerStyle, options: options,
                             colourFor: { residue in
                   let r = Int(residue)
                   return r >= 0 && r < residueColour.count
                       ? residueColour[r] : 0
               })) == true {
                ribbonMesh = m
                // A CARTOON REPLACES THE SPHERES; it does not sit behind them.
                //
                // The first cartoon render built 601 ribbon samples and came
                // out as a ball of spheres, because the impostor pass draws
                // every visible atom whatever style the script asked for. The
                // wiring was right and the picture was wrong — visible only by
                // looking at it.
                //
                // `as cartoon` is a claim about WHAT TO SHOW, not an extra
                // layer: a cartoon under a space-filling model is not a
                // cartoon, it is a space-filling model with wasted geometry.
                geometry.write(visible: [Bool](repeating: false,
                                               count: attrs.atomCount))
                // Counted rather than eyeballed. Next to PyMOL's cartoon the
                // strands looked like tubes, and the honest way to tell
                // whether the geometry is wrong or PyMOL simply draws fatter
                // ribbons is to count what kind each sample carries.
                var helix = 0, strand = 0, loop = 0
                for sample in geo.samples {
                    switch sample.kind {
                    case .alphaHelix, .helix310, .piHelix: helix += 1
                    case .betaStrand, .isolatedBridge: strand += 1
                    default: loop += 1
                    }
                }
                print("cartoon   \(geo.samples.count) samples "
                      + "(helix \(helix), strand \(strand), loop \(loop)), "
                      + "\(geo.segments.count) segments; "
                      + "atom impostors suppressed", to: &stdErr)
            }
        }

        let height = Int(Double(plan.pixelWidth) * 0.75)
        let frame = try renderer.render(
            geometry: geometry, bonds: nil, ribbon: ribbonMesh, instances: nil,
            camera: camera, width: plan.pixelWidth, height: height,
            clear: MTLClearColorMake(Double(ground.r), Double(ground.g),
                                     Double(ground.b), 1))
        try RasterExport.writePNG(frame, dpi: plan.dpi, to: outPath)
        print("wrote \(outPath)  \(plan.pixelWidth)×\(height) at "
              + "\(plan.dpi) dpi · \(preset.rawValue)")
        // Says WHICH pixels, and says so when a style draws none of them.
        let atomPixels = frame.atomPixelCount
        let coverage = atomPixels > 0
            ? "\(atomPixels) pixels carry an atom"
            : "no atom impostors — this style is drawn by the mesh pipeline"
        print("selected  \(selection.count) of \(structure.atomCount) atoms · "
              + coverage, to: &stdErr)
        // **AND SAYS SO WHEN IT IS NONE OF THEM.**
        //
        // `selected 0 of 3070` is a number, not an answer: the reader has
        // to notice the zero and then work out what it means. The APP has
        // said this in words since 2026-11-26 — *"`select hydrogens`
        // changed nothing: `hydrogens` selects no atoms in 1ATP"* — and the
        // CLI printed the count and nothing else, so the two binaries told
        // a user different things about the same sentence. That is the
        // parity gap the sweep exists to catch, in the direction it had not
        // been looked at.
        //
        // Measured 2026-11-27 against fable's 323: nine sentences were
        // silent here and explained in the app. All nine ask for something
        // this structure has not got — hydrogens in a crystal structure
        // that has none, disulfides, DNA — which is a correct answer and
        // worth one sentence rather than a zero.
        if selection.count == 0 {
            let name = URL(fileURLWithPath: rargs[0])
                .deletingPathExtension().lastPathComponent.uppercased()
            print("          NOTHING MATCHED: nothing in \(name) is "
                  + "selected by that. The figure is unchanged.",
                  to: &stdErr)
        }

    case "fetch":
        // A REAL fetch through the audited path: manifest → policy → cache →
        // transport → ledger.
        //
        // This exists because of an inconsistency in my own work. I fetched
        // 106 PDB fixtures with a bash script that wrote its own plain-text
        // log, bypassing `EgressLedger` entirely — which is exactly the
        // "code path nobody audited" that task 4.18's note argues against.
        // The ledger's silence is only trustworthy if the ledger sees
        // everything, and a build-time script is not exempt from that.
        //
        // It is also the first real transport in the project. Until now the
        // only one was `NoTransport`, so the connectors, the policy and the
        // ledger had never carried a live request — R7 rightly keeps the
        // network out of TESTS, but it had left production with no
        // implementation to test.
        let args = rest.filter { !$0.hasPrefix("--") }
        guard args.count >= 2 else {
            let ids = Connectors.tier0.map(\.id).joined(separator: ", ")
            print("usage: gawp-cli fetch <connector> <accession> "
                  + "[--endpoint <id>] [--out <file>]\n"
                  + "connectors: \(ids)", to: &stdErr)
            exit(2)
        }
        guard let manifest = Connectors.named(args[0]) else {
            print("unknown connector \"\(args[0])\"", to: &stdErr)
            exit(2)
        }
        let accession = args[1]
        let endpointID: String = {
            if let i = rest.firstIndex(of: "--endpoint"), i + 1 < rest.count {
                return rest[i + 1]
            }
            return manifest.endpoints.first?.id ?? ""
        }()

        // THE LEDGER IS A RUNTIME RECORD, NOT A FIXTURE.
        //
        // It was written into `fixtures/pdb/egress.jsonl`, which is committed
        // — so every `fetch` dirtied the working tree, and the phase audits
        // dirtied it on every CI run. That is how a real record turns into
        // noise someone eventually commits or forces past.
        //
        // The committed file stays: it is evidence of the attempts made
        // during the build, which is what `DATASOURCES.md` wants a ledger
        // for. New entries go beside it unless `GAWP_EGRESS_LEDGER` says
        // otherwise, so a CI run can point it at a temporary path and leave
        // the record alone.
        let ledgerPath = ProcessInfo.processInfo
            .environment["GAWP_EGRESS_LEDGER"] ?? "fixtures/pdb/egress.jsonl"
        let ledgerURL = URL(fileURLWithPath: ledgerPath)
        let ledger = EgressLedger(fileURL: ledgerURL)
        // Accession-only standing consent. Anything richer must be asked for
        // per action, which is `NetworkPolicy`'s own rule rather than this
        // command's.
        // `--air-gap` proves the kill switch holds against a LIVE transport.
        // Task 1.13's criterion is "air-gap mode blocks all egress", and until
        // now that could only be demonstrated with `NoTransport` installed —
        // which proves nothing, since there was nothing to block. With a real
        // `URLSessionTransport` behind it, a refusal is evidence.
        let airGapped = rest.contains("--air-gap")
        let policy = NetworkPolicy(airGapped: airGapped,
                                   standingConsent: [.accession],
                                   allowedHosts: [manifest.host])
        let cache = try ContentCache(
            root: URL(fileURLWithPath: ".build/gawp-cache"))
        // `--offline` INSTALLS THE RECORDED TRANSPORT.
        //
        // The flag was in the known-flag list and the fetch path never read
        // it: a user who typed `--offline` got a real network call. That is
        // worse than no flag, because they believed something about what
        // their machine had just done.
        //
        // The recorded fixtures are the same ones 4.18's acceptance tests
        // use — one transport, so the offline path cannot work in tests and
        // fail in the tool.
        let offline = rest.contains("--offline")
        let transport: any Transport = offline
            ? RecordedTransport(directory: URL(
                fileURLWithPath: "fixtures/recorded"))
            : URLSessionTransport()
        if offline {
            print("offline   recorded fixtures only, no egress", to: &stdErr)
        }
        let fetcher = Fetcher(cache: cache, ledger: ledger, policy: policy,
                              transport: transport)

        let data = try await fetcher.fetch(
            manifest, endpointID: endpointID, accession: accession,
            reason: "gawp-cli fetch")

        if let i = rest.firstIndex(of: "--out"), i + 1 < rest.count {
            try data.write(to: URL(fileURLWithPath: rest[i + 1]))
            print("wrote \(rest[i + 1])  \(data.count) bytes")
        } else {
            print("\(data.count) bytes from \(manifest.name)")
        }
        // The ledger entry is the point, so it is shown rather than merely
        // written.
        if let r = ledger.all.last {
            print("ledger    \(r.connector) \(r.host)\(r.path) "
                  + "class \(r.egressClass.rawValue)", to: &stdErr)
        }

    case "plan":
        // Task 3.13 end to end. `Planner.swift` built the architecture with the
        // model INJECTED; this wires the real 16 GB checkpoint to that seam
        // through `ml/eval/planner_server.py`, so MLX still never enters Swift.
        //
        // The acceptance criterion is "multi-step request yields a REVIEWABLE
        // SCRIPT, never direct mutation", and that is enforced by type rather
        // than by discipline: `Plan` has no `apply()`, `plan()` takes no scene,
        // and this command prints the script. There is nothing here that could
        // mutate anything even if it tried.
        guard let request = rest.first(where: { !$0.hasPrefix("--") }) else {
            print("usage: gawp-cli plan \"<multi-step request>\"", to: &stdErr)
            exit(2)
        }
        let modelPath = ProcessInfo.processInfo.environment["GAWP_PLANNER"]
            ?? "models/planner_qwen3-30b-a3b_4bit"
        // Verify the checkpoint is PRESENT LOCALLY before starting anything.
        //
        // This is an egress guard, not a convenience. `mlx_lm.load` treats a
        // path it cannot find as a Hugging Face repo id and tries to DOWNLOAD
        // it — so a typo in the model path turned `gawp-cli plan` into an
        // unannounced network request, outside the ledger and without consent.
        // `DATASOURCES.md` §1 is explicit that egress is classified and
        // recorded; a fetch nobody classified is the one thing the design does
        // not allow, whatever its payload.
        let modelDir = URL(fileURLWithPath: "ml").appendingPathComponent(modelPath)
        guard FileManager.default.fileExists(
                  atPath: modelDir.appendingPathComponent("config.json").path)
        else {
            print("""
                  no planner checkpoint at ml/\(modelPath)

                  The planner is an off-the-shelf 24–30B instruct model at
                  4-bit (~17 GB), downloaded deliberately rather than on
                  demand — see LLM.md §3. Nothing is fetched automatically,
                  because an implicit download is unclassified egress.
                  """, to: &stdErr)
            exit(2)
        }
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        server.currentDirectoryURL = URL(fileURLWithPath: "ml")
        // `--offline` for the same reason the checkpoint is checked above: a
        // local-looking command must not reach the network as a side effect.
        // Without it, an incomplete environment makes `uv run` fetch from
        // PyPI — unclassified egress from a planning command, triggered by a
        // missing dependency rather than by anything the user asked for.
        //
        // The environment is complete, so this changes nothing today. That is
        // the point: the property should hold by CONSTRUCTION, not because the
        // venv currently happens to be in the right state.
        server.arguments = ["uv", "run", "--offline", "python",
                            "eval/planner_server.py", "--model", modelPath]
        var env = ProcessInfo.processInfo.environment
        env["UV_PROJECT_ENVIRONMENT"] = env["UV_PROJECT_ENVIRONMENT"]
            ?? (env["HOME"].map { $0 + "/.gawp-venv/ml" } ?? "")
        env["UV_PYTHON_PREFERENCE"] = "only-managed"
        env["TOKENIZERS_PARALLELISM"] = "false"
        server.environment = env
        let toServer = Pipe(), fromServer = Pipe()
        server.standardInput = toServer
        server.standardOutput = fromServer
        try server.run()

        // `Planner.Complete` is `@Sendable`, so the pipe state cannot live in
        // main-actor locals captured by the closure. It goes in a small class
        // instead — the same shape the recorded transport in the connector
        // tests uses, and for the same reason.
        let link = PlannerLink(to: toServer, from: fromServer)
        // Wait for the load to finish rather than guessing from a timeout.
        guard link.readLine() == "READY" else {
            print("planner failed to load", to: &stdErr)
            exit(1)
        }

        let planner = Planner(
            model: modelPath,
            context: Planner.Context.current(),
            complete: { prompt in link.complete(prompt) })

        let plan = planner.plan(request)
        link.close()
        server.terminate()

        if let problem = plan.problem {
            print("no script — \(problem)", to: &stdErr)
            exit(1)
        }
        // `LLM.md` §7's stamp, not an ad-hoc comment.
        //
        // Task 3.12's criterion is "§7 format present in every AUTHORED file",
        // and a plan is authored by definition — it is the one kind of script
        // that cannot have been typed by a human. Printing
        // `# planned by <model>` named the model but was not the stamp, so a
        // saved plan did not identify itself to any tool that reads the
        // header, including GAWP's own parser.
        let stamp = ScriptStamp(locale: .enGB, authoredWith: plan.authoredWith)
        print(stamp.render())
        print("# REVIEW BEFORE RUNNING — "
              + "\(plan.steps.count) step(s) proposed, nothing has been applied")
        for line in plan.script { print(line) }
        // Drift is reported, not hidden: a plan full of normalisations works
        // but says the prompt is not teaching the vocabulary well.
        for n in plan.normalised {
            print("normalised  \"\(n.from)\" → \"\(n.to)\"", to: &stdErr)
        }
        print("\n\(plan.steps.count) step(s), reviewable: "
              + "\(plan.isReviewable)", to: &stdErr)

    case "parity":
        // The comparison lives HERE rather than in awk, so the rule sits
        // beside the format it compares and the two cannot drift. See
        // `ScriptReport.divergences` for what is and is not compared.
        guard rest.count >= 2,
              let appText = try? String(contentsOfFile: rest[0], encoding: .utf8),
              let cliText = try? String(contentsOfFile: rest[1], encoding: .utf8)
        else {
            print("usage: gawp-cli parity <app-report> <cli-report>", to: &stdErr)
            exit(2)
        }
        let appLines = ScriptReport.parse(appText)
        let cliLines = ScriptReport.parse(cliText)
        var diffs = ScriptReport.divergences(app: appLines, cli: cliLines)
        // AND WHAT EACH ACTUALLY BUILT. The statement report says whether a
        // line reached the scene; this says whether the two scenes are the
        // same scene.
        diffs += ScriptReport.divergences(
            app: ScriptReport.Geometry.parse(appText),
            cli: ScriptReport.Geometry.parse(cliText))
        guard diffs.isEmpty else {
            print("parity   \(diffs.count) divergence(s) between the binaries:",
                  to: &stdErr)
            for d in diffs { print("           \(d)", to: &stdErr) }
            exit(1)
        }
        print("parity   \(appLines.count) statements and the geometry agree")
        exit(0)

    case "suggestion-guard":
        // **THE GUARD, OVER A FILE OF WHAT A MODEL ANSWERED.** Each line
        // of standard input is a request, a tab, and the line the model
        // offered for it; what comes back is whether `SuggestionGuard`
        // would let it be shown, and why not. It is how the guard was
        // measured against the 111 suggestions recorded on 2026-12-29
        // (`BENCHMARKS.md`), and how it can be measured again.
        var kept = 0, stopped = 0, unread = 0
        while let row = readLine() {
            let cells = row.components(separatedBy: "\t")
            guard cells.count >= 2 else { continue }
            guard let st = try? Canon.parse(cells[1]) else {
                unread += 1
                print("unread\t\(cells[0])\t\(cells[1])")
                continue
            }
            if let why = SuggestionGuard.objection(request: cells[0],
                                                   suggestion: [st]) {
                stopped += 1
                print("stopped\t\(cells[0])\t\(cells[1])\t\(why)")
            } else {
                kept += 1
                print("kept\t\(cells[0])\t\(cells[1])")
            }
        }
        print("guard    \(kept) kept, \(stopped) stopped, "
              + "\(unread) not a statement", to: &stdErr)
        exit(0)

    case "translate":
        // **THE TRANSLATOR, JOB ①, WIRED TO SOMETHING THAT CAN CALL IT.**
        //
        // `CommandLayer.compile` has taken a `translate:` closure since the
        // command layer was built -- the seam is right there, designed for
        // this -- and the ONLY callers that ever supplied one were test
        // stubs. So the trained model passed every §6 gate (validity
        // 100.00%, exact match 100.00%) in `ml/eval/`, sat on disk at 3.2 GB,
        // and no GAWP binary could use it: typing English at the command bar
        // answered "not understood". Built, evaluated, reachable from
        // nothing.
        //
        // This mirrors `plan` exactly, so there is one shape to understand
        // rather than two: MLX stays in Python, the checkpoint is a
        // deployment concern rather than a build dependency, and the Swift
        // side speaks a line-oriented protocol to a resident process.
        //
        // IT PRINTS THE CANONICAL STATEMENT AND RUNS NOTHING. §6's contract
        // is "the compiled canonical script echoed BEFORE anything
        // executes", and a translator that applied its own output would be
        // the direct mutation `Planner` is typed to prevent.
        guard let english = rest.first(where: { !$0.hasPrefix("--") }) else {
            print("usage: gawp-cli translate \"<freeform English>\"", to: &stdErr)
            exit(2)
        }
        let translatorPath = ProcessInfo.processInfo.environment["GAWP_TRANSLATOR"]
            ?? "out/gawp_qwen3-1.7b_250k_r6_fused"
        // CHECKED BEFORE SPAWNING, like the planner's checkpoint: an implicit
        // download is unclassified egress, and the failure should name the
        // missing thing rather than surface as a Python traceback.
        let translatorURL = URL(fileURLWithPath: "ml").appendingPathComponent(translatorPath)
        guard FileManager.default.fileExists(atPath: translatorURL.path) else {
            print("""
                  no translator at \(translatorURL.path).
                  Set GAWP_TRANSLATOR to a local fused checkpoint. It is not
                  fetched, because an implicit download is unclassified egress.
                  """, to: &stdErr)
            exit(2)
        }
        // **LOADED ON FIRST USE, NOT ON EVERY INVOCATION.**
        //
        // `CommandLayer.compile` tries Tier 1 -- canonical English, no model
        // -- before it calls the translator at all, so `gawp-cli translate
        // "show the protein as cartoon"` needs no model. The first version
        // spawned the server and waited for 3.2 GB to load REGARDLESS, which
        // made the common case four seconds slower for nothing and made the
        // comment above it ("the model is not consulted") true of the
        // closure and false of the process.
        let translator = LazyTranslator(
            model: translatorPath,
            cli: FileManager.default.currentDirectoryPath
                 + "/.build/release/gawp-cli")
        let tEcho = CommandLayer.compile(
            english,
            translate: { translator.complete($0) },
            model: (translatorPath as NSString).lastPathComponent)
        translator.shutDown()

        switch tEcho.problem {
        case .answered(let text):
            // `gawp-cli translate help` — an answer, on stdout, exit 0.
            print(text); exit(0)
        case .notUnderstood(let what):
            print("not understood: \(what)", to: &stdErr); exit(1)
        case .question(let q):
            print("ask: \(q)"); exit(0)
        case .refused(let r):
            print("refused: \(r)", to: &stdErr); exit(1)
        case nil:
            for line in tEcho.lines { print(line) }
            if let m = tEcho.authoredWith {
                print("authored with \(m)", to: &stdErr)
            }
            exit(0)
        }

    case "mask-server":
        // A long-lived mask server for a constrained decoder.
        //
        // §6 attributes grammar validity to the DECODER, not the model: "less
        // means the decoder is broken, not the model." Closing that gate needs
        // the parser available at every decoding step, and the parser is Swift.
        // One subprocess per token would be absurd, so this reads prefixes on
        // stdin and answers on stdout, one line each, staying resident.
        //
        // Protocol, deliberately trivial so the Python side cannot
        // misinterpret it:
        //   in:  the prefix, words separated by spaces (empty line = start)
        //   out: "END|<word>\t<word>\t…" — END present when the prefix is a
        //        complete statement and so may legally stop; the words are
        //        every legal continuation, TAB-separated because entries
        //        contain spaces ("ball and stick", "centre of mass") and a
        //        space-separated list of them cannot be parsed back.
        // OPEN CLASSES matter as much as the closed vocabulary, and leaving
        // them out broke the first constrained decoder completely. The mask
        // offered only closed-class words, so a reference like
        // `show residues as mesh in orange, 80% transparent` was unreachable —
        // the comma and the percentage were never on offer — and the decoder
        // picked a legal-but-wrong continuation instead: 100% valid, 0% exact.
        // A decoder that buys validity by destroying accuracy is not a
        // decoder.
        //
        // Which open class is admissible is decided by ASKING THE PARSER,
        // not by a table keyed on the previous word. A probe value of each
        // kind is appended and the prefix re-classified: if it does not go
        // dead, that class is legal here. The probes are arbitrary
        // representatives — the decoder then lets the model pick the actual
        // value.
        setvbuf(stdout, nil, _IOLBF, 0)
        let probes: [(String, String)] = [
            ("NUM", "42"), ("PCT", "50%"), ("DIST", "5 Å"),
            ("NAME", "Xaa1"), ("COMMA", ","),
        ]
        while let line = readLine(strippingNewline: true) {
            let words = line.split(separator: " ").map(String.init)
                .filter { !$0.isEmpty }
            let mayEnd = Continuations.viability(of: words) == .complete
            var allowed = Continuations.allowed(after: words).sorted()
            for (tag, probe) in probes {
                let probeWords = words + probe.split(separator: " ").map(String.init)
                if Continuations.viability(of: probeWords) != .dead {
                    allowed.append("@" + tag)
                }
            }
            print((mayEnd ? "END|" : "|") + allowed.joined(separator: "\t"))
        }

    case "viability":
        // Reports the parser-derived mask's verdict on each prefix of a
        // statement, which is how a mask bug becomes visible.
        //
        // **IT NEEDS THE STATEMENT, AND SAID SO NOWHERE.** The usage line
        // read "viability   the G3 viability line, measured" with no
        // argument, where every neighbour shows one (`[n]`, `[atoms]`,
        // `<dir>`). Run as documented, the loop below ran once on an empty
        // prefix and printed a bare `viablePrefix` with nothing after it,
        // which reads as a measurement that measured nothing rather than
        // as a command missing its argument — it was read that way here
        // before the source settled it.
        guard !rest.isEmpty else {
            print("usage: gawp-cli viability <statement>")
            print("       e.g. gawp-cli viability colour the protein red")
            exit(2)
        }
        let text = rest.joined(separator: " ")
        let words = text.split(separator: " ").map(String.init)
        for n in 1...max(1, words.count) {
            let prefix = Array(words[0..<min(n, words.count)])
            let v = Continuations.viability(of: prefix)
            print("  \(String(describing: v).padding(toLength: 14, withPad: " ", startingAt: 0))"
                  + prefix.joined(separator: " "))
        }

    case "constrain":
        let n = rest.compactMap { Int($0) }.first ?? 1000
        // Open classes the grammar accepts freely: the decoder is given a
        // plausible value rather than enumerating them.
        let accessions = ["1ubq", "2rh1", "4hhb", "1crn"]
        let ligands = ["ATP", "HEM", "CAU", "NAD"]
        let chains = ["A", "B", "C"]
        var rng = SystemRandomNumberGenerator()
        var produced: [String] = []
        var failures = 0
        for _ in 0..<n {
            let words = Continuations.randomStatement(
                using: &rng,
                placeholder: { last in
                    switch last {
                    case "load", "fetch": accessions.randomElement()
                    case "chain", "chains": chains.randomElement()
                    case "of", "from", "between", "named": ligands.randomElement()
                    case "above", "below", "than": String(Int.random(in: 1...90))
                    case "to": String(Int.random(in: 1...400))
                    default: nil
                    }
                })
            if let words { produced.append(words.joined(separator: " ")) }
            else { failures += 1 }
        }
        // COVERAGE, not just validity. A mask can be sound and useless: the
        // first version classified any multi-word terminal's prefix as dead,
        // so `ball and stick`, `hydrogen bonds`, `radius of gyration` and every
        // stepped colour were UNREACHABLE — 100% valid over a language with
        // holes in it. The reachable set is the number that says whether the
        // mask is actually doing its job.
        let probes = ["ball and stick", "hydrogen bonds", "buried area",
                      "radius of gyration", "centre of mass", "light grey",
                      "pale cyan", "deep blue", "dark red", "between",
                      "without", "ball and"]
        var reached: [String: Int] = [:]
        for line in produced {
            for probe in probes where line.contains(probe) {
                reached[probe, default: 0] += 1
            }
        }
        print("multi-word terminal coverage:")
        for probe in probes {
            let n = reached[probe] ?? 0
            print("  \(probe.padding(toLength: 20, withPad: " ", startingAt: 0))"
                  + (n > 0 ? "\(n)" : "UNREACHED"))
        }

        var invalid: [String] = []
        for line in produced {
            if (try? Canon.parse(line)) == nil { invalid.append(line) }
        }
        print("sampled \(n), produced \(produced.count), abandoned \(failures)")
        print("valid \(produced.count - invalid.count)/\(produced.count) = "
              + String(format: "%.2f%%",
                       produced.isEmpty ? 0
                        : 100.0 * Double(produced.count - invalid.count)
                          / Double(produced.count)))
        for line in invalid.prefix(5) { print("  INVALID  \(line)") }
        if rest.contains("--print") {
            for line in produced.prefix(12) { print("  \(line)") }
        }

    case "eval":
        // Task 3.8 — score a predictions file against the §6 gates.
        guard let predPath = rest.first(where: { $0.hasSuffix(".jsonl") }) else {
            FileHandle.standardError.write(Data(
                "usage: gawp-cli eval <predictions.jsonl> [more.jsonl ...]\n".utf8))
            exit(2)
        }
        var cases: [Eval.Case] = []
        // A ROW THAT CANNOT BE SCORED IS A MISSING MEASUREMENT, NOT A ROW TO
        // SKIP.
        //
        // This loop ended `else { continue }`, so a line with malformed JSON
        // or no `prediction` field vanished and the gates scored whatever
        // survived. Measured: a file of 100 rows where 90 had no prediction
        // reported `grammar validity 100.00% n=10 PASS` and
        // `exact match 100.00% n=10 PASS`. Nothing anywhere said that 90% of
        // the evaluation had been dropped — the only clue was a smaller `n`
        // that nobody compares against the file's line count.
        //
        // That is R2 exactly: a missing feature must be LOUD. A prediction
        // step that failed on 90 cases must not be able to look like a model
        // that got 10 out of 10.
        var dropped: [(path: String, line: Int, why: String)] = []
        for path in rest.filter({ $0.hasSuffix(".jsonl") }) {
            let text = try String(contentsOfFile: path, encoding: .utf8)
            for (i, line) in text.components(separatedBy: "\n").enumerated() {
                let t = line.trimmingCharacters(in: .whitespaces)
                // A blank line is formatting, not a dropped measurement.
                guard !t.isEmpty else { continue }
                let name = (path as NSString).lastPathComponent
                guard let d = t.data(using: .utf8),
                      let o = try? JSONSerialization.jsonObject(with: d)
                              as? [String: Any]
                else {
                    dropped.append((name, i + 1, "not a JSON object"))
                    continue
                }
                guard let prompt = o["prompt"] as? String else {
                    dropped.append((name, i + 1, "no `prompt`")); continue
                }
                guard let reference = o["reference"] as? String else {
                    dropped.append((name, i + 1, "no `reference`")); continue
                }
                guard let prediction = o["prediction"] as? String else {
                    dropped.append((name, i + 1, "no `prediction`")); continue
                }
                cases.append(Eval.Case(
                    prompt: prompt, reference: reference, prediction: prediction,
                    bucket: (o["bucket"] as? String) ?? "main"))
            }
        }
        if !dropped.isEmpty {
            var m = "error: \(dropped.count) row(s) could not be scored and "
            m += "were NOT counted as failures:\n"
            // Grouped by reason, with the first few lines named, so the
            // message says what to fix rather than only that something broke.
            let byReason = Dictionary(grouping: dropped, by: \.why)
            for (why, rows) in byReason.sorted(by: { $0.key < $1.key }) {
                let where_ = rows.prefix(3)
                    .map { "\($0.path):\($0.line)" }
                    .joined(separator: ", ")
                let more = rows.count > 3 ? " and \(rows.count - 3) more" : ""
                m += "  \(rows.count)× \(why)  (\(where_)\(more))\n"
            }
            m += "a gate scored over the rows that happened to parse is not a "
            m += "gate.\nre-run the prediction step, or pass only complete "
            m += "predictions.\n"
            FileHandle.standardError.write(Data(m.utf8))
            exit(2)
        }
        guard !cases.isEmpty else {
            FileHandle.standardError.write(Data(
                "no scoreable rows in \(predPath)\n".utf8))
            exit(2)
        }
        // Execution equivalence needs real structures to run against.
        let reader = MMCIFReader()
        var benchStructures: [Structure] = []
        for n in ["1ubq.cif", "2rh1.cif", "1crn.cif"] {
            let u = URL(fileURLWithPath: "fixtures/cif/" + n)
            if let st = try? reader.read(contentsOf: u) { benchStructures.append(st) }
        }
        print("scoring \(cases.count) cases against "
              + "\(benchStructures.count) structures")
        print("")
        let report = Eval.score(cases, bench: Eval.Bench(structures: benchStructures))
        print(report.text)
        exit(report.allPassed ? 0 : 1)

    case "corpus":
        // Task 3.6 — assemble all four generators, sample, split, check.
        let want = rest.compactMap { Int($0) }.first ?? 250_000
        var pool: [Sampler.Item] = []

        var g1 = Generator()
        // 900k from ① took the whole command past ten minutes for no
        // benefit: the sampler's per-source quota means a pool far larger
        // than the sample adds depth to the common shapes only.
        let p1 = try g1.generate(count: 420_000)
        for p in p1 {
            pool.append(Sampler.Item(input: p.input, target: p.target,
                                     source: "t." + p.templateID, generator: 1,
                                     family: Sampler.family(of: p.target)))
        }

        let fx = try Grounding.fromFixtures(directories: [
            URL(fileURLWithPath: "fixtures/cif"),
            URL(fileURLWithPath: "fixtures/pdb"),
        ])
        var g2 = GroundedGenerator(structures: fx)
        // `LLM.md` §4 generator ②: "~200k". 120_000 was not a design choice —
        // it was what four single-chain fixtures could supply, and asking for
        // more only spent time on exhausted passes. With 110 grounded
        // structures the spec's figure is reachable, so it is what is asked
        // for; the generator reports what it actually produced, so a shortfall
        // shows in the pool composition rather than being assumed away.
        let g2Want = 200_000
        let g2Pairs = try g2.generate(count: g2Want)
        FileHandle.standardError.write(Data(
            ("generator ② produced \(g2Pairs.count) of \(g2Want) requested "
             + "from \(fx.count) structures\n").utf8))
        for p in g2Pairs {
            pool.append(Sampler.Item(input: p.input, target: p.target,
                                     source: "g." + p.templateID, generator: 2,
                                     family: Sampler.family(of: p.target)))
        }

        var g3 = PymolCorpus()
        let (p3, _) = g3.generate(scripts: 70_000)
        for p in p3 {
            pool.append(Sampler.Item(input: p.input, target: p.target,
                                     source: "p." + p.templateID, generator: 3,
                                     family: Sampler.family(of: p.target)))
        }

        var g4 = AmbiguityGenerator()
        for t in g4.generate(ambiguous: 30_000, multiTurn: 20_000) {
            pool.append(Sampler.Item(input: t.input, target: t.target,
                                     source: "a." + t.id, generator: 4,
                                     kind: t.kind, context: t.context,
                                     family: Sampler.family(of: t.target)))
        }

        // A seed makes the POOL reproducible, not just the split.
        print("seed 20261118")
        print("pool \(pool.count) pairs  "
              + "\(Set(pool.map(\.target)).count) distinct targets  "
              + "\(Set(pool.map(\.source)).count) sources")
        let splits = Sampler.split(pool, trainCount: want)
        print("")
        print(Sampler.describe(splits))
        print("")
        let leak = Sampler.checkLeakage(splits)
        print(leak.text)
        if !leak.clean { exit(1) }

        // The adversarial split (§6 gate ⑦), built from SEALED targets so it
        // perturbs statements the model was never trained on. Perturbing
        // training targets would measure robustness on memorised sentences,
        // which is not what the gate asks.
        var adv = Adversarial()
        let sealedTargets = Array(Set(splits.sealed.map(\.target)))
        let advCases = adv.generate(from: sealedTargets, count: 5_000)
        print("")
        print(Adversarial.report(advCases).text)

        // Export in mlx-lm CompletionsDataset format. Written only on an
        // explicit --out, so inspecting the split never writes to disk.
        if let outIdx = rest.firstIndex(of: "--out"),
           outIdx + 1 < rest.count {
            let dir = URL(fileURLWithPath: rest[outIdx + 1])
            try FileManager.default.createDirectory(
                at: dir, withIntermediateDirectories: true)
            for (name, items) in [("train", splits.train),
                                  ("valid", splits.valid),
                                  ("test", splits.sealed),
                                  ("heldout-family", splits.heldOutFamily)] {
                let url = dir.appendingPathComponent(name + ".jsonl")
                try Sampler.jsonl(items).write(to: url, atomically: true,
                                               encoding: .utf8)
                let dropped = items.filter { !Sampler.fits($0) }.count
                print("wrote \(url.path)  \(items.count - dropped) lines"
                      + (dropped > 0
                         ? "  (\(dropped) dropped as over-length)" : ""))
            }
            let advURL = dir.appendingPathComponent("adversarial.jsonl")
            try Adversarial.jsonl(advCases).write(to: advURL, atomically: true,
                                                 encoding: .utf8)
            print("wrote \(advURL.path)  \(advCases.count) lines")
        }

    case "ambiguity":
        // Generator ④ (task 3.5).
        let an = rest.compactMap { Int($0) }.first ?? 30_000
        let mn = rest.compactMap { Int($0) }.dropFirst().first ?? 20_000
        var ag = AmbiguityGenerator()
        let turns = ag.generate(ambiguous: an, multiTurn: mn)
        let arep = AmbiguityGenerator.report(turns)
        print(arep.text)
        if rest.contains("--sample") {
            print("\nsample:")
            for k in [PairKind.ask, .refuse, .answer] {
                for t in turns.filter({ $0.kind == k }).prefix(3) {
                    let ctx = t.context.isEmpty ? "" : "[\(t.context.joined(separator: " ; "))] "
                    print("  \(k.rawValue.uppercased())  \(ctx)\"\(t.input)\"")
                    print("      → \(t.target)")
                }
            }
            print("  multi-turn:")
            for t in turns.filter({ !$0.context.isEmpty }).prefix(4) {
                print("    turn 1: \(t.context[0])")
                print("    turn 2: \"\(t.input)\"  →  \(t.target)")
            }
        }
        if !arep.answerProblems.isEmpty || !arep.proseThatParses.isEmpty { exit(1) }

    // **THE GENERATORS' COUNTS ARE OPTIONAL AND WERE WRITTEN `<n>`.**
    //
    // `generate`, `corpus` and `ambiguity` each showed a REQUIRED `<n>` and
    // then defaulted when it was missing -- `corpus` to 250,000, which is a
    // quarter of a million pairs begun by a command a reader had been told
    // would refuse. The defaults are not arbitrary: they are the specs' own
    // targets (§4's 200k-250k for generator ②, task 3.5's 30k + 20k,
    // 20k grounded, 10k for a diversity report), so they are kept and NAMED in the usage
    // line rather than turned into a refusal. The angle brackets were the
    // defect; `pymol-corpus` had the same shape and a wrong argument type
    // besides.

    case "pymol-corpus":
        // Generator ③ (task 3.4).
        //
        // **IT SYNTHESISES THE SCRIPTS IT THEN CONVERTS, and the usage
        // line said it mined them.** That line read
        // `pymol-corpus <dir>   mine .pml scripts into training pairs`:
        // an argument this command does not accept, for work it does not
        // do. `PymolCorpus` builds PyMOL-idiom scripts from its own pools
        // -- ten accessions, twelve ligands, four chains -- under a fixed
        // seed, and `generate(scripts:)` converts those. There is no
        // directory, no scraping and no network.
        //
        // The number that follows is therefore the generator measured
        // against itself: `pymol-corpus 20` reports "scripts 20 clean 20
        // 100.0%", which is near-100% by construction because the pools
        // are made of idioms the reader already handles. `BUILD.md` task
        // 3.4 asks for "≥90% of SCRAPED scripts convert cleanly" and
        // `LLM.md` ③ describes GitHub's "tens of thousands of PyMOL
        // scripts" for "the real-world distribution of what people
        // actually do". Neither is what this measures. Recorded in
        // BENCHMARKS.md and BUILD.md's log rather than changed here: what
        // would close it is a corpus of real scripts, which needs network
        // or a commit, and that is the author's call.
        let pn = rest.compactMap { Int($0) }.first ?? 5000
        var pc = PymolCorpus()
        let (ppairs, prep) = pc.generate(scripts: pn)
        print(prep.text)
        if let out = rest.first(where: { $0.hasSuffix(".jsonl") }) {
            var text = ""
            for p in ppairs {
                let esc = { (v: String) in
                    v.replacingOccurrences(of: "\\", with: "\\\\")
                     .replacingOccurrences(of: "\"", with: "\\\"")
                     .replacingOccurrences(of: "\n", with: "\\n")
                }
                text += "{\"input\":\"\(esc(p.input))\","
                text += "\"target\":\"\(esc(p.target))\","
                text += "\"template\":\"\(p.templateID)\"}\n"
            }
            try text.write(toFile: out, atomically: true, encoding: .utf8)
            print("wrote \(out)")
        }
        if rest.contains("--sample") {
            print("\nsample:")
            for p in ppairs.prefix(3) {
                print("--- pml ---"); print(p.input)
                print("--- gawp ---"); print(p.target); print("")
            }
        }

    case "grounded":
        // Generator ② (task 3.3). Reads the committed fixtures — no network,
        // per BUILD.md R7 — and draws every identifier from a real structure.
        let dir = URL(fileURLWithPath: rest.first(where: { !$0.hasPrefix("-")
                                            && Int($0) == nil
                                            && !$0.hasSuffix(".jsonl") })
                                        ?? "fixtures/cif")
        let described = try Grounding.fromFixtures(directory: dir)
        print("structures \(described.count)")
        for d in described {
            print("  \(d.accession)  chains \(d.chains.joined(separator: ","))"
                + "  ligands \(d.ligands.isEmpty ? "—" : d.ligands.joined(separator: ","))"
                + "  residues \(d.residueCount)"
                + (d.hasWater ? "  +water" : ""))
        }
        guard !described.isEmpty else {
            FileHandle.standardError.write(Data("no structures found in \(dir.path)\n".utf8))
            exit(1)
        }
        let gn = rest.compactMap { Int($0) }.first ?? 20_000
        var gg = GroundedGenerator(structures: described)
        let gpairs = try gg.generate(count: gn)
        let greport = DiversityReport.of(
            gpairs,
            templatesAvailable: GroundedGenerator.Shape.allCases.count)
        print("")
        print(greport.text)
        if let out = rest.first(where: { $0.hasSuffix(".jsonl") }) {
            var text = ""
            for p in gpairs {
                let esc = { (v: String) in
                    v.replacingOccurrences(of: "\\", with: "\\\\")
                     .replacingOccurrences(of: "\"", with: "\\\"")
                }
                text += "{\"input\":\"\(esc(p.input))\","
                text += "\"target\":\"\(esc(p.target))\","
                text += "\"template\":\"\(p.templateID)\"}\n"
            }
            try text.write(toFile: out, atomically: true, encoding: .utf8)
            print("wrote \(out)")
        }
        if rest.contains("--sample") {
            print("\nsample:")
            for p in gpairs.shuffled().prefix(12) {
                print("  \(p.target)")
            }
        }

    case "generate":
        let n = rest.compactMap { Int($0) }.first ?? 10_000
        var gen = Generator()
        if rest.contains("--check") {
            let failures = gen.checkTemplates()
            print("\(Templates.all.count) templates, \(failures.count) failing")
            for f in failures {
                print("  \(f.template)\n    \(f.target)\n    \(f.reason)")
            }
            exit(failures.isEmpty ? 0 : 1)
        }
        let pairs = try gen.generate(count: n)
        let report = DiversityReport.of(pairs)
        print(report.text)
        if let out = rest.first(where: { $0.hasSuffix(".jsonl") }) {
            var text = ""
            for p in pairs {
                let esc = { (v: String) in
                    v.replacingOccurrences(of: "\\", with: "\\\\")
                     .replacingOccurrences(of: "\"", with: "\\\"")
                }
                text += "{\"input\":\"\(esc(p.input))\","
                text += "\"target\":\"\(esc(p.target))\","
                text += "\"template\":\"\(p.templateID)\"}\n"
            }
            try text.write(toFile: out, atomically: true, encoding: .utf8)
            print("wrote \(out)")
        }
        if rest.contains("--sample") {
            print("\nsample:")
            for p in pairs.prefix(10) {
                print("  in   \(p.input)")
                print("  out  \(p.target)")
            }
        }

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
    // A READABLE MESSAGE, NOT AN NSError DUMP.
    //
    // `\(error)` on a Cocoa error prints its domain, code, every UserInfo
    // key and the ABSOLUTE path:
    //
    //   error: Error Domain=NSCocoaErrorDomain Code=260 "The file “x.cif”
    //   couldn’t be opened because there is no such file."
    //   UserInfo={NSFilePath=/Users/…/GAWP/x.cif, NSURL=…, …}
    //
    // Two things wrong with that. It buries the one sentence a user needs in
    // sixty characters of framework detail — and it prints an absolute path,
    // from a tool whose whole design is careful about what leaves the
    // machine. A pasted error report should not carry someone's home
    // directory layout.
    //
    // `localizedDescription` is the sentence Cocoa wrote for exactly this
    // purpose, and GAWP's own errors already describe themselves.
    let ns = error as NSError
    let text: String
    if ns.domain == NSCocoaErrorDomain || ns.domain == NSPOSIXErrorDomain {
        // The FILE's name, not its path: the user typed it and knows where
        // they are.
        let named = (ns.userInfo[NSFilePathErrorKey] as? String)
            .map { ($0 as NSString).lastPathComponent }
        text = named.map { "\(ns.localizedFailureReason ?? ns.localizedDescription) (\($0))" }
            ?? ns.localizedDescription
    } else {
        text = "\(error)"
    }
    FileHandle.standardError.write("error: \(text)\n".data(using: .utf8)!)
    exit(2)
}

// Minimal stderr sink so `run` keeps stdout clean for piping.
struct StdErr: TextOutputStream {
    mutating func write(_ string: String) {
        FileHandle.standardError.write(string.data(using: .utf8)!)
    }
}
var stdErr = StdErr()

/// Line-oriented bridge to `ml/eval/planner_server.py`.
///
/// `@unchecked Sendable` because the CLI drives it from one thread: the plan is
/// requested, awaited and printed in sequence. Marking it so is a statement
/// that the single-threaded use is the invariant, not an invitation to share it.
/// The translator server, started the first time a line actually needs it.
///
/// `CommandLayer.compile` resolves canonical English without the model, and
/// most lines in a script are canonical -- a `.gawp` file replayed through a
/// translator should pay nothing for the translator. Spawning eagerly made
/// every invocation wait for a 3.2 GB load, including the ones that never
/// called the closure.
///
/// `@unchecked Sendable` for the same reason `PlannerLink` is: the compile
/// closure is `@Sendable` and the pipe state cannot live in captured locals.
/// Single-threaded in practice -- one request at a time, by the protocol.
final class LazyTranslator: @unchecked Sendable {
    private let model: String
    private let cli: String
    private var server: Process?
    private var link: PlannerLink?
    private var failed = false

    init(model: String, cli: String) {
        self.model = model
        self.cli = cli
    }

    /// Nil when the server cannot be started or gives nothing back, which
    /// `CommandLayer.compile` reads as `notUnderstood` -- the honest outcome
    /// rather than a crash in a command someone is typing into.
    func complete(_ english: String) -> String? {
        if failed { return nil }
        if link == nil, !start() { failed = true; return nil }
        return link?.complete(english)
    }

    private func start() -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.currentDirectoryURL = URL(fileURLWithPath: "ml")
        // `--offline` for the reason the checkpoint is checked before this
        // runs: a local-looking command must not reach PyPI as a side effect
        // of an incomplete environment.
        p.arguments = ["uv", "run", "--offline", "python",
                       "eval/translator_server.py",
                       "--model", model, "--cli", cli]
        var env = ProcessInfo.processInfo.environment
        env["UV_PROJECT_ENVIRONMENT"] = env["UV_PROJECT_ENVIRONMENT"]
            ?? (env["HOME"].map { $0 + "/.gawp-venv/ml" } ?? "")
        env["UV_PYTHON_PREFERENCE"] = "only-managed"
        env["TOKENIZERS_PARALLELISM"] = "false"
        p.environment = env
        let toServer = Pipe(), fromServer = Pipe()
        p.standardInput = toServer
        p.standardOutput = fromServer
        guard (try? p.run()) != nil else { return false }
        let l = PlannerLink(to: toServer, from: fromServer)
        // Wait for the load rather than guessing from a timeout.
        guard l.readLine() == "READY" else {
            p.terminate()
            return false
        }
        server = p
        link = l
        return true
    }

    func shutDown() {
        link?.close()
        server?.terminate()
    }
}

final class PlannerLink: @unchecked Sendable {
    /// Stands in for newlines, since the pipe is line-oriented and a plan is
    /// inherently multi-line.
    static let unitSep = "\u{1f}"

    private let toServer: Pipe
    private let fromServer: Pipe
    private var buffer = Data()

    init(to toServer: Pipe, from fromServer: Pipe) {
        self.toServer = toServer
        self.fromServer = fromServer
    }

    func readLine() -> String? {
        while true {
            if let i = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                let line = buffer[buffer.startIndex..<i]
                buffer.removeSubrange(buffer.startIndex...i)
                return String(data: line, encoding: .utf8)
            }
            let chunk = fromServer.fileHandleForReading.availableData
            // Empty means the server closed: a nil completion, which
            // `Planner.plan` reports as `notUnderstood` rather than inventing
            // a plan.
            if chunk.isEmpty { return nil }
            buffer.append(chunk)
        }
    }

    func complete(_ prompt: String) -> String? {
        let flat = prompt.replacingOccurrences(of: "\n", with: Self.unitSep)
        guard let data = (flat + "\n").data(using: .utf8) else { return nil }
        toServer.fileHandleForWriting.write(data)
        guard let reply = readLine() else { return nil }
        return reply.replacingOccurrences(of: Self.unitSep, with: "\n")
    }

    func close() {
        toServer.fileHandleForWriting.closeFile()
    }
}

// MARK: - Family annotations

/// **HERE, AND NOT IN `ExecuteScript.swift` OR A FILE OF ITS OWN — two
/// suites decided that between them.** `ScriptExecutionTests` fails if
/// the executor's file names a network transport ("script execution
/// never reaches the network"), and this was written at the foot of that
/// file first. `SourceAssertionReachTests` fails if this target gains a
/// third file, because tests that name `main.swift` by hand would not be
/// reading it — and it was moved to one second. Both went red, each
/// doing its job, and neither check was reworded.
///
/// What the first guards is unchanged. The executor has been able to ask
/// KLIFS since `--annotate` was added, through a default argument three
/// modules away where that check could not see it; it still asks only
/// when told to, it constructs nothing that can reach the network, and
/// the choice of transport is now written down beside `fetch`'s, which
/// is the other place this tool makes one.
/// **WHETHER A STRUCTURE'S FAMILY MOTIFS ARE FETCHED, AND FROM WHERE.**
///
/// The app asks KLIFS and GPCRdb on every load. This tool asks only when
/// told to (`--annotate`), because the gate renders through it and R7 is
/// "no network in tests". That left three of its paths — the export, the
/// plain `run` report and `render` — each with its own answer, and two of
/// them with none: `select the glycine-rich loop` said *named by KLIFS,
/// and no KLIFS annotation is loaded* in a `run` with `--annotate` on the
/// command line, because only the export read the flag.
///
/// One function, so the three cannot disagree, and two ways to ask with
/// no network at all:
///
/// - `--annotate --offline` replays `fixtures/recorded`, the same
///   directory `gawp-cli fetch --offline` replays;
/// - `GAWP_RECORDED=<directory>` does the same from anywhere, for a
///   harness that runs the tool in a scratch directory. It is how the
///   language-coverage run scores a kinase's motifs the way the app draws
///   them without putting a request in the middle of a check.
enum AnnotationSource {
    static func transport(asked: Bool) -> (any Transport)? {
        let env = ProcessInfo.processInfo.environment["GAWP_RECORDED"] ?? ""
        if !env.isEmpty {
            return RecordedTransport(
                directory: URL(fileURLWithPath: env))
        }
        let args = CommandLine.arguments
        guard asked || args.contains("--annotate") else { return nil }
        if args.contains("--offline") {
            return RecordedTransport(
                directory: URL(fileURLWithPath: "fixtures/recorded"))
        }
        return URLSessionTransport()
    }

    /// Applies what was found and returns the line to print, or nil.
    /// Silent when it finds nothing: most structures are neither a
    /// kinase nor a receptor.
    static func annotate(_ s: inout Structure, at url: URL,
                         asked: Bool = false) -> String? {
        guard s.motifs == nil,
              let transport = transport(asked: asked) else { return nil }
        let code = url.deletingPathExtension()
            .lastPathComponent.lowercased()
        let chain = s.chains.first?.authAsymID ?? "A"
        guard let got = FamilyAnnotations.motifsSync(
            for: s, pdb: code, chain: chain, transport: transport)
        else { return nil }
        s.apply(annotation: got)
        let kinds = Set(got.motifs.values).count
        return "motifs    \(kinds) \(got.source) motif(s) over "
            + "\(got.motifs.count) residue(s) for \(code.uppercased())"
    }
}
