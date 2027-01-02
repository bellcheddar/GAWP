import Foundation
import GAWPGrammar

/// **THE ONE MOVIE GAWP MAKES, AND WHAT IS IN IT.** 2027-01-01.
///
/// `export a spin movie` had parsed since December and written one PNG:
/// the export saw a figure asked for and wrote the figure. Three corpus
/// sentences were scored understood on that file arriving, and five
/// refusals in the PyMOL and ChimeraX readers sent people to a sentence
/// that made no movie.
///
/// The movie is the figure turning, and the script says how:
///
///     export a spin movie                 one whole turn about y,
///                                         120 frames, 4 seconds
///     spin about x                        the same, about x
///     spin for 6 seconds                  6 seconds of the turn the
///                                         window makes, at its speed
///
/// The LAST `spin` decides, as it does in the window and for
/// `--at-seconds`. A script whose last word on spinning is `spin nothing`
/// has still asked for a movie, and gets the whole turn.
///
/// The rule is here, and not in either binary, so that both can read it.
public enum SpinMovie {

    /// What a viewer plays a movie at when nobody says. PyMOL's default
    /// too, which is what makes a PyMOL timeline of 120 frames 4 seconds.
    public static let framesPerSecond = 30

    /// One whole turn: 3° a frame, which is slow enough to read and
    /// short enough to loop.
    public static let wholeTurnFrames = 120

    /// A minute. Past this a movie is a rendering job somebody should
    /// have meant, and a typo — `for 400 seconds` — should not be one.
    public static let mostFrames = 1800

    /// The frame when the script names no size: a movie has no journal
    /// page to take one from.
    public static let defaultSize = PixelPage.Size(width: 1280, height: 720)

    public struct Plan: Equatable, Sendable {
        public let axis: SIMD3<Float>
        public let frames: Int
        public let degreesPerFrame: Double
        /// Whether the script's own `spin` set the length.
        public let timed: Bool

        public var seconds: Double {
            Double(frames) / Double(SpinMovie.framesPerSecond)
        }
        public var degrees: Double { Double(frames) * degreesPerFrame }

        /// How far the figure has turned at frame `k`. Frame 0 is the
        /// figure as the script leaves it.
        public func degrees(atFrame k: Int) -> Double {
            Double(k) * degreesPerFrame
        }

        public var said: String {
            let turn = abs(degrees - 360) < 0.001
                ? "one whole turn"
                : String(format: "%.0f°", degrees)
            return "\(frames) frames, "
                + String(format: "%.1f", seconds) + " s at "
                + "\(SpinMovie.framesPerSecond) a second, \(turn) about "
                + Spin.name(of: axis)
        }
    }

    public enum Outcome: Equatable, Sendable {
        case movie(Plan)
        case refused(String)
    }

    /// `export a spin movie`, and `export a movie`.
    public static func asks(_ st: Statement) -> Bool {
        guard st.verb == .export else { return false }
        let words = (st.object?.text ?? "").lowercased()
            .split(separator: " ")
        return words.last == "movie"
    }

    /// How long a `spin … for N seconds` lasts, when it says.
    public static func seconds(of spin: Statement) -> Double? {
        guard spin.verb == .spin,
              let said = spin.modifiers
                .first(where: { $0.kind == .forDuration })?.operands.first,
              let number = said.split(separator: " ").first,
              let n = Double(number), n > 0 else { return nil }
        let unit = said.split(separator: " ").dropFirst().first?
            .lowercased() ?? "seconds"
        if unit.hasPrefix("min") { return n * 60 }
        return n
    }

    /// The movie the script asks for, or nil when it asks for none.
    public static func plan(in statements: [Statement]) -> Outcome? {
        guard statements.contains(where: asks) else { return nil }
        let last = statements.last { $0.verb == .spin }
        let axis = last.flatMap { Spin.axis(of: $0) } ?? SIMD3<Float>(0, 1, 0)
        guard let spin = last, Spin.axis(of: spin) != nil,
              let seconds = seconds(of: spin) else {
            return .movie(Plan(
                axis: axis, frames: wholeTurnFrames,
                degreesPerFrame: 360 / Double(wholeTurnFrames),
                timed: false))
        }
        let frames = Int((seconds * Double(framesPerSecond)).rounded())
        guard frames >= 2 else {
            return .refused("`\(spin.render())` is under two frames at "
                + "\(framesPerSecond) a second, and a movie needs a "
                + "second frame to move to")
        }
        guard frames <= mostFrames else {
            return .refused("`\(spin.render())` is \(frames) frames at "
                + "\(framesPerSecond) a second, and the most a movie is "
                + "written at is \(mostFrames), which is a minute. Say "
                + "a shorter spin")
        }
        return .movie(Plan(
            axis: axis, frames: frames,
            degreesPerFrame: Spin.degreesPerSecond / Double(framesPerSecond),
            timed: true))
    }

    /// Where the movie goes, given where the figure would have gone.
    public static func path(beside figure: String) -> String {
        (figure as NSString).deletingPathExtension + ".mp4"
    }
}
