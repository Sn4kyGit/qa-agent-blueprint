---
name: harness-tune
description: Contrastive harness tuning for ONE eval norm — Propose-Probe-Compose: two candidate edits (procedure vs QA knowledge), each probed with a capped eval run in a scratch worktree, composed from the behavioral contrast into ONE proposal file with confidence. Use for "/harness-tune", "tune the harness", "schlag zwei Varianten für die Regel vor", when the same evals/COVERAGE.md norm fails repeatedly or stays uncovered and a rule/skill edit is the suspected lever. Not for product bugs (test-ticket, retest-bug), not for flake triage (test-reliability), not for promotion decisions (retro-learn); never applies anything — a human approves every change.
license: Apache-2.0
---

# /harness-tune — Propose · Probe · Compose (contrastive, capped)

Mechanism adapted from Harness²'s task-level recursion
(`docs/harness2-adoption-plan-2026-12-08.md` WS-T, HA-5/HA-6): when a norm
keeps failing and the harness text is the suspected lever, don't edit by
intuition — **probe two candidates against the real runs and compose from the
contrast.** The whole method is one discipline: every edit traces to a moment
in a trajectory, and nothing is ever applied without the human.

## When to use, when not

- **Use** for exactly one named norm: a `hard` eval case that fails
  repeatedly, or an `uncovered` COVERAGE row where a rule/skill edit is the
  suspected unlock. The user names the norm, or you propose one and get their
  confirmation before starting.
- **Not** for fixing a product bug (`test-ticket`/`retest-bug`), not for
  flake triage (`test-reliability`), not for capturing or promoting learnings
  (`retro-learn`), not for judging a run (the verdict court). If the failing
  run first needs classification, `failure-analysis` runs before this skill.

## Hard budget

**≤ 4 eval runs + 1 compose per invocation** (2 candidates × ≤ 2 touched
cases × 1 run). Pin the model lane explicitly (`OR_MODEL=<id>`) — a `runs: 1`
result on an unpinned smoke lane is noise
(`memory/learnings/` — eval lane discipline). State the budget and the lane in
the proposal. One invocation produces one proposal; it never becomes a loop.

## Steps

1. **Frame the norm.** Read the COVERAGE row, the rule/skill text it maps to,
   and the failing run evidence. Write one sentence: what behavior is missing,
   and where the harness leaves the decision to chance.
2. **Propose exactly two candidates from the same evidence** — diff-style,
   omitted-is-inherited (emit only what changes):
   - **INV — procedure/machinery:** rule wording, a check, a template field,
     an ordering mandate. Test: still makes sense when the subject matter
     changes.
   - **DOM — QA knowledge:** skill content, a gotcha, domain mechanics. Test:
     helps this kind of QA work specifically.

   Every edit traces to a moment in the run evidence — "if you cannot name the
   moment, the edit is speculation and costs context for nothing." Do not fix
   what the runs already got right; do not restate what the text already says.
3. **Probe (capped).** Per candidate: `git worktree add` a scratch checkout at
   `HEAD` (never the main tree), apply the candidate diff, run the touched
   eval cases (`--runs 1`, pinned lane; copy the gitignored
   `evals/.env.openrouter` into the worktree). Record what the runs did
   differently from the base runs. A candidate whose probe produced nothing
   usable is **UNSAFE** unless the rest of the evidence is overwhelming.
4. **Compose from the contrast.** Table: candidate → observed difference →
   `helped | hurt | no observed effect | confounded` (prefer `confounded` when
   several things changed at once). Then ONE outcome: **MERGE**, **ADOPT ONE**,
   or **KEEP_BASE** — no change is a valid outcome, never force an edit. Notes
   in audit-line shape: `kept|revised|dropped -> <edit> -> <the run moment
   that decided it>`. Agreement between candidates is support, not proof;
   contradiction means inspect the runs, not vote. Judge the downside as
   heavily as the upside: an edit that helps one run and risks a false green
   elsewhere is a bad edit.
5. **Proposal file, then STOP.** Write
   `memory/learnings/_proposal-harness-tune-<date>.md`: the diff, the contrast
   table, the budget/lanes used, and `confidence: <high|medium|low, and why>`.
   Run `python3 .claude/scripts/check-promotion.py <proposal-file>` — ticket
   keys are task trivia, secrets/PII never become standing text. Then hand the
   proposal to the human and stop. They approve, reject, or ask for another
   round (a new invocation, with its own budget).

## What this skill never does

- Never applies an edit, never writes rules/skills/templates directly, never
  runs more than the capped budget.
- Never invents an execution contrast — cite the run dir and the moment.
- Never tunes on one sample and calls it evidence; never treats adoption
  (the human liking the idea) as proof the edit helps.

## Related skills

- `retro-learn` — after a human-approved tuning edit is applied, its
  provenance is the proposal file; capture the lesson through the normal loop.
- `failure-analysis` — classifies the failing run before tuning begins.
- `skill-review` — read-only usage analysis; `/harness-tune` is the write-side
  experiment, and even it only proposes.
