#!/usr/bin/env bash
# The §6 gates under the decoder the product actually SHIPS.
#
# `run_model.sh` evaluates unconstrained and `run_constrained.sh` evaluates with
# the mask on every token. Neither is what ships: the first fails grammar
# validity at 99.51%, the second fails exact match at 94.17%, and reporting the
# favourable column of each would be dishonest. The shipping decoder is
# TWO-PASS — decode free, consult the mask only where the grammar rejects the
# result — and it is the only configuration that passes all seven.
#
# This replaces a script that lived in /tmp while the gates were being closed.
# A result nobody can reproduce is not a result, so the runner belongs in the
# repository beside the numbers it produced.
#
# Usage: ./eval/run_gates.sh [model] [limit] [out-tag]
set -euo pipefail
cd "$(dirname "$0")/.."
export UV_PROJECT_ENVIRONMENT="${UV_PROJECT_ENVIRONMENT:-$HOME/.gawp-venv/ml}"
export UV_PYTHON_PREFERENCE=only-managed
export TOKENIZERS_PARALLELISM=false

MODEL="${1:-out/gawp_qwen3-1.7b_250k_r4_fused}"
LIMIT="${2:-700}"
TAG="${3:-$(basename "$MODEL")}"
OUT="eval/preds/gates_$TAG"
CLI=../.build/release/gawp-cli
mkdir -p "$OUT"

if [ ! -x "$CLI" ]; then
  echo "error: $CLI not built — run: swift build -c release" >&2
  exit 1
fi

run () {  # split bucket
  echo "=== $1 ($2) ==="
  uv run python eval/constrained.py --model "$MODEL" \
    --data "data/phase3/$1.jsonl" --out "$OUT/$1.jsonl" \
    --bucket "$2" --limit "$LIMIT" --cli "$CLI"
}

# Each split is tagged into its own BUCKET so each gate scores its own
# population. Reporting an adversarial score over the whole set is how a hard
# gate becomes easy.
run valid main
run test sealed
run heldout-family heldout-family
run adversarial adversarial

echo "=== scoring ==="
cd ..
./.build/release/gawp-cli eval \
  "ml/$OUT/valid.jsonl" "ml/$OUT/test.jsonl" \
  "ml/$OUT/heldout-family.jsonl" "ml/$OUT/adversarial.jsonl"
