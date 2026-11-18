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
        self._cache: dict[str, tuple[bool, list[str]]] = {}

    def allowed(self, prefix: list[str]) -> tuple[bool, list[str]]:
        """Returns (may_end, legal_next_words), memoised.

        Candidates at one decoding step usually share the same SETTLED prefix —
        only the partial word differs — so the uncached version asked the parser
        the same question dozens of times per token. ~310 calls per statement
        became ~25.
        """
        key = " ".join(prefix)
        hit = self._cache.get(key)
        if hit is not None:
            return hit
        self.calls += 1
        self.p.stdin.write(" ".join(prefix) + "\n")
        self.p.stdin.flush()
        line = self.p.stdout.readline().rstrip("\n")
        head, _, rest = line.partition("|")
        words = [w for w in rest.split("\t") if w]
        out = (head == "END", words)
        self._cache[key] = out
        return out

    def close(self):
        try:
            self.p.stdin.close()
            self.p.wait(timeout=5)
        except Exception:
            self.p.kill()


OPEN_CHARS = {
    "@NUM": set("0123456789."),
    "@PCT": set("0123456789.%"),
    "@DIST": set("0123456789. Å"),
    "@NAME": set("abcdefghijklmnopqrstuvwxyz"
                 "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-./*"),
    "@COMMA": set(","),
}


def admissible(partial: str, options: list[str], tags: list[str]) -> bool:
    """Whether `partial` can still become something the grammar accepts.

    `partial` is the incomplete final word. It is admissible if it prefixes a
    legal closed-class word, or if every character in it belongs to an open
    class the parser said was allowed here.
    """
    if not partial:
        return True
    low = partial.lower()
    for w in options:
        if w.startswith("@"):
            continue
        if w.lower().startswith(low):
            return True
    for tag in tags:
        chars = OPEN_CHARS.get(tag)
        if chars and all(c in chars for c in partial):
            return True
    return False


def decode(model, tokenizer, prompt_text: str, mask: Mask,
           max_tokens: int = 48, top_k: int = 40) -> str:
    """TOKEN-level constrained decoding against the real parser.

    The first version decoded whole WORDS from the mask's closed-class list,
    which could not work: a reference like `show residues as mesh in orange,
    80% transparent` needs a comma and a percentage, neither of which is a
    vocabulary word. The decoder had no way to emit them and chose a
    legal-but-wrong continuation instead — 100% valid, 0% exact. A decoder that
    buys validity by destroying accuracy is not a decoder.

    So decoding is per TOKEN, and the parser is consulted at word boundaries.
    A token is admissible when the word it is building still prefixes a legal
    word, or consists of characters from an open class the parser says is
    allowed at this point (a number, a percentage, a distance, a name, a
    comma). The model picks freely among admissible tokens, which keeps its
    accuracy, and the grammar decides what is admissible, which keeps validity.
    """
    import mlx.core as mx
    from mlx_lm.models.cache import make_prompt_cache

    messages = [{"role": "user", "content": prompt_text}]
    base = tokenizer.apply_chat_template(
        messages, add_generation_prompt=True, tokenize=False)
    base += "<think>\n\n</think>\n\n"
    base_ids = tokenizer.encode(base)

    ids: list[int] = []
    text = ""
    eos = tokenizer.eos_token_id

    # A KV CACHE, so each step costs one token rather than the whole prefix.
    # Without it the decoder re-ran the entire context every token and a
    # 200-case split extrapolated to seven and a half hours.
    cache = make_prompt_cache(model)
    logits = model(mx.array([base_ids]), cache=cache)[0][-1]

    for _ in range(max_tokens):
        words = text.split()
        # The final word is incomplete unless the text ends on a separator.
        partial = "" if (not text or text[-1] in " ,") else words[-1]
        settled = words[:-1] if partial else words
        may_end, options = mask.allowed(settled)
        tags = [o for o in options if o.startswith("@")]

        logZ = float(mx.logsumexp(logits))
        order = mx.argsort(-logits)[:top_k].tolist()

        # Stopping is legal only where the WHOLE statement parses complete —
        # the constraint the 27 truncated predictions needed.
        complete, _ = mask.allowed(text.split()) if text.strip() else (False, [])
        stop_lp = float(logits[eos]) - logZ if complete else -math.inf

        best_tok, best_lp = None, -math.inf
        for tid in order:
            if tid == eos:
                continue
            piece = tokenizer.decode([tid])
            if not piece or "\n" in piece:
                continue
            cand = text + piece
            cwords = cand.split()
            cpartial = "" if (not cand or cand[-1] in " ,") else cwords[-1]
            csettled = cwords[:-1] if cpartial else cwords
            # The settled part must not be dead, and the partial must still be
            # able to become something legal.
            if csettled != settled:
                ok_end, ok_opts = mask.allowed(csettled)
                if not ok_opts and not ok_end:
                    continue
                if not admissible(cpartial, ok_opts,
                                  [o for o in ok_opts if o.startswith("@")]):
                    continue
            elif not admissible(cpartial, options, tags):
                continue
            lp = float(logits[tid]) - logZ
            if lp > best_lp:
                best_tok, best_lp = tid, lp

        if best_tok is None or stop_lp > best_lp:
            break
        ids.append(best_tok)
        text += tokenizer.decode([best_tok])
        # Advance the cache by exactly the token committed.
        logits = model(mx.array([[best_tok]]), cache=cache)[0][-1]

    # Never return something the parser rejects: fall back to the longest
    # complete prefix.
    words = text.split()
    while words:
        done, _ = mask.allowed(words)
        if done:
            break
        words.pop()
    return " ".join(words)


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
