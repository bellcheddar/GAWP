#!/usr/bin/env bash
# Predict and score one model over every §6 population. Takes a model PATH
# rather than a base+adapter pair, so a fused or quantised checkpoint is
# evaluated by exactly the same code as an adapter.
set -euo pipefail
cd "$(dirname "$0")/.."
export UV_PROJECT_ENVIRONMENT="${UV_PROJECT_ENVIRONMENT:-$HOME/.gawp-venv/ml}"
export UV_PYTHON_PREFERENCE=only-managed
export TOKENIZERS_PARALLELISM=false

MODEL="$1"
TAG="$2"
LIMIT="${3:-700}"
OUT="eval/preds/$TAG"
mkdir -p "$OUT"

run () {
  uv run python eval/predict.py \
    --model "$MODEL" \
    --data "data/phase3/$1.jsonl" --out "$OUT/$1.jsonl" \
    --bucket "$2" --limit "$LIMIT"
}
run valid main
run test sealed
run heldout-family heldout-family
run adversarial adversarial

cd ..
echo "--- gates for $TAG ---"
./.build/release/gawp-cli eval \
  "ml/$OUT/valid.jsonl" "ml/$OUT/test.jsonl" \
  "ml/$OUT/heldout-family.jsonl" "ml/$OUT/adversarial.jsonl" || true
