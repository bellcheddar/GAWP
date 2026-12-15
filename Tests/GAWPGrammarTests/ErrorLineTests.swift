import Testing
@testable import GAWPGrammar

/// **THE READER GOT NEITHER THE LINE NOR THE REASON.**
///
/// Opening a six-line script with one bad statement said *"… is not a
/// valid GAWP script"* and nothing else: `openScript` wrote `try?`, and
/// the grammar's own error named the word but never the line.
@Suite("a script error says which line")
struct ErrorLineTests {

    static let script = """
    open 1bl8
    show the protein as cartoon
    show residue K 403 as spheres
    zoom the view to 40 angstroms
    """

    @Test("the error names the line and quotes it")
    func namesTheLine() throws {
        do {
            _ = try Script.parse(Self.script)
            Issue.record("the script parsed, so this measures nothing")
        } catch let e as GrammarError {
            let said = e.description
            let why = "a four-line script with its third line bad "
                + "reported \"\(said)\", which does not say line 3"
            #expect(said.contains("Line 3"), "\(why)")
            let quoted = "and it does not quote the line either: \"\(said)\""
            #expect(said.contains("show residue K 403 as spheres"),
                    "\(quoted)")
            let reason = "and it lost the reason: \"\(said)\""
            #expect(said.contains("Expected end of statement"), "\(reason)")
        }
    }

    /// **THE CONTROL.** Wrapping everything would make every one-statement
    /// error say "Line 1", which is noise where there is only one line —
    /// and `Continuations` reads these to decide whether a half-typed
    /// phrase is still worth completing.
    @Test("a single statement is not wrapped")
    func singleStatementIsBare() {
        do {
            _ = try Canon.parse("show residue K 403 as spheres")
            Issue.record("it parsed, so this measures nothing")
        } catch let e as GrammarError {
            if case .onLine = e {
                let note = "Canon.parse wrapped a lone statement in a "
                    + "line number: " + e.description
                Issue.record("\(note)")
            }
        } catch {
            Issue.record("not a GrammarError: \(error)")
        }
    }

    /// A good script still parses — the wrapping must not swallow success.
    @Test("a sound script is untouched")
    func soundScript() throws {
        let good = """
        open 1bl8
        show the protein as cartoon
        zoom the view to 40 angstroms
        """
        let s = try Script.parse(good)
        let n = s.statements.count
        #expect(n == 3, "a three-statement script parsed to \(n)")
    }
}
