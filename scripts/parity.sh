#!/usr/bin/env bash
# One script, both binaries, and a failure when they disagree.
#
# **THIS IS THE INSTRUMENT THAT HAS FOUND MORE DEFECTS THAN ANYTHING ELSE IN
# THE PROJECT, and until now it was a person reading two outputs side by
# side.** Every one of these was found that way:
#
#   `with shadows`              drew nothing in the app, traced in the CLI
#   the lasso                   drew nothing in the app
#   `align`                     never applied its transform in the app
#   `compute …`                 "Not understood" in the app, a number in the CLI
#   a failed `measure`          vanished in the app, explained by the CLI
#   `load "x.cif" as the mutant` loaded nothing in the app, worked in the CLI
#   `select nothing`            did nothing in the app; the CLI never calls it
#
# Six of seven are "the app dropped a statement the CLI acted on", which is
# what this compares: both binaries emit `ScriptReport` lines from their own
# real pipelines -- the app through `submit(_:)`, the CLI from inside
# `executeScript`'s loop -- and the two reports are diffed.
#
# It deliberately does NOT compare what each SAID. The CLI prints an SASA
# figure where the app shows a card, and insisting those match character for
# character would compare formatting rather than behaviour.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/GAWP.app/Contents/MacOS/GAWP"
CLI=".build/release/gawp-cli"
[ -x "$APP" ] || { echo "parity   no app bundle; run scripts/bundle.sh" >&2; exit 2; }
[ -x "$CLI" ] || { echo "parity   no release CLI; swift build -c release" >&2; exit 2; }

# **A STALE BUNDLE MAKES THIS LIE.**
#
# While testing the harness I reintroduced a known defect, and the build
# failed -- so `bundle.sh` left YESTERDAY'S bundle in place and parity
# cheerfully reported that both binaries agreed. A comparison against a
# binary that does not contain the change under test is worse than no
# comparison: it reports success for code that was never run.
# EACH BINARY AGAINST ITS OWN SOURCES. The first version compared the app
# bundle against ALL of Sources, so editing `gawp-cli/ExecuteScript.swift`
# -- which the app does not contain -- refused to run. A guard that cries
# wolf on an unrelated edit is one people start passing --force to.
#
# **IT COMPARES MTIMES, SO A FILE TOUCHED WITHOUT CHANGING TRIPS IT, AND THE
# OBVIOUS REMEDY DOES NOT CLEAR IT.** Editing a source and restoring it —
# which mutation testing does constantly — leaves the content identical, so
# `swift build` correctly relinks nothing and the binary keeps its old mtime
# while the source has a new one. The message then says "rebuild it", the
# rebuild is a no-op, and the guard fires again. Twice, in my case.
#
# Delete the binary and build: that relinks for real and settles it.
#
#     rm -f .build/release/gawp-cli && swift build -c release --product gawp-cli
#
# Left as an mtime comparison deliberately. Hashing every source on every
# parity run to avoid a false alarm after a restore would cost more than the
# alarm does, and the alarm is right about the thing that matters — nobody
# should compare two binaries when one may predate the change under test.
stale=$(find Sources -name '*.swift' -not -path 'Sources/gawp-cli/*' \
        -newer "$APP" -print -quit 2>/dev/null || true)
if [ -n "$stale" ]; then
  echo "parity   the app bundle is older than $stale" >&2
  echo "         Rebuild it:" >&2
  echo "           rm -rf build/GAWP.app && swift build && scripts/bundle.sh" >&2
  echo "         Comparing against a stale bundle reports agreement that" >&2
  echo "         means nothing. The rm matters for the same reason as the" >&2
  echo "         CLI's below: a restored file relinks nothing." >&2
  exit 2
fi
stale=$(find Sources -name '*.swift' -not -path 'Sources/GAWPApp/*' \
        -newer "$CLI" -print -quit 2>/dev/null || true)
if [ -n "$stale" ]; then
  echo "parity   the release CLI is older than $stale" >&2
  # **THE `rm` IS PART OF THE REMEDY, and leaving it out cost three gate
  # runs.** Swift compares CONTENT, so after a file is restored to what it
  # already was — a reverted experiment, a `cp` from a backup — the source
  # is newer by mtime while the compiled output is identical, and `swift
  # build` relinks nothing. The binary's mtime never moves and the check
  # cannot be satisfied by the command it printed. The comment at the top of
  # this file has always said so; the message did not.
  echo "         Rebuild it:" >&2
  echo "           rm -f .build/release/gawp-cli && \\" >&2
  echo "             swift build -c release --product gawp-cli" >&2
  echo "         The rm matters: swift compares content, so a file restored" >&2
  echo "         to what it already was relinks nothing and the mtime stays." >&2
  exit 2
fi

SCRIPT="${1:-}"
[ -n "$SCRIPT" ] && [ -f "$SCRIPT" ] || {
  echo "usage: parity.sh <script.gawp>" >&2; exit 2; }

# THE APP IS SANDBOXED and may read only its own container, so the script is
# copied there. Discovered by the harness answering "cannot read" on its first
# run -- honestly, which is why it took one minute rather than an afternoon.
ID=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' \
     build/GAWP.app/Contents/Info.plist)
BOX="$HOME/Library/Containers/$ID/Data"
cp "$SCRIPT" "$BOX/parity-input.gawp"

# **AND THE SCRIPTS IT NAMES, BESIDE IT.** A line that names a script is
# read from beside the script that names it (`ScriptInclusion.reader`),
# and the sandbox that keeps the app out of the checkout keeps it out of
# `fixtures/pml` too. Without this the app answered "not found" and the
# tool ran the file: a difference made by where the harness put things,
# reported as a difference between the binaries.
for named in fixtures/pml/*.pml fixtures/cxc/*.cxc; do
  [ -f "$named" ] || continue
  if grep -qF "$(basename "$named")" "$SCRIPT"; then
    cp "$named" "$BOX/$(basename "$named")"
  fi
done

# **EVERY VERDICT WORD, AND THE LIST IS A FOURTH READER OF THEM.**
#
# `ScriptReport.Outcome` gained `recorded` on 2026-11-28 — a statement that
# entered the script without touching atoms — and the enum, `rendered` and
# `parse` all learned it while this grep did not. So the app's line was
# DISCARDED here, before the comparison ran, and the gate reported `show the
# ligand as spheres` as "the app did not report it at all" when the app had
# reported it perfectly well.
#
# A shell filter is as much a reader of that enum as any Swift code. If a
# verdict word is ever added again, it goes here too.
VERDICTS='^(applied|recorded|said|refused|silent|geometry)'

OUT="${TMPDIR:-/tmp}/gawp-parity.$$"
mkdir -p "$OUT"
trap 'rm -rf "$OUT"' EXIT

caffeinate -dimsu timeout 600 "$APP" -ApplePersistenceIgnoreState YES \
  --script "$BOX/parity-input.gawp" 2>/dev/null \
  | grep -E "$VERDICTS" > "$OUT/app.txt" || true

caffeinate -dimsu timeout 900 "$CLI" run "$SCRIPT" --report \
  --export slide --out "$OUT/parity.png" --samples 1 2>/dev/null \
  | grep -E "$VERDICTS" > "$OUT/cli.txt" || true

[ -s "$OUT/app.txt" ] || { echo "parity   the app reported nothing" >&2; exit 1; }
[ -s "$OUT/cli.txt" ] || { echo "parity   the cli reported nothing" >&2; exit 1; }

# The comparison itself is Swift's, so the rule lives with the format rather
# than being reimplemented in awk where it could drift.
"$CLI" parity "$OUT/app.txt" "$OUT/cli.txt"
