#!/usr/bin/env bash
# BUILD.md tasks 1.16 (throughput) and 1.17 (base-vs-instruct smoke).
# Artifact naming: project_model_tokens_round (LLM.md §0.1).
set -euo pipefail
# The ml venv must be built on a uv-MANAGED interpreter. Built on anaconda's
# python, MLX dlopens anaconda's MPICH libmpi.dylib and aborts with SIGABRT
# (it requires Open MPI). See BUILD.md host toolchain note.
cd "$(dirname "$0")/.."
# The virtualenv MUST live outside ~/Documents. iCloud Drive syncs that tree and
# evicts cold files to placeholders; transformers 5.x walks all ~5,458 of its
# own .py files at import time to build its import structure, so every one of
# them becomes a network fetch. Measured: 806 ms/file, i.e. ~70 min for a single
# `import transformers`, at 0% CPU. Training survived it only because mlx-lm
# touches a dozen of those files, not all of them. Keeping the venv off the
# synced tree takes the same import to 1.7 s.
export UV_PROJECT_ENVIRONMENT="${UV_PROJECT_ENVIRONMENT:-$HOME/.gawp-venv/ml}"
export UV_PYTHON_PREFERENCE=only-managed

export WANDB_PROJECT=gawp
export TOKENIZERS_PARALLELISM=false
mkdir -p out logs

common=(--train --fine-tune-type lora -c train/lora.yaml
        --num-layers -1 --batch-size 32 --max-seq-length 128
        --learning-rate 1e-4 --mask-prompt --seed 20261117
        --steps-per-report 25 --steps-per-eval 250 --save-every 500
        --val-batches 20 --report-to wandb --project-name gawp)

echo "=== 1.16 throughput probe: 60 iters, instruct ==="
WANDB_NAME=gawp_qwen3-1.7b_probe_r1 \
uv run python -m mlx_lm lora --model models/Qwen3-1.7B --data data/smoke \
  "${common[@]}" --iters 60 --adapter-path out/probe 2>&1 | tee logs/probe.log

echo "=== 1.17a smoke: instruct, 2000 iters ==="
WANDB_NAME=gawp_qwen3-1.7b_20k_r1 \
uv run python -m mlx_lm lora --model models/Qwen3-1.7B --data data/smoke \
  "${common[@]}" --iters 2000 --adapter-path out/gawp_qwen3-1.7b_20k_r1 \
  2>&1 | tee logs/gawp_qwen3-1.7b_20k_r1.log

echo "=== 1.17b smoke: base, 2000 iters ==="
WANDB_NAME=gawp_qwen3-1.7b-base_20k_r1 \
uv run python -m mlx_lm lora --model models/Qwen3-1.7B-Base --data data/smoke-pc \
  "${common[@]}" --iters 2000 --adapter-path out/gawp_qwen3-1.7b-base_20k_r1 \
  2>&1 | tee logs/gawp_qwen3-1.7b-base_20k_r1.log

echo "=== done ==="
