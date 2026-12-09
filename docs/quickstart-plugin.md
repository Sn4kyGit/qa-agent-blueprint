# Quickstart: plugin on a fresh machine

The no-repo path through the blueprint: you have JIRA tickets and a stage URL to
test — no application code on this machine. The plugin gives you the whole
blueprint; an empty folder becomes your QA home (`projects/`, `memory/`,
`evidence/` live there).

Three ways to wire the plugin. **A** is two CLI commands, **B** gives you a
local checkout you can read, **C** is fully manual. Or skip all of them: open
Claude Code in `~/qa-workspace` and paste *"Set up
https://github.com/Sn4kyGit/qa-agent-blueprint as a plugin in this project —
read its AGENTS.md and follow the runbook."*

## Prerequisites (~10 min)

1. **Node.js LTS (≥ 18)** — nodejs.org or `brew install node`
2. **Claude Code** — the VS Code extension, or `npm install -g @anthropic-ai/claude-code`
3. An **empty working folder** — this guide uses `~/qa-workspace`.

## VS Code walkthrough

VS Code runs Claude Code via the official extension — the plugin setup is
identical to the CLI. What differs is the starting surface:

1. **Install the extension**: open VS Code → Extensions (`Cmd+Shift+X`) → search
   "Claude Code" → install. Or from the terminal: `code --install-extension anthropic.claude-code`.
2. **Open the workspace**: `code ~/qa-workspace` (or File → Open Folder). The
   plugin installs exactly as in Variant A/B/C/D below — run the commands in the
   VS Code integrated terminal (`Ctrl+\`` / `Cmd+\``).
3. **Start Claude Code**: click the Claude icon in the activity bar, or run
   "Claude Code: Open in New Tab" from the command palette (`Cmd+Shift+P`).
   Accept the trust dialog on first open.
4. **Browser mode**: `playwright` MCP spawns a browser — in VS Code the headless
   default works unchanged. For headful (`"headless": false`), the browser
   window opens alongside VS Code, not inside it.
5. **Terminal commands**: anything referencing `claude` CLI (e.g. `claude plugin
   marketplace add …`) runs in the integrated terminal — the same binary the
   extension uses.

No VS Code–specific plugin configuration exists; `.mcp.json`,
`.playwright-mcp.config.json`, and `.env.playwright-secrets` live in the
workspace folder as on any other surface.

## Variant A — npx setup, no clone (recommended)

```bash
mkdir -p ~/qa-workspace && cd ~/qa-workspace
npx qa-agent-blueprint@latest install --mode plugin --target ~/qa-workspace --yes
```

Or be walked through it: `npx qa-agent-blueprint@latest setup`. No clone
needed: the npm package bundles the installer, copies its payload to
`~/.qa-agent-blueprint/` and registers the plugin from that local directory.

## Variant B — marketplace CLI, no clone

```bash
mkdir -p ~/qa-workspace && cd ~/qa-workspace
claude plugin marketplace add Sn4kyGit/qa-agent-blueprint
claude plugin install --scope project qa-agent-blueprint@qa-agent-blueprint-marketplace
```

`--scope project` enables the plugin only in `~/qa-workspace` (writes one key
into `.claude/settings.json` there). Restart Claude Code and accept the trust
dialog.

## Variant C — with clone, installer does the wiring

```bash
git clone https://github.com/Sn4kyGit/qa-agent-blueprint.git ~/qa-blueprint
mkdir -p ~/qa-workspace
~/qa-blueprint/install.sh --mode plugin --target ~/qa-workspace --yes
```

Prefer being walked through it? Drop the flags and let the **guided wizard**
ask one question at a time (mode, JIRA deployment, browser mode, optional
model lanes) and write only after your confirmation:

```bash
~/qa-blueprint/install-wizard.sh --target ~/qa-workspace
```

