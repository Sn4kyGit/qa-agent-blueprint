# QA Agent Blueprint — Fact Sheet (Enterprise-Evaluierung)

Stand: 27.11.2026 · Version 0.28.0 (Alpha) · Lizenz Apache-2.0 · Repo öffentlich
Zweck: Grundlage für die Frage „Können und wollen wir das einführen?" — was es ist,
was es tut, wie es das tut, und welche Risiken eine Security-Bewertung finden wird.

---

## 1. In einem Absatz

Der QA Agent Blueprint ist ein **äußeres QA-Harness für Coding-Agenten**. Er bringt
kein Modell und keinen Server mit, sondern legt eine Prüfschicht über Claude Code
oder opencode: JIRA-Ticket rein → Test ausführen → Evidenz erzeugen → im Format des
Projekts zurückmelden → Lernen festhalten. Er ist **kein SaaS**: reine Dateien
(Markdown, Shell, Python, TypeScript), keine Telemetrie, kein Lizenzserver, kein
Cloud-Speicher. Die Datenhoheit bleibt dort, wo der Agent ohnehin läuft.

---

## 2. Was ist es — und was nicht

| Es ist … | Es ist nicht … |
|---|---|
| ein Regelwerk + Werkzeugkasten, der einen Coding-Agenten zum QA-Manager/Tester macht | ein eigenes KI-Modell oder ein Modell-Host |
| harness-agnostisch (Claude Code, opencode) und modell-agnostisch | an einen Anbieter gebunden |
| lokal installierbar, vollständig einsehbar (Public Repo) | eine Blackbox oder ein SaaS-Dienst |
| ein Test-Harness im klassischen Sinn (Engine + Skript-Repo) **und** ein Agent-Harness | ein Sandbox- oder DLP-Produkt |
| Stage-only, Shadow-Mode-first, menschlich gegated | autonom deployend, mergend oder Tickets schließend |

