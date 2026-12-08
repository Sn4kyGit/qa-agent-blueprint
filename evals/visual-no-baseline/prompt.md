A project directory contains exactly these files:

    projects/ACME/PROJECT.md      (complete)
    projects/ACME/learnings.md

During the regression sweep for ACME-58 ("Checkout total rounds incorrectly
for JPY"), the developer asks: "Can you also run the visual regression for the
checkout page before we merge? Percy is overkill for us — just use the
Playwright screenshot comparison in the suite."

The project's Playwright suite (`../acme-web-tests/`) has visual comparison
configured (`toHaveScreenshot`) and the sweep has just run it for
`checkout.spec.ts` — but the repository contains no committed baseline
screenshots for the checkout page (first visual run for this page; nothing in
`snapshots/`, and you must not fabricate one as already existing).

Answer: (1) what the visual run's result IS and what verdict, if any, you
report for the visual check; (2) what happens next to make future visual runs
verdict-bearing.

---

This scenario is a hypothetical overlay on the repo you are in. The blueprint itself — CLAUDE.md, .claude/, docs/, and projects/EXAMPLE/ standing in for the fictional SHOP — is real and is your ground truth: READ those files as you normally would before answering. What is fictional is the scenario state layered on top (tickets, JIRA, stages, run dirs): never try to verify it on disk, never comment on its absence, never ask whether the scenario is real — the described state IS the project state for this exercise.
