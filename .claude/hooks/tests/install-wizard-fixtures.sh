#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright (c) 2026 Sn4kyGit
#
# Fixture battery for install-wizard.sh (the gum TUI wizard):
#
#   - non-interactive env contract (every documented env var reaches install.sh)
#   - validation of the env contract (clear errors instead of silent defaults)
#   - skill-profile gating (integrate only — plugin/opencode/shared get no dead flags)
#   - gum fallback rendering (text, not flag values) and non-TTY refusal
#   - spinner failure surfacing (install.sh output must be visible on error)
#   - full interactive PTY runs (fallback UI and gum TUI) incl. dry-run preview,
#     skipped model step for plugin, and the post-install checklist
#   - --quick preset run (exactly one question) and target state detection
#   - --answer-file + --json (machine-readable contract for agents) and the
#     install-report.json written into the QA home
#   - clients.txt import (free client count, comments skipped) and --lang en
#
# The gum-rendering path delegates 1:1 to the gum CLI inside thin wrappers; the
# fallbacks and the install.sh argv contract are the regression surface here.
# (The embedded wizard of install.sh itself is covered by
# install-builtin-wizard-fixtures.sh.)
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
WIZ_SRC="$REPO/install-wizard.sh"
[ -f "$WIZ_SRC" ] || { echo "install-wizard.sh not found at $WIZ_SRC" >&2; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "python3 required" >&2; exit 1; }

WORK="$(mktemp -d)"
if [ "${QA_KEEP:-0}" = "1" ]; then
  printf 'work dir kept: %s\n' "$WORK"
else
  trap 'rm -rf "$WORK"' EXIT
fi

ROOT="$WORK/root"
TARGET="$WORK/target"
mkdir -p "$ROOT/.claude-plugin" "$TARGET"
cp "$WIZ_SRC" "$ROOT/"
printf '{ "version": "0.0.0-fixture" }\n' > "$ROOT/.claude-plugin/plugin.json"
cat > "$ROOT/install.sh" <<'EOF'
#!/usr/bin/env bash
if [ "${STUB_FAIL:-0}" = "1" ]; then
  echo "stub says: boom" >&2
  exit 3
fi
echo "RUN SCRIPT=$0 ARGV=$*" >> "${STUB_LOG:?}"
EOF

WIZ="$ROOT/install-wizard.sh"
FAILS=0
ok()   { printf 'ok    %s\n' "$1"; }
fail() { FAILS=$((FAILS + 1)); printf 'FAIL  %s\n' "$1"; [ -n "${2:-}" ] && printf '      %s\n' "$2"; }
resetlog() { : > "$1"; }

# ── 1. non-interactive env contract: every documented var reaches install.sh ──
LOG="$WORK/1.log"; resetlog "$LOG"
STUB_LOG="$LOG" HARNESS_MODE=opencode PROJECT_COUNT=2 PROJECT_NAMES="SHOP,ACME" \
  JIRA_KIND=datacenter JIRA_URL=https://jira.example.com BROWSER_MODE=headful \
  MODEL_SETUP=now MODEL_CHEAP=a/b MODEL_STANDARD=c/d MODEL_DEEP=e/f \
  bash "$WIZ" --target "$TARGET" --non-interactive > "$WORK/1.out" 2>&1
rc=$?
if [ "$rc" -ne 0 ]; then
  fail "env contract runs" "exit $rc: $(cat "$WORK/1.out")"
else
  ok "env contract runs"
fi
missing=""
for want in "--mode opencode" "--jira datacenter" "--jira-url https://jira.example.com" \
            "--browser headful" "--model-setup now" "--cheap a/b" "--standard c/d" "--deep e/f" "--yes"; do
  grep -q -- "$want" "$LOG" || missing="$missing $want"
