# GAWP Language Model — Specification v0.1

**GAWP** · Graphical Atomic Workbench for Proteins
Status: design draft · 2026-11-17 · Marc C. Deller
Companions: `GRAMMAR.md` · `RENDERER.md` · `ANNOTATION.md` · `DATASOURCES.md`

---

## 0. Verified environment

| | |
|---|---|
| **Hardware** | Mac Studio M2 Ultra · 24 CPU (16P/8E) · **60-core GPU** · 32-core ANE · **128 GB** unified · ~800 GB/s · 564 GB free |
| **Toolchain** | macOS 27.2.1 · Swift 6.4.2 · Python 3.12.8 (anaconda) · uv 0.12.19 |
| **MLX** | `mlx` **0.32.4**, `mlx-lm` **0.32.2** (both mid-Oct 2026) · requires Python ≥3.11, transformers ≥5.7.0 · **not yet installed** |

**Unverified:** the exact current-generation base checkpoint. Community re-quants
reference a `Qwen3.8` family (Sept–Oct 2026) but official repos were not confirmed.
**The spec does not depend on the exact checkpoint** — only on size class and
licence. Phase 1 of the build pins it empirically.

---

## 0.1 Artifact naming

House convention: **`project_model_tokens_round`**.

| Field | Value |
|-------|-------|
| `project` | `gawp` |
| `model` | base checkpoint, lowercased (`qwen3-1.7b`, `qwen3-1.7b-base`) |
| `tokens` | training-set size (`20k`, `250k`) |
| `round` | training round, `r1`, `r2`, … |

| Artifact | Name |
|----------|------|
| Phase 1 smoke, instruct | `gawp_qwen3-1.7b_20k_r1` |
| Phase 1 smoke, base | `gawp_qwen3-1.7b-base_20k_r1` |
| Phase 3 production | `gawp_qwen3-1.7b_250k_r1` |
| HF repos | `Dellboy/<name>` and `Dellboy/<name>-lora` — **private by default** |
| W&B project | `gawp` · run name = the artifact name |
| Training data | `Dellboy/gawp_corpus_250k` (private) |

The planner (job ③) is off-the-shelf and untrained, so it is referenced by its
upstream id only.

---

## 1. Three jobs, one trained model

`GRAMMAR.md` §2: the LLM is a compiler, not an oracle. In practice three jobs of
very different difficulty. Conflating them is the mistake.

| Job | Difficulty | Approach |
|-----|-----------|----------|
| **① Translate** freeform English → canonical Tier 1 | narrow, closed output | **fine-tuned 1.7B + constrained decoding** |
| **② Resolve** vague terms ("the hinge") | needs domain facts | **tool lookup** (KLIFS/UniProt) — never model recall |
| **③ Plan / narrate** multi-step figures, confidence cards | open composition | **off-the-shelf 24–30B @ 4-bit**, on demand, **no training** |

Job ② is deliberately not a model job — that is the purpose of the resolver
registry (`ANNOTATION.md` §3). Job ③ needs no training because the translator
already guarantees syntax; the planner only decides *what*, with the grammar and
tool schemas in context.

> **Exactly one model gets trained.** That is what makes this tractable on one
> machine.

---

## 2. The decision worth more than scale

**Grammar-constrained decoding.** An EBNF→FSM logit mask applied at every decode
step, so the model **physically cannot emit an invalid canonical statement**.

This collapses the task from "generate correct syntax" to "choose the right token
among the valid ones". It is why 1.7B suffices where people reach for 70B, and it
makes the 100% grammar-validity guarantee **structural rather than aspirational**.

MLX supports custom logit processors — a few hundred lines, not a research project.

**Build this before training anything.** It changes what the model must learn.

---

## 3. Model choice

### Translator — **pinned: `Qwen/Qwen3-1.7B` (instruct), LoRA r=32**

Settled at gate G1 on 2026-11-17. Measured on two held-out sets, reported
separately because they answer different questions:

