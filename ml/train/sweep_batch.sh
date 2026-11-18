#!/usr/bin/env bash
# LLM.md §5's explicit open question: "raise --batch-size well above 32 (memory
# is nowhere near the limit at 128 GB) to improve utilisation. Worth a short
# sweep before committing to the production run."
#
# GAWP statements are ~18 tokens, so a batch of 32 packs only ~570 tokens and
# the step is launch-latency bound rather than compute bound — which is exactly
# the regime where a bigger batch is close to free.
set -euo pipefail
cd "$(dirname "$0")/.."
export UV_PROJECT_ENVIRONMENT="${UV_PROJECT_ENVIRONMENT:-$HOME/.gawp-venv/ml}"
export UV_PYTHON_PREFERENCE=only-managed
export TOKENIZERS_PARALLELISM=false
mkdir -p logs out

# NOT piped into grep. The first version ended the pipeline with
# `grep -E "Iter |..."`, which matched nothing — this mlx-lm prints a lowercase
# `iter` header wrapped in ANSI colour — so grep exited 1, and `pipefail` plus
# `set -e` aborted the sweep after the first configuration. It looked like a
# training failure and was a shell bug.
for bs in 32 64 128 256; do
  echo "=== batch-size $bs ==="
  start=$(date +%s)
  uv run python -m mlx_lm lora \
    --model models/Qwen3-1.7B --data data/phase3 \
    --train --fine-tune-type lora -c train/lora.yaml \
    --num-layers -1 --batch-size "$bs" --max-seq-length 128 \
    --learning-rate 1e-4 --mask-prompt --seed 20261118 \
    --iters 40 --steps-per-report 10 --steps-per-eval 1000 \
    --save-every 1000 --val-batches 2 \
    --adapter-path "out/sweep_bs$bs" \
    > "logs/sweep_bs$bs.log" 2>&1 || echo "  bs=$bs FAILED (see log)"
  echo "  wall $(( $(date +%s) - start ))s"
done
echo "=== sweep done ==="