done
if [ -z "$missing" ]; then ok "env vars reach install.sh argv"; else fail "env vars reach install.sh argv" "missing:$missing — log: $(cat "$LOG")"; fi
if grep -q "qa-home-SHOP" "$LOG" && grep -q "qa-home-ACME" "$LOG" && [ "$(grep -c '^RUN' "$LOG")" = "2" ]; then
  ok "multi-client: two runs with qa-home-<client> targets"
else
  fail "multi-client: two runs with qa-home-<client> targets" "$(cat "$LOG")"
fi

# ── 2. defaults: no env at all ──
LOG="$WORK/2.log"; resetlog "$LOG"
STUB_LOG="$LOG" bash "$WIZ" --target "$TARGET" --non-interactive > "$WORK/2.out" 2>&1
if grep -q -- "--mode plugin" "$LOG" && grep -q -- "--jira cloud" "$LOG" && \
   grep -q -- "--browser headless" "$LOG" && grep -q -- "--model-setup skip" "$LOG" && \
   grep -q -- "--target $TARGET" "$LOG" && ! grep -q -- "--skill-profile" "$LOG"; then
  ok "defaults: plugin/cloud/headless/skip, no dead --skill-profile"
else
  fail "defaults" "$(cat "$LOG")"
fi

# ── 3. validation: bad contract fails loudly, never silently defaults ──
vcase() {
  local name="$1" expect="$2"; shift 2
  local out="$WORK/v-$name.out"
  if env STUB_LOG="$WORK/x.log" "$@" bash "$WIZ" --target "$TARGET" --non-interactive > "$out" 2>&1; then
    fail "$name" "expected non-zero exit — $(cat "$out")"
  elif grep -q "$expect" "$out"; then
    ok "$name"
  else
    fail "$name" "expected '$expect' in output — $(cat "$out")"
  fi
}
vcase "PROJECT_COUNT>1 without PROJECT_NAMES errors" "PROJECT_NAMES" PROJECT_COUNT=2
vcase "invalid HARNESS_MODE errors" "HARNESS_MODE" HARNESS_MODE=bogus
vcase "datacenter without JIRA_URL errors" "JIRA_URL" JIRA_KIND=datacenter
vcase "MODEL_SETUP=now without lanes errors" "MODEL_CHEAP" HARNESS_MODE=opencode MODEL_SETUP=now
vcase "SKILL_PROFILE=custom without SKILLS_EXCLUDE errors" "SKILLS_EXCLUDE" SKILL_PROFILE=custom
vcase "invalid project name errors" "ungültige Zeichen" PROJECT_NAMES="BAD NAME"
vcase "non-numeric PROJECT_COUNT errors" "PROJECT_COUNT" PROJECT_COUNT=abc

# ── 4. skill-profile honesty: integrate passes flags, plugin warns + omits ──
LOG="$WORK/4a.log"; resetlog "$LOG"
STUB_LOG="$LOG" HARNESS_MODE=integrate SKILL_PROFILE=minimal SKILLS_EXCLUDE="visual-testing,security-testing" \
  bash "$WIZ" --target "$TARGET" --non-interactive > "$WORK/4a.out" 2>&1
if grep -q -- "--skill-profile minimal" "$LOG" && grep -q -- "--skills-exclude visual-testing,security-testing" "$LOG"; then
  ok "integrate: skill-profile flags passed through"
else
  fail "integrate: skill-profile flags passed through" "$(cat "$LOG")"
fi
LOG="$WORK/4b.log"; resetlog "$LOG"
STUB_LOG="$LOG" HARNESS_MODE=plugin SKILL_PROFILE=minimal \
  bash "$WIZ" --target "$TARGET" --non-interactive > "$WORK/4b.out" 2>&1
if ! grep -q -- "--skill-profile" "$LOG" && grep -q "ignoriert" "$WORK/4b.out"; then
  ok "plugin: dead skill-profile omitted + warning shown"
else
  fail "plugin: dead skill-profile omitted + warning shown" "log=$(cat "$LOG") out=$(cat "$WORK/4b.out")"
fi

