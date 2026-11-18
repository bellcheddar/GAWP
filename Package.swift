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
        .executable(name: "gawp-cli", targets: ["gawp-cli"]),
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
        .target(name: "GAWPStyle"),

        .executableTarget(
            name: "gawp-cli",
            dependencies: ["GAWPGrammar", "GAWPCore", "GAWPMigrate", "GAWPData",
                           "GAWPStyle"]
        ),

        .testTarget(name: "GAWPGrammarTests", dependencies: ["GAWPGrammar"]),
        .testTarget(name: "GAWPCoreTests", dependencies: ["GAWPCore"],
                    resources: [.copy("Fixtures")]),
        .testTarget(name: "GAWPMigrateTests", dependencies: ["GAWPMigrate"]),
        .testTarget(name: "GAWPDataTests", dependencies: ["GAWPData"]),
        .testTarget(name: "GAWPStyleTests", dependencies: ["GAWPStyle"]),
    ]
)
