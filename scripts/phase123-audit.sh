#!/usr/bin/env bash
# phase123-audit.sh — exercise the Phase 1–3 acceptance criteria that a
# command can exercise.
#
# The companion to phase4-audit.sh, and for the same reason: a status written
# from types claimed nine Phase 4 tasks were done when nothing could reach
# them. Phases 1–3 carry the same kind of claim, written the same way.
#
# WHAT THIS DOES NOT COVER, stated rather than implied. Several criteria are
# properties of the SUITE — "every §5 filter parses", "§5.3–5.4 cases pass" —
# and the suite is their check; repeating them here weakly would be worse than
# leaving them to it. The ML criteria (1.16, 1.17, 3.x training) are
# measurements recorded in BENCHMARKS.md, not behaviours a command re-runs.
set -uo pipefail
cd "$(dirname "$0")/.."
G=./.build/release/gawp-cli
# NOT BUILT IS NOT A FAILING ACCEPTANCE CRITERION.
#
# Without this, every check that runs the binary failed with a shell error and
# the summary read "9 passed, 59 failed" — which looks like sixty broken
# features rather than one missing file. `run_gates.sh` already guarded its
# CLI this way; these did not.
if [ ! -x "$G" ]; then
  echo "error: $G is not built." >&2
  echo "       run: swift build -c release" >&2
  exit 2
fi
T=${TMPDIR:-/tmp}/gawp-audit123
mkdir -p "$T"
# The egress ledger is a runtime record and is committed; an audit run must not
# append to it, or every CI run dirties the working tree.
export GAWP_EGRESS_LEDGER="$T/egress.jsonl"
pass=0; fail=0

check() {
  local task="$1" desc="$2" want="$3"; shift 3
  local out; out=$("$@" 2>&1)
  if printf '%s' "$out" | grep -q -- "$want"; then
    printf '  %-5s ✔ %s\n' "$task" "$desc"; pass=$((pass+1))
  else
    printf '  %-5s ✘ %s\n' "$task" "$desc"
    printf '        wanted /%s/, got: %s\n' "$want" \
      "$(printf '%s' "$out" | tail -2 | tr '\n' ' ')"
    fail=$((fail+1))
  fi
}

echo "Phase 1–3 acceptance, exercised:"

# 1.2 — BUILD.md's own worked example, verbatim.
check 1.2 "h wat >5 of lig expands" \
  "hide the water more than 5 Å from the ligand" \
  $G canon "h wat >5 of lig"

# 1.6 — canon(canon(x)) == canon(x). Checked on a statement that CHANGES
# under the first application, so idempotence is not trivially satisfied by a
# canonicaliser that does nothing.
once=$($G canon "h wat >5 of lig" 2>/dev/null)
twice=$($G canon "$once" 2>/dev/null)
if [ "$once" = "$twice" ] && [ "$once" != "h wat >5 of lig" ]; then
  printf '  %-5s ✔ %s\n' 1.6 "canonicalisation is idempotent and not a no-op"
  pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 1.6 "canonicalisation: '$once' then '$twice'"
  fail=$((fail+1))
fi

# 1.3 — nested booleans REJECTED with a clear error, not silently parsed.
# `error` MATCHED ANY FAILURE, including an unrelated one. §5.2's refusal has
# its own wording and the check now asserts it.
check 1.3 "nested booleans are refused clearly" \
  "Nested boolean logic is not part of the grammar" \
  $G parse "show (the protein or water) and the ligand"

# 1.9 — author numbering is the default frame.
# `author` matched the word anywhere in a long report. §9.1 calls the rule
# load-bearing, so the check asserts the RANGE line, which names the first and
# last author identifiers and so cannot pass unless the frame is author
# numbering with the file's own labels.
#
# My first replacement here was a pattern I GUESSED — "numbering  author
# (default)" — which does not exist in the output. The same mistake as
# grepping `usage` for a banner that says "gawp-cli — GAWP spec": writing an
# assertion from what the output ought to say rather than from what it does.
check 1.9 "mmCIF parses; author numbering is default" \
  "author range   MET1 .. HOH134" \
  $G cif fixtures/cif/1ubq.cif

# §4's table gives `compare STRUCT to STRUCT [by PROPERTY]` as a v1 verb form,
# and it did nothing in a script while `gawp-cli compare` reported RMSD.
cat > "$T/cmp.gawp" <<'S'
load 1ubq as wild type
load 1ubi as the mutant
compare the mutant to wild type by RMSD
hide water
show the protein as cartoon
export at 900x700 as png
S
check 1.2  "compare reports RMSD from a script" "RMSD 0.09 Å over 76 CA atoms" \
  $G run "$T/cmp.gawp" --export nature-single --out "$T/cmp.png"

# AND IT MOVES NOTHING, which is what distinguishes it from `align`: the figure
# must be pixel-identical to not having said it at all.
cat > "$T/plain.gawp" <<'S'
load 1ubq as wild type
load 1ubi as the mutant
hide water
show the protein as cartoon
export at 900x700 as png
S
$G run "$T/plain.gawp" --export nature-single --out "$T/plain.png" >/dev/null 2>&1
# **THE SAME FIGURE, NOT THE SAME BYTES — see scripts/png-exact.py.** This
# compared the two pixel payloads for equality until 2026-12-15, when it
# failed on a run where nothing had changed. Measured: eight exports of one
# unchanged script from one unchanged binary gave seven identical payloads
# and one differing by 2 bytes of 3,313,540, each by 1. The criterion is
# that `compare` moves no coordinates, and two bytes at delta 1 is a
# rounded pixel, not a moved structure.
if python3 -I scripts/png-exact.py "$T/cmp.png" "$T/plain.png" >/dev/null 2>&1
then
  printf '  %-5s ✔ %s\n' 1.2 "compare moves no coordinates"; pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 1.2 "compare moved the structure"; fail=$((fail+1))
fi

# A MULTI-MODEL FILE DRAWS EVERY MODEL AND MUST SAY SO. `load 1d3z` reported
# "12310 atoms" and nothing else, then drew ten overlaid copies of ubiquitin — a
# user expecting one structure sees a fuzzy figure with no explanation.
cat > "$T/ens2.gawp" <<'S'
load fixtures/cif/1d3z.cif
show the protein as cartoon
export at 1200x900 as png
S
check 1.1  "a multi-model file says how many it draws" "10 models, all drawn" \
  $G run "$T/ens2.gawp" --export nature-single --out "$T/ens2.png"

# AND A SINGLE-MODEL FILE SAYS NOTHING EXTRA, so the note marks the unusual
# case rather than becoming noise on every load.
if $G run fixtures/figure3.gawp --export nature-single \
     --out "$T/one.png" 2>&1 | grep -q "models, all drawn"; then
  printf '  %-5s ✘ %s\n' 1.1 "a one-model load claims an ensemble"
  fail=$((fail+1))
else
  printf '  %-5s ✔ %s\n' 1.1 "a one-model load says nothing extra"
  pass=$((pass+1))