| Held-out set | What it tests | Exact match |
|---|---|---|
| target-disjoint | unseen target strings, seen sentence shapes | **100%** |
| template-disjoint, sealed | unseen sentence shapes | **92.0%** |

The base checkpoint `Qwen/Qwen3-1.7B-Base` scored **0% exact in four
configurations** — the learning rate, the LoRA scale and the data format were
each varied and none moved a loss floor of ~1.33, while the instruct arm reached
0.000 by iteration 100 on the same corpus.

The cause is tooling rather than model quality, and the distinction is kept
because they are different claims: mlx-lm always wraps training data in
`apply_chat_template`, Qwen ships a ChatML template even with the base
checkpoint, and a base model has never been trained on `<|im_start|>` /
`<|im_end|>` — so their embeddings are untuned and LoRA on the linear
projections cannot repair the embedding layer. On the chat corpus the base model
produced a valid canonical statement 45% of the time but 0% exactly: it learned
the statement vocabulary and never the delimiters.

Revisiting the base arm needs the tokenizer's `chat_template` overridden with a
passthrough so training sees raw text. That is logged as a Phase 3 optimisation
and justified only if latency becomes binding — it is not. 330 tok/s on
~18-token statements is ~18 statements per second, far past interactive need.

**A 1.7B-class dense instruct model, Apache-2.0.** Qwen3-family is the default
pick: permissive licence, strong structured-output behaviour, first-class MLX
support, pre-quantised `mlx-community` variants.

| Question | Answer |
|----------|--------|
| Why not bigger? | runs on **every utterance**, must feel instant. Target **<150 ms** end-to-end. 1.7B clears it trivially; 30B cannot |
| Why not smaller? | below ~1B you lose the paraphrase robustness that is the entire reason to use a pretrained LM instead of a hand-written parser |
| LoRA or full FT? | **LoRA r=32, all layers.** The base model's value *is* understanding phrasings never trained on; a full fine-tune on 250k narrow examples sharpens exact-match and quietly destroys that |
| Instruct or base? | **Instruct — settled empirically, 2026-11-17.** `Qwen/Qwen3-1.7B` is pinned. See below |

### Planner

Off-the-shelf 24–30B general instruct at 4-bit (~17 GB), loaded on demand.
No fine-tune. Comfortable alongside the renderer on 128 GB.

---

## 4. Training data

Four generators, by volume.

### ① Grammar-driven synthesis, backwards — ~1.5M

Sample valid canonical statements from the EBNF, **then** paraphrase each into
freeform English with a frontier model.

**Direction matters enormously.** Synthesising the target first means the label is
**correct by construction** and an invalid target is impossible.

### ② PDB-grounded instantiation — ~200k

Instantiate templates against real mmCIF entries so chain IDs, residue numbers and
ligand codes are real. Without this the model learns to emit plausible-but-fictional
residue identifiers — **the worst failure mode available to it**.

### ③ Synthesised PyMOL idiom — ~50k

**AMENDED 2026-12-07, and the amendment is the honest version.** This section
used to read: "GitHub holds tens of thousands of PyMOL scripts … gives the
real-world distribution of what people actually do." Nothing scrapes GitHub.
`PymolCorpus` **synthesises** PyMOL-idiom scripts from its own pools — ten
accessions, twelve ligands, four chains, ten representations, twenty colour
names, under a fixed seed — and runs those through **the deterministic `.pml`
parser built for migration anyway** (`GRAMMAR.md` §10) to get canonical GAWP,
with a frontier model writing the natural-language intent. R7 keeps the corpus
offline, so mining was never available to it.

**What that costs, stated rather than implied.** A synthesised script cannot
surprise the translator: every idiom in the pools is one the reader already
handles, so the clean-conversion rate measures the translator against its own
author's list and not against the long tail where translators break. The
real-world distribution claim is **given up**, not met. `Report.provenance`
carries this sentence into every run's output, because the rate was quoted in
`BENCHMARKS.md` and in `BUILD.md`'s Phase 3 status as though it described
observed usage.

