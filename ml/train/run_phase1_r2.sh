#!/usr/bin/env bash
# Phase 1 round 2 (BUILD.md 1.17, gate G1).
#
# Round 1 produced two unusable arms and both causes are fixed here:
#
#  1. The corpus split by PAIR, so 99.7% of held-out targets had been trained on.
#     Round 2 trains on a corpus split by TARGET (valid) and by TEMPLATE (test),
#     so the sealed test contains sentence shapes the model has never seen.
#  2. The base arm diverged: loss spiked 2.87 -> 4.31 by iter 50, collapsed to a
#     flat 1.31 and never moved again, and the adapter scored 0% exact while the
#     UNTRAINED base model scored 25%. Training made it worse, which is a
#     hyperparameter failure, not evidence that base models are unsuitable. The
#     base arm therefore gets a 5x lower learning rate; everything else is held
#     constant so the comparison stays honest.
set -euo pipefail

cd "$(dirname "$0")/.."

# The virtualenv MUST live outside ~/Documents. iCloud Drive syncs that tree and
# evicts cold files to placeholders; transformers 5.x walks all ~5,458 of its
# own .py files at import time, so each becomes a network fetch. Measured:
# 806 ms/file, ~70 min for one `import transformers`, at 0% CPU.
export UV_PROJECT_ENVIRONMENT="${UV_PROJECT_ENVIRONMENT:-$HOME/.gawp-venv/ml}"
export UV_PYTHON_PREFERENCE=only-managed
export WANDB_PROJECT=gawp
export TOKENIZERS_PARALLELISM=false
mkdir -p out logs

common=(--train --fine-tune-type lora -c train/lora.yaml
        --num-layers -1 --batch-size 32 --max-seq-length 128
        --mask-prompt --seed 20261117
        --steps-per-report 25 --steps-per-eval 250 --save-every 500
        --val-batches 20 --report-to wandb --project-name gawp)

echo "=== 1.17a round 2: instruct, 2000 iters, lr 1e-4 ==="
WANDB_NAME=gawp_qwen3-1.7b_20k_r2 \
uv run python -m mlx_lm lora --model models/Qwen3-1.7B --data data/smoke \
  "${common[@]}" --learning-rate 1e-4 --iters 2000 \
  --adapter-path out/gawp_qwen3-1.7b_20k_r2 \
  2>&1 | tee logs/gawp_qwen3-1.7b_20k_r2.log

echo "=== 1.17b round 2: base, 2000 iters, lr 2e-5 (r1 diverged at 1e-4) ==="
WANDB_NAME=gawp_qwen3-1.7b-base_20k_r2 \
uv run python -m mlx_lm lora --model models/Qwen3-1.7B-Base --data data/smoke-pc \
  "${common[@]}" --learning-rate 2e-5 --iters 2000 \
  --adapter-path out/gawp_qwen3-1.7b-base_20k_r2 \
  2>&1 | tee logs/gawp_qwen3-1.7b-base_20k_r2.log

echo "=== done ==="
