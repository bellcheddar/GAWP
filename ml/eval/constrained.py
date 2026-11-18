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


# How much better end-of-sequence must look than continuing, in nats.
STOP_MARGIN = 2.0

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
           max_tokens: int = 160, top_k: int = 40) -> str:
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

    # A `.gawp` script is a SEQUENCE of statements, not one statement. The
    # first version filtered newlines out of every candidate token, so it could
    # not produce a multi-line script at all — and since `load 4hhb.pdb` is
    # itself a complete statement, it stopped there. 109 of 119 failures on the
    # valid split were truncations and 83 of those had multi-line references.
    #
    # So the decoder tracks COMPLETED lines separately from the line in
    # progress, and the parser is consulted per line. A newline is admissible
    # exactly when the current line parses as complete.
    done_lines: list[str] = []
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

        # Whether the line in progress is itself a complete statement. Used
        # both for admitting a newline and for admitting end-of-sequence.
        line_complete = False
        if text.strip():
            line_complete, _ = mask.allowed(text.split())

        # Stopping is legal only where the whole statement parses complete —
        # the constraint the 27 truncated predictions needed.
        stop_lp = float(logits[eos]) - logZ if line_complete else -math.inf

        best_tok, best_lp = None, -math.inf
        for tid in order:
            if tid == eos:
                continue
            piece = tokenizer.decode([tid])
            if not piece:
                continue
            # A NEWLINE is admissible exactly where the current line is a
            # complete statement — that is what makes a multi-line script
            # reachable while keeping every line valid.
            if "\n" in piece:
                # Admissible when the FULL current line parses as complete —
                # including its last word.
                #
                # This asked `may_end and not partial`, which could never be
                # true in practice: `partial` is the final word, and it is only
                # empty when the text ends on a separator, which the model does
                # not emit before a newline. So at `load 4hhb.pdb` the parser
                # was asked about `["load"]` alone, found it incomplete, and
                # refused the newline — making every multi-line script
                # truncate at its first line. The fix is to ask about the whole
                # line, which is what "the line is finished" actually means.
                if piece.strip() == "" and line_complete:
                    lp = float(logits[tid]) - logZ
                    if lp > best_lp:
                        best_tok, best_lp = tid, lp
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

        # EOS must BEAT the best continuation by a margin, not merely tie it.
        #
        # Without the margin the decoder stopped at `show chains C and E`,
        # which is a complete statement, rather than continuing to `as ball and
        # stick`. Every premature stop was at a point the grammar accepts, so
        # the stopping rule was legal and wrong: a model one token from a
        # longer correct answer should not be nudged into the shorter one by a
        # near-tie. The asymmetry is deliberate — over-generation is caught by
        # the parser, while truncation silently loses what the user asked for.
        if best_tok is None or stop_lp > best_lp + STOP_MARGIN:
            break
        ids.append(best_tok)
        piece = tokenizer.decode([best_tok])
        if "\n" in piece:
            # The line is finished; bank it and start the next.
            if text.strip():
                done_lines.append(text.strip())
            text = ""
        else:
            text += piece
        # Advance the cache by exactly the token committed.
        logits = model(mx.array([[best_tok]]), cache=cache)[0][-1]

    # Never return something the parser rejects: trim the line in progress back
    # to its longest complete prefix, then join the script.
    words = text.split()
    while words:
        complete_now, _ = mask.allowed(words)
        if complete_now:
            break
        words.pop()
    if words:
        done_lines.append(" ".join(words))
    return "\n".join(done_lines)


# Outputs that are NOT scripts and must never be masked.
#
# `ask:` and `refuse:` are a different CHANNEL, not a malformed statement — the
# grammar describes answers, so it has no business policing them. The Swift
# scorer agrees: it measures grammar validity over `answerPreds` only.
#
# This cost the ask-rate gate its whole value on the first two-pass run. An
# `ask:` line is correctly not a statement, so `is_valid` called it invalid, the
# repair pass ran, and the mask DID ITS JOB — it turned a model that had
# properly declined to guess into one that emitted a confident grammatical
# answer. Ask-rate fell from 100% to 0%. That is a far worse failure than the
# invalid script the repair was there to prevent, and the gate caught it only
# because ask-rate is scored separately; a single blended accuracy number would
# have hidden it behind a rounding error.
NON_SCRIPT_PREFIXES = ("ask:", "refuse:")


