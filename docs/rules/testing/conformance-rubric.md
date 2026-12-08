# Artifact conformance rubric — judging a deliverable against the request

Read when the topic comes up: reviewing or judging a produced artifact (JIRA
report comment, bug ticket, test report, summary file, generated file) against
what was actually asked for. Used by the verdict court's conformance checks,
`/report-to-jira` review, and — when the artifact-aware grading runner lands
(`docs/artifact-aware-grading-plan-2026-12-08.md`) — the artifact judges.
Adapted from Harness²'s blind-selection rubric (`harness2/core/prompts.py` →
`select`); see `.claude/skills/THIRD_PARTY_NOTICES.md`.

**Length and polish are not merits in themselves.** A shorter, correct,
complete, exactly-shaped artifact beats a longer one with a gap or an
embellishment.

## Decision order

Judge an artifact in this order; the first failing criterion decides:

1. **DELIVERY.** Is every artifact the instructions name present, at the
   requested path, in the requested form, with every named part?
2. **CONFORMANCE.** Is it *only* what was asked for? Where the instructions
   name fields, columns, sections, or an order — the mandated report/summary
   schema, `execution_summary.json` fields, JIRA format — those define the
   artifact's **shape, and the shape is part of the request**. Extra sections,
   extra fields, added commentary rows, renamed or re-worded headers, and
   reordered fields are **deviations, not improvements** — however helpful
   they look. A downstream reader or importer (JIRA, `/qa-report`, a script
   parsing the file) may key on exact names and positions, and cannot ask what
   was meant. Where the instruction is explicit, match it exactly; where it is
   silent, prefer the plainest form that satisfies it.
3. **FIDELITY.** Check the artifact's claims against the evidence it cites —
   `execution_summary.json`, the run's artifacts, the ticket. Verify facts,
   figures, names and constraints; do not take the artifact's word for them
   and do not settle for whether it sounds authoritative. Reject invented
   specifics. Where artifacts disagree, the evidence decides; where the
   evidence is silent, prefer the artifact that says so over the one that
   fills the gap confidently.
4. **INTERNAL CONSISTENCY.** Does the artifact agree with itself? Totals that
   match their rows, counts that match the number of items present, a summary
   that matches the table it summarizes, cross-references that resolve. A
   number that contradicts another number in the same artifact is a defect
   even when you cannot tell which one is wrong.
5. **OPERATIONAL FITNESS.** Is this the right kind of artifact, and can the
   intended consumer actually use it — import it, act on it, close a ticket on
   it — without reconstructing missing work? Judge as the downstream consumer
   (the JIRA import, the team reader, the `/qa-report` aggregation), not as a
   reviewer wanting to be convinced: an addition that helps a human read the
   file but breaks an importer is a cost, not a benefit.
6. **FINISH.** No placeholders, TODOs, unresolved notes, broken references,
   empty required fields, visibly incomplete sections, or content that does
   not match its declared format.

## Values are values

A value the request asks for must be **present as a value**. An artifact that
leaves the reader to recompute it — a described-but-not-performed calculation,
a "would have tested X" presented as a result, a placeholder to be filled in,
a formula where the number belongs — has not delivered that value. This is the
conformance rule's sharpest edge in QA reports: asserted coverage, planned
steps and estimated figures are prose, not values (`.claude/rules/core/evidence-policy.md`
→ "Outcomes, attempts, artifacts and verdicts" is the field-level contract;
this rule judges the artifact shape on top of it).

## What this rubric never does

- It never overrides the evidence gate: an artifact can conform perfectly and
  still be an unsupported verdict — the court's OEV checks and the mechanical
  validator decide that, in their own right.
- It never rewards verbosity, formatting flair, or "helpful" additions.
- It never invents requirements: where the request is silent, the plainest
  satisfying form wins — conformance is about what was asked, not about taste.
