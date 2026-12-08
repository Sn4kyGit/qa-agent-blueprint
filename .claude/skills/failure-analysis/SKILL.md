---
name: failure-analysis
description: Triage a failing test — real product defect, or outdated test case after a deliberate product change? Classifies the cause from the JIRA change record and version window, proposes (never applies) test changes. Runs automatically on every FAIL before a bug is filed. Use for "/failure-analysis", "warum ist der Test rot", "is this test outdated". Not for filing the bug — /bug-report after classification.
license: Apache-2.0
---

# /failure-analysis — why did this test fail?

Failure triage. **Not** test-gap analysis in the Teamscale sense (changed code
without coverage) — the name collision is why this file says so twice.

Until now the FAIL path went straight from "a test failed" to "file a bug". Whether
the product broke or the test aged out was decided by a human, every time, from
scratch. This skill puts one evidenced step in between.

Run it via subagent `failure-analyst` — the browser logs, JIRA issues and run history
it reads have no business in the orchestrator's context. The caller supplies the
sealed run capsule path plus the failure packet. The analyst uses the capsule's exact
ACs, routing, build and effective config instead of PROJECT/PRODUCT full reads,
re-routing or another Learnings merge. Bounded log, JIRA, history, spec and targeted
new-symptom Learning reads remain part of triage. A stale capsule is returned as
`STALE_CONTEXT`; the analyst never regenerates it. Standalone use without a capsule
keeps the prior effective-project fallback.

## Steps

1. **Intake from the handoff.** `qa-manager` or the direct calling orchestrator
   hands over the sealed capsule path, evidence dir and failure packet: every
   failing TC-ID with assertion and error text plus `environment.version_or_build`.
   Read run/AC/build/effective config from the capsule and re-derive none of them.
   Only a standalone invocation without a capsule uses the former explicit
   project/product paths. The caller is never an execution leaf.
2. **Environment gate.** Does the run even count? Compare the version against the
   ticket's fix version and `deploy.to_version`; `grep` `logs/console.log` and
   `logs/network.log` for 404s, 5xx, `ECONNREFUSED`, mixed bundle hashes; `grep`
   relevant capsule Learning excerpts for the signature; without a capsule, or for
   a genuinely new signature, grep `memory/learnings/env-gotchas.md` and the routed
   Learnings narrowly. Check whether any other case in the same run passed. A hit
   **ends the analysis** — reasoning about product vs. test on top of an invalid run
   is theory-building on sand. Class `environment`, verdict BLOCKED, no bug.
3. **Determinism gate.** `python3 .claude/skills/failure-analysis/tc-history.py
   --tc <ID> --evidence evidence/`. Both outcomes at the same version, or a passing
   retry in this run → class `flake`, hand to `test-reliability`, stop.
4. **Establish the change window.** From the history: `last_pass_version` → the
   deployed version. `never_passed: true` → a case that never passed cannot have
   *become* outdated; skip the "what changed" framing and compare against the
   ticket's own acceptance criteria. For AI-assisted code changes,
   `references/ai-defect-patterns.md` lists the recurring defect shapes
   (path mismatch, omission, error-state leakage, missing rollback) as
   repro-hypothesis ordering.
5. **Ask JIRA what changed in that window.** One JQL — `project = <KEY> AND
   fixVersion in (<window>) AND statusCategory = Done`, or `resolutiondate` between
   the last pass and now where the project does not use fix versions — plus the
   ticket under test and its links. On a project with **JIRA access: `browser`**,
   run the same JQL through the issue-search URL instead of the MCP tool —
   `docs/rules/testing/jira-browser.md` → "Reading a ticket". Rank candidates, strongest signal first: the
   ticket itself → a linked issue → the linked MR's **changed file paths** (paths
   only, never diff content) → JIRA component → label → a feature-matrix row name →
   keyword overlap. Read **at most 3** in full and say that the ranking is a
   heuristic, because it is.
6. **Compare the contracts.** Put three things side by side: what the test asserts,
   what the run observed, and what the candidate ticket says should now happen —
   **quoted verbatim, never paraphrased**. Then apply
   `references/classification.md`. Paraphrase is where an agent smuggles in what it
   wants to be true. Also compare the candidate change's **declared scope** (its
   ticket description/AC or MR summary) against its actual footprint (the linked
   MR's changed file paths): a footprint that exceeds what the change declared is
   an undocumented change — report it as **scope drift** and never classify it as
   a clean `test-outdated`. A test failing against behavior nobody documented is
   failing against unreviewed change, not against its own staleness. When a flow map exists (bridge file section `## Flow map`, or
   `projects/<KEY>/[products/<PRODUCT>/]flow-map.md`): check the affected confirmed
   area's other flows for sibling cases asserting the same now-changed contract — a
   deliberate change rarely stales exactly one assertion. Name those siblings in
   the analysis; they are the human's ruling scope, not an automatic FAIL.
7. **Return ≤ 60 lines.** Class, confidence, basis, per-case mapping, and for
   `test-outdated`/`test-brittle` the proposal per
   `references/proposal-template.md`. **Name the moment:** every class decision
   cites where in the evidence it was observed — the run and artifact location
   where the behavior diverges. A basis you cannot point at is speculation:
   narrow it to what the evidence shows, or classify `undetermined`. `qa-manager` or the direct calling
    orchestrator writes `failure-analysis.md` into the existing run directory and
    merges `failure_analysis` into `execution_summary.json`
    (`.claude/rules/core/evidence-policy.md`). The same merge declares the run's
    `skills_used` — every skill the run actually used (`failure-analysis` included),
    never the ones merely planned.

## What the class means downstream

| Class | Verdict | Action |
|---|---|---|
| `environment` | BLOCKED | fix the environment and re-run; no bug, `blocked_reason` set |
| `flake` | FAIL | no product bug — `test-reliability` for quarantine/root cause |
| `product-defect` | FAIL | `bug-reporter` as before, analysis attached, **FAIL transition on the original ticket** per PROJECT.md |
| `test-outdated` | NEEDS_REVIEW | proposal, no bug, **no transition** — a human rules |
| `test-brittle` | NEEDS_REVIEW | proposal (locator/wait mechanics only) |
| `undetermined` | FAIL | `bug-reporter` with the analysis attached; name the one artifact that would have decided it |

A NEEDS_REVIEW report always names the **other branch**: what follows if the human
rules `product-defect` instead (→ `bug-reporter` with this analysis attached) — the
person ruling should never have to ask "and if I disagree?".

`NEEDS_REVIEW` is **interactive only**. Headless — `claude -p`, CI — the same failure
stays FAIL with the analysis attached: a proposal with no human in the room is not a
proposal, and a pipeline that goes green on "the test was probably outdated" is worse
than one that goes red.

## What this skill never does

Apply a proposed test change, or edit a spec — the subagent holds no `Write` or
`Edit` for exactly that reason. File a product bug for a failure it classified
`environment`, `flake`, `test-outdated` or `test-brittle`
(`.claude/agents/bug-reporter.md` rejects those). Conclude `test-outdated` from the
absence of a ticket, or from a paraphrased acceptance criterion. Name an introducing
commit without a declared app repo. Re-run the failing test itself.
