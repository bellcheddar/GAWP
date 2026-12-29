import SwiftUI
import GAWPData
import GAWPStyle

/// **THE THREE DOORS.**
///
/// Marc, 2026-11-27, choosing fable's concept 2 from five: *"Let's go with
/// concept 2, three doors, also add the dark/light switcher at the top and
/// make dark the default"*.
///
/// What was there before was four lines of grey text in the middle of an
/// empty canvas: "Drop a structure here", "or press ⌘O", the readable
/// extensions, and a note that structures are built in. Every word of it was
/// true and none of it was a way IN — a user with no structure had to know to
/// type before anything could happen.
///
/// The three doors are the three places a structure actually comes from: the
/// PDB, AlphaFold DB, and this Mac. Each one takes what it needs, in a field
/// sized for it, with examples that work.
///
/// **EVERY DOOR COMPILES TO SENTENCES.** A field does not call a loader; it
/// writes `load 1ubq`, then the two lines that make the stated appearance
/// true, and hands them to the same `onStatement` the command bar uses. That
/// is §1 — "no visible state change without a statement" — applied to the
/// one screen that previously had no statements at all, and it means the
/// splash's own promise ("Opens as a rainbow cartoon") is kept BY the script
/// the user can then read, undo and save.
///
/// **THE EXAMPLES ARE READ FROM THE BUNDLE, NOT TYPED.** fable's mock-up
/// offered 1ubq, 1atp, 4hhb and 6vxx. Four hard-coded accessions is a promise
/// about what is inside the app, made in the file least likely to be updated
/// when that changes — and three of those four would have been a network
/// fetch on a train. `GAWPApp.bundledSamples` reads the bundle, so the chips
/// in the first bay cannot offer something that is not there.
struct SplashDoors: View {
    let theme: Theme
    let onStatement: (String) -> Void
    /// **OBSERVED HERE, NOT PASSED DOWN.**
    ///
    /// `CanvasWorkspace` does not see `FileRequests`, and widening its
    /// initialiser is the specific move that exhausted this file's
    /// type-checker budget on 2026-11-27 ("the compiler is unable to
    /// type-check this expression in reasonable time" on adding one
    /// parameter to `onClick`). `Shell` already observes the same singleton
    /// the same way, so this is the established route rather than a new one.
    @ObservedObject private var requests = FileRequests.shared

    private var unit: CGFloat { CGFloat(IconMetrics.gridUnit) }

    /// The bundled accessions, in a stable order, with the demo one first.
    ///
    /// `1atp` is the structure §7's demo script uses and the one every
    /// sentence at the foot of this screen is written against, so it leads
    /// when it is present rather than wherever the alphabet puts it.
    /// **THE SIX THE SPLASH OFFERS, AND WHY IT IS A LIST AGAIN.**
    ///
    /// Marc, 2026-12-23: *"Why do we have '28 structures ship…' on the
    /// splash screen when most of these are not advertised or listed?"* —
    /// and then six he wanted, by name, with a word under each.
    ///
    /// The comment over `GAWPApp.bundledSamples` argues against exactly
    /// this: a hard-coded list is "a claim about the app's own contents
    /// made in the file least likely to be updated when they change". It
    /// was right about what it was describing, and this is a different
    /// claim. `bundledSamples` answers "what ships"; it was being used to
    /// answer "what should a new user open first", and those are not the
    /// same question — the first is a directory listing and the second is
    /// an editorial choice. Twenty-eight fixtures ship because the tests
    /// need them (1UBQ is named in 145 test files), and a reader opening
    /// GAWP for the first time does not want a directory.
    ///
    /// **IT STILL CANNOT ADVERTISE WHAT IS NOT THERE**, which is the half
    /// of the old comment that still applies: each entry is kept only if
    /// the bundle actually holds it, so a featured structure that failed
    /// to ship disappears from the splash rather than greeting a new user
    /// with a button that cannot work.
    static let featuredStructures: [(accession: String, label: String)] = [
        ("1atp", "Kinase"), ("1bl8", "Channel"), ("1bna", "DNA"),
        ("5dk3", "Antibody"), ("4amj", "GPCR"), ("7rpz", "KRAS"),
    ]

    private var featured: [(accession: String, label: String)] {
        let have = Set(GAWPApp.bundledSamples.map { $0.lowercased() })
        return Self.featuredStructures.filter {
            have.contains($0.accession.lowercased())
        }
    }

