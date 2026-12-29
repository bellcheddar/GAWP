#!/bin/bash
# Push the release to GitHub, which is the third surface a build has to reach.
#
# **THIS EXISTS BECAUSE GITHUB WENT FIVE RELEASES WITHOUT ONE.** On
# 2026-12-11 `gawp.mdeller.com` was serving 1.77 and build 77 was VALID at
# Apple, and `origin/main` was still at 4 December — 154 commits and five
# releases behind, with 1.73, 1.74, 1.75, 1.76 and 1.77 all missing. The
# README's whole download section, the one carrying the link, the file name
# and the SHA-256, had been written locally and never left the machine. A
# visitor to the repository had no download link at all.
#
# Nothing had gone wrong. `grep "git push"` across `scripts/` returned
# nothing: the step existed only as an instruction Marc had given once and a
# line in a notes file, so it ran exactly as often as it was remembered.
# That is the same shape as the manifest `publish-download.sh` was written
# for — a step whose only enforcement was a person's memory.
#
#     ./scripts/publish-github.sh            # check, then push
#     ./scripts/publish-github.sh --check    # check only, push nothing
#
# `--check` answers "is GitHub current?" without changing anything, which is
# the question that went unasked for a week.
#
# **WHY THIS IS NOT A `git push` ALIAS.** A push whose README still describes
# the previous build is worse than no push: it publishes a digest that does
# not match the zip the page serves, and a reader who checks the SHA-256 is
# told they have been served a tampered build. So the version and the digest
# in the README are compared against `download.json` — the manifest
# `publish-download.sh` wrote from the file itself — and a disagreement is a
# refusal, not a warning. Run `publish-download.sh` first and this passes.
#
# **WHY IT IS NOT A GATE STAGE.** It needs the network and it reads a remote
# that a contributor may not be able to write, so in `ci.sh` it would either
# fail for reasons that are not about the code, or be wrapped in a skip —
# and a check that skips when the condition it tests is absent is not a
# check. It belongs to the release path, where the network is already
# required and the push is the point.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"

CHECK_ONLY=0
[ "${1-}" = "--check" ] && CHECK_ONLY=1

BRANCH="${GAWP_PUBLISH_BRANCH-main}"
REMOTE="${GAWP_PUBLISH_REMOTE-origin}"

git remote get-url "$REMOTE" >/dev/null 2>&1 || {
  echo "github    REFUSED: no remote named '$REMOTE'." >&2
  exit 1; }

# **THE TREE MUST BE CLEAN, because the push publishes commits and not the
# working copy.** A modified README that has not been committed is exactly
# the state this script exists to catch: the local file says 1.77 and what
# arrives at GitHub says whatever was last committed.
if [ -n "$(git status --porcelain)" ]; then
  echo "github    REFUSED: uncommitted changes. The push would publish the" >&2
  echo "          last commit, not what is in the working tree:" >&2
  git status --short | sed 's/^/          /' >&2
  exit 1
fi

# The README's claims against the manifest that was written from the file.
python3 -I - "$ROOT" <<'PY' || exit 1
import json, re, sys
root = sys.argv[1]
manifest = json.load(open(f"{root}/resources/site/download.json"))
readme = open(f"{root}/README.md").read()

def claim(pattern, what):
    m = re.search(pattern, readme)
    if not m:
        print(f"github    REFUSED: README has no {what}. Run "
              f"publish-download.sh.", file=sys.stderr)
        sys.exit(1)
    return m.group(1)

# The size and the filename were checked by NOBODY until 2026-12-11, and
# the page states five numbers, not three. A reader who runs `shasum` on a
# file whose name the README got wrong is checking the digest of a download
# they do not have; a size that drifts is how a mirror looks like a
# truncated transfer. Both are in the manifest, so both are assertable, and
# an invariant that is assertable and unasserted is the defect this whole
# script exists to stop.
#
# **THE FORMULA IS IMPORTED, NOT RESTATED — 2026-12-29.**
#
# This said it used "`make-site.py`'s own `megabytes()` formula rather than
# a second convention invented here", and then wrote one out by hand with a
# different precision: `:.0f` against the canonical `:.1f`. It passed for as
# long as the two happened to agree, and refused 1.103 with "README says
# 24.8 MB, the manifest says 25 MB" — two spellings of 24,750,270 bytes,
# both arithmetically right, manufacturing exactly the disagreement between
# two correct numbers the comment above warns about.
#
# A copied constant with a comment promising it is not a copy is worse than
# no comment. `download_manifest.megabytes` is the one definition;
# `make-site.py` and `readme-download.py` already import it, and now so
# does this.
sys.path.insert(0, f"{root}/scripts")
from download_manifest import megabytes  # noqa: E402

