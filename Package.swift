// swift-tools-version: 6.2
import PackageDescription
import Foundation

// GAWP — Graphical Atomic Workbench for Proteins
// Phase 1 declares only the headless targets. GAWPRender and GAWPUI are added in
// Phase 2 (see BUILD.md); their directories carry a README until then.
/// Where `Vendor/rdkit/lib` is on this machine, as an absolute path.
///
/// `#filePath` is this manifest, so the answer does not depend on which
/// directory the build, the test runner or the CLI happened to start in.
/// See `Vendor/rdkit/README.md`.
let vendoredRDKit = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appendingPathComponent("Vendor/rdkit/lib")
    .path

let package = Package(
    name: "GAWP",
    // **macOS 26, chosen 2026-11-24.** Marc: "Osx 26 is allowed... Lets use
    // glass and foundations models."
    //
    // Two things need it and both are load-bearing for how the app reads.
    // `.glassEffect` is the system's current material language, which §7.1
    // asks for in as many words ("translucent inspectors that sample what
    // sits behind them") and which `.regularMaterial` only approximates.
    // `FoundationModels` gives the APP a translator for the first time —
    // the CLI has had one since Phase 3 and the app passed nothing into
    // `CommandLayer.compile`'s `translate:` seam, because a sandboxed build
    // cannot spawn Python or ship a 3.2 GB checkpoint.
    //
    // The cost is honest: machines not updated in the last year cannot run
    // it. That is the trade Marc made.
    platforms: [.macOS(.v26)],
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
    // **THE FIRST PACKAGES THIS PROJECT HAS TAKEN**, all open source and
    // freely redistributable, which is the bar Marc set. Pinned to exact
    // versions rather than ranges, so a build is reproducible the way a
    // figure is.
    //
    // `swift-collections` and `swift-async-algorithms` are Apple's own and
    // carry work that would otherwise be written badly here: `BitSet` for
    // atom selections, `OrderedDictionary` for named ones, `Deque` for the
    // history cache, and `debounce` for a live parse that must not fire on
    // every keystroke.
    //
    // The two Point-Free packages are TEST-ONLY. `swift-snapshot-testing`
    // earns its place by what this session kept doing by hand: comparing
    // rendered figures pixel by pixel to find defects that no unit test
    // could see.
    dependencies: [
        .package(url: "https://github.com/apple/swift-collections.git",
                 exact: "1.1.4"),
        .package(url: "https://github.com/apple/swift-async-algorithms.git",
                 exact: "1.0.3"),
        .package(url: "https://github.com/pointfreeco/swift-snapshot-testing.git",
                 exact: "1.17.6"),
        .package(url: "https://github.com/pointfreeco/swift-custom-dump.git",
                 exact: "1.3.3"),
    ],
    targets: [
        // Grammar: lexer, parser, canonicaliser, freeze records, FSM export.
        // Deliberately has no dependency on structures — it parses to an AST.
        .target(name: "GAWPGrammar"),

        // Core: mmCIF/BinaryCIF, topology, selection engine, alignment.
        .target(name: "GAWPCore", dependencies: ["GAWPGrammar"]),

        // Migrate: .pml / .cxc readers. Doubles as a Phase 3 data generator.
        .target(name: "GAWPMigrate", dependencies: ["GAWPGrammar"]),

        // RDKit, behind a C door. See `Vendor/rdkit/README.md` for what is
        // vendored and why, and `Sources/CRDKitShim/include/gawp_rdkit.h`
        // for the whole surface: four functions, no C++ above this target.
        //
        // The flags are unsafe in SwiftPM's sense — they name paths — which
        // is allowed because GAWP is the root package and nothing depends on
        // it. The paths are inside the repository, so the build does not
        // reach outside it.
        .target(
            name: "CRDKitShim",
            path: "Sources/CRDKitShim",
            cxxSettings: [
                .headerSearchPath("../../Vendor/rdkit/include"),
                .unsafeFlags(["-std=c++20"]),
            ],
            linkerSettings: [
                .unsafeFlags([
                    "-L\(vendoredRDKit)",
                    // **TWO RPATHS, FOR TWO PLACES THE SAME CODE RUNS.**
                    //
                    // In the bundled app the dylibs sit in Contents/
                    // Frameworks, which is what `bundle.sh` puts there and
                    // what the store signs. In a test or a CLI run they are
                    // still in the repository, and the binary is somewhere
                    // under .build at a depth that is not fixed — so that
                    // one is absolute, resolved from this manifest's own
                    // location rather than from a working directory the
                    // test runner chooses.
                    "-Xlinker", "-rpath",
                    "-Xlinker", "@executable_path/../Frameworks",
                    "-Xlinker", "-rpath", "-Xlinker", vendoredRDKit,
                ]),
                .linkedLibrary("RDKitSmilesParse"),
                .linkedLibrary("RDKitGraphMol"),
                .linkedLibrary("RDKitDepictor"),
                .linkedLibrary("RDKitDistGeomHelpers"),
                .linkedLibrary("RDKitForceFieldHelpers"),
                .linkedLibrary("RDKitForceField"),
                .linkedLibrary("RDKitDescriptors"),
                .linkedLibrary("RDKitSubstructMatch"),
                .linkedLibrary("RDKitMolTransforms"),
                .linkedLibrary("RDKitRDGeneral"),
                .linkedLibrary("RDKitRDGeometryLib"),
            ]),

        // Data: entity resolver, content-addressed cache, egress ledger, air-gap.
        .target(name: "GAWPData", dependencies: ["GAWPCore", "CRDKitShim"]),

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

        // GAWPCorpus for `SeededRNG` alone: `ContinuationTests` samples a
        // random walk and was unseeded, so its two statistical thresholds
        // were dice. It failed the gate on 2026-11-27 and passed three
        // standalone runs of the same commit. A seed makes the measurement
        // reproducible; the duplicate splitmix64 it replaces would have been
        // a second copy of a generator this package already has.
        .testTarget(name: "GAWPGrammarTests",
                    dependencies: ["GAWPGrammar", "GAWPCorpus"]),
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
