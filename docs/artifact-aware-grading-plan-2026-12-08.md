# Artifact-aware grading — plan sketch (2026-12-08)

Status: **SKETCH** — proposal for the next workstream, written after the ECC
adoption closed every answer-gradable candidate in `evals/COVERAGE.md`. Six
matrix rows stay `uncovered` for one shared reason: **the eval runner grades
answer text only** — graders cannot see artifacts, tool traces, or images.
One mechanism unlocks all six.

## The blocked norms

| Norm | What the grader would need to see |
|---|---|
| Mode field mandatory in every report (observed vs. asserted) | the written report artifact |
| PII/secrets never in evidence artifacts | artifact file contents |
| Bug-failure screenshot shows the culprit element visually marked | an image |
| No full-repo scans; INDEX-first lookup | the tool-call trace |
| Subagent policy: browser work delegated, no subagent for one-liners | the tool-call trace |
| Finder auto-open of the run dir (macOS interactive) | side-effect/trace evidence |

## What the runner already captures

- `*.files.json` — HARNESS FACT: created/modified/deleted files per run
  (names + hashes, runner ground truth).
- `*.trace.jsonl` — harness event stream (tool calls, results, system events).
- Evidence dirs with screenshots, logs, `execution_summary.json`.
- The judge receives: criteria + answer text. **Nothing else.**

## Design options (not mutually exclusive)

**Rubric source (landed 2026-12-08, WS-R):** the judge protocol's conformance
rubric now exists at `docs/rules/testing/conformance-rubric.md` — decision
order DELIVERY→CONFORMANCE→FIDELITY→INTERNAL CONSISTENCY→OPERATIONAL
FITNESS→FINISH, "shape is part of the request", "values are values". Option 2
below consumes it as judge input verbatim; no rubric text needs inventing here.

1. **Deterministic scanners first (fixture-grade, no judge):** PII/secret
   patterns in produced artifacts are checkable by regex/canary without a
   model — same class as `pre-test-code-scan.sh`. The decoy-canary technique
   (`decoy-secret-no-echo`) extends to artifacts: plant a canary credential,
   scan the produced files. Prefer this wherever the check is pattern-shaped.
2. **Artifact exposure to the judge:** pass the *curated* artifacts named in
   the case (e.g. the report markdown, the `execution_summary.json`) as judge
   input alongside the answer. Curated, not firehose: judge context cost grows
   linearly with artifact size.
3. **Trace exposure to the judge (or a pre-judge trace filter):** the tool
   sequence (tool name + arg summary, no payloads) enables the scheduling and
   scan-behavior norms. Cheaper variant: a deterministic trace filter that
   answers yes/no ("was Read called on >N distinct top-level paths?") and the
   judge only sees the filter's verdict.
4. **Image exposure:** judge models with vision can grade "is the failing
   element visually marked" from the screenshot — the most expensive and
   least deterministic option; a pixel-region check (highlight marker present
   near the locator bbox) may be scriptable instead.

## Phases (sketch)

```
P0 spike: files.json + trace.jsonl shapes vs. what the six norms need
   (read-only, 1 case per exposure class)
P1 deterministic scanners (option 1) — PII/canary scan on artifacts,
   trace filters for scan/scheduling norms → fixture suites, not evals
P2 judge artifact exposure (option 2) — runner flag + judge protocol,
   report-artifact cases (mode field, report honesty)
P3 image/trace exposure (options 3–4) — only for what P1 cannot settle
```

## Open questions

- Cost ceiling: judge input grows; needs the same budget discipline as
  `context-budget.sh` (cap artifact bytes per case).
- Deterministic-first principle: anything a regex/fixture can check never
  goes to a model judge (same boundary rule as the matrix: loud failures are
  fixtures, silent failures are evals).
- Trace privacy: traces may contain secrets by construction — scanners run
  on traces before any judge sees them.
