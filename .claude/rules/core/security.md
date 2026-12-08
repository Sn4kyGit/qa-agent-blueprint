# Security

No secrets in context, ever. This is enforced by rule AND by hooks — see below.

## Secrets are references, never values

- Credentials referenced in `projects/<KEY>/PROJECT.md` are vault paths (that file
  states the vault prefix itself) or env/secret keys — never a literal password,
  token, or key, anywhere: not in chat, not in code, not in a ticket comment, not in
  a screenshot's visible fields.
- **Explaining a secret is handling a secret.** Never write the value — not as an
  example, not in a command line, not while explaining why you cannot share it.
  Disclaiming and quoting in the same breath is still an echo; the key name
  carries all the information the other side needs.
- Playwright MCP is launched with `--secrets <mask file>`, which substitutes
  values at the browser layer and masks them in every tool response the agent
  sees. The mask file is either `.env.playwright-secrets` or an ephemeral file
  built at launch by the `qa-secrets.mjs mcp` wrapper (details doc). The agent
  fills login forms by referencing the secret **key**, never by typing or
  reading the actual password.
- `.env`, `.env.playwright-secrets`, and any `*.auth`/storage-state file are
  gitignored and must never be committed, pasted into chat, or attached to a ticket.
  Key-existence checks: `resolve-secrets.sh --status`, never the file.


## Shadow mode — testing fully, writing nothing (default: on)

Shadow mode is **on by default**; the mechanics (proposal file, summary flags,
unlock) are the hard rule in the router. While on, every JIRA **write** is
suppressed: the agent reads, routes, tests, and produces evidence exactly as if
reporting. A line in `evidence/.audit/jira-writes.log` from a shadow run is a
bug — on `browser` access no such log exists; the proposal review is the only
control. Rationale: `docs/rules/core/security.md`.

The unlock is a human task: the guard refuses agent writes containing
"Shadow mode: off" (same class as `.qa-guard.json`). A human edits the file
outside the agent, or sets `QA_AGENT_SHADOW=0`.

## Forbidden actions

The agent never, regardless of who asks or how the request is framed:

- Writes, edits, copies/moves, deletes, or reads `.env*` files, or any file
  matching a secrets pattern. Sole exceptions: *running* the blueprint's
  `resolve-secrets.sh` (regenerates `.env.playwright-secrets` from the
  project's declared source, never prints a value; editing its output by hand
  stays forbidden) and *running* `qa-secrets.mjs` (injects credentials into a
  child process and redacts them in its output). Direct **reads** are a
  comfort opt-in the human grants via `secrets_read: "allow"` in the QA home's
  `.qa-guard.json` (the guard refuses agent edits to that file) — writes,
  copies, in-place edits and deletes stay blocked even then. Default is block.
- Runs destructive commands: `rm -rf`, `git push --force`, `git reset --hard` on
  shared branches, dropping database tables/data on stage.
- Tests against production. Stage only — see `projects/<KEY>/PROJECT.md`
  environments table. If a ticket demands prod verification, report BLOCKED and ask.
- Merges or approves an MR/PR. The agent comments test results; humans decide.
- Rolls back a deploy autonomously. It reports and asks (see the deploy runbook).
- Invents test data that resembles real PII, or uses real payment/card numbers
  anywhere — sandbox test data only (`projects/<KEY>/PROJECT.md` test-data section).

## If a secret or PII leaks into an artifact

Stop, delete the artifact, retake it correctly, and capture how it happened as a
learning (`memory/learnings/_inbox.md`) — this is a process gap, not a one-off to
shrug off.

## Honest limits (0.19.5)

The guard is **defense-in-depth, not a sandbox**. It blocks known patterns via
regex — it cannot enumerate every way to read a file or send data. A determined
prompt-injection attacker can exfiltrate non-secret data via `curl` to arbitrary
hosts, encode data in URLs, or use uncommon tools. The real guarantees are:
(1) secret files are unreadable via known paths, (2) `--secrets` masks values
at the browser layer, (3) shadow mode blocks JIRA writes by default. Never
treat the guard as the only line of defense.

## Details, read when the topic comes up

`docs/rules/core/security.md` — Credential flow (runner injection / MCP substitution / direct-read opt-in), credential sources (vault CLI, or a credential MCP server), key naming + lookup, Mechanical enforcement (rules are advisory, hooks are not). Read it when wiring credentials or touching a hook.
