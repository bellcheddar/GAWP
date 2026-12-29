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

**RUNNING IT STANDALONE DRAGS THE PRIVACY POLICY BACKWARDS, and it did on
2026-12-29.** The policy is written from the manifest, which names the
build last PUBLISHED, while `ListingClaimsTests` requires it to name the
build in `release-notes.txt` — the one about to ship. So between bumping
the notes and publishing, a standalone run rewrites 1.103 back to 1.102
and turns the gate red. Use `--check` to inspect the README outside a
release; it reports and writes nothing.
"""
import json
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from download_manifest import megabytes  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent


def main(check: bool = False) -> int:
    """Rewrite the README's download block, or with `check` only verify it.

    **`--check` EXISTS BECAUSE NOTHING VERIFIED THIS FILE'S OUTPUT.**
    `ci.sh` runs `make-site.py --check`, so the generated PAGE could not go
    stale — but the README is written by this script and read by nobody,
    so its size, version and digest could sit a release behind and the gate
    would stay green. Marc asked for a check that keeps the download size
    up to date; this is it, and it covers the digest and the version in the
    same pass because they come from the same manifest.
    """
    manifest = json.loads((ROOT / "resources/site/download.json").read_text())
    readme = ROOT / "README.md"
    text = readme.read_text()
    before = text
    version = manifest["version"]
    build = manifest["build"]
    name = manifest["file"]
    mb = megabytes(manifest["bytes"])

    # Each of these must match EXACTLY ONCE. A silent no-op here would
    # leave the old version in the README while every other surface moved,
    # which is the failure this file exists to prevent.
    edits = [
        (r"\*\*\[Download GAWP [\d.]+ for macOS\]",
         f"**[Download GAWP {version} for macOS]"),
        (r"GAWP-latest\.zip\)\*\* — [\d.]+ MB,",
         f"GAWP-latest.zip)** — {mb},"),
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

    if check:
        if text != before:
            print(f"readme    REFUSED: README.md does not describe the "
                  f"published download. download.json says {version} "
                  f"(build {build}), {name}, {mb}. Run "
                  f"python3 scripts/readme-download.py and commit it.",
                  file=sys.stderr)
            return 1
    else:
        readme.write_text(text)
    print(f"readme    download block {'is' if check else 'now'} {version} "
          f"(build {build}), {mb}")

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
    # **AND NOT UNDER `--check`, because the policy legitimately runs
    # AHEAD of the manifest.**
    #
    # `ListingClaimsTests` requires `privacy-policy.md` to name the version
    # in `release-notes.txt` — the build about to ship. This manifest names
    # the build last PUBLISHED. Between bumping the notes and running
    # `publish-download.sh` those are different by design, so checking the
    # policy against the manifest would make the gate red for the whole of
    # every release preparation, and the only way to green it would be to
    # stop writing release notes before the gate. The release path writes
    # the policy a few seconds later from this same manifest; the gate's
    # job is the README, which nothing else reads.
    if check:
        return 0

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
        if check:
            print(f"readme    REFUSED: privacy-policy.md does not apply to "
                  f"{version}, the version download.json publishes. Run "
                  f"python3 scripts/readme-download.py and commit it.",
                  file=sys.stderr)
            return 1
        policy.write_text(fixed)
        print(f"policy    privacy policy now applies to {version}")
    else:
        print(f"policy    privacy policy already applies to {version}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(check="--check" in sys.argv[1:]))