> **`--yes` does not answer the wizard's preference questions.** It skips the
> wizard and takes the defaults: JIRA Cloud, headless, no model setup. For a
> scripted run with other preferences, pass them explicitly — e.g.
> `--jira datacenter --jira-url https://jira.<firma>.tld --browser headful
> [--model-setup now]`. Details: [integration.md](integration.md#the-guided-wizard).

The installer writes the two settings keys for you, with the **local checkout as
source** — the code you enabled is the code you can read, and updates are a
`git pull` away.

## Variant D — manual, no clone

```bash
mkdir -p ~/qa-workspace/.claude
```

Create `~/qa-workspace/.claude/settings.json` with exactly these two keys:

```json
{
  "extraKnownMarketplaces": {
    "qa-agent-blueprint": {
      "source": { "source": "github", "repo": "Sn4kyGit/qa-agent-blueprint" }
    }
  },
  "enabledPlugins": {
    "qa-agent-blueprint@qa-agent-blueprint-marketplace": true
  }
}
```

Identical result, but pulled from GitHub on every update check instead of a local
checkout you can inspect.

## First session (~10 min)

*(Updating an existing install instead? `claude plugin marketplace update
qa-agent-blueprint-marketplace && claude plugin update --scope project
qa-agent-blueprint`, then restart — see `CHANGELOG.md` for what changed.)*

1. Open `~/qa-workspace` in VS Code, start Claude Code, **accept the trust dialog**.
2. The plugin's SessionStart hook bootstraps `projects/`, `memory/`, `evidence/`
   and a `.env.playwright-secrets` placeholder, and injects the router.
3. **JIRA auth — depends on the deployment:**
   - **Cloud**: `/mcp` → authorize **atlassian** (OAuth, opens the browser).
   - **Data Center (self-hosted)**: no OAuth. Replace the plugin's `atlassian`
     entry in `~/qa-workspace/.mcp.json` (name stays `atlassian`):
     ```json
     "atlassian": {
       "command": "uvx",
       "args": ["mcp-atlassian==0.23.1"],
       "env": { "JIRA_URL": "https://jira.<firma>.tld" }
     }
     ```
     and create a Personal Access Token in JIRA. Preferred storage (macOS):
     the login keychain, service `JIRA_PAT_<jira-host>` —
     `security add-generic-password -s JIRA_PAT_jira.<firma>.tld -a jira -w`
     (prompts for the token). The plugin's session-start hook resolves it into
     the session, so the token lives in **no** file and no shell export.
     Fallback (CI, non-macOS): `export JIRA_PERSONAL_TOKEN=...`. Either way the
     token goes **never** into `.mcp.json`, the repo, or chat. Requires `uv`
     (`brew install uv`; pulls
     [`sooperset/mcp-atlassian`](https://github.com/sooperset/mcp-atlassian),
     Jira DC v8.14+).
4. Verify: `claude mcp list` shows `playwright` and `atlassian`.
5. Fill `.env.playwright-secrets` with the test-user passwords (`KEY=value`).
   Values are masked in every tool response; the file is gitignored.

### If Playwright/Atlassian MCP are already configured on this machine

The blueprint uses whatever is configured — but avoid **duplicates** (your own
entry *and* the plugin's = two server processes; a project `.mcp.json` does not
override a plugin-provided server), and check one security detail:
the blueprint's playwright server runs with `--secrets .env.playwright-secrets`
(passwords masked) and `--output-dir evidence/.mcp-out` (artifacts land in
evidence). An older
hand-rolled playwright config almost certainly lacks these flags, which means
**passwords would appear unmasked in the transcript**. The SessionStart hook
scans for exactly this and prints a WARNING — if you see it, either remove your
own entry (the plugin provides both servers) or add the flags. Headless vs.
headful and profile isolation are NOT part of that check — they are your
preference, set in `.playwright-mcp.config.json` (seeded on first session
start; applies after a restart).

## Onboarding (~30–60 min)

```
/onboard-project
```

Have ready (the full "who knows what" table is in
[pilot-briefing.md](pilot-briefing.md) — read it once, it saves an hour):

- **JIRA project key** (the ticket prefix, e.g. `SHOP`)
- **Stage URL** and how to tell the deployed version (a `/api/version` endpoint,
  a footer stamp — or "none", a valid answer)
- **Test users**: role + the key name you used in `.env.playwright-secrets`
  (references only — never passwords)
- "Deploy: manual", "Test suite: none yet" (`/scaffold-suite` creates one later),
  "MR process / pipelines: none" — all valid answers for a website-only setup
- Gotchas: caches, feature flags, sandbox limits

Transition names and the priority scheme are fetched from JIRA automatically —
that is why step 3 of the first session comes first.

## First test

```
/test-ticket <KEY-123>
```

Shadow mode is **on by default**: the agent tests fully, produces evidence, and
composes the exact JIRA comment — but posts nothing. The proposal lands in
`evidence/<KEY>/<TICKET>/<ts>/proposed-report.md` for you to review. Grant write
access only after a couple of weeks of reviewed proposals: `Shadow mode: off` in
the project file.

After the first runs, `/skill-review` reports which skills the sessions
actually used (`used`) and for which no `skills_used` data exists (`unknown` —
never "unused"), and can propose a skill profile (`full`/`standard`/`minimal`/
`custom`) as a dry-run. Applying is explicit-confirmation-only and
**integrate-only** — the plugin never deactivates skills.

## What is different without an app repo

Documented behavior, not bugs:

- `failure-analysis` has no code diffs to consult → lands on `undetermined`
  more often at first; run history improves it
- `/deploy-to-stage` reports BLOCKED with "manual" — that is the preflight
  working, not failing
- Quality gates come from `/qa-report` numbers instead of CI pipelines
