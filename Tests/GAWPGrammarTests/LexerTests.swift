import Testing
@testable import GAWPGrammar

/// GRAMMAR.md §2 — abbreviate on input, prose on output. §4 locale.
@Suite("Lexer · abbreviation, units, locale")
struct LexerTests {

    @Test("the headline abbreviation case from GRAMMAR.md §2")
    func headline() throws {
        #expect(try Canon.statement("h wat >5 of lig")
                == "hide the water more than 5 Å from the ligand")
    }

    @Test("unit canonicalisation", arguments: [
        ("hide water more than 5A from the ligand",         "5 Å"),
        ("hide water more than 5 ang from the ligand",      "5 Å"),
        ("hide water more than 5 angstroms from the ligand","5 Å"),
        ("hide water more than 4.5Å from the ligand",       "4.5 Å"),
    ])
    func units(_ input: String, _ expected: String) throws {
        #expect(try Canon.statement(input).contains(expected))
    }

    @Test("verb abbreviations", arguments: [
        ("h water", "hide the water"), ("s water", "show the water"),
        ("sel water", "select the water"),
        ("col water in red", "colour the water in red"),
    ])
    func verbAbbrev(_ input: String, _ expected: String) throws {
        #expect(try Canon.statement(input).hasPrefix(expected))
    }

    @Test("entity abbreviations and plurals", arguments: [
        ("hide wat", "water"), ("hide waters", "water"),
        ("hide hydro", "hydrogens"), ("hide h2o", "water"),
        ("show lig as sticks", "the ligand"), ("show sc as sticks", "sidechains"),
    ])
    func entityAbbrev(_ input: String, _ expected: String) throws {
        #expect(try Canon.statement(input).contains(expected))
    }

    @Test("en-GB is the default canonical spelling")
    func localeGB() throws {
        #expect(try Canon.statement("color water in gray 80%", locale: .enGB)
                == "colour the water in grey 80%")
    }

    @Test("en-US canonicalises the other way")
    func localeUS() throws {
        #expect(try Canon.statement("colour water in grey 80%", locale: .enUS)
                == "color the water in gray 80%")
    }

    @Test("both spellings always parse")
    func bothParse() throws {
        _ = try Canon.statement("colour water in red")
        _ = try Canon.statement("color water in red")
        _ = try Canon.statement("select residues in the centre")
        _ = try Canon.statement("select residues in the center")
    }

    @Test("leading articles are stripped on parse")
    func articles() throws {
        let a = try Canon.statement("show chain A of mutant as cartoon")
        let b = try Canon.statement("show chain A of the mutant as cartoon")
        #expect(a == b)
    }

    @Test("unknown words are rejected, not guessed")
    func unknownWord() {
        #expect(throws: GrammarError.self) {
            _ = try Canon.statement("flurble the water")
        }
    }
}
