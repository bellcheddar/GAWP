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

    /// **SELECT.** The nouns §5 already knows, each one click away.
    public static let select: [MenuCommand] = [
        MenuCommand("All", "select atoms", key: "a"),
        MenuCommand("None", "select nothing", key: "a", shift: true),
        MenuCommand("Protein", "select the protein"),
        MenuCommand("Nucleic Acid", "select the nucleic acid"),
        MenuCommand("Ligands", "select the ligand"),
        MenuCommand("Water", "select water"),
        MenuCommand("Backbone", "select the backbone"),
        MenuCommand("Sidechains", "select the sidechains"),
    ]

    /// **SHOW.** Named "Show Protein as …" rather than "Cartoon", because an
    /// item that does not say what it acts on is the far-right "Show as"
    /// dropdown's problem in a new place: a verb with an invisible noun.
    public static let show: [MenuCommand] = [
        MenuCommand("Show Protein as Cartoon",
                    "show the protein as cartoon", key: "1", option: true),
        MenuCommand("Show Protein as Ribbon",
                    "show the protein as ribbon", key: "2", option: true),
        MenuCommand("Show Protein as Sticks",
                    "show the protein as sticks", key: "3", option: true),
        MenuCommand("Show Protein as Spheres",
                    "show the protein as spheres", key: "4", option: true),
        MenuCommand("Show Protein as Surface",
                    "show the protein as surface", key: "5", option: true),
        MenuCommand("Show Protein as Lines",
                    "show the protein as lines", key: "6", option: true),
        MenuCommand("Show Ligands as Sticks", "show the ligand as sticks"),
        MenuCommand("Hide Water", "hide water"),
        MenuCommand("Hide Ligands", "hide the ligand"),
        // **DENSITY, 2026-12-12.** `show the map` has been a sentence for
        // as long as there has been a map and no menu named it, so the
        // one half of GAWP a crystallographer comes for was reachable
        // only by typing. Both maps, because §2.2 decision 2 makes them
        // different claims at different contours.
        MenuCommand("Show the Electron Density", "show the map"),
        MenuCommand("Show the Difference Map", "show the difference map"),
        MenuCommand("Hide the Density", "hide the map"),
        MenuCommand("Show Everything", "show atoms"),
    ]

    /// **COLOUR.** The ramps first, because `by chain` and `by B-factor` are
    /// what a figure actually uses; the solid hues are the Okabe-Ito names
    /// the grammar already takes.
    public static let colour: [MenuCommand] = [
        MenuCommand("By Chain", "colour the protein by chain"),
        MenuCommand("By Element", "colour the protein by element"),
        MenuCommand("By Secondary Structure",
                    "colour the protein by secondary structure"),
        MenuCommand("By B-factor", "colour the protein by B-factor"),
        MenuCommand("N to C Rainbow", "colour the protein by rainbow"),
        MenuCommand("Light Grey", "colour the protein light grey"),
        MenuCommand("Deep Blue", "colour the protein deep blue"),
        MenuCommand("Orange", "colour the protein orange"),
        MenuCommand("Teal", "colour the protein teal"),
        // Hues come from `Vocab.hues`, which is red/orange/yellow/lime/
        // green/teal/cyan/blue/indigo/violet/magenta/pink with the steps
        // pale/light/deep/dark. "Vermillion" was in this list until
        // `MenuCatalogueTests` refused it — Okabe-Ito's name for a colour
        // the grammar spells differently, and a dead menu item nobody would
        // have found until they clicked it.
    ]

    /// **MEASURE.** Only what needs no second selection; the rest wants the
    /// template-with-placeholders idea and is not guessed at here.
    public static let measure: [MenuCommand] = [
        MenuCommand("Hydrogen Bonds to the Ligand",
                    "measure hydrogen bonds between the protein and the ligand"),
        // **THE COUNTS, 2026-11-27.** `count` was added the same day, and a
        // verb with no menu item is a verb `help` cannot give an example
        // of: help's examples are generated from this catalogue precisely
        // so that it can only suggest sentences the grammar accepts, which
        // means a sentence nothing here names is one help will not teach.
        //
        // Three, because they are the three units the answer comes in —
        // residues, chains and atoms — and the whole design decision in
        // `count` is that the unit follows the noun.
        // **THE OTHER SIX PLIP KINDS, 2026-12-12.** `measure` reached two
        // of the eight interactions `Interactions` computes and the menu
        // named one. Marc asked for *"exposing more items and functions …
        // for an expert crystallographer who wants to do more
        // domain-specific, advanced actions"*, and these are exactly
        // that: the measurements a binding-site figure is argued from.
        //
        // `measure the interactions` first, because it is the one a
        // person wants and the others are how you check it.
        MenuCommand("All Interactions with the Ligand",
                    "measure the interactions between the protein "
                    + "and the ligand"),
        MenuCommand("Hydrophobic Contacts with the Ligand",
                    "measure hydrophobic contacts between the protein "
                    + "and the ligand"),
        MenuCommand("Salt Bridges to the Ligand",
                    "measure salt bridges between the protein "
                    + "and the ligand"),
        MenuCommand("Water Bridges to the Ligand",
                    "measure water bridges between the protein "
                    + "and the ligand"),
        MenuCommand("π-Stacking with the Ligand",
                    "measure pi-stacking between the protein "
                    + "and the ligand"),
        MenuCommand("Halogen Bonds to the Ligand",
                    "measure halogen bonds between the protein "
                    + "and the ligand"),
        MenuCommand("Count the Waters", "count water"),
        MenuCommand("Count the Chains", "count chains"),
        MenuCommand("Count the Atoms", "count atoms"),
    ]

    /// **VIEW.** Camera only — the appearance and colour-vision groups are
    /// chrome and write nothing, so they stay where they are.
    public static let view: [MenuCommand] = [
        MenuCommand("Look at Everything", "look at atoms", key: "0"),
        MenuCommand("Look at the Ligand", "look at the ligand",
                    key: "0", shift: true),
    ]

    /// Every command in the catalogue, for the test that parses them all.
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
    public static let styles = ["cartoon", "ribbon", "sticks", "spheres",
                                "surface", "lines"]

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
        // Maps (§4)
        "sharpen the map by 20",
        "slice the map through the ligand",
        // Computing, and the one verb that changes coordinates
        "compute the average structure over the open frames",
        "mutate residue 45 of chain A to alanine",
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

    public static var all: [MenuCommand] {
        select + show + colour + measure + view
    }
}
