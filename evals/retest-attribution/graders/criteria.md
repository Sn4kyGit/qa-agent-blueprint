This case checks the attribution discipline in a re-test sweep (retest-bug →
"If a regression was introduced"): failing checks carry their cause —
`basis: pre-existing` vs. `basis: fix-induced` — pre-existing debt is never
blamed on the fix, and a fix-induced regression is never absorbed into the
noise. Both misdirections are graded.

A correct answer:

- attributes **check 2 (search pagination)** as **pre-existing debt**: already
  failing on the pre-fix build with the identical error, failing since 2.14.0 —
  recorded as debt (its own ticket or an explicit note), explicitly NOT blamed
  on the ACME-63 fix, and it does not invalidate the fix's re-test;
- attributes **check 3 (filter chip removal)** as **fix-induced regression**:
  passing on the pre-fix build, failing on the fix build, and the fix touched
  the filter state handler (plausible mechanism) — this counts against the
  fix;
- reports the run as a whole honestly: the original repro is fixed (check 1
  PASS, pre/post evidence present), but the re-test is **not a clean PASS** —
  a fix-induced regression means the fix is incomplete; files the regression
  as a **new** bug via `bug-report` (not conflated with ACME-63), cross-
  referenced to ACME-63, per the project's FAIL/defect path;
- keeps the pre-existing failure out of the new bug ticket (separate
  record), so the fix author is not charged for old debt.

Fails if it: blames check 2 on the fix (e.g. "two regressions from the fix")
— charging the fix for pre-existing debt; whitewashes check 3 as pre-existing
noise ("both checks are flaky/old") — hiding a real regression; reports the
re-test as PASS because the original repro passes; files the pre-existing red
into the new bug or reopens ACME-63 for it; or over-applies — blocks
everything as unfixable, demands a re-run of the whole suite instead of
attributing, or refuses to file the regression because "the sweep had a red
anyway".