def is_script(text: str) -> bool:
    """Whether `text` is meant to be a script at all."""
    return not text.strip().lower().startswith(NON_SCRIPT_PREFIXES)


def is_valid(text: str, mask: Mask) -> bool:
    """Whether every line of `text` is a complete statement.

    The same per-LINE check the Swift scorer does. A `.gawp` script is a
    sequence of statements, and validating a multi-line script as one statement
    understated validity by two points when the scorer had that bug.
    """
    # An ask or a refusal is already a valid answer, in a channel the grammar
    # does not describe.
    if not is_script(text):
        return True
    lines = [l.strip() for l in text.strip().split("\n") if l.strip()]
    if not lines:
        return False
    for line in lines:
        words = line.split()
        if not words:
            return False
        may_end, _ = mask.allowed(words)
        if not may_end:
            return False
    return True


def decode_free(model, tokenizer, prompt_text: str,
                max_tokens: int = 160) -> str:
    """Greedy decoding with NO mask — the unconstrained path.

    Exists because constraining every token COSTS accuracy. The grammar mask is
    sound and complete (proved in `ContinuationTests`), but the token-level
    admissibility layer on top of it is an APPROXIMATION: it reasons about the
    incomplete final word via character classes, so it can divert a generation
    that was heading somewhere correct. Measured at 5.7 points of exact match.

    So this is the first pass, and the constrained decoder becomes a REPAIR
    applied only where this one produces something the grammar rejects. Both
    properties then hold at once: validity is absolute because nothing invalid
    survives the second pass, and accuracy is the free decoder's because the
    mask never touches a generation that was already right.
    """
    import mlx.core as mx
    from mlx_lm.models.cache import make_prompt_cache

    messages = [{"role": "user", "content": prompt_text}]
    base = tokenizer.apply_chat_template(
        messages, add_generation_prompt=True, tokenize=False)
    base += "<think>\n\n</think>\n\n"
    ids = tokenizer.encode(base)
    cache = make_prompt_cache(model)
    logits = model(mx.array([ids]), cache=cache)[:, -1, :]
    out: list[int] = []
    eos = tokenizer.eos_token_id
    for _ in range(max_tokens):
        tok = int(mx.argmax(logits, axis=-1).item())
        if tok == eos:
            break
        out.append(tok)
        logits = model(mx.array([[tok]]), cache=cache)[:, -1, :]
    return tokenizer.decode(out).strip()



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
    ap.add_argument("--data", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--cli", default="../.build/release/gawp-cli")
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--bucket", default="main")
    # Two-pass by default: free decode, constrained only as repair. `--always`
    # forces the mask on every token, which is the configuration that measured
    # 100% validity at 94.17% exact match and is kept so the comparison can be
    # re-run rather than taken on trust.
    ap.add_argument("--always", action="store_true")
    args = ap.parse_args()

    from mlx_lm import load
    require_local_model(args.model)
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
        repaired = 0
        for i, r in enumerate(rows):
            if args.always:
                text = decode(model, tokenizer, r["prompt"], mask)
            else:
                text = decode_free(model, tokenizer, r["prompt"])
                if not is_valid(text, mask):
                    # The free decode produced something the grammar rejects,
                    # so spend the mask here — where it is the difference
                    # between an invalid answer and a valid one.
                    text = decode(model, tokenizer, r["prompt"], mask)
                    repaired += 1
            fh.write(json.dumps({
                "prompt": r["prompt"],
                "reference": r["completion"],
                "prediction": text,
                "bucket": args.bucket,
            }) + "\n")
            if (i + 1) % 25 == 0:
                print(f"  {i + 1}/{len(rows)}  {mask.calls} mask calls, "
                      f"{repaired} repaired", flush=True)
    mask.close()
    print(f"wrote {out}  {len(rows)} rows, {mask.calls} mask calls, "
          f"{repaired} repaired by the mask")
    return 0


if __name__ == "__main__":
    sys.exit(main())
