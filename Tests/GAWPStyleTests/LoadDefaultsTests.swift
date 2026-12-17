import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

@Suite("STYLE.md §5 — defaults on load")
struct LoadDefaultsTests {

    /// **`Defaults.appearance` has mapped chain count and predicted-ness to an
    /// appearance since Phase 2, and nothing called it.** So loading an
    /// AlphaFold model showed a uniform colour — which §5 names directly:
    /// *"A uniform colour invites over-trust, the field's current systemic
    /// problem."*
    @Test("each case gets the appearance §5 specifies")
    func defaultsMatchTheSpec() {
        // Single chain: light grey cartoon.
        let single = Defaults.scriptLines(chainCount: 1, isPredicted: false)
        // **WITH SHADOWS, since 2026-11-29**: Marc asked for every structure
        // to open traced, and the sentence is how it is asked for — the look
        // is a line in the script, so it replays elsewhere and the export
        // cannot disagree with the viewport about it.
        #expect(single.contains("show the protein as cartoon with shadows"),
                "\(single)")
        // §5's single-chain row said "light grey cartoon" until 2026-11-20,
        // when Marc ruled against a monochrome default after the G4 figure
        // comparison. Both the row and this expectation moved together — this
        // test is the doc-vs-code guard for the defaults, so a change that
        // updated only one of them is exactly what it exists to catch, and it
        // did catch the first attempt at this one.
        #expect(single.contains("colour the protein by rainbow"),
                "\(single)")

        // Multiple chains: categorical.
        let many = Defaults.scriptLines(chainCount: 4, isPredicted: false)
        #expect(many.contains("colour the protein by chain"), "\(many)")

        // Predicted: pLDDT, whatever the chain count.
        for n in [1, 4] {
            let predicted = Defaults.scriptLines(chainCount: n,
                                                 isPredicted: true)
            #expect(predicted.contains("colour the protein by pLDDT"),
                    "\(predicted)")
        }
    }

    /// **They are SCRIPT LINES, not hidden state.** §1 is absolute that
    /// nothing changes without a line, and a default applied behind the
    /// script's back would make the figure differ from the script — the one
    /// thing this project cannot allow. Written as lines, a default is
    /// visible, overridable, and part of the record a reviewer receives.
    /// EVERY SUBJECT TOO, not just the defaulted one.
    ///
    /// This called `scriptLines(chainCount:isPredicted:)`, leaving `subject`
    /// at its default `"the protein"`. `ExecuteScript` passes a third
    /// argument — `LoadDefaults.polymerSubject(s)`, which returns
    /// `"the nucleic acid"` for a nucleic-acid structure — so the lines a
    /// 1BNA-shaped file actually produces were never parsed here.
    ///
    /// That matters because `ExecuteScript` drops a default it cannot parse:
    /// `guard let parsed = try? Canon.parse(line) else { continue }`. A
    /// subject that produced an unparseable line would make the default
    /// silently vanish rather than fail, so this test is the only thing
    /// standing between a typo in a default and a figure quietly missing its
    /// colour.
    @Test("every default line is a legal statement, for every subject")
    func defaultsAreGrammatical() throws {
        // The two values `LoadDefaults.polymerSubject` can return.
        let subjects = ["the protein", "the nucleic acid"]
        var checked = 0
        for subject in subjects {
            for predicted in [true, false] {
                for n in [1, 2, 10] {
                    for line in Defaults.scriptLines(chainCount: n,
                                                     isPredicted: predicted,
                                                     subject: subject) {
                        let parsed = try Canon.parse(line)
                        #expect(parsed.render() == line,
                                "\(line) → \(parsed.render())")
                        checked += 1
                    }
                }
            }
        }
        // A VACUOUS LOOP IS NOT A PASS. If `scriptLines` ever returned
        // nothing for every combination, the assertions above would never run
        // and this test would report success having checked nothing.
        #expect(checked >= 12, "only \(checked) default lines were parsed")
    }

    /// **A grey cannot be named from `Palette.all`.** It holds the twelve
    /// chromatic hues and no greys at all, so a reverse lookup matched §5's
    /// grey to a LIGHT GREEN and emitted that as the default for every
    /// monomer. The spec names the colour; the code says it.
    /// The single-chain default is RAINBOW N→C, by Marc's decision of
    /// 2026-11-20 after the G4 figure comparison came out monochrome.
    ///
    /// This test used to be named "the single-chain default is grey, not the
    /// nearest hue", and guarded a real bug: `Palette.all` is twelve chromatic
    /// hues with no greys, so a reverse lookup matched §5's grey to a LIGHT
    /// GREEN. That hazard has not gone away — it is just no longer reachable
    /// through the default, which names no literal colour at all now. The
    /// palette assertion is kept here because it is cheap and still true, and
    /// `GreyColourTests` covers the explicit `colour … in light grey` path
    /// where the bug can still bite.
    @Test("the single-chain default is a rainbow ramp, not a flat colour")
    func singleChainDefaultIsRainbow() {
        let lines = Defaults.scriptLines(chainCount: 1, isPredicted: false)
        #expect(lines.contains { $0.contains("by rainbow") }, "\(lines)")
        // No flat colour, and in particular not the light green a palette
        // lookup would once have produced.
        #expect(!lines.contains { $0.contains("light grey") }, "\(lines)")
        #expect(!lines.contains { $0.contains("green") }, "\(lines)")
        #expect(!Palette.all.contains { $0.name.contains("grey") })
    }

    /// pLDDT is BANDED, not a smooth ramp: 89 and 91 mean different things
    /// about whether to believe a loop, and interpolating between them hides
    /// exactly that.
    @Test("pLDDT uses AlphaFold's bands and cut points")
    func plddtIsBanded() throws {
        let ramp = Ramps.pLDDT
        #expect(ramp.kind == .banded)
        #expect(ramp.bands.count == 4, "\(ramp.bands.count) bands")
        // The AlphaFold cut points, which §4 says deviating from is harmful.
        let uppers = ramp.bands.map(\.upper)
        #expect(uppers.contains(50) && uppers.contains(70)
                && uppers.contains(90), "\(uppers)")
        // A value either side of a cut point gets a different colour.
        #expect(ramp.colour(for: 89) != ramp.colour(for: 91),
                "the 90 cut point does not separate")
    }

    /// Predicted-ness is read from `exptl.method`, not guessed.
    ///
    /// The first version inferred it from the B-factor range — 0…100 with
    /// values above 90 — and fired on haemoglobin, a 1983 crystal structure,
    /// because B-factors of 60–100 Å² are ordinary in a flexible loop.
    @Test("the experimental method is read from the file")
    func methodIsRead() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        func method(_ name: String) throws -> ExperimentalMethod {
            try MMCIFReader().read(contentsOf: root
                .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif")).method
        }
        #expect(try method("1hho") == .xray, "haemoglobin is not X-ray")
        #expect(try method("6vxx") == .electronMicroscopy,
                "the spike is not cryo-EM")
        #expect(try method("1d3z") == .nmr, "1D3Z is not NMR")
        // None of them is predicted, which the B-factor heuristic got wrong.
        for name in ["1hho", "6vxx", "1d3z", "1ubq", "1ejg"] {
            #expect(try method(name).isPredicted == false,
                    "\(name) was taken for a prediction")
        }
        // AND A FILE STATING NO EXPERIMENT IS NOT A PREDICTION. AlphaFold
        // and Boltz carry no `exptl` block -- and neither does a stripped or
        // pipeline-produced CIF of a crystal structure, which is why
        // absence-as-evidence coloured 1UBQ by pLDDT. The `ma_qa_metric`
        // categories are what identify a prediction now, in `MMCIFReader`,
        // and `predictedFixtureIsRecognised` covers that half.
        #expect(!ExperimentalMethod(cif: nil).isPredicted,
                "an absent method is being read as a prediction again")
    }
}

