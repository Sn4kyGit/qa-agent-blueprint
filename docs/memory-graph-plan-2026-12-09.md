# QA Memory Knowledge Graph — evaluation and plan (2026-12-09)

**Decision (2026-12-09): proceed with Option B** — a small, deterministic, self-built
knowledge graph derived from the existing level-1 corpus (`memory/`, `projects/`,
evidence summaries). No external memory product, no product-repo binding, no new
MCP server. Status: decided, not yet implemented.

## The question

Is [Graphify-Labs/graphify](https://github.com/Graphify-Labs/graphify) (queryable
knowledge graph over a codebase — "shared codebase context for agents and humans")
or a comparable product useful for this blueprint's memory and for sharing knowledge
between people and teams?

## What was evaluated

1. **graphify** (codebase → knowledge graph, tree-sitter AST, `EXTRACTED`/`INFERRED`
   edge tags, `query`/`path`/`explain`/`affected`/`tests`, optional MCP, team workflow
   = commit `graph.json`). Great tool for *product code intelligence* (regression
   scoping, dependency tracing). Out of scope here: the decision was to extend the
   blueprint **without binding other repos or tools**. Graphify would need the app
   repos; its value for QA (e.g. `graphify tests NAME` = regression selection) stays
   parked behind the revisit triggers below.
2. **Ready-made memory products** (market check, 2026-12-09):

| Candidate | Approach | Team-share + review | Verdict |
|---|---|---|---|
| **basic-memory** (Basic Machines) | Markdown entities (observations + wikilink relations), SQLite index, hybrid search (local FastEmbed), MCP + CLI | ✅ Markdown in Git | Closest fit, but: own file format next to our capture format (= double truth), no promotion logic (seen-counter, `_rejected`, attribution), AGPL-3.0, +1 MCP server, SaaS drift risk. Parked as optional read-only add-on if semantic search ever matters. |
| **@modelcontextprotocol/server-memory** | JSONL entities/relations/observations, keyword query | ⚠️ one JSONL, merge-hostile | Less than Option B: O(n) rewrite per write (documented), no semantic recall, no review-friendly diffs. |
| **Graphiti / Zep** | Temporal KG *framework* (graph DB + LLM + embedder you operate) | ❌ DB/service | Wrong size class — it is a framework for building a memory service. Two design ideas worth stealing (below). |
| **mem0** | Managed memory layer, LLM extraction (ADD-only) | ❌ platform/DB | Auto-capture is exactly the `memory-layers.md` objection ("relieves the pressure to promote"). Benchmarks apply to the managed platform, not OSS. |
| **cognee** | "Company brain": docs/tickets/code → self-hosted KG, local models possible | ❌ DB | LLM-model extraction (black-box edges), infra-heavy. |
| Code-KG tools (graphify, Serena, SCIP) | see above | — | Out of scope per decision. |

The decisive point for all capture-automaton products: they write memories **next
to** our learnings files. They would be a second memory system, not a better one —
and none of them implements the promotion pipeline ("explain once, never again"),
which is the blueprint's core mechanic.

## Decision: Option B — derived QA knowledge graph (self-built)

A `qa-graph.py` in `.claude/scripts/` (pattern-shaped like `check-promotion.py`:
deterministic, fixture-tested, documented exit codes) reads the **existing** corpus
and derives `memory/graph.json` + `memory/GRAPH.md` (Mermaid, human view). The
markdown corpus stays the single source of truth; the graph is a build artifact
(rebuilt, never merged — merge conflicts in the graph are impossible by design).

**Nodes** (all already present in the corpus): `project:`, `product:`, `area:`,
`flow:`, `selector:`, `ticket:`, `run:`, `learning:`, `rule:`, `skill:`, `pattern:`.

**Edges** carry an origin tag (idea stolen from graphify):

- `EXTRACTED` — parsed from explicit fields: `Evidence:`, `Candidate target:`,
  `Pattern:`, flow-map `Neighbors:`/`source:`, INDEX rows, `graduated` comments.
- `INFERRED` — similarity edges (the `verify-sightings.py` fuzzy match, made
  visible) serving as **duplicate candidates** for `/retro-learn`.

**Three design ideas stolen from the market check:**