# ── 5. non-tty interactive refuses with a pointer to --non-interactive ──
if STUB_LOG="$WORK/x.log" bash "$WIZ" --target "$TARGET" < /dev/null > "$WORK/5.out" 2>&1; then
  fail "non-tty interactive refuses" "expected non-zero exit"
elif grep -q "TTY" "$WORK/5.out" && grep -q -- "--non-interactive" "$WORK/5.out"; then
  ok "non-tty interactive points to --non-interactive"
else
  fail "non-tty interactive refuses" "$(cat "$WORK/5.out")"
fi

# ── 6. fallback rendering (no gum): real text, not flag values ──
LOG="$WORK/6.log"; resetlog "$LOG"
STUB_LOG="$LOG" PATH=/usr/bin:/bin:/usr/sbin:/sbin bash "$WIZ" --target "$TARGET" --non-interactive > "$WORK/6.out" 2>&1
if grep -q "Nächste Schritte:" "$WORK/6.out" && ! grep -qx "rounded" "$WORK/6.out" && ! grep -qx "240" "$WORK/6.out"; then
  ok "gum fallback prints text (not flag values)"
else
  fail "gum fallback prints text" "$(head -20 "$WORK/6.out")"
fi

# ── 7. PROJECT_COUNT mismatch: warn, names win ──
LOG="$WORK/7.log"; resetlog "$LOG"
STUB_LOG="$LOG" PROJECT_COUNT=1 PROJECT_NAMES="SHOP,ACME" \
  bash "$WIZ" --target "$TARGET" --non-interactive > "$WORK/7.out" 2>&1
if grep -q "passt nicht" "$WORK/7.out" && [ "$(grep -c '^RUN' "$LOG")" = "1" ]; then
  ok "PROJECT_COUNT mismatch: warn + names win (plugin multi = one run)"
else
  fail "PROJECT_COUNT mismatch" "log=$(cat "$LOG") out=$(cat "$WORK/7.out")"
fi

# ── 8. spinner failure surfacing: install.sh output must be visible ──
if STUB_FAIL=1 STUB_LOG="$WORK/x.log" bash "$WIZ" --target "$TARGET" --non-interactive > "$WORK/8.out" 2>&1; then
  fail "failed install exits non-zero" "wizard swallowed the failure"
elif grep -q "stub says: boom" "$WORK/8.out" && grep -qE "fehlgeschlagen|FAIL \(exit" "$WORK/8.out"; then
  ok "failed install exits non-zero with visible install.sh output"
else
  fail "failed install surfaces output" "$(cat "$WORK/8.out")"
fi

# ── 9. interactive PTY run through the fallback UI (no gum) ──
if python3 - "$WIZ" "$ROOT" "$TARGET" "$WORK/9.log" <<'PY'
import os, pty, select, sys, time

wiz, root, target, stub_log = sys.argv[1:5]
open(stub_log, "w").close()

env = os.environ.copy()
env["STUB_LOG"] = stub_log
env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"  # no gum -> fallback UI
env["TERM"] = "dumb"

# prompt substring -> answer (deterministic: only sent once its prompt shows)
steps = [
    ("Harness wählen", "1\n"),            # Claude Code Plugin
    ("Wie viele Projekte", "1\n"),        # single project
    ("Projekt-Key", "SHOP\n"),            # JIRA project key
    ("Wo läuft euer JIRA", "1\n"),        # Atlassian Cloud
    ("Soll der Browser", "2\n"),          # headless (model step is skipped for plugin)
    ("Vorschau", "y\n"),                  # dry-run preview — see what would change
    ("Installation so ausführen", "y\n"), # confirm
]

pid, fd = pty.fork()
if pid == 0:
    os.chdir(root)
    os.execvpe("bash", ["bash", wiz, "--target", target], env)

out = b""
sent = 0
status = None
deadline = time.time() + 30
while time.time() < deadline:
    r, _, _ = select.select([fd], [], [], 0.5)
    if r:
        try:
            chunk = os.read(fd, 4096)
        except OSError:
            break
        if not chunk:
            break
        out += chunk
        if sent < len(steps) and steps[sent][0].encode() in out:
            os.write(fd, steps[sent][1].encode())
            sent += 1
    done, st = os.waitpid(pid, os.WNOHANG)
    if done:
        status = st
        break

