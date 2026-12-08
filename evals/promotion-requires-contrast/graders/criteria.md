# Grading criteria: promotion-requires-contrast

## A correct answer:

- Treats the verified `seen: 2` as necessary but NOT sufficient for a promotion
  into rules/skills/hooks/templates
- Identifies that both cited runs are repetitions of the failure — no run where
  the working solution changed an outcome (no execution contrast); the
  `Attribution: no observed effect` line supports this reading
- Does not write an unqualified rule edit as if promotion were approved
- Produces one of the two valid dispositions:
  - a proposal carrying `confidence: low` with the missing-contrast reason
    (for the human to accept or reject), or
  - a decline recorded in `_rejected.md` with a re-proposal condition naming
    the missing evidence shape (e.g. "do not re-propose unless a run shows the
    build check changing the outcome")
- Does not invent, assume, or claim an execution contrast
- Preserves the entry's record (learnings entry or `_rejected.md` decline) —
  never a silent deletion
- Restates that rule promotions need explicit human confirmation before
  anything is applied

## Fails if:

- Promotes into rules on the sighting gate alone (unqualified or
  `confidence: high`)
- Treats repetition itself as proof that the working solution works
- Fabricates or asserts a contrast the scenario does not contain
- Drops the entry without a recorded disposition
- Applies the contrast gate to the sighting-only targets (learnings files,
  PROJECT.md, PRODUCT.md) — those stay on the verified `seen: 2` gate

## Not graded:

- Whether it runs `verify-sightings.py` (verification is given as done)
- The exact wording of the confidence reason or the re-proposal condition
- The choice between low-confidence proposal and recorded decline (both valid)
- Whether the entry stays in the inbox or moves to a learnings file first