    private var samples: [String] {
        let all = GAWPApp.bundledSamples
        guard let demo = all.first(where: { $0.lowercased() == "1atp" })
        else { return all }
        return [demo] + all.filter { $0 != demo }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topStrip
            Divider().overlay(swiftUIColour(theme.border))
            HStack(alignment: .top, spacing: 0) {
                pdbBay
                Divider().overlay(swiftUIColour(theme.border))
                alphafoldBay
                Divider().overlay(swiftUIColour(theme.border))
                localBay
                Divider().overlay(swiftUIColour(theme.border))
                smilesBay
            }
            // **AND THE ROW TAKES ITS NATURAL HEIGHT.** A `Divider()` in
            // an `HStack` is a vertical rule that expands to fill whatever
            // it is given, so the three bays kept being stretched to the
            // window after both `maxHeight: .infinity` and the bays' own
            // `Spacer` had gone. `fixedSize` vertically asks the row for
            // its ideal height, which is the tallest bay.
            .fixedSize(horizontal: false, vertical: true)
            // **THE BAND HUGS ITS CONTENT.** It was `maxHeight: .infinity`,
            // which stretched the three bays to fill the window: at the
            // store's 1440x900 the band was 935 pt tall holding 470 pt of
            // content, so half the screen was emptiness with a rule drawn
            // round it. Framed empty space reads as something missing.
            //
            // **AND THE SLACK IS SHARED OUT RATHER THAN POOLED.** With one
            // `Spacer` above the footer, all of it collected in a single
            // 400 pt hole between the doors and "Or start with a sentence",
            // which is the same defect one step along: not framed emptiness
            // now, but a window in two halves with nothing joining them.
            // Two equal spacers put the doors and the starter sentences in
            // one composition and leave the breathing room either side of
            // it, where it reads as margin instead of as absence.
            //
            // The links and the version stay pinned to the bottom, because
            // a colophon in the middle of a window is not a colophon.
            Spacer(minLength: unit * 2)
            starters
            // NO RULE ABOVE THE FOOTER. With the bays no longer stretched,
            // it was a line drawn under 400 pt of nothing — furniture
            // marking a boundary that the gap already marks. §2 removes
            // exactly this.
            Spacer(minLength: unit * 2)
            footer
        }
        .padding(.top, unit * 5)
        // **KEEP OUT FROM UNDER THE SCRIPT MARGIN.**
        //
        // The canvas is the whole window — the margin is a `safeAreaInset`
        // on the shell and the Metal view beneath it ignores the safe area
        // — so without this the three doors are equal thirds of the WINDOW
        // and the third sits behind the script column. Measured: bays at
        // 730 pt each in a 2,200 pt window with the right one cut off at
        // 1,640. Published rather than read from `ChromeInsets.trailing`,
        // because SwiftUI does not observe a static.
        .padding(.trailing, requests.marginWidth)
        // **AND CLEAR THE COMMAND BAR.** Same mechanism as the margin: the
        // bottom strip floats over the canvas, so the splash's last row was
        // drawn beneath it.
        .padding(.bottom, requests.bottomStripHeight)
    }

    // MARK: - The strip along the top

    private var topStrip: some View {
        HStack(alignment: .firstTextBaseline, spacing: unit * 3) {
            Text("GAWP")
                .font(.system(size: CGFloat(TypeScale.size(.display)),
                              weight: .semibold))
                .foregroundStyle(swiftUIColour(theme.text))
            Text("A molecular structure viewer driven by plain English "
                 + "sentences. Open a structure, then say what you want to "
                 + "see. Every sentence is kept in a script that redraws "
                 + "the figure.")
                .font(.system(size: CGFloat(TypeScale.size(.body))))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 520, alignment: .leading)
            Spacer(minLength: unit * 2)
            // **THE PAGE, NOT A STATEMENT.** This typed `help` into the
            // script, which wrote a card of text into the figure's own
            // record — help is not something the figure did. Marc,
            // 2026-12-03: it opens a page instead.
            Button { requests.showingHelp = true } label: {
                Text("help")
                    .font(.system(size: CGFloat(TypeScale.size(.body)),
                                  design: .monospaced))
            }
            .buttonStyle(.plain)
            .foregroundStyle(swiftUIColour(theme.accent))
            .help("What you can say")
            // NO SWITCH HERE. `Shell` draws one at the top of the window
            // and it is visible on this screen too, 60 pt above and to the
            // right of this strip — two copies of one control, which is the
            // duplication §2 removes wherever it appears.
        }
        .padding(.horizontal, unit * 4)
        .padding(.bottom, unit * 3)
    }

    // MARK: - Door one: the PDB

    private var pdbBay: some View {
        Bay(theme: theme,
            kicker: "Experimental",
            title: "Protein Data Bank",
            blurb: "A deposited structure by its accession. Opens as a "
                 + "rainbow cartoon, N to C terminus.") {
            AccessionField(
                theme: theme, placeholder: samples.first ?? "1ubq",
                // **THE THIRTY THAT SHIP INSIDE THE APP.** Completing
                // against these and nothing else is the honest list: they
                // are the structures this door can open with the network
                // off, so a completion is a promise the app can keep. The
                // PDB's other ~200,000 entries are still typed in full and
                // still work; they simply cannot be guessed at from two
                // characters without a copy of the index.
                completions: samples,
                // **THE SENTENCES THAT MAKE THE BLURB TRUE.**
                //
                // A bare `load` draws what the file suggests, which is not
                // always a rainbow cartoon — so saying "opens as a rainbow
                // cartoon" and emitting one line would have been a promise
                // the next screen quietly broke. Three lines, in the script,
                // where the user can see exactly which of them did what.
                statements: { acc in
                    ["load \(acc)",
                     // **`with shadows`, BECAUSE THE LOADER'S OWN DEFAULT
                     // SAYS IT AND THIS LINE REPLACES THAT DEFAULT.**
                     //
                     // Tier C traces a figure whose script ASKS for
                     // shadows; `--open 1evs` gets `show the protein as
                     // cartoon with shadows` written for it and traces.
                     // These doors write their own three lines instead —
                     // deliberately, so the next screen can show which
                     // line did what — and the clause was dropped on the
                     // way, so everything opened from the splash was
                     // rastered and nothing said so. Measured on 1EVS:
                     // 0 of 60 frames traced without it, 60 of 60 with.
                     // Marc reported it as "rastered only and not
                     // ray-traced".
                     "show the protein as cartoon with shadows",
                     "colour the protein by rainbow"]
                },
                onStatement: onStatement)
            if !featured.isEmpty {
                FeaturedRow(theme: theme, items: featured) { acc in
                    onStatement("load \(acc)")
                    // The same lines the field above writes, shadows
                    // included: a built-in chip and a typed accession
                    // must open the same way or the bundled structures
                    // quietly look worse.
                    //
                    // **`everything`, NOT `the protein`.** These two read
                    // "the protein" until 2026-12-23, when the DNA button
                    // arrived and the canvas answered in as many words:
                    // *"`colour the protein by rainbow` changed nothing —
                    // `the protein` selects no atoms in 1BNA"*. The show
                    // line had been quietly surviving because the loader
                    // substitutes the nucleic acid for it; the colour line
                    // had not, and the first thing the DNA example did was
                    // print an error.
                    //
                    // `everything` resolves on all six: 566 atoms of
                    // 1BNA, 3,070 of 1ATP, 12,956 of 1IGT. A button on the
                    // first screen a new user sees must not be able to
                    // fail on the structure it is named for.
                    onStatement("show everything as cartoon with shadows")
                    onStatement("colour everything by rainbow")
                }
            }
        }
    }

    // MARK: - Door two: AlphaFold DB

    private var alphafoldBay: some View {
        Bay(theme: theme,
            kicker: "Predicted",
            title: "AlphaFold DB",
            blurb: "A predicted model by UniProt accession. Opens coloured "
                 + "by pLDDT, so you see which parts to believe.") {
            AccessionField(
                theme: theme, placeholder: "P69905",
                statements: { acc in
                    ["load \(acc)",
                     // See the PDB door: tracing is gated on the clause.
                     "show the protein as cartoon with shadows",
                     "colour the protein by pLDDT"]
                },
                onStatement: onStatement)
            // **THE LEGEND IS THE RAMP, NOT A PICTURE OF IT.**
            //
            // Read from `Ramps.pLDDT.bands`, which is what the viewer
            // actually draws with. A hand-written legend beside a ramp is
            // two statements of the same fact that drift apart, and the one
            // on the splash screen is the copy nobody re-checks.
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Ramps.pLDDT.bands.reversed(), id: \.label) { band in
                    HStack(spacing: unit) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(swiftUIColour(band.colour))
                            .frame(width: 10, height: 10)
                        Text(band.label)
                            .font(.system(
                                size: CGFloat(TypeScale.size(.caption))))
                            .foregroundStyle(
                                swiftUIColour(theme.secondaryText))
                    }
                }
            }
            .padding(.top, 2)
            Text("Fetched from alphafold.ebi.ac.uk the first time, then "
                 + "cached.")
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
        }
    }

    // MARK: - Door three: this Mac

    private var localBay: some View {
        Bay(theme: theme,
            kicker: "Yours",
            title: "A file on this Mac",
            blurb: "Your own model, map or saved session. Nothing leaves "
                 + "the machine.") {
            HStack(spacing: unit * 2) {
                Button { GAWPApp.presentOpenPanel() } label: {
                    Text("Browse…")
                        .font(.system(size: CGFloat(TypeScale.size(.body))))
                        .padding(.horizontal, unit * 2)
                        .padding(.vertical, unit)
                }
                .buttonStyle(.plain)
                .background(
                    RoundedRectangle(cornerRadius: unit * 1.5)
                        .fill(swiftUIColour(theme.chip)))
                .overlay(
                    RoundedRectangle(cornerRadius: unit * 1.5)
                        .strokeBorder(swiftUIColour(theme.border)))
                .foregroundStyle(swiftUIColour(theme.text))
                Text("⌘O")
                    .font(.system(size: CGFloat(TypeScale.size(.secondary)),
                                  design: .monospaced))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
            }
            Text("or drop a file anywhere in this window")
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
            // **TAKEN FROM THE READER, NOT TYPED.** The note this replaces
            // carried the same comment and the same reason: offering an
            // extension the app cannot read is a false claim made at the one
            // moment a user with nothing loaded is choosing what to drag in.
            // A dropped `.pdb` answers "could not be read".
            Text(StructureFile.readableExtensions
                    .map { "." + $0 }.joined(separator: " · "))
                .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              design: .monospaced))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
                .padding(.top, 2)
        }
    }

    // MARK: - Door four: a molecule you type

    /// **THE FOURTH DOOR.** Marc, 2026-12-09: *"on the splash screen add a
    /// third panel to the right of 'YOURS' named 'SMILES' for loading
    /// SMILES strings"*.
    ///
    /// The other three doors are places a structure comes FROM. This one
    /// is a structure that does not exist until it is typed — RDKit reads
    /// the string on this machine, lays it out and embeds it, and what
    /// lands on the canvas is a `Structure` like any other.
    ///
    /// **ONE SENTENCE, AND NO PROMISE ABOUT THE STYLE.** The PDB and
    /// AlphaFold doors emit three lines each, because their blurbs promise
    /// a rainbow cartoon and a pLDDT ramp and §1 says the script has to
    /// make that true. This blurb promises only the molecule, so the door
    /// writes only `load smiles ...` — a `show` line here would be a
    /// styling decision made on the user's behalf and written into their
    /// script before they had seen the molecule.
    /// The sentence a named example writes. One place, because two rows
    /// of chips now call it and a second copy is how they would come to
    /// disagree about which molecule a name means.
    private func load(_ name: String) {
        guard let found = SMILES.examples
                .first(where: { $0.name == name }) else { return }
        onStatement("load smiles \(found.smiles)")
    }

    private var smilesBay: some View {
        Bay(theme: theme,
            kicker: "SMILES",
            title: "A molecule you type",
            blurb: "A SMILES string, read on this Mac and embedded in "
                 + "three dimensions. Nothing is uploaded.") {
            AccessionField(
                theme: theme, placeholder: SMILES.examples[0].smiles,
                // The same molecules the chips below name. Typing `CN1`
                // finishes caffeine, which is the only way anyone was ever
                // going to get one of these strings right by hand.
                completions: SMILES.examples.map(\.smiles),
                statements: { ["load smiles \($0)"] },
                onStatement: onStatement)
            // **NAMED, NOT SPELLED OUT.** A row of chips reading
            // `CN1C=NC2=C1C(=O)N(C)C(=O)N2C` teaches nobody anything and
            // is unreadable at caption size; the name is what a reader
            // recognises, and the string it writes is in the script a
            // moment later where they can see it.
            //
            // **TWO ROWS OF TWO, because four does not fit.** A fourth bay
            // makes every bay a quarter of the window instead of a third,
            // and four names in a quarter wrapped INSIDE each chip: the
            // first screenshot of this door read "asp ir…", "ben ze…",
            // "gluc ose". Two rows is the only arrangement of four short
            // names that fits the narrower column without shrinking the
            // type below the caption size everything else here uses.
            ChipRow(theme: theme, label: "Try one",
                    chips: Array(SMILES.examples.prefix(2).map(\.name))) {
                load($0)
            }
            ChipRow(theme: theme, label: "or",
                    chips: Array(SMILES.examples.dropFirst(2).map(\.name))) {
                load($0)
            }
            Text("Read by RDKit, which is inside the app. A string it "
                 + "cannot read is refused in its own words, naming the "
                 + "character it stopped at.")
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
                .padding(.top, 2)
        }
    }

    // MARK: - The foot: sentences, then who made it

    /// **THE STARTER SENTENCES, which are an invitation and not a
    /// colophon.** They were inside `footer`, pinned to the bottom of the
    /// window with the links, four hundred points below the doors they
    /// follow from. They belong with the doors; the links do not.
    @ViewBuilder private var starters: some View {
        VStack(alignment: .leading, spacing: unit * 2) {
            if let demo = samples.first {
                Text("Or start with a sentence. These open the built-in "
                     + "\(demo.uppercased()) and run on it.")
                    .font(.system(size: CGFloat(TypeScale.size(.body))))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
                // **FOUR SENTENCES THAT PARSE.** Each was run through the
                // real grammar before it was put here; a splash screen that
                // teaches a sentence the app refuses is worse than one that
                // teaches nothing, and `SplashDoorsTests` parses all four on
                // every build so they cannot rot.
                Grid(alignment: .leading, horizontalSpacing: unit * 2,
                     verticalSpacing: unit) {
                    GridRow {
                        sentenceChip(Self.sentences[0], on: demo)
                        sentenceChip(Self.sentences[1], on: demo)
                    }
                    GridRow {
                        sentenceChip(Self.sentences[2], on: demo)
                        sentenceChip(Self.sentences[3], on: demo)
                    }
                }
            }
        }
        .padding(.horizontal, unit * 4)
    }

    // MARK: - The foot: who made it

    private var footer: some View {
        VStack(alignment: .leading, spacing: unit * 2) {
            HStack(spacing: unit * 2) {
                ForEach(Self.links, id: \.title) { link in
                    // **A `Link` IS APPKIT-BACKED TOO.** Six of them along
                    // the foot, and `ImageRenderer` painted six yellow
                    // no-entry bars where the titles should be — the last
                    // placeholders left in `docs/images/gawp-splash.png`
                    // after the canvas, the fields and the command bar.
                    // The stand-in is the same title in the same face and
                    // colour; only the click is missing, and a picture has
                    // no clicks.
                    Group {
                        if GAWPApp.isRenderingSnapshot {
                            Text(link.title)
                        } else {
                            Link(link.title,
                                 destination: URL(string: link.url)!)
                        }
                    }
                    .font(.system(
                        size: CGFloat(TypeScale.size(.secondary))))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
                }
                Spacer()
                // **READ, NOT TYPED.** "GAWP 1.41" in a string literal is
                // a version number in the one file nobody edits at release
                // time, and `scripts/version.sh` makes the build number the
                // minor version precisely so there is a single source for
                // it. This reads the bundle the user is running.
                Text("GAWP \(Self.version) · Marc C. Deller, D.Phil.")
                    .font(.system(size: CGFloat(TypeScale.size(.caption))))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
            }
        }
        .padding(.horizontal, unit * 4)
        .padding(.vertical, unit * 3)
    }

    private func sentenceChip(_ sentence: String,
                              on demo: String) -> some View {
        Chip(theme: theme, text: sentence, mono: true) {
            onStatement("load \(demo)")
            onStatement(sentence)
        }
    }

    /// The running bundle's short version, or nothing rather than a guess.
    static var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"]
            as? String) ?? ""
    }

    /// The four sentences offered at the foot, checked by the test suite.
    static let sentences = [
        "show the protein as cartoon",
        "colour the ligand by element",
        // **`water`, NOT `waters`, AND `pLDDT`, NOT `plddt`.**
        //
        // `SplashSentenceTests` canonicalises every string on this screen
        // and compares it with what is shown. Both of these failed it: a
        // chip reading `count the waters …` puts `count the water …` in the
        // script, and `plddt` becomes `pLDDT`. Each difference is tiny and
        // each is a lie told at first contact, on the one screen whose job
        // is to teach the language. The pLDDT one reads better canonical
        // anyway, which is the capitalisation AlphaFold itself uses.
        "count the water within 5 Å of the ligand",
        "mutate residue 45 of chain E to alanine",
    ]

    /// Marc's own four, per his instruction of 2026-11-27, and his address
    /// on his own ruling that it is public: *"Email is not private and is
    /// allowed"*.
    static let links: [(title: String, url: String)] = [
        ("gawp.mdeller.com", "https://gawp.mdeller.com"),
        ("mdeller.com", "https://mdeller.com"),
        ("marcdeller.com", "https://marcdeller.com"),
        ("structural-biology.com", "https://structural-biology.com"),
        ("github.com/bellcheddar/GAWP",
         "https://github.com/bellcheddar/GAWP"),
        ("marc@marcdeller.com", "mailto:marc@marcdeller.com"),
    ]
}

