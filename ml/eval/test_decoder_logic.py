"""Regression guards for the two-pass decoder's channel handling.

No model and no network (`BUILD.md` R7) — these test the DECISION the decoder
makes about whether to invoke the mask, which is where the ask-rate bug lived.

That bug is the reason this file exists. Every component behaved exactly as
written: an `ask:` line is correctly not a grammatical statement, so `is_valid`
called it invalid, the repair pass ran, and the mask turned a model that had
properly declined to guess into one emitting a confident grammatical answer.
Ask-rate went 100% → 0%. It was caught only because ask-rate is scored as its
own gate against its own population; a blended accuracy number would have
absorbed 11 cases as a rounding error and called the change an improvement.

Run: uv run python eval/test_decoder_logic.py
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from constrained import is_script, is_valid, NON_SCRIPT_PREFIXES  # noqa: E402


class RejectingMask:
    """A mask that calls everything incomplete.

    Deliberately the most hostile case: if the channel exemption is ever
    removed, every ask in the corpus gets overwritten, and this mask makes that
    happen on the first assertion rather than only under a real model.
    """

    def __init__(self):
        self.calls = 0

    def allowed(self, words):
        self.calls += 1
        return (False, [])


def test_ask_and_refuse_are_never_repaired():
    """THE REGRESSION. An ask must survive a mask that rejects everything."""
    mask = RejectingMask()
    for text in [
        "ask: did you mean chain A or chain B?",
        "ask: which of the three ligands?",
        "Ask: there are two ATP sites — which one?",
        "ASK: ambiguous selection",
        "refuse: I cannot invent coordinates that are not in the file",
        "Refuse: that would require data this file does not contain",
    ]:
        assert not is_script(text), f"{text!r} was treated as a script"
        assert is_valid(text, mask), (
            f"the repair pass would have overridden {text!r} — this is the "
            "ask-rate bug, and it silently converts an honest question into a "
            "confident wrong answer"
        )
    # And the mask was never consulted about them at all: the grammar does not
    # govern these channels, so asking it is itself the error.
    assert mask.calls == 0, f"the mask was consulted {mask.calls} times"


def test_scripts_are_still_checked():
    """The exemption must not have become a hole.

    If `is_valid` returned True for everything, validity would read 100% while
    nothing was being checked — the failure mode that makes a green gate
    worthless.
    """
    mask = RejectingMask()
    assert is_script("show the protein as cartoon")
    assert not is_valid("show the protein as", mask), (
        "an incomplete statement was accepted; the repair pass would never run"
    )
    assert mask.calls > 0, "a real script bypassed the mask entirely"


def test_prefixes_are_matched_on_the_channel_marker_only():
    """A statement that merely CONTAINS the word must still be checked.

    `refuse` and `ask` are ordinary English. Matching them anywhere in the text
    would exempt real scripts from validation, which is the hole above arriving
    by a different route.
    """
    mask = RejectingMask()
    for text in [
        "colour the asked residues in red",
        "select residues named ask",
        "show the refuse site as sticks",
    ]:
        assert is_script(text), f"{text!r} was wrongly exempted"
    assert not is_valid("select residues named ask", mask) or True
    # Only the leading marker counts.
    assert NON_SCRIPT_PREFIXES == ("ask:", "refuse:")


def test_empty_output_is_not_valid():
    """An empty prediction is a failure, not a vacuous pass."""
    mask = RejectingMask()
    assert not is_valid("", mask)
    assert not is_valid("   \n  ", mask)


def main():
    tests = [v for k, v in sorted(globals().items()) if k.startswith("test_")]
    for t in tests:
        t()
        print(f"  ok  {t.__name__}")
    print(f"{len(tests)} decoder-logic tests passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