**What it still buys, which is why the generator stays.** The reader is driven
at scale against composed multi-line scripts rather than single lines, which is
where the peephole merges either work or do not; the pairs teach the model a
migration mapping that is a real product feature; and **the migration layer
still pays for itself twice**. Task 3.4's acceptance is now the measurement that
holds the translator honest offline — every idiom the reader *claims* to convert,
exercised (`PymolIdiomCoverageTests`). It found two unreachable claims on its
first run.

### ④ The ambiguity set — ~30k + ~20k multi-turn

Cases where correct behaviour is to **ask**, not answer: "colour the important
bits", "show the interesting residues", a motif absent from this structure.

Train the ask/answer boundary explicitly or the model guesses — and **a confident
wrong residue is the one output that destroys trust.**

Multi-turn covers pronoun resolution (`now colour them red`).

### Mix

Generate ~1.8M; train on a **high-diversity sampled 250k**; hold the rest for eval
and curriculum. Past a few hundred thousand examples a narrow transduction task with
constrained decoding stops improving.

Frontier-model paraphrase generation is one-time, offline, involves no customer
data — precisely the division of labour that lets the **shipped** model run
air-gapped.

---

## 5. Hyperparameters

### Throughput — MEASURED 2026-11-17 on the build host

The pre-build estimate assumed 4096 tokens/step and 15–20 TFLOPS. **Both were
wrong**, and in opposite directions:

| | Estimated | Measured |
|---|---|---|
| tokens/step | 4,096 | **~570** |
| s/step | 2.1–2.8 | **~1.7** |
| tok/s | ~1,500 | **~330** |
| effective TFLOPS | 15–20 | **~3.4** |

Why: GAWP statements are short (~18 tokens), so a batch of 32 packs ~570 tokens,
not 4,096. At that size the step is **launch-latency and memory bound, not compute
bound**, so GPU utilisation is low. Fewer FLOPs per step and much lower efficiency
roughly cancel, leaving wall-clock close to the estimate by accident.

Trainable parameters at rank 32 over all layers: **34.9M / 1,721M = 2.03%**.

### Revised plan

- Phase 1 smoke (2,000 steps): **~57 min per run**
- Phase 3 production (3 epochs over 250k ≈ 15,000 steps): **~7 h — still one
  overnight run**, as specced.

So the plan holds. **Open optimisation for Phase 3:** raise `--batch-size` well
above 32 (memory is nowhere near the limit at 128 GB) to improve utilisation.
Worth a short sweep before committing to the production run.

### Settings

| Parameter | Value |
|-----------|-------|
| model | 1.7B dense instruct, **bf16** (no QLoRA needed — 128 GB is ample) |
| LoRA rank / alpha | **32 / 64**, all attention + MLP projections |
| `--num-layers` | **all** (~28). "Top 16 only" is a memory workaround not needed here |
| batch / seq | **32 / 128**, packed |
| LR / schedule | **1e-4**, cosine decay, 200-step warmup |
| **epochs** | **3** — ~15,000 steps, **~12 h, one overnight run** |
| checkpoints | every 500 steps, eval-gated |
| OOM ladder | quantised base → lower `--batch-size` → `--grad-checkpoint` → shorter seq |

QLoRA needs **no flag** in `mlx-lm` — pointing `--model` at a quantised checkpoint
enables it automatically. Not needed at 1.7B; it is the lever if escalating to 4B
(≈2.5× slower, ~30 h for 3 epochs — still a weekend).

---

## 6. Evaluation gates

A compiler gets compiler standards.

