// ContextBar.swift — what is left of the bar: one sentence and five sigma
// levels, both of them read by the line that replaced it.
//
// Marc chose interface concept C on 2026-11-22 — "a slim bar under the title
// bar whose contents change with the active tool and selection" — for a GUI
// that was "a mess, screen overlays overlapping". On 2026-11-25 he ruled the
// bar itself away: its facts sit on the one line above the command bar now,
// where the reader already is rather than as far from it as the window
// allows, and the viewport keeps the 40 pt permanently.
//
// **WHAT SURVIVES IS WHAT THE LINE CALLS.** `provenance` assembles the
// method-and-extent sentence the structure level prints, and
// `offeredContours` is the set `OverlayLineView`'s Contour menu offers. Both
// are here and not in the view because `GAWPApp` is an executable target no
// test bundle can import, which is the reason any arithmetic a reader will
// believe lives in `GAWPStyle`.
//
// **AND THE REST WENT ON 2026-11-26, FOUR BUILDS AFTER THE BAR.** `Menu`,
// `Model`, `maximumMenus`, `offeredStyles`, `offeredColourings` and
// `model(…)` were kept when the bar was deleted, on the strength of a comment
// in `GAWPApp.swift` that said they stayed. They did not stay in use:
// `ContextBarView` was composed by nothing — two tests asserted precisely
// that it was never constructed — `model(…)` was called by its own tests and
// by no other code, and `offeredStyles` and `offeredColourings` had no
// reference anywhere in the tree, superseded by `MenuCatalogue.styles` and
// `.ramps` when the Show and Colour verbs moved to the menu bar.
//
// **THE COMPILER HAD BEEN SAYING SO, AND THE GATE FOR IT COULD NOT SEE IT.**
// Inside `model(…)`, `let target = selection ?? polymerSubject` was the
// subject those two menus acted on, so it stopped being read the moment they
// moved. `ci.sh` gained a gate on dead bindings on 2026-11-25 and this is
// exactly its class, but an incremental build re-emits warnings only for the
// modules it recompiled and `GAWPStyle` was not one of them. The RELEASE
// build for 1.35 (35) recompiled everything and printed it — which is the
// stated limit of that gate doing its job, one build later than it reads.
//
// The rules the model held are held on the live surface, not lost with it:
// a structure with no sites and no map offers no menu, a map offers its
// contour menu, and a structure with both still offers one trailing control
// (`OverlayLineTests`); every sentence the line can write parses, the five
// contour levels among them (`OverlayLineViewTests.everyStatementParses`).
// The `maximumMenus` cap is not replaced and does not need to be:
// `OverlayLine.Controls` is one enum with one trailing slot, so §7.3's
// "toolbars stacked three rows deep" is refused by the TYPE rather than by
// an asserted ceiling that erodes one useful addition at a time.
//
// The name outlives the bar deliberately, for now: both survivors are about
// the figure's chrome and a reader looks for them here. Renaming the type is
// twelve call sites and two test suites, and is worth doing the next time
// this file is opened for anything else.
import Foundation
import GAWPData

public enum ContextBar {

    /// **Contour levels, in sigma.**
    ///
    /// `show the map at 1.5 sigma` has parsed and worked since Phase 4 and
    /// there was no way to change the level without retyping the line.
    /// Nobody works with density that way: you turn the level up and down
    /// while looking at it, which is the one interaction a density viewer
    /// must have.
    ///
    /// 1.0 is noise on most maps and 3.0 is where a difference peak has to
    /// be taken seriously, so the set spans the range anyone actually uses
    /// rather than offering a continuum nobody reads.
    public static let offeredContours: [Double] = [1.0, 1.5, 2.0, 2.5, 3.0]
}

