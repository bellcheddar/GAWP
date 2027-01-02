// MenuCatalogue.swift — what the menu bar can say, as data.
//
// **MARC: "where are the menus at the top?"**
//
// GAWP had four: Open Structure, Export Figure, and two appearance groups.
// On macOS the menu bar is the complete index of what a program can do, the
// home of every shortcut, and what Help > Search indexes. With four items a
// user cannot find out what GAWP does — and GAWP can do twenty verbs' worth.
//
// **EVERY ITEM EMITS A SENTENCE.** §1: the click is a way of TYPING. A menu
// item writes the line the user could have written, it goes through the same
// `submit` the command bar uses, and it appears in the margin like any other
// statement. That is what stops the menu bar becoming a second, hidden way
// to change the scene — the defect this project keeps finding.
//
// **IT LIVES IN THE LIBRARY SO IT CAN BE TESTED.** `MenuCatalogueTests` runs
// every sentence below through `Canon.parse`. A menu item naming a sentence
// the grammar cannot read is a dead item, and that is exactly the kind of
// thing nobody notices until a user clicks it.
//
// Shortcuts are stored as a character and a modifier set of our own rather
// than SwiftUI's `KeyEquivalent`, so this file has no UI dependency and the
// app maps them at the one place it builds the menus.
import Foundation

public struct MenuCommand: Sendable, Hashable {
    public let title: String
    /// The grammar sentence this item submits. Never nil: an item that
    /// cannot say what it does in the language does not belong in the menu.
    public let sentence: String
    public let key: Character?
    public let shift: Bool
    public let option: Bool

    public init(_ title: String, _ sentence: String,
                key: Character? = nil, shift: Bool = false,
                option: Bool = false) {
        self.title = title
        self.sentence = sentence
        self.key = key
        self.shift = shift
        self.option = option
    }
}

/// **A MENU IS A TREE NOW, AND IT CAN SAY MORE THAN ONE LINE.**
///
/// Marc, 2026-12-13, choosing proposal 1 plus the two mechanisms from
/// proposal 5: *"better-organized sub-menus/groups, exposing more items
/// and functions … for an expert crystallographer who wants to do more
/// domain-specific, advanced actions."*
///
/// Proposal 1's rule is that **the menu's name is the first word of the
/// line it writes**. That only works if a menu can nest, because a flat
/// list of every noun under every verb is forty items deep. So the
/// catalogue stops being `[MenuCommand]` and becomes a tree.
///
/// Two of the cases are proposal 5's mechanisms, and both exist because
/// a single sentence is the wrong unit for some jobs:
///
///   - `.recipe` writes SEVERAL lines. Nobody wants hydrogen bonds on
///     their own; they want the binding-site figure, which is five
///     statements. Each one still goes through `submit` and still shows
///     in the margin, so a recipe is a macro only in the sense that a
///     person typing fast is.
///   - `.fillIn` writes a line with a BLANK and leaves the cursor in it.
///     `select residues with B-factor above ____` cannot be a menu item,
///     because the number is the whole question; as a template it
///     teaches the sentence shape and asks for the one word it needs.
///     This is the menu bar's answer to a command language: not a
///     dialogue box, but a half-written line.
///
/// `MenuCatalogueTests` walks the tree rather than an array, so an item
/// buried three submenus deep is checked exactly like a top-level one.
public indirect enum MenuEntry: Sendable, Hashable {
    case command(MenuCommand)
    case submenu(String, [MenuEntry])
    /// Several statements, submitted in order, as if typed.
    case recipe(String, [String])
    /// A template with `____` where the user's own word goes.
    case fillIn(String, String)

    /// Every command in this entry and below it, for the tests and for
    /// Help, which must teach what the menus can say.
    public var commands: [MenuCommand] {
        switch self {
        case let .command(c): return [c]
        case let .submenu(_, kids): return kids.flatMap(\.commands)
        case let .recipe(title, lines):
            // A recipe's lines are sentences and are checked as such.
            return lines.enumerated().map {
                MenuCommand("\(title) (\($0.offset + 1))", $0.element)
            }
        case .fillIn:
            // A template is NOT a sentence — it has a blank in it — so it
            // is deliberately not offered for parsing. `fillInTemplates`
            // checks those a different way.
            return []
        }
    }

    public var templates: [String] {
        switch self {
        case let .fillIn(_, t): return [t]
        case let .submenu(_, kids): return kids.flatMap(\.templates)
        default: return []
        }
    }
}