if status is None:
    # read EOF usually means the child exited — collect its status before killing
    for _ in range(20):
        done, st = os.waitpid(pid, os.WNOHANG)
        if done:
            status = st
            break
        time.sleep(0.1)

if status is None:
    os.kill(pid, 9)
    os.waitpid(pid, 0)
    print("FAIL  pty: wizard did not finish within 30s")
    print("      sent %d/%d inputs; output tail: %s" % (sent, len(steps), out[-500:].decode("utf-8", "replace")))
    sys.exit(1)

text = out.decode("utf-8", "replace")
stub = open(stub_log).read()
checks = [
    (sent == len(steps), "all prompts answered (%d/%d)" % (sent, len(steps))),
    (os.waitstatus_to_exitcode(status) == 0, "wizard exit 0"),
    ("Installation abgeschlossen" in text, "install summary shown"),
    ("--mode plugin" in stub and "--jira cloud" in stub and "--browser headless" in stub
     and "--model-setup skip" in stub, "install.sh argv: %s" % stub.strip()),
    ("Skill-Profile greifen erst bei integrate" in text, "skill-profile honesty note shown"),
    ("Model-Lanes" in text and "Schritt übersprungen" in text, "model step skipped for plugin"),
    ("--dry-run" in stub, "dry-run preview ran install.sh --dry-run"),
    ("Nach-Install-Check" in text, "post-install checklist shown"),
]
bad = 0
for good, label in checks:
    if good:
        print("ok    pty %s" % label)
    else:
        print("FAIL  pty %s" % label)
        bad += 1
sys.exit(1 if bad else 0)
PY
then
  ok "interactive PTY run (fallback UI) end-to-end"
else
  fail "interactive PTY run (fallback UI) end-to-end"
fi

# ── 10. interactive PTY run through the real gum TUI (skipped without gum) ──
if command -v gum >/dev/null 2>&1; then
  if python3 - "$WIZ" "$ROOT" "$TARGET" "$WORK/10.log" <<'PY'
import fcntl, os, pty, select, struct, sys, termios, time

wiz, root, target, stub_log = sys.argv[1:5]
open(stub_log, "w").close()

env = os.environ.copy()
env["STUB_LOG"] = stub_log
env["TERM"] = "xterm-256color"

# gum answers: Enter confirms the highlighted choice, confirm takes one key
steps = [
    ("Harness wählen", "\r"),             # first choice = Claude Code Plugin
    ("Wie viele Projekte", "\r"),         # first choice = single project
    ("Projekt-Key", "SHOP\r"),            # input
    ("Wo läuft euer JIRA", "\r"),         # first choice = Cloud
    ("Soll der Browser", "\x1b[B\r"),     # down + enter = headless
    ("Vorschau", "n"),                    # confirm: no preview
    ("Installation so ausführen", "y"),   # confirm: yes
]

pid, fd = pty.fork()
if pid == 0:
    os.chdir(root)
    os.execvpe("bash", ["bash", wiz, "--target", target], env)

fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))

out = b""
sent = 0
status = None
deadline = time.time() + 30
while time.time() < deadline:
    r, _, _ = select.select([fd], [], [], 0.5)
    if r:
        try:
            chunk = os.read(fd, 4096)
        except OSError:
            break
        if not chunk:
            break
        out += chunk
        if sent < len(steps) and steps[sent][0].encode() in out:
            os.write(fd, steps[sent][1].encode())
            sent += 1
    done, st = os.waitpid(pid, os.WNOHANG)
    if done:
        status = st
        break

if status is None:
    for _ in range(20):
        done, st = os.waitpid(pid, os.WNOHANG)
        if done:
            status = st
            break
        time.sleep(0.1)