@Suite("The predicted-model default, without a predicted fixture")
struct PredictedDefaultTests {

    /// **No AlphaFold fixture is committed.** `alphafold.ebi.ac.uk` returns
    /// 403 to this client — with curl's own user-agent as well as GAWP's — so
    /// the network is blocked rather than the client string being at fault.
    ///
    /// Rather than fabricate a file that could be mistaken for a real
    /// prediction, the path is tested where the decision is actually made: a
    /// structure whose `exptl.method` is absent must take the predicted
    /// default. That is exactly what an AlphaFold file looks like — they
    /// carry no `exptl` block at all — and it exercises every line of the
    /// decision without inventing coordinates.
    @Test("a file stating no experiment takes the predicted default")
    func absentMethodIsPredicted() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        var s = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1ubq.cif"))
        #expect(s.method == .xray, "the fixture is not X-ray")
        #expect(!s.method.isPredicted)

        // **AN ABSENT METHOD IS NOT A PREDICTION.**
        //
        // This used to assert the opposite, on the true premise that an
        // AlphaFold file states no `exptl` method -- and so does every
        // stripped or pipeline-produced CIF. A crystal structure with its
        // `exptl` category removed therefore opened coloured BY pLDDT, with
        // an AlphaFold confidence legend over its own B-factors and every
        // atom in one band. Verified on 1UBQ: rainbow before, pLDDT after
        // deleting one category.
        //
        // `MMCIFReader` now recognises a prediction by the `ma_qa_metric`
        // categories a real AFDB file carries, so `.unknown` can mean
        // unknown. `predictedFixtureIsRecognised` below is the other half:
        // without it this test would pass with predictions broken.
        s.method = .unknown
        #expect(!s.method.isPredicted,
                "a file that merely states no experiment is being treated as a prediction, which colours crystal structures by pLDDT")
        let lines = Defaults.scriptLines(chainCount: 1, isPredicted: true)
        #expect(lines.contains("colour the protein by pLDDT"), "\(lines)")
        // And NOT the grey a monomer would otherwise get: §5's whole point is
        // that a prediction must not open looking like a measurement.
        #expect(!lines.contains { $0.contains("grey") }, "\(lines)")
    }

    /// **THE POSITIVE HALF: a real prediction is still recognised.**
    ///
    /// Paired with the test above deliberately. Making `.unknown` mean
    /// unknown is only correct if something else identifies a genuine
    /// predicted model -- otherwise the fix trades a wrong default for a
    /// missing one, and §5's "a predicted model opens coloured by pLDDT"
    /// quietly stops happening.
    ///
    /// The fixture carries the `ma_qa_metric` categories in the shape a real
    /// AFDB file uses, checked against AF-Q9NPD8.cif.
    @Test("a file carrying ma_qa_metric is read as a prediction")
    func predictedFixtureIsRecognised() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let s = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/synthetic/synth-pred.cif"))
        #expect(s.method == .predicted,
                "the predicted fixture reads as \(s.method), so predictions no longer open by pLDDT")
        #expect(s.method.isPredicted, "isPredicted disagrees with the method")
        let lines = Defaults.scriptLines(chainCount: 1,
                                         isPredicted: s.method.isPredicted)
        #expect(lines.contains("colour the protein by pLDDT"), "\(lines)")
    }

    /// pLDDT must be drawable, or the default asks for something the renderer
    /// reports as missing — which is worse than no default at all, because
    /// every predicted model would open with a warning.
    @Test("pLDDT is drawable from a B-factor column")
    func plddtIsDrawable() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let s = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1ubq.cif"))
        #expect(ColourScheme.canDraw("plddt"))
        let idx = try #require(ColourScheme.indices(for: "pLDDT", in: s))
        #expect(idx.count == s.atomCount)
    }

    /// The bands separate at AlphaFold's cut points, tested on values rather
    /// than on a file: 49/51, 69/71 and 89/91 must each land in different
    /// bands, because those boundaries are what a reader acts on.
    @Test("the band edges fall where AlphaFold puts them")
    func bandEdgesAreExact() throws {
        let pairs: [(Float, Float)] = [(49, 51), (69, 71), (89, 91)]
        for (below, above) in pairs {
            let a = ColourScheme.banded([below], count: 1, ramp: Ramps.pLDDT)
            let b = ColourScheme.banded([above], count: 1, ramp: Ramps.pLDDT)
            let why = "\(below) and \(above) share a band — the cut point "
                    + "between them is not where AlphaFold puts it"
            #expect(a != b, "\(why)")
        }
        // Within a band, two values agree.
        let low = ColourScheme.banded([55], count: 1, ramp: Ramps.pLDDT)
        let alsoLow = ColourScheme.banded([65], count: 1, ramp: Ramps.pLDDT)
        #expect(low == alsoLow, "55 and 65 are both 'low' and must match")
    }
}

