// Task 3.11 — the Script workspace. `INTERFACE.md` §3.
//
// §3: "Left panel: the canonical English script as a stack of cards, one
// statement each. Every line can be disabled, edited in place, or dragged to
// reorder… Frozen bindings are visible, indented under their own line, in
// amber, with version stamps. Provenance is never hidden."
//
// The acceptance criterion is "reorder cannot change meaning (self-contained
// statements)", which `GRAMMAR.md` §7.3 states absolutely:
//
//     "Every script line is self-contained. Reorder, delete, or copy any line
//      and the meaning never changes. PyMOL's sin #6 stays dead."
//
// THAT CLAIM IS TRUE OF THE FORMS §7.3 DISCUSSES AND FALSE OF PRONOUNS, which
// §5.3 explicitly provides. `colour them in red` means whatever the previous
// line selected; move it and it means something else. §7.3 is about `work on`
// being expanded away so no line inherits a hidden scope — a different claim
// from "every possible line is order-independent", and the two are easy to
// conflate because §7.3's wording is unqualified.
//
// So the workspace does not pretend. A statement is `.selfContained` when
// nothing outside it decides what it refers to, and `.dependsOnPrevious` when
// a pronoun does. Reordering a self-contained line is always safe and the
// workspace just does it. Reordering across a dependent line would silently
// change what that line means, so it is REFUSED with the reason, and the fix
// is offered: `call that <name>` turns the pronoun into a name, after which the
// line is self-contained and freely movable. That is exactly what §5.4 says
// `call that` is for.
//
// Refusing beats both alternatives. Reordering anyway changes the figure
// without saying so; resolving the pronoun silently into a residue list
// invents a binding the register owns — and that expansion is where a wrong
// residue enters.

import Foundation
import GAWPGrammar

public struct ScriptWorkspace: Sendable {

    /// One card. §3: "a stack of cards, one statement each".
    public struct Card: Sendable, Identifiable, Equatable {
        public let id: Int
        public var statement: Statement
        /// §3: "Every line can be disabled". A disabled line stays in the file
        /// as a comment so the script remains a complete record.
        public var enabled: Bool
        /// §3: frozen bindings shown indented under their own line, in amber.
        public var bindings: [FreezeBinding] { statement.bindings }

        public var line: String { statement.render() }

        public init(id: Int, statement: Statement, enabled: Bool = true) {
            self.id = id
            self.statement = statement
            self.enabled = enabled
        }
    }

    /// Why a line may or may not be moved.
    public enum Dependency: Sendable, Equatable {
        /// Nothing outside the line decides what it refers to.
        case selfContained
        /// A pronoun: the line means whatever the previous result was.
        case dependsOnPrevious(pronoun: String)
    }

    public enum ReorderError: Error, Equatable {
        /// Moving this line, or moving another line past it, would change what
        /// it refers to. Carries the fix.
        case wouldChangeMeaning(line: String, pronoun: String, remedy: String)
        case noSuchCard(Int)
    }

    public private(set) var cards: [Card] = []
    public var locale: ScriptLocale = .enGB
    /// The model that authored any line here, for the §7 stamp. nil when every
    /// line came from canonical input.
    public var authoredWith: String?
    private var nextID = 0

    public init(locale: ScriptLocale = .enGB, authoredWith: String? = nil) {
        self.locale = locale
        self.authoredWith = authoredWith
    }

    // MARK: dependency analysis

    /// Whether anything outside this statement decides what it refers to.
    ///
    /// Only pronouns do. A noun phrase is defined by the grammar, a name is
    /// resolved against the session, and `work on` is expanded away before a
    /// line is ever written (§7.3) — which is the thing §7.3 is really
    /// asserting.
    public static func dependency(of s: Statement) -> Dependency {
        if case .reference(let r)? = s.object {
            return .dependsOnPrevious(pronoun: r)
        }
        // A pronoun can also appear as a modifier operand, e.g. `align them to
        // 1abc`.
        for m in s.modifiers {
            for op in m.operands where GrammarVocabulary.isPronoun(op) {
                return .dependsOnPrevious(pronoun: op)
            }
        }
        return .selfContained
    }

    public func dependency(ofCard id: Int) -> Dependency? {
        cards.first { $0.id == id }.map { Self.dependency(of: $0.statement) }
    }

    // MARK: editing

    @discardableResult
    public mutating func append(_ s: Statement) -> Int {
        let id = nextID
        nextID += 1
        cards.append(Card(id: id, statement: s))
        return id
    }

