import GAWPStyle
import simd

// **ONE FORMULA FOR A SPIN, WITH TWO CALLERS.**
//
// `spin` was the verb no check could reach. The app turned its viewport a
// little every frame with three lines written in the draw loop; `gawp-cli`
// answered "a still figure cannot spin", which is true of a PNG, and went
// on to say that "`export … as movie` is the route to a moving file" — a
// sentence the grammar does not take and never has. So the one verb whose
// effect is motion had a behavioural check nowhere: the README's own count
// of what it could not check included it, and the coverage harness scored
// four `spin` sentences as having "done something" on the strength of the
// line that said it had not.
//
// What a still CAN show is one frame of the motion. This is that frame's
// arithmetic, taken out of the draw loop so the app's frame and the CLI's
// `--at-seconds` are the same turn and not two descriptions of one. The
// app calls it with the time since its last frame; the CLI calls it once
// with the whole interval, which is the same rotation because a spin is
// about one fixed axis.
extension Camera {
    /// Turn as a spin about `axis` does in `seconds`, at `Spin`'s rate.
    public mutating func spin(about axis: SIMD3<Float>, forSeconds seconds: Double) {
        let r = Spin.radians(forFrameOf: seconds)
        orbit(dx: axis.y * r + axis.z * r, dy: axis.x * r)
    }
}
