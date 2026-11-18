#!/usr/bin/env bash
# Task 3.9 — fuse the adapter, quantise to 4-bit, RE-RUN THE FULL EVAL.
#
# LLM.md §7's pipeline:
#     train bf16 → fuse adapter → quantise to 4-bit → RE-RUN THE FULL EVAL SUITE
#
# with the reason stated: "Exact-match sometimes regresses a point or two under
# quantisation. Know before shipping."
#
# BUILD.md's acceptance criterion is "exact-match regression ≤1 point, else keep
# bf16", so this script measures BOTH and leaves the decision to the numbers.
# It does not pick for you, and it never deletes the bf16 artifact — the whole
# point is to have something to fall back to.
set -euo pipefail
cd "$(dirname "$0")/.."
export UV_PROJECT_ENVIRONMENT="${UV_PROJECT_ENVIRONMENT:-$HOME/.gawp-venv/ml}"
export UV_PYTHON_PREFERENCE=only-managed
export TOKENIZERS_PARALLELISM=false

ADAPTER="${1:-out/gawp_qwen3-1.7b_250k_r3}"
LIMIT="${2:-700}"
NAME="$(basename "$ADAPTER")"
FUSED="out/${NAME}_fused"
QUANT="out/${NAME}_q4"

echo "=== 1. fuse the adapter into the base weights ==="
rm -rf "$FUSED"
uv run python -m mlx_lm fuse \
  --model models/Qwen3-1.7B \
  --adapter-path "$ADAPTER" \
  --save-path "$FUSED"

echo "=== 2. quantise to 4-bit ==="
rm -rf "$QUANT"
uv run python -m mlx_lm convert \
  --hf-path "$FUSED" \
  --mlx-path "$QUANT" \
  -q --q-bits 4

du -sh "$FUSED" "$QUANT" | sed 's/^/  /'

# The fused bf16 model takes no adapter; the quantised one likewise. Both are
# evaluated through the same harness so the comparison is apples to apples.
echo "=== 3. eval the fused bf16 model ==="
./eval/run_model.sh "$FUSED" "bf16" "$LIMIT"

echo "=== 4. eval the 4-bit model ==="
./eval/run_model.sh "$QUANT" "q4" "$LIMIT"

echo "=== 5. the decision ==="
echo "Compare the two gate tables above. BUILD.md task 3.9: ship 4-bit only if"
echo "exact match regresses by 1 point or less; otherwise keep bf16."
