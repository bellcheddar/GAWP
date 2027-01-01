#!/usr/bin/env bash
# phase4-audit.sh — exercise every Phase 4 acceptance criterion.
#
# WHY THIS EXISTS. BUILD.md claimed "Phase 4 complete. Tasks 4.1–4.18 done" on
# 2026-11-18, and nine of those tasks were then found to have no path from the
# language to them: 4.2, 4.4, 4.6, 4.8, 4.9, 4.10, 4.11, 4.16, 4.17. Each had a
# MODEL — a type, tested, reachable by nothing. The status had been written
# from the types.
#
# So this script asserts against the OUTPUT of a command, never against the
# existence of a symbol. A task passes here only if a user could have got that
# result.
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
T=${TMPDIR:-/tmp}/gawp-audit
mkdir -p "$T"
# The egress ledger is a runtime record and is committed; an audit run must not
# append to it, or every CI run dirties the working tree.
export GAWP_EGRESS_LEDGER="$T/egress.jsonl"
pass=0; fail=0

check() {   # check <task> <description> <grep-pattern> <command...>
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

cat > "$T/look.gawp" <<'S'
load 1atp
hide water
show the protein as cartoon
show the ligand as sticks
label the ligand
look at the ligand
export at 1200x900 as png
S

cat > "$T/site.gawp" <<'S'
load 1atp
hide water
show the protein as cartoon
select residues within 5 Å of the ligand
call that the site
show the site as sticks
colour the site in deep red
export at 1200x900 as png
S

cat > "$T/sbdd.gawp" <<'S'
load 1ubq as wild type
load 1ubi as the mutant
align the mutant to wild type by their CA atoms
hide water
show the protein as cartoon
colour wild type in light grey
colour the mutant in deep red
export at 1200x900 as png
S

cat > "$T/pron.gawp" <<'S'
load 1atp
hide water
show the protein as cartoon
show residues within 5 Å of the ligand as sticks
colour them in deep red
export at 1200x900 as png
S

cat > "$T/carve.gawp" <<'S'
load 1atp
hide water
show the protein as surface with 6 Å carve around the ligand
show the ligand as sticks with yellow carbons
look at the ligand
export at 1200x900 as png
S

cat > "$T/outl.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon in deep blue with outlines
export at 1200x900 as png
S

cat > "$T/s121.gawp" <<'S'
load 1atp
show the protein as cartoon in light grey, 60% transparent
show ATP as sticks with yellow carbons
show sidechains within 4.5 Å of ATP as sticks with cyan carbons
measure hydrogen bonds between ATP and those sidechains
look at ATP
export at 1200x900 as png
S

cat > "$T/dec.gawp" <<'S'
load 1atp
hide water
show the protein as cartoon
show ATP as sticks with hydrogens
export at 1200x900 as png
S

echo "Phase 4 acceptance, exercised:"

check 4.1 "surface raymarched" "primary rays" \
  $G raymarch fixtures/cif/1crn.cif "$T/4_1.png"

cat > "$T/surf.gawp" <<'S'
load 1crn
show the protein as surface
export at 1200x900 as png
S
check 4.2 "marching cubes emits vector geometry" "surface facets" \
  $G run "$T/surf.gawp" --export nature-single --out "$T/4_2.pdf"

# `contour` is the word the report always prints. The real assertion is the
# SIGMA-TO-ABSOLUTE conversion with its figure: a map that failed to load, or
# loaded with the wrong scale, cannot print this number.
check 4.3 "volumes: density and a contour" "contour 1.5 sigma = 0.400" \
  $G density fixtures/cif/1crn.cif "$T/4_3.png"

check 4.4 "MTZ: FWT/PHWT detected and recorded" "FWT/PHWT" \
  $G mtz fixtures/maps/synthetic.mtz

# `sigma` appeared in the FIRST line of the report regardless — `omit 31
# atoms omitted, sigma 0.032` — so the check passed without ever reaching the
# paired contours it is named for. The NEGATIVE lobe is the load-bearing half:
# a single contour would satisfy the positive one on its own.
check 4.5 "difference map: signed paired contours" "at −3 sigma in red" \
  $G omit fixtures/cif/1atp.cif "$T/4_5.png"

# **4.6's CHECK PASSED ON ITS OWN REFUSAL, until 2026-12-19.** It ran
# `select fixtures/cif/1crn.cif "residues not well supported by density"`
# and grepped for `well supported` — and `select` takes NO MAP, so the
# command errored with *'well supported by density' needs a density map, and
# none is loaded*, in which the grep target appears. The check would have
# passed if RSCC had never been written. Same shape as the `grep -c` note
# below, and the one this file's own header warns about.
#
# It now runs the script path, which can load a map, and asserts a result
# only a working correlation produces: crambin's 46 residues scored, and the
# selection resolving to all 327 of its atoms. Against the map CALCULATED
# from the model every residue is well supported, so `well supported` is the
# positive lobe here and `not well supported` is correctly empty — which is
# why the positive one is what this asserts.
cat > "$T/rscc.gawp" <<'S'
load 1crn
load fixtures/maps/1crn_calc.ccp4
show residues well supported by density as sticks
export at 1200x900 as png
S
check 4.6 "per-residue RSCC → density support" \
  "well supported by density → 327 atoms" \
  $G run "$T/rscc.gawp" --export nature-single --out "$T/4_6.png"

# AND THE REFUSAL IS STILL LOUD WITHOUT ONE. `SelectionEngine` calls the
# alternative "a reassuring wrong answer about the one thing a reviewer is
# checking", so the no-map case has its own check rather than sharing the
# one above — which is how the two came to be confused in the first place.
check 4.6b "no map says so, rather than selecting nothing" \
  "needs a density map, and none is loaded" \
  $G select fixtures/cif/1crn.cif "residues not well supported by density"

# ── A MISSPELLED PRESET MUST REFUSE, NOT PICK ONE ──────────────────────
#
# `render --preset` fell back to `?? .natureSingle`, so `--preset
# natrue-double` wrote a single-column figure and said nothing, while
# `--export` on the same names refuses and lists them. Two paths choosing the
# same preset, one honest and one quiet. Both now say the same thing.
check 4.6c "a misspelled preset refuses rather than choosing one" \
  "unknown export preset" \
  $G render fixtures/cif/1ubq.cif "$T/4_6c.png" --preset natrue-double

check 4.6d "and the real ones still size the figure differently" \
  "2161" \
  $G render fixtures/cif/1ubq.cif "$T/4_6d.png" --preset nature-double

# ── TWO FLAGS THAT WORK AND NOTHING RAN ────────────────────────────────
#
# Found by the same sweep that caught `render --preset`: 63 flags declared,
# 11 named by no script and no test. These two do exactly what they claim —
# they were simply never exercised, which is how `--preset` got away with
# choosing silently for as long as it did.
# The target is "general", the Ramachandran region name on each listed
# residue, NOT "allowed": plain `rama` already prints `allowed=7` in its
# summary line, so a check on that word passed without the flag doing
# anything. Measured: "general" appears 0 times without --outliers and 6
# times with it.
check 4.6e "rama --outliers names the residues, not just the count" \
  "general" \
  $G rama fixtures/cif/1ubq.cif --outliers

check 4.6f "align --backbone aligns on more than the CA atoms" \
  "backbone atoms" \
  $G align fixtures/cif/1ubq.cif fixtures/cif/1ubq.cif --backbone

check 4.7 "intrinsic annotation: Ramachandran" "favoured" \
  $G rama fixtures/cif/1ubq.cif

cat > "$T/anno.gawp" <<'S'
load 1atp
annotate the ligand as the nucleotide pocket
export at 1200x900 as png
S
check 4.8 "asserted annotation, frozen" "ATP355" \
  $G run "$T/anno.gawp" --export nature-single --out "$T/4_8.png"

check 4.9 "model honesty from the file alone" "unobserved" \
  $G honesty fixtures/cif/6vxx.cif

# 4.10's acceptance is "hover highlights; click selects; drag selects" — three
# GESTURES, which no script can perform. What is checkable here is that the
# ribbon builds and that the app wires all three to it; the behaviour itself is
# covered by RibbonGestureTests. Stated rather than faked with a weaker check
# that would pass for the wrong reason.
# All three must be present. `grep -c` prints a COUNT, not the word, so the
# first version of this check could never match its own pattern.
check 4.10 "ribbon: hover wired (behaviour: RibbonGestureTests)" \
  "onGesture(.hover(" grep -o "onGesture(.hover(" Sources/GAWPApp/GAWPApp.swift
check 4.10 "ribbon: click wired" \
  "onGesture(.click(" grep -o "onGesture(.click(" Sources/GAWPApp/GAWPApp.swift
check 4.10 "ribbon: drag wired" \
  "onGesture(.drag(" grep -o "onGesture(.drag(" Sources/GAWPApp/GAWPApp.swift

# `3.5` matched any number containing it, anywhere — including a distance in
# the bond list below. The criteria themselves are what the check claims, so
# it now asserts the whole clause: cutoff, angle, and the units of both.
check 4.11 "measurement criteria in the frozen record" "donor–acceptor ≤ 3.5 Å, D–H···A ≥ 120°" \
  $G measure fixtures/cif/1atp.cif hbonds "the ligand" "the protein"

cat > "$T/settle.gawp" <<'S'
load 1ubq
show the protein as spheres
export at 1200x900 as png
S
# `settle` matched the word, so the check could not tell a settled frame from
# a line reporting ZERO samples. The count is the claim.
# **IT SAID TIER B AND THE SCRIPT PRODUCES TIER C.** `settle.gawp` asks for
# spheres, which keep their default shadows, and the run reports
# "tier C `with shadows` — tracing, because shadows are what tier C is for".
# The old target, `settle    20 samples`, is printed by ANY export including a
# plain cartoon, so it named a tier it did not exercise and asserted a line
# that did not depend on the tier. The tier is now asserted with it.
# **602, NOT 660, since `hide the water` became a load default on
# 2026-12-23 — and 602 is the number this check always should have had.**
# The script says `show the protein as spheres`, and 1UBQ's protein IS 602
# atoms. The other 58 were ordered waters that no line of the script asked
# for, drawn over the spheres by the solvent fallback. The count moving to
# the one the sentence names is the default working.
check 4.12 "tier C traces, and its accumulation settles" \
  "tier C    602 atoms traced" \
  $G run "$T/settle.gawp" --export nature-single --out "$T/4_12.png"

check 4.13 "tier C path traced" "bounces" \
  $G pathtrace fixtures/cif/1ubq.cif "$T/4_13.png"

cat > "$T/mat.gawp" <<'S'
load 1ubq
show the protein as spheres in metallic deep blue
export at 1200x900 as png
S
# THE PATTERN WAS `wrote`, WHICH EVERY SUCCESSFUL EXPORT PRINTS.
#
# So this check could not fail for the reason it existed: materials rendered
# BYTE-IDENTICALLY for four phases and it passed throughout. It is the check
# that should have caught that and structurally could not — the script asked
# for `metallic deep blue` and the assertion only confirmed a file appeared.
#
# A pattern that any success prints is not an assertion, it is a smoke test
# wearing an assertion's name.
#
# WHAT THIS CHECK NOW PROVES, precisely: that the material was parsed,
# recorded and REPORTED with its own specular figure. It does not by itself
# prove the figure changed — the shader half is proved by the pixel check
# further down, which renders `waxy` and `glossy` and compares their IDAT
# streams. Two checks, two claims, neither pretending to be the other.
check 4.14 "materials reach the shader" "metallic — specular 0.90" \
  $G run "$T/mat.gawp" --export nature-single --out "$T/4_14.png"
# 4.14 is "materials AND lighting presets". The lighting half was missed until
# an automated reachability inventory named the type.
# `AO rays` MATCHED `0 AO rays`.
#
# Ambient occlusion defaults to off on the raymarch path, so the report reads
# `630000 primary rays · 0 AO rays · 1 samples` for EVERY preset. The pattern
# matched the words and the count was always zero, so this asserted nothing
# about lighting at all — and it is the check named for the half of task 4.14
# that was missed once already.
#
# What proves a preset reaches the shader is that the PIXELS change. §6 names
# five, so all five are rendered and their digests compared: five presets must
# give five distinct images, and `three point` must equal the default because
# it IS the default. A preset that silently did nothing would collide with the
# default and be named here — which is exactly how the seven materials
# rendering byte-identically was found.
litdigests=""
for L in "three point" flat rim dramatic "ambient only"; do
  $G raymarch fixtures/cif/1crn.cif "$T/lit-$L.png" --lighting "$L" > /dev/null 2>&1
  litdigests="$litdigests $(md5 -q "$T/lit-$L.png" 2>/dev/null \
                            || md5sum "$T/lit-$L.png" | cut -d' ' -f1)"
done
litdistinct=$(echo $litdigests | tr ' ' '\n' | grep -v '^$' | sort -u | wc -l | tr -d ' ')
if [ "$litdistinct" -eq 5 ]; then
  printf '  %-5s ✔ %s\n' 4.14 "all five §6 lighting presets change the pixels"
  pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 4.14 "only $litdistinct of 5 lighting presets differ"
  echo "      a preset that collides with another is a no-op in the shader."
  fail=$((fail+1))
fi
$G raymarch fixtures/cif/1crn.cif "$T/4_14b.png" --lighting dramatic > /dev/null 2>&1
check 4.14 "an unknown preset is refused, not defaulted" "§6 names" \
  $G raymarch fixtures/cif/1crn.cif "$T/4_14c.png" --lighting cinematic

# §4 rule ② — a legend that is WRONG is worse than none. The chain legend
# enumerated the ramp's twelve fixed stops, so 1ATP's two chains were reported
# as twelve numbered ones.
# `label the ligand` drew NOTHING: the verb parsed, §8's 5 pt check ran on it,
# and no text reached the figure.
check 4.16 "a label is drawn, named for its residue" "label     ATP355" \
  $G run "$T/look.gawp" --export nature-single-column --out "$T/4_16c.png"

# `look at ATP` is GRAMMAR.md §12.1's worked example and framed nothing.
#
# **THE NEEDLE IS THE CAMERA'S OWN LINE NOW.** When the camera became
# sayable on 2026-11-25 the reporter gave it a column of its own, so the
# output went from `look at   the ligand` to `camera    look at the ligand`
# and this check failed on the WORDING while the behaviour it guards was
# working. Stale from that commit until 2026-11-26, for the same reason 1.14
# was: the audits are the last thing `ci.sh` runs.
check 4.15 "look at reframes the camera" "camera    look at the ligand" \
  $G run "$T/look.gawp" --export nature-single-column --out "$T/4_15c.png"

# **`chain, 2 entries` IS A SUBSTRING OF `position in chain, 2 entries`.**
# A plain cartoon export prints `legend    position in chain, 2 entries` —
# the RAINBOW legend — so if the chain legend ever regressed to a position
# ramp this check would still pass, on a legend of an entirely different
# kind. Anchored to the start of the legend's name, which the rainbow line
# cannot match.
check 4.15 "a chain legend lists the real chains" "legend    chain, 2 entries" \
  $G run "$T/look.gawp" --export nature-single-column --out "$T/4_15b.png"

# ASSERTS THE FIGURE WAS WRITTEN, not just that a plan was printed. This
# grepped for "white" from the ground line, which is printed BEFORE the load —
# so it passed while the demo failed on a placeholder accession.
# `show ATP as sticks` drew every bond in the file, and the cartoon then
# suppressed the sidechains that asked for sticks: §7's demo drew the whole
# protein in sticks and none of its binding site.
# `with yellow carbons` — §10's v1 item and §12.1's idiom for PyMOL's
# `and elem C`. It parsed, round-tripped, and did nothing.
check 4.15 "with carbons colours only the carbons" \
  "carbons   ATP yellow → 10 carbons" \
  $G run fixtures/figure3.gawp --export nature-single --out "$T/4_15e.png"

check 4.15 "sticks are drawn only for what asked" "sticks    113 bonds" \
  $G run fixtures/figure3.gawp --export nature-single --out "$T/4_15c.png"
check 4.15 "a cartoon does not suppress a stick selection" \
  "sidechains within 4.5 Å of ATP → 101 atoms" \
  $G run fixtures/figure3.gawp --export nature-single --out "$T/4_15d.png"

# `wrote` AGAIN — the same pattern as 4.14, in a second check. Every
# successful export prints it, so this asserted only that the command did not
# crash. "Produces a figure" means a raster at the preset's size carrying the
# spec stamp, and the `wrote` line states all three.
#
# Found by a sharper instrument than reading: each flagged pattern was grepped
# against the output of an UNRELATED plain cartoon export. Of eighteen, only
# two appeared there — this one and 4.3's `cartoon`. The other sixteen are
# specific to their features after all, which reading by eye had not settled.
check 4.15 "the §7 demo script produces a figure" \
  "1051×788 at 300 dpi · png · spec 0.1" \
  $G run fixtures/figure3.gawp --export nature-single --out "$T/4_15.png"
check 4.15 "figure owns its background" "ground    white" \
  $G run fixtures/figure3.gawp --export nature-single --out "$T/4_15b.png"

check 4.16 "hybrid export: cartoons are vectors" "entirely vector" \
  $G run "$T/surf.gawp" --export nature-single --out "$T/4_16.pdf"

# SYMMETRY_MAPS.md §2.1's OWN example — `load refine_001.mtz as the map` —
# failed with "value with no preceding tag at line 1": the CIF tokeniser
# choking on binary. The readers worked the whole time and were reachable from
# `gawp-cli mtz` and FROM NO SCRIPT.
cat > "$T/map.gawp" <<'S'
load 1crn
load fixtures/maps/1crn_calc.ccp4 as the map
show the protein as cartoon
show the map as mesh
export at 1200x900 as png
S
check 4.4  "a script can load a map, and says what it read" "grid over" \
  $G run "$T/map.gawp" --export nature-single --out "$T/map.png"

# And §2.1's column detection reaches `load`, stated and frozen.
cat > "$T/mtz.gawp" <<'S'
load fixtures/maps/synthetic.mtz as the map
export at 1200x900 as png
S
check 4.4  "MTZ columns are stated and frozen by load" "FWT/PHWT → 2mFo-DFc" \
  $G run "$T/mtz.gawp" --export nature-single --out "$T/mtz.png"

# TASK 4.3 — the isosurface is DRAWN now, not refused. `MarchingCubes` takes a
# `SparseSDF`, and a density map is the same thing with the opposite sign
# convention: the field is `threshold − density`.
cat > "$T/iso.gawp" <<'S'
load 1crn
load fixtures/maps/1crn_calc.ccp4 as the map
show the protein as cartoon
show the map at 3 sigma
export at 1200x900 as png
S
check 4.3  "a map contours, in σ AND absolute" "+3.0σ = 10.533 absolute" \
  $G run "$T/iso.gawp" --export nature-single --out "$T/iso.png"

# TASK 4.4'S OTHER HALF — the FFT. The columns reached `load` and then the
# output said "v1 does not run the FFT from a script", which was true and need
# not have been: MTZReader.reflections, StructureFactors.reflections and
# StructureFactors.transform were all already in `gawp-cli mtz`.
cat > "$T/mtzfig.gawp" <<'S'
load 1crn
load fixtures/maps/synthetic.mtz as the map
show the protein as cartoon
show the map at 2 sigma
export at 1200x900 as png
S
check 4.4  "an MTZ becomes a figure, FFT and all" "FFT 24×10×13 from 1286" \
  $G run "$T/mtzfig.gawp" --export nature-single --out "$T/mtzfig.png"

# §2.3's `sharpen the map by −50 Å²` did nothing: the verb parsed and the
# statement was discarded. The refusal I wrote in its place explained the maths,
# exp(−B·s²/4), which made it obvious the maths was one factor inside a loop
# that already ran.
cat > "$T/sharp.gawp" <<'S'
load 1crn
load fixtures/maps/synthetic.mtz as the map
sharpen the map by -50 Å²
show the protein as cartoon
show the map at 2 sigma
export at 1200x900 as png
S
check 4.4  "sharpening reaches the amplitudes" "sharpened -50.0 Å²" \
  $G run "$T/sharp.gawp" --export nature-single --out "$T/sharp.png"

# AND THE SIGN IS RIGHT. Negative B up-weights the high-resolution terms, so
# contrast RISES: 2σ is 0.762 sharpened against 0.410 plain. An inverted sign
# would give a perfectly plausible map — just the wrong one.
check 4.4  "negative B raises contrast" "+2.0σ = 0.762" \
  $G run "$T/sharp.gawp" --export nature-single --out "$T/sharp2.png"

# §2.3's `slice the map through ATP`. The refusal said a slice "is a different
# render path from the isosurface", which was true and was not the same as
# unreachable: InterleavedMesh already carries a PER-VERTEX colour index, so a
# grid of quads coloured by density at each vertex is a slice.
cat > "$T/slice.gawp" <<'S'
load 1atp
load fixtures/maps/synthetic.mtz as the map
hide water
show the protein as cartoon
slice the map through ATP
export at 1200x900 as png
S
check 4.3  "a slice draws through a named selection" "through ATP at" \
  $G run "$T/slice.gawp" --export nature-single --out "$T/slice.png"

# AND IT STATES HOW MUCH OF THE PLANE IS INSIDE THE MAP, because a plane that
# leaves the cell is mostly background and a reader must not take that for a
# region of zero density.
check 4.3  "a slice says how much is inside the map" "inside the map" \
  $G run "$T/slice.gawp" --export nature-single --out "$T/slice2.png"

# THE MODEL SURVIVES. My first version injected the map into `surfaceKeys`,
# which made it non-empty and SUPPRESSED THE CARTOON — the contour replaced
# the model instead of joining it. A density figure is both.
# `cartoon` is printed by ANY cartoon render, so it could not prove the
# cartoon survived the CONTOUR — which is the entire bug recorded above, where
# the contour replaced the model instead of joining it. The renderer reports
# the composite directly, so the check now asserts that: a figure where the
# mesh replaced the model cannot print this line.
check 4.3  "the cartoon survives a map contour" \
  "the map composited over the model" \
  $G run "$T/iso.gawp" --export nature-single --out "$T/iso2.png"

# And `gawp-cli map` answers what a contour resolves to without a figure.
check 4.3  "a map's sigma basis is stated" "over the whole map" \
  $G map fixtures/maps/1crn_calc.ccp4 2.0

# `measure clashes in the protein` WAS SILENT. `evaluate` read operands only
# from the `between X and Y` modifier, so the `in X` form arrived with none at
# all and the `if let` caller fell through to nothing. The subcommand had
# computed it the whole time: 602 vs 602 atoms, 0 clashes.
cat > "$T/meas.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
measure clashes in the protein
measure hydrogen bonds in the protein
export at 900x700 as png
S
check 4.11 "clashes measure within one selection" "0 clashes" \
  $G run "$T/meas.gawp" --export nature-single --out "$T/meas.png"

# THE SCRIPT AND THE SUBCOMMAND MUST AGREE — two paths, one answer. Both give
# 69 bonds on 1UBQ with the same frozen criteria.
check 4.11 "the script agrees with the subcommand" "69 bonds" \
  $G run "$T/meas.gawp" --export nature-single --out "$T/meas2.png"
check 4.11 "the subcommand agrees with the script" "69 bonds" \
  $G measure fixtures/cif/1ubq.cif hbonds "the protein"

# A measurement needing two selections still refuses with one: buried area
# between a thing and itself is meaningless.
cat > "$T/meas3.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
measure buried area in the protein
export at 900x700 as png
S
check 4.11 "buried area still needs two selections" "NOT MEASURED" \
  $G run "$T/meas3.gawp" --export nature-single --out "$T/meas3.png"

# STYLE.md §10's v1 list is "all fourteen styles". Twelve draw, and all four
# ATOMIC ones render distinctly — pixel-compared, spheres, dots, lines and
# sticks differ from each other — but only two said anything: spheres and dots
# drew and reported NOTHING, and `lines` reported itself as "sticks" because it
# is drawn through the stick path with a thin radius. A log line naming the
# wrong style is worse than a missing one.
for sty in spheres dots lines sticks; do
  cat > "$T/sty.gawp" <<S
load 1ubq
hide water
show the protein as $sty
export at 900x700 as png
S
  out=$($G run "$T/sty.gawp" --export nature-single --out "$T/sty.png" 2>&1 || true)
  if printf '%s' "$out" | grep -q "^$sty  *the protein — "; then
    printf '  %-5s ✔ %s\n' 4.1 "$sty names itself"; pass=$((pass+1))
  else
    printf '  %-5s ✘ %s\n' 4.1 "$sty does not name itself"; fail=$((fail+1))
  fi
done

# 4.18: "all pass offline tests against recorded fixtures". The TEST passed —
# and the transport that makes it possible lived in the test file, so
# `gawp-cli fetch --offline` accepted the flag, ignored it, and went to the
# network. A flag that promises no egress and permits it is worse than no flag.
check 4.18 "--offline says it is offline" "no egress" \
  env GAWP_EGRESS_LEDGER="$T/eg.jsonl" \
  $G fetch rcsb 1ubq --offline

# AND EVERY TIER 0 CONNECTOR RESOLVES FROM A RECORDED FIXTURE, from the tool
# rather than only from the suite.
for pair in "rcsb 1ubq" "ccd GOL" "sifts 2rh1" "afdb P00000"; do
  set -- $pair
  out=$(env GAWP_EGRESS_LEDGER="$T/eg.jsonl" \
        $G fetch "$1" "$2" --offline 2>&1 || true)
  if printf '%s' "$out" | grep -qE "[0-9]+ bytes from"; then
    printf '  %-5s ✔ %s\n' 4.18 "$1 resolves offline"; pass=$((pass+1))
  else
    printf '  %-5s ✘ %s\n' 4.18 "$1 did not resolve offline"; fail=$((fail+1))
  fi
done

# §14 defines `FORMAT := png | pdf | svg | tiff`, calling tiff and svg "the two
# a journal submission routinely asks for". Both PARSED and neither was
# WRITTEN: `export as svg` produced a file with PNG magic bytes under an .svg
# name and reported "wrote … at 300 dpi". A journal asked for vector and would
# have received raster.
cat > "$T/tif.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
export as tiff
S
$G run "$T/tif.gawp" --export nature-single --out "$T/fmt.tiff" >/dev/null 2>&1
if file -b "$T/fmt.tiff" 2>/dev/null | grep -q "TIFF image data"; then
  printf '  %-5s ✔ %s\n' 4.16 "as tiff writes a TIFF"; pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 4.16 "as tiff wrote $(file -b "$T/fmt.tiff" 2>/dev/null)"
  fail=$((fail+1))
fi

# AND `as svg` WRITES AN SVG — task 4b.6.
#
# **THIS CHECK USED TO ASSERT THE REFUSAL**, which was right while there was
# no container: `as svg` printed NOT WRITTEN and wrote nothing, because a
# raster under a vector's name is the most expensive wrong answer this
# exporter can give. The container exists now, so the check asserts the
# FILE — and it asserts what is IN the file, because "an SVG was written" is
# satisfied by a PNG renamed.
cat > "$T/svg.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
export as svg
S
$G run "$T/svg.gawp" --export nature-single --out "$T/fmt.svg" >/dev/null 2>&1
if head -c 5 "$T/fmt.svg" 2>/dev/null | grep -q "<?xml" \
   && grep -q "<polygon" "$T/fmt.svg" 2>/dev/null; then
  printf '  %-5s ✔ %s\n' 4b.6 "as svg writes vector paths"; pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 4b.6 \
    "as svg wrote $(file -b "$T/fmt.svg" 2>/dev/null)"
  fail=$((fail+1))
fi

# **AND THE OTHER SPELLING**, which is the one that used to write a PNG with
# an `.svg` name while `as svg` was correctly refused. Both resolve into one
# format now, so both are checked.
cat > "$T/svgpath.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
export as png
S
$G run "$T/svgpath.gawp" --export nature-single --out "$T/path.svg" \
  >/dev/null 2>&1
if head -c 5 "$T/path.svg" 2>/dev/null | grep -q "<?xml"; then
  printf '  %-5s ✔ %s\n' 4b.6 "--out .svg writes an SVG, not a renamed PNG"
  pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 4b.6 \
    "--out .svg wrote $(file -b "$T/path.svg" 2>/dev/null)"
  fail=$((fail+1))
fi

# 4.17's promise in the new container: the script is in the file, and the
# file regenerates.
check 4b.6 "an SVG carries its script, and regenerates" \
  "recovered from the figure" \
  $G regenerate "$T/fmt.svg" "$T/fmt-regen.svg"

# §6's LIGHT RIG. STYLE.md's own decision log says the five presets are
# "implemented as a view-space light rig and reached through --lighting" — true
# of `gawp-cli raymarch` and false of the figure path every user takes, where
# all five rendered byte-identically. Lighting.intensities had carried the
# numbers since task 4.14 and no shader read them.
cat > "$T/lit.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
export at 1200x900 as png
S
check 4.14 "a lighting preset reaches the figure" "key 0.6, fill 0.6" \
  $G run "$T/lit.gawp" --export nature-single --lighting flat --out "$T/lit.png"

# AND `ambient only` MEANS WHAT IT SAYS: no directional light at all.
check 4.14 "ambient only has no key light" "key 0.0" \
  $G run "$T/lit.gawp" --export nature-single --lighting "ambient only" \
  --out "$T/lit2.png"

# A FLAG'S VALUE IS NOT A POSITIONAL. Six subcommands extracted positionals
# with `filter { !hasPrefix("--") }`, which strips flags and KEEPS their
# values — so `raymarch in.cif --lighting flat --out x.png` took "flat" as the
# output path and wrote a file called `flat` into the repository root.
check 4.1  "a flag value is not taken as the output path" "$T/rm.png" \
  $G raymarch fixtures/cif/1crn.cif "$T/rm.png" --lighting flat

# §6's MATERIALS. All seven rendered byte-identically: the modifier parsed,
# SceneState.materials recorded it, TierAAppearance mapped it, SurfaceRaymarch
# read it — and the three shaders every figure uses took a fixed Lambert. §6's
# own example is `show the protein as cartoon in waxy deep blue`.
cat > "$T/mat.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon in waxy deep blue
export at 1200x900 as png
S
check 4.14 "a material reaches the figure" "waxy — specular 0.25" \
  $G run "$T/mat.gawp" --export nature-single --out "$T/mat.png"

# AND THE SEVEN MUST DIFFER. matte carries 0.05 specular and glossy 0.60, so a
# figure that ignored the material would be byte-identical — which is how this
# went unnoticed through four phases.
cat > "$T/mat2.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon in glossy deep blue
export at 1200x900 as png
S
$G run "$T/mat2.gawp" --export nature-single --out "$T/mat2.png" >/dev/null 2>&1
# **AND THIS ONE WAS WEAK IN THE OTHER DIRECTION.** It asked whether the two
# payloads were unequal, and a GPU rounds a pixel or two between runs
# whatever it draws — so two materials that rendered IDENTICALLY would still
# have "rendered differently" on any run that wobbled, which is a guard that
# passes when it should fail. `png-exact.py` has to REFUSE the pair for
# 4.14 to pass: 64 bytes at delta 2 is still the same figure, and two
# materials that differ move far more than that (waxy against glossy:
# measured in the thousands).
if ! python3 -I scripts/png-exact.py "$T/mat.png" "$T/mat2.png" \
     >/dev/null 2>&1
then
  printf '  %-5s ✔ %s\n' 4.14 "waxy and glossy render differently"; pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 4.14 "two materials render identically"; fail=$((fail+1))
fi

# §4 rule ② — a missing feature must be loud. All five refused schemes gave
# ONE sentence, "needs data a coordinate file does not carry": true of three,
# misleading about RMSF (GAWP already loads trajectories), and wrong about
# electrostatics (missing COMPUTATION, not a file). Loud about the wrong reason
# is its own kind of quiet.
cat > "$T/ele.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
colour the protein by electrostatics
export at 900x700 as png
S
# **IT DRAWS SINCE 2026-12-31**: a Coulomb potential of the formal charges,
# and the line that says so says what it is not. 1UBQ has eleven acids,
# eleven bases and both termini: 44 charged atoms that add to nothing.
check 4.4  "electrostatics is a Coulomb potential, and says it is not a PB solve" \
  "Coulomb potential of 44 charged atoms (net 0 e), ε = 4d, sampled 1.4 Å above each atom; formal charges only, histidine neutral, and not a Poisson–Boltzmann solve" \
  $G run "$T/ele.gawp" --export nature-single --out "$T/ele.png"

cat > "$T/ele2.gawp" <<'S'
load 1atp
show the protein as surface by electrostatics
measure contacts between the ligand and the protein within 3.2 Å
export at 320x240 as png
S
check 4.4  "…on 1ATP it counts the phosphates, the manganese and one true terminus" \
  "by electrostatics → 64 distinct over 2934 atoms over ±10 kcal/(mol·e) — the Coulomb potential of 197 charged atoms (net +1 e)" \
  $G run "$T/ele2.gawp" --out "$T/ele2.png"
check 4.4  "…and \`show … by\` a property colours the surface it shows" \
  "surface   .* 64 colours" \
  $G run "$T/ele2.gawp" --out "$T/ele2.png"
check 4.4  "…under a key that names the potential, not the word in the sentence" \
  "legend    Coulomb potential, 5 entries" \
  $G run "$T/ele2.gawp" --out "$T/ele2.png"
check 4.17 "contacts within a distance are the pairs of atoms that close" \
  "21 contacts · atom pairs within 3.2 Å, centre to centre" \
  $G run "$T/ele2.gawp" --out "$T/ele2.png"

cat > "$T/rmsf.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
colour the protein by RMSF
export at 900x700 as png
S
check 4.4  "RMSF names what it needs: two models" "two models" \
  $G run "$T/rmsf.gawp" --export nature-single --out "$T/rmsf.png"

# AND IT DRAWS ON AN ENSEMBLE. 1D3Z is the ten-model solution-NMR ubiquitin and
# has been committed since Phase 1; `Structure.modelNumbers` is documented as
# "many for NMR ensembles and for a trajectory read as models".
cat > "$T/ens.gawp" <<'S'
load fixtures/cif/1d3z.cif
show the protein as cartoon
colour the protein by RMSF
export at 1200x900 as png
S
check 4.4  "RMSF draws over an NMR ensemble" "by RMSF → " \
  $G run "$T/ens.gawp" --export nature-single --out "$T/ens.png"

# Coincident geometry is ambiguous by construction and is the one place the
# renderer is not bit-reproducible: at a coplanar tie the rasteriser's winner
# varies between runs (3 bytes of 3,313,540 on 1ATP). Disjoint selections are
# byte-identical across every run.
cat > "$T/ov.gawp" <<'S'
load 1atp
hide water
show everything as sticks
show the protein as cartoon
export at 1200x900 as png
S
check 4.6  "coincident styles are reported" "already draws" \
  $G run "$T/ov.gawp" --export nature-single --out "$T/ov.png"

# §6's frozen binding must TRAVEL with the figure. `scene.script` held
# rendered statement lines and dropped their bindings, so a figure regenerated
# from its own provenance RECOMPUTED the measurement — breaking the guarantee
# for the one case it exists for: the figure somebody published.
check 4.17 "a frozen record travels in the figure" "frozen; \`re-resolve\`" \
  $G regenerate "$T/4_8.png" "$T/4_17b.png"

check 4.17 "a reviewer regenerates from the figure" "recovered from the figure" \
  $G regenerate "$T/4_8.png" "$T/4_17.png"

# **AND THE REGENERATED FIGURE IS THE SAME FIGURE.**
#
# It was not. A frozen statement was not re-resolved and was therefore not
# EXECUTED, so `regenerate` ran the script out of the figure and drew none
# of its measurement lines: `fixtures/figure3.gawp` writes fifteen, and its
# regeneration wrote zero while both runs reported success. Found on
# 2026-12-05 by comparing the two FILES rather than the two logs — the
# check above, which both of them pass, is about the script being read back
# and says nothing about what is drawn with it.
$G run fixtures/figure3.gawp --export nature-single --out "$T/4_17c.png" \
  >/dev/null 2>&1
check 4.17 "a regenerated figure keeps its measurement lines" \
  "15 line(s) drawn" \
  $G regenerate "$T/4_17c.png" "$T/4_17d.png"

# **AND IT IS THE SAME SHAPE, FOR THE REASON THE FIGURE RECORDS.**
#
# 2026-12-31. A figure written for a journal page records the page, and one
# written at a size its script names records none and says the size again
# on the way back. For an hour both recorded none: the size parameter I
# added to the figure writer shared a name with a local declared below it,
# `x == nil` compared an array with nil, and it compiled. Nothing in the
# gate read the record, so nothing would have said so.
check 4.17 "a figure for a journal page records the page" \
  "preset=nature-single-column" \
  $G regenerate "$T/4_17c.png" "$T/4_17e.png"
cat > "$T/4_17px.gawp" <<'EOF_PX'
load fixtures/cif/1ubq.cif
export at 640x360 as png
EOF_PX
$G run "$T/4_17px.gawp" --out "$T/4_17px.png" >/dev/null 2>&1
check 4.17 "a script's own size in pixels is the figure's" \
  "640" sips -g pixelWidth "$T/4_17px.png"
check 4.17 "…and its height, at any shape" \
  "360" sips -g pixelHeight "$T/4_17px.png"
check 4.17 "a pixel figure regenerates at its own size" \
  "640×360" \
  $G regenerate "$T/4_17px.png" "$T/4_17px2.png"

# **AND A FIGURE ASKED FOR WITH NO GROUND HAS NONE.** 2026-12-31. Read
# out of the file: the share of pixels that are fully clear. The second
# check is the control — the pixel figure above has no such clause and
# must have no clear pixel, or the first would pass on anything.
cat > "$T/4_17tg.gawp" <<'EOF_TG'
load fixtures/cif/1ubq.cif
export at 640x360 as png with a transparent background
EOF_TG
$G run "$T/4_17tg.gawp" --out "$T/4_17tg.png" >/dev/null 2>&1
clear_share() {
  python3 -c 'import sys
sys.path.insert(0, "scripts")
import verb_checks
print("clear %d%%" % round(verb_checks.png_clear(sys.argv[1]) * 100))' "$1"
}
check 4.17 "a transparent background is transparent in the file" \
  "clear [5-9][0-9]%" clear_share "$T/4_17tg.png"
check 4.17 "…and an ordinary figure has no clear pixel" \
  "clear 0%" clear_share "$T/4_17px.png"
check 4.17 "a transparent figure regenerates transparent" \
  "written transparent" \
  $G regenerate "$T/4_17tg.png" "$T/4_17tg2.png"

# **WHAT IS ON SHOW, in a script.** 2026-12-31. 1ATP is 3,070 atoms; the
# opening look hides its 103 waters and the script hides chain I's 171, of
# which 14 are waters already hidden: 2,810 are left. The second check is
# what the first is not — everything hidden, by the same phrase.
cat > "$T/4_17os.gawp" <<'EOF_OS'
load fixtures/cif/1atp.cif
hide chain I
select the visible atoms
count atoms in selection
hide the visible atoms
count the visible atoms
export at 320x240 as png
EOF_OS
check 4.17 "the visible atoms are what the hides have left" \
  "count     2810 atoms" \
  $G run "$T/4_17os.gawp" --out "$T/4_17os.png"
check 4.17 "…and hiding them leaves none" \
  "count     0 atoms" \
  $G run "$T/4_17os.gawp" --out "$T/4_17os.png"

# **ONE CHAIN ONTO ANOTHER OF THE SAME STRUCTURE.** 2026-12-31. 1HVR is the
# HIV protease dimer: two copies of one 99-residue chain. The centroids are
# 21.60 Å apart in the file; with B fitted onto A they are 0.56 Å apart, and
# a fit that was reported and not applied would leave them at 21.60.
cat > "$T/4_17wa.gawp" <<'EOF_WA'
load fixtures/cif/1hvr.cif
align chain B to chain A
measure the distance between chain A and chain B
unalign chain B
export at 320x240 as png
EOF_WA
check 4.17 "chain B of a dimer is fitted onto chain A" \
  "RMSD 0.27 Å over 99 CA atoms, chains B→A · 922 atoms moved" \
  $G run "$T/4_17wa.gawp" --out "$T/4_17wa.png"
check 4.17 "…and its atoms are there" \
  "-> 0.56 Å" \
  $G run "$T/4_17wa.gawp" --out "$T/4_17wa.png"
check 4.17 "…and unalign puts them back" \
  "chain B — put back where the file has it" \
  $G run "$T/4_17wa.gawp" --out "$T/4_17wa.png"

# **AN EXPORT OF ATOMS WRITES ATOMS.** 2026-12-31. `export chain I as pdb` in
# a script wrote a PNG of the whole figure and no coordinates. Chain I of
# 1ATP is 171 atoms and its sequence 20 residues; chain E's sequence is 350,
# 14 of them with no atoms. No `--export`: nothing is drawn, so no page.
cat > "$T/4_17ce.gawp" <<'EOF_CE'
load fixtures/cif/1atp.cif
select the ligand
export chain I as pdb
export the selection to 4_17ce_site.cif
export chain E as fasta
EOF_CE
check 4.17 "a chain exported as pdb is that chain's atoms" \
  "4_17ce.pdb  171 atom(s) of \`chain I\`, pdb" \
  $G run "$T/4_17ce.gawp"
check 4.17 "…the selection goes to the file the statement names" \
  "4_17ce_site.cif  31 atom(s) of \`selection\`, cif" \
  $G run "$T/4_17ce.gawp"
check 4.17 "…a sequence is the chain's, unobserved residues and all" \
  "4_17ce.fasta  350 residue(s) of \`chain E\`, fasta" \
  $G run "$T/4_17ce.gawp"
check 4.17 "…and the pdb on disk holds 171 atoms and no picture was drawn" \
  "171 0" \
  sh -c "echo \$(grep -c '^ATOM\|^HETATM' '$T/4_17ce.pdb') \$(ls '$T' | grep -c '4_17ce.*png')"
cat > "$T/4_17cf.gawp" <<'EOF_CF'
load fixtures/cif/1atp.cif
export the figure as pdb
EOF_CF
check 4.17 "a figure is not atoms, and the run says so" \
  "is not atoms" \
  $G run "$T/4_17cf.gawp"

# **A SLAB THAT HOLDS A THING, AND A VIEW DOWN ITS LONG AXIS.** 2026-12-31.
# ATP's atoms lie within 8.9 Å of their centre, radii included, so the slab
# is 17.8; chain I is 41.7 Å long and 20.5 across, which is
# `numpy.linalg.eigh` over its centres (38.4, 17.6) and two atomic radii.
cat > "$T/4_17cl.gawp" <<'EOF_CL'
load fixtures/cif/1atp.cif
show the protein as cartoon
look along the long axis of chain I
clip the view to the ligand
clip the view
colour the protein by chain
colour chain E in deep red
colour chain I in blue
use the orthographic view
export at 320x240 as png
EOF_CL
check 4.17 "the view is turned down a chain's own long axis" \
  "look along the long axis of chain I — 41.7 Å long, 20.5 Å across" \
  $G run "$T/4_17cl.gawp" --out "$T/4_17cl.png"
check 4.17 "…a slab is put about the ligand, as thick as it is wide" \
  "clip to the ligand — the view is centred on it, in a slab 17.8 Å thick" \
  $G run "$T/4_17cl.gawp" --out "$T/4_17cl.png"
check 4.17 "…and clipping with no thickness is ten ångströms" \
  "clip to 10 Å" \
  $G run "$T/4_17cl.gawp" --out "$T/4_17cl.png"
check 4.17 "a script asks for parallel rays, and is told what they are" \
  "use the orthographic view — parallel rays: a thing is the same size near and far" \
  $G run "$T/4_17cl.gawp" --out "$T/4_17cl.png"
# A field of view, and what a molecular surface encloses, 2027-01-01.
# 348 Å³ for ATP's 31 atoms; `MolecularVolumeTests` holds the method to a
# sphere's formula and `SurfaceVolumeAgreesWithMeshTests` to the surface
# that is drawn.
cat > "$T/4_17fv.gawp" <<'EOF_FV'
load fixtures/cif/1atp.cif
show the protein as cartoon
use the 40° perspective view
use the 150° perspective view
compute the volume of the ligand
export at 320x240 as png
EOF_FV
check 4.17 "a field of view is an angle, and the view is then in perspective" \
  "use the 40° perspective view — perspective, 40° from the top of the picture to the bottom" \
  $G run "$T/4_17fv.gawp" --out "$T/4_17fv.png"
check 4.17 "…and an angle that is not one is refused aloud" \
  "use the 150° perspective view NOT APPLIED — a field of view is between 5° and 120°" \
  $G run "$T/4_17fv.gawp" --out "$T/4_17fv.png"
check 4.17 "the volume inside a molecular surface is a number" \
  "volume 348 Å³ inside the molecular surface of the ligand · solvent-excluded, 1.4 Å probe" \
  $G run "$T/4_17fv.gawp" --out "$T/4_17fv.png"
# A kinase's motifs live at KLIFS. `--annotate --offline` replays the
# committed recording, and the plain `run` report reads it as the export
# does — it had not, and answered *no KLIFS annotation is loaded* with
# `--annotate` on the command line.
cat > "$T/4_17kl.gawp" <<'EOF_KL'
load 1atp
select the glycine-rich loop
count atoms in selection
export at 320x240 as png
EOF_KL
check 4.17 "a kinase's motifs are replayed from the recording, offline" \
  "count     36 atoms (6 residues)" \
  $G run "$T/4_17kl.gawp" --annotate --offline --out "$T/4_17kl.png"
check 4.17 "…and a single statement reads them too" \
  "selected  36 of 3070 atoms" \
  $G render fixtures/cif/1atp.cif "$T/4_17kr.png" "select the glycine-rich loop" --annotate --offline
# `use the opening look`, 2027-01-01. A chain hidden and the protein
# painted; the sentence takes both back and says how many defaults it
# applied, and the count after it is the count a fresh load gives (2967:
# everything but the 103 waters the opening look hides).
cat > "$T/4_17ol.gawp" <<'EOF_OL'
load 1atp
colour the protein in red
hide chain I
use the opening look
count the visible atoms
export at 320x240 as png
EOF_OL
check 4.17 "the opening look takes back what was done to the figure" \
  "use       the opening look — every style, colour, label and hide before this line is taken back" \
  $G run "$T/4_17ol.gawp" --out "$T/4_17ol.png"
check 4.17 "…and the hidden chain is on show again" \
  "count     2967 atoms" \
  $G run "$T/4_17ol.gawp" --out "$T/4_17ol.png"
# A style comes off a part of what wears it. The opening look shows the
# small molecules as sticks; PyMOL's “hide sticks, resn ATP” names ATP,
# and was a no-op reported as NOT APPLIED.
cat > "$T/4_17hs.gawp" <<'EOF_HS'
load 1atp
hide the sticks of ATP
export at 320x240 as png
EOF_HS
check 4.17 "sticks come off a part of what the opening look put them on" \
  "sticks    the small molecules not in ATP → 2 atoms" \
  $G run "$T/4_17hs.gawp" --out "$T/4_17hs.png"
# Separate objects, Marc's decision of 2027-01-01: a split by chain, a
# tiling, and the combine that takes both back. The distance between the
# two chains is the check that atoms moved and came back.
cat > "$T/4_17ob.gawp" <<'EOF_OB'
load 1atp
split atoms by chain
tile
combine
tile
export at 320x240 as png
EOF_OB
check 4.17 "a structure is split into an object for each chain" \
  "split     2 objects: chain E (2899 atoms), chain I (171 atoms)" \
  $G run "$T/4_17ob.gawp" --out "$T/4_17ob.png"
check 4.17 "…the objects are tiled" \
  "tile      2 objects on a grid of 2 by 1" \
  $G run "$T/4_17ob.gawp" --out "$T/4_17ob.png"
check 4.17 "…and combined again, where the file has them" \
  "combine   2 objects are one again, back where the file has them" \
  $G run "$T/4_17ob.gawp" --out "$T/4_17ob.png"
check 4.17 "…after which there is nothing to tile, and it says so" \
  "NOT APPLIED — there is one object" \
  $G run "$T/4_17ob.gawp" --out "$T/4_17ob.png"
# …and the picture, because the report says "2 by 2" whichever way round
# the four are drawn. The first tiled picture of 1BL8 had them in columns,
# read from the bottom: the camera chose its view again from the tiled
# atoms, and a square grid has no widest direction.
cat > "$T/4_17oq.gawp" <<'EOF_OQ'
load 1bl8
split atoms by chain
tile
hide the legend
export at 480x360 as png
EOF_OQ
$G run "$T/4_17oq.gawp" --out "$T/4_17oq.png" >/dev/null 2>&1
check 4.17 "…and four objects are drawn in the order they are read" \
  "^red teal / magenta green$" \
  python3 -I scripts/quadrant_colours.py "$T/4_17oq.png"
check 4.17 "two flat colours between them take a chain legend away" \
  "legend    dropped: 2 flat colours between them" \
  $G run "$T/4_17cl.gawp" --out "$T/4_17cl.png"

# §1.4's reference register: `call that the site`, then style the name. Four
# statements passed in silence and the figure showed none of them.
# §5.3's pronouns. `label them` failed with "nothing in this structure is
# called 'them'" — true of every structure, and no help to anyone.
check 1.4  "a pronoun refers to the last selection" \
  "colour    residues within 5 Å of the ligand deep red" \
  $G run "$T/pron.gawp" --export nature-single-column --out "$T/pron.png"

check 1.4  "a named selection styles through its name" "the site deep red" \
  $G run "$T/site.gawp" --export nature-single-column --out "$T/site.png"

# GRAMMAR.md §12.2 — "Co-crystal comparison, the daily SBDD job" — is a full
# worked example that loads TWO structures. The second load replaced the first,
# so two went in and one came out, and both per-structure colour lines were
# no-ops. R1: the examples win.
cat > "$T/spec122.gawp" <<'S'
load 1ubi as the mutant
load 1ubq as wild type
align the mutant to wild type by their CA atoms
show both as cartoon
colour wild type in light grey
colour the mutant in light pink
show residues of the mutant that moved more than 0.2 Å from wild type as sticks
label them with their names
export at 1200x900 as png
S

cat > "$T/both.gawp" <<'S'
load 1ubq as first
load 1crn as second
hide water
show both as spheres
export at 1200x900 as png
S
# §12.2's `show both as cartoon`. `both` threw as an unbuilt session noun, and
# §5's defaults then overrode the style the script DID state.
cat > "$T/rb.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
colour the protein by rainbow
export at 1200x900 as png
S
# `by rainbow` refused alongside conservation and RMSF — but a spectrum from
# N to C is a position along the chain, which every coordinate file carries.
# `position in chain` is the LEGEND's title and says nothing about direction,
# which is the half of this claim that matters. The colour line names the ends.
check 4.3  "rainbow runs N to C, with the ends named" "N→C per chain" \
  $G run "$T/rb.gawp" --export nature-single --out "$T/rb.png"

# `colour by hydrophobicity` and `by secondary structure` refused with "needs
# data a coordinate file does not carry" — true of PAE, false of these two.
cat > "$T/ss.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
colour the protein by secondary structure
export at 1200x900 as png
S
check 4.3  "secondary structure colours from DSSP" \
  "secondary structure, 3 entries" \
  $G run "$T/ss.gawp" --export nature-single --out "$T/ss.png"

cat > "$T/hp.gawp" <<'S'
load 1ubq
hide water
show the protein as cartoon
colour the protein by hydrophobicity
export at 1200x900 as png
S
check 4.3  "hydrophobicity colours, with its scale named" "Kyte" \
  $G run "$T/hp.gawp" --export nature-single --out "$T/hp.png"

# §10's v1 list says "all fourteen styles". Three of them — lines, ball and
# stick, dots — were marked unrenderable and fell back to plain spheres, so
# three names gave one picture.
for ST in lines "ball and stick" dots; do
  cat > "$T/style.gawp" <<S
load 1crn
hide water
show the protein as $ST
export at 1200x900 as png
S
  out=$($G run "$T/style.gawp" --export nature-single \
        --out "$T/style_${ST// /_}.png" 2>&1)
  if printf '%s' "$out" | grep -q "NOT DRAWN"; then
    printf '  %-5s ✘ %s\n' 10 "style '$ST' is still not drawn"; fail=$((fail+1))
  else
    printf '  %-5s ✔ %s\n' 10 "style '$ST' is drawn"; pass=$((pass+1))
  fi
done

# §3's `with N Å carve` — "the most common surface idiom in med-chem figures",
# a v1 item that parsed WITH its target and recorded neither radius nor target.
# **THE NUMBER WAS 8472 AND IT MEASURED THE MESHER, NOT THE CARVE.**
#
# Frozen exact counts are the defect this repository keeps meeting: they are
# green for months and then break on an edit that has nothing to do with what
# they claim to check. This one broke on 2026-12-07, when triangles that
# straddle a colour boundary began to be split — the carve was untouched and
# still removed 94% of the mesh, and the check failed because 8472 had become
# 11293.
#
# So it asks what the sentence promises instead: the carve ran, it took most
# of the surface away, and what is left is still a surface. A mesh that got
# finer passes; a carve that silently did nothing, or that removed
# everything, does not.
carve_out=$($G run "$T/carve.gawp" --export nature-single \
  --out "$T/carve.png" 2>&1)
carve_before=$(printf '%s' "$carve_out" \
  | sed -n 's/^carve .* \([0-9][0-9]*\) → .*/\1/p' | head -1)
carve_after=$(printf '%s' "$carve_out" \
  | sed -n 's/^carve .*→ \([0-9][0-9]*\) triangles.*/\1/p' | head -1)
if [ -n "$carve_before" ] && [ -n "$carve_after" ] \
   && [ "$carve_after" -gt 0 ] \
   && [ $((carve_after * 4)) -lt "$carve_before" ]; then
  printf '  %-5s ✔ %s\n' 3 "a surface carves to its target"
  pass=$((pass+1))
else
  printf '  %-5s ✘ %s\n' 3 "a surface carves to its target"
  printf '        carved %s → %s triangles\n' \
    "${carve_before:-no count}" "${carve_after:-no count}"
  fail=$((fail+1))
fi

# §3's `with outlines` — a v1 item that parsed, round-tripped, and produced a
# pixel-identical figure. Six decorations were silent no-ops.
check 3    "with outlines draws cel-shaded edges" "edge pixels" \
  $G run "$T/outl.gawp" --export nature-single --out "$T/outl.png"
check 3    "a decoration that does nothing says why" "models no hydrogens" \
  $G run "$T/dec.gawp" --export nature-single --out "$T/dec.png"

# **AND ONE THAT SAID IT HAD DONE SOMETHING IT HAD NOT — 2026-12-20.** A
# decoration travels on the STYLE statement: the renderer takes its cartoon
# options from the last `show … as <polymer style>` that resolves, so a
# decoration-only sentence carries no style and never reaches the ribbon. The
# note said *strand arrowheads off* either way. Measured: the standalone
# spelling is 0 px against the figure WITH arrows, where the inline spelling
# moves 46,990 (4.26%).
#
# Both halves are checked, because a note that is right about one case and
# wrong about the other is what this was. `CartoonOptionMenuTests` asserts the
# same rule for every menu sentence; nothing asserted it for a typed one, and
# these two run the CLI, which is the only place the note exists.
cat > "$T/arrow_alone.gawp" <<'S'
load 1ubq
show the protein as cartoon
show the protein without arrows
export at 1200x900 as png
S
# **2026-12-30: IT REACHES THE RIBBON NOW.** The note above was made honest
# and the sentence was left doing nothing; `show the nucleic acid with base
# blocks` had the same defect and a note that still said "applied". The
# renderer now lays an option said on a later line over the style
# statement's own (`SaidOnItsOwnTests`), so the standalone spelling is the
# inline one — and the note, which reads the ribbon's real options, says so.
# The NOT APPLIED branch stays in the CLI for a figure with no cartoon to
# carry it.
check 3    "a decoration on a line of its own reaches the ribbon" \
  "strand arrowheads off" \
  $G run "$T/arrow_alone.gawp" --export nature-single --out "$T/arr1.png"

cat > "$T/arrow_inline.gawp" <<'S'
load 1ubq
show the protein as cartoon without arrows
export at 1200x900 as png
S
check 3    "and on the style statement it really applies" \
  "strand arrowheads off" \
  $G run "$T/arrow_inline.gawp" --export nature-single --out "$T/arr2.png"

# §12.1 AS THE SPEC WRITES IT. The measurement's second operand is a PRONOUN
# — `between ATP and those sidechains` — which failed, so the §3 frozen record
# was missing from a figure whose script claimed it.
check 12.1 "the measurement resolves a pronoun operand" "15 bonds" \
  $G run "$T/s121.gawp" --export nature-single-column --out "$T/s121.png"
# STYLE.md §10 lists transparency in v1. The modifier parsed, round-tripped,
# and the figure was byte-identical with and without it.
check 12.1 "transparency reaches the figure" "pixels blended" \
  $G run "$T/s121.gawp" --export nature-single-column --out "$T/s121b.png"

# §12.2 AS THE SPEC WRITES IT, end to end. R1: the examples win.
check 12.2 "the whole worked example runs" "residues named" \
  $G run "$T/spec122.gawp" --export nature-single-column --out "$T/s122.png"

check 12.2 "both resolves in a two-structure session" "compose   second" \
  $G run "$T/both.gawp" --export nature-single-column --out "$T/both.png"

check 12.2 "two structures compose into one figure" "compose   the mutant" \
  $G run "$T/sbdd.gawp" --export nature-single-column --out "$T/sbdd.png"
check 12.2 "align freezes its RMSD into the script" "RMSD 0.09" \
  $G run "$T/sbdd.gawp" --export nature-single-column --out "$T/sbdd2.png"
check 12.2 "each structure takes its own colour" "wild type light grey" \
  $G run "$T/sbdd.gawp" --export nature-single-column --out "$T/sbdd3.png"

check 4.18 "connectors with egress class and licence" "CC0" \
  $G connectors

# ── 4c.1: §1.5's two questions ────────────────────────────────────────
#
# Both terms parsed and were refused for weeks, which no check here would
# have caught: the audit asserts what a command PRINTS, and a refusal
# prints. So these assert the counts and the authority line, not that the
# words are accepted.
check 4c.1 "a crystal contact selects residues" "residues       [1-9]" \
  $G select fixtures/cif/1atp.cif "residues a crystal contact"

# §1.5 writes the term with `at`, and that spelling did not parse at all.
check 4c.1 "the spelling §1.5 itself uses parses" "residues       [1-9]" \
  $G select fixtures/cif/1atp.cif "residues at a crystal contact"

# **HAEMOGLOBIN.** 1HHO's assembly is `1,2` where operator 2 is a crystal
# symmetry operation (7_555): the tetramer interface is made by a symop and
# is biological. A classifier that asked only "did a symop make it" would
# get this backwards, and this is the structure it would be most wrong
# about.
check 4c.1 "the tetramer interface is biological" "in the assembly" \
  $G select fixtures/cif/1hho.cif "residues a biological interface"

# And the answer names its authority, because "PISA-style" is what the
# spec asks for and the depositor's assembly is what GAWP uses.
check 4c.1 "the classification states its source" "not a PISA-style" \
  $G select fixtures/cif/1hho.cif "residues a biological interface"

# And it names the OPERATOR, not only GAWP's index for it: this file calls
# the same operation `7_555`, so a bare `symop 8` sends the reader to the
# wrong row of the wrong table.
check 4c.1 "the mate names its operator" "(y,x,-z)" \
  $G select fixtures/cif/1hho.cif "residues a biological interface"

# **A FILE WITH NO CRYSTAL IS TOLD SO.** An empty selection would read as
# "no residue is at a crystal contact", which is a claim about a crystal
# this file does not describe.
check 4c.1 "a predicted model is refused by name" "states no unit cell" \
  $G select fixtures/synthetic/synth-pred.cif "residues a crystal contact"

# **THE THIRD DEAD TERM.** `touching a symmetry mate` is in §5.1's own EBNF
# and answered *"nothing in this structure is called 'a symmetry mate'"* —
# a sentence that is false twice over. It is the union of the other two, so
# a check on the count also checks that the split above is a partition: 44
# residues here, 22 + 22 there.
check 4c.1 "touching a symmetry mate is the union of the two" "residues       44" \
  $G select fixtures/cif/1hho.cif "residues touching a symmetry mate"

# And it is refused on the same ground, by the same sentence: a term that
# needs the lattice says so whichever of the three spellings asks.
check 4c.1 "the mate filter is refused without a cell" "states no unit cell" \
  $G select fixtures/synthetic/synth-pred.cif "residues touching a symmetry mate"

echo
echo "  $pass passed, $fail failed"
[ "$fail" -eq 0 ]
