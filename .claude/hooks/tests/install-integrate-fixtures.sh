#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright (c) 2026 Sn4kyGit

#
# install-integrate-fixtures.sh — end-to-end fixtures for install.sh, run against
# throwaway repos in $TMPDIR: integrate mode (the bulk) and plugin mode (the two
# settings keys it writes).
#
# Why this exists: install.sh is the largest artifact in the blueprint and the only
# one that writes into *other people's* repositories, and its sole safety net used
# to be a human reading a --dry-run. It also namespaces rules and hooks, which means
# it has to rewrite the path references inside every file it copies — and the
# uninstaller has to recognise those rewritten files as its own. Both directions are
# silent when broken: dangling rule paths, or an uninstall that leaves everything
# behind with a WARN.
#
# Usage:  bash .claude/hooks/tests/install-integrate-fixtures.sh
# Exit:   0 = all fixtures pass, otherwise the number of failures.
#
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
INSTALL="$REPO/install.sh"
[ -x "$INSTALL" ] || { echo "install.sh not executable at $INSTALL" >&2; exit 1; }

fails=0
WORK="$(mktemp -d)"
# A binary file inside the blueprint's docs/ tree — integrate must treat it as
# opaque bytes: when comparing for second-run idempotency and when matching for
# uninstall. Regression guard for the UTF-8-decode bug that broke both the
# moment real PDFs lived in docs/ (field report 2026-09-18); untracked working
# artifacts must not be what this suite depends on.
BINFIX="$REPO/docs/.fixture-binary.bin"
printf '\211PNG\r\n\032\n\000\xffd8\377binary-payload' > "$BINFIX"
# QA_KEEP=1 leaves the throwaway repo in place and prints its path — the only sane
# way to inspect what the installer actually wrote when a fixture fails.
if [ "${QA_KEEP:-0}" = "1" ]; then
  echo "work dir kept: $WORK"
  trap 'rm -f "$BINFIX"' EXIT
else
  trap 'rm -f "$BINFIX"; rm -r "$WORK" 2>/dev/null' EXIT
fi

