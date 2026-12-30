import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

@Suite("A cartoon option travels on the cartoon")
struct CartoonOptionMenuTests {

    /// **A SENTENCE THAT PARSES IS NOT A SENTENCE THAT ACTS.**
    ///
    /// `SceneRenderer.cartoonOptions` reads a cartoon's decorations off the
    /// statement that carries its `as <style>` modifier, because the
    /// decorations belong to the statement that set the style — a base
    /// option must not outlive it. So a decoration written on a line of its
    /// own belongs to no style statement and is read by nobody.
    ///
    /// Six menu items shipped that way. Measured: `show the nucleic acid
    /// with base blocks` alone moved 0.00% of pixels, and with `as cartoon`
    /// in it, 4.64%; `without arrows` alone 0.00%, attached 1.06%.
    ///
    /// **2026-12-30:** a typed sentence had the same defect and no menu to
    /// guard it, so the renderer now lays an option said on a later line
    /// over the style statement's own (`SaidOnItsOwnTests`). It still does
    /// not outlive the style: saying the style again starts over. This
    /// guard stays, because a menu sentence that names its style does not
    /// depend on what the script said before it.
    ///
    /// `DecorationMenuRouteTests` passed every one of them, because it asks
    /// whether a route exists and whether the sentence parses. Both were
    /// true the whole time.
    @Test("every menu sentence with a cartoon-only decoration names a style")
    func cartoonDecorationsCarryTheirStyle() throws {
        // The decorations `RibbonOptions` reads — the ones that reach the
        // mesh through the style statement and nowhere else.
        let cartoonOnly = [
            "arrows", "base", "bases", "ring fill", "ladder rung",
            "flat sheet",
        ]
        var offenders: [String] = []
        for sentence in MenuCatalogue.all.map(\.sentence) {
            let lower = sentence.lowercased()
            guard lower.hasPrefix("show ") else { continue }
            guard cartoonOnly.contains(where: { lower.contains($0) })
            else { continue }
            guard let st = try? Canon.parse(sentence) else {
                offenders.append("\(sentence) — does not parse")
                continue
            }
            let named = st.modifiers.contains { $0.kind == .asStyle }
            if !named { offenders.append(sentence) }
        }
        let why = "these carry a cartoon option with no style to carry it, "
            + "so nothing reads them: \(offenders)"
        #expect(offenders.isEmpty, "\(why)")
    }

    /// The positive control: the list above matches something. Without it a
    /// typo in `cartoonOnly` would make the guard examine no sentence at
    /// all and pass for the wrong reason.
    @Test("the guard above actually examines some menu sentences")
    func theGuardHasWorkToDo() throws {
        let cartoonOnly = ["arrows", "base", "bases", "ring fill",
                           "ladder rung", "flat sheet"]
        let matched = MenuCatalogue.all.map(\.sentence).filter { s in
            let l = s.lowercased()
            return l.hasPrefix("show ")
                && cartoonOnly.contains(where: { l.contains($0) })
        }
        let why = "no menu sentence carries a cartoon option, so the guard "
            + "above proves nothing"
        #expect(matched.count >= 6, "\(why)")
    }
}