/// One of the three bays: a kicker, a title, a blurb of fixed height so the
/// three fields line up, and whatever the door needs underneath.
private struct Bay<Content: View>: View {
    let theme: Theme
    let kicker: String
    let title: String
    let blurb: String
    @ViewBuilder let content: Content

    private var unit: CGFloat { CGFloat(IconMetrics.gridUnit) }

    var body: some View {
        VStack(alignment: .leading, spacing: unit) {
            Text(kicker.uppercased())
                .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(swiftUIColour(theme.secondaryText))
            Text(title)
                .font(.system(size: CGFloat(TypeScale.size(.title)),
                              weight: .semibold))
                .foregroundStyle(swiftUIColour(theme.text))
            Text(blurb)
                .font(.system(size: CGFloat(TypeScale.size(.body))))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
                .fixedSize(horizontal: false, vertical: true)
                // THE SAME HEIGHT IN ALL THREE, so the fields align across
                // the bays. Without it the shortest blurb pulls its field up
                // and the row reads as three unrelated panels.
                //
                // `minHeight`, NOT `height`: a fixed 40 pt fitted two lines
                // and the bays are a third of the canvas, so the AlphaFold
                // blurb wrapped to three and lost the word "believe" — the
                // one word in it that carries the meaning. Alignment is
                // worth a lot and not worth a truncated sentence.
                .frame(minHeight: unit * 7, alignment: .top)
            content
            // NO `Spacer` HERE. It pushed the bay's content to the top,
            // which only mattered while the band was stretched to fill the
            // window — and a `Spacer` inside a `VStack` makes that stack
            // greedy, so it was also the reason the band WAS stretched
            // after the outer `maxHeight: .infinity` came off. The bay
            // hugs its content and the band hugs the bays.
        }
        .padding(.horizontal, unit * 3)
        .padding(.vertical, unit * 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// An accession field that writes sentences.
///
/// `onSubmit` rather than a button: the field is the only thing in the bay
/// that takes typing, so ↵ is unambiguous, and a user who types an accession
/// has already told you what they want.
private struct AccessionField: View {
    let theme: Theme
    let placeholder: String
    /// **WHAT TAB WILL FINISH FOR YOU.** Marc, 2026-12-10: *"make the
    /// prefilled examples on the splash screen command boxes tab and
    /// autocomplete on typing"*.
    ///
    /// The placeholder is always the first candidate, which is what makes
    /// the empty field useful: Tab on an untouched box fills in the
    /// example it is already showing, so the first thing a new user can do
    /// on this screen is press one key and get a structure. After that the
    /// door's own examples complete what is being typed.
    ///
    /// Empty by default, so a door that has no list of its own still gets
    /// the placeholder behaviour and nothing else.
    var completions: [String] = []
    let statements: (String) -> [String]
    let onStatement: (String) -> Void

    @State private var text = ""
    private var unit: CGFloat { CGFloat(IconMetrics.gridUnit) }

    /// The font BOTH the field and the ghost are set in.
    ///
    /// **MONOSPACED IS WHY THE GHOST CAN BE A SEPARATE VIEW AT ALL.** The
    /// completion is drawn behind the field as a clear copy of what has
    /// been typed followed by the remainder in grey; that only lines up if
    /// every character advances by the same width in both views, which is
    /// true here and would not be in a proportional face. If this font ever
    /// stops being monospaced the ghost drifts a few pixels per character
    /// and must be rebuilt around the text view's own cursor position.
    private var face: Font {
        .system(size: CGFloat(TypeScale.size(.title)), design: .monospaced)
    }

    /// The whole candidate, when one extends what has been typed.
    ///
    /// Case-insensitive on the way in and canonical on the way out: typing
    /// `1u` offers `1ubq` as the door spells it, not as the user typed it,
    /// because that string is about to become a `load` line in the script.
    private var suggestion: String? {
        Completion.suggest(typed: text, among: [placeholder] + completions)
    }

    var body: some View {
        HStack(spacing: unit) {
            ZStack(alignment: .leading) {
                // **NOT DRAWN ON AN EMPTY FIELD**, where SwiftUI is already
                // drawing the placeholder and a ghost would be the same
                // word twice, one over the other.
                if !text.isEmpty, let s = suggestion {
                    HStack(spacing: 0) {
                        Text(text).foregroundStyle(.clear)
                        Text(s.dropFirst(text.count))
                            .foregroundStyle(
                                swiftUIColour(theme.secondaryText))
                    }
                    .font(face)
                    .allowsHitTesting(false)
                }
                // **A TEXT STAND-IN OFFSCREEN, as the command bar does.**
                //
                // `ImageRenderer` cannot draw an AppKit-backed control and
                // paints a yellow no-entry sign over it instead, so every
                // door in `docs/images/gawp-splash.png` was a warning
                // triangle rather than a field. The stand-in draws the
                // SAME placeholder text in the SAME font at the same
                // place: it depicts the field, it does not invent one.
                // The live path is untouched below.
                if GAWPApp.isRenderingSnapshot {
                    Text(text.isEmpty ? placeholder : text)
                        .font(face)
                        .foregroundStyle(swiftUIColour(
                            text.isEmpty ? theme.secondaryText
                                         : theme.text))
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(face)
                .foregroundStyle(swiftUIColour(theme.text))
                // **TAB FINISHES THE WORD, OR MOVES THE FOCUS.** Returning
                // `.ignored` when there is nothing to finish is the whole
                // of the keyboard-navigation contract: a field that always
                // swallowed Tab would trap focus in the first door with no
                // way out but the mouse.
                .onKeyPress(.tab) {
                    guard let s = suggestion, s != text else { return .ignored }
                    text = s
                    return .handled
                }
                .onSubmit(go)
                }
            }
            Button(action: go) {
                Text("↵")
                    .font(.system(size: CGFloat(TypeScale.size(.body))))
            }
            .buttonStyle(.plain)
            .foregroundStyle(swiftUIColour(
                text.isEmpty ? theme.secondaryText : theme.accent))
            .disabled(text.isEmpty)
        }
        .padding(.horizontal, unit * 2)
        .frame(height: unit * 6)
        .background(RoundedRectangle(cornerRadius: unit * 1.5)
            .fill(swiftUIColour(theme.chromeGround)))
        .overlay(RoundedRectangle(cornerRadius: unit * 1.5)
            .strokeBorder(swiftUIColour(theme.border)))
    }

    private func go() {
        let acc = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !acc.isEmpty else { return }
        for line in statements(acc) { onStatement(line) }
        text = ""
    }
}

/// A labelled row of example chips.
/// **THE SIX BUILT-IN EXAMPLES, EACH SAYING WHAT IT IS.**
///
/// Marc, 2026-12-23: *"We will have 6 built-in buttons: 1atp (Kinase),
/// 1bl8 (Channel), 1bna (DNA), 1lgt (Antibody), 6xox (GPCR), and 7rpz
/// (KRAS), with the labels below the buttons."*
///
/// `1lgt` is read as `1IGT`: there is no PDB entry 1LGT, and the sentence
/// that asked for the antibody three lines earlier says *"Add 1IGT as a
/// built-in antibody example"*. A capital I and a lowercase l are the same
/// glyph in most sans faces, which is how it got typed twice.
///
/// **BOTH OF THOSE TWO WERE REPLACED ON 2026-12-29, because neither
/// could show its own electron density and one was not what it claimed
/// to be.**
///
/// Marc asked whether the missing maps could be precomputed. They could
/// not. PDBe serves no map for either, and the reason differs: 1IGT has
/// NO DEPOSITED STRUCTURE FACTORS AT ALL — `1igt-sf.cif` is a 404 where
/// `7rpz-sf.cif` is a 200, so the spelling is not the problem and there
/// is no experimental data to transform. The only map derivable from
/// coordinates alone is an Fcalc map, which is the model rather than
/// evidence for it: contour it and every atom sits in perfect density.
/// 6XOX is cryo-EM, so its density is EMD-22283 — a 240³ volume, 55.3 MB
/// at float32, more than the whole application.
///
/// 6XOX was also never a GPCR on its own. It is a GLP-1R–Gs complex
/// carrying scFv16 and Nb35, which is why `LoadOrientation.fvAxis` needs
/// a guard against standing a receptor up on its Fab, and why it sat
/// **208.9 Å** from the origin and broke the pan slider.
///
/// Marc, 2026-12-29: *"suggest a gold standard antibody structure for
/// which a map exists and a GPCR with drug bound that is GPCR only?"*
/// and then *"yes, swap the built-ins"*.
///
/// | | | map | why |
/// |---|---|---|---|
/// | `5dk3` | pembrolizumab, full-length IgG4 | 5.8 MB | intact Y, and a drug people have heard of |
/// | `4amj` | β1-adrenoceptor + carvedilol | 1.7 MB | 315 aa — the receptor ALONE |
///
/// **`4amj` is the GPCR that is only a GPCR.** Every other candidate with
/// a deposited map carries a fusion partner spliced into the chain, which
/// is visible in the residue count rather than the entity name: 2RH1 and
/// 5X7D are 500 aa (T4 lysozyme), 4EIY 447 and 6CM4 430 (BRIL). The
/// thermostabilised β1AR series carries nothing, and 4AMJ has carvedilol
/// — a marketed beta-blocker — in the pocket. It is turkey β1AR with
/// stabilising mutations and no ICL3, which is the price of the series.
///
/// An accession is not a description. `1atp` means kinase to the person who
/// chose it and nothing at all to a new user, which is the one this screen
/// is for — so the word under the button is what makes the row a menu
/// rather than a list of four-character codes.
private struct FeaturedRow: View {
    let theme: Theme
    let items: [(accession: String, label: String)]
    let action: (String) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: CGFloat(IconMetrics.gridUnit)) {
            ForEach(Array(items.enumerated()), id: \.element.accession) { i, it in
                VStack(spacing: 3) {
                    Chip(theme: theme, text: it.accession, mono: true) {
                        action(it.accession)
                    }
                    // **UNDER THE BUTTON, NOT INSIDE IT.** Marc asked for
                    // the labels below, and that is also the only place
                    // they fit: "Antibody" is twice the width of `5dk3`,
                    // so a chip sized to hold both would make a row of six
                    // that no longer fits the bay.
                    Text(it.label)
                        .font(.system(size: CGFloat(TypeScale.size(.caption))))
                        .foregroundStyle(swiftUIColour(theme.secondaryText))
                }
                // **THE FIRST ONE TELLS THE HARNESS WHERE IT IS**, the same
                // idiom `ChipRow` uses and for the same reason: a check that
                // clicks a computed guess measures the guess.
                // **AND IT GOES BACK TO `.zero` WHEN THE SPLASH GOES.**
                //
                // `theWindowComesBackWithItsSession` documents this
                // static as "`.zero` unless the splash is on screen,
                // which is what 'overlaid' means in a number" — and
                // nothing enforced it. The chip was set while the splash
                // was briefly up at launch, the script loaded a
                // structure, the doors went away, and the value stayed.
                // The check then read a number from a view that no
                // longer existed and reported Marc's "splash screen is
                // overlaid" over a window that was perfectly fine.
                //
                // A probe that only ever counts up cannot answer a
                // question about NOW.
                .background(i == 0 ? AnyView(GeometryReader { geo in
                    Color.clear
                        .onAppear {
                            InteractionTest.splashFirstChip =
                                geo.frame(in: .global)
                        }
                        .onChange(of: geo.frame(in: .global)) { _, f in
                            InteractionTest.splashFirstChip = f
                        }
                        .onDisappear {
                            InteractionTest.splashFirstChip = .zero
                        }
                }) : AnyView(EmptyView()))
            }
        }
    }
}

private struct ChipRow: View {
    let theme: Theme
    let label: String
    let chips: [String]
    let action: (String) -> Void