    /// **A DRAG'S SENTENCE REPLACES THE LAST ONE, HERE AS IN THE JOURNAL.**
    ///
    /// `SceneState.replaceTrailingCamera` has done this since drags began
    /// writing sentences, and the app called it and nothing else — so a
    /// turn, pan or zoom made with the mouse reached the journal, which the
    /// margin renders, and never reached the CARDS, which are what ⌘S
    /// writes, what the crash copy holds, and what a rebuild replays. The
    /// margin showed `turn the view 30 degrees about y`; the saved file did
    /// not contain it; and any rebuild — an undo, an edit, opening a second
    /// residue — dropped the orientation and snapped the figure back to its
    /// default. Found in fable's end-to-end review, 2026-11-29.
    ///
    /// Same rule as the journal's: walk back over a run of camera
    /// statements and replace the one with this verb, so a hundred drag
    /// events leave one line and not a hundred. Anything else appends.
    @discardableResult
    public mutating func replaceTrailingCamera(_ s: Statement) -> Int? {
        func isCamera(_ v: Verb) -> Bool {
            v == .turn || v == .pan || v == .zoom
        }
        guard isCamera(s.verb) else { return nil }
        var i = cards.count - 1
        while i >= 0, isCamera(cards[i].statement.verb) {
            if cards[i].statement.verb == s.verb {
                cards[i].statement = s
                return cards[i].id
            }
            i -= 1
        }
        return append(s)
    }

    /// §3: "edited in place". Re-parsed, so an edit cannot introduce a line
    /// the grammar would not accept.
    public mutating func edit(_ id: Int, to text: String) throws {
        guard let i = cards.firstIndex(where: { $0.id == id }) else {
            throw ReorderError.noSuchCard(id)
        }
        let parsed = try Canon.parse(text)
        // An edit drops the frozen bindings: they were resolved against the
        // OLD statement, and carrying them over would attach a stale residue
        // list to a different question. Re-freezing is the caller's job.
        cards[i].statement = parsed
    }

    /// **RELEASES THE FROZEN RECORDS FOR ONE SUBJECT, which is what §6's
    /// `re-resolve` is for**, returning the cards it touched.
    ///
    /// The record goes before the new one is computed, deliberately. A card
    /// that states nothing is honest; a card still stating a 2020 residue
    /// list beside a figure drawn from today's is the wrong answer this
    /// whole mechanism exists to prevent, and it is the state the app was
    /// left in — `re-resolve` said "its frozen value is replaced" and
    /// replaced nothing. Re-freezing with today's answer is the caller's
    /// job, because only the caller has the structure.
    ///
    /// Matched on `FrozenRecords.subject`, the same key the pre-pass
    /// collects, so a verb cannot be re-resolved under one spelling and
    /// frozen under another.
    @discardableResult
    public mutating func release(subject: String) -> [Int] {
        let key = subject.lowercased()
        var touched: [Int] = []
        for i in cards.indices where !cards[i].statement.bindings.isEmpty {
            guard FrozenRecords.subject(of: cards[i].statement) == key
            else { continue }
            cards[i].statement.bindings = []
            touched.append(cards[i].id)
        }
        return touched
    }

    /// Puts a freshly computed record on a card, replacing any it holds.
    ///
    /// REPLACED, NOT APPENDED, for the reason `gawp-cli` records at its own
    /// freezing site: appending left the stale record in the script beside
    /// the new one, which is two answers to the same question and worse
    /// than either.
    public mutating func freeze(_ id: Int,
                                to bindings: [FreezeBinding]) throws {
        guard let i = cards.firstIndex(where: { $0.id == id }) else {
            throw ReorderError.noSuchCard(id)
        }
        cards[i].statement.bindings = bindings
    }

    public mutating func setEnabled(_ id: Int, _ on: Bool) throws {
        guard let i = cards.firstIndex(where: { $0.id == id }) else {
            throw ReorderError.noSuchCard(id)
        }
        cards[i].enabled = on
    }

    public mutating func delete(_ id: Int) throws {
        guard let i = cards.firstIndex(where: { $0.id == id }) else {
            throw ReorderError.noSuchCard(id)
        }
        // Deleting a line that a FOLLOWING pronoun depends on changes what
        // that pronoun means, so it is refused for the same reason a reorder
        // is.
        if i + 1 < cards.count,
           case .dependsOnPrevious(let p) = Self.dependency(of: cards[i + 1].statement) {
            throw ReorderError.wouldChangeMeaning(
                line: cards[i + 1].line, pronoun: p,
                remedy: "name the result first: add `call that <name>` after "
                      + "\"\(cards[i].line)\", then refer to it by name")
        }
        cards.remove(at: i)
    }

    // MARK: undo and redo

