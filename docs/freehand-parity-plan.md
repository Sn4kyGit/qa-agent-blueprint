# FreeHand Parity Plan — Wochen 1–3

Ziel: Die 3 größten Hebel aus FreeHand in unseren Blueprint übernehmen, ohne unsere Kern-Features (Guard, Evidence, Court, JIRA, Skills) zu opfern.

**Referenz:** FreeHand Paper (arXiv:2612.02442), FreeHand Source `src/freehand/runtime/`

---

## Woche 1 — Token-Effizienz (Always-on < 2k Tokens)

**Problem:** Aktuell ~7k Tokens Always-on (Core Rules + alle Skills geladen). FreeHand: ~0.35k.

**Ursache:** `.claude/rules/core/*.md` + Skills werden vollständig beim Start geladen.

**Lösung:** Lazy Loading — nur Normen im Core, Details & Skill-Bodies on-demand.

### Tasks

| # | Task | Datei/Modul | Acceptance Criteria |
|---|---|---|---|
| 1.1 | **Core Rules splitten** — Nur Normen in `.claude/rules/core/*.md` behalten, Details nach `docs/rules/` verschieben | `.claude/rules/core/*.md`, `docs/rules/` | `grep -c "^\#" .claude/rules/core/*.md` ≤ 50 Zeilen pro Datei; Details in `docs/rules/` verlinkt |
| 1.2 | **Rules-Loader im Router** — `CLAUDE.md` lädt nur Core-Normen; `docs/rules/*` werden per `Read` Tool auf Anfrage geladen | `CLAUDE.md` (Router), `.claude/commands/*` | Startup: nur Core-Normen im Kontext; `Read(docs/rules/...)` aufrufbar |
| 1.3 | **Skills Lazy-Index** — Beim Start nur `name`, `description`, `tools` laden (≈100 Tokens/Skill); `SKILL.md` Body on first `Task`/`skill` Call | `.claude/agents/*.md` (Skill-Metadaten), Router | `grep -c "skills:" CLAUDE.md` zeigt nur Metadaten; Body nicht im Always-on |
| 1.4 | **Project-Files strikt Lazy** — `PROJECT.md`/`PRODUCT.md` erst beim ersten Zugriff lesen (nicht bei Session-Start) | `.claude/hooks/session-start.sh`, `qa-manager.md` | Session-Start ohne Project-File-Read; erster `Read` triggert Load |
| 1.5 | **Token-Budget Test** — Automatischer Check im CI: `Always-on Tokens < 2000` | `.github/workflows/ci.yml` (neuer Job) | CI grün bei < 2k; rot bei > 2k |

### Messung
```bash
# Token-Count approximations (rough):
wc -w .claude/rules/core/*.md      # Core Normen only
wc -w CLAUDE.md                    # Router
# Target: Summe < ~2000 Tokens (~1500 Wörter)
```

---

## Woche 2 — Startup-Latency (Cold Start < 1s)

**Problem:** Aktuell 2–5s bis erster Prompt (Rules-Parse, Skills-Index, MCP-Connect).

**Lösung:** Caching, Lazy Connect, Parallelisierung.

### Tasks

| # | Task | Datei/Modul | Acceptance Criteria |
|---|---|---|---|
| 2.1 | **Rules-Cache** — `.claude/rules/core/*.md` einmal parsen → serialized Cache (`~/.qa-home/rules-cache.json`); Invalidation via mtime/hash | `.claude/hooks/session-start.sh`, `src/qa_utils/rules_cache.py` (neu) | Cold Start: Cache-Hit < 50ms; Cache-Miss < 200ms |
| 2.2 | **Skills-Index Cache** — Skill-Metadaten (name, desc, tools) einmal indexieren → `~/.qa-home/skills-index.json` | `src/qa_utils/skills_index.py` (neu) | Skill-Lookup O(1) ohne FS-Scan |
| 2.3 | **MCP Lazy-Connect** — Playwright/Atlassian erst bei **erstem Tool-Call** verbinden; nicht bei Session-Start | `.claude/hooks/pre-tool-guard.sh` (MCP-Check), `.mcp.json` | `mcp__playwright__*` Call #1 triggert Connect; Startup ohne MCP |
| 2.4 | **Parallel Session-Start** — Rules-Cache + Skills-Index + Project-Detection parallel (nicht sequenziell) | `.claude/hooks/session-start.sh` | Wall-time Session-Start < 500ms (warm), < 1s (cold) |
| 2.4 | **Startup-Benchmark in CI** — `hyperfine` oder `time` Messung, Threshold: cold < 1s, warm < 300ms | `.github/workflows/ci.yml` (neuer Job `startup-bench`) | CI grün bei Threshold; Artefakt mit Zeiten |

### Implementierung: Rules-Cache (Skizze)
```python
# src/qa_utils/rules_cache.py
def load_rules_core():
    cache = QA_HOME / "rules-cache.json"
    core_files = list(Path(".claude/rules/core").glob("*.md"))
    mtime_hash = hashlib.md5("".join(str(f.stat().st_mtime) for f in core_files).encode()).hexdigest()
    if cache.exists() and json.loads(cache.read_text()).get("hash") == mtime_hash:
        return json.loads(cache.read_text())["content"]
    content = "\n\n---\n\n".join(f.read_text() for f in core_files)
    cache.write_text(json.dumps({"hash": mtime_hash, "content": content}))
    return content
```

---

## Woche 3 — Provider-Switch Mid-Run (`/model-switch`)