pass() { printf 'ok    %s\n' "$1"; }
fail() { printf 'FAIL  %s\n      %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

assert_file()    { [ -f "$2" ] && pass "$1" || fail "$1" "missing file: $2"; }
assert_no_file() { [ ! -e "$2" ] && pass "$1" || fail "$1" "should not exist: $2"; }
assert_grep()    { grep -qF -- "$3" "$2" 2>/dev/null && pass "$1" || fail "$1" "not found in $2: $3"; }
assert_no_grep() { grep -qF -- "$3" "$2" 2>/dev/null && fail "$1" "should not appear in $2: $3" || pass "$1"; }
assert_quality_hook() {
  python3 - "$2" <<'PY' >/dev/null 2>&1
import json, sys
cfg = json.load(open(sys.argv[1]))
hooks = cfg.get("hooks", {})
commands = [h.get("command", "") for entries in hooks.values() for e in entries for h in e.get("hooks", [])]
sys.exit(0 if set(hooks) == {"SessionStart", "Stop", "PreToolUse", "PostToolUse"} and sum("pre-test-code-scan.sh" in command for command in commands) == 1 else 1)
PY
  if [ $? -eq 0 ]; then pass "$1"; else fail "$1" "quality hook count or hook event inventory differs"; fi
}

# --- a target repo that already has its own ecosystem -------------------------
TARGET="$WORK/host"
mkdir -p "$TARGET/.claude/skills/my-own-skill" "$TARGET/.claude/scripts" "$TARGET/docs"
git -C "$TARGET" init -q . 2>/dev/null
printf '# My project\n\nOwn instructions that must survive.\n' > "$TARGET/CLAUDE.md"
printf 'node_modules/\n' > "$TARGET/.gitignore"
# printf would read a leading '---' as an option, leaving the file empty.
printf '%s\n' '---' 'name: my-own-skill' '---' 'Mine.' > "$TARGET/.claude/skills/my-own-skill/SKILL.md"
printf '# Host docs\n' > "$TARGET/docs/README.md"
printf 'consumer script\n' > "$TARGET/.claude/scripts/consumer-script.py"

echo "== integrate into an existing repo =="
OUT="$("$INSTALL" --mode integrate --target "$TARGET" --yes 2>&1)"
if [ $? -ne 0 ]; then fail "installer exits 0" "$(printf '%s' "$OUT" | tail -3)"; else pass "installer exits 0"; fi

assert_grep    "own CLAUDE.md content kept"      "$TARGET/CLAUDE.md" "Own instructions that must survive."
assert_grep    "managed block appended"          "$TARGET/CLAUDE.md" "qa-agent-blueprint (managed, do not edit)"
assert_file    "backup of CLAUDE.md written"     "$(ls "$TARGET"/CLAUDE.md.bak-* 2>/dev/null | head -1)"
assert_file    "rules namespaced"                "$TARGET/.claude/rules/qa-blueprint/core/product-layer.md"
assert_file    "hooks namespaced"                "$TARGET/.claude/hooks/qa-blueprint/stop-evidence-check.sh"
assert_file    "hook fixtures came along"        "$TARGET/.claude/hooks/qa-blueprint/tests/guard-fixtures.sh"
assert_file    "skills copied"                   "$TARGET/.claude/skills/test-ticket/SKILL.md"
assert_file    "agents copied"                   "$TARGET/.claude/agents/qa-manager.md"
assert_file    "deep lane agent copied"           "$TARGET/.claude/agents/test-executor-deep.md"
assert_file    "context capsule script copied"   "$TARGET/.claude/scripts/context-capsule.py"
assert_file    "action journal script copied"     "$TARGET/.claude/scripts/action-journal.py"
assert_file    "healing script copied"            "$TARGET/.claude/scripts/healing-candidate.py"
assert_file    "quality scanner copied"           "$TARGET/.claude/scripts/qa-test-code-scan.mjs"
assert_file    "evidence validator copied"        "$TARGET/.claude/scripts/validate-evidence.py"
assert_file    "quality hook copied"              "$TARGET/.claude/hooks/qa-blueprint/pre-test-code-scan.sh"
for schema in action-journal-event action-journal-index automation-handoff execution-summary-v2 healing-candidate healing-review run-record-v2; do
  assert_file "schema $schema copied" "$TARGET/.claude/schemas/$schema.schema.json"
done
assert_file    "quality scaffold config copied"   "$TARGET/.claude/skills/scaffold-suite/templates/quality/.qa-test-quality.json"
assert_file    "quality scaffold fixture copied"  "$TARGET/.claude/skills/scaffold-suite/templates/quality/tests/fixtures/test.ts"
assert_file    "journal Playwright fixture copied" "$TARGET/.claude/skills/scaffold-suite/templates/tests/fixtures/action-journal.ts"
assert_file    "journal WDIO fixture copied"      "$TARGET/.claude/skills/scaffold-suite/templates/tests/fixtures/action-journal.wdio.cjs"
assert_file    "action journal docs copied"       "$TARGET/docs/qa-blueprint/pipeline/action-journal.md"
assert_file    "healing docs copied"              "$TARGET/docs/qa-blueprint/pipeline/healing.md"
assert_file    "root notice copied"               "$TARGET/NOTICE"
assert_file    "detailed notices copied"          "$TARGET/.claude/skills/THIRD_PARTY_NOTICES.md"
assert_grep    "own script untouched"            "$TARGET/.claude/scripts/consumer-script.py" "consumer script"
assert_grep    "own skill untouched"             "$TARGET/.claude/skills/my-own-skill/SKILL.md" "Mine."
assert_file    "docs copied, namespaced"         "$TARGET/docs/qa-blueprint/architecture.md"
assert_grep    "host docs untouched"             "$TARGET/docs/README.md" "Host docs"
cmp -s "$BINFIX" "$TARGET/docs/qa-blueprint/.fixture-binary.bin" \
  && pass "binary file copied byte-identical" \
  || fail "binary file copied byte-identical" "cmp differs: $TARGET/docs/qa-blueprint/.fixture-binary.bin"
assert_file    "secrets template created"        "$TARGET/.env.playwright-secrets"
assert_no_file "no dotenv file is invented"      "$TARGET/.env"
assert_quality_hook "quality hook registered once in four existing event types" "$TARGET/.claude/settings.json"

echo
echo "== internal path references were rewritten to the namespace =="
# Without the rewrite pass, every one of these points at a path that does not
# exist in the target repo — the agent loses the detail behind every rule.
assert_grep    "agent points at namespaced rule" "$TARGET/.claude/agents/qa-manager.md" ".claude/rules/qa-blueprint/core/product-layer.md"
assert_no_grep "no un-namespaced rule path left" "$TARGET/.claude/agents/qa-manager.md" ".claude/rules/core/"
assert_grep    "deep lane rule path rewritten" "$TARGET/.claude/agents/test-executor-deep.md" ".claude/rules/qa-blueprint/core/product-layer.md"
assert_no_grep "deep lane has no un-namespaced rule path" "$TARGET/.claude/agents/test-executor-deep.md" ".claude/rules/core/"
assert_grep    "rule cross-ref rewritten"        "$TARGET/.claude/rules/qa-blueprint/core/evidence-policy.md" ".claude/rules/qa-blueprint/core/product-layer.md"
assert_grep    "docs ref rewritten"              "$TARGET/.claude/skills/test-ticket/SKILL.md" "docs/qa-blueprint/pipeline/01-intake.md"
# And every rewritten target must actually be there.
MISSING_REFS=0
while IFS= read -r ref; do
  [ -e "$TARGET/$ref" ] || { MISSING_REFS=$((MISSING_REFS + 1)); echo "      dangling: $ref"; }
done < <(grep -rhoE '\.claude/(rules|hooks)/qa-blueprint/[a-zA-Z0-9_./-]+\.(md|sh)' \
           "$TARGET/.claude/agents" "$TARGET/.claude/rules" 2>/dev/null | sort -u)
[ "$MISSING_REFS" -eq 0 ] && pass "no dangling namespaced references" \
  || fail "no dangling namespaced references" "$MISSING_REFS reference(s) point at nothing"

echo
echo "== the copied hooks still pass their own fixtures in the target =="
if (cd "$TARGET" && bash .claude/hooks/qa-blueprint/tests/guard-fixtures.sh >/dev/null 2>&1); then
  pass "guard fixtures pass after integration"
else
  fail "guard fixtures pass after integration" "the copied guard behaves differently"
fi
if (cd "$TARGET" && QA_CAPSULE_SCRIPT="$TARGET/.claude/scripts/context-capsule.py" bash .claude/hooks/qa-blueprint/tests/context-capsule-fixtures.sh >/dev/null 2>&1); then
  pass "context capsule fixtures pass against integrated script"
else
  fail "context capsule fixtures pass against integrated script" "the integrated context-capsule.py behaves differently"
fi

echo
echo "== second run is idempotent =="
OUT2="$("$INSTALL" --mode integrate --target "$TARGET" --yes 2>&1)"
if printf '%s' "$OUT2" | grep -q "collision"; then
  fail "no collisions on re-run" "$(printf '%s' "$OUT2" | grep collision | head -2)"
else
  pass "no collisions on re-run"
fi
BLOCKS="$(grep -c "qa-agent-blueprint (managed, do not edit)" "$TARGET/CLAUDE.md")"
[ "$BLOCKS" = "1" ] && pass "managed block not duplicated" || fail "managed block not duplicated" "found $BLOCKS"
assert_quality_hook "integrate re-run does not duplicate quality hook" "$TARGET/.claude/settings.json"

echo
echo "== install ownership state (.qa-blueprint-install.json, schema_version 2) =="
# ECC adoption WS-C (docs/ecc-adoption-plan-2026-12-08.md): install.sh records
# WHAT it wrote (operations[] on the H18 version stamp), so --uninstall/--move/
# agentswitch reverse exactly that instead of pattern-matching the filesystem.
STATE="$TARGET/.qa-blueprint-install.json"
assert_file "integrate writes install state" "$STATE"
if [ -f "$STATE" ]; then
  python3 - "$STATE" <<'PY' >/dev/null 2>&1
import json, sys
st = json.load(open(sys.argv[1]))
assert st.get("schema_version") == 2, "schema_version"
assert st.get("mode") == "integrate", f"mode={st.get('mode')}"
assert st.get("blueprint_version"), "blueprint_version"
ops = st.get("operations")
assert isinstance(ops, list) and ops, "operations empty"
actions = {op.get("action") for op in ops}
assert {"copy", "merge", "seed"} <= actions, f"actions={actions}"
for op in ops:
    assert isinstance(op.get("path"), str) and op.get("path"), "op without path"
PY
  [ $? -eq 0 ] && pass "install state records copy/merge/seed operations" \
    || fail "install state records copy/merge/seed operations" "schema or operations[] shape unexpected"
fi
OUT2S="$("$INSTALL" --mode integrate --target "$TARGET" --yes 2>&1)"
if [ -f "$STATE" ] && python3 -c "
import json, sys
st = json.load(open('$STATE'))
sys.exit(0 if st.get('operations') else 1)
" 2>/dev/null; then
  pass "state file survives re-run as valid JSON with operations"
else
  fail "state file survives re-run as valid JSON with operations" "missing or unparseable after second install"
fi

echo
echo "== uninstall removes what it added, keeps what is yours =="
OUT3="$("$INSTALL" --mode integrate --target "$TARGET" --uninstall --yes 2>&1)"
assert_grep    "own CLAUDE.md content survives"  "$TARGET/CLAUDE.md" "Own instructions that must survive."
assert_no_grep "managed block gone"              "$TARGET/CLAUDE.md" "qa-agent-blueprint (managed, do not edit)"
assert_no_file "namespaced rules removed"        "$TARGET/.claude/rules/qa-blueprint/core/product-layer.md"
assert_no_file "namespaced hooks removed"        "$TARGET/.claude/hooks/qa-blueprint/stop-evidence-check.sh"
assert_no_file "blueprint skill removed"         "$TARGET/.claude/skills/test-ticket/SKILL.md"
assert_no_file "context capsule script removed"  "$TARGET/.claude/scripts/context-capsule.py"
assert_no_file "schemas removed"                  "$TARGET/.claude/schemas/action-journal-event.schema.json"
assert_no_file "root notice removed"              "$TARGET/NOTICE"
assert_no_file "detailed notices removed"         "$TARGET/.claude/skills/THIRD_PARTY_NOTICES.md"
assert_grep    "own script survives uninstall"   "$TARGET/.claude/scripts/consumer-script.py" "consumer script"
assert_no_file "namespaced docs removed"         "$TARGET/docs/qa-blueprint/architecture.md"
assert_no_file "install state cleared on uninstall" "$STATE"
assert_grep    "own skill still there"           "$TARGET/.claude/skills/my-own-skill/SKILL.md" "Mine."
assert_grep    "host docs still there"           "$TARGET/docs/README.md" "Host docs"

echo
echo "== plugin mode wires the two keys instead of printing homework =="
PTARGET="$WORK/plugin-host"
mkdir -p "$PTARGET/.claude"
printf '%s\n' '{' '  "permissions": {' '    "allow": ["Bash(ls:*)"]' '  }' '}' > "$PTARGET/.claude/settings.json"
"$INSTALL" --mode plugin --target "$PTARGET" --yes >/dev/null 2>&1
SET="$PTARGET/.claude/settings.json"
assert_grep    "marketplace registered"       "$SET" "extraKnownMarketplaces"
assert_grep    "plugin enabled"               "$SET" "qa-agent-blueprint@qa-agent-blueprint-marketplace"
assert_grep    "existing permissions kept"    "$SET" "Bash(ls:*)"
assert_file    "plugin writes install state"  "$PTARGET/.qa-blueprint-install.json"
assert_no_file "nothing copied in plugin mode" "$PTARGET/.claude/rules"
assert_no_file "no skills copied either"       "$PTARGET/.claude/skills"
for path in NOTICE .claude/skills/THIRD_PARTY_NOTICES.md .claude/schemas/execution-summary-v2.schema.json .claude/schemas/action-journal-event.schema.json .claude/scripts/action-journal.py .claude/scripts/healing-candidate.py .claude/scripts/qa-test-code-scan.mjs .claude/scripts/validate-evidence.py .claude/hooks/pre-test-code-scan.sh .claude/skills/scaffold-suite/templates/quality/tests/fixtures/test.ts docs/pipeline/action-journal.md docs/pipeline/healing.md; do
  assert_file "plugin distribution includes $path" "$REPO/$path"
done
assert_quality_hook "plugin quality hook registered once in four existing event types" "$REPO/hooks/hooks.json"
if python3 -c "import json,sys; json.load(open('$SET'))" 2>/dev/null; then
  pass "settings.json still valid JSON"
else
  fail "settings.json still valid JSON" "the merge produced invalid JSON"
fi
# Re-run must not duplicate keys or rewrite the file.
BEFORE="$(cat "$SET")"
"$INSTALL" --mode plugin --target "$PTARGET" --yes >/dev/null 2>&1
[ "$BEFORE" = "$(cat "$SET")" ] && pass "plugin re-run changes nothing" \
  || fail "plugin re-run changes nothing" "settings.json was rewritten on the second run"

echo
echo "== integrate upgrade: a NEW matcher for an already-installed hook is appended, not skipped =="
# 0.6.6 added a second PreToolUse entry for pre-tool-guard.sh (the preflight
# gate's MCP matcher). Command-keyed dedup would have skipped it on every
# upgrade, silently leaving integrate consumers without the gate — the merge
# now dedups by (matcher, command). Simulate a pre-0.6.6 install: the two old
# PreToolUse entries, namespaced exactly as the installer writes them.
UTARGET="$WORK/upgrade-host"
mkdir -p "$UTARGET/.claude/schemas"
printf 'consumer notice\n' > "$UTARGET/NOTICE"
printf 'consumer schema\n' > "$UTARGET/.claude/schemas/action-journal-event.schema.json"
cp "$UTARGET/NOTICE" "$WORK/upgrade-notice-before"
cp "$UTARGET/.claude/schemas/action-journal-event.schema.json" "$WORK/upgrade-schema-before"
cat > "$UTARGET/.claude/settings.json" <<'EOF'
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash|Write|Edit|MultiEdit|NotebookEdit",
        "hooks": [{"type": "command", "command": "${CLAUDE_PROJECT_DIR}/.claude/hooks/qa-blueprint/pre-tool-guard.sh"}]
      },
      {
        "matcher": "mcp__.*atlassian__.*(create|edit|add|transition|update|delete).*",
        "hooks": [{"type": "command", "command": "${CLAUDE_PROJECT_DIR}/.claude/hooks/qa-blueprint/pre-tool-guard.sh"}]
      }
    ]
  }
}
EOF
"$INSTALL" --mode integrate --target "$UTARGET" --yes >/dev/null 2>&1
USET="$UTARGET/.claude/settings.json"
assert_quality_hook "upgrade adds quality hook once without new event types" "$USET"
assert_file "upgrade adds schemas beside consumer files" "$UTARGET/.claude/schemas/healing-review.schema.json"
assert_file "NOTICE collision gets blueprint fallback" "$UTARGET/NOTICE.qa-agent-blueprint"
cmp -s "$UTARGET/NOTICE" "$WORK/upgrade-notice-before" && pass "consumer NOTICE survives upgrade" || fail "consumer NOTICE survives upgrade"
cmp -s "$UTARGET/.claude/schemas/action-journal-event.schema.json" "$WORK/upgrade-schema-before" && pass "consumer schema survives upgrade" || fail "consumer schema survives upgrade"
assert_grep "preflight matcher appended" "$USET" 'mcp__.*(playwright|atlassian)__.*'
# … exactly once, and a re-run does not duplicate it
COUNT="$(grep -cF 'mcp__.*(playwright|atlassian)__.*' "$USET")"
[ "$COUNT" = "1" ] && pass "preflight matcher present exactly once" \
  || fail "preflight matcher present exactly once" "grep count=$COUNT"