public enum MenuCatalogue {

    /// **VIEW.** Camera only — the appearance and colour-vision groups are
    /// chrome and write nothing, so they stay where they are.
    /// The camera, as a tree, so the View menu draws it the way every
    /// other menu draws its items. Same two commands as `view`.
    public static var viewTree: [MenuEntry] {
        view.map { .command($0) }
    }

    public static let view: [MenuCommand] = [
        MenuCommand("Look at Everything", "look at atoms", key: "0"),
        MenuCommand("Look at the Ligand", "look at the ligand",
                    key: "0", shift: true),
        // **⌘J, THE THIRD BULLET OF THE SMALLEST THING WORTH SHIPPING.**
        //
        // Marc chose concept D on 2026-12-17, whose keyboard column gives
        // ⌘J to the centre of rotation on every device, and the decision
        // sheet's own order put this third: *"⌘J in the View menu as 'Look
        // at Selection'"*.
        //
        // **IT IS A RE-FRAME, NOT A PIVOT MOVE, and the title says so.**
        // Concept D's row is headed "Centre of rotation", and `look at` does
        // more than that: it frames. Calling the item "Centre on Selection"
        // would promise a pivot that moves while the view stays put, which
        // is a gesture GAWP does not have — the pivot rows are still
        // `.planned` in `NavigationBindings`. So the item says what the
        // sentence does.
        //
        // `the selection` is a pronoun the resolver binds, so this writes
        // nothing new into the grammar — `look at the selection`
        // canonicalises unchanged, which `MenuCatalogueTests` checks for
        // every item here by parsing it.
        MenuCommand("Look at Selection", "look at the selection", key: "j"),
    ]

    /// **THE STYLES AND RAMPS, IN ONE PLACE.**
    ///
    /// The viewport's context menu typed its own list of six styles, and
    /// the selection popover was about to type a second. Two copies of a
    /// list drift, and the way this project has advertised things it
    /// cannot do, more than once, is a hand-typed list that outlived the
    /// feature it named.
    ///
    /// `MenuCatalogueTests` already runs every sentence in this file
    /// through `Canon.parse`, so a style named here that the grammar
    /// cannot read fails the build rather than reaching a user as a dead
    /// menu item — which is how "Vermillion" was caught before it shipped.
    /// **DERIVED FROM `Style`, NOT TYPED OUT.** This was six strings
    /// against the grammar's fourteen styles, so `worm`, `tube`,
    /// `trace`, `dots`, `mesh` and `ball and stick` were sentences the
    /// app accepted and no menu offered — and the gap was invisible,
    /// because a hand-typed list cannot be wrong about itself.
    ///
    /// `isRenderable` is the honest filter: `volume` and `slice` are
    /// v1.1 and would be menu items that answer "NOT DRAWN in v1".
    /// Order is curated, because declaration order puts `lines` first
    /// and `cartoon` sixth, which is backwards for a menu — but any
    /// style missing from `styleOrder` is APPENDED rather than dropped,
    /// so adding a case to `Style` adds a menu item instead of silently
    /// omitting one.
    public static var styles: [String] {
        renderableStyles.map(\.rawValue)
    }

    static let styleOrder: [Style] = [
        .cartoon, .ribbon, .sticks, .spheres, .surface, .lines,
        .ballAndStick, .tube, .worm, .trace, .dots, .mesh,
    ]

    static var renderableStyles: [Style] {
        styleOrder.filter(\.isRenderable)
            + Style.allCases.filter {
                $0.isRenderable && !styleOrder.contains($0)
            }
    }

    /// The six that had keyboard shortcuts before the tree, kept on the
    /// same keys so a figure-maker's fingers still work.
    static let styleKeys: [Style: Character] = [
        .cartoon: "1", .ribbon: "2", .sticks: "3",
        .spheres: "4", .surface: "5", .lines: "6",
    ]

    /// Title Case, with the small words left alone: `ball and stick`
    /// reads "Ball and Stick" in a menu and "Ball And Stick" nowhere.
    static func menuTitle(_ raw: String) -> String {
        let small: Set<String> = ["and", "or", "of", "as"]
        return raw.split(separator: " ").enumerated().map { i, w in
            let word = String(w)
            if i > 0, small.contains(word) { return word }
            return word.prefix(1).uppercased() + word.dropFirst()
        }.joined(separator: " ")
    }

