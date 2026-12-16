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

    # **AND THE PRIVACY POLICY'S OWN VERSION LINE, from the same manifest.**
    #
    # `make-site.py` already substitutes it when it renders the page, so the
    # PUBLISHED policy has been right since that was written. The SOURCE
    # was not: `privacy-policy.md` sat at "version 1.79" while 1.81 shipped,
    # and `ListingClaimsTests` went red on the release — correctly, because
    # a document Apple is pointed at should not say one thing in the
    # repository and another on the web.
    #
    # Substituting at render time fixed the page and left the source as a
    # number nobody owns, which is the defect this whole file was written
    # against. Now the release writes it, from the manifest it wrote from
    # the file it published, so there is one number and three readers of it.
    #
    # The DATE is deliberately untouched: it is the date the text last
    # changed, and only a human knows that.
    policy = ROOT / "resources/appstore/privacy-policy.md"
    ptext = policy.read_text()
    pat = r"(Applies to GAWP for macOS, version )\d+(?:\.\d+)*"
    hits = len(re.findall(pat, ptext))
    if hits != 1:
        print(f"readme    REFUSED: the privacy policy's 'Applies to GAWP' "
              f"line matched {hits} times, not once. It is not the shape "
              f"this expects and a rewrite would damage it.", file=sys.stderr)
        return 1
    fixed = re.sub(pat, r"\g<1>" + version, ptext)
    if fixed != ptext:
        policy.write_text(fixed)
        print(f"policy    privacy policy now applies to {version}")
    else:
        print(f"policy    privacy policy already applies to {version}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
