import Testing
import Foundation
import GAWPGrammar
import GAWPData
@testable import GAWPStyle

/// **EVERY LIVE CHIP MUST REACH THE STRUCTURE.**
///
/// Marc, 2026-11-29: *"all annotations and chips should be interactive with
/// the structure on the canvas like the sequence ruler is."*
///
/// The first version of the annotations panel drew four chips live on 1ATP —
/// `2 metal sites`, `1 ligand site`, `2 modified residues` — and three of
/// their sentences did not exist in §5's vocabulary. `select the metal
/// sites` would have answered *nothing in this structure is called "the
/// metal sites"*, in a panel built to make annotations clickable. Nothing
/// caught it: the view asked only whether a `String?` was non-nil, which is
/// a guard that cannot fail, and no test ever parsed what a chip would
/// submit.
///
/// So this suite takes every chip and row the three panels draw, for several
/// real structures, and RESOLVES what clicking it would do against the real
/// grammar and the real selection engine. A chip that is drawn live and
/// selects nothing fails here.
@Suite("a live chip selects real atoms")
struct LivePanelTests {

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    /// Resolves a statement's object the way the app will.
    static func atoms(_ text: String, _ s: Structure) throws -> Int {
        let st = try Canon.parse(text)
        guard let object = st.object else { return 0 }
        return try SelectionEngine(structure: s).resolve(object).count
    }

    /// What a chip submits when clicked: the ruler's own selection sentence
    /// over its residues, or its statement when it names something else.
    static func sentence(_ chip: MarginPanels.Chip) -> String? {
        if !chip.residues.isEmpty {
            return ResidueOpening.selectStatement(
                ResidueOpening.after(chip: chip.residues, open: []))
        }
        return chip.statement
    }