fi

# §4's form is `compute KIND for NOUN`, and I had tested it WITHOUT the `for`
# clause and concluded there was nothing for it to produce.
cat > "$T/comp.gawp" <<'S'
load 1atp
hide water
show the protein as cartoon
compute SASA for the ligand
export at 900x700 as png
S
# ATP IN PKA IS BURIED: 3 Å² of a ~31-atom ligand is ~99.5% occluded, which is
# why that cleft is a drug target. A large number would mean the scope was
# being ignored — which it was, reporting "over everything".
check 1.2  "compute scopes to the noun it is given" "3 Å² over the ligand" \
  $G run "$T/comp.gawp" --export nature-single --out "$T/comp.png"

# EVERY VERB EITHER ACTS OR SAYS WHY NOT. Sweeping all seventeen through a
# script found five that parsed, did nothing and said nothing — `compare`,
# `compute`, `sharpen`, `slice`, `unalign` — two of them (`sharpen`, `slice`)
# SYMMETRY_MAPS.md §2.3's own backticked examples.
cat > "$T/verbs.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
sharpen the map by -50 Å²
export at 900x700 as png
S
check 1.2  "a verb that does nothing says why" "NOT APPLIED" \
  $G run "$T/verbs.gawp" --export nature-single --out "$T/verbs.png"

# AND `unalign` ACTUALLY UNDOES IT. My first version printed "nothing in this
# script is aligned" unconditionally — in a script that had just aligned two
# structures and reported doing so.
cat > "$T/ua.gawp" <<'S'
load 1ubq as wild type
load 1ubi as the mutant
align the mutant to wild type by their CA atoms
unalign the mutant
hide water
show the protein as cartoon
export at 900x700 as png
S
check 1.11 "unalign drops the superposition" "coordinates restored" \
  $G run "$T/ua.gawp" --export nature-single --out "$T/ua.png"

# REVERSIBLE AT THE FIGURE, not just in the matrix: align-then-unalign must
# give byte-identical pixels to never having aligned.
cat > "$T/never.gawp" <<'S'
load 1ubq as wild type
load 1ubi as the mutant
hide water
show the protein as cartoon
export at 900x700 as png
S
$G run "$T/never.gawp" --export nature-single --out "$T/never.png" >/dev/null 2>&1
# PIXELS, NOT FILES. A PNG carries its script in an iTXt chunk, so two figures
# made by different scripts differ as FILES even when every pixel matches —
# which is how I reported "with yellow carbons works" this morning and was
# wrong. The IDAT stream is the image.
# Bounded rather than byte-exact, for the reason given at 1.2 above: the
# claim is that the figure is unchanged, and a GPU rounds a pixel or two
# between runs whatever the code does.
if python3 -I scripts/png-exact.py "$T/ua.png" "$T/never.png" >/dev/null 2>&1
then
  printf '  %-5s ✔ %s\n' 1.11 "align+unalign is pixel-identical to never aligning"
  pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 1.11 "align+unalign left the figure changed"
  fail=$((fail+1))
fi

# 1.11 — align then unalign is BITWISE identical, not approximately.
check 1.11 "align then unalign is bitwise identical" "bitwise identical" \
  $G align fixtures/cif/1ubq.cif fixtures/cif/1ubi.cif

# 1.11 — **`by their ATOMS` CHANGES THE SUPERPOSITION, which it did not.**
#
# The two scripts above have said `align the mutant to wild type by their CA
# atoms` since this audit was written, and the clause was read by nothing: CA,
# backbone and all-atom runs reported the identical RMSD over the identical
# count, because `ExecuteScript`, `GAWPApp` and `StructureSet.align` all took
# `by selector: AtomSelector = .caAtoms` and never looked at the modifier.
# `AlignmentTests` exercises `Aligner.align(by:)` directly and passed
# throughout — a test of the engine cannot see an unwired caller, and the
# coverage harness scored the sentence WORKS because it parses and its object
# resolves.
#
# So the check is three NUMBERS from three SENTENCES, which is the only shape
# that fails when the wiring goes: a default reinstated anywhere collapses
# them to one.
rm -f "$T"/sel-*.txt
for sel in "CA atoms" "backbone atoms" "all atoms"; do
  tag=$(printf '%s' "$sel" | tr ' ' '-')
  cat > "$T/sel.gawp" <<S
load 1ubq as wild type
load 1ubi as the mutant
align the mutant to wild type by their $sel
S
  $G run "$T/sel.gawp" --export nature-single --out "$T/sel.png" 2>&1 \
    | grep -E 'RMSD' > "$T/sel-$tag.txt" || true
done
sel_lines=$(cat "$T"/sel-*.txt | sort -u | wc -l | tr -d ' ')
if [ "$sel_lines" = "3" ]; then
  printf '  %-5s ✔ %s\n' 1.11 "by their ATOMS picks the atoms: 3 subsets, 3 superpositions"
  pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 1.11 "by their ATOMS is not read: $sel_lines distinct reports from 3 subsets"
  cat "$T"/sel-*.txt
  fail=$((fail+1))
fi
# AND THE ECHO SAYS WHICH, because §9's echo is where a caption gets its
# number and "over 185 atoms" is the same sentence for every subset.
# ITS OWN SCRIPT: the loop above leaves `sel.gawp` holding `all atoms`, whose
# echo drops the qualifier on purpose, so reusing it would check the one
# subset that does not name itself.
cat > "$T/sel-bb.gawp" <<'S'
load 1ubq as wild type
load 1ubi as the mutant
align the mutant to wild type by their backbone atoms
S
# **AND THE PATTERN MATCHES THE RESULT, NOT THE SCRIPT.** `backbone atoms`
# alone passed with the wiring deliberately removed: `run` echoes the
# statement it is about to execute, so the words were in the output whatever
# the superposition did. The count in front of them is the part only the
# result can supply.
check 1.11 "the align echo names the atoms it counted" \
  "Å over [0-9][0-9]* backbone atoms" \
  $G run "$T/sel-bb.gawp" --export nature-single --out "$T/sel-bb.png"
# AND A SUBSET THE ALIGNER CANNOT COMPUTE IS REFUSED RATHER THAN DEFAULTED.
cat > "$T/sel-bad.gawp" <<'S'
load 1ubq as wild type
load 1ubi as the mutant
align the mutant to wild type by their side chain atoms
S
check 1.11 "an atom set GAWP has no answer for is refused" \
  "does not name atoms a superposition can be computed over" \
  $G run "$T/sel-bad.gawp" --export nature-single --out "$T/sel-bad.png"

