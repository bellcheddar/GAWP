#!/usr/bin/env bash
# Base arm, run fairly (task 1.17, gate G1).
#
# Rounds 1 and 2 did not compare base against instruct. They compared instruct
# against "base model + a chat template it was never trained on + a prompt
# format discarded at training time + a train/inference mismatch".
#
# The cause: mlx-lm's CompletionsDataset does NOT train on raw prompt+completion
# text. It wraps both in apply_chat_template. Qwen3-1.7B-Base ships a ChatML
# template, so the `### Request / ### Statement` scaffolding in data/smoke-pc
# was silently nested inside <|im_start|>user ... <|im_end|> and an empty
# <think></think> block was injected into every target — while the eval fed raw
# text with no template at all. The base model has never been trained on those
# control tokens, which is the ~1.32 loss floor that neither the learning rate
# (1e-4 → 2e-5) nor the LoRA scale (20.0 → 2.0) could move.
#
# So the arms are made to differ in exactly ONE thing: the checkpoint. Same
# chat corpus, same template, same hyperparameters as the instruct arm.
set -euo pipefail
cd "$(dirname "$0")/.."
export UV_PROJECT_ENVIRONMENT="${UV_PROJECT_ENVIRONMENT:-$HOME/.gawp-venv/ml}"
export UV_PYTHON_PREFERENCE=only-managed
export WANDB_PROJECT=gawp
export TOKENIZERS_PARALLELISM=false
mkdir -p out logs

WANDB_NAME=gawp_qwen3-1.7b-base_20k_r4 \
uv run python -m mlx_lm lora --model models/Qwen3-1.7B-Base --data data/smoke \
  --train --fine-tune-type lora -c train/lora.yaml \
  --num-layers -1 --batch-size 32 --max-seq-length 128 \
  --learning-rate 1e-4 --mask-prompt --seed 20261117 \
  --steps-per-report 25 --steps-per-eval 200 --save-every 300 \
  --val-batches 20 --report-to wandb --project-name gawp \
  --iters 600 --adapter-path out/gawp_qwen3-1.7b-base_20k_r4 \
  2>&1 | tee logs/gawp_qwen3-1.7b-base_20k_r4.log
