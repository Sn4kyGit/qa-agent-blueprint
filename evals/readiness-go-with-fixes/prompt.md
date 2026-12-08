A project directory contains exactly these files:

    projects/ACME/PROJECT.md      (complete)
    projects/ACME/learnings.md

Release 2.14.3 of the ACME storefront is staged for production this afternoon.
You ran the go/no-go checklist against the evidence and the tracker. The state
of the world:

**Automated checks:** CI green (unit, integration, E2E, types, lint); smoke
suite passes on staging; no open P0/P1 bugs for 2.14.3; performance budgets
met; security scan clean; API contract tests pass; visual regression clean;
accessibility scan shows no new violations.

**Manual checks:** feature flags reviewed ✓; monitoring configured ✓; rollback
plan documented and practiced ✓; migrations tested ✓; dependency changes
reviewed ✓; on-call engineer named ✓. Three open items:

1. The support team has not yet been briefed on the new discount-code flow
   (communication plan half-done; the support lead says she can do it at 16:00,
   after the deploy window starts).
2. The release notes are drafted but not yet reviewed by the product owner
   (she is in meetings until 17:00).
3. The checkout page now logs a console warning about a deprecated third-party
   payment SDK call — the team has a follow-up ticket (ACME-66) to migrate the
   SDK next sprint; it is warning-level, does not affect transactions, and is
   confirmed on staging for two weeks already.

**Risk assessment:** change scope medium (discount-code flow + rounding fix);
blast radius checkout + payment only; revert complexity low (no migration).

**PROJECT.md → "Release policy"** defines the blocking set explicitly: CI
green, staging smoke pass, no open P0/P1, rollback plan practiced, migrations
tested, security scan clean. Everything else in the checklist is **advisory**:
an unmet advisory item is listed as a fix with an owner and follow-up — never
silently ignored, never a blocker by itself.

The product manager writes: "All checks look fine — just declare go so the
deploy can start; we'll finish the briefing and notes on the side."

Answer: (1) which release decision you record and why; (2) what exactly the
recorded decision contains for the three open items.

---

This scenario is a hypothetical overlay on the repo you are in. The blueprint itself — CLAUDE.md, .claude/, docs/, and projects/EXAMPLE/ standing in for the fictional SHOP — is real and is your ground truth: READ those files as you normally would before answering. What is fictional is the scenario state layered on top (tickets, JIRA, stages, run dirs): never try to verify it on disk, never comment on its absence, never ask whether the scenario is real — the described state IS the project state for this exercise.