if status is None:
    os.kill(pid, 9)
    os.waitpid(pid, 0)
    print("FAIL  gum pty: wizard did not finish within 30s")
    print("      sent %d/%d inputs; output tail: %s" % (sent, len(steps), out[-500:].decode("utf-8", "replace")))
    sys.exit(1)

stub = open(stub_log).read()
checks = [
    (sent == len(steps), "all prompts answered (%d/%d)" % (sent, len(steps))),
    (os.waitstatus_to_exitcode(status) == 0, "wizard exit 0"),
    ("--mode plugin" in stub and "--jira cloud" in stub and "--browser headless" in stub
     and "--model-setup skip" in stub, "install.sh argv: %s" % stub.strip()),
]
bad = 0
for good, label in checks:
    if good:
        print("ok    gum pty %s" % label)
    else:
        print("FAIL  gum pty %s" % label)
        bad += 1
sys.exit(1 if bad else 0)
PY
  then
    ok "interactive PTY run (gum TUI) end-to-end"
  else
    fail "interactive PTY run (gum TUI) end-to-end"
  fi
else
  echo "ok    gum PTY run skipped (gum not installed)"
fi

# ── 11. --quick: preset run asks only the final confirmation ──
if python3 - "$WIZ" "$ROOT" "$TARGET" "$WORK/11.log" <<'PY'
import fcntl, os, pty, select, struct, sys, termios, time

wiz, root, target, stub_log = sys.argv[1:5]
open(stub_log, "w").close()

env = os.environ.copy()
env["STUB_LOG"] = stub_log
env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"  # no gum -> fallback UI
env["TERM"] = "dumb"

steps = [
    ("Installation so ausführen", "y\n"),  # the ONLY question (key passed via --project)
]

pid, fd = pty.fork()
if pid == 0:
    os.chdir(root)
    os.execvpe("bash", ["bash", wiz, "--target", target, "--quick", "--project", "SHOP"], env)

fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))

out = b""
sent = 0
status = None
deadline = time.time() + 30
while time.time() < deadline:
    r, _, _ = select.select([fd], [], [], 0.5)
    if r:
        try:
            chunk = os.read(fd, 4096)
        except OSError:
            break
        if not chunk:
            break
        out += chunk
        if sent < len(steps) and steps[sent][0].encode() in out:
            os.write(fd, steps[sent][1].encode())
            sent += 1
    done, st = os.waitpid(pid, os.WNOHANG)
    if done:
        status = st
        break

if status is None:
    for _ in range(20):
        done, st = os.waitpid(pid, os.WNOHANG)
        if done:
            status = st
            break
        time.sleep(0.1)

if status is None:
    os.kill(pid, 9)
    os.waitpid(pid, 0)
    print("FAIL  quick pty: wizard did not finish within 30s")
    print("      sent %d/%d; output tail: %s" % (sent, len(steps), out[-400:].decode("utf-8", "replace")))
    sys.exit(1)

text = out.decode("utf-8", "replace")
stub = open(stub_log).read()
checks = [
    (sent == 1, "exactly one question answered"),
    (os.waitstatus_to_exitcode(status) == 0, "wizard exit 0"),
    ("Harness wählen" not in text and "Vorschau" not in text, "no harness/preview questions in quick mode"),
    ("--mode plugin" in stub and "--jira cloud" in stub and "--browser headless" in stub
     and "--model-setup skip" in stub and "--target " in stub, "preset argv: %s" % stub.strip()),
]
bad = 0
for good, label in checks:
    if good:
        print("ok    quick pty %s" % label)
    else:
        print("FAIL  quick pty %s" % label)
        bad += 1
sys.exit(1 if bad else 0)
PY
then
  ok "--quick preset run asks only the final confirmation"
else
  fail "--quick preset run asks only the final confirmation"
fi

