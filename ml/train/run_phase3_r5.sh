#!/usr/bin/env bash
# Round 5 — the same run as round 4 on a MATERIALLY BETTER CORPUS. LLM.md §5.
#
# What changed is the data, and only the data:
#
#   generator ②      51,600 pairs  →  200,000 (§4's target, now met)
#   grounded entries  4 structures →  110
#   grounded shapes  12           →  20
#   held-out family   899 pairs    →  1,120
#
# EVERY HYPERPARAMETER IS HELD AT ROUND 4'S VALUE on purpose. Round 4 passed six
# of seven gates, and the seventh closed on decoder wiring rather than model
# capacity — so changing the corpus AND the schedule together would produce a
# number nobody could attribute. The whole history of this project says the
# corpus is the lever (see BENCHMARKS.md: "every gate that moved, moved because
# of the corpus or the harness"), and the way to confirm that is to move the
# corpus alone.
#
# The specific hypothesis being tested: round 4's residual errors were synonym
# and pluralisation coverage — solvent → water, polymer → the protein,
# metal → metals — and the adversarial gate passed by two cases out of 700. If
# the corpus is the lever, that margin should widen. If it does not, the lever
# is somewhere else and that is worth knowing too.
set -euo pipefail
cd "$(dirname "$0")/.."
export UV_PROJECT_ENVIRONMENT="${UV_PROJECT_ENVIRONMENT:-$HOME/.gawp-venv/ml}"
export UV_PYTHON_PREFERENCE=only-managed
export WANDB_PROJECT=gawp
export TOKENIZERS_PARALLELISM=false
mkdir -p out logs

NAME=gawp_qwen3-1.7b_250k_r5

# batch 128 from the 2026-11-18 sweep: largest that fits (256 OOMs), ~2× the
# throughput of 32.
#
# 1,500 steps, not 3 epochs' 5,859. Round 2 reached train loss 0.002 and val
# 0.043 by step 500, and its gate failures were traced to LABEL BUGS rather
# than undertraining — 443 of 445 held-out-family misses were a corpus bug that
# gave the input one colour and the target another. The one genuine weakness was
# punctuation robustness (adversarial 88.29%), which is now TAUGHT rather than
# only tested, so a little over three times round 2's steps is the lever that
# fits the evidence. §5's eval-gating means stopping when the gates pass, not
# running a fixed number of epochs.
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
  --iters 900 \
  --steps-per-report 50 \
  --steps-per-eval 500 \
  --save-every 500 \
  --val-batches 40 \
  --report-to wandb --project-name gawp \
  --adapter-path "out/$NAME" \
  2>&1 | tee "logs/$NAME.log"

echo "=== training done: out/$NAME ==="
