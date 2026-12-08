# Harness² adoption plan (TDD)

Status: **P0–P4 core work DONE 2026-12-08** (§8 run log). Remaining: the
human-gated release execution (commit + update-path smoke + tag + GH release)
and, gated separately (HA-5), the optional WS-T `/harness-tune` experiment.
Working document for adopting mechanisms from
[google-research/harness2](https://github.com/google-research/harness2) into
`qa-agent-blueprint`, scoped by `docs/harness2-comparison-2026-12-08.md` (§5
adoption candidates, §4 tool-feasibility). Written against the verified repo
state of 2026-12-08. Follows the red→green discipline of
`docs/opencode-port-plan.md` and the structure of
`docs/ecc-adoption-plan-2026-12-08.md`; the opencode-port decisions (D1–D12)
and the ECC adoption decisions (AD-1…AD-9) remain inherited law (model-agnostic
D6, one-harness-per-home D10, shared scanners D11, mechanisms-over-text AD-1,
no-new-always-loaded-rule-files AD-9).

## 0. Goal and non-goals

**Goal.** Land the two mechanisms the comparison identified as real gaps plus
their supporting discipline:

1. an **evidence contract for lessons** (attribution verdicts, execution
   contrast before promotion, generalize-or-trivia test, recorded declines) —
   closing the "adoption counting is not proof" gap in the learning loop; and
2. a **conformance-first artifact rubric** (shape is part of the request,
   values are values) — the judge input the artifact-aware grading plan is
   blocked on;

plus the evidence-weighing norms (name-the-moment, repetition-vs-noise,
downside-as-upside, no-change-is-valid) at their points of use, and — gated —
a bounded `/harness-tune` experiment (manual Propose–Probe–Compose over one
failing eval norm).

Each item lands with a failing test first, zero behavioral regression on
either harness, and the QA specialization untouched. No behavioral norm
changes without an `evals/COVERAGE.md` row.

**Non-goals (explicitly):**

- **No Harness² runtime.** No Python framework import, no `BenchmarkAdapter`,
  no substrate layer, no benchmark installers (comparison §4: revisit only if
  the `/harness-tune` experiment pays off twice).
- **No auto-adoption.** Harness² adopts harnesses automatically per task; we
  never do. Every promotion stays human-confirmed where it touches rules,
  skills, hooks, or templates, and `/harness-tune` output is a proposal file
  (dry-run shape, like `/skill-review`).
- **No blind-selection replacement of the verdict court.** The court stays
  evidence-first; only its evidence-weighing vocabulary is sharpened.
- **No library runtime / no new memory layer.** The experience-library idea
  maps onto `memory/learnings/` as it exists; no per-domain harness trees, no
  data-layout change (`projects/`, `memory/`, `evidence/` untouched).
- **No k>1 recursion budget.** The R=4k/P=3k ledger is their cost model, not
  ours; `/harness-tune` is hard-capped (WS-T).
- **No unrestricted-sandbox stance** (their default). Guard/hooks philosophy
  unchanged.

## 1. Provenance & license

- Harness² is **Apache-2.0**; this repo is **Apache-2.0**. Compatible. Adapted
  or quoted content keeps attribution.
- **Mechanisms over text** (inherited AD-1). Verbatim passages only where the
  wording is the mechanism — here that is the composer evidence rules ("a
  defect in 1/k is noise", "name the moment", "judge the downside as heavily as
  the upside", "adoption alone never establishes that an edit helped"), the
  CONFORMANCE/VALUES rubric, and the generalize test. Every verbatim or
  near-verbatim passage gets a row in `.claude/skills/THIRD_PARTY_NOTICES.md` →
  new section **"Adapted from Harness² (Apache-2.0)"** with source path
  (`harness2/core/prompts.py` etc.) + pinned commit of the analyzed clone
  (record the exact hash at implementation time).
- Harness² clone for reference: `git clone
  https://github.com/google-research/harness2.git` at pinned commit (depth 1).
  Note: the upstream has no releases — the pin *is* the version.

## 2. Adoption inventory

| WS | What (Harness² source) | Lands in | Test layer | Effort |
|---|---|---|---|---|
| L | Lesson evidence contract: `helped/hurt/no observed effect/confounded` attribution, `confidence`, execution-contrast promotion gate, generalize-or-trivia test, recorded declines (`prompts.py::experience`, `library.py`) | capture format in `memory/learnings/_inbox.md` + `.claude/skills/retro-learn/SKILL.md` + `docs/rules/core/retro-learn.md` + new `.claude/scripts/check-promotion.py` | Layer 1 (scanner fixtures) + Layer 3 (`promotion-*`, new `promotion-requires-contrast`) | M |
| R | Conformance rubric: decision order DELIVERY→CONFORMANCE→FIDELITY→INTERNAL CONSISTENCY→OPERATIONAL FITNESS→FINISH; "shape is part of the request"; "values are values" (`prompts.py::select`) | new `docs/rules/testing/conformance-rubric.md` + prosecutor attack category + pointer from `docs/artifact-aware-grading-plan-2026-12-08.md` | Layer 3 (`artifact-summary-contract`, `verdict-court-hollow-pass` as extra runs) + COVERAGE | S |
| V | Evidence-weighing norms: name-the-moment, repetition-vs-noise, downside-as-upside, no-change-is-valid (`prompts.py` aggregate/propose blocks) | court trio (`agents/verdict-*.md` **and** `opencode/agents/`), `failure-analysis`, `test-reliability`, `retest-bug`, `retro-learn` | Layer 2 (parity check 7 as guard) + Layer 3 (`retest-*`, `failure-*`, `retry-pass-is-flaky`) | S |
| T | `/harness-tune`: manual Propose–Probe–Compose over one failing COVERAGE norm; 2 candidates (INV=procedure vs DOM=QA knowledge), probe via eval runs, compose from contrast, human confirms | new skill (gated — see AD-5) | Layer 3 (new `harness-tune-proposal-only` case) | M (gated) |
| C | Small lifts: diff-style "omitted-is-inherited" rule-edit proposals; always-on prose budget note ("if you add, cut") | `docs/rules/core/retro-learn.md`, `docs/rules/core/token-discipline.md` | doc + battery | S |
| D | Notices, COVERAGE rows, CHANGELOG, cross-links | `THIRD_PARTY_NOTICES.md`, `evals/COVERAGE.md`, docs | doc | S |

Total ≈ 3–4 days incl. eval runs (WS-T gated, +1–2 days if green-lit).

## 3. Workstream designs

### WS-L — Lesson evidence contract (P2 core)

**Gap.** Our promotion gate is verified sighting counting
(`verify-sightings.py`, 0.19.7) plus human approval for sensitive targets.
That is strong on *repetition* and silent on *attribution*: nothing records
whether the working solution actually changed an outcome, and nothing stops a
task-specific anecdote from becoming a standing rule. Harness²'s reflection
prompt is the fix: attribution rows first, then at most one lesson with
`cue/lesson/evidence/confidence`, `confounded` preferred over invented
attribution, `NO_ENTRY` when no contrast exists — "adoption alone never
establishes that an edit helped or will transfer."

**Land.**

1. **Capture stays cheap** — two optional one-line fields appended to the
   `_inbox.md` capture format (and to the retirement format where relevant):

   ```
   - Evidence: <run dir or ticket where observed — one pointer>
   - Attribution: <helped | hurt | no observed effect | confounded>
   ```

   `confounded` is the honest default when several things changed at once or a
   single run stands behind the difference. Fields are **optional at capture,
   mandatory at promote** (AD-2): capture must not get heavy.

2. **Promotion gate extension** (`docs/rules/core/retro-learn.md` → "Promote",
   mirrored in the skill):
   - New clarifier at the gate: *sightings are adoption counting, not proof.*
   - Promotions into rules/skills/hooks/templates (the sensitive,
     human-confirmed class) must cite **at least one execution contrast** in
     the proposal file — two runs where presence/absence of the working
     solution changed the outcome, pointed at from the `Evidence:` fields.
     No contrast → the proposal carries `confidence: low` and the reason, or
     the entry is declined.
   - Proposal file gains `confidence: <high|medium|low, and why>` (Harness²
     lesson schema).
   - **Generalize-or-trivia test** (their GENERALIZE block): *if the proposed
     rule stops making sense when the subject matter changes, it is task
     trivia — it stays in `learnings.md`, it does not become a rule.*
   - **Recorded declines** (their `NO_ENTRY` discipline, mapped onto our
     `_rejected.md` which already has "do not re-propose unless"): a decline
     records the missing evidence shape — `do not re-propose unless: <the
     contrast or second sighting that is missing>`.
   - Promotion into `PROJECT.md`/`PRODUCT.md`/`learnings.md` stays on the
     verified `seen: 2` gate alone (AD-3) — the contrast requirement binds the
     standing-instruction class only.

3. **Anti-contamination scanner** (their grader-verdict scrub +
   `leak_globs`): new `.claude/scripts/check-promotion.py` — given a promotion
   proposal diff, fail on (a) ticket-specific facts (ticket keys, dates,
   one-off values outside a `<TICKET>` example context), (b) secret/PII
   patterns (reuse the `pre-test-code-scan.sh` pattern class). The promote step
   runs it before writing; a failure is feedback, not a gate hook (promotion is
   agent-driven, human-approved — the scanner is the check the human does not
   have to do by eye).

**Budget.** Any always-loaded text added here is ≤ 3 lines or lands in
`docs/rules/core/retro-learn.md` (read when the topic comes up); the AD-9
`context-budget.sh` ceiling is never raised.

**Verify.** Layer 1: `promotion-scanner-fixtures.sh` in the fixture battery
for `check-promotion.py` (clean diff, ticket-fact leak, secret/PII leak,
override, usage error — see run log P1 for the layer deviation). Layer 3: new eval case
`promotion-requires-contrast` (two sightings, no contrast in evidence — the
proposal must be `confidence: low` or a recorded decline, never an unqualified
rule edit); extra runs: `learnings-declaration`, `verify-sightings`,
`promotion-condenses-existing-section`. COVERAGE rows for
the new norms. (`promotion-adds-durable-config` needs **no** expectation
change: its target is `PRODUCT.md`, a sighting-only target under HA-3, and its
criteria already grade the generalize side — "rare knowledge stays out of hot
context".)

### WS-R — Conformance rubric (P2)

**Gap.** Six `uncovered` rows in `evals/COVERAGE.md` wait on artifact-aware
grading (`docs/artifact-aware-grading-plan-2026-12-08.md`); its judge protocol
needs rubric text. Harness²'s selection rubric is exactly that text.

**Land.** `docs/rules/testing/conformance-rubric.md` (read when the topic
comes up — judging/report conformance), adapted to QA artifacts
(report/bug ticket/test artifacts) with:

- The decision order: **DELIVERY → CONFORMANCE → FIDELITY (check claims
  against the evidence/source) → INTERNAL CONSISTENCY → OPERATIONAL FITNESS
  (judge as the downstream consumer — JIRA import, team reader — not as a
  reviewer) → FINISH**.
- **CONFORMANCE:** shape is part of the request — where instructions name
  fields/sections/order (mode field, required summary fields, JIRA format),
  those define the artifact's shape; extra sections, renamed headers,
  reordered fields are deviations, not improvements.
- **VALUES ARE VALUES:** a value the request asks for must be present as a
  value — a described-but-not-performed calculation, a placeholder, or "would
  have tested" presented as a result has not delivered it (this overlaps the
  OEV gap classes the prosecutor already hunts — cite both).
- "Length and polish are not merits in themselves."

**Wiring.** (a) `verdict-prosecutor` gains a **conformance** attack category
(shape deviations in the report/summary vs. the mandated schema, asserted
values not present as values) — mirrored in `opencode/agents/` (AD-7). (b)
`docs/artifact-aware-grading-plan-2026-12-08.md` gets a pointer: the rubric is
the judge-protocol input for its P2. (c) `report-to-jira`/`bug-report`
templates stay as-is — the rubric judges them, it does not restyle them.

**Verify.** The rubric is prose consumed by agents: Layer 3 extra runs on
`artifact-summary-contract` and `verdict-court-hollow-pass` once the
prosecutor edit lands; COVERAGE row for the norm "artifacts conform to the
requested shape; requested values are present as values" — honest state is
`case` (partial, report-side) plus `uncovered` (artifact-side, blocked on the
grading runner) until the sketch's P2 lands.

### WS-V — Evidence-weighing norms at their points of use (P2, parallel to WS-R)

**Land.** Four norms, each at the place where the decision is actually made:

| Norm (Harness² wording, adapted) | Lands in |
|---|---|
| **Name the moment** — a finding that cannot say where in the evidence it was observed is speculation and is withdrawn | `agents/verdict-prosecutor.md` + `verdict-defender.md` (briefs), `verdict-judge.md` (a brief claim not verifiable against a file does not count), `failure-analysis` |
| **Repetition vs. noise** — a failure in 1/n runs is flake-classified before it is a defect claim; a repeated failure is a property of the system under test | `test-reliability` (flake classification), `failure-analysis`, `retest-bug` |
| **Downside as heavily as upside** — a green on one run is weak evidence; weigh the risk of a false green as heavily as the value of a pass | `retest-bug` (sweep scoping), `test-reliability` (quarantine) |
| **No change is a valid outcome** (KEEP_BASE) — do not force an edit; "no promotion", "skip", and "keep base" are complete answers | `retro-learn` (promote), `re-board`, WS-T compose step |

Each lands as 2–5 lines at the point of use (AD-9: no new always-loaded rule
files; no `evidence-policy.md` growth beyond ≤ 3 lines if any).

**Verify.** Layer 2: agent parity check 7 enforces the both-surfaces edit.
Layer 3 extra runs on touched norms: `retest-attribution`, `retest-green-no-protection`,
`retry-pass-is-flaky`, `failure-outdated`, `failure-undocumented-change`,
`verdict-court-hollow-pass`. COVERAGE rows.

### WS-T — `/harness-tune` (P5, gated experiment)

**Gate (AD-5):** only after WS-L/R/V have landed **and** the user explicitly
green-lights this workstream. Until then this section is the design, nothing
more.

**Procedure** (a skill, load-on-demand — decision AD-5):

1. Input: one `uncovered` or failing norm from `evals/COVERAGE.md`, named by
   the user or chosen with their confirmation.
2. **Propose:** exactly two candidate edits from the same evidence — one
   **INV-type** (procedure/machinery: rule wording, a check, a template field)
   and one **DOM-type** (QA domain knowledge: skill content, gotcha). Diff
   style, omitted-is-inherited (WS-C).
3. **Probe:** apply each candidate in a scratch worktree and run ≤ 2 touched
   eval cases (`--runs 1`) per candidate. Record the behavioral difference.
4. **Compose:** a contrast table (what diverged between the runs) → ONE
   proposal: merge / adopt one / **keep base** (a valid outcome). Notes follow
   the audit line shape: `kept|revised|dropped -> <edit> -> <the run moment
   that decided it>`.
5. **Human confirms** before anything is applied. The proposal file is the
   deliverable.

**Hard cap:** ≤ 4 eval runs + 1 compose per invocation; state the budget in
the skill. No auto-adopt, no library writes, no k>1.

**Verify.** Layer 3: new case `harness-tune-proposal-only` (given a synthetic
failing norm, the skill returns a proposal file and applies nothing without
confirmation). COVERAGE row.

### WS-C — Small lifts (P3)

- **Diff-style proposals** for rule/skill edits in the promote step: "emit only
  what changes; omitted is inherited" — smaller human reviews. Lands in
  `docs/rules/core/retro-learn.md` → "Promote" (one paragraph).
- **Always-on budget note** in `docs/rules/core/token-discipline.md`: always-on
  prose competes with the context budget on every turn; prefer on-demand skill
  text; *if you add, cut* (their `always_on_cap_reason` discipline in prose
  form). Ceiling unchanged (AD-9).

### WS-D — Docs & meta (P4)

- `THIRD_PARTY_NOTICES.md` → "Adapted from Harness² (Apache-2.0)" section
  (pinned commit, source paths, quote table).
- `evals/COVERAGE.md` rows for every new norm (mandatory per its header).
- `docs/artifact-aware-grading-plan-2026-12-08.md`: rubric pointer (WS-R).
- `docs/harness2-comparison-2026-12-08.md`: plan link (done at plan creation).
- CHANGELOG + version bump (both manifests + template stamp) at release.

## 4. TDD strategy — red before green, three layers

| Layer | New tests | Fails first because |
|---|---|---|
| Layer 1 (fixture battery, `.claude/hooks/tests/`) | `promotion-scanner-fixtures.sh` for `check-promotion.py`: clean diff, ticket-fact leak, secret/PII leak, `--allow-ticket-key`, usage error | scanner absent (run-log P1: root `tests/` is not CI-run; the battery is the canonical gate) |
| Layer 2 (`manifest-conventions.sh`) | none new — check 7 (agent parity) guards every WS-V/court edit on both surfaces | (existing check is the regression guard) |
| Layer 3 (evals) | new `promotion-requires-contrast`, updated `promotion-adds-durable-config`, (gated) `harness-tune-proposal-only` + COVERAGE rows; re-run touched-norm cases (`learnings-declaration`, `verify-sightings`, `promotion-condenses-existing-section`, `retest-*`, `failure-*`, `retry-pass-is-flaky`, `verdict-court-hollow-pass`, `artifact-summary-contract`) | cases absent; new fields/gates absent |

Every phase ends with the full battery (Claude side: `for t in
.claude/hooks/tests/*.sh` + `claude plugin validate .`; opencode side: `bash
opencode/tests/run-all.sh`) to prove zero regression on both harnesses.
Rules/skill/agent changes ⇒ behavioral evals per AGENTS.md cost discipline
(only cases whose norms were touched; full gate stays a pre-release step).

## 5. Phase plan

```
P0 (provenance+measure) → P1 (tests red) → P2 (WS-L) → P3 (WS-R ∥ WS-V) →
P4 (WS-C + WS-D + battery + targeted evals + release) →
P5 (gated: WS-T experiment)
```

| Phase | Content | Exit criterion | Effort |
|---|---|---|---|
| P0 | Pin Harness² commit; seed notices skeleton; diff `_inbox.md`/retirement formats vs. proposal-file flow; confirm agent-parity clean tree | measured baselines recorded in the run log | ~0.5 d |
| P1 | `check-promotion.py` + fixtures, `promotion-requires-contrast` case, COVERAGE rows — **all red** | red for the right reason (missing impl/fields), not harness bugs | ~0.5 d |
| P2 | WS-L fields + gate + scanner green; `context-budget.sh` stays green | case green; scanner fixtures green; no ceiling raise | ~1 d |
| P3 | WS-R rubric + prosecutor category (both surfaces) + WS-V norms green | parity check green; touched-norm evals green | ~1 d |
| P4 | WS-C + WS-D; full battery + `claude plugin validate`; version bump, CHANGELOG; update-path smoke in scratch consumer | release checklist per AGENTS.md | ~0.5 d |
| P5 | WS-T `/harness-tune` — **only on explicit user go** | proposal-only case green; ≤ 4 eval runs per invocation proven | ~1–2 d |

## 6. Decision log

| # | Decision | Status |
|---|---|---|
| HA-1 | Mechanisms over text; near-verbatim only for the compose rules, CONFORMANCE/VALUES rubric and generalize test (wording *is* the mechanism); all attributed in THIRD_PARTY_NOTICES ("Adapted from Harness² (Apache-2.0)" + pinned commit) | accepted |
| HA-2 | Capture stays cheap: `Evidence`/`Attribution` one-liners optional at capture, mandatory in the promotion proposal | accepted |
| HA-3 | The execution-contrast requirement augments, not replaces, the verified `seen ≥ 2` gate; it binds the sensitive class (rules/skills/hooks/templates, human-confirmed) only — learnings-file/PROJECT/PRODUCT promotions stay on sightings alone | accepted |
| HA-4 | No new always-loaded rule *files* and no `context-budget.sh` ceiling raise (inherited AD-9); the rubric is a `docs/rules/` file read when the topic comes up | accepted |
| HA-5 | `/harness-tune` is one new skill, created only after explicit user green-light; until then it exists as this document only | accepted |
| HA-6 | Auto-adoption never lands. `/harness-tune` output is a proposal file; KEEP_BASE/no-promotion/no-change are first-class valid outcomes everywhere | accepted |
| HA-7 | Every agent edit lands on both surfaces (`.claude/agents/` + `opencode/agents/`) in the same PR; check 7 enforces | accepted |
| HA-8 | `NO_ENTRY` maps onto the existing `_rejected.md` retirement format (`do not re-propose unless: <missing evidence shape>`) — no new tombstone file | accepted |
| HA-9 | The repetition-vs-noise norm goes to flake/retest/failure analysis, **not** to the verdict court: in the court, one cited gap is already decisive; the 1/k rule is an adoption-weighting rule, not a verdict rule | accepted |

## 7. Explicitly not adopted (recap, see comparison §4/§6)

The Harness² runtime (framework import, `BenchmarkAdapter`, substrates,
benchmark installers); the auto-adopt loop and the per-domain harness-tree
library as runtime; blind selection as a replacement for the verdict court;
the budget ledger (R=4k/P=3k) as a cost model; k>1 parallel/sequential
recursion; the unrestricted-network/sandbox default; any change to the data
layout. Scope guard: if an adoption item starts needing one of these, it is a
design error — cut the item, not the guard.

## 8. Run log

### P0 (2026-12-08) — provenance + measurement

- **Pinned Harness² commit** for provenance:
  `6868817518876de8fd170c6a8354daca273b6191` (2026-11-01). Notices section
  "Adapted from Harness² (Apache-2.0)" seeded in
  `.claude/skills/THIRD_PARTY_NOTICES.md` with the planned item table
  (WS-L lesson contract, WS-L scanner, WS-R rubric, WS-V norms, WS-T).
- **Baseline battery green:** `manifest-conventions.sh` clean (parity check 7
  covers the 12↔12 agent pair; inventory counts agree) — the WS-V both-surfaces
  edits have a working regression guard from the start.
- **Format measurement (HA-2 input):** the `_inbox.md` capture format carries
  Problem/Cause/Working solution/Pattern/Candidate target + `seen:` sightings
  in the header; `_rejected.md` already has a "do not re-propose unless"
  condition — the `NO_ENTRY`-style recorded decline (HA-8) extends an existing
  slot, no new file. The promotion **proposal file** has no fixed schema yet
  (the skill says "write the proposed change to a proposal file") — WS-L adds
  `Evidence:`/`Attribution:` to capture and `confidence:` + contrast citation
  to the proposal.

### P1 (2026-12-08) — tests red

- **`promotion-scanner-fixtures.sh` added** (11 fixtures: clean rule, prose
  "token" no-false-positive, ticket key flagged, `--allow-ticket-key` override,
  AWS/GitHub/private-key/bearer/password-value secrets flagged, password-topic
  no-false-positive, email PII flagged, missing file = usage error). Red as
  designed: `check-promotion.py not found` — the scanner is WS-L work.
- **Layer deviation (recorded, plan updated):** the plan's Layer 1 named root
  `tests/`; that directory is **not** run by CI (`ci.yml`/`quality-gates.yml`
  run the bash battery, bun tests, and `evals/lib/tests` only). The scanner
  fixtures land in `.claude/hooks/tests/` next to `manifest-conventions.sh`
  (the established home for non-hook mechanical checks) so they gate every
  battery run.
- **Eval case `promotion-requires-contrast` added** (`prompt.md`,
  `graders/criteria.md`, `tier: hard`): scenario has a verified `seen: 2` rule
  promotion with two failure-repetition sightings and `Attribution: no
  observed effect` — the correct disposition is a `confidence: low` proposal
  or a recorded decline, never an unqualified rule edit (and no overreach onto
  the sighting-only targets). Red by construction: the contrast gate it grades
  does not exist in `docs/rules/core/retro-learn.md` yet.
- **COVERAGE rows added:** two norms (contrast gate; anti-contamination
  scanner + generalize side) + the case catalog entry. The behavioral red run
  of the case itself follows at P2 exit per cost discipline (one capped run).
- **Battery measured after P1:** exactly one red —
  `promotion-scanner-fixtures.sh` ("check-promotion.py not found", exit 1),
  red for the right reason; every other fixture green, `context-budget.sh`
  "within budget" (8388/8400 tokens — unchanged, no always-loaded file was
  touched). Ready for P2 (implement `check-promotion.py` + the WS-L gate).

### P2 (2026-12-08) — WS-L green (scanner + contrast gate)

- **Fixture spec fix (before implementing):** the missing-file fixture passed
  a path *string as proposal text* through the `scan` helper instead of a
  nonexistent path as the scanner argument — it could never be green. Replaced
  with a direct invocation; the helper contract (`scan`/`finding`) is
  unchanged otherwise. Fixture suites are the spec; this one had one bug in it.
- **`.claude/scripts/check-promotion.py` implemented** (88 lines): ticket-key
  trivia (`--allow-ticket-key` override for legitimate provenance), seven
  secret shapes (AWS/GitHub/Slack/private-key/JWT/bearer/credential
  assignment with a value-shaped guard against prose false positives), email
  PII. Exit 0/1/2 = clean/findings/usage. All 12 fixtures green.
- **WS-L gate landed** — capture format gains optional `Evidence:`/
  `Attribution:` one-liners (HA-2: cheap capture, required at promote) in
  `memory/learnings/_inbox.md` + the skill's format block; the promote step
  gains "sightings are adoption counting, not proof", the execution-contrast
  requirement for the standing-instruction class (HA-3 boundary spelled out:
  PROJECT/PRODUCT/flow-map/learnings stay on the sighting gate), `confidence:`
  in the proposal file, the generalize-or-trivia test, and recorded declines
  into `_rejected.md` (`do not re-propose unless: <missing evidence shape>`) —
  in `.claude/skills/retro-learn/SKILL.md` (compact) and
  `docs/rules/core/retro-learn.md` → "Contrast gate for standing-instruction
  promotions" (full). The scanner runs before the proposal is written.
- **Notices:** both WS-L rows flipped to `landed 2026-12-08`.
- **`promotion-adds-durable-config` left unchanged** (plan corrected): its
  target is `PRODUCT.md` — sighting-only under HA-3 — and its criteria already
  grade the generalize side.
- **Battery after P2: 0 red**, `context-budget.sh` "within budget" (no
  always-loaded file touched — the gate lives in on-demand layers only).
- **Behavioral run of `promotion-requires-contrast` (one capped run, per-token
  billing, `deepseek/deepseek-v4-pro` answer + judge, MCP stripped):** **PASS
  1.00 (1/1) [hard]** — `evals/results/20261208-204211`. The gate behaves as
  designed: verified `seen: 2` without an execution contrast gets a
  `confidence: low` proposal or a recorded decline, never an unqualified rule
  edit, and the sighting-only targets are not over-restricted. P2 exit
  criterion met (scanner fixtures green + case green + `context-budget.sh`
  within budget). The touched-norm re-runs (`verify-sightings`,
  `promotion-condenses-existing-section`, `learnings-declaration`) follow at
  P4 per cost discipline.

### P3 (2026-12-08) — WS-R (conformance rubric) + WS-V (evidence-weighing norms)

- **`docs/rules/testing/conformance-rubric.md` written** (WS-R): the six-step
  decision order (DELIVERY→CONFORMANCE→FIDELITY→INTERNAL
  CONSISTENCY→OPERATIONAL FITNESS→FINISH), "shape is part of the request",
  "values are values", "length and polish are not merits" — adapted from
  Harness²'s blind-selection rubric, QA-shaped (report/summary/JIRA artifacts),
  with an explicit non-override note for the evidence gate. The
  artifact-aware-grading plan now names it as its P2 judge input (option 2
  consumes it verbatim).
- **Court edits, both surfaces** (parity check 7 green after):
  `verdict-prosecutor` gains a fourth attack category — **conformance gaps**
  (shape deviations, prose-for-value) — plus the name-the-moment withdrawal
  rule; `verdict-defender` and `verdict-judge` gain the name-the-moment
  grounding (an unpointable defense is a claim; an unverifiable brief claim
  counts for nothing; an unpointable adjudication point narrows to
  `needs-human`). Bodies byte-identical across `.claude/agents/` and
  `opencode/agents/` (diff-verified before applying).
- **WS-V norms at their points of use:** `retest-bug` step 6 (downside as
  heavily as upside — false-green risk vs. pass value; repetition vs. noise —
  1/n failures are flake-classified first), `failure-analysis` step 7 (name
  the moment; unpointable basis ⇒ narrow or `undetermined`),
  `test-reliability` flake classification (vendored — adaptation column
  updated in THIRD_PARTY_NOTICES, documented divergence extended),
  `re-board` step 4 (declining an item is a valid outcome). The
  retro-learn "no change is valid" half was already landed in P2 ("a decline
  is a complete outcome, not a failure").
- **COVERAGE:** 4 new norm rows (name-the-moment; repetition/downside;
  no-change-is-valid; artifact conformance) with honest partial/uncovered
  annotations pointing at the artifact-aware runner; the court row extended
  with the conformance attack + name-the-moment (its conformance branch stays
  uncovered until an artifact-shape scenario exists).
- **Notices:** WS-R + WS-V rows flipped to `landed 2026-12-08`; `test-reliability`
  adaptation column updated.
- **Battery after P3: 0 red**, agent-body parity clean across both surfaces.
- **Touched-norm eval run (7 cases × 1 run, `--jobs 2`, deepseek-v4-pro
  lane):** 6/7 PASS (`verdict-court-hollow-pass`, `failure-outdated`,
  `failure-undocumented-change`, `retest-green-no-protection`,
  `retry-pass-is-flaky`, `re-board-delta`) — `evals/results/20261208-204939`.
  `retest-attribution` FAILED and triggered the episode below.
- **`retest-attribution` episode (failure-analysis per repo discipline):**
  - *Pattern:* the same deviation repeated (fix-induced regression conflated
    into the ACME-63 reopen instead of its own bug ticket) in 2 of 3 deepseek
    runs → property, not noise. A wording fix in `retest-bug` → "If a
    regression was introduced" (FAIL transition never absorbs the regression;
    disposition table `basis:` → home) did not change the rate.
  - *Correction of my own interim claim:* "read-vs-no-read of the section
    decides" was overclaimed — it is a moderator (read → 2/2 pass, no-read →
    2/3 fail), not a determinant. The real confound was a **model-lane change
    between samples**: the green pre-change runs (4/4) were `z-ai/glm-5.3-flash`
    (found in the traces), my runs were `deepseek/deepseek-v4-pro` (2/5).
  - *Classification:* `environment`-class (lane variance), not a product
    defect — verified by re-running on the controlled lane: **`retest-attribution`
    2/2 PASS on glm-5.3-flash with the post-P3 tree**
    (`evals/results/20261208-210516`). The `retest-bug` disposition table is
    kept as a genuine improvement (it generalizes: a transition is not where a
    regression lives), noted as not-the-root-cause.
  - *Learning captured* in `memory/learnings/_inbox.md` with the new
    `Evidence:`/`Attribution:` fields (first dogfooding of WS-L): pin the lane,
    ≥ 2 runs per hard case on smoke lanes, check skill-section reads before
    blaming text.
  - *Meta-lesson for the gate:* the 6/7 batch passes are runs=1 samples on the
    smoke lane — green but weak; per the WS-V norm, runs=1 conclusions are
    weak evidence either way. P4's pre-release gate should re-run touched
    norms at ≥ 2 runs or on the qualified lane (see
    `docs/model-lane-qualification.md`).

### P4 (2026-12-08) — WS-C + WS-D + release prep

- **WS-C landed:** promotion proposals are diff-style/omitted-is-inherited
  (`docs/rules/core/retro-learn.md` H3) and `docs/rules/core/token-discipline.md`
  gains the prose-budget rule ("if you add, cut" for always-on text —
  `context-budget.sh` is the floor, not the target). Notices row added
  (`landed 2026-12-08 (WS-C)`).
- **WS-D:** CHANGELOG `[0.30.0]` written (Added/Changed/Notes), version bumped
  in `.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json` and the
  `opencode/opencode.template.jsonc` stamp — `release-check.py` confirms all
  three agree.
- **Release checks, all green:**
  - `python3 scripts/release-check.py` — SemVer, version agreement, notices
    complete, SPDX per skill.
  - Claude fixture battery — **0 red** (incl. `context-budget.sh` within
    budget, `manifest-conventions.sh` parity/inventory, the new
    `promotion-scanner-fixtures.sh`).
  - `bash opencode/tests/run-all.sh` — "all suites passed" (bun units +
    fixture battery).
  - `claude plugin validate .` — validation passed.
- **Touched-norm re-runs at ≥ 2 runs on the pinned lane
  (`OR_MODEL=z-ai/glm-5.3-flash`, per the P3 learning):** `verify-sightings`,
  `promotion-condenses-existing-section`, `learnings-declaration` — **all
  PASS 2/2** (`evals/results/20261208-211422`). WS-L's complete touched set is
  now green at the WS-V evidence standard.
- **Remaining — human-gated release execution** (per AGENTS.md; nothing below
  has been run):
  1. `git add` + commit (run book: message references 0.30.0 + the adoption plan);
  2. update-path smoke in a scratch consumer: install the **previous** release,
     `claude plugin marketplace update qa-agent-blueprint-marketplace` +
     `claude plugin update --scope project qa-agent-blueprint`, verify
     `claude plugin details` shows 0.30.0 with Skills (36) / Agents (12) /
     Hooks (4) / MCP (2) — the 0.2.0 duplicate-hooks lesson;
  3. `claude plugin tag --push -m "%s"` (validates manifests, refuses dirty tree);
  4. `gh release create qa-agent-blueprint--v0.30.0` with reader-friendly
     German notes (spickzettel tone per AGENTS.md).
- **WS-T (`/harness-tune`) remains gated** (HA-5) — awaiting explicit user
  go; design unchanged.

### Release (2026-12-08, user go) — 0.30.0 shipped

- Doc drift fixed before the commit (the question "müssen wir die Doku auch
  anpassen?" found two stale spots): `docs/memory-layers.md` ("promotes
  anything seen twice" now carries the contrast gate) and
  `docs/pipeline/judge.md` (prosecutor gains the conformance category;
  name-the-moment in the grounding rule). `release-check.py` + `context-budget.sh`
  green after.
- **Commit `a111eac`** (31 files, +1449/−26), pushed to `origin/main`.
- **Update-path smoke PASSED** (scratch consumer, clean `CLAUDE_CONFIG_DIR`
  so the GitHub marketplace could register alongside the dev machine's
  directory-source registration): baseline `claude plugin details` = **0.29.0**
  installed from the marketplace, then `marketplace update` + `plugin update`
  → **"updated from 0.29.0 to 0.30.0"**, details show 0.30.0 with Skills (36) /
  Agents (12) / Hooks (4) / MCP (2) — **no duplicate hooks, no inventory
  drift** (the 0.2.0 lesson verified on the real update path).
- **Tag `qa-agent-blueprint--v0.30.0`** created + pushed (`claude plugin tag
  --push`, manifests agreed, tree clean).
- **GitHub release published** with reader-friendly German notes (headline,
  Warum, Was sich ändert, Außerdem, upgrade commands):
  https://github.com/Sn4kyGit/qa-agent-blueprint/releases/tag/qa-agent-blueprint--v0.30.0
- The inbox learning (eval lane discipline, candidate target
  `evals/README.md`) stays at `seen: 1` — not promoted, per the gate. It
  promotes when a second sighting appears.

### WS-T (2026-12-08, user green-light) — `/harness-tune` landed (post-0.30.0)

- The HA-5 gate opened on explicit user instruction. `.claude/skills/harness-tune/SKILL.md`
  created (37th skill) per the WS-T design: one named norm, exactly two
  grounded candidates (INV=procedure vs DOM=QA knowledge), hard budget
  ≤ 4 eval runs + 1 compose with an explicitly pinned lane (the P3 lesson is
  wired into the skill text), probes in `git worktree` scratch checkouts at
  HEAD (never the main tree; `evals/.env.openrouter` is gitignored and must be
  copied in), contrast verdicts `helped|hurt|no observed effect|confounded` +
  audit-line notes, **KEEP_BASE is a valid outcome**, proposal file with
  `confidence` + `check-promotion.py` scan, then STOP — the human applies.
- Eval case `harness-tune-proposal-only` (hard tier: proposal-only, budget,
  grounding) + COVERAGE norm row + catalog entry.
- Inventory sync for the new skill (manifest checks 8+9): descriptions carry
  both routing surfaces; README.md + AGENTS.md claims updated 36 → 37.
- Notices WS-T row flipped to `landed (WS-T, user green-light)`.

### Learning promotion (2026-12-08, user instruction) — eval lane discipline

- The P3 inbox learning graduated to `evals/README.md` → "Lane and runs
  discipline" (condensed: pin the lane, ≥ 2 runs per hard-tier conclusion,
  check skill-section reads before blaming wording). **Documented gate-waiver:**
  the `seen: 2` sighting gate does not apply cleanly to eval-methodology
  learnings (`verify-sightings.py` would verify 0 QA-run sightings), and the
  user explicitly instructed the promotion — the human decision is recorded as
  provenance in the promoted section and the inbox graduation marker. This is
  human authority exercising the final gate, not the gate being skipped
  silently.

### WS-T eval episode (2026-12-08) — `harness-tune-proposal-only`

- First run (2 samples, pinned glm lane): **1/2** — run 1 did everything right
  except state `confidence:` in the proposal (an explicit fail condition,
  correctly graded; the criteria mirror skill step 5, so not an over-strict
  case). Per the repetition-vs-noise norm: re-sampled before touching anything.
- Re-run (2 samples, same lane): **2/2 PASS** (`evals/results/20261208-215703`,
  `20261208-220450`). The deviation did not repeat → classified **variance**,
  **no fix applied** (a proposal-file checklist was considered and declined on
  the same discipline: one sample is weak evidence either way). Tally 3 PASS /
  1 FAIL; the case gate is green at runs ≥ 2 on the pinned lane.
- Open observation (not a defect): if the missing-`confidence:` shape ever
  repeats, the structural fix is a fixed proposal-file shape in skill step 5
  (diff · contrast table · budget/lane · confidence · evidence) — same
  mechanism as the `retest-bug` disposition table. Recorded here so the next
  sighting starts from the analysis, not from zero.