"$INSTALL" --mode integrate --target "$UTARGET" --yes >/dev/null 2>&1
COUNT="$(grep -cF 'mcp__.*(playwright|atlassian)__.*' "$USET")"
[ "$COUNT" = "1" ] && pass "upgrade re-run does not duplicate the matcher" \
  || fail "upgrade re-run does not duplicate the matcher" "grep count=$COUNT after re-run"
assert_quality_hook "upgrade re-run does not duplicate quality hook" "$USET"
cmp -s "$UTARGET/NOTICE" "$WORK/upgrade-notice-before" && pass "upgrade re-run keeps consumer NOTICE" || fail "upgrade re-run keeps consumer NOTICE"
cmp -s "$UTARGET/.claude/schemas/action-journal-event.schema.json" "$WORK/upgrade-schema-before" && pass "upgrade re-run keeps consumer schema" || fail "upgrade re-run keeps consumer schema"

echo
echo "== MCP merge: playwright contract flags are adopted, preferences are not forced =="
MTARGET="$WORK/mcp-host"
mkdir -p "$MTARGET"
git -C "$MTARGET" init -q . 2>/dev/null
# Existing .mcp.json: playwright WITHOUT the contract flags, an identical
# atlassian, and an own server that must survive untouched.
printf '%s\n' '{' '  "mcpServers": {' '    "playwright": {"command": "npx", "args": ["@playwright/mcp@latest"]},' '    "atlassian": {"type": "http", "url": "https://mcp.atlassian.com/v2/mcp"},' '    "mine": {"command": "my-server"}' '  }' '}' > "$MTARGET/.mcp.json"
OUTM="$("$INSTALL" --mode integrate --target "$MTARGET" --yes 2>&1)"
printf '%s' "$OUTM" | grep -q "additively upgraded 'playwright'" \
  && pass "playwright contract flags upgraded additively" \
  || fail "playwright contract flags upgraded additively" "$(printf '%s' "$OUTM" | grep mcp)"