    /// Every renderable style as `show NOUN as STYLE`.
    ///
    /// **`withKeys` IS NOT AN OPTION, IT IS A CONSTRAINT.** Deriving the
    /// submenu for both polymers immediately claimed ⌥⌘1–6 twice, which
    /// is the ⌘0 defect from this morning reintroduced by the fix for a
    /// different one — and `--dumpmenus` showed it in the first dump.
    /// `shortcutsAreUnique` would have failed the build anyway; the
    /// parameter is here so the answer is stated rather than discovered
    /// again.
    ///
    /// The protein submenu keeps them because its sentences have the
    /// polymer substituted at submit time, so ⌥⌘1 on a DNA duplex
    /// already writes `show the nucleic acid as cartoon`.
    static func styleEntries(_ noun: String,
                             withKeys: Bool = false) -> [MenuEntry] {
        renderableStyles.map { st in
            let k = withKeys ? styleKeys[st] : nil
            return .command(MenuCommand(
                menuTitle(st.rawValue),
                "show \(noun) as \(st.rawValue)",
                key: k, option: k != nil))
        }
    }

    /// Property ramps, as `colour NOUN by PROPERTY` takes them.
    ///
    /// **`by domain` JOINED THEM ON 2026-12-12.** The Domains button and
    /// `colour the protein by domain` shipped that morning and no menu
    /// named it, so the one colouring that needs a database behind it was
    /// the one a user had to know to type.
    public static let ramps = ["by chain", "by B-factor", "by rainbow",
                               "by element", "by secondary structure",
                               "by domain"]

    /// **THE SENTENCES HELP CAN SHOW FOR A VERB NO MENU ITEM NAMES.**
    ///
    /// `help mutate` answered *"`mutate` is one of GAWP's verbs, and no
    /// example sentence here uses it yet"*, which `V1_3.md` §3 recorded as
    /// a gap. Measuring it on 2026-11-28 found it was not one verb but
    /// **nineteen of the twenty-six**: the menus cover `show`, `hide`,
    /// `colour`, `select`, `look at`, `measure` and `count`, so for every
    /// other verb the one feature a new user reaches for had nothing to
    /// show them.
    ///
    /// The reason is in the gap's own wording — *"a menu item cannot name a
    /// residue number"* — and it is true of a MENU ITEM, not of an EXAMPLE.
    /// So these are examples: no title, no key, not in `all`, and never
    /// offered as a menu command.
    ///
    /// **EVERY ONE IS A SENTENCE FROM THE REPOSITORY**, not written here
    /// from memory: each comes from a committed fixture script or from a
    /// `GAWPCorpus` template pattern with its slots filled from the pools.
    /// `MenuCatalogueTests` runs them through `Canon.parse` like every
    /// other sentence in this file, so one the grammar cannot read fails
    /// the build rather than teaching a user a sentence that does not work
    /// — which is the whole reason help is generated and not written.
    public static let examples = [
        // Files and names
        "load 1ubq",
        "load 1abc as wild type",
        "save the session as yesterday",
        "save the view as closed",
        "export the figure as png",
        "export at 300 dpi",
        // The camera, which a drag also writes
        "turn the view 90 degrees about y",
        "pan the view to 1 2 3",
        "zoom the view to 40 Å",
        // **THE DEPTH SLAB, 2026-12-17** — the clipping Marc asked for, and
        // ⌥-scroll writes it. Here rather than as a View-menu command
        // because a menu item would have to name one thickness, and 12 Å is
        // a sensible slab through a pocket and a useless one through a
        // ribosome: the gesture is the right way in, and this is how `help
        // clip` has a sentence to show.
        "clip the view to 12 Å",
        "spin about y for 10 seconds",
        // Naming and re-resolving a selection (§1.4, §6)
        "call that the open state",
        "re-resolve the open state",
        "annotate the ligand as the site",
        "label the ligand with their names",
        // More than one structure (§9)
        "align the mutant to wild type by their CA atoms",
        "unalign the mutant",
        "compare the mutant to wild type by RMSD",
        // Objects (GRAMMAR.md §7.6), 2027-01-01: a structure's chains
        // apart, on a grid, and together again.
        "split atoms by chain",
        "tile",
        "combine",
        // Maps (§4)
        "sharpen the map by 20",
        "slice the map through the ligand",
        // Computing, and the one verb that changes coordinates
        "compute the average structure over the open frames",
        "mutate residue 45 of chain A to alanine",
        // And the two that change what it is called
        "rename chain I to chain P",
        "renumber chain I from 1",
        // A style sheet
        // **`paper` IS NOT ONE OF THE STYLE SHEETS.** It parses, which
        // is all `MenuCatalogueTests` checks, and running it answers
        // "NOT FOUND — no style sheet called 'paper' in styles/ or the
        // bundle". The five that exist are Cut, Elora, Ink, Press and
        // Wash. Help's examples are where a beginner looks for a
        // sentence that works, so one that does not is worse here than
        // anywhere else in the app.
        "use the press style",
    ]

