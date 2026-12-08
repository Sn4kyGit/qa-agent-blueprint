# Harness² vs. QA Agent Blueprint — deep analysis & transfer check (2026-12-08)

> **Follow-up:** the concrete, TDD-structured implementation plan for the
> adoptees below lives in `docs/harness2-adoption-plan-2026-12-08.md`.

Peer analysis of [google-research/harness2](https://github.com/google-research/harness2)
("Harness²: Recursive Agent Harnessing for an Open World", Apache 2.0, arXiv
[2610.14224](https://arxiv.org/abs/2610.14224), Google Research, created 2026-10-06,
27.5k stars, 21 commits, **no releases/tags** — pin a commit if you ever depend on it).
Method: full clone at 2026-12-08, deep read of `harness2/core/` (prompts, spec, tree,
recursion, library, selection, ledger), the substrate layer, and the paper abstract,
each read against our own sources (`docs/memory-layers.md`, `docs/artifact-aware-grading-plan-2026-12-08.md`,
AGENTS.md, `retro-learn`, verdict-court agents, evals).

The question asked: *can Harness² make our QA harness better — while we stay
QA-specialized and human-confirmed?* Two readings are answered separately:
**§4 tool-as-is** (run its recursion over our harness) and **§5 patterns**
(harvest its mechanics into the blueprint).

---

## 1. What Harness² is

A framework that **self-optimizes the harness around a fixed model**. A "harness" is
everything outside the weights: prompts, tools, memory, skills, orchestration. Two
connected recursion levels:

- **Task-level recursion** — for the task at hand, a contrastive **Propose–Probe–Compose**
  step: propose harness edits, *execute* the edited harnesses on the same task, then
  compose a refined harness from the behavioral **contrasts between executions**. Key
  claim: this works **without ground-truth feedback** — variance between rollouts is the
  signal. A single step improved GLM-5 and Gemini 3.5 Flash by up to +11.5 (WorkBuddy),
  +4.5 (JobBench), +11.8pp (LAB partial pass).
- **Harnessing-level recursion** — after each task, an experience-reflector distills the
  round into a persistent **improvement harness**: a per-domain library of adopted
  harnesses + evidence-supported lessons that later tasks read before editing.

Everything below is what the code actually enforces, not what the paper claims.

## 2. The mechanics

### 2.1 Eight editable components + an "editable surface" contract (`core/tree.py`)

`SurfaceSpec` declares the editable tree per substrate: c1 system prompt, c2/c6
guardrails (always-on rules), c3 memory, c4 tool guidance, c5 subagents, c6 skills,
c7 scripts, c8 plugins (tool-loop middleware). Hard contract details:

- **Only declared paths are editable** — "anything else is off the editable surface: it
  is dropped before your work is used, however good it is."
- **Omitted-is-inherited**: a proposal emits *only what it changes*; absence means "keep".
  This is a diff-based edit contract that keeps proposals small.
- **Always-on caps with a stated reason** (`always_on_max`, `always_on_cap_reason`) —
  and the prompt-level rule: *"every token here competes with the deliverable — if you
  add, cut"*, plus *"prefer an on-demand skill over new always-on prose"*.
- **Validation with retry feedback**: `validate_tree` must raise "actionable prose: the
  message is fed back verbatim as retry feedback". Two attempts, then inherit base.
- Two substrates ship (`opencode`, `codex`); the shared method is parametrised over the
  surface — the *framework differences are data, not code branches*.

### 2.2 Task-level recursion: Propose–Probe–Compose (`core/recursion.py`, `prompts.py`)

- **Two proposal dimensions**, sampled independently from the same evidence:
  **INV** (invariant — *how the agent works*: tool guidance, scripts, subagents,
  short always-on rules) and **DOM** (domain — *what a practitioner knows*: durable
  facts, situation-scoped skills). The division test in the prompt: *"if your edit stops
  making sense when the subject matter changes, it belongs to them, not you."*
- **Probe**: every candidate harness is rolled out once; the composer sees all
  trajectories. `--k K --mode parallel` probes K INV + K DOM candidates and composes K
  finals; `--mode sequential` refines through K checkpoints (each round's rollout of the
  previous checkpoint is "on-policy evidence").
- **Budget identity** (`core/ledger.py`): R = 4k rollouts, P = 3k improvement stages,
  with per-stage USD/cached accounting and a hard `BudgetError` if the identity misses.
- **Composer's evidence rules** (verbatim intent):
  - "A failure that repeats across the base set is a real property … A defect in 1/k is
    noise, and an edit aimed at it is overfitting to one sample."
  - "Each candidate has ONE rollout, so a single good or bad outcome is weak evidence
    either way. An edit earns its place when a **specific moment in a trajectory** shows
    the mechanism."
  - "Judge the downside as heavily as the upside … a run that produces nothing is the
    costliest failure. If any rollout associated with an edit produced nothing, treat
    that edit as **UNSAFE** unless the evidence is overwhelming."
  - **KEEP_BASE is a valid outcome**; "merging an edit launders it" — the composer is the
    last gate and every original rule still binds it.
  - Notes format forces an auditable decision line: `kept|revised|dropped -> <edit> ->
    <trajectory moment, with counts>`.

### 2.3 Harnessing-level recursion: the experience library (`core/library.py`, `prompts.py::experience`)

Per `(run, domain)`: `INDEX.md`, `harnesses/<task>/harness/` (the **full adopted tree**,
never a summary), `EXPERIENCE.md`. Read before each task, appended after. The reflection
prompt is the strongest artifact in the repo for our purposes:

- **Edit rows first**: for every component any candidate changed: change, *observed
  execution difference*, verdict ∈ `helped | hurt | no observed effect | confounded`.
- **`confounded` is preferred** whenever several components changed at once or a single
  rollout stands behind the difference: *"an invented attribution poisons the library for
  every later task."*
- **At most ONE durable lesson**, schema `cue | lesson | evidence | confidence`:
  - `cue` = **the shape of the situation**, not this task's facts ("when an instrument
    performs several sequential acts and one terminates the actor's own authority, order
    them so the terminating act comes last"), so it can fire on a different matter;
  - `lesson` = an operation on a harness, naming the component;
  - `evidence` = the edit rows it rests on. *"Adoption alone never establishes that an
    edit helped or will transfer."* A lesson resting only on `confounded` rows is
    narrowed or declined. No contrast → `NO_ENTRY` (tombstone, recorded).
- **Reflection reads ALL candidates, not just the adopted one**: selection compared
  deliverables with harnesses hidden, so "the choice says which output read best — not
  which edit worked. Read the trajectories, not the verdict."
- **Anti-contamination**: `library.add` checks the tree for grader verdicts before
  writing; `leak_globs` keeps benchmark answers out; `BenchPrompts` *rejects* prompt
  text containing "benchmark/evaluation/grader/rubric/score" ("describe the WORK, not
  its measurement").

### 2.4 Blind selection & judging (`prompts.py::select`, `core/selection.py`, `core/judge.py`)

- The selector sees `task.md`, `context/source/`, and **anonymized candidate outputs** —
  never the harnesses or trajectories that produced them. `RunView` "never carries a
  score"; scoring happens only in `core.judge`, **after selection committed**.
- Decision order: **DELIVERY → CONFORMANCE → FIDELITY (check claims against the source)
  → INTERNAL CONSISTENCY → OPERATIONAL FITNESS (judge as the downstream consumer/importer,
  not as a reviewer) → FINISH**. "Length and polish are not merits in themselves."
- CONFORMANCE is spelled out in a way our artifact grading should copy: *"the shape is
  part of the request"* — extra columns/sheets/commentary/renamed headers are
  **deviations, not improvements**; and **VALUES ARE VALUES**: a formula in place of the
  number, a placeholder, or a described-but-not-performed calculation "has not delivered
  that value".

### 2.5 Engineering details worth knowing

- Proposer/selector channel spec (`ChannelSpec`): a lone override of channel *or* model
  raises — "a bare-id/provider-prefixed mismatch fails silently downstream".
- OpenCode substrate runs OpenCode **from a pinned source checkout via bun (v1.14.18)**,
  not the installed binary; trajectories are rendered from the event stream into a shared
  `[ACTION]/[OBSERVATION]/[ERROR]` grammar, truncated at ≥ 10k chars ("the range that
  fabricates defects").
- The `BenchmarkAdapter` protocol is the whole seam: *"Implement these and the whole
  method works. Nothing here is method logic."* Benchmarks are values (`BenchSpec`), the
  method is substrate- and benchmark-agnostic.

## 3. Mapping onto our surface

| Harness² concept | qa-agent-blueprint counterpart | Gap |
|---|---|---|
| c1 systemprompt.md / c6 always-on rules | `ROUTER.md` + `.claude/rules/**` | — (ours hook-enforced, stronger) |
| c3 durable memory | `memory/`, `PROJECT.md`/`PRODUCT.md`, learnings | theirs is a per-domain fact file; ours is a **promotion pipeline** (stronger) |
| c6 skills w/ narrow triggers | 36 skills w/ load-discipline | same doctrine ("an untriggered skill is dead weight") |
| c5 subagents / c7 scripts / c8 plugins | 12 agents, scripts, hooks+plugins | — |
| Editable surface + caps + omitted-is-inherited | installer symlinks; no edit contract for learnings/rules proposals | **gap**: no declared-surface discipline on *what a learning may change*, no always-on cap with reason |
| Experience library `cue/lesson/evidence/confidence` + `NO_ENTRY` | `_inbox.md` capture: Problem/Cause/Working solution/Pattern + `seen:` counter | **gap**: no evidence citation, no `helped/hurt/no effect/confounded` verdicts, no tombstone |
| "Adoption alone never establishes that an edit helped" | promotion at `seen: 2` sessions | **direct hit** — our promotion trigger *is* adoption counting |
| Edit rows over **all** candidates, not the adopted one | retro-learn over the whole run | aligned in spirit; we lack the per-edit attribution rows |
| Blind selection (artifacts only, harness hidden) | verdict court (prosecutor/defender/judge over full evidence) | complementary: their bias-control vs. our evidence-first |
| CONFORMANCE + VALUES-ARE-VALUES rubric | `artifact-aware-grading-plan` (6 uncovered rows: graders see answer text only) | **ready to lift** — this is our blocked rubric text |
| Evidence weighing ("1/k is noise", "name the moment", downside = upside) | failure-analysis, test-reliability | partially; not stated as compose rules |
| Budget ledger R=4k/P=3k + per-stage USD | `perf-analysis` over `execution_summary.json` | **gap**: no per-stage cost accounting |
| `validate_tree` prose → retry feedback | guard hooks block with reason text | same idea, ours blocks instead of retrying |
| `leak_globs`, grader-verdict scrubbing | PII/secrets rules, "ticket facts don't belong in rules" | aligned; theirs is mechanically checked on library writes |
| "Generalize, do not memorize" (edit must survive subject change) | retro-learn groom criteria | could be stated as an explicit test |
| Hard rules "each one learned from a previous failure" | learnings → rules promotion | **validates our core loop** — their always-on rules have exactly this provenance |

## 4. Can we run the tool itself over our harness?

**Mechanically: yes, plausibly. Conceptually: not as the driver — as the proposal engine.**

What it would take:

1. **Surface fit.** Their `SurfaceSpec` is parametrised exactly for this ("everything
   that differs between frameworks is data"). We'd define one for our tree
   (`ROUTER.md`, `.claude/rules/`, skills, agents, hooks/plugins) — bounded work, and
   `tree.py` already carries the validate/diff machinery.
2. **A QA `BenchmarkAdapter`.** The seam is honest — `tasks()` (eval cases or replayed
   tickets), `domain_of()` (project/product), `execute()` (run the pipeline in a scratch
   QA home with a candidate tree materialised), `delivered()` (verdict + required evidence
   artifacts exist), `trajectory()` (run dir + `execution_summary.json`), `validate_tree()`
   (manifest conventions + the hook fixture battery), `score()` (our eval judges). This is
   the bulk of the work and the place where our evidence policy must be mirrored exactly.
3. **Cost.** The budget identity is 4k rollouts per task. With our full pipeline per
   rollout that is heavy; only `--k 1` (4 rollouts) is sane, and only over eval fixtures.
4. **Doctrine conflict.** Harness² *adopts* automatically per task. We commit to
   "nothing applied automatically; every change human-confirmed". We would have to use
   its output strictly as a **proposal** (dry-run shape, like `/skill-review`).
5. **Dependency risk.** Research code, 21 commits, no releases; it drives OpenCode from a
   pinned checkout via bun and expects Linux/Python 3.12/uv + (for the real benchmarks)
  GCP/Vertex, Docker, Pandoc/Poppler. Harvest patterns; don't import the runtime lightly.

**Verdict for the tool path:** defer. The value is in its mechanics (§5). Revisit a real
adapter only if the manual Propose–Probe–Compose procedure (P4) proves out on our evals.

## 5. Adoption candidates (ranked)

### P1 — Lesson schema & evidence discipline in `/retro-learn` (cheap, high value)
Harden the capture/promote schema with Harness²'s reflection contract:
- Capture adds `Evidence: <run dir / trajectory moment>` and an attribution verdict per
  proposed change: `helped | hurt | no observed effect | confounded` (prefer `confounded`
  when several things changed at once).
- Promotion rule patch: `seen: 2` is **adoption counting, not proof**. Require at least
  one cited execution contrast before a learning becomes a rule; otherwise promote with
  `confidence: low` or decline (`NO_ENTRY`-style tombstone in `_rejected.md` — we already
  keep rejected learnings, so the slot exists).
- Groom test (their GENERALIZE block): *"if the lesson stops making sense when the
  subject matter changes, it is task trivia — it does not promote."*
- Landing: `.claude/skills/retro-learn/SKILL.md`, `memory/learnings/_inbox.md` format,
  `.claude/rules/core/evidence-policy.md` note.

### P2 — Conformance rubric for artifact-aware grading (unblocks the blocked matrix rows)
Lift `CONFORMANCE_BLOCK` + `VALUES ARE VALUES` + the decision order (DELIVERY →
CONFORMANCE → FIDELITY → INTERNAL CONSISTENCY → OPERATIONAL FITNESS → FINISH) into the
grading rubric sketched in `docs/artifact-aware-grading-plan-2026-12-08.md`. Especially:
shape deviations are defects (extra columns/reordered fields/renamed headers), and a
described-but-not-performed value is missing. This is precisely the rubric text the
six `uncovered` eval rows need once graders can see artifacts.

### P3 — Verdict-court compose rules (prompt hardening)
Add Harness²'s evidence-weighing rules to the court (judge + attorneys):
- "A defect in 1/k runs is noise; a repeated failure is a property." (maps to our
  flake-classification vocabulary)
- "Name the moment: a finding that cannot cite where in the evidence it was observed is
  speculation."
- "Judge the downside as heavily as the upside" — a fix that helps one case and risks
  emptiness elsewhere is a bad fix (useful for `/retest-bug` regression-sweep scoping).
- "No change is a valid outcome" (KEEP_BASE) — anti-pressure toward busywork edits.

### P4 — `/harness-tune`: manual Propose–Probe–Compose over evals (experiment)
A bounded skill, run only on explicit request: pick one failing norm from
`evals/COVERAGE.md` → two candidate rule/skill edits (INV = machinery/procedure vs.
DOM = QA domain knowledge) → run the touched eval cases for each candidate → compose from
the behavioral contrast → **human confirms** the adoption. This is our evals→rules loop
made contrastive. If it pays off twice, revisit the real adapter (§4).

### P5 — Small engineering lifts (opportunistic)
- Per-stage cost accounting in `execution_summary.json` for `perf-analysis`.
- Diff-style "omitted-is-inherited" proposals for learnings/rule edits (smaller reviews).
- Always-on budget annotation: when a rule is added to always-on text, say what it costs
  and cut something ("if you add, cut") — we do this for MCP servers already, not prose.

## 6. What does not transfer

- **Objective mismatch.** Harness² maximizes *task performance on professional
  benchmarks*. We maximize *trustworthy verification* (evidence gate, audit trail, human
  confirmation). Blind adoption of its auto-adopt loop would violate our own doctrine.
- **Its sandbox stance is the opposite of ours**: "executor network access is
  unrestricted, and Codex runs with its sandbox disabled", with a note to restrict
  networking *before evaluation* to avoid leaking rubrics. Our guard/hooks philosophy
  (deny by default, secret reads blocked) stays.
- **Ground-truth-free grading is weaker than ours where we have graders.** Contrastive
  signal from variance is valuable *because* they lack verifiers; our eval battery and
  verdict court are stronger signals where they exist. Use contrast where evidence is
  thin, not as a replacement for the gate.
- **Research-code dependency risk** (no releases, pinned-checkout runner, heavy benchmark
  installs) — patterns yes, runtime import no (for now).

## 7. Verdict

**Yes — the harness improves, primarily by harvesting two mechanisms, not by adopting the
framework.** Harness² independently validates the blueprint's premise (the outer harness
moves the needle with weights fixed) and, more usefully, hands us two things we are
missing: (1) an **evidence contract for lessons** (`cue/lesson/evidence/confidence`,
`confounded`, `NO_ENTRY`, "adoption is not evidence") that fixes the weakest joint in our
learning loop — promotion by sighting count; and (2) a **conformance-first artifact
rubric** that unblocks the artifact-aware grading plan. A third, the contrastive
Propose–Probe–Compose loop, is worth a bounded experiment (`/harness-tune`) before any
decision about wiring the real runtime.