checks = [
    (r"\*\*\[Download GAWP ([\d.]+) for macOS\]", "download link",
     manifest["version"]),
    (r"for macOS\]\([^)]*\)\*\* — ([\d.]+ MB)", "download size",
     megabytes(manifest["bytes"])),
    (r"\| version \| ([\d.]+) \(build \d+\) \|", "version row",
     manifest["version"]),
    (r"\| file \| `([^`]+)` \|", "file row", manifest["file"]),
    (r"\| SHA-256 \| `([0-9a-f]{64})` \|", "SHA-256 row",
     manifest["sha256"]),
]
bad = False
for pattern, what, expected in checks:
    got = claim(pattern, what)
    if got != expected:
        print(f"github    REFUSED: README's {what} says {got}, the manifest "
              f"says {expected}.", file=sys.stderr)
        bad = True
if bad:
    print("github    The README and download.json describe different builds, "
          "so a push", file=sys.stderr)
    print("          would publish a digest that does not match the zip the "
          "page serves.", file=sys.stderr)
    print("          Run: GAWP_BUILD_NUMBER=<n> ./scripts/publish-download.sh",
          file=sys.stderr)
    sys.exit(1)
print(f"github    README agrees with the manifest: {manifest['version']} "
      f"(build {manifest['build']})")
PY

HEAD_SHA="$(git rev-parse HEAD)"

# **WHAT THE REMOTE ACTUALLY HAS, read rather than assumed.** `origin/main`
# is a local ref and is only as fresh as the last fetch; this clone had
# never fetched at all, so it would have reported the same answer whatever
# GitHub held. `ls-remote` asks.
REMOTE_SHA="$(git ls-remote "$REMOTE" "$BRANCH" 2>/dev/null | awk '{print $1}')"
[ -n "$REMOTE_SHA" ] || {
  echo "github    REFUSED: could not read $REMOTE/$BRANCH. Network, or the" >&2
  echo "          branch does not exist there yet." >&2
  exit 1; }

# **A CURRENT BRANCH IS NOT A FINISHED PUBLISH, which is why this no longer
# exits here.** It used to `exit 0` the moment the shas matched — and the
# tag check below would then never run on precisely the repository that
# looks healthiest: branch current, release tag missing. A check that is
# skipped when its subject is absent is this script's own §-on-skipping,
# one function down.
if [ "$REMOTE_SHA" = "$HEAD_SHA" ]; then
  echo "github    $REMOTE/$BRANCH is already at $(git rev-parse --short HEAD); nothing to push"
else
  BEHIND="$(git rev-list --count "$REMOTE_SHA..$HEAD_SHA" 2>/dev/null || echo "?")"
  echo "github    $REMOTE/$BRANCH is at ${REMOTE_SHA:0:7}, $BEHIND commit(s) behind HEAD"

  if [ "$CHECK_ONLY" = 1 ]; then
    echo "github    --check: nothing pushed"
    exit 1
  fi

  git push "$REMOTE" "$BRANCH"

  # **THE PUSH IS VERIFIED, because delivering is not the same as arriving.**
  # `deploy-site.sh` re-reads the server after publishing for this reason and
  # the site had a stale copy the one time it was not checked.
  AFTER="$(git ls-remote "$REMOTE" "$BRANCH" 2>/dev/null | awk '{print $1}')"
  [ "$AFTER" = "$HEAD_SHA" ] || {
    echo "github    FAILED: after the push $REMOTE/$BRANCH is ${AFTER:0:7}, not" >&2
    echo "          $(git rev-parse --short HEAD). The push did not take." >&2
    exit 1; }

  echo "github    $REMOTE/$BRANCH now at $(git rev-parse --short HEAD), verified by ls-remote"
