#!/usr/bin/env bash
# The §6 gates under CONSTRAINED decoding — the decoder the product ships.
set -euo pipefail
cd "$(dirname "$0")/.."
export UV_PROJECT_ENVIRONMENT="${UV_PROJECT_ENVIRONMENT:-$HOME/.gawp-venv/ml}"
export UV_PYTHON_PREFERENCE=only-managed
export TOKENIZERS_PARALLELISM=false
MODEL="${1:-out/gawp_qwen3-1.7b_250k_r4_fused}"
LIMIT="${2:-200}"
OUT="eval/preds/constrained"
mkdir -p "$OUT"
run () {
  uv run python eval/constrained.py --model "$MODEL" \
    --data "data/phase3/$1.jsonl" --out "$OUT/$1.jsonl" \
    --bucket "$2" --limit "$LIMIT" --cli ../.build/release/gawp-cli
}
run valid main
run test sealed
run heldout-family heldout-family
run adversarial adversarial
cd ..
./.build/release/gawp-cli eval \
  "ml/$OUT/valid.jsonl" "ml/$OUT/test.jsonl" \
  "ml/$OUT/heldout-family.jsonl" "ml/$OUT/adversarial.jsonl"
