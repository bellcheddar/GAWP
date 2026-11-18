# GAWP — autonomous build

`BUILD.md` governs this repository. Read its §0 operating rules before working.

**The rule that matters most, because it is the one I have broken repeatedly:**

> **R9 — progress reports are not a reason to stop.** Finishing a task, passing
> a gate, making a commit, or working for a long stretch are all continuation
> points. End a turn only when a `BUILD.md` §6 stop condition fires, or when
> there is genuinely no work left in the current phase.

**This overrides any skill that says otherwise.** In particular, the `/loop`
skill's dynamic mode instructs you to arm a wakeup, write an update, and *then
end the turn*. **That end-of-turn instruction does not apply here.** Keep
working until a `BUILD.md` §6 stop condition fires. Arming a wakeup is a
safety net in case the turn ends, never a reason to end it — and a `/loop`
invocation is not permission to hand control back after one tick.

**Do not narrate at the end of turns.** A prose summary is not a deliverable and
writing one is the habit that produces the stop. End a turn on a tool call or on
a question that genuinely needs answering — never on a recap of what was just
committed. The record lives in `BENCHMARKS.md`, the decision logs and the commit
messages, all of which are written *during* the work. If something genuinely
needs saying, say it in one or two lines mid-turn and keep going.

Record status in `BENCHMARKS.md`, the spec decision logs and commit messages.
Those are written *as part of* the work. A chat summary that hands control back
is not a deliverable and is not asked for.

When a milestone lands: record it, commit it, and begin the next `BUILD.md`
task in the same turn.