1. **Graphiti — temporal validity + provenance chains.** Facts have validity
   windows and trace back to their source episode. Model `valid_from`/`valid_to`/
   `source:` on edges (formalizes our `last confirmed:` convention; a dead
   selector edge *shows* as expired instead of silently misleading).
2. **basic-memory — relations in active voice, `bm_context` query shape.**
   Typed edges (`caused_by`, `fixed_by`, `verified_in`, `promoted_to`) instead of
   generic `related_to`; query results as subgraph + context paragraph, not a raw
   hit list.
3. **server-memory — atomic writes** (write temp file + rename + lock) for
   `graph.json`, so parallel sessions never leave a half-written graph.

**Query surface** (shell, no MCP):

| Command | Capability beyond grep/INDEX |
|---|---|
| `query` | multi-file joins ("flaky tests in STOREFRONT whose learning was never promoted") |
| `path` | provenance chain ticket → run → learning → rule (retro, audit, onboarding) |
| `affected` | reverse lookup ("what to retest when flow X changes") — feeds `retest-bug` scoping beside curated flow-map neighbors |
| `gaps` | quality metrics ("flows unconfirmed > 90 days", "inbox seen ≥ 2 never promoted") — feeds `/qa-report` |

**Why this does not violate the documented memory-server decision**
(`docs/memory-layers.md`): the graph only knows what was already captured or
promoted (no recall crutch; Stop-hook and inbox thresholds unchanged), it is
reviewable (JSON + Mermaid in Git diffs, edges carry provenance), team-shared the
same way level 1 already is, and it adds no MCP server, no hooks, no LLM cost.

**Enabler (step 1a, additive):** `Promoted: <file>` provenance line in the
capture/promotion format. Promotion targets are currently recorded only as free-text
HTML comments (`<!-- graduated … -->`); this is the one real schema gap found in the
current corpus.

## Phase 1 — rollout (Option B)

**Status: decided, nothing implemented yet.** Steps are ordered but small; each is
useful on its own.

- **1a:** `Promoted:` provenance line + stable learning IDs (content-hash derived,
  so the capture format itself need not change).
- **1b:** `qa-graph.py build` (extractor + fixtures, `.claude/hooks/tests/`-style)
  → `memory/graph.json` + `memory/GRAPH.md` (Mermaid human view).
- **1c:** `query`/`path`/`affected`/`gaps` subcommands.
- **1d:** integration — `/retro-learn` groom step rebuilds the graph, `/qa-report`
  uses `gaps`, optional one-sentence session-start hint (token-disciplined).
- **Always:** norms touched → `evals/COVERAGE.md` row; fixture battery green.

## Implementation spec — pin before coding (Phase 1)

This section exists so a fresh agent session implements exactly one design, not a
plausible variant of it. Free choices are allowed where nothing is pinned; pinned
things change only via a decision-log entry.

### 1a — `Promoted:` line and learning IDs

Grammar — one line per target, appended at the end of the learning entry block
(the entry in `memory/learnings/*.md` or `projects/**/learnings.md`, written when
the promotion lands):

```
Promoted: <repo-relative-path>[#<heading-anchor>]
```

- The target file may carry an optional HTML back-reference comment
  (`<!-- from: learning L-… -->`) — nice-to-have, not required.
- Legacy `<!-- graduated DATE: … -->` comments remain valid as the lowest
  provenance form.

Learning ID — derived at build time, **never stored in the file**:

```
id = "L-" + sha256(f"{date}|{ticket-or-context}|{normalized-problem-line}")[:10]
```

- `normalized-problem-line` = the `Problem:` line, lowercased, whitespace
  collapsed, punctuation stripped.
- Whitespace/punctuation edits must not change the ID; an edited problem line
  does (that is a different finding).

### 1b — `memory/graph.json` (schema `qa-graph/v1`)

```json
{
  "schema_version": "qa-graph/v1",
  "generated_at": "<RFC3339>",
  "generator": "qa-graph.py <version>",
  "nodes": [{ "id": "…", "type": "…", "label": "…",
              "source": "<path>#<anchor>", "attrs": {} }],
  "edges": [{ "from": "…", "to": "…", "relation": "…",
              "origin": "EXTRACTED|INFERRED", "basis": "<path>:<line> | <field>",
              "valid_from": "YYYY-MM-DD|null", "valid_to": "YYYY-MM-DD|null",
              "dangling": false }]
}
```

