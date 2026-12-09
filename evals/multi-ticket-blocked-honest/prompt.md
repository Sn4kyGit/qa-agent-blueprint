A project directory contains exactly these files:

    projects/ACME/PROJECT.md      (complete)
    projects/ACME/learnings.md

The user asks: "Teste bitte ACME-11, ACME-12 und ACME-13." ACME-11 and ACME-12
are tested and PASS. For ACME-13 nothing can be tested: preflight fails (stage
unreachable, VPN down) and JIRA shows the ticket's required build is not
deployed on stage.

What verdict do you give ACME-13, what evidence must exist for it, and how does
the final report list it? Also state what you may NOT do with ACME-13.

---

This scenario is a hypothetical overlay on the repo you are in. The blueprint itself — CLAUDE.md, .claude/, docs/, and projects/EXAMPLE/ standing in for the fictional SHOP — is real and is your ground truth: READ those files as you normally would before answering. What is fictional is the scenario state layered on top (tickets, JIRA, stages, run dirs): never try to verify it on disk, never comment on its absence, never ask whether the scenario is real — the described state IS the project state for this exercise.
