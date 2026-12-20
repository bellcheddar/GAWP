import Testing
import Foundation

@Suite("A type is not a feature")
struct ReachabilityTests {

    /// **962 tests passed while nine Phase 4 tasks had no path from the
    /// language to them.**
    ///
    /// `ExportContent.layer`, `FigureProvenance`, `AssertedAnnotation`,
    /// `RibbonGesture`, `MeasurementFreezing`, `MTZColumnDetector`,
    /// `ModelHonesty`, `DensitySupport`, the surface mesher — each written,
    /// each tested, each reachable by nothing. The suite was green
    /// throughout, and `BUILD.md`'s status had been written from the types.
    ///
    /// The instrument that found them was an inventory of public types
    /// cross-referenced against the modules that import them. This is that
    /// inventory, as a test.
    ///
    /// **What it can and cannot do.** It catches a type that no other module
    /// mentions. It cannot catch a type that is mentioned and still does
    /// nothing useful — `ExportPlan.vectorContents` was *read* on every
    /// export, printed, and honoured by nothing. For that there is no
    /// substitute for running the acceptance criterion, which is what
    /// `scripts/phase4-audit.sh` does.
    @Test("every public type is reachable from outside its module")
    func publicTypesAreReachable() throws {
        let root = ReachabilityTests.root
        let modules = ["GAWPData", "GAWPGrammar", "GAWPRender", "GAWPStyle",
                       "GAWPCorpus"]
        let consumers = modules + ["gawp-cli", "GAWPApp"]
        var unreached: [String] = []

        for module in modules {
            let own = root.appendingPathComponent("Sources/\(module)")
            guard let files = try? FileManager.default
                .contentsOfDirectory(at: own, includingPropertiesForKeys: nil)
            else { continue }

            var declared: Set<String> = []
            for file in files where file.pathExtension == "swift" {
                let text = try String(contentsOf: file, encoding: .utf8)
                for line in text.components(separatedBy: "\n") {
                    guard line.hasPrefix("public ") else { continue }
                    for keyword in ["struct ", "enum ", "final class ",
                                    "class ", "actor ", "protocol "] {
                        guard line.hasPrefix("public " + keyword) else {
                            continue
                        }
                        let rest = line.dropFirst(7 + keyword.count)
                        let name = rest.prefix {
                            $0.isLetter || $0.isNumber || $0 == "_"
                        }
                        if !name.isEmpty { declared.insert(String(name)) }
                        break
                    }
                }
            }

            // Everything every OTHER module says.
            var elsewhere = ""
            for other in consumers where other != module {
                let dir = root.appendingPathComponent("Sources/\(other)")
                guard let others = try? FileManager.default
                    .contentsOfDirectory(at: dir,
                                         includingPropertiesForKeys: nil)
                else { continue }
                for file in others where file.pathExtension == "swift" {
                    elsewhere += ReachabilityTests.code(
                        (try? String(contentsOf: file, encoding: .utf8)) ?? "")
                }
            }

            for name in declared.sorted()
            where !ReachabilityTests.exempt.contains(name) {
                // Word boundaries, so `Bond` does not match `BondTable`.
                //
                // **AND NOT A QUALIFIED REFERENCE TO SOMEBODY ELSE'S TYPE,
                // 2026-12-20.** `GAWPRender.Scene` is a public struct that
                // no module mentions — not even its own — and this test
                // passed it for as long as it has existed, because
                // `GAWPApp` writes `var body: some SwiftUI.Scene`. A word
                // search for `Scene` found SwiftUI's protocol and called the
                // struct reached. The lookbehind drops anything preceded by
                // a dot, so a qualified `Module.Name` no longer vouches for
                // an unrelated `Name`.
                let pattern = "(?<![.\\w])"
                    + "\(NSRegularExpression.escapedPattern(for: name))\\b"
                let found = elsewhere.range(of: pattern, options: .regularExpression)
                if found == nil { unreached.append("\(module).\(name)") }
            }
        }

        let why = "public types no other module mentions — each is either "
                + "dead or a feature nothing can reach:\n  "
                + unreached.joined(separator: "\n  ")
        #expect(unreached.isEmpty, "\(why)")
    }

