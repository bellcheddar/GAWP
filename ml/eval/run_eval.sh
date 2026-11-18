#!/usr/bin/env bash
# Task 3.8 — run the trained adapter over every §6 population, then score.
#
# Scoring is done by `gawp-cli eval`, which shares the real parser and the real
# selection engine: execution equivalence has to RUN statements against a
# structure, and a second implementation in Python would be a second thing to be
# wrong.
#
# Each split is tagged into its own BUCKET so each gate scores its own
# population. Reporting an adversarial score over the whole set is how a hard
# gate becomes easy.
set -euo pipefail
cd "$(dirname "$0")/.."
export UV_PROJECT_ENVIRONMENT="${UV_PROJECT_ENVIRONMENT:-$HOME/.gawp-venv/ml}"
export UV_PYTHON_PREFERENCE=only-managed
export TOKENIZERS_PARALLELISM=false

ADAPTER="${1:-out/gawp_qwen3-1.7b_250k_r2}"
LIMIT="${2:-500}"       # per split; 0 means all
OUT="eval/preds/$(basename "$ADAPTER")"
mkdir -p "$OUT"

# valid → the `main` bucket: exact match and execution equivalence read it.
# sealed test → also `main`, being the template-disjoint generalisation set.
# heldout-family and adversarial have gates of their own.
run () {  # split bucket
  echo "=== $1 ($2) ==="
  uv run python eval/predict.py \
    --model models/Qwen3-1.7B --adapter "$ADAPTER" \
    --data "data/phase3/$1.jsonl" --out "$OUT/$1.jsonl" \
    --bucket "$2" --limit "$LIMIT"
}

run valid main
run test sealed
run heldout-family heldout-family
run adversarial adversarial

echo "=== scoring ==="
cd ..
./.build/release/gawp-cli eval \
  "ml/$OUT/valid.jsonl" "ml/$OUT/test.jsonl" \
  "ml/$OUT/heldout-family.jsonl" "ml/$OUT/adversarial.jsonl"