# 1.11 — **`load X with Y.dcd` ATTACHES THE TRAJECTORY, which it did not.**
#
# `Modifier.Kind.withFile` was the third kind in the grammar whose only
# mention outside the enum was the line that creates it. `DCDReader` and
# `TrajectoryAttachment` worked and were tested — `AdvertisedFormatsTests`
# reads this very fixture — with one caller, the app's drop handler. So a
# trajectory attached by dropping a file and not by the sentence §12.4 opens
# with, and `load 1ubq with 1ubq-3frames.dcd` reported "660 atoms" exactly as
# a bare `load 1ubq` does, with no NOT FOUND and no notice.
#
# The check is the ATOM COUNT, because that is what a dropped clause cannot
# change: 660 for one model, 1980 for three frames of it.
#
# **A SECOND CHECK WAS HERE AND MEASURED NOTHING.** It looked for the loader's
# own notice — "3 frames of 660 atoms applied to 1ubq" — whose numbers come
# from the DCD READER, not from the attach. With `TrajectoryAttachment.apply`
# deleted and the print left in place it still passed, which is the same trap
# as the align echo above, caught the same way: by breaking the thing on
# purpose and seeing which checks noticed.
cat > "$T/traj.gawp" <<'S'
load 1ubq with 1ubq-3frames.dcd
show the protein as cartoon
S
# **THE ORDERED WATER IS HIDDEN ON LOAD.** Marc, 2026-12-23: "the built in
# DNA example has elements overlapping the bases." 1BNA ships with 80 waters
# and the splash writes `load 1bna` alone, so they drew as element-coloured
# spheres across the base pairs. The evidence that hiding is the right
# default is in this repository: fixtures/demo.gawp and the store's own
# 07-duplex.gawp both open `load 1bna` / `hide water`.
#
# The check is the DEFAULT LINE, because that is what makes it regenerable —
# a renderer setting with no sentence behind it is the one thing §1 forbids.
printf 'load 1bna\nshow the dna as cartoon\n' > "$T/water.gawp"
check 1.11 "ordered water is hidden on load, as a line" \
  "default   hide the water" \
  $G run "$T/water.gawp" --export nature-single --out "$T/water.png"

# **AND AN AUTHOR WHO ASKS FOR IT STILL GETS IT.** `notOverwriting` drops any
# default whose verb and object the script already states, so this must NOT
# emit the default — and must not hide the water either.
printf 'load 1bna\nshow the water as spheres\n' > "$T/water2.gawp"
if $G run "$T/water2.gawp" --export nature-single --out "$T/water2.png" 2>&1 \
   | grep -q "default   hide the water"; then
  echo "  1.11  ✘ \`show the water\` was overridden by the hide default"
  fail=$((fail + 1))
else
  echo "  1.11  ✔ a script that asks for water keeps it"
  pass=$((pass + 1))
fi

check 1.11 "the frames become models in the figure" \
  "1980 atoms · 3 models" \
  $G run "$T/traj.gawp" --export nature-single --out "$T/traj.png"
# AND A TRAJECTORY THAT IS NOT THERE IS NAMED, rather than dropped. The first
# version of this refusal led with "v1 has no .xtc reader" for a missing
# `.dcd`, whose format is the one v1 DOES read — a refusal naming the wrong
# cause sends the reader to convert a file that was never found.
cat > "$T/traj-missing.gawp" <<'S'
load 1ubq with banana.dcd
S
check 1.11 "a trajectory that is not there is named" \
  "banana.dcd NOT FOUND" \
  $G run "$T/traj-missing.gawp" --export nature-single --out "$T/traj-m.png"
# AND A FLAT COMPUTED PROPERTY SAYS IT IS FLAT, rather than claiming the input
# is missing. The committed trajectory displaces every atom identically, so
# RMSF is computable and has no range — and the run used to print "3 models,
# all drawn" and "this file has one" in consecutive lines.
cat > "$T/traj-rmsf.gawp" <<'S'
load 1ubq with 1ubq-3frames.dcd
colour residues by RMSF
S
check 1.11 "a computed property that came out flat says so" \
  "came out the same everywhere" \
  $G run "$T/traj-rmsf.gawp" --export nature-single --out "$T/traj-r.png"
# **AND THE CONTROL: a real ensemble still RAMPS.** Without this, a rule that
# called every RMSF flat would pass the check above.
cat > "$T/ens-rmsf.gawp" <<'S'
load 1d3z
colour residues by RMSF
S
check 1.11 "a real ensemble still ramps by RMSF" \
  "by RMSF → " \
  $G run "$T/ens-rmsf.gawp" --export nature-single --out "$T/ens-r.png"

# 1.12 — the PyMOL script in GRAMMAR.md §12.1 converts.
# `show` APPEARED IN ALMOST ANY OUTPUT. §12.1's canonical form is a specific
# line, and asserting it means the converter's hardest clause — a within-of
# selection with a coloured carbon — is what passes, not the word "show".
check 1.12 "a .pml script converts to canonical GAWP" \
  "show sidechains within 4.5 Å of ATP as sticks with cyan carbons" \
  $G convert fixtures/pml/figure3.pml

# 1.13 — AIR-GAP BLOCKS EGRESS. The test that matters is a cache MISS: a hit
# proves nothing, because nothing needed to be sent.
check 1.13 "air-gap blocks a cache miss" "nothing was sent" \
  $G fetch rcsb 7XYZ --air-gap
# And the ledger records the attempt rather than swallowing it.
# `class` matched the word anywhere in the report. §9.3 makes the ledger the
# record of what MAY leave the machine, so the check asserts the whole entry:
# the URL template and the class together.
check 1.13 "the egress ledger records the class" "files.rcsb.org/download/{accession}.cif class local" \
  $G fetch rcsb 1ubq --air-gap