    /// Every command the menus can write, for the tests that parse them
    /// all and for Help, which teaches from exactly this list.
    ///
    /// **ONE LIST, BECAUSE IT USED TO BE FOUR.** `all`,
    /// `Help.everySentence`, `Help.examples` and `HelpContent.catalogue`
    /// each spelled out the same five arrays by hand. Adding an array
    /// meant touching four places, and the failure mode was silent in
    /// the worst direction: a menu item that worked, was tested, and
    /// was never taught — or taught and never tested. The sixty-odd
    /// sentences the trees added landed in the menu bar and in none of
    /// Help, which is how this was noticed.
    public static var all: [MenuCommand] {
        groups.flatMap { $0 }
    }

    /// The commands grouped as the menu bar groups them, in menu-bar
    /// order. The single source the three Help entry points read.
    public static var groups: [[MenuCommand]] {
        // **RECIPES LAST, because the first sentence per verb becomes the
        // PUBLIC example.** `HelpContent.grammar()` takes the first
        // sentence it sees for each verb, and `make-site.py` prints that
        // table on gawp.mdeller.com. With recipes ahead of `view`, the
        // marketing page's example of `look at` became
        // `look at residues within 5 Å of the ligand` — a true sentence,
        // chosen for a workflow rather than to be read first by someone
        // who has never seen the language. A curated menu item should
        // win over a line that happens to sit inside a recipe.
        let (recipes, menus) = trees.map { $0 }
            .reduce(into: ([[MenuCommand]](), [[MenuCommand]]())) { acc, t in
                let cmds = t.entries.flatMap(\.commands)
                if t.name == "Recipes" { acc.0.append(cmds) }
                else { acc.1.append(cmds) }
            }
        return menus + [view] + recipes
    }

    // MARK: - Proposal 1: one menu per verb, nouns in submenus