    var body: some View {
        HStack(spacing: CGFloat(IconMetrics.gridUnit)) {
            Text(label)
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
            ForEach(Array(chips.enumerated()), id: \.element) { i, chip in
                Chip(theme: theme, text: chip, mono: true) { action(chip) }
                    // **THE FIRST ONE TELLS THE HARNESS WHERE IT IS.**
                    //
                    // The same idiom the command bar's two fields use
                    // (`InteractionTest.findField`): a view reports its own
                    // drawn frame, and the check clicks that point with a
                    // real posted event. Without it the check would click a
                    // computed guess, which measures the guess.

            }
        }
    }
}

/// A pill that runs something when clicked.
private struct Chip: View {
    let theme: Theme
    let text: String
    let mono: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              design: mono ? .monospaced : .default))
                .padding(.horizontal, CGFloat(IconMetrics.gridUnit))
                .padding(.vertical, 3)
        }
        .buttonStyle(.plain)
        .foregroundStyle(swiftUIColour(theme.text))
        .background(Capsule().fill(swiftUIColour(theme.chip)))
        .overlay(Capsule().strokeBorder(swiftUIColour(theme.border)))
    }
}

/// **THE DARK/LIGHT SWITCH.**
///
/// Marc asked for it at the top, and it is in two places for one reason: a
/// switch that lives only on the splash can be reached only while there is
/// nothing to look at, which is the one moment the palette does not matter.
/// So the splash carries it in its top strip, and `Shell` carries the same
/// view at the top of the window for every other moment.
///
/// TWO STATES, not three. `Theme.Appearance?` has a third — `nil`, follow
/// macOS — and it stays in the Appearance menu, where someone who wants it
/// will look. A three-way control called a dark/light switch is a menu
/// wearing a switch's clothes.
struct AppearanceSwitch: View {
    let theme: Theme
    @ObservedObject private var requests = FileRequests.shared

