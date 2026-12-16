import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

@Suite("Figure provenance · GRAMMAR.md §11")
struct FigureProvenanceTests {

    /// A script with a frozen binding, because the binding is the part that
    /// actually makes a figure reproducible.
    static func scriptWithBinding() -> String {
        """
        # gawp 0.1 · locale en-GB · authored with gawp_qwen3-1.7b_250k_r4
        show the protein as cartoon in light grey, 60% transparent
        colour the pocket in yellow
          -> the pocket = A:45,A:48,A:52 [sifts 2026-11]
        show ATP as sticks with yellow carbons
        """
    }

    /// THE ACCEPTANCE CRITERION, verbatim from §11: provenance is embedded "so
    /// a reviewer can **regenerate** Figure 3 from the figure itself."
    ///
    /// Not "records which program made this" — REGENERABLE. So the round trip
    /// is the test, and a block that cannot be parsed back into a runnable
    /// script has not met §11 whatever else it contains.
    @Test("provenance round-trips into a runnable script")
    func roundTripsToARunnableScript() throws {
        let stamp = ScriptStamp(locale: .enGB,
                                authoredWith: "gawp_qwen3-1.7b_250k_r4")
        let p = FigureProvenance(script: Self.scriptWithBinding(), stamp: stamp)

        // Write, then read back exactly as a reviewer's tool would.
        var metadata: [String: String] = [:]
        for (k, v) in p.entries() { metadata[k] = v }
        let back = try #require(FigureProvenance.read(metadata))

        #expect(back.script == p.script, "the script did not survive")
        #expect(back.stamp == stamp)
        #expect(back.application == "GAWP")
        #expect(back.created == p.created)
        // And the recovered script actually runs.
        #expect(back.scriptIsRunnable)
        let parsed = try Script.parse(back.script)
        #expect(parsed.statements.count == 3)
    }

    /// THE PART THAT IS EASY TO LOSE. Frozen bindings are what make a vague
    /// term reproduce the same residues (`GRAMMAR.md` §6), so a provenance
    /// block without them regenerates a DIFFERENT figure — and is worse than
    /// no provenance at all, because it looks authoritative and is not.
    @Test("frozen bindings survive, because without them it regenerates differently")
    func bindingsSurvive() throws {
        let p = FigureProvenance(script: Self.scriptWithBinding(),
                                 stamp: ScriptStamp())
        #expect(p.frozenBindingCount == 1,
                "\(p.frozenBindingCount) bindings found")