    /// **THE TREES, which are what the menu bar actually draws.**
    ///
    /// Marc chose proposal 1 — *"the menu's name is always the first
    /// word of the line it writes"* — plus the two mechanisms from
    /// proposal 5. The flat arrays above remain the catalogue of
    /// sentences, and `MenuCatalogueTests` still parses every one; these
    /// say how they are grouped, and add the items proposal 1 names that
    /// the grammar already understands.
    ///
    /// **EVERY SENTENCE HERE WAS RUN, NOT JUST PARSED.** `use the paper
    /// style` sat in Help's examples for months because it parses, and
    /// answers NOT FOUND when you run it. Of the colourings proposal 1
    /// lists, hydrophobicity and charge draw; conservation,
    /// electrostatics and local resolution refuse for want of data a
    /// coordinate file does not carry; depth is not a colouring GAWP
    /// knows. Only the two that draw are here. The ones marked ◆ in the
    /// brainstorm — contour up and down, unit cell, assembly, the drawn
    /// interaction decorations — need grammar or engine work and are
    /// deliberately absent rather than present and dead.
    public static let selectTree: [MenuEntry] = [
        // **NO ⌘A, BECAUSE IT NEVER HAD ONE.** The catalogue declared
        // `key: "a"` and `--dumpmenus` shows the item AppKit actually
        // built with no key equivalent at all: the Edit menu's own
        // Select All holds ⌘A, and SwiftUI drops the loser silently.
        // Declaring a shortcut that does not exist is worse than
        // declaring none — the menu prints it beside the item and the
        // key does nothing.
        //
        // Edit keeps it, and should: the command bar is a text field,
        // where ⌘A has to mean select-the-text. Select None keeps ⇧⌘A,
        // which the dump confirms survives.
        .command(MenuCommand("Select All", "select atoms")),
        .command(MenuCommand("Select None", "select nothing",
                             key: "a", shift: true)),
        .submenu("Polymer", [
            .command(MenuCommand("Protein", "select the protein")),
            .command(MenuCommand("Nucleic Acid", "select the nucleic acid")),
            .command(MenuCommand("Backbone", "select the backbone")),
            .command(MenuCommand("Sidechains", "select the sidechains")),
        ]),
        .submenu("Secondary Structure", [
            .command(MenuCommand("Helices", "select the helices")),
            .command(MenuCommand("Sheets", "select the sheets")),
            .command(MenuCommand("Loops", "select the loops")),
        ]),
        .submenu("Hetero", [
            // Singular and plural are DIFFERENT SELECTIONS — one bound
            // ligand, or every heteroatom group in the entry — and the
            // grammar has always taken both. A tree that offered only
            // the plural would quietly drop the one a binding-site
            // figure actually wants.
            .command(MenuCommand("Ligand", "select the ligand")),
            .command(MenuCommand("All Ligands", "select the ligands")),
            .command(MenuCommand("Water", "select the water")),
            .command(MenuCommand("Metals", "select the metals")),
            .command(MenuCommand("Hydrogens", "select hydrogens")),
        ]),
        .submenu("Chemistry", [
            .command(MenuCommand("Charged", "select the charged residues")),
            .command(MenuCommand("Acidic", "select the acidic residues")),
            .command(MenuCommand("Basic", "select the basic residues")),
            .command(MenuCommand("Polar", "select the polar residues")),
            .command(MenuCommand("Hydrophobic",
                                 "select the hydrophobic residues")),
            .command(MenuCommand("Aromatic", "select the aromatic residues")),
            .command(MenuCommand("Disulphides", "select the disulphides")),
        ]),
        .submenu("Environment", [
            .command(MenuCommand("Buried", "select the buried residues")),
            .command(MenuCommand("Exposed", "select the exposed residues")),
            .command(MenuCommand("Residues within 4 Å of the Ligand",
                                 "select residues within 4 Å of the ligand")),
            .command(MenuCommand("Water within 3.5 Å of the Ligand",
                                 "select the water within 3.5 Å of the ligand")),
        ]),
        .fillIn("Residues with B-factor above…",
                "select residues with B-factor above ____"),
    ]

