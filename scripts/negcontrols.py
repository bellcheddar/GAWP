#!/usr/bin/env python3
"""Negative controls for the 2026-12-18 tranche, applied as ONE batch.

Reverting each cause on its own costs eight builds at ~150 s each, which is
how a negative control gets skipped. Reverting all eight at once costs one
build: if every named test goes red together, every guard is live. A guard
that stays GREEN is the finding, and only then is it worth isolating.

    python3 -I negcontrols.py apply     # revert the eight causes
    python3 -I negcontrols.py restore   # put them back

Each entry names the test that MUST fail once its cause is reverted. If a
test here passes with its cause gone, the test is measuring something else.

**TWO WAYS THIS SCRIPT ITSELF REPORTED A FALSE PASS, both on 2026-12-18.**

1. It patched the WRONG `case "without":`. `ParserClauses` has two — one in
   `filterHead`, matching entity names, one in `modifierHead`, matching
   decorations — and inserting `filterHead() == nil` into the first makes
   `filterHead` call itself. The Style bundle died with SIGBUS after 638
   lines, no trap message, and `swift test` reported "Some test targets
   reported failures" with ZERO issues recorded. A control that crashes the
   bundle is not a control that fails a test: from a distance it reads as
   success, and it hides every other control in the same batch.

2. It reverted the legend decimals to `Int(-log10(step)).magnitude`, which
   is what the FIX's own comment quoted. `git show HEAD` has
   `step < 1 ? max(0, ...) : 0`. The first version therefore reproduced a
   different bug and failed a test the real history does not.

So: take the "before" text from `git show HEAD:<file>`, never from a
comment, and read the per-bundle log for the named test rather than
trusting the exit code.
"""
import sys, subprocess, pathlib

ROOT = pathlib.Path("/Users/dellboy/Documents/Vibe_Coding/GAWP")

# (file, text-now, text-before, test that must then fail)
CONTROLS = [
    ("Sources/GAWPGrammar/AST.swift",
     'case .water: return "the water"', 'case .water: return "water"',
     "GrammarTests/StyleArticleTests, LexerTests, CountTests, MigrateTests"),

    ("Sources/GAWPGrammar/Parser.swift",
     "np.postFilters = stopAtFilters\n",
     "np.postFilters = stopAtFilters || entity == .pocket || entity == .interface\n",
     "GrammarTests/VocabularyMatrixTests.derivedNounsAgreeAboutScope"),

    ("Sources/GAWPGrammar/Parser.swift",
     "        let name = try consumeName()\n        let filters = try parseFilters()\n        return try conjoin(.literal(name, filters: filters))",
     "        return try conjoin(.literal(try consumeName(), filters: []))",
     "DataTests/ScopedSelectionTests.aNameTakesAScope"),

    ("Sources/GAWPData/SelectionEngine.swift",
     "if let object = statement.object, let scoped = try? resolve(object) {",
     "if let np = statement.object?.nounPhrase, let scoped = try? resolve(np) {",
     "DataTests/ScopedSelectionTests.freezeFollowsTheScope"),

    ("Sources/GAWPGrammar/ParserClauses.swift",
     "            guard let n = peek(1) else { return nil }\n            return Vocab.decorations.contains(where: {",
     "            guard filterHead() == nil, let n = peek(1) else { return nil }\n            return Vocab.decorations.contains(where: {",
     "StyleTests/MenuCatalogueTests (×2), CartoonOptionMenuTests, MaterialVocabularyTests"),

    ("Sources/GAWPData/BurialDepth.swift",
     "out[i] = ((hi - contacts[ri]) - lo) / span",
     "out[i] = hi - contacts[ri]",
     "StyleTests/RampTests.legendTicksAreDistinct (via Ramps.flexibility's domain)"),

    ("Sources/GAWPStyle/Ramp.swift",
     "let decimals = max(0, -exponent + (nice == 2.5 ? 1 : 0))",
     "let decimals = step < 1 ? max(0, Int(-log10(step)).magnitude) : 0",
     "StyleTests/RampTests.legendTicksAreDistinct"),

    ("Sources/GAWPData/SelectionEngine.swift",
     "guard let support = effectiveDensitySupport else {",
     "guard let support = densitySupport else {",
     "DataTests/ValidationColouringTests.theSelectionIsWired"),
]


def apply(reverse=False):
    bad = 0
    for path, now, before, test in CONTROLS:
        f = ROOT / path
        s = f.read_text()
        frm, to = (before, now) if reverse else (now, before)
        n = s.count(frm)
        if n != 1:
            print(f"NOT APPLIED  {path}: anchor appears {n}× — {test}")
            bad += 1
            continue
        f.write_text(s.replace(frm, to, 1))
        print(f"{'restored' if reverse else 'reverted'}  {path}\n          must then fail: {test}")
    return bad


if __name__ == "__main__":
    mode = sys.argv[1] if len(sys.argv) > 1 else "apply"
    sys.exit(1 if apply(reverse=(mode == "restore")) else 0)
