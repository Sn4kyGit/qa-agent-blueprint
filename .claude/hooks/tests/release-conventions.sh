#!/usr/bin/env bash
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
TMP="$(mktemp -d /tmp/qa-release-conventions.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
fails=0
if python3 "$ROOT/scripts/release-check.py" --root "$ROOT"; then
  echo "ok    current release conventions"
else
  echo "FAIL  current release conventions"
  fails=$((fails+1))
fi
make_fixture() {
  local target="$1"
  mkdir -p "$target/.claude" "$target/opencode" "$target/docs"
  cp -R "$ROOT/.claude-plugin" "$target/"
  cp -R "$ROOT/.claude/skills" "$target/.claude/"
  cp "$ROOT/NOTICE" "$target/"
  cp "$ROOT/install.sh" "$target/"
  cp "$ROOT/package.json" "$target/"
  cp "$ROOT/docs/integration.md" "$target/docs/"
  cp "$ROOT/opencode/opencode.template.jsonc" "$target/opencode/"
}
make_fixture "$TMP/version"
python3 - "$TMP/version/.claude-plugin/marketplace.json" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1])
data = json.loads(path.read_text())
data["plugins"][0]["version"] = "999.0.0"
path.write_text(json.dumps(data))
PY
if python3 "$ROOT/scripts/release-check.py" --root "$TMP/version" >"$TMP/version.log" 2>&1; then
  echo "FAIL  version mismatch was not rejected"
  fails=$((fails+1))
elif grep -q "versions must agree" "$TMP/version.log"; then
  echo "ok    version mismatch rejected"
else
  echo "FAIL  version mismatch failed for an unexpected reason"
  fails=$((fails+1))
fi
make_fixture "$TMP/license"
python3 - "$TMP/license/.claude/skills/exploratory-testing/SKILL.md" <<'PY'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
text = path.read_text()
path.write_text(text.replace("license: MIT AND Apache-2.0", "license: MIT\nlicense: Apache-2.0", 1))
PY
if python3 "$ROOT/scripts/release-check.py" --root "$TMP/license" >"$TMP/license.log" 2>&1; then
  echo "FAIL  duplicate license was not rejected"
  fails=$((fails+1))
elif grep -q "exactly one license field" "$TMP/license.log"; then
  echo "ok    duplicate license rejected"
else
  echo "FAIL  duplicate license failed for an unexpected reason"
  fails=$((fails+1))
fi
make_fixture "$TMP/notice-path"
python3 - "$TMP/notice-path/.claude/skills/THIRD_PARTY_NOTICES.md" <<'PY'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
text = path.read_text()
path.write_text(text.replace(".claude/scripts/qa-test-code-scan.mjs", ".claude/scripts/removed-scanner.mjs"))
PY
if python3 "$ROOT/scripts/release-check.py" --root "$TMP/notice-path" >"$TMP/notice-path.log" 2>&1; then
  echo "FAIL  missing adapted-path notice was not rejected"
  fails=$((fails+1))
elif grep -q "do not cover adapted path .claude/scripts/qa-test-code-scan.mjs" "$TMP/notice-path.log"; then
  echo "ok    missing adapted-path notice rejected"
else
  echo "FAIL  missing adapted-path notice failed for an unexpected reason"
  fails=$((fails+1))
fi
# npm payload guard: the published tarball must carry the installer payload and
# never leak QA data (evidence/, real projects/), evals or session secrets.
if command -v npm >/dev/null 2>&1; then
  if python3 - "$ROOT" <<'PY'
import json, pathlib, subprocess, sys

root = pathlib.Path(sys.argv[1])
res = subprocess.run(["npm", "pack", "--dry-run", "--json"], cwd=root, capture_output=True, text=True)
if res.returncode != 0:
    print("FAIL  npm pack --dry-run failed")
    print(res.stderr[-400:])
    sys.exit(1)
files = {entry["path"] for entry in json.loads(res.stdout)[0]["files"]}

required = [
    "install.sh", "install-wizard.sh", "bin/qa-blueprint.mjs", "package.json",
    ".claude-plugin/plugin.json", ".claude-plugin/marketplace.json",
    "opencode/opencode.template.jsonc", "memory/INDEX.md", "NOTICE", "LICENSE",
]
required_prefixes = [".claude/skills/", ".claude/hooks/", "opencode/", "docs/", "install/", "projects/_template/", "projects/EXAMPLE/"]

problems = []
problems += [f"missing {f}" for f in required if f not in files]
problems += [f"missing prefix {p}" for p in required_prefixes if not any(f.startswith(p) for f in files)]

for f in sorted(files):
    if f.startswith(("evidence/", "evals/", "tests/", "src/", ".github/", "node_modules/", ".git/")):
        problems.append(f"leak {f}")
    if f in (".env", ".env.playwright-secrets", ".playwright-mcp.config.json", "opencode.json"):
        problems.append(f"leak {f}")
    if f.startswith("projects/") and not f.startswith(("projects/_template/", "projects/EXAMPLE/")):
        problems.append(f"leak {f}")

if problems:
    for p in problems[:15]:
        print(f"FAIL  npm payload {p}")
    sys.exit(1)
print(f"ok    npm payload clean and complete ({len(files)} files)")
PY
  then
    :
  else
    fails=$((fails+1))
  fi
else
  echo "ok    npm payload guard skipped (npm not available)"
fi
if [ "$fails" -eq 0 ]; then
  echo "all fixtures passed"
else
  echo "$fails fixture(s) failed"
fi
exit "$fails"