    public static var showTree: [MenuEntry] { [
        // **THE NOUN IS IN THE SUBMENU'S NAME, NOT MISSING.** These
        // items read "Cartoon", and a bare style name is the far-right
        // "Show as" dropdown's old problem — a verb with an invisible
        // noun. Under a submenu called "Protein as" the noun is in the
        // path the user walked to reach it, which is proposal 1's
        // answer to exactly this: one menu per verb, nouns in submenus.
        .submenu("Protein as", styleEntries("the protein", withKeys: true)),
        // **THE SAME TWELVE, NOT A HAND-PICKED ONE.** A DNA duplex takes
        // every style a protein does, and offering only `cartoon` was
        // the load defaults' old assumption in a new place — the one
        // that said `the protein` to a duplex on 2026-12-13.
        .submenu("Nucleic Acid as", styleEntries("the nucleic acid")),
        // **THE MENU BAR IS THE OTHER ROUTE, AND IT CARRIED NO
        // DECORATION AT ALL.** `INTERFACE.md` §2: "the menu bar carries
        // both, so **⌘K is never the only route** to a feature. The rule
        // is unchanged and it is the rule that matters." Not one
        // decoration was in any menu — not `with shadows`, not `with
        // carbons`, not `with outlines` — and neither were the five
        // lighting presets. Every one could be typed and none found.
        //
        // **Under `Show`, because the sentence is a `show`.** One menu
        // per verb, nouns in submenus, which is the rule the two
        // submenus above already follow.
        //
        // The sentences carry NO STYLE, which `show the protein with rim
        // lighting` allows: the item decorates whatever the figure is
        // already drawn as, rather than overwriting the author's cartoon
        // or surface in order to say something about its light.
        .submenu("Lighting", [
            MenuEntry.command(MenuCommand(
                "Three Point", "show the protein with three point lighting")),
            .command(MenuCommand(
                "Rim", "show the protein with rim lighting")),
            .command(MenuCommand(
                "Dramatic", "show the protein with dramatic lighting")),
            .command(MenuCommand(
                "Flat", "show the protein with flat lighting")),
            .command(MenuCommand(
                "Ambient Occlusion",
                "show the protein with ambient occlusion")),
        ]),
        .submenu("Decoration", [
            MenuEntry.command(MenuCommand(
                "Shadows", "show the protein with shadows")),
            .command(MenuCommand(
                "No Shadows", "show the protein without shadows")),
            .command(MenuCommand(
                "Outlines", "show the protein with outlines")),
            .command(MenuCommand(
                "Hatching", "show the protein with hatching")),
            .command(MenuCommand(
                "Halftone", "show the protein with halftone")),
            .command(MenuCommand(
                "Wash", "show the protein with a wash")),
            .command(MenuCommand(
                "Flat Colour", "show the protein with flat colour")),
            .command(MenuCommand(
                "Strand Arrows",
                "show the protein as cartoon with arrows")),
            .command(MenuCommand(
                "No Strand Arrows",
                "show the protein as cartoon without arrows")),
        ]),
        // **THE BASE OPTIONS, WHICH ONLY A DUPLEX HAS.** Beside
        // `Nucleic Acid as` rather than inside `Decoration`, because the
        // subject is different: these say `the nucleic acid`, and an
        // item that said `the protein` to a duplex is the load
        // defaults' old mistake in a new place.
        // **A CARTOON OPTION TRAVELS ON THE CARTOON.**
        //
        // `SceneRenderer.cartoonOptions` reads the decorations off the
        // statement that carries the `as <style>` modifier — the
        // decorations belong to the statement that set the style, so that a
        // base option cannot outlive it. A decoration written on its own
        // line therefore has no style statement to belong to and is read by
        // nobody.
        //
        // Measured: `show the nucleic acid with base blocks` on its own
        // moved 0.00% of pixels; with `as cartoon` in it, 4.64%. Same for
        // the arrows above — 0.00% against 1.06%. These six menu items
        // were written the short way and did nothing at all, and
        // `DecorationMenuRouteTests` passed them because a sentence that
        // parses is not a sentence that acts.
        .submenu("Bases", [
            MenuEntry.command(MenuCommand(
                "Filled",
                "show the nucleic acid as cartoon with filled bases")),
            .command(MenuCommand(
                "Blocks",
                "show the nucleic acid as cartoon with base blocks")),
            .command(MenuCommand(
                "Ladder",
                "show the nucleic acid as cartoon with a base ladder")),
            .command(MenuCommand(
                "Stubs",
                "show the nucleic acid as cartoon with base stubs")),
            .command(MenuCommand(
                "None",
                "show the nucleic acid as cartoon without bases")),
        ]),
        .submenu("Ligands as", [
            .command(MenuCommand("Sticks", "show the ligands as sticks")),
            .command(MenuCommand("Spheres", "show the ligands as spheres")),
        ]),
        .submenu("Solvent", [
            .command(MenuCommand("Water as Spheres", "show the water as spheres")),
        ]),
        .submenu("Hide", [
            .command(MenuCommand("Water", "hide the water")),
            .command(MenuCommand("Ligand", "hide the ligand")),
            .command(MenuCommand("All Ligands", "hide the ligands")),
            .command(MenuCommand("Protein", "hide the protein")),
            .command(MenuCommand("Hydrogens", "hide hydrogens")),
            .command(MenuCommand("Density", "hide the map")),
        ]),
        // **HIDE ABOVE DENSITY, and the reason is the public page.**
        // `HelpContent.grammar()` takes the FIRST sentence it sees for
        // each verb and `make-site.py` prints that table on
        // gawp.mdeller.com, so with Density first the site's one example
        // of `hide` became `hide the map`. `hide water` is the commonest
        // hide a structural biologist does and the better line to be
        // read first — and showing things then hiding them, before the
        // specialist density and crystal groups, is the better menu
        // anyway.
        .submenu("Density", [
            .command(MenuCommand("Electron Density", "show the map")),
            .command(MenuCommand("Difference Map", "show the difference map")),
            .command(MenuCommand("Density around the Ligand",
                                 "show the map within 2 Å of the ligand")),
            .fillIn("At a Contour of…", "show the map at ____ sigma"),
            .command(MenuCommand("Hide the Density", "hide the map")),
        ]),
        .submenu("Crystal", [
            .command(MenuCommand("Symmetry Mates", "show the symmetry mates")),
        ]),
        .command(MenuCommand("Show Everything", "show atoms")),
    ] }