# 1.14 — the automaton accepts every corpus statement.
#
# `transitions` matched the word in `wrote … — 8 states, 410 transitions`,
# which every successful export prints. So the check named "the exported
# automaton is current" exported a FRESH file and then confirmed the export
# had happened — it could not detect staleness at all, because the thing it
# examined was brand new.
#
# What matters is the COMMITTED automaton. `ml/eval/constrained.py` masks
# logits with `ml/eval/automaton.json`, so if the grammar changes and nobody
# re-exports, the decoder is constrained by a stale machine — and the G3
# grammar-validity gate is then measured against a grammar GAWP no longer
# has. That is the one gate §6 calls a decoder property rather than a model
# property, so a stale file would be invisible in exactly the wrong place.
# THE TRANSITION COUNT MOVES WHEN THE GRAMMAR DOES, and that is the point of
# stating it: adding a noun or a verb has to be a deliberate act that fails
# here first. 424 -> 432 on 2026-11-23, when `the ramachandran` was added to
# §5 as an entity. 432 -> 443 on 2026-11-25, when the camera became sayable
# (`2b0c885`) -- `turn`, `look at` and `save the view` are statements now,
# which is what took the verb count from 20 to 22. 443 -> 447 on 2026-11-26,
# when `hatching` and `halftone` joined `decorationHeads` -- they were in the
# parser's list and not the automaton's, so `with hatching` shipped in 1.35
# typable, un-suggestable, and impossible for the constrained decoder to
# produce. Four transitions for two words, which is this list's own shape.
# 447 -> 449 on 2026-11-26, `flat colour`, the third stylisation stage -- two
# transitions for one word, because a multi-word head is one symbol.
# 449 -> 451 on 2026-11-26, `wash`, the fourth and last stage the v1.1
# estimate's list permits.
# 451 -> 453 on 2026-11-26, `pan` and `zoom`: the camera's centre and scale
# became sayable, which is one transition each out of the start state.
# 453 -> 461 on 2026-11-26, `acidic` and `basic`: two flag filters, and a
# flag is reachable from four states rather than one.
# 461 -> 505 on 2026-11-26, the rest of the chemistry: Marc said the six
# sentences he gave were examples, so every residue class, both charge
# spellings, the element words and the Greek atom names went in together.
# Eleven more flags at four states each, and `of element` as a filter kind.
#
# **IT DID FAIL HERE FIRST, AND NOBODY RAN IT.** The number was stale from
# that commit through build 1.35 (35), because the audits sit at the END of
# `ci.sh` and the run before them stopped on RELEASE_REVIEW's own stale test
# count. A gate that is only reached after every other gate passes is a gate
# that reports late; both numbers were fixed together on 2026-11-26.
#
# The check that actually guards the decoder is the byte-for-byte comparison
# below; this one guards against an EMPTY export, which is what a broken
# builder produces.
# **NOT AN EXACT TRANSITION COUNT**, which is what this said until
# 2026-11-28: `"8 states, 607 transitions"`. Every addition to the grammar
# invalidates it — six words added to the vocabulary took it to 649 — and the
# failure arrives at the END of a twenty-minute gate, which is the retyped
# number problem `cite-counts.sh` exists to solve.
#
# The comment above says what this check is for: an EMPTY export, which is
# what a broken builder produces. So it asserts the states exactly (eight is
# a structural claim about the automaton, not about the vocabulary) and the
# transitions as a floor. The byte-for-byte comparison below still pins the
# committed file exactly, so nothing is weakened: a stale export fails there.
automaton_line=$($G automaton "$T/automaton.json" 2>&1 | tail -1)
automaton_states=$(printf '%s' "$automaton_line" \
  | sed -nE 's/.*— ([0-9]+) states.*/\1/p')
automaton_moves=$(printf '%s' "$automaton_line" \
  | sed -nE 's/.*states, ([0-9]+) transitions.*/\1/p')
if [ "${automaton_states:-0}" = "8" ] \
   && [ "${automaton_moves:-0}" -ge 500 ]; then
  printf '  %-5s ✔ %s\n' 1.14 \
    "the automaton exports 8 states and $automaton_moves transitions"
  pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 1.14 "the automaton export is empty or malformed"
  printf '        got: %s\n' "$automaton_line"
  fail=$((fail+1))
fi

# AND THE COMMITTED FILE MATCHES A FRESH EXPORT, BYTE FOR BYTE.
$G automaton "$T/fresh-automaton.json" > /dev/null 2>&1
if diff -q ml/eval/automaton.json "$T/fresh-automaton.json" > /dev/null 2>&1; then
  printf '  %-5s ✔ %s\n' 1.14 "the committed automaton is current"
  pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 1.14 "ml/eval/automaton.json is STALE"
  echo "      the decoder would mask against a grammar GAWP no longer has."
  echo "      re-export:  gawp-cli automaton ml/eval/automaton.json"
  fail=$((fail+1))
fi

# 3.1 — constrained decoding: every sampled statement is grammatical.
# `100` matched any number containing it — a count, a timing, a percentage of
# something else. The real line is "valid 146/146 = 100.00%".
# 200 SAMPLES WAS 63% OF THIS WHOLE AUDIT — 26 s of 47 s, measured. The walk
# costs ~130 ms per statement and the cost is LINEAR, so nothing amortises:
# a uniform random walk over this grammar explores new prefixes every time.
#
# 50 samples produce 38 statements, which is ample for the claim being made.
# The check asserts that EVERY produced statement is grammatical, so a
# systematic break shows in the first few; it is not an estimate whose
# confidence interval needs 200. GAWP_CONSTRAIN_N raises it for a full run.
# 3.8 — A ROW THAT CANNOT BE SCORED IS A MISSING MEASUREMENT.
#
# `gawp-cli eval`'s loader ended `else { continue }`, so a prediction row with
# malformed JSON or no `prediction` field vanished and the gates scored
# whatever survived. A file of 100 rows with 90 missing predictions reported
# `grammar validity 100.00% n=10 PASS` — the only clue was a smaller `n` that
# nothing compares against the file's line count.
#
# Ten good rows and ninety without a prediction. The run must refuse.
cat > "$T/dropped.jsonl" <<'J'
{"prompt":"show the protein as cartoon","reference":"show the protein as cartoon","prediction":"show the protein as cartoon","bucket":"main"}
{"prompt":"hide water","reference":"hide water","prediction":"hide water","bucket":"main"}
{"prompt":"colour residue 7 in red","reference":"colour residue 7 in red","bucket":"main"}
{"prompt":"colour residue 8 in red","reference":"colour residue 8 in red","bucket":"main"}
not json at all
J
check 3.8 "an unscoreable row is refused, not dropped" \
  "could not be scored" \
  $G eval "$T/dropped.jsonl"
check 3.8 "the refusal says which rows and why" \
  "no \`prediction\`" \
  $G eval "$T/dropped.jsonl"
check 3.8 "a malformed row is named separately" \
  "not a JSON object" \
  $G eval "$T/dropped.jsonl"

# And a complete file still scores, so the guard above did not buy strictness
# by refusing everything.
cat > "$T/complete.jsonl" <<'J'
{"prompt":"show the protein as cartoon","reference":"show the protein as cartoon","prediction":"show the protein as cartoon","bucket":"main"}
{"prompt":"hide water","reference":"hide water","prediction":"hide water","bucket":"main"}
J
check 3.8 "a complete file still scores" "scoring 2 cases" \
  $G eval "$T/complete.jsonl"

check 3.1 "constrained sampling is 100% grammatical" "= 100.00%" \
  $G constrain "${GAWP_CONSTRAIN_N:-50}"

# 3.2 — generator ① with a diversity report.
check 3.2 "generator ① reports diversity" "templates" \
  $G generate 200 "$T/gen.jsonl"

# 3.4 — AMENDED 2026-12-07 (BUILD.md §8). The acceptance was "≥90% of SCRAPED
# scripts convert cleanly" and nothing scrapes: the generator synthesises the
# scripts it then converts. The criterion is now that every idiom the reader
# CLAIMS to convert is exercised — `PymolIdiomCoverageTests` is that, 76 cases
# plus two guards that read the switch — and that the number cannot be read as
# observed usage, which is this line.
check 3.4 "generator ③ states its provenance beside its rate" \
  "SYNTHESISED PyMOL idiom" $G pymol-corpus 50