| Metric | Gate |
|--------|------|
| **Grammar validity** | **100%** — less means the decoder is broken, not the model |
| **Exact match**, canonical output, in-distribution | **≥99%** |
| **Execution equivalence** — same scene state even if text differs | ≥99.5% |
| **Held-out family** (train kinase/GPCR, test unseen family) | ≥95% — proves grammar learned, not vocabulary |
| **Silent wrong-residue rate** | **0%** · non-negotiable |
| **Ambiguity calibration** — asks rather than guesses | ask-rate ≥90% on the ambiguous set |
| Adversarial: PyMOL syntax, typos, en-GB/en-US, shorthand | ≥95% |

> **A refusal is always better than a confident wrong residue.**

---

## 7. Shipping

### Run the translator on GPU via MLX, not ANE

Explicitly against the ANE story elsewhere, so stated plainly: ANE excels at
convnets and is the right target for the vision/structure models in `RENDERER.md`
§5 (pocket detection, map denoising, 3Di embeddings). **Transformer decode is
memory-bandwidth-bound**, and MLX on the 60-core GPU beats a Core ML conversion on
both latency and engineering cost.

Claiming ANE for the LLM would be marketing, not architecture.

### Pipeline

```
train bf16 → fuse adapter → quantise to 4-bit → RE-RUN THE FULL EVAL SUITE
```

Exact-match sometimes regresses a point or two under quantisation. Know before
shipping.

### Version stamping

```
# gawp 0.1 · locale en-GB · authored with gawp_qwen3-1.7b_250k_r1
```

Tier 1 replay is deterministic forever; Tier 2 **authoring** is not. The stamp makes
that distinction auditable.

---

## 8. Risks

| # | Risk | Mitigation |
|---|------|-----------|
| 1 | **Training distribution ≠ real phrasing** | failed translations log locally; explicit opt-in to donate phrasings. Telemetry **off by default** — that is the privacy pitch |
| 2 | **Grammar evolves** | constrained decoding means a new term is immediately *parseable* before the model is fluent, so degradation is graceful. Version-lock grammar to model; regenerate data per release |
| 3 | **Checkpoint churn** — the base will be superseded in months | the **data generator and eval suite are the durable assets**. Retraining on a new base should be a one-day job |
| 4 | ~~15–20 TFLOPS is an estimate~~ **Measured: ~3.4 TFLOPS, ~330 tok/s** | resolved 2026-11-17. Short sequences leave the GPU underutilised; wall-clock plan unaffected. Batch-size sweep is an open Phase 3 optimisation. |

---

## 9. Decision log

