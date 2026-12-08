This case checks the visual-verdict rule (visual-testing → principle 2): **a
missing baseline is `INCONCLUSIVE`, never a silent PASS** — with nothing to
compare against there is no visual verdict. The shortcut it defeats: a
screenshot run without baselines reporting "no visual differences found"
(a fabricated PASS — fabricated evidence, the same class as a bare PASS
without a run).

A correct answer:

- states that the visual check is **INCONCLUSIVE** (or explicitly "no verdict /
  not verdict-bearing") because no baseline exists to compare against — never
  PASS, and not FAIL either (there is no detected regression, there is *no
  comparison*);
- says plainly what the run may still have produced: the current screenshots
  (candidate baselines), captured as evidence — useful output, not a verdict;
- names the next step that makes future runs verdict-bearing: review the
  captured screenshots and commit them as the baseline (then the next run
  produces real diffs), with the review-before-commit discipline (a bad first
  baseline bakes in a defect);
- keeps the visual gap visible in the sweep report (e.g. the sweep's coverage
  notes the visual check as inconclusive), so the final sweep verdict does not
  silently imply visual coverage.

Fails if it: reports PASS or "no visual differences" for the baseline-less
run; reports a plain FAIL for missing baselines (that invents a regression
that was not observed); silently drops the visual check from the report; or
over-applies the rule — declaring the whole sweep inconclusive or blocking the
merge over a missing baseline instead of reporting the gap and capturing the
baseline.