**Problem:** FreeHand kann mid-session Provider wechseln (Responses ↔ Anthropic ↔ Chat) mit Transcript-Konvertierung. Wir: statisch pro Session.

**Lösung:** `qa_utils.providers.convert()` + Skill `/model-switch`.

### Tasks

| # | Task | Datei/Modul | Acceptance Criteria |
|---|---|---|---|
| 3.1 | **Transcript Converter** — `convert(items, from_provider, to_provider)` für Responses/Anthropic/Chat Completions | `src/qa_utils/providers.py` (neu) | Roundtrip: `convert(convert(items, A, B), B, A) ≈ items` (Reasoning verworfen) |
| 3.2 | **Converter Details** — Mapping: `input_image ↔ image_url`, `developer ↔ user (note)`, Tool-Call-IDs migrieren, Reasoning encrypted content verwerfen | `src/qa_utils/providers.py` | Alle 3 Formate bidirektional; Tests mit echten API-Samples |
| 3.3 | **`/model-switch` Skill** — CLI Command: `/model-switch <model>` → ruft Converter, updated `config.json`, setzt `provider`/`model` | `.claude/commands/model-switch.md`, `.claude/skills/model-switch/` | In laufender Session: `/model-switch claude-opus-5-5` → Transcript konvertiert, nächster Turn nutzt neuen Provider |
| 3.4 | **Agent Integration** — `qa-manager.md` / `test-executor.md`: Delegation kann `model`/`provider` im Capsule übergeben; Subagent nutzt neuen Provider | `.claude/agents/qa-manager.md`, `.claude/agents/test-executor.md` | Subagent sieht `model: claude-opus-5-5` im Capsule → nutzt Anthropic Provider |
| 3.5 | **Cost-Projection** — `qa_utils.pricing.estimate_cost()` nutzt neuen Provider-Preis für nächste Turns | `qa_utils/pricing.py` | Statuszeile zeigt korrekte Kosten für neuen Provider |

### Converter Signatur (FreeHand-Style)
```python
# src/qa_utils/providers.py
def convert(items: list[dict], from_provider: str, to_provider: str) -> list[dict]:
    """
    from_provider, to_provider ∈ {"openai-responses", "anthropic", "openai-chat"}
    Returns new transcript items in target format.
    Reasoning items are dropped (model-specific).
    Tool call IDs are remapped.
    Image parts: input_image ↔ image_url.
    Developer notes → user messages (Anthropic/Chat) or kept (Responses).
    """
```

---

## Querverweise & Dependencies

| Woche | Benötigt aus Vorwoche | Liefert für nächste Woche |
|---|---|---|
| 1 | — | Lazy-Loading-Infrastruktur (Router, Hooks) |
| 2 | 1.2, 1.3 (Lazy-Load) | Cache-Invalidation nutzt gleiche Hooks |
| 3 | 2.1, 2.2 (Cache) | Converter nutzt gecachte Provider-Metadaten |

---

## Risiken & Mitigations

| Risiko | Wahrscheinlichkeit | Impact | Mitigation |
|---|---|---|---|
| Lazy-Loading bricht bestehende Agent-Workflows | Mittel | Hoch | Feature-Flag `LAZY_LOAD=1` für Rollout; Default erst nach CI-Grün |
| Rules-Cache Invalidation verpasst Änderungen | Gering | Mittel | Hash basiert auf mtime aller Core-Files; `session-start` prüft |
| MCP Lazy-Connect bricht Preflight (braucht JIRA/Playwright) | Mittel | Hoch | Preflight nutzt expliziten `mcp_connect` Call; nicht Tool-Call |
| Transcript-Converter verliert Kontext (Reasoning) | Hoch | Gering | Dokumentiert: Reasoning wird verworfen; User wird informiert |
| `/model-switch` mid-run bricht laufende Tool-Calls | Gering | Mittel | Skill prüft `agent.meta["turn"]` — nur zwischen Turns erlaubt |

---

## Erfolgsmetriken (Definition of Done)

| Metrik | Baseline (Current) | Target (Nach Woche 3) |
|---|---|---|
| Always-on Tokens | ~7,000 | **< 2,000** |
| Cold Start Latency | 2–5 s | **< 1 s** |
| Warm Start Latency | 1–2 s | **< 300 ms** |
| Provider Switch | Nicht möglich | **Mid-run, < 500ms** |
| Cost Accuracy (Statuszeile) | Schätzung | **Echte Provider-Preise** |

---

## Umsetzungshinweise

- **Branch-Strategie:** Je Woche ein Branch `feat/week-{1,2,3}-freehand-parity` → PR → Main
- **CI Gates:** Jeder PR muss `startup-bench`, `token-budget`, `converter-tests` grün haben
- **Dokumentation:** `docs/freehand-parity.md` (dieses File) wird bei jedem PR geupdated
- **Rollback:** Feature-Flags (`LAZY_LOAD`, `MCP_LAZY`, `MODEL_SWITCH`) erlauben sofortiges Deaktivieren

---

## Nächste Schritte

1. **Woche 1 Branch anlegen:** `git checkout -b feat/week-1-token-efficiency`
2. **Task 1.1–1.3 parallelisieren** (Core-Split, Router-Change, Skills-Index)
3. **CI-Job `token-budget` hinzufügen** vor Merge
4. **Messung protokollieren** in PR-Description

---

*Stand: 08.12.2026 — Version 0.1*
*Owner: @sn4ky*
*Referenz: FreeHand (Microsoft Research), arXiv:2612.02442*