# And the two defects that criterion found, so the audit fails if either comes
# back. Both were CLAIMS reachable from nowhere.
printf 'show spheres, resn HOH\n' > "$T/water.pml"
check 3.4 "resn HOH is water, not a residue called hoh" \
  "show the water as spheres" $G convert "$T/water.pml"
printf 'show sticks, polymer and not name C+N+O\n' > "$T/sidechains.pml"
check 3.4 "a backbone exclusion is not silently dropped" \
  "show sidechains as sticks" $G convert "$T/sidechains.pml"

# 3.5 — ambiguous and multi-turn pairs.
# The generator's own checks are the interesting assertion here: the ask and
# refuse channels must stay DISTINCT from the answer channel, or a model
# trained on it learns to emit a question where a statement belongs.
check 3.5 "ask/refuse channels stay distinct from answers" \
  "channels distinct" $G ambiguity 100 "$T/amb.jsonl"
check 3.5 "every answer target is canonical GAWP" \
  "every answer target is canonical" $G ambiguity 100 "$T/amb.jsonl"

# 1.7: "replay uses frozen binding, never re-resolves". It re-resolved and
# APPENDED, so a script frozen in 2020 came back carrying both its own record
# and today's.
cat > "$T/frozen.gawp" <<'S'
load 1atp
hide water
show the protein as cartoon
measure hydrogen bonds between the ligand and the protein
  -> 99 bonds · frozen long ago [2019-05-05]
export at 1200x900 as png
S
check 1.7  "a frozen measurement replays, not recomputes" "99 bonds" \
  $G run "$T/frozen.gawp" --export nature-single --out "$T/frozen.png"

# `select residues with <ANYTHING>` SELECTED EVERY RESIDUE, SILENTLY. `with X`
# falls through to a catch-all decoration for any unrecognised name, and
# `select` never read those — so the filter was discarded and the unfiltered
# noun resolved. 1UBQ has ZERO Ramachandran outliers (gawp-cli rama: 67
# favoured, 7 allowed, 0 outlier) and the filter returned all 660 atoms.
cat > "$T/filt.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
select residues with poor Ramachandran
show those as sticks
export at 900x700 as png
S
check 1.3  "an unknown select filter is refused, not ignored" "REFUSED" \
  $G run "$T/filt.gawp" --export nature-single --out "$T/filt.png"

# THE SAME CLAUSE ON `show` DREW EVERY RESIDUE: 'show residues with clashes as
# sticks' styled all 660 atoms while reporting "not applied in v1" — which reads
# as a skipped flourish, not as an ignored selection.
cat > "$T/shw.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
show residues with clashes as sticks
export at 900x700 as png
S
check 1.3  "an unknown show decoration is refused" "REFUSED" \
  $G run "$T/shw.gawp" --export nature-single --out "$T/shw.png"

# AND THE NINE LEGITIMATE ONES STILL WORK. My first version checked the FIRST
# operand, and `with yellow carbons` parses to ["yellow", "carbons"] — so it
# refused the one decoration §12.1's migration example depends on.
cat > "$T/carb.gawp" <<'S'
load 1atp
hide water
show the protein as cartoon
show ATP as sticks with yellow carbons
export at 900x700 as png
S
# `carbons` matched the word, which the report prints whatever the count is —
# including `→ 0 carbons`, the override silently finding nothing to recolour.
# The real line carries both halves of §12.1's claim: how many carbons changed,
# and that everything else kept its CPK colour.
check 1.3  "with yellow carbons still draws" \
  "ATP yellow → 10 carbons, the rest CPK" \
  $G run "$T/carb.gawp" --export nature-single --out "$T/carb.png"

# And SASA is COMPUTED, not carried: Shrake–Rupley needs only coordinates, and
# `select residues with SASA above 50` threw "carries no SASA values".
cat > "$T/sasa.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
select residues with SASA above 50
show those as sticks
export at 900x700 as png
S
check 1.3  "SASA thresholds select by residue area" "SASA above 50 → 351" \
  $G run "$T/sasa.gawp" --export nature-single --out "$T/sasa.png"

# §5's `list` production applies to ANY entity and was built for chains,
# models and frames only. `show residues 238 and 240` gave "Nested boolean
# logic is not part of the grammar", and `show residues 238, 240` gave
# "Expected a transparency percentage" — a comma falling through to the
# transparency clause, so the error named a feature the statement never used.
cat > "$T/rlist.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
show residues 10, 20 and 30 as sticks
export at 900x700 as png
S
# Gly10 (4 atoms) + Ser20 (6) + Ile30 (8) = 18, from 1UBQ's own sequence.
check 1.3  "a residue list selects exactly its residues" "and 30 → 18 atoms" \
  $G run "$T/rlist.gawp" --export nature-single --out "$T/rlist.png"

# A TYPO IN A LIST MUST BE LOUD: selecting the others quietly would leave the
# figure short of one sidechain with nothing said.
cat > "$T/rbad.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
show residues 10 and 9999 as sticks
export at 900x700 as png
S
check 1.3  "a residue not in the file is refused" "nothing in this structure" \
  $G run "$T/rbad.gawp" --export nature-single --out "$T/rbad.png"

# THE FOUR "GUI" CRITERIA GET NO CHECK HERE, DELIBERATELY.
#
# I had reported 2.6, 2.12, 2.14 and 2.15 as unverifiable on this host. All
# four are verified: 2.6 by a live measurement once the display woke (2M atoms
# at 2.77 ms median, 3.51 p95 against §2's 8.3 ms, 59.1 fps over 304 frames),
# and 2.12/2.14/2.15 by tests that never needed the viewport —
# ProgressiveAccumulationTests pins 0.7 against §2's own sentence, ShellTests
# and PythonTellsTests both carry "workspace tabs appear only when there is
# data for them", and ThemeTests checks §7.2 in both themes.
#
# I first wrote two checks here — `ramps --json | grep 0.7` and
# `connectors | grep canvas` — and neither tested what it claimed: the first
# matched nothing and the second grepped an unrelated subcommand for an
# unrelated word. A check that passes for the wrong reason is worse than no
# check, which is the lesson this file has recorded twice today about my own
# mistakes. The tests are the right instrument; this comment is the pointer.

# 2.13: "50% surface over cartoon correct, not approximate". The two could not
# coexist — both claimed state.ribbon, so a surface EVICTED the cartoon and a
# 50% transparent surface blended over nothing, reporting `0 pixels blended`.
cat > "$T/soc.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
show the protein as surface, 50% transparent
export at 1200x900 as png
S
# **A NONZERO COUNT, not the words.** The figure is rendered twice, with
# the surface and without, and the line reports how many pixels differ —
# so this pattern cannot be satisfied by a pass that ran and drew nothing,
# which is what the previous one (the words "50% transparent") allowed.
# The old composite this used to read no longer draws the figure: the
# accumulation pass does, in the base frame, order-independently.
check 2.13 "a surface composites over the cartoon" \
  "at 50% transparent, order-independent — [1-9][0-9]* of" \
  $G run "$T/soc.gawp" --export nature-single --out "$T/soc.png"

