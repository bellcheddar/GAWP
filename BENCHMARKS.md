# GAWP Benchmarks

Append-only measurement log (BUILD.md R4). All figures measured on the build host.

**Host** — Mac Studio M2 Ultra · 24 CPU (16P/8E) · 60-core GPU · 32-core ANE ·
128 GB unified · macOS 27.2.1 · Swift 6.4.2

---

## Phase 1 · Core

### 2026-11-17 — grammar (tasks 1.2–1.6)

| Measurement | Value |
|---|---|
| Test assertions passing | 50 |
| GRAMMAR.md §12 corpus scripts round-tripping byte-identically | 4 / 4 |
| Parse idempotence `canon(canon(x)) == canon(x)` | holds on all 4 |
| Nested-boolean rejection | 3 / 3 cases rejected |
| Full suite wall-clock | < 0.03 s |

### 2026-11-17 — automaton and migration (tasks 1.14, 1.12)

| Measurement | Value |
|---|---|
| Automaton states / transitions | 8 / 388 |
| Corpus statements accepted by the automaton | all |
| GRAMMAR.md §12.1 PyMOL script → canonical GAWP | **exact match**, 13 lines → 7 statements |
| Grammar test assertions | 47 in 7 suites |
| Migration test assertions | 8 in 2 suites |

### 2026-11-17 — ml environment

| Item | Value |
|---|---|
| mlx / mlx-lm | 0.32.4 / 0.32.2 |
| wandb | 0.31.0 |
| Base checkpoints downloaded | `Qwen/Qwen3-1.7B`, `Qwen/Qwen3-1.7B-Base` (Apache-2.0) |
| W&B auth | `api.wandb.ai` in `~/.netrc` |
| HF auth | user `Dellboy` |

Pending in this phase: 1.9 mmCIF · 1.10 selection engine · 1.11 alignment ·
1.12 `.pml` reader · 1.13 resolver and egress ledger · 1.14 FSM export ·
1.16 MLX throughput · 1.17 base-model trial.