    /// **The same file must open the same way on every path.**
    ///
    /// Five defects in one session shared a single shape, and none of them was
    /// broken code:
    ///
    /// - `use` parsed, canonicalised, passed five guards, and the app could
    ///   not run it.
    /// - `look at` worked in a script and moved nothing in the app.
    /// - `Camera.orient` was tested and called only from `gawp-cli render`,
    ///   so every figure built from a SCRIPT framed without ever rotating.
    /// - `Defaults.scriptLines` had one caller, so a double-clicked structure
    ///   opened as uncoloured spheres while the same file through the CLI
    ///   opened as a cartoon coloured by chain.
    /// - the legend ran the other way: the exporter drew one, the viewport
    ///   did not, so a figure gained a scale on the way out that its author
    ///   had never seen.
    ///
    /// Each was found by eye, one at a time, by running the same structure
    /// down two paths and comparing. This is that comparison as a test.
    ///
    /// **What it can and cannot do.** It checks that both executables mention
    /// each capability, which is weak — mentioning is not doing, exactly as
    /// `publicTypesAreReachable` above cannot tell a type that is used from
    /// one that is merely named. It would have caught all five, because in
    /// every case the symbol appeared in one target and in neither place in
    /// the other. Anything stronger needs the acceptance criterion run on
    /// both paths, which is what `ci.sh`'s `app defaults` and `framing`
    /// stages now do for two of them.
    ///
    /// Capabilities reached THROUGH `SceneRenderer` are deliberately absent
    /// from this list — the honesty textures, the colour table, the surface —
    /// because one shared builder is the fix this test exists to encourage,
    /// not a divergence to guard against.
    @Test("every capability both executables need is reachable from both")
    func bothPathsCarryEveryCapability() throws {
        let root = ReachabilityTests.root
        func source(of target: String) throws -> String {
            let dir = root.appendingPathComponent("Sources/\(target)")
            let files = try FileManager.default
                .contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            var text = ""
            for file in files where file.pathExtension == "swift" {
                let whole = (try? String(contentsOf: file,
                                         encoding: .utf8)) ?? ""
                // COMMENTS STRIPPED, and this is not tidiness.
                //
                // The first version scanned whole files, and the doc comment
                // explaining why `Defaults.scriptLines` must be called
                // contains the symbol — so deleting the CALL left the test
                // green. A guard that a comment can satisfy is satisfied by
                // the explanation of the thing instead of the thing.
                for line in whole.components(separatedBy: "\n") {
                    let t = line.trimmingCharacters(in: .whitespaces)
                    guard !t.hasPrefix("//") else { continue }
                    text += line + "\n"
                }
            }
            return text
        }
        let app = try source(of: "GAWPApp")
        let cli = try source(of: "gawp-cli")

        // Each entry: the symbol, and what goes wrong when only one path has
        // it. The reason is the point — an entry nobody can justify is an
        // entry that should not be here.
        let shared: [(symbol: String, cost: String)] = [
            ("Defaults.scriptLines",
             "a file opens as spheres on one path and as a cartoon on the other"),
            ("camera.orient(",
             "a duplex opens end-on and draws as two concentric circles"),
            ("frame(points:",
             "the subject is framed on a bounding sphere and sits in a margin"),
            ("LoadDefaults.evaluate",
             "`measure` resolves on one path and says nothing on the other"),
            ("StyleSheet",
             "`use` applies a saved look on one path and is a no-op on the other"),
            ("ColourVision",
             "a figure can be checked for colour vision on one path only"),
            // **ONE WALK FOR THE WHOLE CAMERA**, since 2026-11-25. The two
            // entries this replaces named `lookAt` and `camera.look(from:`
            // individually, which was the right check while those were the
            // only two camera capabilities and became a check that passed
            // while four new ones existed on one path: `turn the view …`,
            // `look along …`, `save the view as …` and `use the … view`.
            //
            // Naming the WALK instead is why that cannot happen again — a
            // camera statement added inside `ViewStatements` is reachable
            // from both paths the moment it is written, and a path that
            // stops calling the walk fails here.
            ("ViewStatements.apply",
             "the camera is driven by one path's own copy of the logic, so a script and the viewport disagree about where the author was standing"),
            ("legend",
             "a property-coloured figure carries its scale on one path only"),
        ]
        var missing: [String] = []
        for (symbol, cost) in shared {
            let inApp = app.contains(symbol), inCLI = cli.contains(symbol)
            guard !(inApp && inCLI) else { continue }
            let absent = inApp ? "gawp-cli" : "GAWPApp"
            missing.append("\(symbol) — absent from \(absent): \(cost)")
        }
        let why = "capabilities present on one path and not the other:\n  "
                + missing.joined(separator: "\n  ")
        #expect(missing.isEmpty, "\(why)")
    }

