"""The translator (job ①) as a resident process, mirroring `planner_server.py`.

**THE TRAINED TRANSLATOR PASSED EVERY `LLM.md` §6 GATE AND NO BINARY COULD USE
IT.** `CommandLayer.compile` takes a `translate:` closure -- the seam is right
there, designed for this -- and the only callers that ever supplied one were
test stubs. So typing English at GAWP's command bar answered "not understood",
while `ml/eval/` scored the same model at 100% validity and 100% exact match.
Built, evaluated, shipped nowhere: the defect this project keeps finding, at
the largest scale it has.

This is the other half of that seam, and it follows the planner's precedent
exactly so there is one shape to understand rather than two:

  * MLX never enters Swift. The 3.2 GB checkpoint is a deployment concern,
    not a build dependency, and `GAWPApp` links no Python.
  * The process loads once and answers on stdin, one request per line.
  * `gawp-cli mask-server` is spawned by `constrained.py`'s `Mask`, so the
    PARSER is the authority on what may follow a prefix. Validity comes from
    the decoder, per §6: "less means the decoder is broken, not the model."

Protocol, line-oriented and deliberately trivial:

  in   one line of freeform English
  out  one line: the canonical statement, or `ask: …`, or `refuse: …`,
       or empty if the model produced nothing usable

`CommandLayer.compile` already understands those three prefixes -- they are
its Tier 2 contract -- so nothing new is invented here.
"""
import sys
import argparse
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", default="ml/out/gawp_qwen3-1.7b_250k_r6_fused",
                    help="the fused translator; bf16 is the shipping choice "
                         "(BUILD.md task 3.9: 4-bit regresses exact match by "
                         "2.14 points)")
    ap.add_argument("--cli", default=".build/release/gawp-cli",
                    help="the binary that serves grammar masks")
    ap.add_argument("--max-tokens", type=int, default=160)
    args = ap.parse_args()

    from mlx_lm import load
    from constrained import Mask, decode, require_local_model

    # REFUSES A REMOTE PATH. `require_local_model` is the existing guard: R7
    # forbids a network fetch here, and a server that silently downloaded a
    # checkpoint would do it on a machine chosen for being offline.
    require_local_model(args.model)
    model, tokenizer = load(args.model)
    mask = Mask(args.cli)

    # Ready line, so a caller knows the load has finished rather than guessing
    # from a timeout. The planner server does the same.
    print("READY", flush=True)

    for line in sys.stdin:
        text = line.rstrip("\n").strip()
        if not text:
            continue
        try:
            out = decode(model, tokenizer, text, mask,
                         max_tokens=args.max_tokens)
        except Exception as e:                      # noqa: BLE001
            # A generation failure must not kill the server. An empty answer
            # is read by the Swift side as `notUnderstood`, which is the
            # honest outcome, and the next request still works.
            print(f"error: {e}", file=sys.stderr, flush=True)
            out = ""
        print(out.strip().replace("\n", " "), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