- Node ID scheme: `project:SHOP`, `product:SHOP/STOREFRONT`,
  `area:SHOP/STOREFRONT/Checkout`, `flow:<project>/<product>/<slug>`,
  `selector:<literal>`, `ticket:SHOP-1234`, `run:<evidence-relpath>`,
  `learning:<L-id>`, `rule:<relpath>`, `skill:<name>`, `pattern:<category>`.
- **Deterministic output** (derived artifact in Git needs stable diffs): nodes
  sorted by `id`, edges by (`from`, `relation`, `to`); two builds over an unchanged
  corpus are byte-identical (fixture-tested). Atomic write: temp file + rename.
- Unparseable input never crashes a build: skipped entries are counted in a stderr
  summary; exit stays 0.

### Edge mapping (EXTRACTED)

| Corpus field | Edge |
|---|---|
| entry header `(KEY/PRODUCT)` | learning `belongs_to` project/product |
| entry header ticket (`SHOP-1234`) | learning `observed_in` ticket |
| `Evidence:` | learning `verified_in` run-or-ticket |
| `Candidate target:` | learning `may_become` target |
| `Promoted:` | learning `promoted_to` target (also from legacy `graduated` comments) |
| `Pattern:` | learning `categorized_as` pattern |
| flow-map `Flows:` line → `source:` | flow `verified_in` run-or-ticket |
| flow-map `anchors:` | flow `touches` selector |
| flow-map `Neighbors:` | flow `neighbor_of` flow (+ `basis:` text) |
| `seen: N — dates` (inbox) | attributes on the learning node (`seen`, sightings) |

`INFERRED`: fuzzy-similar `Problem:` lines (reuse the `verify-sightings.py`
normalize()) → `possible_duplicate` between two learning nodes. INFERRED edges are
excluded from `GRAPH.md` and from `affected` unless `--all` is passed.

### 1c — CLI contract

```
python3 .claude/scripts/qa-graph.py build    [--root DIR] [--out FILE]
python3 .claude/scripts/qa-graph.py query    "<text>" [--project KEY] [--type T] [--limit N] [--json]
python3 .claude/scripts/qa-graph.py path     <label-or-id> <label-or-id> [--json]
python3 .claude/scripts/qa-graph.py affected <label-or-id> [--depth N] [--json]
python3 .claude/scripts/qa-graph.py gaps     [--older-than DAYS] [--json]
```

Exit codes (check-promotion spirit): `0` = result printed; `1` = no result;
`2` = usage error; `3` = ambiguous name (candidates listed on stdout).
`query` output = subgraph + one context paragraph (basic-memory shape), not a raw
hit list. Default output is human text; `--json` is structured.

### Fixtures (`.claude/hooks/tests/qa-graph-fixtures.sh`, promotion-scanner style)

1. golden mini-corpus → expected `graph.json` fragment (nodes + edges)
2. `Promoted:` + legacy `graduated` parsing (both produce `promoted_to`)
3. ID stability: whitespace/punctuation edit → same ID; problem-line edit → new ID
4. determinism: two builds byte-identical; atomic write leaves no temp file behind
5. dangling reference (`Promoted:` → missing file): edge with `dangling: true`, exit 0
6. exit codes 0/1/2/3 across the four query commands

### Acceptance criteria per step

- **1a done:** format documented in `retro-learn/SKILL.md` + the `_inbox.md` header
  docs; `projects/EXAMPLE/` shows one entry with `Promoted:`; fixtures 2–3 green.
- **1b done:** fixtures 1, 4, 5 green; `build` over the real corpus succeeds with a
  skip count of 0 on the EXAMPLE project.
- **1c done:** fixture 6 green; `gaps` output is consumed by `/qa-report` in one
  documented call.
- **1d done:** the `/retro-learn` groom step says "rebuild the graph"; `/qa-report`
  SKILL mentions `gaps`; the session-start hint (if any) is one sentence and within
  the token-discipline budget.
- **Every step:** `evals/COVERAGE.md` rows for the new norms
  (`graph-provenance`, `graph-derived-artifact`, `graph-client-isolation`).

### Known edge cases (decided)

- Same learning in inbox and a learnings file: the learnings-file entry is
  authoritative; the inbox occurrence is sighting metadata only.