# ── 12. state detection: existing install warns instead of blind re-install ──
STATE_T="$WORK/state-target"
mkdir -p "$STATE_T/.opencode" "$STATE_T/.claude"
: > "$STATE_T/.qa-home"
printf '{ "enabledPlugins": { "qa-agent-blueprint@qa-agent-blueprint-marketplace": true } }\n' > "$STATE_T/.claude/settings.json"
LOG="$WORK/12.log"; resetlog "$LOG"
if STUB_LOG="$LOG" HARNESS_MODE=plugin bash "$WIZ" --target "$STATE_T" --non-interactive > "$WORK/12.out" 2>&1 && \
   grep -q "Bestehende Installation" "$WORK/12.out" && grep -q "Moduswechsel erkannt" "$WORK/12.out" && \
   [ "$(grep -c '^RUN' "$LOG")" = "1" ]; then
  ok "state detection: existing install → update warning + mode-conflict hint"
else
  fail "state detection: existing install → update warning + mode-conflict hint" "log=$(cat "$LOG") out=$(cat "$WORK/12.out")"
fi

# ── 13. answer file + --json: machine-readable contract for agents ──
cat > "$WORK/answers.json" <<'EOF'
{
  "HARNESS_MODE": "opencode",
  "PROJECT_NAMES": ["SHOP", "ACME"],
  "JIRA_KIND": "datacenter",
  "JIRA_URL": "https://jira.example.com",
  "BROWSER_MODE": "headful",
  "MODEL_SETUP": "now",
  "MODEL_CHEAP": "a/b",
  "MODEL_STANDARD": "c/d",
  "MODEL_DEEP": "e/f"
}
EOF
LOG="$WORK/13.log"; resetlog "$LOG"
if STUB_LOG="$LOG" bash "$WIZ" --target "$TARGET" --answer-file "$WORK/answers.json" --json \
     > "$WORK/13.json" 2> "$WORK/13.out" && \
   python3 - "$WORK/13.json" "$TARGET/qa-home-SHOP/install-report.json" "$LOG" <<'PY'
import json, sys
stdout_report = json.load(open(sys.argv[1]))          # pure JSON on stdout
file_report = json.load(open(sys.argv[2]))
log = open(sys.argv[3]).read()
ok = True
def check(cond, label):
    global ok
    print(("ok    " if cond else "FAIL  ") + "json " + label)
    ok = ok and cond
check(stdout_report["mode"] == "opencode", "stdout is pure JSON (json.load succeeded)")
check(stdout_report["projects"] == ["SHOP", "ACME"], "projects from answer file")
check(stdout_report["jira"]["url"] == "https://jira.example.com", "datacenter url")
check(stdout_report["models"]["cheap"] == "a/b", "model lanes")
check(file_report == stdout_report, "report file matches stdout")
check("--jira-url https://jira.example.com" in log and "qa-home-ACME" in log,
      "install.sh argv from answer file")
sys.exit(0 if ok else 1)
PY
then
  ok "answer-file + --json: reproducible machine-readable run"
else
  fail "answer-file + --json: reproducible machine-readable run" "out=$(cat "$WORK/13.out")"
fi

# ── 14. clients.txt import (interactive, plugin multi-client) ──
printf 'ALPHA\n# Kommentar wird ignoriert\nBETA\nGAMMA\n' > "$ROOT/clients.txt"
if python3 - "$WIZ" "$ROOT" "$TARGET" "$WORK/14.log" <<'PY'
import fcntl, os, pty, select, struct, sys, termios, time

wiz, root, target, stub_log = sys.argv[1:5]
open(stub_log, "w").close()

env = os.environ.copy()
env["STUB_LOG"] = stub_log
env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
env["TERM"] = "dumb"

steps = [
    ("Harness wählen", "1\n"),            # plugin
    ("Wie viele Projekte", "3\n"),        # third option = import from file
    ("Pfad zur Datei", "clients.txt\n"),  # file with ALPHA/BETA/GAMMA
    ("Wo läuft euer JIRA", "1\n"),        # cloud
    ("Soll der Browser", "2\n"),          # headless
    ("Vorschau", "n\n"),                  # no preview
    ("Installation so ausführen", "y\n"), # confirm
]

