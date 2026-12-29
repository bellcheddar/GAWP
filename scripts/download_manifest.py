"""The published download, and the one way its size is spelled.

**ONE NUMBER, TWO READERS, TWO ANSWERS.** `make-site.py` rendered the
download button with `f"{n / 1_000_000:.0f} MB"` and `readme-download.py`
computed `round(bytes / 1_000_000)` independently. For 1.102 — 27,588,124
bytes — both said **28 MB** while Finder said **27.6 MB**, so the button
under the file overstated it by 0.4 MB and the only thing keeping the two
surfaces in step was that they happened to round the same way.

Marc, 2026-12-29: *"correct the download size on the button (add a check
to keep it upto date)"*. The check is `readme-download.py --check`, run by
`ci.sh`; the correction is the single decimal below.

**WHY A DECIMAL AND NOT A CEILING.** 27.6 MB is what the operating system
shows for the same file, and a page whose figure disagrees with the
Downloads folder reads as the wrong file rather than a rounding rule.
"""


def megabytes(n: int) -> str:
    """The size as every surface must spell it.

    Decimal megabytes, matching Finder and the `du`-free arithmetic a
    reader would do from the byte count printed beside it.
    """
    return f"{n / 1_000_000:.1f} MB"