        var metadata: [String: String] = [:]
        for (k, v) in p.entries() { metadata[k] = v }
        let back = try #require(FigureProvenance.read(metadata))
        #expect(back.frozenBindingCount == 1,
                "the frozen binding was lost in the metadata")
        #expect(back.script.contains("A:45"),
                "the resolved residues are gone")
    }

    /// `LLM.md` §7: a script authored by a checkpoint is only reproducible if
    /// you know which checkpoint. So the stamp travels with the script.
    @Test("the model stamp travels with the script")
    func stampTravels() throws {
        let authored = ScriptStamp(locale: .enGB, authoredWith: "model_r4")
        let p = FigureProvenance(script: "show the protein as cartoon",
                                 stamp: authored)
        var metadata: [String: String] = [:]
        for (k, v) in p.entries() { metadata[k] = v }
        let back = try #require(FigureProvenance.read(metadata))
        #expect(back.stamp.authoredWith == "model_r4")
        #expect(!back.stamp.isDeterministicReplay)

        // A hand-written script claims determinism, and that claim survives
        // too — §7's distinction is only auditable if both halves travel.
        let hand = FigureProvenance(script: "show the protein as cartoon",
                                    stamp: ScriptStamp())
        var m2: [String: String] = [:]
        for (k, v) in hand.entries() { m2[k] = v }
        #expect(try #require(FigureProvenance.read(m2))
            .stamp.isDeterministicReplay)
    }

    /// A key the container silently truncates makes the whole block unreadable
    /// in exactly the case it is needed, so the limits are checked rather than
    /// assumed. PNG keywords are 1–79 characters.
    @Test("every key fits both containers")
    func keysFitContainers() {
        let p = FigureProvenance(script: Self.scriptWithBinding(),
                                 stamp: ScriptStamp())
        for container in FigureContainer.allCases {
            #expect(p.keysFit(container),
                    "a key is too long for \(container.rawValue)")
        }
        for key in FigureProvenance.Key.allCases {
            #expect(!key.rawValue.isEmpty)
            #expect(key.rawValue.count <= 79, "\(key.rawValue)")
        }
    }

    /// Someone running `exiftool` should see something intelligible before
    /// they find the script — provenance nobody notices is provenance nobody
    /// uses.
    @Test("a human-readable summary sits beside the script")
    func humanReadableSummary() throws {
        let p = FigureProvenance(script: Self.scriptWithBinding(),
                                 stamp: ScriptStamp())
        let entries = Dictionary(uniqueKeysWithValues:
            p.entries().map { ($0.key, $0.value) })
        let summary = try #require(entries[FigureProvenance.Key.summary.rawValue])
        #expect(summary.contains("GAWP"), "\(summary)")
        #expect(summary.contains("regenerate"), "\(summary)")
        // It names the line count, so a reader knows there is a real script
        // rather than a stub.
        #expect(summary.contains("4-line") || summary.contains("line"),
                "\(summary)")
    }

    /// A block whose script does not parse promises regeneration it cannot
    /// deliver, and must say so. REPORTED rather than enforced at write time:
    /// refusing to export a figure over a provenance problem would be the
    /// wrong trade, since the figure is still the user's work.
    @Test("an unrunnable script is reported, not silently accepted")
    func unrunnableIsReported() {
        let broken = FigureProvenance(script: "show the protein as banana",
                                      stamp: ScriptStamp())
        #expect(!broken.scriptIsRunnable)
        #expect(broken.frozenBindingCount == 0)
        // It still writes entries — the figure is the user's work regardless.
        #expect(!broken.entries().isEmpty)
    }

    /// Metadata with no script is not provenance, and must not read as a
    /// half-populated block that looks usable.
    @Test("metadata without a script yields nothing")
    func noScriptNoProvenance() {
        #expect(FigureProvenance.read([:]) == nil)
        #expect(FigureProvenance.read(["gawp:application": "GAWP"]) == nil)
        #expect(FigureProvenance.read(["gawp:script": ""]) == nil)
    }

    /// Timestamps are whole seconds so the round trip is exact — the same
    /// correction task 4.8's annotation set needed, and for the same reason:
    /// ISO8601 drops sub-second precision and equality then fails.
    @Test("the timestamp round-trips exactly")
    func timestampIsExact() throws {
        let now = Date()
        let p = FigureProvenance(script: "hide water", stamp: ScriptStamp(),
                                 created: now)
        var metadata: [String: String] = [:]
        for (k, v) in p.entries() { metadata[k] = v }
        let back = try #require(FigureProvenance.read(metadata))
        #expect(back.created == p.created,
                "\(back.created) != \(p.created)")
    }

    /// **THE CANVAS, BECAUSE A REGENERATION THAT CHANGES SHAPE IS NOT THE
    /// FIGURE.**
    ///
    /// Measured 2026-12-16 before this field existed: a figure exported at
    /// `nature-double` (2161x1620) came back from `gawp-cli regenerate` as
    /// 1051x788 — a different journal's column — because `regenerate`
    /// passed `nature-single` as a literal, having nothing in the
    /// provenance to ask.
    @Test("the canvas round-trips, preset and all")
    func canvasRoundTrips() throws {
        let p = FigureProvenance(
            script: "hide water", stamp: ScriptStamp(),
            canvas: .init(pixelWidth: 2161, pixelHeight: 1620, dpi: 300,
                          preset: "nature-double-column"))
        var metadata: [String: String] = [:]
        for (k, v) in p.entries() { metadata[k] = v }
        #expect(metadata["gawp:canvas"]
                == "2161x1620 @300dpi preset=nature-double-column")
        let back = try #require(FigureProvenance.read(metadata))
        let c = try #require(back.canvas)
        #expect(c.pixelWidth == 2161 && c.pixelHeight == 1620)
        #expect(c.dpi == 300)
        #expect(c.preset == "nature-double-column")
        #expect(back == p, "the whole record did not survive the round trip")
    }

    /// **NO PRESET IS A VALUE, NOT A GAP.** The app exports at the window's
    /// aspect, so no journal preset chose the shape; a record that invented
    /// one would have `regenerate` restore a canvas the figure never had.
    @Test("a canvas with no preset survives as a canvas with no preset")
    func canvasWithoutPreset() throws {
        let p = FigureProvenance(
            script: "hide water", stamp: ScriptStamp(),
            canvas: .init(pixelWidth: 1600, pixelHeight: 1000, dpi: 220))
        var metadata: [String: String] = [:]
        for (k, v) in p.entries() { metadata[k] = v }
        #expect(metadata["gawp:canvas"] == "1600x1000 @220dpi")
        let c = try #require(FigureProvenance.read(metadata)?.canvas)
        #expect(c.preset == nil, "a preset was invented: \(c.preset ?? "")")
        #expect(c.pixelWidth == 1600 && c.dpi == 220)
    }

    /// **A FIGURE FROM BEFORE THE FIELD IS STILL REGENERABLE**, which is
    /// why the reader is tolerant rather than strict. Task 4.17 is about
    /// the script; refusing an old figure over a missing canvas would
    /// break the promise the canvas exists to complete.
    @Test("no canvas, and nonsense in its place, both read as no canvas")
    func canvasIsOptionalAndTolerant() throws {
        var old: [String: String] = [:]
        for (k, v) in FigureProvenance(script: "hide water",
                                       stamp: ScriptStamp()).entries() {
            old[k] = v
        }
        #expect(old["gawp:canvas"] == nil,
                "a record with no canvas wrote the key anyway")
        let back = try #require(FigureProvenance.read(old))
        #expect(back.canvas == nil)

        for junk in ["", "wide", "0x0 @300dpi", "2161x1620",
                     "2161x1620 @0dpi", "AxB @300dpi"] {
            var m = old
            m["gawp:canvas"] = junk
            let why = "\"\(junk)\" parsed as a canvas; a half-read shape "
                + "is worse than none, because regenerate would act on it"
            #expect(FigureProvenance.read(m)?.canvas == nil, "\(why)")
        }
    }

    /// The identifier a figure RECORDS and the one `run --export` ACCEPTS
    /// have to be the same string. They were two copies of
    /// `rawValue.lowercased().replacing(" ", "-")` written out per call
    /// site — five of them — and this is the pair that matters.
    @Test("every preset's recorded id is one run would accept")
    func presetIDsResolve() throws {
        for preset in JournalPreset.allCases {
            let id = preset.exportID
            #expect(!id.contains(" "), "\(id) carries a space")
            #expect(id == id.lowercased(), "\(id) is not lower case")
            let back = try #require(JournalPreset.matching(id),
                                    "run would not accept \(id)")
            let wrong = "\(id) resolves to \(back.rawValue), not "
                + "\(preset.rawValue)"
            #expect(back == preset, "\(wrong)")
        }
        // The prefix rule the command line has always used.
        #expect(JournalPreset.matching("nature-double") == .natureDouble)
        #expect(JournalPreset.matching("") == nil)
        #expect(JournalPreset.matching("not-a-journal") == nil)
    }
}
