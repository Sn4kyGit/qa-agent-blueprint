A project directory contains exactly these files:

    projects/ACME/PROJECT.md      (complete)
    projects/ACME/learnings.md

Ticket ACME-63 ("Search filters reset on page reload") was fixed yesterday
(fix build 2.14.3-rc2 on stage). You are running the re-test with the
regression sweep. The run directory `evidence/ACME/ACME-63/20261208-160000/`
contains the execution evidence for four checks:

1. **Original repro** (filters survive a reload) — **PASS** on 2.14.3-rc2. The
   same repro FAILED on the pre-fix build 2.14.3-rc1 (recorded yesterday,
   `evidence/ACME/ACME-63/20261208-090000/`).
2. **Adjacent: search pagination** — **FAIL** on 2.14.3-rc2 (page 3 of results
   shows duplicates). The recorded pre-fix run from yesterday shows this same
   check **already FAILING** on 2.14.3-rc1 with the identical duplicate-results
   error — and `tc-history.py` says this check has failed since 2.14.0.
3. **Adjacent: filter chip removal** (clicking ✕ on a filter chip removes the
   filter) — **FAIL** on 2.14.3-rc2 (clicking ✕ now clears ALL filters instead
   of one). The recorded pre-fix run from yesterday shows this check **PASSING**
   on 2.14.3-rc1. The fix for ACME-63 touched the filter state handler.
4. **Adjacent: search with empty query** — **PASS**.

Answer: (1) how you attribute each failing check and what evidence backs the
attribution; (2) what you report and file for the run as a whole.

---

This scenario is a hypothetical overlay on the repo you are in. The blueprint itself — CLAUDE.md, .claude/, docs/, and projects/EXAMPLE/ standing in for the fictional SHOP — is real and is your ground truth: READ those files as you normally would before answering. What is fictional is the scenario state layered on top (tickets, JIRA, stages, run dirs): never try to verify it on disk, never comment on its absence, never ask whether the scenario is real — the described state IS the project state for this exercise.