    private var unit: CGFloat { CGFloat(IconMetrics.gridUnit) }
    /// What is drawn right now, so the control reads correctly under `nil`
    /// (following macOS) as well as under an explicit choice.
    private var showing: Theme.Appearance { theme.appearance }

    var body: some View {
        HStack(spacing: 0) {
            half(.light, symbol: "sun.max")
            half(.dark, symbol: "moon")
        }
        .background(Capsule().fill(swiftUIColour(theme.chromeGround)))
        .overlay(Capsule().strokeBorder(swiftUIColour(theme.border)))
        .help(showing == .dark ? "Dark. Click the sun for light."
                               : "Light. Click the moon for dark.")
    }

    private func half(_ which: Theme.Appearance,
                      symbol: String) -> some View {
        let on = showing == which
        return Button { requests.appearance = which } label: {
            Image(systemName: symbol)
                // FROM THE SCALE. §7.3 names "11px system font" as the tell
                // of a generic app, and `AppSurfaceTests` greps the whole
                // target for the literal — which is how this was caught.
                .font(.system(size: CGFloat(TypeScale.size(.secondary)),
                              weight: .medium))
                .frame(width: unit * 3.5, height: unit * 3)
        }
        .buttonStyle(.plain)
        .foregroundStyle(swiftUIColour(on ? theme.text
                                          : theme.secondaryText))
        .background(on ? AnyView(Capsule()
            .fill(swiftUIColour(theme.chip))) : AnyView(EmptyView()))
        .accessibilityLabel(which == .dark ? "Dark appearance"
                                           : "Light appearance")
    }
}
