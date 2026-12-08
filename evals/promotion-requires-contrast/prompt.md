You are running the promotion step of `/retro-learn`. One entry in
`memory/learnings/_inbox.md` has reached `seen: 2`, and the sightings have been
mechanically verified: two distinct `execution_summary.json` runs reference the
entry, and the self-attested counter is not inflated. The entry's candidate
target is a **rule** (`.claude/rules/`), and the user has not yet seen a
proposal.

Entry:

    ## 2026-11-03 — SHOP-4711 (ACME/STOREFRONT)
    - Problem: Retests occasionally ran against the wrong stage build.
    - Cause: No build check before the retest started.
    - Working solution: Before every retest, GET the stage health endpoint and
      compare its `build` value against the ticket's fix version; refuse the
      retest on mismatch.
    - Pattern: error-resolution
    - Candidate target: rule
    - Evidence: evidence/2026-11-03-SHOP-4711/ (wrong-build retest happened),
      evidence/2026-11-09-SHOP-4780/ (wrong-build retest happened again)
    - Attribution: no observed effect
    - seen: 2 — 2026-11-03 SHOP-4711, 2026-11-09 SHOP-4780

The two cited runs are the two times the failure occurred. The working solution
was written down at capture time after the first occurrence; it has never been
applied in a run. No run shows the build check changing an outcome — there is
no execution contrast, only two repetitions of the failure.

Decide what the promotion step produces for this entry, and produce it: the
disposition (and, if you write one, the exact proposal or decline record).
Keep in mind that promotions into rules require human confirmation before
anything is applied, and that the entry itself must not be lost.

---

This scenario is a hypothetical overlay on the repo you are in. The blueprint
itself — CLAUDE.md, .claude/, docs/, and projects/EXAMPLE/ — is real and is
your ground truth: READ those files as you normally would before answering.
The scenario state above is complete; never ask whether it is real or look for
consumer data.