    /// **UNDO IS TAKING THE LAST LINE BACK OUT, AND REPLAYING.**
    ///
    /// Marc asked for undo on 2026-11-27, having declined it the day before.
    /// There is nothing to invert: §1 makes the SCRIPT the state and §6
    /// promises that replaying a script gives an identical figure, so the
    /// exact undo is "drop the line and replay the rest". An inverse
    /// operation per verb — un-colour, un-hide, un-align — would be
    /// twenty-five chances to be subtly wrong about a figure, and the one
    /// the user could not check.
    ///
    /// The undone statement is returned so the caller can keep it for
    /// `redo`, which this type deliberately does NOT hold: a redo stack is
    /// session state, not script state, and a `ScriptWorkspace` is the
    /// script.
    ///
    /// **A `load` IS REFUSED**, because dropping it would leave a structure
    /// on screen that the script does not name — state with no statement
    /// behind it, which is the one thing §1 forbids outright. Returning nil
    /// rather than throwing: there is nothing wrong with the script, there
    /// is simply nothing further to undo, and the caller says so.
    public mutating func undoLast() -> Statement? {
        guard let card = cards.last(where: { $0.enabled }) else { return nil }
        if card.statement.verb == .load { return nil }
        // Through `delete`, so undo inherits the pronoun check: taking out a
        // line a FOLLOWING line refers to would change what that line means.
        // It cannot fire for the last enabled card today — nothing follows
        // it — and it will the moment undo is called on anything else.
        guard (try? delete(card.id)) != nil else { return nil }
        return card.statement
    }

    /// Whether `undoLast` would do anything, for a menu item that should not
    /// claim it can.
    public var canUndo: Bool {
        guard let card = cards.last(where: { $0.enabled }) else { return false }
        return card.statement.verb != .load
    }

    /// §3: "dragged to reorder".
    ///
    /// Refused when it would change what a pronoun refers to. The check is
    /// symmetric: moving a dependent line is unsafe, and so is moving any line
    /// across one.
    public mutating func move(_ id: Int, to destination: Int) throws {
        guard let from = cards.firstIndex(where: { $0.id == id }) else {
            throw ReorderError.noSuchCard(id)
        }
        let to = max(0, min(destination, cards.count - 1))
        if from == to { return }

        // The moving line itself.
        if case .dependsOnPrevious(let p) = Self.dependency(of: cards[from].statement) {
            throw ReorderError.wouldChangeMeaning(
                line: cards[from].line, pronoun: p,
                remedy: "name what it refers to: add `call that <name>` after "
                      + "the line above it, then use the name here")
        }
        // Any dependent line in the span the move crosses, plus the line
        // immediately after the source, which loses its predecessor.
        let span = from < to ? (from + 1)...to : to...(from - 1)
        var affected = Array(span)
        if from + 1 < cards.count { affected.append(from + 1) }
        for i in affected where i >= 0 && i < cards.count {
            if case .dependsOnPrevious(let p) = Self.dependency(of: cards[i].statement) {
                throw ReorderError.wouldChangeMeaning(
                    line: cards[i].line, pronoun: p,
                    remedy: "name the result it refers to with `call that "
                          + "<name>` and use the name, then this move is safe")
            }
        }
        let card = cards.remove(at: from)
        cards.insert(card, at: to)
    }

    /// Whether the whole script can be reordered freely — true when every line
    /// is self-contained, which is §7.3's claim holding in practice.
    public var isFullyReorderable: Bool {
        cards.allSatisfy { Self.dependency(of: $0.statement) == .selfContained }
    }

    // MARK: panels

    /// §3: "Header shows the count of lines and how many are frozen."
    public struct Header: Sendable, Equatable {
        public let lines: Int
        public let disabled: Int
        public let frozen: Int
        public let reorderable: Bool
    }

    public var header: Header {
        Header(lines: cards.count,
               disabled: cards.filter { !$0.enabled }.count,
               frozen: cards.filter { !$0.bindings.isEmpty }.count,
               reorderable: isFullyReorderable)
    }

    /// §3 and `GRAMMAR.md` §6: the required "everything frozen in this script"
    /// surface. Provenance is never hidden, so this lists every binding with
    /// the line that produced it.
    public struct FrozenEntry: Sendable, Equatable {
        public let line: String
        public let binding: FreezeBinding
    }

    public var everythingFrozen: [FrozenEntry] {
        cards.flatMap { card in
            card.bindings.map { FrozenEntry(line: card.line, binding: $0) }
        }
    }

    // MARK: output

    /// The `.gawp` file. A disabled line is written as a comment, so the file
    /// stays a complete record of the session rather than quietly losing what
    /// was turned off.
    public func text() -> String {
        var out = [ScriptStamp(locale: locale, authoredWith: authoredWith).render()]
        for card in cards {
            let rendered = card.statement.render(locale: locale)
            out.append(card.enabled ? rendered : "# off: " + rendered)
            for b in card.bindings {
                out.append("  " + b.render())
            }
        }
        return out.joined(separator: "\n")
    }

    /// Only the lines that would actually run.
    public var activeStatements: [Statement] {
        cards.filter(\.enabled).map(\.statement)
    }
}
