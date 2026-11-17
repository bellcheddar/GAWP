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

Pending in this phase: 1.9 mmCIF · 1.10 selection engine · 1.11 alignment ·
1.12 `.pml` reader · 1.13 resolver and egress ledger · 1.14 FSM export ·
1.16 MLX throughput · 1.17 base-model trial.
