"""The planner (job ③) as a resident process, mirroring `gawp-cli mask-server`.

`Planner.swift` takes its model as an INJECTED `complete` closure, so the Swift
side never links MLX and the ~17 GB checkpoint is a deployment concern rather
than a build dependency. This is the other half of that seam: load the model
once, answer prompts on stdin, write one plan per request to stdout.

Protocol, chosen so a plan can be multi-line over a line-oriented pipe:
  in   one request line, with \\x1f standing in for newlines in the prompt
  out  the completion, \\x1f-joined, then a newline

`LLM.md` §3: the planner "only decides *what*, with the grammar and translator
guaranteeing syntax". So this process does no validation — `Planner.parse` is
the authority on whether a line is a usable statement, and duplicating that
check here would create a second thing to be wrong.
"""
import sys
import argparse

SEP = "\x1f"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--model",
                    default="models/planner_qwen3-30b-a3b_4bit")
    ap.add_argument("--max-tokens", type=int, default=256)
    args = ap.parse_args()

    from mlx_lm import load, generate

    model, tok = load(args.model)
    # Ready line, so a caller knows the 16 GB load has finished rather than
    # guessing from a timeout.
    print("READY", flush=True)

    for line in sys.stdin:
        line = line.rstrip("\n")
        if not line:
            continue
        prompt = line.replace(SEP, "\n")
        messages = [{"role": "user", "content": prompt}]
        text = tok.apply_chat_template(
            messages, add_generation_prompt=True, tokenize=False)
        # NO `<think></think>` prefill here, unlike the translator's decoder.
        # Qwen3-30B-A3B-Instruct-2507 is the non-thinking variant: prefilling a
        # closed think block is a pattern from the other Qwen3 line, and on this
        # model it made the completion open a FRESH TURN — the first planned
        # "step" came back as `<|im_start|>`, which `Planner.parse` correctly
        # rejected as not parsing. The template already ends where generation
        # should begin.
        try:
            out = generate(model, tok, prompt=text,
                           max_tokens=args.max_tokens, verbose=False)
        except Exception as e:                      # noqa: BLE001
            # A generation failure must not kill the server: the Swift side
            # treats an empty completion as `notUnderstood`, which is the
            # honest outcome, and the next request still works.
            print(f"error: {e}", file=sys.stderr, flush=True)
            out = ""
        print(out.strip().replace("\n", SEP), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