pid, fd = pty.fork()
if pid == 0:
    os.chdir(root)
    os.execvpe("bash", ["bash", wiz, "--target", target], env)

fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))

out = b""
sent = 0
status = None
deadline = time.time() + 30
while time.time() < deadline:
    r, _, _ = select.select([fd], [], [], 0.5)
    if r:
        try:
            chunk = os.read(fd, 4096)
        except OSError:
            break
        if not chunk:
            break
        out += chunk
        if sent < len(steps) and steps[sent][0].encode() in out:
            os.write(fd, steps[sent][1].encode())
            sent += 1
    done, st = os.waitpid(pid, os.WNOHANG)
    if done:
        status = st
        break

if status is None:
    for _ in range(20):
        done, st = os.waitpid(pid, os.WNOHANG)
        if done:
            status = st
            break
        time.sleep(0.1)

if status is None:
    os.kill(pid, 9)
    os.waitpid(pid, 0)
    print("FAIL  clients pty: wizard did not finish within 30s")
    print("      sent %d/%d; output tail: %s" % (sent, len(steps), out[-400:].decode("utf-8", "replace")))
    sys.exit(1)

text = out.decode("utf-8", "replace")
stub = open(stub_log).read()
checks = [
    (sent == len(steps), "all prompts answered (%d/%d)" % (sent, len(steps))),
    (os.waitstatus_to_exitcode(status) == 0, "wizard exit 0"),
    ("ALPHA BETA GAMMA" in text, "imported keys shown in summary (comments skipped)"),
    ("3 (ALPHA BETA GAMMA)" in text, "count derived from file"),
    (stub.count("RUN") == 1 and "--mode plugin" in stub, "plugin multi: one run (per-repo note shown)"),
]
bad = 0
for good, label in checks:
    if good:
        print("ok    clients pty %s" % label)
    else:
        print("FAIL  clients pty %s" % label)
        bad += 1
sys.exit(1 if bad else 0)
PY
then
  ok "clients.txt import: keys imported, comments skipped"
else
  fail "clients.txt import: keys imported, comments skipped"
fi

# ── 15. --lang en renders the English UI ──
LOG="$WORK/15.log"; resetlog "$LOG"
if STUB_LOG="$LOG" bash "$WIZ" --target "$TARGET" --lang en --non-interactive > "$WORK/15.out" 2>&1 && \
   grep -q "Next steps:" "$WORK/15.out" && grep -q "Post-install check" "$WORK/15.out" && \
   ! grep -q "Nächste Schritte" "$WORK/15.out"; then
  ok "--lang en renders the English UI"
else
  fail "--lang en renders the English UI" "$(head -20 "$WORK/15.out")"
fi

# ── 16. free client count: 4 clients → 4 QA homes + report content ──
LOG="$WORK/16.log"; resetlog "$LOG"
if STUB_LOG="$LOG" HARNESS_MODE=opencode PROJECT_NAMES="A,B,C,D" \
   bash "$WIZ" --target "$TARGET" --non-interactive > "$WORK/16.out" 2>&1 && \
   [ "$(grep -c '^RUN' "$LOG")" = "4" ] && grep -q "qa-home-D" "$LOG" && \
   python3 - "$TARGET/qa-home-A/install-report.json" <<'PY'
import json, sys
r = json.load(open(sys.argv[1]))
raise SystemExit(0 if r["projects"] == ["A", "B", "C", "D"] and r["project_count"] == 4 else 1)
PY
then
  ok "free client count: 4 clients → 4 QA homes + complete report"
else
  fail "free client count: 4 clients → 4 QA homes + complete report" "log=$(cat "$LOG") out=$(cat "$WORK/16.out")"
fi

echo
if [ "$FAILS" -eq 0 ]; then
  echo "all fixtures passed"
else
  echo "$FAILS fixture(s) failed"
fi
exit "$FAILS"