fi

# **AND THE TAGS, which are the only thing that says WHICH COMMIT a release
# was cut from.** `upload.sh` writes `build-<version>` after a successful
# upload and its own message said *"local, not pushed (G4)"* — correct when
# a push was a §6 stop, and stale once Marc asked for all three surfaces.
# Measured on 2026-12-16, before this block existed: 28 tags on the machine,
# 2 on the remote, both from April's naming. Twenty-six releases whose
# commit a reader of the repository could not find.
#
# That is this script's own opening paragraph a second time — a step whose
# only enforcement was a person's memory — so it gets the same treatment:
# done by the script, verified by reading the remote back, and refused
# rather than warned about when the release's own tag is missing.
#
# **ONLY `build-*`, and never `--tags`.** A blanket push publishes whatever
# a local experiment left behind. The release tags are a known shape,
# `pkg-tag.sh` derives it from the package Apple actually received, and the
# gate already proves that parse — so the set is enumerable and nothing
# outside it leaves.
#
# Both tag shapes are deliberately non-uniform (`build-1.42-42` before
# 2026-12-10, `build-1.81` after, Marc: *"old ones can stay as is"*), so the
# glob matches both and no tag is renamed to make the list tidy.
MANIFEST_VERSION="$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$ROOT/resources/site/download.json")"
RELEASE_TAG="build-$MANIFEST_VERSION"

if ! git rev-parse -q --verify "refs/tags/$RELEASE_TAG" >/dev/null 2>&1; then
  echo "github    REFUSED: no local tag $RELEASE_TAG for the build the" >&2
  echo "          manifest describes. publish-download.sh writes it on" >&2
  echo "          every release and upload.sh writes it on the Apple" >&2
  echo "          path, so either neither ran or the tag was deleted." >&2
  exit 1
fi

REMOTE_TAGS="$(git ls-remote --tags "$REMOTE" 2>/dev/null \
  | awk '{print $2}' | sed 's|refs/tags/||; s|\^{}$||' | sort -u)"
MISSING=""
for t in $(git tag --list 'build-*'); do
  printf '%s\n' "$REMOTE_TAGS" | grep -qx "$t" || MISSING="$MISSING $t"
done

if [ -z "$MISSING" ]; then
  echo "github    every build-* tag is already on $REMOTE"
elif [ "$CHECK_ONLY" = 1 ]; then
  echo "github    --check: tag(s) missing from $REMOTE:$MISSING"
  exit 1
else
  COUNT="$(printf '%s' "$MISSING" | wc -w | tr -d ' ')"
  echo "github    pushing $COUNT tag(s) missing from $REMOTE"
  # shellcheck disable=SC2086
  git push "$REMOTE" $MISSING

  AFTER_TAGS="$(git ls-remote --tags "$REMOTE" 2>/dev/null \
    | awk '{print $2}' | sed 's|refs/tags/||; s|\^{}$||' | sort -u)"
  STILL=""
  for t in $MISSING; do
    printf '%s\n' "$AFTER_TAGS" | grep -qx "$t" || STILL="$STILL $t"
  done
  [ -z "$STILL" ] || {
    echo "github    FAILED: after the push these tags are still not on" >&2
    echo "          $REMOTE:$STILL" >&2
    exit 1; }
  echo "github    tags verified by ls-remote"
fi

# The one that matters, asserted by itself whichever branch ran above: a
# reader who wants the commit 1.81 was built from can now find it.
git ls-remote --tags "$REMOTE" 2>/dev/null \
  | awk '{print $2}' | sed 's|refs/tags/||; s|\^{}$||' \
  | grep -qx "$RELEASE_TAG" || {
  echo "github    FAILED: $RELEASE_TAG is not on $REMOTE, so the commit" >&2
  echo "          this release was cut from is not findable there." >&2
  exit 1; }
echo "github    $RELEASE_TAG is on $REMOTE at $(git rev-parse --short "$RELEASE_TAG")"