assert_grep "secrets flag present after merge" "$MTARGET/.mcp.json" '"--secrets"'
assert_grep "output-dir present after merge" "$MTARGET/.mcp.json" '"--output-dir"'
assert_grep "config file wired after merge" "$MTARGET/.mcp.json" '".playwright-mcp.config.json"'
# --isolated/--headless moved out of the CLI args into the consumer-owned
# preference file — the merged server must not carry them anymore.
if grep -q '"--isolated"' "$MTARGET/.mcp.json"; then
  fail "isolated moved to the preference file" '"--isolated" still in .mcp.json args'
else
  pass "isolated moved to the preference file"
fi
assert_file "browser preference file seeded" "$MTARGET/.playwright-mcp.config.json"
python3 -c 'import json,sys; sys.exit(0 if json.load(open(sys.argv[1])).get("console",{}).get("level") == "warning" else 1)' "$MTARGET/.playwright-mcp.config.json" \
  && pass "installer browser seed sets console warning" \
  || fail "installer browser seed sets console warning"
assert_grep  "own server untouched"             "$MTARGET/.mcp.json" '"my-server"'
printf '%s' "$OUTM" | grep -q "atlassian' already configured (identical)" \
  && pass "identical atlassian is SKIPPED, not WARN" \
  || fail "identical atlassian is SKIPPED, not WARN" "$(printf '%s' "$OUTM" | grep atlassian)"

