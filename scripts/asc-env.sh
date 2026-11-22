#!/usr/bin/env bash
# Finds the App Store Connect credentials and runs `asc.py` with them in the
# environment. Everything after the script name is passed straight through.
#
# WHY THIS EXISTS, dated so the reasoning survives:
#
# Until 2026-09-13 the credentials lived at
# `~/.claude/skills/marcs-vibe-coding/credentials.env` and seven projects
# sourced that exact path. By 2026-09-27 `~/.claude/skills/` held nothing but
# `synced/`, and the skill reappeared inside it carrying only `SKILL.md` and
# `references/`. The skill had moved from a local folder to a synced one and
# the local folder went with it; `credentials.env` was never part of what the
# skill publishes, so it had nowhere to land. Nobody noticed for two months,
# because the next time anyone needed it was a release.
#
# **A SECRET MUST NOT LIVE IN A DIRECTORY ANOTHER TOOL OWNS.** That tree is
# rewritten by a sync process — its mtime moves every session — so a file put
# back there is waiting to be deleted a second time. The first candidate below
# is a directory nothing but the user writes to. The legacy path is still
# searched, because seven other projects still name it and a tool that only
# works after everything else is migrated is a tool that does not work.
#
# `asc.py` itself reads ONLY the environment and never a file, which is the
# G2 rule and is why this wrapper exists rather than a loader inside it.
set -u
cd "$(dirname "$0")/.."

# The search itself lives in credentials.sh, which upload.sh sources too.
. ./scripts/credentials.sh

exec python3 ./scripts/asc.py "$@"