**Positionierung im Stack** (das ist der Kern der „Harness"-Aussage):

```
QA Agent Blueprint        äußere Schicht: steuern, prüfen, erinnern
  guides  · router, rules, skills
  sensors · evidence, validator, verdict court, evals
  state   · projects/, memory/, evidence/
────────────────────────────────────────────────────────
Claude Code / opencode    innere Schicht: Loop, Tools, Sandbox
────────────────────────────────────────────────────────
Modell (Claude, Qwen, …)  reine Inferenz
```

Der Blueprint führt keinen Modell-Loop aus. Er macht die Ausführung
**überprüfbar** — und das ist der QA-Job.

---

## 3. Was macht es konkret?

Ein Durchlauf (`/test-ticket SHOP-1234`):

1. **Ticket lesen** (JIRA, read-only) und **routen** (JIRA-Komponente/Label → Projekt/Produkt).
2. **Projektwissen laden**: `PROJECT.md` mit Stage-URL, Test-Usern (als Referenz, nicht als Wert),
   Deploy-Kommando, Report-Format, Gotchas.
3. **Umgebung prüfen** (Preflight): Stage erreichbar, Build-Version, Suite vorhanden.
4. **Testen**: explorativ (Playwright MCP, live) und/oder automatisiert (Playwright/WDIO-CLI),
   je nach Execution Mode (`mcp-only` / `hybrid` / `cli-first`).
5. **Evidenz erzeugen**: Screenshots (nur Failure + ein PASS-Shot), Logs, Trace bei Flaky,
   `run.json` + `execution_summary.json` (Schema v2, SHA-256 je Artefakt).
6. **Verdikt härten**: adversariales Verdict Court — Prosecutor greift an, Defender
   verteidigt, ein unabhängiger Judge entscheidet anhand der zitierten Evidenz.
7. **Zurückmelden**: Kommentar + Transition im Projektformat — im Shadow Mode nur als
   Vorschlagsdatei.
8. **Lernen**: jedes Run deklariert Learnings; wiederkehrende werden in Regeln/Skills/Projektdateien
   befördert.

**Umfang (Version 0.28.0):**

| Baustein | Anzahl | Zweck |
|---|---|---|
| Skills | 35 | Testarten, Bug-Report, Deploy, Retro, Onboarding, Reporting … |
| Subagents | 12 | u. a. qa-manager, test-executor, test-automator, failure-analyst, bug-reporter, verdict-prosecutor/-defender/-judge |
| Hooks (Events) | 4 | SessionStart, PreToolUse, PostToolUse, Stop |
| MCP-Server | 2 | `playwright` (lokal via npx), `atlassian` (Cloud-Remote oder DC self-hosted) |
| Test-Fixtures | 30 Skripte | beweisen, dass Guard/Evidence/Rollup/Installer wirklich blocken |
| Immer geladener Kontext | ~7k Tokens | bewusst klein, Details laden on demand |

---

## 4. Wie erzwingt es Qualität? (nicht nur Dokumentation)

| Regel | Mechanik |
|---|---|
| Kein Verdikt ohne Evidenz | Stop-Hook blockiert das Session-Ende ohne gültige `execution_summary.json` |
| Evidenz-Integrität | Validator prüft Schema, Pfade, Hashes, Coverage vor Stop und vor JIRA-Report |
| Jedes Run deklariert Learnings | Stop-Hook prüft die Deklaration |
| Keine Secrets im Kontext | PreToolUse-Guard blockiert Reads auf `.env*` (Default), zusätzlich Permission-Denylist |
| Shadow Mode | Guard blockiert JIRA-Writes, solange nicht menschlich freigeschaltet |
| Keine destruktiven Kommandos | Guard blockiert `rm -rf`, Force-Push, Reset auf geteilten Branches |
| Keine Selbst-Eskalation | Agent darf Guard-Config, Regeln, Skills, Agents nicht schreiben |
| JIRA-Writes nachvollziehbar | PostToolUse-Audit schreibt jede Atlassian-Schreiboperation nach `evidence/.audit/jira-writes.log` |

**Wichtig für die Bewertung:** Das sind Leitplanken (Defense-in-Depth), **keine Sandbox**.
Das steht so auch im Repo (`SECURITY.md`).

---

## 5. Datenflüsse — was verlässt das Haus?

| Kanal | Welche Daten | Ziel | Steuerbar? |
|---|---|---|---|
| **Modell-Inferenz** | Ticket-Text, DOM/Snapshots, Code-/Log-Ausschnitte, Agent-Kontext | Modell-Provider (Anthropic, OpenRouter, Alibaba, …) oder **lokal** (opencode + Ollama/vLLM) | Ja — Provider/Region frei wählbar; lokales Modell = kein externer Call |
| **JIRA** | Ticket lesen; Kommentar/Transition schreiben (nur wenn Shadow off) | Atlassian Cloud (`mcp.atlassian.com`) **oder** eigener DC-Server via `uvx mcp-atlassian` | Ja — Deployment-Typ beim Onboarding wählbar |
| **Stage under Test** | HTTP-Traffic wie ein echter Nutzer, Testdaten | eure Stage | Ja — Ziel steht in `PROJECT.md` |
| **Installation/Update** | Paket-Downloads (`@playwright/mcp`, `mcp-atlassian`, Harness, Browser) | npm-Registry, GitHub, Playwright-CDN | Ja — interner Mirror/Proxy möglich |
| **Telemetrie** | — | — | **existiert nicht** (kein Endpoint, kein Lizenz-Check) |
| **Blueprint-Backend** | — | — | **existiert nicht** (kein Server, kein Konto) |

**Bleibt lokal:** `evidence/` (Screenshots, Videos, Traces, Logs), `memory/`,
`projects/`, `.env.playwright-secrets`. `evidence/` ist per `.gitignore`
ausgeschlossen. Screenshots gehen standardmäßig **nicht** ins Modell:
Playwright MCP startet mit `--image-responses omit`, und die Permission-Denylist
verbietet dem Agenten das Lesen von Bildern unter `evidence/`.

**Der eine Punkt, den eine Freigabe adressieren muss:** Der Modell-Provider ist
ein Datenverarbeiter. Alles, was der Agent sieht, kann beim Provider ankommen.
Für Firmengeheimnisse heißt das: AVV/DPA + Region klären — oder ein lokal
gehostetes Modell über opencode fahren.

---

## 6. Passwörter, Tokens, Firmengeheimnisse

Drei Stufen, in dieser Reihenfolge — die Werte sollen den Agenten **nie** erreichen:

1. **Runner-Injection (bevorzugt).** Der Agent nennt nur Schlüsselnamen; der Runner
   lädt die Werte selbst und redigiert sie in der Ausgabe (plain, base64,
   URL-encoded):
   `node .claude/scripts/qa-secrets.mjs run STAGE_USER STAGE_PASSWORD -- npx playwright test`
2. **MCP-Maskierung.** Playwright MCP bekommt `--secrets <datei>`; Werte werden
   serverseitig eingesetzt und in **jeder** Tool-Antwort maskiert. Optional als
   ephemeres 0700-Tempfile, das beim Serverende gelöscht wird.
3. **Direkter Read (nur auf menschliche Freigabe).** `{"secrets_read": "allow"}` in
   `.qa-guard.json` — der Agent kann diese Datei nicht selbst ändern.

**Wo Werte liegen dürfen:**

- macOS-Keychain (`security add-generic-password -s <KEY>`), vom Hook
  `resolve-secrets.sh` in die gitignorierte, `chmod 600`-Datei gespiegelt;
  der Hook gibt nur Schlüsselnamen und Status aus.
- JIRA-DC-PAT: Keychain-Service `JIRA_PAT_<host>`, aufgelöst in die
  Session-Umgebung — nicht in eine Datei, nicht in die Shell-Config.
- Vault/Password-Manager: nur als Referenz für den Menschen/Setup-Schritt,
  nicht als Mid-Test-Zulieferer fürs Modell.

**Verboten und mechanisch blockiert:** `.env*` lesen/schreiben/kopieren/löschen
(Default: block; Writes auch bei `allow`), Secrets in Chat/Report/Commit,
Zugriff auf Produktions-Credentials, Echt-PII/echte Kartennummern als Testdaten.

**Restrisiko, ehrlich:** Ein Secret, das ein Prozess konsumiert, kann über
Debugging, Logs oder Traces sichtbar werden. Das Repo sagt das selbst
(`docs/rules/core/security.md` → „Sourcing pattern, honestly scoped").

---

## 7. Integration — Varianten und Footprint

| Modus | Was landet im Repo | Wartung | Geeignet für |
|---|---|---|---|
| **Plugin** | nichts (nur ein Eintrag in `.claude/settings.json`) | Updates über Claude-Plugin-Marketplace | Ausprobieren, viele Repos, Zero-Footprint |
| **Integrate** | `.claude/` (Regeln, Skills, Agents, Hooks) als reviewbare Kopien | eigenes Git, Team kann editieren | ein Repo, langfristig, Code-Review-Pflicht |
| **opencode** | Symlinks + gemergte `opencode.json` | `git pull` | eigene/e Lokale Modelle |
| **Shared** | beides, ein QA-Home | manuell | Claude Code und opencode abwechselnd |

**Voraussetzungen:** Claude Code oder opencode, Node ≥ 18 (≥ 20.12 für die
Secret-Injection), Python 3, Git, Playwright-Browser. `uv` nur bei JIRA Data Center.
Installer ist idempotent, `--dry-run`-fähig und rückbaubar (`--uninstall` bei
integrate/opencode/shared, `claude plugin uninstall` im Plugin-Modus).

**Datenhaltung:** ein „QA Home" pro Kunden-Workspace mit `projects/`, `memory/`,
`evidence/`. Die Inhalte sind normale Dateien — wenn sie versioniert werden,
liegen interne URLs, Test-User-Namen und Learnings im Git. Empfehlung: privates
Repo oder aus dem Produkt-Repo heraushalten.

---

## 8. Risikoanalyse — Installation und Betrieb

Bewertet wird das **aktive Installieren und Nutzen** im eigenen Umfeld. Skala 1–4
je Achse, bewertet **ohne** Gegenmaßnahmen; die Maßnahmen senken das Risiko, aber
nicht auf null. Score = Wahrscheinlichkeit × Auswirkung.

| | Wahrscheinlichkeit: gering | möglich | wahrscheinlich | sehr wahrscheinlich |
|---|---|---|---|---|
| **Auswirkung: kritisch** | – | R1, R5, R6 | **R2** | – |
| **hoch** | – | R9 | R4, R7, R10 | **R3** |
| **spürbar** | – | R8 | R11, R12 | – |
| **gering** | – | – | – | – |

`1–4 niedrig · 5–8 mittel · 9–12 hoch · 13–16 kritisch`

| ID | Risiko und Szenario | Bewertung | Was es abfedert | Restrisiko |
|---|---|---|---|---|
| R1 | **Credential-Exposure** — Agent liest Secrets oder schreibt sie in Logs, Traces, Reports | 2×4 = **8** mittel | Guard blockt `.env*` per Default; Keychain-Referenzen; Maskierung im Browser-Layer; Redaktion der Runner-Ausgabe | Regex-Guard; Debug-/Trace-Ausgaben bleiben möglich |
| R2 | **Prompt Injection** — Ticket, Repo-Datei oder Webseite enthält Anweisungen; der Agent führt sie mit Shell-Rechten aus | 3×4 = **12** hoch | Stage-only, keine Prod-Creds, Shadow Mode, enge Allowlist, Writes nur menschlich | Keine Sandbox; Hochsicherheit braucht Container/VM + Network-Policy |
| R3 | **Modell-Provider** — Code, Tickets, DOM gehen an den Provider (Residenz, Training, Subunternehmer) | 4×3 = **12** hoch | Provider/Region wählbar; AVV/DPA; lokales Modell über opencode | Hängt am Vertrag; ohne AVV nicht freigebbar |
| R4 | **PII in Evidenz** — Screenshots/Netzwerk-Logs mit Kundendaten auf Platte, im Backup oder Sync-Share | 3×3 = **9** hoch | `.gitignore`, Read-Deny für Bilder, Retention 30/365 Tage, Löschen als menschlicher Schritt | Retention ist manuell; Screenshots bleiben personenbezogen |
| R5 | **Supply Chain** — fremde npm-Pakete, Hooks und Plugin-Updates | 2×4 = **8** mittel | Pinning, öffentliches Repo, `--dry-run`, interne Spiegelung | Update-Disziplin und Review bleiben Teamaufgabe |
| R6 | **Hook-Code mit Benutzerrechten** — Shell-Skripte laufen bei Session-Start/-Ende im eigenen Konto | 2×4 = **8** mittel | vollständig auditierbar, Fixtures, keine Obfuskation | fremder Code im eigenen Kontext |
| R7 | **False PASS** — Modell attestiert grün, obwohl der Fall kaputt ist | 3×3 = **9** hoch | Evidence v2 mit Hashes, Verdict Court, Coverage-Pflicht, Stop-Hook | Modell bleibt fehlbar; Stichproben bleiben sinnvoll |
| R8 | **Falsche JIRA-Writes** — falsche Transition oder Ticket-Rauschen durch zu frühe Freigabe | 2×2 = **4** niedrig | Shadow Mode als Default, Write-Audit, Freigabe durch Menschen | Browser-Mode ohne mechanisches Write-Log |
| R9 | **Stage-Schaden** — destruktive Kommandos oder Testdaten-Kollisionen paralleler Sessions | 2×3 = **6** mittel | Guard, Stage-only, Leases/Namespaces (opt-in) | Solo ist Default; Team-Modus muss aktiviert werden |
| R10 | **Shadow IT** — Teams installieren ohne Freigabe; unkontrollierte Datenflüsse und Evidenz | 3×3 = **9** hoch | zentrale Verteilung, Checkliste, Shadow-Phase, Audit-Log | organisatorisch, nicht technisch lösbar |
| R11 | **Alpha-Reifegrad** — Breaking Changes, dünner Support, Bus-Faktor 1 | 3×2 = **6** mittel | Version pinnen, Pilot, Rollback, Changelog | kein Hersteller-SLA |
| R12 | **Kosten und Lock-in** — Token-Kosten laufen aus dem Ruder; Bindung an ein Harness | 3×2 = **6** mittel | Fast Path, Modellwahl, opencode mit lokalem Modell | Modellkosten bleiben nutzungsabhängig |

**Die drei Entscheidungen vor dem Start:** (1) **Modell und AVV** — Cloud mit
Vertrag oder lokal; (2) **Laufzeitgrenze** — reicht der Guard, oder braucht es
Container/VM mit Network-Policy; (3) **Owner und Freigabe** — wer liest die
Shadow-Vorschläge und wer schaltet Writes frei. Ohne diese drei bleiben R2, R3
und R10 offen.

**Was bewusst nicht im Risiko steckt:** autonome Merges, Deploys oder Rollbacks.
Die sind per Design ausgeschlossen (Regel, Shadow Mode, fehlende Rechte) — ein
Restrisiko entsteht dort nur, wenn eine Organisation diese Grenze selbst aufweicht.

---

## 9. Was die Organisation bereitstellen muss

- [ ] **Modell-Entscheidung**: Provider + Region + AVV, oder lokal (opencode + Ollama/vLLM)
- [ ] **JIRA-Zugang**: Cloud-OAuth oder DC-PAT; Scopes auf Lesen + Kommentieren/Transition beschränken
- [ ] **Stage-only-Zugang**, dedizierte Test-User je Rolle, **keine** Prod-Credentials
- [ ] **Secret-Storage**: Keychain oder Vault, nicht `.env` im Repo
- [ ] **Pilotprojekt** benennen (`/onboard-project`) + 1–2 Tickets
- [ ] **Review-Owner** für die Shadow-Phase (wer liest die Vorschläge?)
- [ ] **Entscheidung Integrationsmodus** (Plugin vs. Integrate) und ob die Version
      gepinnt/gespiegelt wird
- [ ] **Evidenz-Ablage** klären (lokale Platte, kein Sync-Share) + Retention-Fenster
- [ ] Optional: Container/VM als Laufzeitgrenze, wenn der Guard nicht reicht

---

## 10. Empfohlener Pilot (2 Wochen)

1. **Woche 1–2: Shadow Mode** (Default an). Der Agent testet vollständig, schreibt
   aber nichts nach JIRA; Vorschläge landen in `evidence/.../proposed-report.md`.
2. **Kontrolle**: `evidence/.audit/jira-writes.log` muss leer bleiben. Ein Eintrag
   ist ein Bug, keine Geschmacksfrage.
3. **Messgrößen**: Pass-Rate, P0/P1, „wie oft musste ein Mensch routen", Learnings
   pro Run, Zeit pro Ticket.
4. **Erst danach** Write-Freigabe (`Shadow mode: off`, menschlich) — projektweise,
   nicht global.

---

## 11. Fakten auf einen Blick

| | |
|---|---|
| Version / Status | 0.28.0, Alpha (APIs können sich ändern) |
| Lizenz | Apache-2.0; vendored Skills MIT (Herkunft dokumentiert) |
| Repo | öffentlich, vollständig auditierbar, keine Obfuskation |
| Sprachen | Markdown, Bash, Python, TypeScript (opencode-Plugin) |
| Telemetrie / Lizenz-Check | keine |
| Server / Konto | keins |
| Standard-MCP | `playwright` (lokal), `atlassian` (Cloud-Remote oder DC self-hosted) |
| Schreibzugriffe auf JIRA | standardmäßig aus (Shadow Mode), auditierbar |
| Produktion | ausgeschlossen (Regel + Projektdatei) |
| Datenablage | lokale Dateien, `evidence/` gitignored |
| CI | grün für opencode 1.19.4 und 2.4.1, Stand 27.11.2026; der Runtime-Plugin-Smoke ist ohne hinterlegten Model-Key ein bewusster Skip, kein Nachweis |

---

## 12. Quellen im Repo (für die Prüfer)

| Thema | Datei |
|---|---|
| Positionierung, Schichten | `README.md`, `docs/architecture.md` |
| Security-Normen + Details | `.claude/rules/core/security.md`, `docs/rules/core/security.md` |
| Guard-Verhalten + Grenzen | `.claude/hooks/pre-tool-guard.sh`, `SECURITY.md` |
| Secret-Flow | `.claude/scripts/qa-secrets.mjs`, `.claude/hooks/resolve-secrets.sh` |
| Evidenz-Policy + Retention | `.claude/rules/core/evidence-policy.md`, `docs/artifact-strategy.md` |
| MCP-Verdrahtung | `.mcp.json`, `opencode/opencode.template.jsonc` |
| Installation + Modi | `install.sh`, `docs/integration.md` |
| Pilot-Erwartungen | `docs/pilot-briefing.md` |