# …but the legacy ?tools=all URL (pre-0.10.0 default) is a contract violation:
# the flat tool list inflates every session. Differing ONLY by that query →
# auto-upgraded, not just warned about.
QAURL="$WORK/mcp-toolsall"
mkdir -p "$QAURL"
git -C "$QAURL" init -q . 2>/dev/null
printf '%s\n' '{' '  "mcpServers": {' '    "atlassian": {"type": "http", "url": "https://mcp.atlassian.com/v2/mcp?tools=all"}' '  }' '}' > "$QAURL/.mcp.json"
OUTQ="$("$INSTALL" --mode integrate --target "$QAURL" --yes 2>&1)"
printf '%s' "$OUTQ" | grep -q "upgraded 'atlassian'" \
  && pass "?tools=all atlassian is upgraded" \
  || fail "?tools=all atlassian is upgraded" "$(printf '%s' "$OUTQ" | grep atlassian)"
if grep -q 'tools=all' "$QAURL/.mcp.json"; then
  fail "?tools=all gone after upgrade" "query string still in .mcp.json"
else
  pass "?tools=all gone after upgrade"
fi

# A headful user config that carries the CONTRACT flags (secrets + output-dir)
# but no --headless/--isolated must be KEPT — preferences are not a reason to
# overwrite someone's setup (this was the v0.2.0 behavior: we clobbered it).
KEEP="$WORK/mcp-headful"
mkdir -p "$KEEP"
git -C "$KEEP" init -q . 2>/dev/null
printf '%s\n' '{' '  "mcpServers": {' '    "playwright": {"command": "npx", "args": ["@playwright/mcp@latest", "--channel", "firefox", "--config", ".playwright-mcp.config.json", "--secrets", ".env.playwright-secrets", "--output-dir", "evidence/.mcp-out", "--image-responses", "omit"]}' '  }' '}' > "$KEEP/.mcp.json"
OUTK="$("$INSTALL" --mode integrate --target "$KEEP" --yes 2>&1)"
printf '%s' "$OUTK" | grep -q "kept existing 'playwright'" \
  && pass "headful config with contract flags is kept" \
  || fail "headful config with contract flags is kept" "$(printf '%s' "$OUTK" | grep mcp)"
