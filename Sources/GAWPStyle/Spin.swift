import Foundation
import GAWPGrammar

/// **What `spin` means, as a rule a test can reach.**
///
/// `gawp-cli` refuses this verb with "a still figure cannot spin", which is
/// true of a PNG and false of a viewport. The app holds a live camera and
/// `Camera.orbit` has existed since task 2.x, so the one binary that CAN
/// spin was the one repeating a refusal written for the other.
///
/// The rule lives here rather than in the view because `GAWPApp` is an
/// executable target no test bundle can import — the defect the whole v1.2
/// audit is about, and the reason every other rule moved out of the view
/// this week.
public enum Spin {

    /// §2's interactive budget is 8.3 ms, so a spin has to be slow enough to
    /// read and fast enough to look alive. A turntable in a figure caption is
    /// conventionally one revolution in ten to twenty seconds; this is the
    /// slow end of that, because the viewport is for working in rather than
    /// for watching.
    public static let degreesPerSecond: Double = 24

    /// The axis a statement asks for, or nil when it asks to stop.
    ///
    /// `spin nothing` is the stop form because `select nothing` already is.
    /// A second spelling — "stop spinning" — is a word §4's closed verb list
    /// does not contain, and inventing one in the app would put the app and
    /// the grammar into exactly the disagreement this project keeps finding.
    public static func axis(of statement: Statement) -> SIMD3<Float>? {
        guard statement.verb == .spin else { return nil }
        let object = (statement.object?.text ?? "").lowercased()
        // **ONLY `nothing` STOPS IT. An absent object does not.**
        //
        // This read `object == "nothing" || object.isEmpty`, and
        // `GRAMMAR.md` §4 gives the verb's shape as
        // `spin [about AXIS] [for N seconds]` -- WITH NO NOUN AT ALL. So the
        // spec's own canonical form, `spin about y`, has an empty object and
        // was therefore read as "stop spinning": the app answered it with
        // "Stopped spinning." and never turned. The only form that worked
        // was `spin the protein`, which §4 does not list.
        //
        // Nothing caught it because every test used `spin the protein`:
        // the suite exercised a form the spec does not give and skipped the
        // one it does. Found by running the spec's own shapes through the
        // app's command path.
        if object == "nothing" { return nil }
        // `spin the protein about x` — the axis arrives as a modifier.
        let named = statement.modifiers
            .first { $0.kind == .aboutAxis }?.operands.first?.lowercased()
        switch named {
        case "x": return SIMD3(1, 0, 0)
        case "z": return SIMD3(0, 0, 1)
        // **Y IS THE DEFAULT, and it is not an arbitrary one.** A molecule
        // turned about the screen's vertical axis shows its depth, which is
        // the whole reason to turn it; about x it nods, and a reader reads a
        // nod as the camera moving rather than the molecule.
        default: return SIMD3(0, 1, 0)
        }
    }

    public static func name(of axis: SIMD3<Float>) -> String {
        if axis.x != 0 { return "x" }
        if axis.z != 0 { return "z" }
        return "y"
    }

    /// How far to turn for a frame of the given length, in radians.
    ///
    /// Taken from ELAPSED TIME rather than counted per frame: a spin that
    /// advances a fixed step per frame runs at whatever rate the renderer
    /// happens to achieve, so the same script turns at one speed on a cartoon
    /// and another on a two-million-atom capsid — and the figure's caption
    /// would describe a rotation nobody else can reproduce.
    public static func radians(forFrameOf seconds: Double) -> Float {
        Float(degreesPerSecond * seconds * .pi / 180)
    }
}