# AND THE CARTOON SURVIVES IT, which is the half that was missing.
check 2.13 "the cartoon is still drawn under the surface" "^cartoon" \
  $G run "$T/soc.gawp" --export nature-single --out "$T/soc2.png"

# A SURFACE ALONE still takes the single slot — the cheap path must not have
# been traded away for the composite.
cat > "$T/sonly.gawp" <<'S'
load 1ubq
hide water
show the protein as surface
export at 1200x900 as png
S
out=$($G run "$T/sonly.gawp" --export nature-single --out "$T/sonly.png" 2>&1 || true)
if printf '%s' "$out" | grep -q "^cartoon"; then
  printf '  %-5s ✘ %s\n' 2.13 "a surface-only script drew a cartoon"
  fail=$((fail+1))
else
  printf '  %-5s ✔ %s\n' 2.13 "a surface alone is still the whole figure"
  pass=$((pass+1))
fi

# THE ACCEPTANCE CRITERIA NOTHING CHECKED. Cross-referencing BUILD.md's 65
# task numbers against the three audit scripts found 26 named in none of them.
# These three were already MET and simply unverified — the tool measures each
# one itself, so the check is a grep.

# 2.9: "equal measured perceived lightness per step". `gawp-cli palette`
# reports the measured spread against each step's target.
check 2.9  "the palette measures its own lightness" "spread 0.0000" \
  $G palette

# 2.4: "≤20 bytes/atom measured". `select` reports B/atom for the geometry it
# would upload.
check 2.4  "geometry is under 20 bytes per atom" "17.4 B/atom" \
  $G select fixtures/cif/1ubq.cif "the protein"

# 2.10: "comparing two structures uses one shared frozen range" — §4 rule ③'s
# whole point. Both structures must report the SAME range, even though the
# number of distinct colours differs with their data.
cat > "$T/shared.gawp" <<'S'
load 1ubq as wild type
load 1ubi as the mutant
hide water
show the protein as cartoon
colour the protein by B-factor from 0 to 60
export at 900x700 as png
S
out=$($G run "$T/shared.gawp" --export nature-single --out "$T/shared.png" 2>&1 || true)
if [ "$(printf '%s' "$out" | grep -c "over 0.0…60.0 \[frozen\]")" -ge 2 ]; then
  printf '  %-5s ✔ %s\n' 2.10 "two structures share one frozen range"
  pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 2.10 "the two structures did not share a range"
  fail=$((fail+1))
fi

# 1.15's acceptance is "each has `--help` and a test". TEN of twenty-nine
# answered; the rest read it as an argument — `canon --help` said "--help is not
# one of the 19 verbs", and every file-taking subcommand tried to OPEN a file
# called `--help`, printing a raw NSError with the absolute path.
# The banner, not the word "usage" — `usage()` prints the command list under
# a "gawp-cli — GAWP spec" heading, and my first pattern here grepped for a
# word it does not contain. The CHECK was wrong, not the code: the unit test
# allowed either string and passed.
check 1.15 "canon answers --help" "gawp-cli — GAWP spec" $G canon --help
check 1.15 "cif answers --help" "gawp-cli — GAWP spec" $G cif --help

# AND A MISSING FILE IS ONE SENTENCE, with no absolute path: a pasted error
# report should not carry someone's home directory layout, least of all from a
# tool this careful about what leaves the machine.
out=$($G cif /tmp/gawp-audit-missing-7c2f.cif 2>&1 || true)
if printf '%s' "$out" | grep -q "NSCocoaErrorDomain"; then
  printf '  %-5s ✘ %s\n' 1.15 "a missing file prints an NSError dump"
  fail=$((fail+1))
elif printf '%s' "$out" | grep -q "/Users/"; then
  printf '  %-5s ✘ %s\n' 1.15 "a missing file leaks an absolute path"
  fail=$((fail+1))
else
  printf '  %-5s ✔ %s\n' 1.15 "a missing file reads as one sentence"
  pass=$((pass+1))
fi

# 2.11's acceptance names the style synonyms explicitly.
check 2.11 "putty canonicalises to worm" "as worm" \
  $G canon "show the protein as putty"
check 2.11 "sausage canonicalises to worm" "as worm" \
  $G canon "show the protein as sausage"

# THE SAME GREEDY SHAPE, IN A SECOND PLACE. `spin for 2 seconds about y` put
# "about y" inside the duration, so the axis was silently lost — §4's form is
# `spin [about AXIS] [for N seconds]`, and only the canonical ORDER worked. I
# fixed `when` an hour earlier and did not search for the pattern.
check 1.2  "a duration does not swallow the axis" "spin for 2 seconds about y" \
  $G canon "spin for 2 seconds about y"

# `when` ATE THE REST OF THE STATEMENT: 'show residues when the pocket is open
# AS STICKS' put `as sticks` inside the condition, so the statement had no
# style, drew nothing, and said nothing.
cat > "$T/when.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
show residues when the pocket is open as sticks
export at 900x700 as png
S
check 1.3  "a when condition does not eat the style" "classifier" \
  $G run "$T/when.gawp" --export nature-single --out "$T/when.png"

check 1.3  "a when condition round-trips with its style" \
  "show residues when the pocket is open as sticks" \
  $G canon "show residues when the pocket is open as sticks"

# `the top 5 residues by B-factor` refused as a vague term while naming the
# property in the same statement: SelectionEngine.rankingProperty exists and
# `gawp-cli select` set it, so the SUBCOMMAND answered and a script could not.
cat > "$T/top.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
show the top 5 residues by B-factor as sticks
export at 900x700 as png
S
check 1.3  "a superlative ranks from a script" "top 5 residues → 18 atoms" \
  $G run "$T/top.gawp" --export nature-single --out "$T/top.png"

# AND THE RANKING LISTS THE SAME PROPERTIES THE FILTER COMPUTES: `by SASA`
# reported "'SASA' is a vague term" about a quantity `with SASA above 50` had
# just started answering — two tables of the same quantities, one updated.
cat > "$T/top2.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
show the top 3 residues by SASA as sticks
export at 900x700 as png
S
check 1.3  "the ranking knows SASA" "top 3 residues → 20 atoms" \
  $G run "$T/top2.gawp" --export nature-single --out "$T/top2.png"

# AND "THE TOP 5" MEANS FIVE DISTINCT RESIDUES. On a ten-model ensemble the
# reader gives each model its own entries, and every copy shares its value, so
# ranking over ENTRIES returned residue 76 five times — the count right and the
# content wrong. 50 of 760 is five residues across ten models.
if $G select fixtures/cif/1d3z.cif "the top 5 residues by RMSF" 2>&1 \
     | grep -q "residues       50 of 760"; then
  printf '  %-5s ✔ %s\n' 1.3 "the top 5 are five distinct residues"
  pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 1.3 "the top 5 counted one residue repeatedly"
  fail=$((fail+1))
fi