if grep -q '"--headless"' "$KEEP/.mcp.json"; then
  fail "kept config not rewritten" '"--headless" was forced into the kept config'
else
  pass "kept config not rewritten"
fi

# A playwright entry launched through the qa-secrets wrapper is a deliberate
# consumer setup and satisfies the secrets contract by construction — missing
# forwarded contract flags are added without replacing the wrapper or its secrets.
WRAP="$WORK/mcp-wrapper"
mkdir -p "$WRAP"
git -C "$WRAP" init -q . 2>/dev/null
printf '%s\n' '{' '  "mcpServers": {' '    "playwright": {"command": "node", "args": [".claude/scripts/qa-secrets.mjs", "mcp", "STAGE_PASSWORD", "--", "npx", "@playwright/mcp@latest"]}' '  }' '}' > "$WRAP/.mcp.json"
OUTW="$("$INSTALL" --mode integrate --target "$WRAP" --yes 2>&1)"
printf '%s' "$OUTW" | grep -q "additively upgraded 'playwright'" \
  && pass "qa-secrets wrapper entry upgraded additively" \
  || fail "qa-secrets wrapper entry upgraded additively" "$(printf '%s' "$OUTW" | grep mcp)"
assert_grep "wrapper entry not rewritten" "$WRAP/.mcp.json" 'qa-secrets.mjs'
assert_grep "wrapper receives output-dir" "$WRAP/.mcp.json" '"--output-dir"'
assert_grep "wrapper receives image omission" "$WRAP/.mcp.json" '"--image-responses"'
assert_no_grep "wrapper secrets source is not replaced" "$WRAP/.mcp.json" '"--secrets"'

