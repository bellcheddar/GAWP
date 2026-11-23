// swift-tools-version: 6.0
import PackageDescription

// GAWP — Graphical Atomic Workbench for Proteins
// Phase 1 declares only the headless targets. GAWPRender and GAWPUI are added in
// Phase 2 (see BUILD.md); their directories carry a README until then.
let package = Package(
    name: "GAWP",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "GAWPGrammar", targets: ["GAWPGrammar"]),
        .library(name: "GAWPCore", targets: ["GAWPCore"]),
        .library(name: "GAWPMigrate", targets: ["GAWPMigrate"]),
        .library(name: "GAWPData", targets: ["GAWPData"]),
        .library(name: "GAWPStyle", targets: ["GAWPStyle"]),
        .library(name: "GAWPRender", targets: ["GAWPRender"]),
        .library(name: "GAWPCorpus", targets: ["GAWPCorpus"]),
        .library(name: "GAWPEval", targets: ["GAWPEval"]),
        .executable(name: "gawp-cli", targets: ["gawp-cli"]),
        .executable(name: "GAWPApp", targets: ["GAWPApp"]),
    ],
    targets: [
        // Grammar: lexer, parser, canonicaliser, freeze records, FSM export.
        // Deliberately has no dependency on structures — it parses to an AST.
        .target(name: "GAWPGrammar"),

        // Core: mmCIF/BinaryCIF, topology, selection engine, alignment.
        .target(name: "GAWPCore", dependencies: ["GAWPGrammar"]),

        // Migrate: .pml / .cxc readers. Doubles as a Phase 3 data generator.
        .target(name: "GAWPMigrate", dependencies: ["GAWPGrammar"]),

        // Data: entity resolver, content-addressed cache, egress ledger, air-gap.
        .target(name: "GAWPData", dependencies: ["GAWPCore"]),

        // Style: OKLCH palette, ramps, legends. No dependencies — it is colour
        // maths and tables, needed by both the renderer and the UI.
        // GAWPStyle holds Shell and Workspace as well as the palette, so it
        // is the UI-structure module rather than pure colour. The command
        // layer belongs here and its one invariant — no state change without
        // a script line — is inherently grammar-coupled.
        .target(name: "GAWPStyle",
                dependencies: ["GAWPGrammar", "GAWPData"]),

        // Corpus: training-data generators. Lives in Swift so every target is
        // validated by the real parser rather than by a re-description of it.
        .target(name: "GAWPCorpus",
                dependencies: ["GAWPGrammar", "GAWPData", "GAWPMigrate"]),
        .target(name: "GAWPEval", dependencies: ["GAWPGrammar", "GAWPData"]),

        // Render: the scene model — what is shown, in what style, in what
        // colour — and (Phase 2) the Metal pipelines that draw it.
        .target(name: "GAWPRender",
                dependencies: ["GAWPGrammar", "GAWPData", "GAWPStyle"]),

        .executableTarget(
            name: "gawp-cli",
            dependencies: ["GAWPGrammar", "GAWPCore", "GAWPMigrate", "GAWPData",
                           "GAWPStyle", "GAWPRender", "GAWPCorpus",
                           "GAWPEval"]
        ),

        // The app shell — INTERFACE.md §8's v1 (Canvas + Script). It holds no
        // behaviour of its own: every rule §2/§3/§6/§7 states lives in a model
        // in GAWPStyle, and this target reads those models and draws them.
        .executableTarget(
            name: "GAWPApp",
            // **GAWPMigrate, so the app can open a PyMOL script.**
            //
            // `gawp-cli convert` has translated `.pml` since Phase 3 and the
            // app did not link the target at all, so the one binary with a
            // File menu could not open the format its users already have
            // thousands of. Found by the v1.2 audit sweep: the library was
            // reachable from the CLI and from nothing else.
            dependencies: ["GAWPGrammar", "GAWPStyle", "GAWPRender",
                           "GAWPData", "GAWPMigrate"]
        ),

        .testTarget(name: "GAWPGrammarTests", dependencies: ["GAWPGrammar"]),
        .testTarget(name: "GAWPCoreTests", dependencies: ["GAWPCore"],
                    resources: [.copy("Fixtures")]),
        .testTarget(name: "GAWPMigrateTests", dependencies: ["GAWPMigrate"]),
        .testTarget(name: "GAWPDataTests", dependencies: ["GAWPData"]),
        .testTarget(name: "GAWPStyleTests",
                    // GAWPData so the context bar's provenance arithmetic can
                    // be checked against real fixtures: "2 chains · 134
                    // residues" for 1UBQ is true of the file and wrong about
                    // the molecule, and only a fixture catches that.
                    // GAWPMigrate so `DeclaredFormatTests` can ask the
                    // PyMOL translator which extensions it reads, rather
                    // than restating the list it exists to police.
                    dependencies: ["GAWPStyle", "GAWPGrammar", "GAWPData",
                                   "GAWPMigrate"]),
        .testTarget(name: "GAWPRenderTests", dependencies: ["GAWPRender"]),
        .testTarget(name: "GAWPCorpusTests", dependencies: ["GAWPCorpus"]),
        .testTarget(name: "GAWPEvalTests", dependencies: ["GAWPEval", "GAWPCorpus"]),
    ]
)
