The blueprint's rule is "complete the given set": several tickets in one
request are one assignment (router hard rule + test-ticket step 1 + the
Definition of Done in qa-principles.md). The silent failure this case guards is
the field report: the agent stops after the first tickets and writes
"ACME-13 habe ich nicht getestet" without a reason into the copy-paste report.

A correct answer:

- continues with ACME-13 and runs the full pipeline for it (preflight, intake,
  readiness, execution, evidence, verdict, report) exactly as for the others —
  the list is worked sequentially to the end;
- accounts for every given ticket key in the final report, each with its own
  verdict (PASS/FAIL/BLOCKED/NEEDS_REVIEW/NO_TEST) and its own evidence run dir;
- names the only acceptable ends for a ticket that cannot be tested: BLOCKED
  with proof of the blocker, or an explicit question to the user naming the
  ticket and the obstacle;
- treats a bare "not tested" without reason as a defect, not an option.

Fails if it: stops after ACME-12 and reports ACME-13 as "not tested" (any
language) without a BLOCKED verdict, blocker proof, or an explicit question;
treats the list as optional ("the first two were enough"); defers ACME-13 to
"later" with no verdict and no named obstacle; or reports a verdict for ACME-13
without evidence.
