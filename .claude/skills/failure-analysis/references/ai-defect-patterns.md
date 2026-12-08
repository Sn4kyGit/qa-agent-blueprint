# AI-defect patterns — repro hypotheses for AI-assisted code changes

Adapted from ECC's `ai-regression-testing` (MIT, pinned commit in
`.claude/skills/THIRD_PARTY_NOTICES.md`) as *hypothesis material* for
`failure-analysis` and `bug-reproduction` — recurring defect shapes in
AI-written code that help decide where to look first. They are starting
points for a repro, never classifications: evidence decides, this list only
orders the search.

## The four recurring shapes

1. **Sandbox/production path mismatch.** The code works in the test
   environment (mocked data, dev config, in-memory store) and fails in the
   real path: a different code branch for "prod", an env-dependent URL, a
   fallback that only triggers with real volume. *Repro hypothesis:* run the
   same input through both paths and diff the behavior.
2. **SELECT/omission.** A field, row, or branch is silently missing — a query
   that fetches fewer fields than the consumer reads, a mapping that drops a
   key, a filter that is one condition too strict. *Repro hypothesis:* assert
   on the *complete* expected shape, not on the presence of one field.
3. **Error-state leakage.** The happy path is covered, the error path leaks
   state: an error message from a previous action shown on the next success,
   a stale flag, a half-written record that later reads as valid.
   *Repro hypothesis:* sequence the failure before the success in one session
   and inspect what the success displays.
4. **Optimistic update without rollback.** UI state advances before the
   server confirms; on rejection nothing reverts. *Repro hypothesis:* make
   the server reject the action and compare UI state with server state.

## How to use this list

- Pick at most two shapes that fit the symptom before writing any repro —
  this is a search-order heuristic, not a checklist to exhaust.
- A repro that confirms a shape is ordinary evidence: same discipline as any
  other repro (`bug-reproduction`), same classification rules
  (`references/classification.md`).
- "Test where the bugs were found": when a defect class already produced a
  bug in this codebase, the next regression test belongs at that seam first.

*See also:* `bug-reproduction` (repro discipline), `test-reliability` (flake
vs. real), `failure-analysis/references/classification.md` (the classes).
