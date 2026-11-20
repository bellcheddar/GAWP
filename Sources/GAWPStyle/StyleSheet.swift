import Foundation

/// A NAMED, VERSIONED, SHAREABLE LOOK.
///
/// `STYLE.md` §10: *"Every figure in a paper matches, and a lab gets a visual
/// identity without copy-pasting `.pml` fragments between students."* Same
/// declarative distribution model as connectors (`DATASOURCES.md` §1.5) and
/// annotation packs (`ANNOTATION.md` §5) — three subsystems, one pattern.
///
/// **A SHEET IS A LIST OF STATEMENTS, not a parallel schema of palette and
/// material fields.** Two reasons, and the first is the binding one:
///
/// 1. §1 allows no state change without a script line. A sheet that expanded
///    into private settings would change a figure in ways its script could not
///    account for — the same failure as opening a file without a `load`, with
///    a whole paper's worth of look behind it. Expanding into statements keeps
///    the script complete.
/// 2. A schema would be a second way to say what the grammar already says, and
///    the two would drift. GAWP has paid for that twice today alone.
///
/// A sheet therefore cannot do anything a script cannot, and `validate()`
/// narrows it further: it may change **how** a figure looks and never **what
/// it shows**.
public struct StyleSheet: Sendable, Codable, Equatable {
    /// Stable identifier, used in provenance.
    public let id: String
    /// What a user types: `use the Elora style`.
    public let name: String
    /// The sheet's own release, which belongs in a figure's provenance so a
    /// reader can tell two panels apart when a lab revises its look.
    public let version: String
    /// Who published it, for the same reason.
    public let publisher: String?
    /// Applied in order, as if typed.
    public let statements: [String]

    public init(id: String, name: String, version: String,
                publisher: String? = nil, statements: [String]) {
        self.id = id
        self.name = name
        self.version = version
        self.publisher = publisher
        self.statements = statements
    }

    /// Why a sheet was refused.
    public enum Problem: Error, CustomStringConvertible, Equatable {
        case empty
        case unparsable(line: String)
        case changesWhatIsShown(line: String, verb: String)

        public var description: String {
            switch self {
            case .empty:
                "a style sheet with no statements changes nothing"
            case .unparsable(let line):
                "a style sheet cannot contain a line GAWP cannot parse: \(line)"
            case .changesWhatIsShown(let line, let verb):
                "a style sheet may change how a figure looks, never what it "
                + "shows — `\(verb)` in: \(line)"
            }
        }
    }

    /// Verbs a sheet may use.
    ///
    /// A SHEET CHANGES HOW A FIGURE LOOKS, NEVER WHAT IT SHOWS.
    ///
    /// `load` is the obvious one to refuse, but `hide` and `select` matter
    /// just as much: a lab's house style that quietly hid waters, or narrowed
    /// a selection, would remove content from every figure in a paper while
    /// looking like a choice about appearance. The author would see their
    /// figure change and have one line to blame it on, naming no part of it.
    ///
    /// `show` IS allowed, because a style is expressed through it —
    /// `show the protein as cartoon` is how a sheet says "we draw cartoons".
    /// It adds representation rather than removing content.
    public static let permittedVerbs: Set<String> = [
        "show", "colour", "label",
    ]

    /// Checks the sheet is one GAWP can run and is allowed to.
    ///
    /// `parse` is injected rather than imported so this type stays in
    /// `GAWPStyle`, which cannot see the grammar module. The caller passes
    /// `Canon.parse`'s verb; nil means the line did not parse.
    public func validate(verbOf parse: (String) -> String?) throws {
        guard !statements.isEmpty else { throw Problem.empty }
        for line in statements {
            guard let verb = parse(line) else {
                throw Problem.unparsable(line: line)
            }
            guard Self.permittedVerbs.contains(verb) else {
                throw Problem.changesWhatIsShown(line: line, verb: verb)
            }
        }
    }

    /// How a figure's provenance records that a sheet was used.
    ///
    /// Name AND version: two panels made six months apart under "the Elora
    /// style" are not necessarily the same look, and a reader comparing them
    /// has no other way to find out.
    public var provenanceLine: String {
        let who = publisher.map { " · \($0)" } ?? ""
        return "style sheet \(name) \(version)\(who)"
    }
}
