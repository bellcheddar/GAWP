#!/bin/bash
# spec-statements.sh — every verb-initial backticked span in a spec, run
# through GAWP's own parser.
#
# **WHY IT IS IN `scripts/` AND NOT A SCRATCH FILE.** This check has caught
# the same mistake three times: writing a CLAUSE in backticks — `at model 1`
# — which reads as a sentence GAWP cannot parse. On 2026-12-23 the scratch
# copy was removed by a routine cleanup and nothing noticed until I reached
# for it. A check I depend on does not live somewhere a cleanup can delete.
#
# **A FAILING SPAN IS NOT AUTOMATICALLY A DEFECT.** The specs quote sentences
# precisely BECAUSE GAWP refuses them (`colour the protein by bananas`), and
# they use placeholders (`show NOUN as STYLE`) and elisions (`colour … by …`).
# Placeholders and elisions are skipped by shape. Everything else that does
# not parse is compared against a RECORDED BASELINE, so this reports what is
# NEW since the baseline was taken, which is the only thing I ever used it
# for. Adding a deliberate refusal to a document means adding its line here.
#
#   ./scripts/spec-statements.sh            report spans not in the baseline
#   ./scripts/spec-statements.sh --baseline rewrite the baseline from today
set -uo pipefail
cd "$(dirname "$0")/.."
CLI=./.build/release/gawp-cli
[ -x "$CLI" ] || CLI=./.build/debug/gawp-cli
[ -x "$CLI" ] || { echo "spec      no gawp-cli built" >&2; exit 1; }
BASE=resources/spec-statements-baseline.txt
OUT=$(mktemp); trap 'rm -f "$OUT"' EXIT

for f in *.md; do
  # **ONLY THE SPECS THAT ARE CHECKED IN.** `*.md` took every Markdown
  # file in the root, including ones git ignores. On 2026-12-30 a README
  # generator was run in this directory while the gate was running; it
  # leaves `README.polished.md`, a machine copy of the README with its
  # spans re-set, and 63 of those were reported as new sentences GAWP
  # cannot parse — a red gate for a file nobody wrote and nothing ships.
  # A file git ignores is not a spec.
  git check-ignore -q "$f" 2>/dev/null && continue
  python3 -I - "$f" <<'PY' > "$OUT.spans"
import re, sys, io
src = io.open(sys.argv[1], encoding="utf-8").read()
src = re.sub(r"```.*?```", "", src, flags=re.S)   # fenced blocks are scripts
seen = set()
for m in re.findall(r"`([^`\n]+)`", src):
    t = " ".join(m.split())
    if " " not in t or t in seen:
        continue
    # **NO VERB GATE.** The first version only looked at verb-initial spans
    # and so could not see `at model 1` — a CLAUSE, which is the exact
    # mistake this check was built for and has caught three times. Inverting
    # it found that in one run. The baseline is what keeps a broad net quiet.
    if not t[0].islower():
        continue
    # A placeholder or an elision is not a sentence anybody can run.
    if "…" in t or "..." in t or "_" in t:
        continue
    if re.search(r"\b[A-Z]{2,}\b", t):            # NOUN, STYLE, PROPERTY
        continue
    if re.search(r"[(){}<>|=/]|\.swift|\.md|\.sh|\.py", t):
        continue
    seen.add(t)
    print(t)
PY
  while IFS= read -r stmt; do
    $CLI parse "$stmt" >/dev/null 2>&1 || echo "$f: $stmt"
  done < "$OUT.spans"
  rm -f "$OUT.spans"
done | sort -u > "$OUT"

if [ "${1-}" = "--baseline" ]; then
  mkdir -p "$(dirname "$BASE")"
  cp "$OUT" "$BASE"
  echo "spec      baseline rewritten: $(wc -l < "$BASE" | tr -d ' ') recorded spans"
  exit 0
fi

[ -f "$BASE" ] || { echo "spec      no baseline at $BASE; run --baseline" >&2; exit 1; }
NEW=$(comm -23 "$OUT" "$BASE")
if [ -n "$NEW" ]; then
  echo "spec      these backticked spans are new since the baseline and"
  echo "spec      GAWP cannot parse them. A clause is not a sentence —"
  echo "spec      write it unbackticked, or record it in $BASE."
  echo "$NEW" | sed 's/^/  ✘ /'
  exit 1
fi
echo "spec      ✔ every new backticked statement in the specs parses ($(wc -l < "$BASE" | tr -d ' ') recorded)"
