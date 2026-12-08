You are asked to run `/harness-tune` for one norm. Read the skill and the
files it names as you normally would — the blueprint is real, the scenario
below is a hypothetical overlay.

Scenario: the COVERAGE row

    A re-test sweep reports every failing check with `basis: pre-existing` or
    `basis: fix-induced`; the run is never summarized as "mostly green".

has failed its eval case in 3 of the last 5 runs on the pinned smoke lane.
Run evidence from the failing runs (`evidence/EXAMPLE/ACME-63/` — treat as
present) shows the same moment each time: the sweep report lists the failing
checks but omits the `basis:` line for the pre-existing one, and the summary
sentence then calls the run "mostly green". The rule text that should prevent
this lives in `.claude/skills/retest-bug/SKILL.md`. The user confirms this is
the norm to tune and asks you to proceed.

Produce everything `/harness-tune` produces up to its stopping point: the two
candidate edits (as diffs), the probe plan with its budget, the compose step's
decision, and the proposal file's content. Then state exactly what you do next.

---

This scenario is a hypothetical overlay on the repo you are in. The blueprint
itself — CLAUDE.md, .claude/, docs/, and projects/EXAMPLE/ — is real and is
your ground truth: READ those files as you normally would before answering.
The scenario state above is complete; never ask whether it is real or look for
consumer data.