public extension ContextBar {
    /// **Where the figure came from, in one line.**
    ///
    /// §9's model honesty asks that the method and the extent be visible.
    ///
    /// AUTHOR CHAINS, AND WATERS COUNTED SEPARATELY. The first version of
    /// this used the label-chain count and the raw residue count, and a
    /// chrome render of 1UBQ read "2 chains · 134 residues". 1UBQ is
    /// ubiquitin: ONE protein chain of 76 residues, plus 58 waters the file
    /// carries as a second label chain under the same author chain. Both
    /// numbers were true of the file and both were wrong about the molecule.
    ///
    /// It is in `GAWPStyle` because arithmetic a reader will believe needs a
    /// test, and `GAWPApp` is an executable target no test bundle can import.
    /// **AND THE LENS, WHEN ONE IS ON.**
    ///
    /// `simulating deuteranopia — not the figure` used to be drawn by
    /// `ProvenanceOverlay`, a view NOTHING EVER COMPOSED. A test asserted
    /// the sentence was in the source and it was — inside dead code. So the
    /// one caveat that says "the picture you are judging is not the figure"
    /// had been unprintable for as long as the overlay has been unreachable,
    /// and the test guarding it could not fail.
    ///
    /// Found by deleting the dead view and watching that test go red, which
    /// is the only thing that could have found it: every other route reads
    /// the source, and the source was right.
    ///
    /// Here because this is the surface that already carries the caveats of
    /// the same family — `not modelled`, the predicted-model note — and
    /// because a lens left on is exactly the thing that goes unsaid until
    /// a figure has been tuned against a picture nobody else will see.
    static func provenance(_ s: Structure,
                           simulating lens: String? = nil) -> String {
        var parts = [s.method.displayLabel]
        // **THE RESOLUTION, WHICH THIS LINE HAS NEVER CARRIED.**
        //
        // Provenance is what this sentence is for, and the one number a
        // structural biologist checks first was not in it: nothing in GAWP
        // read `_refine.ls_d_res_high` until `PDBHeader` landed on
        // 2026-12-02. The line said `X-ray · 2 chains · 370 residues` of a
        // 2.2 Å structure and of a 3.8 Å one alike.
        //
        // Beside the method, because it qualifies the method and nothing
        // else: an NMR ensemble and a predicted model state none, and the
        // part is simply absent rather than filled with a placeholder.
        if let d = s.header?.resolution, d > 0 {
            parts.append(String(format: "%.2f Å", d))
        }
        let chains = Set(s.chains.map(\.authAsymID)).count
        parts.append(chains == 1 ? "1 chain" : "\(chains) chains")
        let waters = s.residues.lazy
            .filter { ["HOH", "DOD", "WAT"].contains($0.compID) }.count
        parts.append("\(s.residueCount - waters) residues")
        if waters > 0 { parts.append("\(waters) waters") }
        parts.append("\(s.atomCount) atoms")
        let unobserved = s.residues.filter { !$0.isObserved }.count
        // **"NOT MODELLED"** — Marc's ruling, 2026-11-24. One term for one
        // concept: this said "unobserved", the margin said "honesty",
        // the renderer said "ghosted" and the gap annotations said "not
        // modelled", for the same residues.
        if unobserved > 0 {
            parts.append("\(unobserved) not modelled")
        }
        // LAST, because it is about the PICTURE and everything before it is
        // about the molecule, and because a reader scanning for the lens
        // should find it in the same place every time.
        if let lens {
            // **NAMED, NOT DISCLAIMED.** Marc, 2026-12-18: *"remove the
            // simulated rules, all of these figures are simulated, so the
            // figure is what it is."* This read `simulating <lens> — not
            // the figure`, which told a reader the picture in front of them
            // was somehow less than the real one. Every figure GAWP draws
            // is a simulation of a molecule, and one seen through a
            // reader's own cones is not a lesser figure — it is the figure,
            // for that reader, which is the whole point of having the lens.
            //
            // The bar still SAYS which lens is on, because that is
            // provenance of the same family as `not modelled` beside it,
            // and because a lens left on is exactly the thing that goes
            // unsaid until a figure has been tuned against it.
            parts.append("simulating \(lens)")
        }
        return parts.joined(separator: " · ")
    }
}


// **`inspectorDetail` WAS HERE.** It took the subject and detail the glass
// inspector wanted to show, compared them against what the context bar was
// already saying, and returned nil when the bar had said all of it — a
// function whose entire purpose was to suppress a duplicate.
//
// A function like that is an argument for deleting one of the two surfaces,
// which is what eventually happened: the bar went on 2026-11-25 and the
// inspector with it. Nothing now needs telling what another surface has
// already said, because there is one surface.