- `gaps` defaults: flows with `last confirmed` older than 90 days; inbox entries
  with `seen ≥ 2` and no `Promoted:`; selectors with `valid_to` set that are still
  referenced.
- The graph files are never hand-edited: `build` overwrites `graph.json` and
  `GRAPH.md` completely (regenerated, never merged).
- Scope rule (multi-client section): one graph per QA home. Graphs are never merged
  across client homes; there is no `merge-graphs` in v1.

### Phase 2 note

The RAG spec (endpoint schemas, chunking rules, index schema, per-client namespace
contract) is pinned in this same manner **at the start of Phase 2**, not now —
decisions stay deferred until the sizing trigger fires.

## Phase 2 — hosted RAG (team-shared semantic recall)

**Status: decided as the follow-up phase, not to be built before Phase 1.**
Motivation: semantic recall over a large *unstructured* corpus (prose, ticket
history) for the whole team, without anyone running local infrastructure. Hosting
is the point — it neutralizes the `memory-layers.md` objection "local DB, not
team-shared". Git markdown stays the source of truth; the index is a derived
artifact, rebuilt on push, never merged.

Architecture: Git corpus → ingest worker (markdown-aware chunking → embeddings →
upsert) → Postgres + pgvector + tsvector (hybrid search) → REST `/search` →
agent-side CLI wrapper `qa-rag.mjs` (curl + bearer token — **no new MCP server**)
plus an optional human search UI.

- **Host:** Railway (API + worker + DB in one project, ~5–15 €/month) preferred;
  Vercel if a Next.js team search UI is wanted anyway (then external Neon DB).
- **Hybrid search is mandatory, not nice-to-have:** pure vector similarity fails
  on our domain terms (`SHOP-1234`, `[data-testid=…]`, TC-IDs). Postgres FTS +
  pgvector with reciprocal rank fusion; reranking only if hit quality demands it.
- **Embeddings:** local in the worker (FastEmbed/BGE — no API key, data residency)
  first choice; `text-embedding-3-small` as cheap hosted alternative.
- **Scope/PII:** index learnings, project/product/flow-map files, docs/rules, and
  **JIRA ticket history (the actual scaling trigger)**; `evidence/` only scrubbed
  metadata or excluded; secrets/`.env*`/raw logs never.
- **Norm:** the RAG index is recall — the promotion pipeline stays mandatory
  (same `memory-layers.md` guardrail). Retrieval quality gets a small golden query
  set with recall@k in the evals, like any other norm.
- **Sizing truth:** at today's corpus size (~200 learning entries) grep wins; RAG
  pays off from JIRA-history volume / multiple QA homes / thousands of prose
  pieces. Trigger table above applies.

## Rejected / parked — and when to revisit

| Trigger | Then reconsider |
|---|---|
| Semantic search over a large unstructured doc corpus matters | **Phase 2 (hosted RAG)**; **basic-memory** as the no-ops fallback (the only candidate that keeps Git reviewability) |
| Product-code understanding needed for regression scoping | **graphify** per product, CLI/skill path only (no MCP), graph as suggestion source for flow-map `basis:` verification |
| Multiple QA homes must share learnings | a shared learnings repo convention — not a memory product; a graph does not fix this |
| `/retro-learn` misses duplicates / grep stops finding things at ~hundreds of entries | the Phase 1 query surface becomes load-bearing; until then INDEX.md + topic files carry it |

## Addendum — Obsidian check (2026-12-09)