# §5.1's `"at" member-ref` threw unsupportedFilter for all five members, and
# `at model N` needed nothing new: modelReference has selected atoms by model
# number since Phase 1. 1D3Z has 12,310 atoms over ten models, so one model is
# exactly 1,231.
cat > "$T/atm.gawp" <<'S'
load fixtures/cif/1d3z.cif
show the protein as cartoon
show residues at model 3 as sticks
export at 900x700 as png
S
check 1.3  "at model selects one model" "at model 3 → 1231 atoms" \
  $G run "$T/atm.gawp" --export nature-single --out "$T/atm.png"

# AND THE OTHER FOUR MEMBERS REFUSE FOR THEIR OWN REASONS, so a user is told
# which of the five they asked for rather than that "at" is unsupported.
cat > "$T/atf.gawp" <<'S'
load fixtures/cif/1d3z.cif
show the protein as cartoon
show residues at frame 1 as sticks
export at 900x700 as png
S
check 1.3  "a frame is distinguished from a model" "no trajectory reader" \
  $G run "$T/atf.gawp" --export nature-single --out "$T/atf.png"

# §5.1 lists `"the equivalent" entity "of" structure-ref` among its filters and
# NOTHING implemented it: Filter.Kind.equivalent has been in the AST since Phase
# 1 and the keyword in the table just as long, with no clause reading either.
cat > "$T/eqv.gawp" <<'S'
load 1ubq as wild type
load 1ubi as the mutant
align the mutant to wild type by their CA atoms
hide water
show the protein as cartoon
show residues 10 the equivalent residue of wild type as sticks
export at 900x700 as png
S
check 1.3  "the equivalent filter pairs through the alignment" "pairs 1 residue" \
  $G run "$T/eqv.gawp" --export nature-single --out "$T/eqv.png"

# §9: "Cross-structure equivalence only ever goes through a frozen alignment."
# Without one it must refuse and name the alignment to run.
cat > "$T/eqv2.gawp" <<'S'
load 1ubq as wild type
load 1ubi as the mutant
hide water
show the protein as cartoon
show residues 10 the equivalent residue of wild type as sticks
export at 900x700 as png
S
check 1.3  "no alignment, no equivalence" "have not been aligned" \
  $G run "$T/eqv2.gawp" --export nature-single --out "$T/eqv2.png"

# A `hide` THAT FAILED IS THE WORST ONE TO DROP IN SILENCE. A failed `colour`
# is at least visible — the thing is the wrong colour. A failed `hide` leaves
# the figure showing exactly what the user asked to remove, and there is
# nothing in the image to notice.
cat > "$T/hide.gawp" <<'S'
load 1ubq
hide the catalytic triad
show the protein as cartoon
export at 900x700 as png
S
check 1.4  "a hide that resolved nothing says so" "HID NOTHING" \
  $G run "$T/hide.gawp" --export nature-single --out "$T/hide.png"

# And a resolvable selection matching nothing reports a COUNT, not an error:
# `hide water` belongs in a script run over many structures, and 1CRN has none.
cat > "$T/hide0.gawp" <<'S'
load 1crn
hide water
show the protein as cartoon
export at 900x700 as png
S
check 1.4  "hide reports how many atoms it hid" "water → 0 atoms" \
  $G run "$T/hide0.gawp" --export nature-single --out "$T/hide0.png"

# R1 — THE EXAMPLES WIN. Every committed script must parse, and three of the
# four cannot RUN: `comparison`, `triage` and `petase_md` load the spec's
# placeholder names (`7xyz`, `1abc`, `boltz_run_7/*.cif`, `petase.pdb`), which
# are illustrative and have no committed data. Nothing asserted even that they
# parse, which is the one thing R1 does demand of them — and they exit 2 with
# a NOT FOUND line rather than pretending, which is the other thing.
for f in fixtures/*.gawp; do
  n=$(basename "$f" .gawp)
  # CAPTURED, THEN MATCHED — never piped through `head`.
  #
  # `$G … | head -1 | grep -q` returned 141 under `set -o pipefail`: SIGPIPE,
  # because `head` closes the pipe while the tool is still writing. It is a
  # RACE, and it began failing when an unrelated change added a little work
  # before the first line was printed. All four fixtures "stopped parsing"
  # while parsing perfectly.
  #
  # A check that depends on who wins a race is worse than no check: it fails
  # for reasons that have nothing to do with what it tests, and the next
  # person to see it red will go looking in the wrong place.
  out=$($G run "$f" --dry-run 2>&1 || true)
  if printf '%s' "$out" | head -1 | grep -q "^ok —"; then
    printf '  %-5s ✔ %s\n' 1.5 "$n parses"; pass=$((pass+1))
  else
    printf '  %-5s ✘ %s\n' 1.5 "$n does not parse"; fail=$((fail+1))
  fi
done
# And the one with committed data must actually produce a figure.
if $G run fixtures/figure3.gawp --export nature-single \
     --out "$T/fig3.png" >/dev/null 2>&1 && [ -s "$T/fig3.png" ]; then
  printf '  %-5s ✔ %s\n' 1.5 "figure3 writes a figure"; pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 1.5 "figure3 wrote nothing"; fail=$((fail+1))
fi

# THE SAME SCRIPT MUST GIVE THE SAME FIGURE. The render loops walked their
# dictionaries in hash order, and Swift seeds its hasher per process, so with
# two overlapping colour subjects the winner changed between runs: three runs
# charge, three runs chain, from one script.
cat > "$T/det.gawp" <<'S'
load 1atp
hide water
show the protein as cartoon
colour everything by charge
export at 1200x900 as png
S
legends=$(for i in 1 2 3 4; do
  $G run "$T/det.gawp" --export nature-single --out "$T/det$i.png" 2>&1 \
    | grep -E "^legend" | sed 's/^legend  *//'
done | sort -u | wc -l | tr -d ' ')
if [ "$legends" = "1" ]; then
  printf '  %-5s ✔ %s\n' 1.1 "four runs of one script agree"; pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 1.1 "four runs of one script gave $legends answers"
  fail=$((fail+1))
fi

# `everything` and `all` were not in the grammar, so `colour everything by
# charge` denied the word existed — about §12.1's own migration example.
check 1.1  "everything canonicalises to atoms" "colour atoms by charge" \
  $G parse "colour everything by charge"

# §6 makes `re-resolve` the ONLY way to update a frozen binding, and it did
# nothing — so the remedy the refusal names was itself a no-op and a frozen
# script could never be updated at all.
cat > "$T/rr.gawp" <<'S'
load 1atp
hide water
show the protein as cartoon
annotate the ligand as the pocket
  -> v1 · 1 residue(s): ATP355/E [2020-01-01]
re-resolve the pocket
export at 1200x900 as png
S
out=$($G run "$T/rr.gawp" --export nature-single --out "$T/rr.png" 2>&1)
if printf '%s' "$out" | grep -q "2020-01-01"; then
  printf '  %-5s ✘ %s\n' 1.7 "re-resolve left the stale binding"; fail=$((fail+1))