CUSTOM="$WORK/mcp-pre-010-custom"
mkdir -p "$CUSTOM"
git -C "$CUSTOM" init -q . 2>/dev/null
printf '%s\n' '{' '  "mcpServers": {' '    "playwright": {"command": "custom-pw", "args": ["serve", "--channel", "firefox", "--secrets", "vault.env", "--output-dir", "evidence/custom"]}' '  }' '}' > "$CUSTOM/.mcp.json"
printf '%s' '{"browser":{"isolated":false,"launchOptions":{"headless":false}}}' > "$CUSTOM/.playwright-mcp.config.json"
OUTC="$("$INSTALL" --mode integrate --target "$CUSTOM" --yes 2>&1)"
assert_grep "pre-0.10 custom command preserved" "$CUSTOM/.mcp.json" '"custom-pw"'
assert_grep "pre-0.10 custom channel preserved" "$CUSTOM/.mcp.json" '"firefox"'
assert_grep "pre-0.10 custom secrets source preserved" "$CUSTOM/.mcp.json" '"vault.env"'
assert_grep "pre-0.10 custom output-dir preserved" "$CUSTOM/.mcp.json" '"evidence/custom"'
assert_grep "pre-0.10 missing config added" "$CUSTOM/.mcp.json" '"--config"'
assert_grep "pre-0.10 missing image omission added" "$CUSTOM/.mcp.json" '"--image-responses"'
assert_grep "custom browser preferences untouched" "$CUSTOM/.playwright-mcp.config.json" '"headless":false'
printf '%s' "$OUTC" | grep -q "console.level is not warning" \
  && pass "existing browser config gets a concrete console warning" \
  || fail "existing browser config gets a concrete console warning" "$(printf '%s' "$OUTC" | grep playwright-mcp)"

TRAV="$WORK/mcp-output-traversal"
mkdir -p "$TRAV"
git -C "$TRAV" init -q . 2>/dev/null
printf '%s' '{"mcpServers":{"playwright":{"command":"npx","args":["@playwright/mcp@latest","--config",".playwright-mcp.config.json","--secrets",".env.playwright-secrets","--output-dir","evidence/../outside","--image-responses","omit"]}}}' > "$TRAV/.mcp.json"
"$INSTALL" --mode integrate --target "$TRAV" --yes >/dev/null 2>&1
assert_grep "traversal output-dir corrected to evidence" "$TRAV/.mcp.json" '"evidence/.mcp-out"'
assert_no_grep "traversal output-dir removed" "$TRAV/.mcp.json" 'evidence/../outside'