    public static let colourTree: [MenuEntry] = [
        // **THE SEVEN MATERIALS, AS FILL-INS, BECAUSE §6 WILL NOT LET
        // THEM BE ANYTHING ELSE.** "The material prefixes the colour
        // rather than taking a modifier of its own, so the phrase reads
        // as one appearance" — `in waxy deep blue` parses and `in matte
        // grey 50` does not. There is no sentence that sets a material
        // and leaves the colour alone, so a plain menu item would have
        // to pick a colour and would silently repaint the figure.
        //
        // The blank is where the author's own colour goes, which is the
        // honest shape of a grammar that binds the two together. Under
        // `Colour` because the sentence is a `colour`.
        .submenu("Material", [
            MenuEntry.fillIn("Matte…", "colour the protein in matte ____"),
            .fillIn("Glossy…", "colour the protein in glossy ____"),
            .fillIn("Metallic…", "colour the protein in metallic ____"),
            .fillIn("Glass…", "colour the protein in glass ____"),
            .fillIn("Waxy…", "colour the protein in waxy ____"),
            .fillIn("Clay…", "colour the protein in clay ____"),
            .fillIn("Toon…", "colour the protein in toon ____"),
        ]),
        .submenu("Protein by", [
            .command(MenuCommand("Chain", "colour the protein by chain")),
            .command(MenuCommand("Element", "colour the protein by element")),
            .command(MenuCommand("Secondary Structure",
                                 "colour the protein by secondary structure")),
            .command(MenuCommand("B-factor", "colour the protein by B-factor")),
            .command(MenuCommand("N to C Rainbow",
                                 "colour the protein by rainbow")),
            .command(MenuCommand("Domain", "colour the protein by domain")),
            .command(MenuCommand("Hydrophobicity",
                                 "colour the protein by hydrophobicity")),
            .command(MenuCommand("Charge", "colour the protein by charge")),
        ]),
        // Hues come from `Vocab.hues` — red/orange/yellow/lime/green/
        // teal/cyan/blue/indigo/violet/magenta/pink with the steps
        // pale/light/deep/dark. "Vermillion" was in the old list until
        // `MenuCatalogueTests` refused it: Okabe-Ito's name for a colour
        // the grammar spells differently, and a dead menu item nobody
        // would have found until they clicked it.
        .submenu("Solid", [
            .command(MenuCommand("Light Grey",
                                 "colour the protein light grey")),
            .command(MenuCommand("Deep Blue", "colour the protein deep blue")),
            .command(MenuCommand("Orange", "colour the protein orange")),
            .command(MenuCommand("Teal", "colour the protein teal")),
        ]),
        .submenu("Carbons", [
            .command(MenuCommand("Yellow", "colour the carbons yellow")),
        ]),
        .submenu("Background", [
            .command(MenuCommand("White", "colour the background white")),
        ]),
    ]

    public static let measureTree: [MenuEntry] = [
        .submenu("Interactions with the Ligand", [
            .command(MenuCommand("All Interactions",
                                 "measure the interactions between the "
                                 + "protein and the ligand")),
            .command(MenuCommand("Hydrogen Bonds",
                                 "measure hydrogen bonds between the "
                                 + "protein and the ligand")),
            .command(MenuCommand("Hydrophobic Contacts",
                                 "measure hydrophobic contacts between the "
                                 + "protein and the ligand")),
            .command(MenuCommand("Salt Bridges",
                                 "measure salt bridges between the protein "
                                 + "and the ligand")),
            .command(MenuCommand("Water Bridges",
                                 "measure water bridges between the protein "
                                 + "and the ligand")),
            .command(MenuCommand("π-Stacking",
                                 "measure pi-stacking between the protein "
                                 + "and the ligand")),
            .command(MenuCommand("Halogen Bonds",
                                 "measure halogen bonds between the protein "
                                 + "and the ligand")),
        ]),
        // **THE COUNTS, AND ALL THREE UNITS.** `count`'s whole design
        // decision is that the unit follows the noun, so one count item
        // teaches none of it. Help's examples are generated from this
        // catalogue precisely so it can only suggest sentences the
        // grammar accepts — which means a unit nothing here names is a
        // unit help will not teach.
        .submenu("Count", [
            .command(MenuCommand("Waters", "count the water")),
            .command(MenuCommand("Chains", "count chains")),
            .command(MenuCommand("Atoms", "count atoms")),
        ]),
    ]

