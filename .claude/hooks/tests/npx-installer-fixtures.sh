#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright (c) 2026 Sn4kyGit
#
# Fixture battery for bin/qa-blueprint.mjs (the npm/npx wrapper):
#
#   - --help / --version surface
#   - install passthrough to install.sh (argv contract)
#   - setup / install --guided / install --non-interactive route to install-wizard.sh
#   - uninstall routing (engine modes vs. plugin rollback)
#   - stable payload copy for ephemeral package locations (npx cache simulation)
#   - doctor report
#
# All cases run against stub payloads via QA_BLUEPRINT_ROOT or an ephemeral
# package copy — never against the real ~/.qa-agent-blueprint or ~/.claude.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
BIN="$REPO/bin/qa-blueprint.mjs"
[ -f "$BIN" ] || { echo "bin/qa-blueprint.mjs not found at $BIN" >&2; exit 1; }
command -v node >/dev/null 2>&1 || { echo "node required" >&2; exit 1; }

WORK="$(mktemp -d)"
if [ "${QA_KEEP:-0}" = "1" ]; then
  printf 'work dir kept: %s\n' "$WORK"
else
  trap 'rm -rf "$WORK"' EXIT
fi

FAILS=0
ok()   { printf 'ok    %s\n' "$1"; }
fail() { FAILS=$((FAILS + 1)); printf 'FAIL  %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }

# Stub payload: install.sh + install-wizard.sh log how they were invoked.
make_stub() {
  local dir="$1"
  mkdir -p "$dir/.claude-plugin"
  printf '{ "version": "0.0.0-fixture" }\n' > "$dir/.claude-plugin/plugin.json"
  cat > "$dir/install.sh" <<'EOF'
#!/usr/bin/env bash
echo "install.sh SCRIPT=$0 ARGV=$*" >> "${STUB_LOG:?}"
EOF
  cat > "$dir/install-wizard.sh" <<'EOF'
#!/usr/bin/env bash
echo "install-wizard.sh SCRIPT=$0 ARGV=$*" >> "${STUB_LOG:?}"
EOF
}

STUB="$WORK/stub"
make_stub "$STUB"
export QA_BLUEPRINT_SKIP_MARKETPLACE=1
export QA_BLUEPRINT_ROOT="$STUB"
LOG="$WORK/stub.log"

# ── 1. help & version ──
if node "$BIN" --help > "$WORK/help.out" 2>&1 && grep -q "setup" "$WORK/help.out" && grep -q "install" "$WORK/help.out"; then
  ok "--help lists commands"
else
  fail "--help lists commands" "$(head -5 "$WORK/help.out")"
fi
PKG_VERSION="$(node -p "require('$REPO/package.json').version")"
if [ "$(node "$BIN" --version)" = "$PKG_VERSION" ]; then
  ok "--version matches package.json ($PKG_VERSION)"
else
  fail "--version matches package.json" "got $(node "$BIN" --version), want $PKG_VERSION"
fi

# ── 2. install passthrough → install.sh with exact argv ──
: > "$LOG"
if STUB_LOG="$LOG" node "$BIN" install --mode plugin --jira cloud --browser headless --yes --target "$WORK/target" > "$WORK/2.out" 2>&1 && \
   grep -q -- "install.sh" "$LOG" && grep -q -- "--mode plugin --jira cloud --browser headless --yes --target $WORK/target" "$LOG"; then
  ok "install passes flags through to install.sh"
else
  fail "install passes flags through to install.sh" "log=$(cat "$LOG") out=$(cat "$WORK/2.out")"
fi

# ── 3. routing: setup / --guided / --non-interactive / wizard flags → install-wizard.sh ──
: > "$LOG"
STUB_LOG="$LOG" node "$BIN" setup --target "$WORK/target" > "$WORK/3a.out" 2>&1
STUB_LOG="$LOG" node "$BIN" install --guided --target "$WORK/target" > "$WORK/3b.out" 2>&1
STUB_LOG="$LOG" node "$BIN" install --non-interactive --target "$WORK/target" > "$WORK/3c.out" 2>&1
STUB_LOG="$LOG" node "$BIN" install --quick --project SHOP --json --target "$WORK/target" > "$WORK/3d.out" 2>&1
STUB_LOG="$LOG" node "$BIN" install --answer-file answers.json --target "$WORK/target" > "$WORK/3e.out" 2>&1
if [ "$(grep -c 'install-wizard.sh' "$LOG")" = "5" ] && \
   ! grep -q -- "--guided" "$LOG" && grep -q -- "--non-interactive" "$LOG" && \
   grep -q -- "--quick --project SHOP --json" "$LOG" && grep -q -- "--answer-file answers.json" "$LOG"; then
  ok "setup/--guided/--non-interactive/wizard flags route to install-wizard.sh (--guided stripped)"
else
  fail "setup/--guided/--non-interactive/wizard-flag routing" "log=$(cat "$LOG")"
fi

# ── 4. uninstall routing ──
: > "$LOG"
STUB_LOG="$LOG" node "$BIN" uninstall --mode opencode --target "$WORK/target" > "$WORK/4a.out" 2>&1
if grep -q -- "install.sh" "$LOG" && grep -q -- "--uninstall --mode opencode" "$LOG"; then
  ok "uninstall --mode opencode → install.sh --uninstall"
else
  fail "uninstall --mode opencode → install.sh --uninstall" "log=$(cat "$LOG")"
fi
if node "$BIN" uninstall > "$WORK/4b.out" 2>&1 && grep -q "claude plugin uninstall" "$WORK/4b.out"; then
  ok "uninstall (plugin) prints rollback commands"
else
  fail "uninstall (plugin) prints rollback commands" "$(cat "$WORK/4b.out")"
fi

# ── 5. unknown command fails clearly ──
if node "$BIN" frobnicate > "$WORK/5.out" 2>&1; then
  fail "unknown command exits non-zero"
elif grep -q "unknown command" "$WORK/5.out"; then
  ok "unknown command exits non-zero with hint"
else
  fail "unknown command exits non-zero with hint" "$(cat "$WORK/5.out")"
fi

# ── 6. stable payload copy for ephemeral package locations ──
PKG="$WORK/pkg"
make_stub "$PKG"
cp "$REPO/package.json" "$PKG/"
mkdir -p "$PKG/bin"
cp "$BIN" "$PKG/bin/"
HOME_DIR="$WORK/home"
: > "$LOG"
if STUB_LOG="$LOG" QA_BLUEPRINT_ROOT= QA_BLUEPRINT_HOME="$HOME_DIR" \
   node "$PKG/bin/qa-blueprint.mjs" install --mode shared --target "$WORK/target" --yes > "$WORK/6.out" 2>&1 && \
   [ -f "$HOME_DIR/install.sh" ] && [ -f "$HOME_DIR/.qa-blueprint-payload" ] && \
   grep -q -- "SCRIPT=$HOME_DIR/install.sh" "$LOG"; then
  ok "ephemeral package → stable copy in QA_BLUEPRINT_HOME (links survive cache eviction)"
else
  fail "ephemeral package → stable copy" "log=$(cat "$LOG") out=$(cat "$WORK/6.out") home=$(ls "$HOME_DIR" 2>/dev/null | head -5)"
fi

# ── 7. safety: non-payload home dir is refused, not deleted ──
CLUTTER="$WORK/clutter"
mkdir -p "$CLUTTER"
echo "user data" > "$CLUTTER/keep-me"
if STUB_LOG="$LOG" QA_BLUEPRINT_ROOT= QA_BLUEPRINT_HOME="$CLUTTER" \
   node "$PKG/bin/qa-blueprint.mjs" install --mode shared --target "$WORK/target" --yes > "$WORK/7.out" 2>&1; then
  fail "refuses to overwrite a non-payload home dir" "expected non-zero exit"
elif [ -f "$CLUTTER/keep-me" ] && grep -q "qa-blueprint-payload" "$WORK/7.out"; then
  ok "refuses to overwrite a non-payload home dir (user data kept)"
else
  fail "refuses to overwrite a non-payload home dir" "keep-me=$(ls "$CLUTTER") out=$(cat "$WORK/7.out")"
fi

# ── 8. doctor ──
if QA_BLUEPRINT_ROOT="$STUB" node "$BIN" doctor > "$WORK/8.out" 2>&1 && \
   grep -q "Node.js" "$WORK/8.out" && grep -q "payload" "$WORK/8.out"; then
  ok "doctor reports prerequisites and payload"
else
  fail "doctor reports prerequisites and payload" "$(cat "$WORK/8.out")"
fi

# ── 9. update degrades gracefully when the claude CLI is missing ──
if env PATH=/usr/bin:/bin QA_BLUEPRINT_ROOT="$STUB" "$(command -v node)" "$BIN" update > "$WORK/9.out" 2>&1 && \
   grep -q "claude CLI not found" "$WORK/9.out" && grep -q "install --mode" "$WORK/9.out"; then
  ok "update degrades gracefully without claude CLI"
else
  fail "update degrades gracefully without claude CLI" "$(cat "$WORK/9.out")"
fi

echo
if [ "$FAILS" -eq 0 ]; then
  echo "all fixtures passed"
else
  echo "$FAILS fixture(s) failed"
fi
exit "$FAILS"