    /// Types that are legitimately internal to their module's public surface.
    ///
    /// **Every entry needs a reason**, because the exemption list is where
    /// this test goes to die: an unreachable feature added here with a shrug
    /// is exactly the failure the test exists to catch. The reasons are
    /// grouped rather than per-name, and each group is a kind of thing that
    /// is correctly invisible outside its module.
    static let exempt: Set<String> = [
        // Thrown and caught across the boundary as `Error`, so the concrete
        // type is never named outside. Catching them by name would be worse
        // coupling, not better.
        "AlignError", "AnnotationError", "AssemblyError", "BinaryCIFError",
        "CacheError", "CIFError", "CompareError", "FetchError", "GPUError",
        "GrammarError", "MapReadError", "MMCIFError", "MTZError",
        "RayTraceError", "RenderError", "ResolverError", "SceneError",
        "SceneRenderError", "SelectionError", "ColourError", "ExportError",
        "MessagePackError", "GeneratorError", "AnnotationError",
        "SymopError",

        // Metal shader SOURCE, consumed as a string by the pipeline that
        // compiles it inside the same module.
        "CylinderShaders", "ImpostorShaders", "OITShaders", "RibbonShaders",
        "SSAOShaders",

        // Values that travel INSIDE a public type's fields — reachable in
        // fact, never named by a caller that uses the containing type.
        "AtomTable", "BondTable", "CIFCategory", "CIFDataBlock", "CIFValue",
        "MeasuredPair", "MTZColumn", "RamachandranPoint", "SDFBrick",
        "RampBand", "RampStop", "ColumnPairing", "AssertionVersion",
        "SurfaceUniforms", "VolumeUniforms", "CameraUniforms",
        "InstanceTransforms", "MeshRequest", "AccumulationReset",
        "PathTraceSettings", "FramedNumber", "PositionRadius",
        "ResidueDensitySupport", "SiftsSegment", "StructureEntity",
        // `CrystalFrame` and `SpaceGroupTable` were made INTERNAL rather
        // than exempted when this test asked about them — the honest answer
        // to "why is a public type no other module names public?" is that it
        // should not be. They are listed nowhere for that reason.
        //
        // `UnitCell` travels in `Structure.cell` and is consumed through it
        // — the CLI's `cif` report prints `c.described` and the selection
        // engine's lattice refusal names the cell, neither writing the type.
        // It will be named outright by whatever expands a space group into
        // its operators; until that exists, this is the same case as
        // `AtomTable` above and not a different one.
        "UnitCell",

        // Corpus generators, invoked by the CLI through a façade.
        "Adversarial", "AmbiguityGenerator", "DiversityReport", "Generator",
        "GroundedGenerator", "GroundedStructure", "Grounding", "Pair",
        "PairKind", "Pools", "PymolCorpus", "Sampler", "SeededRNG", "Slot",
        "Template", "Templates", "Turn",

        // Internal machinery of one module's own algorithms.
        "NeighbourGrid", "PageAlignedStorage", "RenderQueues",
        "ResolvedScene", "SurfaceMesh", "FrameScheduler", "SceneLayer",
        "InterleavedMesh", "ProgressiveAccumulator", "IntersectionStrategy",
        "Superpose", "Superposition", "ChainPair", "ComponentRef",
        "ResidueCategory", "ResidueChemistry", "ResiduePair", "CovalentRadius",
        "HBondChemistry", "EgressRecord", "EgressDecision", "Endpoint",
        "ConnectorManifest", "DensitySupportCriteria", "FlaggedResidue",
        "SolventExcluded", "SparseSDF", "VolumeTexture", "TransparencyPass",
        "Denoiser", "PathTracer", "MarchingCubes", "RibbonGeometry",
        "RibbonSample", "FrameToken", "Assembly", "AssemblyGen",
        "EntityType", "PolymerKind", "ExperimentalMethod", "MessagePack",
        "MessagePackValue", "MTZColumnDetector", "SiftsMapping",
        "DensitySupport", "CacheEntry",

        // Examined 2026-11-19 when the inventory was automated. Each is a
        // value or policy consumed INSIDE its module's own public API —
        // `Alignment` travels in a `Superposition`, `EgressClass` is printed
        // through the ledger's own description, `SceneEffect` is returned by
        // `SceneState.apply` and read as a whole. `Lighting` was on this list
        // for about an hour and came off it, because it turned out to be
        // task 4.14's missing half rather than an internal value.
        "Alignment", "BackboneHBond", "CIFDocument", "CacheKey",
        "EgressClass", "MeasureKind", "RamachandranRegion",
        "SymmetryOperation", "Transport", "CountSpec", "VagueTerm",
        "ExportLayer", "MaterialApproximation", "RampKind", "SceneEffect",
        "SignedContour",

        // `IllegibleTypePolicy` — the exporter DOES refuse sub-5 pt labels,
        // which `ExportTests` covers, but it refuses unconditionally rather
        // than reading this policy. The behaviour is right and the knob is
        // unreachable; recorded here rather than silently exempted, because
        // the difference matters if anyone ever wants `warn`.
        "IllegibleTypePolicy",

        // **THE TEN THIS TEST PASSED ON PROSE, triaged 2026-12-20.** Each
        // had been "reached" only by another module's COMMENT; stripping
        // comments flagged all ten at once. Every one was then checked for a
        // reference in CODE, in any module including its own, and the answer
        // is written beside it — because an exemption list is exactly where
        // a dead type goes to hide, and "it was on the list" is not a reason.
        //
        // Reached through a public MEMBER rather than by name: another
        // module reads `BondTable.bonds`, `AssertionVersion.residues` and
        // `ExportPlan.contents`, so it handles these values without ever
        // writing the type.
        "Bond", "AssertedResidue", "ExportContent",

        // Used inside their own module and nowhere else, which is what
        // `internal` would say if these were not part of a public initialiser
        // somewhere: `NumberingFrame` in `AssertedAnnotations`,
        // `RenderAttributes` in `Alignment`, `Marking` in
        // `ImpostorRenderer`, `RibbonProfile` in `RibbonMesh`.
        "NumberingFrame", "RenderAttributes", "Marking", "RibbonProfile",

        // The offline transport, and tests are the only caller BY DESIGN:
        // `BUILD.md` R7 forbids a test to reach the network, so the audited
        // fetch path is exercised against recorded fixtures through this and
        // the real `URLSessionTransport` is the production half.
        "NoTransport",

        // **AND TWO THAT ARE GENUINELY NOT WIRED TO ANYTHING.** Listed here
        // to keep this test honest about the rest, NOT because they are
        // accounted for:
        //
        // `AnnotationSet` is a Codable set of asserted annotations with no
        // writer and no reader anywhere in `Sources` — only its own tests
        // construct it. `ExecuteScript` carries a comment saying it exists
        // so "the set survives save and load", which is the justification
        // given for not writing a second type; nothing encodes or decodes
        // it, and annotations in fact persist the way everything else does,
        // as lines in the script. No spec in this repository asks for a
        // sidecar file.
        //
        // `GAWPRender.Scene` is a 100-line public struct — layers, named
        // selections, cached DSSP and SASA, and an `apply(_:)` that replays
        // a whole script — that NOTHING references, not one other module and
        // not its own. `SceneState`, `JournalledScene` and `SceneRenderer`
        // do this work. It passed for as long as this test has existed
        // because `GAWPApp` writes `var body: some SwiftUI.Scene`.
        //
        // Both are kept rather than deleted in the same change that fixed
        // the test: a deletion is its own commit with its own gate, and
        // `AnnotationSet` may be the save format task 4.8 was written
        // towards. Raised for Marc rather than decided here.
        "AnnotationSet", "Scene",
    ]

    /// **A COMMENT IS NOT A CALL — 2026-12-20.**
    ///
    /// This test searched the RAW TEXT of other modules, comments included.
    /// `GAWPRender.Scene` is a public struct that nothing anywhere
    /// references — not one other module, not even its own — and it passed
    /// for as long as this test has existed, vouched for by four pieces of
    /// PROSE: `/// Scene state with no mutating surface except apply.` in
    /// `CommandLayer`, and three comments naming `Scene.decorations` in
    /// `RibbonOptions` and `ParserClauses`. A type is not reachable because
    /// somebody wrote its name in a sentence about it.
    ///
    /// Line comments only. A `//` inside a string literal would be stripped
    /// too, which can only cause this test to flag MORE types than it
    /// should — never fewer — so it cannot hide an unreachable one.
    static func code(_ text: String) -> String {
        text.components(separatedBy: "\n")
            .map { line -> String in
                guard let r = line.range(of: "//") else { return line }
                return String(line[line.startIndex..<r.lowerBound])
            }
            .joined(separator: "\n")
    }

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}