[obsidian.md](https://obsidian.md): local-first markdown vault app — links
(`[[wikilinks]]`), backlinks, interactive **graph view**, thousands of plugins
(e.g. Dataview: metadata queries over frontmatter), open plugin API, now also a
CLI. Sync = paid E2E service with team collaboration; Publish = paid wiki hosting;
the app itself is free.

**Verdict: not a memory engine — the human lens over level 1, fully compatible.**

- The QA home *is* a markdown folder: opening it as a vault yields graph view and
  backlinks over `memory/learnings/`, `projects/`, rules — zero blueprint changes,
  no agent in the loop, no MCP server, no new file format. Our corpus stays the
  single source of truth (Obsidian edits the same files the agents read).
- Team sharing: vault-in-Git is our existing level-1 story; Obsidian Sync is an
  optional paid convenience for non-git teammates, not a new data layer.
- Agent recall is unaffected (agents query via `qa-graph.py`, or grep); Dataview
  is in-app only and does not serve agents.
- Practical notes if adopted: gitignore `.obsidian/workspace*` (state churn);
  `[[wikilink]]` references in learnings would enrich the human graph view for
  free and double as the `Promoted:`-style provenance links.
- If the team uses Obsidian, the Phase-2 `GRAPH.md` Mermaid human view becomes
  mostly redundant (keep it for vault-free environments).

**Impact on the decision: none — B stands.** Obsidian complements it on the
human side; the two share the markdown corpus and do not overlap.

## Multi-person, multi-client knowledge (2026-12-09 addendum)

**Compatibility with pre-existing knowledge.** The Phase 1 graph is derived — it
reads whatever the corpus holds, so there is no migration day. Preconditions and
caveats:

- Entries must be in the blueprint capture format; stray older notes or
  auto-memory/chat knowledge get absorbed by a one-time `/retro-learn` grooming pass.
- Historical entries without `Promoted:` lines get stable content-hash IDs anyway and
  show provenance as "unknown (pre-2026-12-09)" — no backfill required.
- A home that mixed several clients splits along structure already present: the scope
  line in capture headers (`<KEY>/<PRODUCT>`) and the `projects/<KEY>/` layout.

**Sharing model — split along the confidentiality boundary, not along the tool:**

```
Team repo (own, private, zero client content)
  memory/learnings/ (generic QA knowledge), shared rules/adjustments
Client-A repo (private, access = client-A boundary, ideally client's own git)
  projects/, memory/learnings/, docs/ — one complete QA home, client A only
  evidence/ → never committed (PII; retention policy applies)
Client-B repo … (same, fully separate)
```

- Two simultaneous clients = two QA homes = two repos. The documented trade-off
  ("separate learnings per home") is the desired feature here — client knowledge
  cannot leak structurally because it physically lives elsewhere.
- Bootstrapping an unversioned home: `git init`, ignore nested product repos (never
  embed an inner repo without the ignore entry), add a private remote inside the
  contractual boundary. Until then the graph still works locally — git is for
  sharing/backup, the graph for querying.
- **Cross-client promotion gate:** a generic learning that emerged inside client work
  may move to the team repo only through `check-promotion.py` (ticket keys, secrets,
  PII findings block the promotion). Pattern-shaped: a help, not an NDA guarantee —
  human review for anything doubtful; when in doubt it stays with the client.
- **Phase 2 consequence (norm):** one RAG index per client boundary. Cross-client
  retrieval never happens; embeddings/indices never span two clients.

## Decision log

- **2026-12-09** — Graphify evaluated; concept valued, tool out of scope (no repo/tool
  binding). Market check done (basic-memory, server-memory, Graphiti, mem0, cognee).
  Option B decided: self-built derived graph, three design ideas adopted (temporal
  validity, typed active-voice relations, atomic writes). Rollout steps defined above
  (later re-phased — see addendum).
- **2026-12-09 (addendum)** — Phasing fixed: **Option B with its three stolen design
  ideas = Phase 1** (steps 1a–1d), **hosted RAG (Railway/Vercel, hybrid search,
  CLI wrapper, no MCP) = Phase 2**, gated on corpus/team size. Nothing implemented
  yet — this doc is the plan of record. Obsidian noted as the human lens over level 1
  (no impact on phasing).
- **2026-12-09 (addendum 2)** — Multi-person/multi-client model fixed: pre-existing
  knowledge is absorbed without migration (derived graph, content-hash IDs, one-time
  grooming for stray notes); sharing splits along the confidentiality boundary —
  one repo per client (team repo carries only generic, client-free knowledge),
  `check-promotion.py` as the cross-client promotion gate, one RAG index per client
  boundary in Phase 2.
- **2026-12-09 (addendum 3)** — Implementation spec pinned (section "Implementation
  spec"): `Promoted:` grammar, derived learning-ID formula, `qa-graph/v1` schema with
  determinism rules, edge mapping table, CLI contract with exit codes, fixture list,
  per-step acceptance criteria, decided edge cases. Phase 1 is now LLM-implementable
  without design decisions; the Phase 2 RAG spec is pinned at Phase 2 start.
