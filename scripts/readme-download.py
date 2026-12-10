"""Rewrite the README's download block from resources/site/download.json.

**EVERY FIELD HERE IS A CLAIM A READER CAN CHECK**, and three of them were
typed by hand for 1.72: the version, the filename and a 64-character
SHA-256. A digest copied wrong does not look wrong — it tells a careful
person that the file they just fetched has been tampered with, which is the
one thing publishing a digest is supposed to rule out.

So it is not typed. `publish-download.sh` writes the manifest from the file
it actually published, and this writes the README from that manifest.

Run by publish-download.sh; standalone for a correction:
    python3 scripts/readme-download.py
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent


def main() -> int:
    manifest = json.loads((ROOT / "resources/site/download.json").read_text())
    readme = ROOT / "README.md"
    text = readme.read_text()
    version = manifest["version"]
    build = manifest["build"]
    name = manifest["file"]
    mb = round(manifest["bytes"] / 1_000_000)

    # Each of these must match EXACTLY ONCE. A silent no-op here would
    # leave the old version in the README while every other surface moved,
    # which is the failure this file exists to prevent.
    edits = [
        (r"\*\*\[Download GAWP [\d.]+ for macOS\]",
         f"**[Download GAWP {version} for macOS]"),
        (r"GAWP-latest\.zip\)\*\* — \d+ MB,",
         f"GAWP-latest.zip)** — {mb} MB,"),
        (r"\| version \| [\d.]+ \(build \d+\) \|",
         f"| version | {version} (build {build}) |"),
        (r"\| file \| `GAWP-[\d.]+\.zip` \|",
         f"| file | `{name}` |"),
        (r"\| SHA-256 \| `[0-9a-f]{64}` \|",
         f"| SHA-256 | `{manifest['sha256']}` |"),
        (r"`shasum -a 256 GAWP-[\d.]+\.zip`",
         f"`shasum -a 256 {name}`"),
    ]
    for pattern, replacement in edits:
        hits = len(re.findall(pattern, text))
        if hits != 1:
            print(f"readme    REFUSED: {pattern!r} matched {hits} times, "
                  f"not once. The download block is not the shape this "
                  f"expects, and a partial rewrite would leave the README "
                  f"half on one version.", file=sys.stderr)
            return 1
        text = re.sub(pattern, replacement, text)

    readme.write_text(text)
    print(f"readme    download block now {version} (build {build}), "
          f"{mb} MB")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