    /// **RECIPES ARE NOT A VERB, AND THE MENU IS NOT NAMED LIKE ONE.**
    ///
    /// Proposal 1's whole promise is that the menu's name is the first
    /// word of the line it writes. A recipe writes four lines beginning
    /// with three different verbs, so filing it under Show or Measure
    /// would break that promise for every other item in the menu.
    /// Standing on its own, named for what it is, it breaks nothing:
    /// nobody reads "Recipes" as a claim about the first word.
    ///
    /// Each line still goes through `submit` and still appears in the
    /// margin, so a recipe is a macro only in the sense that someone
    /// typing quickly is one — which is §1's rule that the click is a
    /// way of typing, kept rather than quietly excepted.
    public static let recipeTree: [MenuEntry] = [
        .recipe("Ligand Binding Site", [
            "show the protein as cartoon",
            "show sidechains touching the ligand as sticks",
            "look at residues within 5 Å of the ligand",
            "measure the interactions between the protein and the ligand",
        ]),
        .recipe("Density around the Ligand", [
            "show the protein as cartoon",
            "show the ligand as sticks",
            "show the map within 2 Å of the ligand",
            "look at the ligand",
        ]),
        .recipe("Difference Density Check", [
            "show the protein as cartoon",
            "show the ligand as sticks",
            "show the difference map",
            "look at the ligand",
        ]),
        .recipe("Publication Figure", [
            "use the press style",
            "show the protein as cartoon",
            "colour the protein by chain",
        ]),
        .recipe("Surface by Chemistry", [
            "show the protein as surface",
            "colour the protein by chemistry",
            "look at everything",
        ]),
    ]

    /// Every tree, so a test walks all of them and Help teaches all of
    /// them. **One list, because the old one was typed four times** —
    /// `all`, `Help.everySentence`, `Help.examples` and `HelpContent`
    /// each spelled out the five arrays, so an array added to one was
    /// tested and never taught, or taught and never tested.
    public static let trees: [(name: String, entries: [MenuEntry])] = [
        ("Select", selectTree), ("Show", showTree), ("Colour", colourTree),
        ("Measure", measureTree), ("Recipes", recipeTree),
    ]

    /// Every sentence any tree can write, recipes included.
    public static var treeCommands: [MenuCommand] {
        trees.flatMap { $0.entries.flatMap(\.commands) }
    }

    /// Every command with the FULL MENU PATH that reaches it — "Show
    /// Protein as Sticks" rather than "Sticks".
    ///
    /// **THE PATH IS THE NAME, once the menus nest.** `--menu` looked
    /// items up by leaf title, which was unambiguous while the catalogue
    /// was four flat arrays and stopped being so the moment nouns moved
    /// into submenus: "Sticks" is now three items (protein, nucleic
    /// acid, ligands) and "Cartoon" two. `ci.sh` asks for
    /// `--menu "Show Protein as Sticks"`, which is the path, reads as a
    /// sentence, and names exactly one item.
    public static var paths: [(path: String, command: MenuCommand)] {
        var out: [(String, MenuCommand)] = []
        func walk(_ entries: [MenuEntry], _ prefix: String) {
            for e in entries {
                switch e {
                case let .command(c):
                    out.append(("\(prefix) \(c.title)", c))
                case let .submenu(title, kids):
                    walk(kids, "\(prefix) \(title)")
                case let .recipe(title, lines):
                    for (i, line) in lines.enumerated() {
                        out.append(("\(prefix) \(title) \(i + 1)",
                                    MenuCommand("\(title) (\(i + 1))", line)))
                    }
                case .fillIn:
                    // A template is not a statement and cannot be fired.
                    continue
                }
            }
        }
        for (name, entries) in trees { walk(entries, name) }
        walk(viewTree, "View")
        return out
    }

    /// Every fill-in template, for the test that checks each becomes a
    /// sentence when its blank is filled.
    public static var treeTemplates: [String] {
        trees.flatMap { $0.entries.flatMap(\.templates) }
    }
}
