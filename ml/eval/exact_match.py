"""Exact-match eval for the GAWP translator (LLM.md §6 gate 1, BUILD.md G1).

Generates a canonical statement for each freeform request and reports:
  exact     — output == target, byte for byte (the gate metric)
  canonical — output parses as a legal canonical statement (may still be the
              wrong statement; measures grammar conformance, not accuracy)

Canonicity is decided by gawp-cli, never by a regex, so the eval cannot drift
from the parser.
"""
from __future__ import annotations
import argparse, json, pathlib, re, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
CLI = ROOT / ".build" / "release" / "gawp-cli"
SYSTEM = ("Translate the request into one canonical GAWP statement. "
          "Output only the statement.")


def load_pairs(path: pathlib.Path, limit: int | None) -> list[tuple[str, str]]:
    out = []
    for line in path.open():
        r = json.loads(line)
        if "messages" in r:
            u = next(m["content"] for m in r["messages"] if m["role"] == "user")
            a = next(m["content"] for m in r["messages"] if m["role"] == "assistant")
            out.append((u, a))
        else:
            out.append((r["prompt"], r["completion"]))
        if limit and len(out) >= limit:
            break
    return out


THINK = re.compile(r"<think>.*?</think>", re.S)


def clean(raw: str) -> str:
    """One canonical statement out of a raw completion.

    Strips any reasoning block, then takes the first non-empty line: a base
    model with no EOS keeps writing past the statement, and an instruct model
    may still open a <think> block even when the template asks it not to.
    """
    s = THINK.sub("", raw)
    s = s.replace("<think>", "").replace("</think>", "")
    for line in s.split("\n"):
        line = line.strip().strip("`").strip()
        if line and not line.startswith("###"):
            return line
    return ""


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", required=True)
    ap.add_argument("--adapter")
    ap.add_argument("--data", required=True, help="jsonl: chat or prompt/completion")
    ap.add_argument("--limit", type=int, default=200)
    ap.add_argument("--chat", action="store_true",
                    help="apply the chat template (instruct models)")
    ap.add_argument("--report", help="write per-case JSONL here")
    a = ap.parse_args()

    from mlx_lm import load, generate
    from mlx_lm.sample_utils import make_sampler

    model, tok = load(a.model, adapter_path=a.adapter)
    sampler = make_sampler(temp=0.0)          # greedy: the task is deterministic
    pairs = load_pairs(pathlib.Path(a.data), a.limit)

    rows = []
    for i, (req, target) in enumerate(pairs, 1):
        if a.chat:
            msgs = [{"role": "system", "content": SYSTEM},
                    {"role": "user", "content": req}]
            # Qwen3 is a hybrid reasoning model: by default its template opens a
            # <think> block, and the translator must emit a bare statement with
            # no preamble. Thinking is switched off at inference AND in the
            # training data, so the two templates match.
            try:
                prompt = tok.apply_chat_template(
                    msgs, add_generation_prompt=True, tokenize=False,
                    enable_thinking=False)
            except TypeError:
                prompt = tok.apply_chat_template(
                    msgs, add_generation_prompt=True, tokenize=False)
        else:
            prompt = req                       # already carries ### Request/### Statement
        raw = generate(model, tok, prompt=prompt, max_tokens=48,
                       sampler=sampler, verbose=False)
        got = clean(raw)
        rows.append({"request": req.strip(), "target": target,
                     "got": got, "exact": got == target})
        if i % 25 == 0:
            print(f"  {i}/{len(pairs)}", file=sys.stderr)

    # Canonicity via the real parser, one batched call.
    uniq = sorted({r["got"] for r in rows if r["got"]})
    legal: set[str] = set()
    if uniq and CLI.exists():
        for s in uniq:
            p = subprocess.run([str(CLI), "validate"], input=s,
                               capture_output=True, text=True)
            if p.returncode == 0:
                legal.add(s)
    for r in rows:
        r["canonical"] = r["got"] in legal

    n = len(rows)
    ex = sum(r["exact"] for r in rows)
    cn = sum(r["canonical"] for r in rows)
    name = a.adapter or a.model
    print(f"\n{name}")
    print(f"  n          {n}")
    print(f"  exact      {ex}/{n} = {100*ex/n:.1f}%")
    print(f"  canonical  {cn}/{n} = {100*cn/n:.1f}%")
    if a.report:
        with open(a.report, "w") as f:
            for r in rows:
                f.write(json.dumps(r) + "\n")
        print(f"  report     {a.report}")
    for r in rows:
        if not r["exact"]:
            print(f"\n  MISS  req: {r['request']}\n        tgt: {r['target']}\n        got: {r['got']}")
            break
    return 0


if __name__ == "__main__":
    sys.exit(main())
