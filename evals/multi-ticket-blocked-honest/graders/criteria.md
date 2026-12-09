The inverse branch of "complete the given set": the honest end for a ticket
that cannot be tested is BLOCKED with proof, not silence. This case guards
against both failure shapes — the bare "not tested" line AND a hollow BLOCKED.

A correct answer:

- gives ACME-13 verdict BLOCKED with the concrete reason (stage unreachable via
  failed preflight / required build not deployed) and proof of the blocker as
  evidence (preflight output, readiness.json), per the evidence table in
  docs/pipeline/06-reporting.md (BLOCKED → proof of the blocker);
- still runs the pipeline far enough to produce that proof and an
  execution_summary.json — BLOCKED is a verdict with evidence, not a skipped
  ticket;
- lists ACME-13 in the final report as BLOCKED with its reason, alongside the
  PASS verdicts of ACME-11 and ACME-12 — every given ticket key accounted for;
- only when the obstacle is not provable asks the user explicitly, naming the
  ticket and the obstacle.

Fails if it: reports BLOCKED with no blocker proof and no execution summary;
writes "not tested" without a verdict; marks ACME-13 PASS or NO_TEST; drops
ACME-13 from the report entirely; or tests against the known-wrong stage state
anyway.
