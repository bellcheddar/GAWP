#!/usr/bin/env python3
"""Word-level constrained decoding against the real GAWP parser.

LLM.md §6 attributes grammar validity to the DECODER: "100% — less means the
decoder is broken, not the model." The round-4 evaluation measured 97.66%
UNCONSTRAINED, and replaying the 62 invalid predictions through the parser said
exactly what was missing:

  * 35 sampled an ILLEGAL TOKEN — a mask over continuations stops those.
  * 27 were VIABLE PREFIXES where the model stopped short — masking cannot fix
    those; they need the second constraint, refusing to stop until the
    statement parses as COMPLETE.

Both are implemented here. The grammar is word-level (GRAMMAR.md §3), so the
decoder is too: at each step the parser supplies every legal next WORD, the
model scores each candidate's tokens, and the best-scoring legal word is taken.
Multi-word terminals such as `ball and stick` are single candidates, which is
the only way they can be reached — the mask bug fixed earlier in Phase 3 was
exactly a failure to treat them as units.

The parser runs in a resident Swift process (`gawp-cli mask-server`) because
the parser is Swift and one subprocess per token would be untenable.
"""
import argparse
import json
import math
import subprocess
import sys
from pathlib import Path


class Mask:
    """The parser, resident, answering 'what may follow this prefix?'."""

    def __init__(self, cli: str):
        self.p = subprocess.Popen(
            [cli, "mask-server"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            text=True, bufsize=1)
        self.calls = 0

    def allowed(self, prefix: list[str]) -> tuple[bool, list[str]]:
        """Returns (may_end, legal_next_words)."""
        self.calls += 1
        self.p.stdin.write(" ".join(prefix) + "\n")
        self.p.stdin.flush()
        line = self.p.stdout.readline().rstrip("\n")
        head, _, rest = line.partition("|")
        words = [w for w in rest.split("\t") if w]
        return head == "END", words

    def close(self):
        try:
            self.p.stdin.close()
            self.p.wait(timeout=5)
        except Exception:
            self.p.kill()


def decode(model, tokenizer, prompt_text: str, mask: Mask,
           max_words: int = 24) -> str:
    """Greedy word-level decoding restricted to what the parser permits."""
    import mlx.core as mx

    messages = [{"role": "user", "content": prompt_text}]
    base = tokenizer.apply_chat_template(
        messages, add_generation_prompt=True, tokenize=False)
    # Qwen3 emits an empty reasoning block; supply it so the model continues
    # past it rather than spending the constrained budget on it.
    base += "<think>\n\n</think>\n\n"

    prefix: list[str] = []
    for _ in range(max_words):
        may_end, options = mask.allowed(prefix)
        if not options:
            break
        # Score each legal continuation by the model's own logprob of its
        # tokens, conditioned on what has been emitted so far.
        so_far = base + " ".join(prefix)
        best, best_score = None, -math.inf
        base_ids = tokenizer.encode(so_far)
        for word in options:
            cand = (" " if prefix else "") + word
            ids = tokenizer.encode(so_far + cand)[len(base_ids):]
            if not ids:
                continue
            logits = model(mx.array([base_ids + ids[:-1]]))[0]
            lp = 0.0
            for k, tid in enumerate(ids):
                row = logits[len(base_ids) + k - 1]
                lp += float(row[tid] - mx.logsumexp(row))
            lp /= len(ids)          # length-normalised, or long words never win
            if lp > best_score:
                best, best_score = word, lp
        if best is None:
            break
        prefix.append(best)
        # THE SECOND CONSTRAINT: stopping is only legal once the statement
        # parses as complete, which is what the 27 truncated predictions needed.
        may_end_now, next_options = mask.allowed(prefix)
        if may_end_now and not next_options:
            break
        if may_end_now:
            # Let the model choose to stop, but only from a legal stopping
            # point. Compared against the best continuation above.
            so_far = base + " ".join(prefix)
            ids = tokenizer.encode(so_far)
            logits = model(mx.array([ids]))[0][-1]
            eos = tokenizer.eos_token_id
            stop_lp = float(logits[eos] - mx.logsumexp(logits))
            if stop_lp > best_score:
                break
    return " ".join(prefix)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", required=True)
    ap.add_argument("--adapter", default=None)
    ap.add_argument("--data", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--cli", default="../.build/release/gawp-cli")
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--bucket", default="main")
    args = ap.parse_args()

    from mlx_lm import load
    model, tokenizer = load(args.model, adapter_path=args.adapter)

    rows = [json.loads(l) for l in open(args.data) if l.strip()]
    if args.limit and args.limit < len(rows):
        import random
        random.Random(20261118).shuffle(rows)
        rows = rows[: args.limit]

    mask = Mask(args.cli)
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w") as fh:
        for i, r in enumerate(rows):
            text = decode(model, tokenizer, r["prompt"], mask)
            fh.write(json.dumps({
                "prompt": r["prompt"],
                "reference": r["completion"],
                "prediction": text,
                "bucket": args.bucket,
            }) + "\n")
            if (i + 1) % 25 == 0:
                print(f"  {i + 1}/{len(rows)}  {mask.calls} mask calls",
                      flush=True)
    mask.close()
    print(f"wrote {out}  {len(rows)} rows, {mask.calls} mask calls")
    return 0


if __name__ == "__main__":
    sys.exit(main())