REMOTE="$WORK/mcp-remote"
mkdir -p "$REMOTE"
printf '%s' '{"mcpServers":{"playwright":{"type":"http","url":"https://pw.example.invalid/mcp"}}}' > "$REMOTE/.mcp.json"
"$INSTALL" --mode integrate --target "$REMOTE" --yes >/dev/null 2>&1
assert_grep "remote playwright URL preserved" "$REMOTE/.mcp.json" 'https://pw.example.invalid/mcp'
assert_no_grep "remote playwright not replaced by a local command" "$REMOTE/.mcp.json" '"command"'

python3 - "$REPO/.claude/settings.json" <<'PY'
import json, sys
rules = json.load(open(sys.argv[1]))["permissions"]["deny"]
required = {"Read(**/evidence/.mcp-out/**)", "Read(**/evidence/**/*.png)", "Read(**/evidence/**/*.zip)", "Read(**/evidence/**/*.har)"}
forbidden = {"Read(evidence/**)", "Read(**/evidence/**)", "Read(**/evidence/**/screenshots/**)", "Read(**/evidence/**/traces/**)", "Read(**/evidence/**/videos/**)"}
sys.exit(0 if required <= set(rules) and not forbidden & set(rules) and not any("execution_summary" in r or r.endswith(".json)") or r.endswith(".md)") for r in rules) else 1)
PY
[ $? -eq 0 ] && pass "Claude evidence denies are raw-artifact only" || fail "Claude evidence denies are raw-artifact only"

echo
echo "== plugin mode reports local MCP duplicates instead of silently doubling =="
PDUP="$WORK/plugin-dupe"
mkdir -p "$PDUP"
printf '%s\n' '{"mcpServers": {' '  "playwright": {"command": "npx", "args": ["@playwright/mcp@latest"]},' '  "atlassian": {"type": "sse", "url": "https://mcp.atlassian.com/v1/sse"}' '}}' > "$PDUP/.mcp.json"
OUTP="$("$INSTALL" --mode plugin --target "$PDUP" --yes 2>&1)"
printf '%s' "$OUTP" | grep -q "dedupe" \
  && pass "plugin mode warns about duplicates" \
  || fail "plugin mode warns about duplicates" "$(printf '%s' "$OUTP" | tail -5)"
printf '%s' "$OUTP" | grep -q "no --secrets flag" \
  && pass "plugin mode flags unmasked playwright" \
  || fail "plugin mode flags unmasked playwright" "$(printf '%s' "$OUTP" | tail -5)"
assert_grep "local entries left in place (report only)" "$PDUP/.mcp.json" '"@playwright/mcp@latest"'

echo
echo "== self-setup: the blueprint repo as its own target (integrate special case) =="
# Dry-run only — this fixture runs against the REAL blueprint repo, so it must
# never write. The assertions check the routing decision, not the side effects.
OUT4="$("$INSTALL" --mode integrate --target "$REPO" --yes --dry-run 2>&1)"
if [ $? -ne 0 ]; then fail "self-setup exits 0" "$(printf '%s' "$OUT4" | tail -3)"; else pass "self-setup exits 0"; fi
printf '%s' "$OUT4" | grep -qF "Self-setup of the blueprint repo" \
  && pass "self-setup branch taken" \
  || fail "self-setup branch taken" "output lacks the self-setup banner"
printf '%s' "$OUT4" | grep -q "managed router block" \
  && fail "no CLAUDE.md merge planned on self" "self-setup planned to append to the router itself" \
  || pass "no CLAUDE.md merge planned on self"
assert_no_grep "own CLAUDE.md carries no managed block" "$REPO/CLAUDE.md" "qa-agent-blueprint (managed, do not edit)"

echo
echo "== --mode standalone is gone =="
OUT5="$("$INSTALL" --mode standalone --target "$TARGET" --yes 2>&1)"
[ $? -ne 0 ] && pass "standalone rejected" || fail "standalone rejected" "installer accepted the removed mode"
printf '%s' "$OUT5" | grep -qF "expected integrate|plugin" \
  && pass "error names the two remaining modes" \
  || fail "error names the two remaining modes" "$(printf '%s' "$OUT5" | tail -1)"

echo
if [ "$fails" -eq 0 ]; then
  echo "all fixtures passed"
else
  echo "$fails fixture(s) failed"
fi
exit "$fails"