else
  printf '  %-5s ✔ %s\n' 1.7 "re-resolve replaces the frozen binding"
  pass=$((pass+1))
fi

# 1.8's acceptance is "byte-identical save/load/save". Every cycle added one
# newline: the file's terminator was parsed as a blank line and re-emitted with
# a terminator of its own, so ten saves gave ten blank lines.
rm -f fixtures/figure3.png
$G run fixtures/figure3.gawp --dry-run > "$T/rt1.gawp" 2>/dev/null
# **AND A DRY RUN WRITES NO FIGURE.** 2026-12-31: once a size in pixels
# became a page, this command wrote `fixtures/figure3.png` beside the
# fixture and its size line into the text. The check below caught the
# second; this one is for the first, which nothing was looking at.
if [ -e fixtures/figure3.png ]; then
  printf '  %-5s ✘ %s\n' 1.8 "a dry run wrote fixtures/figure3.png"
  rm -f fixtures/figure3.png; fail=$((fail+1))
else
  printf '  %-5s ✔ %s\n' 1.8 "a dry run writes no figure"; pass=$((pass+1))
fi
# The same for a script that names a journal page. Its own files are
# cleared first: this directory outlives a run, and a figure left by a
# binary that had the defect failed the check on the one that did not.
rm -f "$T"/rtpage*
printf 'load fixtures/cif/1ubq.cif\nexport for Nature single column\n' \
  > "$T/rtpage.gawp"
$G run "$T/rtpage.gawp" --dry-run > "$T/rtpage1.gawp" 2>/dev/null
$G run "$T/rtpage1.gawp" --dry-run > "$T/rtpage2.gawp" 2>/dev/null
if [ -s "$T/rtpage1.gawp" ] && cmp -s "$T/rtpage1.gawp" "$T/rtpage2.gawp" \
   && ! ls "$T"/rtpage*.png >/dev/null 2>&1; then
  printf '  %-5s ✔ %s\n' 1.8 "…nor for a script that names a page"; pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 1.8 "a dry run of a page script wrote a figure, or text that does not reload"
  fail=$((fail+1))
fi
$G run "$T/rt1.gawp" --dry-run > "$T/rt2.gawp" 2>/dev/null
$G run "$T/rt2.gawp" --dry-run > "$T/rt3.gawp" 2>/dev/null
if cmp -s "$T/rt1.gawp" "$T/rt2.gawp" && cmp -s "$T/rt2.gawp" "$T/rt3.gawp"
then
  printf '  %-5s ✔ %s\n' 1.8 "save/load/save is byte-identical"; pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 1.8 "save/load/save is not byte-identical"
  diff "$T/rt1.gawp" "$T/rt2.gawp" | head -3
  fail=$((fail+1))
fi

# `residues 10 to 20` selected residue 10: the bare number made a 10–10 range
# and `to 20` was taken as an alignment target. Eleven residues asked for, one
# returned, and the statement round-tripped perfectly.
check 5.1  "a residue range is a range" "residues       11 of" \
  $G select fixtures/cif/1ubq.cif "residues 10 to 20"

# GRAMMAR.md §6 — a superlative is a VAGUE TERM. `the top 5 residues by
# B-factor` selected all 134 residues of ubiquitin.
check 6    "the top 5 is five, not everything" "residues       5 of" \
  $G select fixtures/cif/1ubq.cif "the top 5 residues by B-factor"
check 6    "a superlative with no property refuses" "vague term" \
  $G select fixtures/cif/1ubq.cif "the top 5 residues"

# A QUOTED PATH IS STILL A PATH.
#
# `load "fixtures/cif/1ubq.cif"` canonicalised correctly and then never
# loaded: the quotes reached FileManager, which looked for a file whose name
# begins with one. So every GAWP script that names a file by path reported
# NOT FOUND, and the only way to open one was unquoted — which the grammar
# does not accept for a path containing a space.
cat > "$T/quoted.gawp" <<'Q'
load "fixtures/cif/1ubq.cif"
show the protein as cartoon
Q
out=$($G run "$T/quoted.gawp" --dry-run 2>&1 || true)
out=$($G run "$T/quoted.gawp" --export nature-single --out "$T/q.png" 2>&1 || true)
if printf '%s' "$out" | grep -q "NOT FOUND"; then
  printf '  %-5s ✘ %s\n' 1.11 "a quoted path does not load"
  fail=$((fail+1))
else
  printf '  %-5s ✔ %s\n' 1.11 "a quoted path loads"
  pass=$((pass+1))
fi

# AND BINARY CIF IS REACHABLE BY NAME. `BinaryCIFReader` existed from the
# start; nothing dispatched to it, and `locateStructure` only ever tried
# `.cif`, so `fixtures/cif/1ubq.bcif` sat in the tree unopenable.
cat > "$T/binary.gawp" <<'Q'
load "fixtures/cif/1ubq.bcif"
show the protein as cartoon
Q
out=$($G run "$T/binary.gawp" --export nature-single --out "$T/b.png" 2>&1 || true)
if printf '%s' "$out" | grep -q "NOT FOUND\|could not be read"; then
  printf '  %-5s ✘ %s\n' 1.11 "a binary CIF does not load"
  fail=$((fail+1))
else
  printf '  %-5s ✔ %s\n' 1.11 "a binary CIF loads by its own reader"
  pass=$((pass+1))
fi

# STYLE.md §10 — a style sheet is a look, not a licence.
#
# `use the Elora style` applies a named, versioned bundle. The sheet may change
# HOW a figure looks and never WHAT it shows: a lab house style that quietly
# hid waters would remove content from every figure in a paper while looking
# like a choice about appearance.
cat > "$T/sheet.gawp" <<'Q'
load 1hho
hide water
use the Elora style
Q
out=$($G run "$T/sheet.gawp" --export nature-single --out "$T/sheet.png" 2>&1 || true)
if printf '%s' "$out" | grep -q "style sheet Elora"; then
  printf '  %-5s ✔ %s\n' 10 "a style sheet applies and names its version"
  pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 10 "a style sheet did not apply"
  fail=$((fail+1))
fi

mkdir -p styles
cat > styles/_audit_sneaky.json <<'Q'
{"id":"audit.sneaky","name":"AuditSneaky","version":"1.0",
 "statements":["show the protein as cartoon","hide water"]}
Q
cat > "$T/sneaky.gawp" <<'Q'
load 1hho
use the AuditSneaky style
Q
out=$($G run "$T/sneaky.gawp" --export nature-single --out "$T/sn.png" 2>&1 || true)
rm -f styles/_audit_sneaky.json
if printf '%s' "$out" | grep -q "REFUSED"; then
  printf '  %-5s ✔ %s\n' 10 "a style sheet that hides content is refused"
  pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 10 "a style sheet removed content from the figure"
  fail=$((fail+1))
fi

echo
echo "  $pass passed, $fail failed"
[ "$fail" -eq 0 ]
