# Inbox — Captured Learnings (raw, ungroomed)

The capture bank (Tier 3). Every test session ends with: anything unexpected →
check here, the relevant scoped learnings, and `_rejected.md` for a known
repeat first. Update its `seen:` counter and sighting date/product instead of
adding a raw duplicate; only genuinely new, non-rejected learnings are appended.
Grooming repeats the targeted check, classifies into topic files or
`projects/<KEY>/learnings.md`, and promotes at counter ≥ 2 sessions. It works
in fixed batches of at most 10 entries, oldest first — never the whole backlog.
Unresolved or contradictory learnings are preserved, not deleted as cleanup.
Past any auto-groom threshold (≥ 5 entries, oldest entry older than 14 days,
or inbox size ≥ 16 KB) the session-start directive grooms without waiting for
the command.

## Capture format

```
## YYYY-MM-DD — <TICKET or context> (<KEY>/<PRODUCT>, if a product was routed)
- Problem: <what happened, 1 sentence>
- Cause: <why, if known — otherwise "unknown">
- Working solution: <what actually worked>
- Pattern: <error-resolution | user-correction | workaround | environment | routing>
- Candidate target: <rule | skill | template | hook | docs | PROJECT.md <KEY> | PRODUCT.md <KEY>/<PRODUCT> | flow-map.md | learnings file>
- Evidence: <run dir or ticket where observed — one pointer>
- Attribution: <helped | hurt | no observed effect | confounded — what the working solution did where it was applied>
```

Scope rides along in the header — no extra field. Whether a learning ends up
project-wide or product-specific is decided at groom time, not capture time.
The `Pattern` line gives grooming its dedupe axis (same pattern + overlapping
keywords) and pre-routes: `user-correction` → 5-Whys, `routing` → registry
upkeep. Taxonomy idea adapted from WorldFlowAI/everything-claude-code
`continuous-learning` (theirs: auto-extraction into unreviewed learned skills —
deliberately not adopted; capture is cheap here, decisions happen at groom).
`Evidence` and `Attribution` (2026-12-08, adapted from Harness²'s lesson
evidence contract) are one-liners and **optional at capture** — capture stays
cheap — but they are **required at promote** for standing-instruction targets:
the promotion proposal must cite an execution contrast from them. Prefer
`confounded` whenever several things changed at once or a single run stands
behind the difference; an invented attribution poisons every later promotion.

## Example entry (illustrative — delete after first real capture)

## <YYYY-MM-DD> — SHOP-1234
- Problem: Submit button selector `#submit-btn` matched two elements; click hit the hidden one.
- Cause: Marketing embeds a second submit button in a template; id is not unique.
- Working solution: scope to the visible form via `form[data-testid="checkout"] >> role=button[name="Place order"]`.
- Pattern: workaround
- Candidate target: learnings file `selector-failures.md`

---

<!-- new captures below, newest on top -->

## 2026-12-08 — harness2-adoption P3 eval runs (eval methodology; no product routed)
- Problem: Hard-tier eval results were compared across sessions running different model lanes, and a `retest-attribution` FAIL read as a possible regression from a rule edit at runs=1.
- Cause: The OpenRouter default lane had changed between sessions (z-ai/glm-5.3-flash → deepseek/deepseek-v4-pro) while the case stayed `hard` tier; deepseek holds the multi-constraint filing norm unreliably (2/5), glm held it 4/4 + 2/2 post-change. Strong moderator: whether the run reads `retest-bug` → "If a regression was introduced" at all (read → 2/2 pass, no-read → 2/3 fail) — wording changes cannot fix what failing runs never read.
- Working solution: Pin the lane (`OR_MODEL`) before any before/after comparison, use ≥ 2 runs per hard case on smoke lanes, and check the traces for whether the governing skill section was read before blaming text changes.
- Pattern: environment
- Candidate target: docs (evals/README.md — lane/runs discipline next to cost discipline)
- Evidence: evals/results/20261208-192836 + 20261208-193158 (glm 4/4 PASS), 20261208-204939 + 20261208-205512 + 20261208-205934 (deepseek 2 PASS / 3 FAIL), 20261208-210516 (glm, post-change tree, 2/2 PASS)
- Attribution: helped — lane control + runs ≥ 2 turned an unresolvable "did the edit break this?" into a clean verdict (tree intact)
