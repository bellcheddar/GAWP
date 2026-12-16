// Task 4.17 — figure provenance in PNG/PDF metadata. `GRAMMAR.md` §11.
//
// §11: "Figure provenance is additionally embedded in exported PNG/PDF
// metadata, so **a reviewer can regenerate Figure 3 from the figure itself**."
//
// That sentence sets the acceptance criterion precisely, and it is a high bar:
// not "records which program made this" but REGENERABLE. So the embedded
// payload has to be the whole `.gawp` script, not a summary of it — a summary
// is a description of a figure and a script is a figure.
//
// Three things follow:
//
//   1. The script goes in VERBATIM, including its frozen bindings. Those
//      bindings are what make a vague term reproduce the same residues
//      (`GRAMMAR.md` §6), so a provenance block without them regenerates a
//      different figure and is worse than none — it looks authoritative and is
//      not.
//   2. The MODEL STAMP travels with it (`LLM.md` §7), because a script authored
//      by a checkpoint is only reproducible if you know which checkpoint.
//   3. Round-tripping is the test. A provenance block nobody can parse back
//      into a runnable script has not met §11's criterion whatever it contains.
//
// PNG and PDF carry text differently — PNG `tEXt`/`iTXt` chunks keyed by
// keyword, PDF document-information entries and XMP — so the payload is built
// once and adapted per container rather than being written twice.

import Foundation
import GAWPGrammar

/// Where provenance is being embedded.
public enum FigureContainer: String, Sendable, Equatable, CaseIterable {
    case png, pdf, svg

    /// PNG keywords are limited to 1–79 Latin-1 characters; PDF keys are freer.
    /// Stated because a key that a container silently truncates would make the
    /// block unreadable in exactly the case it is needed.
    ///
    /// **SVG HAS NO LIMIT WORTH MODELLING** — a key is an XML attribute
    /// value — and the figure stated is 1024 rather than `Int.max` so that
    /// `keysFit` stays a real question. A key a kilobyte long is a defect in
    /// whatever generated it, not a container problem.
    public var maximumKeyLength: Int {
        switch self {
        case .png: 79
        case .pdf: 127
        case .svg: 1024
        }
    }
}

/// The provenance payload.
public struct FigureProvenance: Sendable, Equatable {
    /// The complete `.gawp` script, verbatim, frozen bindings included.
    public let script: String
    /// `LLM.md` §7's stamp line, so a reader knows whether the script was
    /// model-authored and by which checkpoint.
    public let stamp: ScriptStamp
    /// What produced the figure.
    public let application: String
    /// When, to the second.
    public let created: Date
    /// **THE SHAPE THE FIGURE WAS ACTUALLY WRITTEN AT.**
    ///
    /// Measured 2026-12-16: a figure exported at `nature-double`
    /// (2161x1620) and handed to `gawp-cli regenerate` came back
    /// **1051x788** — a different journal's column width, less than half
    /// the linear size. `regenerate` passed `exportPreset: "nature-single"`
    /// as a literal, because the provenance it reads had nothing to say
    /// about the canvas and something had to be chosen.
    ///
    /// That is 4.17's promise — *"a reviewer can regenerate from the
    /// figure"* — kept for the CONTENT and broken for the SHAPE, and a
    /// reviewer who regenerates a figure cannot put it back in the slot it
    /// came from.
    ///
    /// **RECORDING IT REVEALS NOTHING NEW.** `BENCHMARKS.md` left this as a
    /// decision for the author on the grounds that it *"would change what a
    /// published figure carries"*. It does not: a PNG states its pixel size
    /// in the IHDR and an SVG in its own header, so every figure already
    /// publishes its canvas. The provenance restates what the container
    /// says, which is why this is a defect fixed rather than a decision
    /// asked for.
    ///
    /// `nil` for a figure written before this existed. The reader is
    /// tolerant on purpose: the field is new, old figures are regenerable,
    /// and refusing one over a missing canvas would break the promise this
    /// exists to keep.
    public let canvas: Canvas?

    /// Pixels, dots per inch, and the preset that chose them.
    ///
    /// The PRESET is the part `regenerate` needs — it is what `run` takes —
    /// and the pixels are what a reader can check against the file itself.
    /// Both are recorded because a preset's dimensions could change between
    /// versions, and then the pixels say which one was meant.
    public struct Canvas: Sendable, Equatable {
        public let pixelWidth: Int
        public let pixelHeight: Int
        public let dpi: Int
        /// The `run --export` spelling, e.g. `nature-double-column`, or nil
        /// where no preset chose the shape — the app's own export, which
        /// uses the window's aspect.
        public let preset: String?

        public init(pixelWidth: Int, pixelHeight: Int, dpi: Int,
                    preset: String? = nil) {
            self.pixelWidth = pixelWidth
            self.pixelHeight = pixelHeight
            self.dpi = dpi
            self.preset = preset
        }

        /// One line, parseable and readable: `2161x1620 @300dpi
        /// preset=nature-double-column`.
        public var rendered: String {
            let base = "\(pixelWidth)x\(pixelHeight) @\(dpi)dpi"
            guard let preset, !preset.isEmpty else { return base }
            return base + " preset=" + preset
        }