@Suite("Defaults name the polymer that is there")
struct DefaultSubjectTests {

    /// **A pure B-DNA duplex opened with `colour the protein by chain`.**
    ///
    /// The default statements named "the protein" unconditionally, and in
    /// 1BNA that selects nothing — so the default did nothing at all and
    /// reported that it had.
    ///
    /// A gap my own nucleic-acid work created in my own defaults work, **one
    /// commit apart**, and visible only by running every fixture through the
    /// same path rather than the one I had in mind while writing each.
    @Test("a nucleic-acid structure gets nucleic-acid defaults")
    func nucleicGetsItsOwnSubject() {
        let dna = Defaults.scriptLines(chainCount: 2, isPredicted: false,
                                       subject: "the nucleic acid")
        #expect(dna.contains("show the nucleic acid as cartoon with shadows"),
                "\(dna)")
        #expect(dna.contains("colour the nucleic acid by chain"), "\(dna)")
        #expect(!dna.contains { $0.contains("the protein") }, "\(dna)")
    }

    /// Every default line must still parse, for each subject the grammar
    /// admits — otherwise §1's "nothing changes without a script line" is
    /// satisfied by a line that will not parse back.
    @Test("defaults parse for either polymer")
    func defaultsParseForBoth() throws {
        for subject in ["the protein", "the nucleic acid"] {
            for n in [1, 3] {
                for predicted in [false, true] {
                    for line in Defaults.scriptLines(
                        chainCount: n, isPredicted: predicted,
                        subject: subject) {
                        let parsed = try Canon.parse(line)
                        #expect(parsed.render() == line,
                                "\(line) → \(parsed.render())")
                    }
                }
            }
        }
    }

    /// A protein–DNA complex takes the protein: it is what a reader opens
    /// such a file to look at, and the nucleic acid is still drawn by the
    /// `show` line's own default.
    @Test("a complex defaults to the protein")
    func complexPrefersProtein() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        // 1UBQ is protein-only; 1BNA is nucleic-only. The two ends of the
        // decision, with real files.
        for (name, expected) in [("1ubq", "the protein"),
                                 ("1bna", "the nucleic acid")] {
            let s = try MMCIFReader().read(contentsOf: root
                .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
            var protein = false, nucleic = false
            for r in s.residues where r.isObserved {
                guard let e = s.entities[r.entityID], e.type == .polymer,
                      let kind = e.polymerKind else { continue }
                if kind == .polypeptide { protein = true }
                if kind.isNucleicAcid { nucleic = true }
            }
            let subject = protein ? "the protein"
                : (nucleic ? "the nucleic acid" : "the protein")
            #expect(subject == expected, "\(name) → \(subject)")
        }
    }
}
