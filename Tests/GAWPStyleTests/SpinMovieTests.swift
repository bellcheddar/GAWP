import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

/// `export a spin movie`, 2027-01-01: what is in the movie is a rule
/// about the script, and is tested here where both binaries can read
/// it. That a movie is WRITTEN is `MovieExportTests` and the coverage
/// check's `movie`.
@Suite("the movie a script asks for is the figure turning, as the script says")
struct SpinMovieTests {

    private func plan(_ lines: [String]) throws -> SpinMovie.Outcome? {
        SpinMovie.plan(in: try lines.map { try Canon.parse($0) })
    }

    private func movie(_ lines: [String]) throws -> SpinMovie.Plan {
        guard case .movie(let m)? = try plan(lines) else {
            throw MovieMissing()
        }
        return m
    }
    struct MovieMissing: Error {}

    @Test("a script that exports no movie asks for none")
    func none() throws {
        #expect(try plan(["load 1atp", "spin"]) == nil)
        #expect(try plan(["load 1atp", "export as png"]) == nil)
        #expect(try plan([]) == nil)
    }

    @Test("with nothing said it is one whole turn about y, in four seconds")
    func wholeTurn() throws {
        let m = try movie(["load 1atp", "export a spin movie"])
        #expect(m.frames == 120)
        #expect(m.axis == SIMD3<Float>(0, 1, 0))
        #expect(abs(m.degrees - 360) < 1e-9)
        #expect(m.seconds == 4)
        #expect(!m.timed)
        // Frame 0 is the still, and the last frame stops one step short
        // of it, so the movie loops without a doubled frame.
        #expect(m.degrees(atFrame: 0) == 0)
        #expect(abs(m.degrees(atFrame: 119) - 357) < 1e-9)
        #expect(m.said.contains("one whole turn about y"), "\(m.said)")
    }

    @Test("the other spellings ask for the same movie", arguments: [
        "save a movie", "record a spin movie",
        "record a movie of the model rotating", "export a movie",
    ])
    func spellings(said: String) throws {
        let m = try movie(["load 1atp", said])
        #expect(m.frames == 120 && !m.timed)
    }

    @Test("the last spin names the axis")
    func axis() throws {
        let m = try movie(["spin about y", "spin about x",
                           "export a spin movie"])
        #expect(m.axis == SIMD3<Float>(1, 0, 0))
        #expect(m.frames == 120)
        #expect(m.said.contains("about x"), "\(m.said)")
    }

    @Test("a spin that says how long sets the length, at the window's speed")
    func timed() throws {
        let m = try movie(["spin for 6 seconds", "export a spin movie"])
        #expect(m.timed)
        #expect(m.frames == 180)
        #expect(m.seconds == 6)
        // 24° a second, which is what the window turns at.
        #expect(abs(m.degrees - Spin.degreesPerSecond * 6) < 1e-9)
        #expect(m.said.contains("144°"), "\(m.said)")
        // The order of the two lines does not matter: a script is read
        // whole.
        #expect(try movie(["export a spin movie", "spin for 6 seconds"]) == m)
    }

    @Test("a script that stops the spin has still asked for a movie")
    func stopped() throws {
        let m = try movie(["spin for 6 seconds", "spin nothing",
                           "export a spin movie"])
        #expect(m.frames == 120 && !m.timed)
        #expect(m.axis == SIMD3<Float>(0, 1, 0))
    }

    @Test("a length no movie should be is refused, with the number", arguments: [
        ("spin for 400 seconds", "12000 frames"),
        ("spin for 0.01 seconds", "under two frames"),
    ])
    func refused(line: String, why: String) throws {
        guard case .refused(let reason)? = try plan([line, "export a spin movie"])
        else {
            Issue.record("\(line) was not refused")
            return
        }
        #expect(reason.contains(why), "\(reason)")
    }

    @Test("a minute is the most, and is allowed")
    func aMinute() throws {
        #expect(try movie(["spin for 60 seconds", "export a spin movie"])
            .frames == SpinMovie.mostFrames)
    }

    @Test("how long a spin lasts is read from the sentence")
    func seconds() throws {
        #expect(SpinMovie.seconds(of: try Canon.parse("spin for 4 seconds")) == 4)
        #expect(SpinMovie.seconds(of: try Canon.parse("spin about x for 2.5 seconds")) == 2.5)
        #expect(SpinMovie.seconds(of: try Canon.parse("spin")) == nil)
        #expect(SpinMovie.seconds(of: try Canon.parse("spin nothing")) == nil)
    }

    @Test("the movie goes beside where the figure would have")
    func path() {
        #expect(SpinMovie.path(beside: "/a/b/figure.png") == "/a/b/figure.mp4")
        #expect(SpinMovie.path(beside: "tumble.pdf") == "tumble.mp4")
    }

    @Test("the size when none is named is one H.264 takes")
    func defaultSize() {
        #expect(SpinMovie.defaultSize.width % 2 == 0)
        #expect(SpinMovie.defaultSize.height % 2 == 0)
    }
}