    @Test("every live annotation chip resolves to atoms, on four structures")
    func annotationChipsResolve() throws {
        for name in ["1atp", "1crn", "1hho", "2rh1"] {
            let s = try Self.structure(name)
            let chips = MarginPanels.structureChips(
                DerivedAnnotations.all(in: s), in: s)
            for chip in chips where chip.isLive {
                let text = try #require(
                    Self.sentence(chip),
                    "\(name): live chip '\(chip.display)' has nothing to submit")
                // **CAUGHT, NOT THROWN.** A throw out of the loop reports the
                // parser's message and NOT the sentence that caused it, so
                // the first run of this test said only "nothing in this
                // structure is called 'residue 6'" — true, and useless.
                do {
                    let n = try Self.atoms(text, s)
                    #expect(n > 0, "\(name): chip '\(chip.display)' submits '\(text)' which selects no atoms")
                } catch {
                    Issue.record("\(name): chip '\(chip.display)' submits '\(text)' which is refused: \(error)")
                }
            }
        }
    }

    @Test("every live model row resolves to atoms, on four structures")
    func modelRowsResolve() throws {
        for name in ["1atp", "1crn", "1hho", "2rh1"] {
            let s = try Self.structure(name)
            for row in ModelDetails.all(of: s) where row.isLive {
                let text: String
                if !row.residues.isEmpty {
                    text = ResidueOpening.selectStatement(
                        ResidueOpening.after(chip: row.residues, open: []))
                } else {
                    text = try #require(row.statement)
                }
                do {
                    let n = try Self.atoms(text, s)
                    #expect(n > 0, "\(name): row '\(row.label)' submits '\(text)' which selects no atoms")
                } catch {
                    Issue.record("\(name): row '\(row.label)' submits '\(text)' which is refused: \(error)")
                }
            }
        }
    }

    /// **THE DEFECT ITSELF, named so it cannot come back — at the layer that
    /// can see it.**
    ///
    /// The two sentences the first annotations panel guessed at fail in two
    /// DIFFERENT ways, which is why the parser's own exception table can
    /// only hold one of them:
    ///
    ///   * `select the metal sites` does not parse, and is declared in
    ///     `SpecExampleTests.knownUnparsable`;
    ///   * `select the modified residues` parses perfectly — `consumeName`
    ///     reads it as a literal name — and dies at RESOLUTION.
    ///
    /// Both answer *nothing in this structure is called …*, and a reader of
    /// the panel could not tell them apart. So the guard that matters is
    /// this one: not "does it parse" but "does it reach any atoms".
    @Test("neither noun the panel guessed at reaches any atoms")
    func theGuessedNounsReachNothing() throws {
        let s = try Self.structure("1atp")
        for guessed in ["select the metal sites",
                        "select the modified residues"] {
            var reached = 0
            do { reached = try Self.atoms(guessed, s) } catch { reached = 0 }
            #expect(reached == 0, "'\(guessed)' selects \(reached) atoms now; if §5 has gained the noun, the chips may use it again")
        }
        // **AND 1ATP HAS BOTH**, so the test is about the sentence and not
        // about a structure that happens to have neither. Two metal sites
        // and two modified residues (SEP, TPO), each drawn as a live chip.
        let kinds = Set(DerivedAnnotations.all(in: s).map(\.kind))
        #expect(kinds.contains(.metalSite), "1ATP has metal sites; none were derived")
        #expect(kinds.contains(.modifiedResidue), "1ATP has modified residues; none were derived")
    }

    /// A chip is drawn from `display` and nothing else, because the panel
    /// drew "2 metal sites 2": the label already carried the count and the
    /// view appended it a second time.
    @Test("a chip's text carries its count exactly once")
    func countAppearsOnce() throws {
        let s = try Self.structure("1atp")
        let chips = MarginPanels.structureChips(
            DerivedAnnotations.all(in: s), in: s)
        #expect(!chips.isEmpty, "1ATP has annotations; the panel drew none")
        for chip in chips {
            guard let n = chip.count else { continue }
            let text = chip.display
            let occurrences = text.components(separatedBy: "\(n)").count - 1
            #expect(occurrences == 1, "'\(text)' says its count \(occurrences) times, not once")
        }
    }

    /// A pending source is inert, and says why rather than looking live.
    ///
    /// **PDB IS NOT AMONG THEM.** It is the one source in Marc's list whose
    /// answer is already in the coordinate file — `_struct_site` — so it is
    /// drawn live by `pdbChips` and never waits. A chip that said "PDB …"
    /// would be waiting for a letter it had already opened.
    @Test("a pending database chip is not live and shows its state")
    func pendingChipsAreInert() {
        let pending = MarginPanels.pendingAnnotations()
        #expect(pending.count == MarginPanels.annotationSources.count - 1, "\(pending.count) sources are pending, of \(MarginPanels.annotationSources.count) named")
        #expect(!pending.contains { $0.id == "PDB" }, "PDB is drawn from the file and must not be pending")
        for chip in pending {
            #expect(!chip.isLive, "'\(chip.label)' is pending and drew live")
            #expect(chip.display.hasSuffix("…"),
                    "'\(chip.display)' does not say it is waiting")
        }
    }

    /// **THE PDB SOURCE IS LIVE WITHOUT THE NETWORK**, and its chips reach
    /// atoms like every other chip in the panel.
    @Test("the entry's own SITE records are live chips that select atoms")
    func depositedSitesAreLive() throws {
        let s = try Self.structure("1atp")
        let chips = MarginPanels.pdbChips(s.depositedSites, in: s)
        #expect(chips.count == s.depositedSites.count + 1, "\(chips.count) chips for \(s.depositedSites.count) sites, expected one more than the sites")
        #expect(chips.first?.id == "PDB", "the first chip is the source header")
        for chip in chips where chip.isLive {
            let text = try #require(Self.sentence(chip))
            let n = try Self.atoms(text, s)
            #expect(n > 0, "chip '\(chip.display)' submits '\(text)' which selects no atoms")
        }
    }

    /// A structure with no SITE records is ANSWERED, not waiting. 1CRN has
    /// none, and a chip that waits forever for an answer the file already
    /// gave is the silence R2 forbids.
    @Test("a structure with no site records says so rather than pending")
    func noSitesIsAnswered() throws {
        let s = try Self.structure("1crn")
        let chips = MarginPanels.pdbChips(s.depositedSites, in: s)
        #expect(chips.count == 1, "1CRN produced \(chips.count) PDB chips")
        #expect(!chips[0].isLive, "1CRN's PDB chip drew live with nothing behind it")
        #expect(chips[0].state == .absent("(no site records)"), "1CRN's PDB chip reads '\(chips[0].display)'")
    }
}

/// **THE CHIP TOGGLE, which has to compose without a modifier key.**
@Suite("a chip opens a set, and closes the same set")
struct ChipOpeningTests {

    let a = "residue 10 of chain A"
    let b = "residue 11 of chain A"
    let c = "residue 20 of chain B"

    @Test("a chip adds the residues that are not open yet")
    func addsWhatIsMissing() {
        #expect(ResidueOpening.after(chip: [a, b], open: []) == [a, b])
        #expect(ResidueOpening.after(chip: [c], open: [a, b]) == [a, b, c])
    }

    @Test("a chip whose residues are all open closes exactly those")
    func closesItsOwn() {
        #expect(ResidueOpening.after(chip: [a, b], open: [a, b, c]) == [c])
        #expect(ResidueOpening.after(chip: [c], open: [a, b, c]) == [a, b])
    }

    /// A partly-open set completes rather than closes: clicking a site whose
    /// residues you had half-opened from the ruler should show the site, not
    /// take away the half you had.
    @Test("a partly open chip completes its set")
    func partialCompletes() {
        #expect(ResidueOpening.after(chip: [a, b], open: [a]) == [a, b])
    }

    @Test("a chip with no residues changes nothing")
    func emptyIsNoOp() {
        #expect(ResidueOpening.after(chip: [], open: [a]) == [a])
    }
}