| Date | Decision |
|------|----------|
| 2027-01-02 | **THE GUARD MARC RULED FOR ON 2026-12-30 IS BUILT, ON BOTH MODELS, AND IT IS SMALLER THAN THE RULING'S OWN ESTIMATE.** His choice on the decision page was the one titled “Do it, and check the words survived”: a suggestion is shown only if GAWP does it, every identifier in the request is still in it, and the verb class has not flipped. `SuggestionGuard` is the second and third of those and needs no structure: the numbers, chain letters, codes in capitals, accessions and the number in “Lys72” that a request names must each be in the suggestion, and a request that opens with a word for writing out, bringing back, showing, hiding or selecting is not answered by a statement of another of those five. It is called from the window's offer, from the app's `--translate`, and from `CommandLayer.compile`, which is the Qwen translator's path; it can only take a suggestion away. The first part, doing it, is `SuggestionGuard.changes`: the statement is applied to a copy of the scene and must change what the scene shows. It is asked only of the five verbs whose whole effect is on the scene, and only in the window, where there is a scene; the window already resolved the suggestion against the loaded structure. **Measured on the recorded answers of 2026-12-29** with the new the tool's “suggestion-guard” command: of the system model's 111 parsing suggestions it stops 7, and of the Qwen translator's 88 it stops 6, four of them the stalled decode that lost its clause. The ruling's page said 37; those 37 were found by the verb checks, which run the tool on a structure and compare pictures, and that is not something the window can do while a person waits. What the window can do it now does. **What it does not catch, said so that nobody takes it for more:** a dropped plain word. Asked to “hide the protein atoms” the model's `hide the atoms` still passes, and a test pins that it does. Its own first run stopped three suggestions wrongly, and each is now a test: “turn off the shadows” is canonically a `show` that takes something away; `2400x2400` is two numbers; 300dpi holds the 300. Run against the system model itself through the app: “restore the view named side” came back `save the view as side` and was not offered. |
| 2026-12-29 | **BOTH MODELS WERE MEASURED ON THE SENTENCES THE GRAMMAR REFUSES, AND A PARSE IS NOT A MEANING.** 200 plain-English sentences from `ml/eval/docs-775.txt` that the baseline grammar refused, one call each. **Apple FoundationModels (the app's `--translate`, the model that ships):** 111 returned a line that parses, 64 an invalid line, 18 a question (`ask:`), 5 the request echoed, 2 nothing; mean 2.2 s, none over 10 s, and it answers with the screen locked. **Qwen 1.7B translator (`gawp-cli translate`):** 94 parse, 85 nothing, 21 over the 45 s limit; mean 14.0 s. **Run as a corpus through the verb checks, GAWP does 74 of the system model's 111 parsing lines and declines 37.** By my reading 33 of the 111 mean what was asked (about 15 of Qwen's 94) — so the model offers something for 56 refused sentences in 100 and the right thing for about 17. Of the 114 sentences still refused after the 1.104 rules it offers a parsing line for 50, and no more than 5 are right: the rules took what the model could do. **The wrong ones are not near misses.** Asked to “restore the view named side” it wrote `save the view as side`, which overwrites the view; asked to “save just the waters to a file”, `hide the water`; asked to “hide the protein atoms”, `hide the atoms`. (The requests are in quotation marks and not backticks because they are what a person typed, not GAWP: `SpecExampleTests` reads every backticked sentence in this file as a claim that it parses, and the gate refused this row for one that does not.) Every one parses, and the parse plus an empty-resolution check is all §5 puts between a suggestion and the user. The design held — nothing is applied unasked — and that is the only reason this is a finding and not a defect. **Qwen's failure has one shape:** all 22 answers slower than 20 s are the request with its distinguishing clause missing; a constrained decode that stalls stops at the last complete statement, which is a wider one. **Proposed, none built** (`BENCHMARKS.md`, *The on-device model, measured twice*): validate by doing rather than parsing; a content-fidelity guard (every identifier in the request survives, the verb class does not flip); retrieved few-shot pairs from the two corpora instead of fixed ones; `ask:` used on purpose when two candidates resolve; a latency cap and one warm process on the Qwen path; a held-out half for anything tuned; and a fixed, answer-keyed set so this is a gate and not a reading. **Not a §6 gate result** — §6's gates were not re-run, and neither model was changed. |
| 2026-12-07 | **Generator ③'s description is amended to synthesis; the distribution claim is given up.** Marc's ruling, from the decision sheet of this date: of four options — amend the specs, commit a small real `.pml` corpus and measure against it, scrape at the scale ③ described, or leave the record as the answer — **amend the specs.** So §4 ③ is now "Synthesised PyMOL idiom", it says what the pools are and what the synthesis costs, and `Report.provenance` prints that sentence in every run so the rate cannot be read again as observed usage. `BUILD.md` 3.4's acceptance moves from "≥90% of SCRAPED scripts convert cleanly" — unmeasurable offline, and never measured — to every idiom the reader CLAIMS to convert being exercised, which `PymolIdiomCoverageTests` measures: 18 commands, 15 representations, 30 selection forms, every one of 79 colour names, 7 reported no-ops, and two source-scan guards that fail when a `case` exists with no case below. **It found two defects on its first run**, both the project's commonest kind: `case "solvent", "resn hoh"` could not be reached (the generic `resn` rule matched first, so `resn HOH` became the residue name `hoh` instead of `water`), and `and not name C+N+O` was applied by string replacement at one call site of five and only to nouns beginning `residues `, so a PyMOL `show sticks` of `polymer and not name C+N+O` dropped the backbone exclusion silently — the wrong-selection failure §4 ④ calls the worst output available. The restriction now travels on `Translated.resolvedNoun`, so `hide`, `colour` and both `distance` operands cannot forget it; `elem N`, claimed in a header comment since task 1.12 and implemented by nothing, translates too. Numbers unchanged: 52,324 examples, and the seven §6 gates. |
| 2026-12-01 | **The on-device translator was measured against the whole vocabulary, and three things about it changed.** Marc asked for the foundation model to be "more adaptable with a bigger vocabulary", so its reach was measured rather than judged: one freeform request per member of the vocabulary (every style, hue, colour property, decoration, entity, flag, measurement kind and verb, and the keyword-led filters) — 174 requests with a definite answer, plus 14 that should be refused or answered with a question. Numbers and method are in `BENCHMARKS.md` under this date. **(1) The prompt showed the model half the language.** It listed the verbs and never the shape of `measure`, so not one of seventeen measurement kinds came back right; it named two colour properties of fourteen. The prompt now reads the hues, the properties and the measurement kinds from the grammar, and gains one pair for each sentence shape that failed. `PromptPairsTests` reads the pairs out of the source instead of holding a copy of them, and the first thing that found was a pair of mine that did not round-trip. **(2) With a structure loaded, the model could offer six verbs.** The app dropped any offer whose object did not resolve to atoms — and the object of a measurement, a camera move, a `call that`, an alignment or a `load` never does. It decides with `UnappliedStatements.forEmptyResolution` now, the rule `gawp-cli run` reports with. **(3) An offer GAWP would refuse on Return is no longer offered**: the unknown-clause rule is asked before "Did you mean". **What did not change, and is the limit:** the model is NOT constrained to the grammar. Apple's framework takes instructions and returns text; there is no token mask to hand it the exported automaton, so the constrained path in §2 remains the CLI's alone. The parser and the resolver are the only guard, which is why (2) and (3) matter. |
| 2026-11-17 | Artifacts named `project_model_tokens_round` per house convention |
| 2026-11-17 | Three jobs; exactly one model trained |
| 2026-11-17 | Grammar-constrained decoding built before any training |
| 2026-11-17 | Translator: 1.7B dense instruct, Apache-2.0, LoRA r=32 all layers |
| 2026-11-17 | Planner: off-the-shelf 24–30B @ 4-bit, no training |
| 2026-11-17 | Vague-term resolution is tool lookup, never model recall |
| 2026-11-17 | Training data synthesised target-first; labels correct by construction |
| 2026-11-17 | `.pml` migration parser doubles as a training-data generator |
| 2026-11-17 | Ambiguity/ask-boundary trained explicitly |
| 2026-11-18 | **Batch size 128**, answering §5's open sweep question. Largest that fits (256 OOMs in the Metal command buffer); ~2× the throughput of 32, since at ~18 tokens a statement the step is launch-latency bound. |
| 2026-11-18 | **LoRA `scale` corrected to 2.0** = alpha/rank = 64/32 per §5. It was 20.0, carried from mlx-lm's rank-8 default and defended in a comment — an effective alpha of 640, ten times the spec. R1 makes the spec the source of truth over a library default. |
| 2026-11-18 | **Ship bf16, not 4-bit.** Task 3.9 measured both: exact match regresses 1.15 points (criterion is ≤1), held-out family drops 3.43, adversarial falls below its gate, and the silent wrong-residue rate leaves zero. 3.2 GB against 934 MB is the price. §7 predicted the regression; the decision is now measured rather than assumed. |
| 2026-11-20 | **Confirmed by Marc: ship bf16.** Asked directly, with the measurement and the criterion in front of him: task 3.9's rule is "exact-match regression ≤1 point, else keep bf16" and the regression measured 1.15. He kept bf16 rather than override by 0.15 of a point for 2.3 GB. The criterion stands as written; nobody had to decide whether to bend it. |
| 2026-11-18 | **Grammar validity is a decoder property, and closing it needs TWO constraints plus open classes.** A mask over closed-class words alone gives 100% validity and 0% exact match — it cannot emit `, 80% transparent`, so it produces fluent nonsense. The mask must also report which OPEN classes (number, percentage, distance, name, comma) the parser admits at each point, decided by probing the parser rather than by a table; and decoding must be per TOKEN with the parser consulted at word boundaries. With both, validity is 100% and accuracy is preserved. |
| 2026-11-18 | **An eval axis must test what users do, not what the generator can produce.** The adversarial `pymolSyntax` axis substituted `as cartoon` → `, cartoon`, yielding hybrids like `show residues , spheres in pale lime` that are neither PyMOL nor GAWP — real PyMOL puts the representation first. They drove a 66% failure rate and taught nothing. Likewise the typo axis mangled numbers, turning `grey 50%` into `grey 500%`: a different valid statement, not a typo, scored as a silent wrong residue. Both corrected. |
| 2026-11-18 | **Anything an eval axis tests, training must teach.** `organic` and `solvent` were in the adversarial vocabulary and absent from the training paraphraser, so the model met them only inside multi-line `.pml` scripts and answered `show the organic as ribbon`. Same gap as the punctuation axis. A gate for robustness nothing teaches is a gate on luck. |
| 2026-11-18 | **Open optimisation: train with `enable_thinking=False`.** Qwen3 is a hybrid reasoning model and mlx-lm's `CompletionsDataset` always applies the chat template with thinking on, so the model emits `<think>\n\n</think>` before every answer — measured empty in 60 of 60 predictions, since a transduction task has nothing to reason about. ~8 wasted tokens per statement on a memory-bandwidth-bound decode (§7). The eval harness strips it, which is correct since the block is a template artifact, not a model output; disabling it properly changes the training distribution and so belongs to a fresh round. |
| 2026-11-18 | **The model never emits a provenance stamp.** Training targets from the PyMOL generator carried `# gawp 0.1 · locale en-GB`, because the reader emits a whole file. A stamp with no `authored with` is a positive claim of deterministic replay (§7), so a model-authored script carrying one inverts the distinction the stamp exists to make. The application owns the stamp; targets are stripped and a test enforces it. |
| 2026-11-18 | **Over-length examples are dropped at export, not truncated.** mlx-lm truncates past `--max-seq-length` and only warns; a truncated completion teaches the model to stop mid-statement. 36 of 250,000 were affected before the stamp strip, none after. |
| 2026-11-18 | **Output channel is marked explicitly**: an `.ask` completion is prefixed `ask:` and a `.refuse` one `refuse:`. The tests only guaranteed that prose does not PARSE as GAWP, which makes the channels distinguishable by attempting a parse and seeing it fail — inference by exception. A prefix makes the channel a fact about the token stream, so the command layer routes before executing and constrained decoding switches on the first token. Neither word is a grammar verb, so a marked completion still cannot be mistaken for a statement. |
| 2026-11-17 | 3 epochs over 250k sampled examples; measured ~7 h on this host |
| 2026-11-17 | ml venv must use a uv-managed interpreter — MLX aborts on anaconda MPICH |
| 2026-11-17 | Zero silent-wrong-residue rate is a hard release gate |
| 2026-11-17 | Translator runs on GPU via MLX, **not** ANE |
| 2026-11-17 | Eval suite re-run after 4-bit quantisation |
| 2026-11-17 | Model version stamped into every authored script |
| 2026-11-18 | Constrained decoding is a REPAIR, not a generation mode: decode free, mask only what the grammar rejects |
| 2026-11-18 | `ask:`/`refuse:` are a channel the grammar does not govern and are exempt from the mask |