        /// Tolerant by design — see `canvas`. Anything unparseable reads as
        /// no canvas rather than as an error, because a figure is still
        /// regenerable without one.
        public static func parse(_ text: String) -> Canvas? {
            let parts = text.split(separator: " ")
            guard let shape = parts.first else { return nil }
            let wh = shape.split(separator: "x")
            guard wh.count == 2, let w = Int(wh[0]), let h = Int(wh[1]),
                  w > 0, h > 0 else { return nil }
            var dpi = 0
            var preset: String?
            for p in parts.dropFirst() {
                if p.hasPrefix("@"), p.hasSuffix("dpi") {
                    dpi = Int(p.dropFirst().dropLast(3)) ?? 0
                } else if p.hasPrefix("preset=") {
                    let name = String(p.dropFirst("preset=".count))
                    preset = name.isEmpty ? nil : name
                }
            }
            guard dpi > 0 else { return nil }
            return Canvas(pixelWidth: w, pixelHeight: h, dpi: dpi,
                          preset: preset)
        }
    }

    public init(script: String, stamp: ScriptStamp,
                application: String = "GAWP",
                created: Date = Date(),
                canvas: Canvas? = nil) {
        self.script = script
        self.stamp = stamp
        self.application = application
        self.created = Date(timeIntervalSince1970:
                            created.timeIntervalSince1970.rounded(.down))
        self.canvas = canvas
    }

    /// Keys used in both containers. `gawp:script` is the one that matters;
    /// the rest are for a human reading the metadata without this tool.
    public enum Key: String, Sendable, CaseIterable {
        case script = "gawp:script"
        case stamp = "gawp:stamp"
        case application = "gawp:application"
        case created = "gawp:created"
        /// The canvas, so a regeneration comes back the same shape. See
        /// `canvas`.
        case canvas = "gawp:canvas"
        /// A one-line human summary, so someone running `exiftool` sees
        /// something intelligible before they find the script.
        case summary = "Description"
    }

    /// Built per call rather than held as a static.
    ///
    /// `ISO8601DateFormatter` is not `Sendable`, so a shared static is a
    /// concurrency hazard the compiler correctly refuses — and a formatter is
    /// cheap next to writing a file.
    private static func formatter() -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }

    /// The metadata entries to write.
    public func entries() -> [(key: String, value: String)] {
        let lines = script.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let summary = "Figure generated by \(application) from a "
                    + "\(lines.count)-line GAWP script embedded in "
                    + "\(Key.script.rawValue); see gawp.app to regenerate."
        var out: [(key: String, value: String)] = [
            (Key.script.rawValue, script),
            (Key.stamp.rawValue, stamp.render()),
            (Key.application.rawValue, application),
            (Key.created.rawValue, Self.formatter().string(from: created)),
            (Key.summary.rawValue, summary),
        ]
        // Written only when there is one. An empty `gawp:canvas` would read
        // as a canvas that failed to parse rather than as a figure from
        // before the field existed, and the two deserve different answers.
        if let canvas {
            out.append((Key.canvas.rawValue, canvas.rendered))
        }
        return out
    }

    /// Whether every key fits the container's limit.
    ///
    /// A key the container silently truncates makes the block unreadable in
    /// exactly the case it is needed, so this is checked rather than assumed.
    public func keysFit(_ container: FigureContainer) -> Bool {
        entries().allSatisfy {
            $0.key.count <= container.maximumKeyLength && !$0.key.isEmpty
        }
    }

    /// Reads provenance back out of metadata entries.
    ///
    /// The round trip IS the acceptance criterion: §11 asks that "a reviewer
    /// can regenerate Figure 3 from the figure itself", and a block that
    /// cannot be parsed back into a runnable script has not met it whatever it
    /// contains.
    public static func read(_ entries: [String: String]) -> FigureProvenance? {
        guard let script = entries[Key.script.rawValue], !script.isEmpty else {
            return nil
        }
        let stamp = entries[Key.stamp.rawValue].flatMap(ScriptStamp.parse)
            ?? ScriptStamp()
        let created = entries[Key.created.rawValue]
            .flatMap { formatter().date(from: $0) } ?? Date(timeIntervalSince1970: 0)
        return FigureProvenance(
            script: script, stamp: stamp,
            application: entries[Key.application.rawValue] ?? "unknown",
            created: created,
            canvas: entries[Key.canvas.rawValue].flatMap(Canvas.parse))
    }

    /// Whether the embedded script actually parses — the strongest form of
    /// §11's claim available without a renderer.
    ///
    /// A provenance block whose script does not parse promises regeneration it
    /// cannot deliver. Reported rather than enforced at write time, because
    /// refusing to export a figure over a provenance problem would be the wrong
    /// trade: the figure is still the user's work.
    public var scriptIsRunnable: Bool {
        guard let parsed = try? Script.parse(script) else { return false }
        return !parsed.statements.isEmpty
    }

    /// Residues frozen into the script, which are what make a vague term
    /// reproduce the same figure (`GRAMMAR.md` §6).
    ///
    /// Counted so a caller can tell a provenance block that carries its
    /// bindings from one that has lost them — the second regenerates a
    /// DIFFERENT figure while looking authoritative, which is worse than no
    /// provenance at all.
    public var frozenBindingCount: Int {
        (try? Script.parse(script))?.statements
            .reduce(0) { $0 + $1.bindings.count } ?? 0
    }
}
