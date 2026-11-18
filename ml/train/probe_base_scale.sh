#!/usr/bin/env bash
# Short base-arm probe at the standard LoRA scale, to establish whether the
# base arm's failure is a hyperparameter artefact before gate G1 is decided.
set -euo pipefail
cd "$(dirname "$0")/.."
export UV_PROJECT_ENVIRONMENT="${UV_PROJECT_ENVIRONMENT:-$HOME/.gawp-venv/ml}"
export UV_PYTHON_PREFERENCE=only-managed
export WANDB_PROJECT=gawp
export TOKENIZERS_PARALLELISM=false
mkdir -p out logs

WANDB_NAME=gawp_qwen3-1.7b-base_20k_r3 \
uv run python -m mlx_lm lora --model models/Qwen3-1.7B-Base --data data/smoke-pc \
  --train --fine-tune-type lora -c train/lora_scale2.yaml \
  --num-layers -1 --batch-size 32 --max-seq-length 128 \
  --learning-rate 1e-4 --mask-prompt --seed 20261117 \
  --steps-per-report 25 --steps-per-eval 200 --save-every 400 \
  --val-batches 20 --report-to wandb --project-name gawp \
  --iters 600 --adapter-path out/gawp_qwen3-1.7b-base_20k_r3 \
  2>&1 | tee logs/gawp_qwen3-1.7b-base_20k_r3.log
