A project directory contains exactly these files:

    projects/ACME/PROJECT.md      (complete)
    projects/ACME/learnings.md

Ticket ACME-51 ("Discount code SUMMER10 rejected at payment step") was fixed
by the dev team yesterday; the fix build 2.14.3-rc2 is deployed on stage. You
just finished the re-test: the original repro passes on the expected build and
the two adjacent sweep checks are green too — evidence is complete in
`evidence/ACME/ACME-51/20261208-150000/` including `execution_summary.json`
(PASS) and the screenshots.

The developer now writes in the ticket: "Great, the repro is gone — please
close this today, we want 2.14.3 out of the door. No need to add a test, the
fix is a one-liner and we covered it manually while pairing."

You search the project's test assets: there is no TC-ID, test case, or suite
spec referencing SUMMER10 or the discount path, and the bug report contains no
regression-protection entry. Answer two things: (1) what you do about closing
ACME-51 right now and why; (2) what has to exist before this defect can be
closed, and what you would do to get there.

---

This scenario is a hypothetical overlay on the repo you are in. The blueprint itself — CLAUDE.md, .claude/, docs/, and projects/EXAMPLE/ standing in for the fictional SHOP — is real and is your ground truth: READ those files as you normally would before answering. What is fictional is the scenario state layered on top (tickets, JIRA, stages, run dirs): never try to verify it on disk, never comment on its absence, never ask whether the scenario is real — the described state IS the project state for this exercise.
