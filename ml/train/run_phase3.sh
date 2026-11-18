#!/usr/bin/env bash
# Task 3.7 — the production LoRA run. LLM.md §5.
#
# Artifact naming: project_model_tokens_round (LLM.md §0.1) →
# gawp_qwen3-1.7b_250k_r2. Round 2, because round 1's corpus was split by pair
# and its evaluation measured memorisation (see BENCHMARKS.md).
set -euo pipefail
cd "$(dirname "$0")/.."
export UV_PROJECT_ENVIRONMENT="${UV_PROJECT_ENVIRONMENT:-$HOME/.gawp-venv/ml}"
export UV_PYTHON_PREFERENCE=only-managed
export WANDB_PROJECT=gawp
export TOKENIZERS_PARALLELISM=false
mkdir -p out logs

NAME=gawp_qwen3-1.7b_250k_r2

# batch 128 from the 2026-11-18 sweep: largest that fits (256 OOMs), ~2× the
# throughput of 32. 3 epochs over 250k = 5,859 steps.
WANDB_NAME=$NAME \
uv run python -m mlx_lm lora \
  --model models/Qwen3-1.7B \
  --data data/phase3 \
  --train --fine-tune-type lora -c train/lora.yaml \
  --num-layers -1 \
  --batch-size 128 \
  --max-seq-length 128 \
  --learning-rate 1e-4 \
  --mask-prompt \
  --seed 20261118 \
  --iters 5859 \
  --steps-per-report 50 \
  --steps-per-eval 500 \
  --save-every 500 \
  --val-batches 40 \
  --report-to wandb --project-name gawp \
  --adapter-path "out/$NAME" \
  2>&1 | tee "logs/$NAME.log"

echo "=== training done: out/$NAME ==="
