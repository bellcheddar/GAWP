#!/usr/bin/env python3
"""Task 3.8 — run the trained adapter over a split and emit predictions.

Scoring lives in Swift (`gawp-cli eval`), which shares the real parser and the
real selection engine. Execution equivalence has to RUN statements against a
structure, so it cannot be scored here without reimplementing the engine in
Python — and a second implementation would be a second thing to be wrong.

This script does one job: prompt in, completion out.
"""
import argparse
import json
import sys
import time
from pathlib import Path


def strip_reasoning(text: str) -> str:
    """Removes Qwen3's reasoning block.

    Qwen3 is a hybrid reasoning model and mlx-lm's `CompletionsDataset` always
    applies the chat template, which enables thinking by default — so the model
    was trained to emit `<think>\n\n</think>\n\n` before every answer. On this
    corpus the block is ALWAYS EMPTY (60/60 in the first sample), because a
    transduction task has nothing to reason about, so it is pure overhead:
    around eight wasted tokens per statement on a decode that LLM.md §7 notes
    is memory-bandwidth-bound.

    Stripping it here is correct rather than a workaround — the block is an
    artifact of the template, not a model output to be scored. The real fix is
    to train with `enable_thinking=False`, which is recorded as an open
    optimisation rather than done mid-run.
    """
    if "</think>" in text:
        text = text.split("</think>", 1)[1]
    return text.strip()



def require_local_model(path: str) -> None:
    """Refuse a model path that is not already on disk.

    `mlx_lm.load` treats a path it cannot find as a HUGGING FACE REPO ID and
    tries to download it. So a typo in `--model` turned an evaluation run into
    an unannounced network fetch — and `BUILD.md` R7 is explicit that the
    offline path must stay offline.

    This is the fourth place the same shape appeared today (a bash script that
    logged for itself, `gawp-cli plan`, `uv run` reaching PyPI, and here), so
    it is fixed at the SOURCE rather than in each caller: every shell script and
    every direct invocation goes through this function.

    A repo id is still usable deliberately — pass it with the directory
    present, or download it first. Nothing is fetched as a side effect of a
    local-looking command.
    """
    import os
    if os.path.isdir(path):
        return
    print(f"error: no model at {path}\n"
          "       Nothing is downloaded automatically: an implicit fetch is\n"
          "       unclassified egress, and R7 keeps the offline path offline.\n"
          "       Download the checkpoint first, then pass its directory.",
          file=sys.stderr)
    raise SystemExit(2)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", required=True)
    ap.add_argument("--adapter", default=None)
    ap.add_argument("--data", required=True, help="a .jsonl split")
    ap.add_argument("--out", required=True)
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--max-tokens", type=int, default=64)
    ap.add_argument("--bucket", default="main",
                    help="tagged onto every row, for the per-gate breakdown")
    args = ap.parse_args()

    from mlx_lm import load, generate
    from mlx_lm.sample_utils import make_sampler

    # `adapter_path=None` loads the model as it stands, which is how a
    # fused or quantised checkpoint is evaluated by the same code path as
    # an adapter — task 3.9's comparison is only meaningful if both sides
    # go through one harness.
    require_local_model(args.model)
    model, tokenizer = load(args.model, adapter_path=args.adapter)
    # Greedy. A translator has one right answer, so sampling only adds variance
    # to a number that is meant to be a measurement.
    sampler = make_sampler(temp=0.0)

    rows = []
    with open(args.data) as fh:
        for line in fh:
            line = line.strip()
            if line:
                rows.append(json.loads(line))
    if args.limit and args.limit < len(rows):
        # A DETERMINISTIC RANDOM sample, not the first N. The adversarial split
        # is written round-robin by axis, so taking a prefix gave one axis 13
        # cases and another 139 — the gate's headline then moved between runs
        # for reasons that had nothing to do with the model. Seeded, so two
        # models are compared on identical cases.
        import random
        random.Random(20261118).shuffle(rows)
        rows = rows[: args.limit]

    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    t0 = time.time()
    with out.open("w") as fh:
        for i, r in enumerate(rows):
            messages = [{"role": "user", "content": r["prompt"]}]
            prompt = tokenizer.apply_chat_template(
                messages, add_generation_prompt=True, tokenize=False)
            text = generate(model, tokenizer, prompt=prompt,
                            max_tokens=args.max_tokens, sampler=sampler,
                            verbose=False)
            text = strip_reasoning(text)
            fh.write(json.dumps({
                "prompt": r["prompt"],
                "reference": r["completion"],
                "prediction": text.strip(),
                "bucket": args.bucket,
            }) + "\n")
            if (i + 1) % 100 == 0:
                rate = (i + 1) / (time.time() - t0)
                print(f"  {i + 1}/{len(rows)}  {rate:.1f}/s", flush=True)
    dt = time.time() - t0
    print(f"wrote {out}  {len(rows)} rows in {dt:.0f}s "
          f"({len(rows) / max(dt, 1e-9):.1f}/s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
