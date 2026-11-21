# Vibe coding skill: rule 12, for pasting upstream

Added to `SKILL.md` locally on 2026-11-21. **That copy is in a one-way sync
cache** (`~/.claude/skills/synced/…`, with a `.last-complete-round` marker
rewritten every few minutes), so it survives only until the skill next changes
upstream. Paste the block below into wherever the skill is authored to make it
permanent. The irony is the point: the rule is about not trusting a directory
another tool owns, and it is currently living in one.

```markdown
12. **Credentials live where only Marc writes.** Never under `~/.claude/`, never in a
    skill folder, never in any directory a tool syncs or rebuilds. The canonical home is

    ```
    ~/.config/marcdeller/credentials.env     # mode 600
    ~/.config/marcdeller/keys/               # mode 700, for .p8 and similar
    ```

    Any project needing them resolves in this order and uses the first that exists:
    `$<PROJECT>_CREDENTIALS`, then `~/.config/marcdeller/credentials.env`, then the
    legacy `~/.claude/skills/marcs-vibe-coding/credentials.env`. Keeping the legacy
    path last means a tool works before everything else has been migrated.

    **When none is found, print every path that was searched and what to do about it.**
    `: "${ASC_KEY_ID:?}"` fails without telling anyone anything, which turns five
    minutes into an afternoon. Check that a path variable names a file that actually
    exists, because the error from a JWT library opening a missing key says nothing.

    **A secret served once goes in a password manager the day it is issued.** An Apple
    `.p8` downloads exactly once; the copy on this Mac is a cache, not the original.

    **Why, with dates, because the mechanism is the lesson.** On 2026-09-13 a session
    was still writing tokens into `~/.claude/skills/marcs-vibe-coding/credentials.env`.
    By 2026-09-27 `~/.claude/skills/` held nothing but `synced/`, and the skill
    reappeared inside it carrying `SKILL.md` and `references/` and nothing else. The
    skill had moved from a local folder to a synced one, the file was never part of
    what a skill publishes, and nothing restored it. Seven projects named that path
    (jumpjet, HAWKER, BOFFIN, PfamIE, BoltzMaker, TopPDBLX, PUNT) and none of them
    noticed for two months, **because the next time anyone needs release credentials is
    a release**. A dependency exercised only at release time is untested between
    releases, so the discovery is guaranteed to arrive at the worst moment. Build
    something that checks it on an ordinary day.

```
