#!/usr/bin/env node
/*
 * qa-blueprint — npm/npx entry point for the QA Agent Blueprint installer.
 *
 * Thin wrapper (no dependencies): resolves a stable blueprint payload and
 * shells out to the bash installers — install-wizard.sh for the guided TUI,
 * install.sh as the install engine. Mirrors the ecc-universal UX:
 *
 *   npx qa-agent-blueprint@<version> setup          guided wizard
 *   npx qa-agent-blueprint@<version> install ...    engine passthrough (or --guided / --non-interactive → wizard)
 *   npx qa-agent-blueprint@<version> doctor         prerequisite + install-state report
 *   npx qa-agent-blueprint@<version> update         refresh payload + plugin (best effort)
 *   npx qa-agent-blueprint@<version> uninstall ...  rollback
 *
 * When run from an ephemeral location (npx cache, node_modules) the payload is
 * copied to ~/.qa-agent-blueprint (override: QA_BLUEPRINT_HOME) first, so the
 * symlinks created by opencode/shared installs and the local Claude plugin
 * marketplace keep working after the npm cache is evicted.
 *
 * Test hooks (used by .claude/hooks/tests/npx-installer-fixtures.sh):
 *   QA_BLUEPRINT_ROOT           use this payload directory verbatim (no copy)
 *   QA_BLUEPRINT_HOME           stable-copy destination (default ~/.qa-agent-blueprint)
 *   QA_BLUEPRINT_SKIP_MARKETPLACE=1   skip `claude plugin marketplace` interaction
 */
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PKG_ROOT = path.resolve(__dirname, "..");
const pkg = JSON.parse(fs.readFileSync(path.join(PKG_ROOT, "package.json"), "utf8"));
const MARKER = ".qa-blueprint-payload";

function log(msg) {
  console.log(msg);
}

function fail(msg) {
  console.error(`✗ ${msg}`);
  process.exit(1);
}

function usage() {
  console.log(`qa-blueprint ${pkg.version} — QA Agent Blueprint installer

Usage:
  npx qa-agent-blueprint@${pkg.version} setup [wizard flags]   Guided TUI wizard (install-wizard.sh)
  npx qa-agent-blueprint@${pkg.version} install [flags]        Install engine passthrough (install.sh)
  npx qa-agent-blueprint@${pkg.version} install --guided       Guided wizard (alias of setup)
  npx qa-agent-blueprint@${pkg.version} install --non-interactive
                                     Wizard without prompts; configure via env
                                     (HARNESS_MODE, PROJECT_NAMES, JIRA_KIND, ...)
  npx qa-agent-blueprint@${pkg.version} install --answer-file answers.json
                                     Reproducible wizard run from a JSON file
  npx qa-agent-blueprint@${pkg.version} doctor [--target DIR]  Check prerequisites and install state
  npx qa-agent-blueprint@${pkg.version} update                 Refresh payload + update the plugin
  npx qa-agent-blueprint@${pkg.version} uninstall [--mode M --target DIR] [--yes]

Wizard flags (--target, --quick, --project, --answer-file, --json, --lang de|en,
--non-interactive) and engine flags (--mode, --jira, --jira-url, --browser,
--model-setup, --cheap/--standard/--deep, --skill-profile, --skills-exclude,
--yes, ...) are passed through — see install-wizard.sh --help / install.sh --help.

Global:
  --root DIR        use a specific blueprint payload (default: this package)
  -h, --help        show this help
  -v, --version     show the version

Environment:
  QA_BLUEPRINT_ROOT, QA_BLUEPRINT_HOME, QA_BLUEPRINT_SKIP_MARKETPLACE  (see source header)

Requires: Node.js ≥ 18, bash, macOS/Linux.`);
}

function runScript(root, script, args) {
  const sh = path.join(root, script);
  if (!fs.existsSync(sh)) {
    fail(`${sh} not found — broken payload?`);
  }
  const res = spawnSync("bash", [sh, ...args], { stdio: "inherit", cwd: process.cwd() });
  if (res.error) {
    fail(res.error.message);
  }
  return res.status === null ? 1 : res.status;
}

function isBlueprintRoot(dir) {
  return (
    fs.existsSync(path.join(dir, "install.sh")) &&
    fs.existsSync(path.join(dir, ".claude-plugin", "plugin.json"))
  );
}

function stableHome() {
  return process.env.QA_BLUEPRINT_HOME || path.join(os.homedir(), ".qa-agent-blueprint");
}

function resolveRoot(args) {
  let root = process.env.QA_BLUEPRINT_ROOT || null;

  const i = args.indexOf("--root");
  if (i >= 0) {
    if (!args[i + 1]) fail("--root needs a directory");
    root = args[i + 1];
    args.splice(i, 2);
  }
  const j = args.findIndex((a) => a.startsWith("--root="));
  if (j >= 0) {
    root = args[j].slice("--root=".length);
    args.splice(j, 1);
  }

  if (root) {
    root = path.resolve(root);
    if (!isBlueprintRoot(root)) fail(`${root} is not a blueprint payload (missing install.sh)`);
    return root;
  }

  // Dev checkout: install.sh location is stable, links may point into it.
  if (isBlueprintRoot(PKG_ROOT) && fs.existsSync(path.join(PKG_ROOT, ".git"))) {
    return PKG_ROOT;
  }

  // Ephemeral install (npx cache / node_modules): copy the payload to a stable
  // home so symlinks and the local plugin marketplace outlive the npm cache.
  const home = stableHome();
  const marker = path.join(home, MARKER);
  if (fs.existsSync(home) && !fs.existsSync(marker) && fs.readdirSync(home).length > 0) {
    fail(
      `${home} exists but is not a qa-blueprint payload (missing ${MARKER} marker). ` +
        `Remove it or set QA_BLUEPRINT_HOME to another directory.`
    );
  }
  log(`Payload → ${home}`);
  fs.rmSync(home, { recursive: true, force: true });
  fs.cpSync(PKG_ROOT, home, { recursive: true });
  fs.writeFileSync(marker, `${pkg.version}\n`);
  return home;
}

function flagValue(args, flag) {
  const i = args.indexOf(flag);
  if (i >= 0 && args[i + 1]) return args[i + 1];
  const j = args.findIndex((a) => a.startsWith(`${flag}=`));
  if (j >= 0) return args[j].slice(flag.length + 1);
  return null;
}

// The plugin is enabled via target .claude/settings.json (install.sh). Once that
// key is on, register the bundled payload as a LOCAL marketplace — this is what
// removes the need for GitHub auth on the private repo.
function registerMarketplace(root, args) {
  if (process.env.QA_BLUEPRINT_SKIP_MARKETPLACE === "1") return;
  const probe = spawnSync("claude", ["--version"], { stdio: "ignore" });
  if (probe.error || probe.status !== 0) return; // no claude CLI — plugin mode not in play

  const target = path.resolve(flagValue(args, "--target") || process.cwd());
  const settingsPath = path.join(target, ".claude", "settings.json");
  let enabled = false;
  try {
    const settings = JSON.parse(fs.readFileSync(settingsPath, "utf8"));
    enabled = Object.entries(settings.enabledPlugins || {}).some(
      ([key, val]) => key.startsWith("qa-agent-blueprint@") && val === true
    );
  } catch {
    return; // no settings.json — nothing plugin-shaped happened
  }
  if (!enabled) return;

  const list = spawnSync("claude", ["plugin", "marketplace", "list"], { encoding: "utf8" });
  const out = `${list.stdout || ""}${list.stderr || ""}`;
  if (out.includes("qa-agent-blueprint-marketplace")) {
    log("✓ Marketplace qa-agent-blueprint-marketplace already registered");
    return;
  }
  log(`Registering local plugin marketplace: ${root}`);
  const add = spawnSync("claude", ["plugin", "marketplace", "add", root], { stdio: "inherit" });
  if (add.status !== 0) {
    log(`⚠ marketplace add failed — register manually: claude plugin marketplace add ${root}`);
  }
}

function doctor(root, args) {
  let hard = true;
  const ok = (m) => log(`✓ ${m}`);
  const warn = (m) => log(`⚠ ${m}`);
  const bad = (m) => {
    log(`✗ ${m}`);
    hard = false;
  };

  const major = Number(process.versions.node.split(".")[0]);
  if (major >= 18) ok(`Node.js ${process.version}`);
  else bad(`Node.js ≥ 18 required (found ${process.version})`);

  const have = (cmd) => {
    const r = spawnSync(cmd, ["--version"], { stdio: "ignore" });
    return !r.error && r.status === 0;
  };
  if (have("bash")) ok("bash available");
  else bad("bash not found — the installers are bash scripts");
  if (have("git")) ok("git available");
  else warn("git not found — plugin updates via marketplace need git");
  if (have("claude")) ok("claude CLI available");
  else warn("claude CLI not found — required for Claude Code plugin mode");
  if (have("gum")) ok("gum available (pretty TUI prompts)");
  else warn("gum not found — wizard falls back to plain numbered menus (fine)");
  if (have("jq")) ok("jq available");
  else warn("jq not found — wizard shows 'dev' as version label (cosmetic only)");

  if (isBlueprintRoot(root)) ok(`payload: ${root}`);
  else bad(`payload broken: ${root}`);
  if (fs.existsSync(path.join(root, MARKER))) ok(`stable payload marker (${pkg.version})`);

  const target = path.resolve(flagValue(args, "--target") || process.cwd());
  log(`target: ${target}`);
  if (fs.existsSync(path.join(target, ".qa-home"))) ok(".qa-home marker present (QA home)");
  else warn("no .qa-home marker — onboard via /onboard-project after installing");
  if (fs.existsSync(path.join(target, ".opencode"))) ok(".opencode surface present");
  if (fs.existsSync(path.join(target, ".claude"))) ok(".claude surface present");
  try {
    const settings = JSON.parse(fs.readFileSync(path.join(target, ".claude", "settings.json"), "utf8"));
    const enabled = Object.entries(settings.enabledPlugins || {}).find(
      ([key, val]) => key.startsWith("qa-agent-blueprint@") && val === true
    );
    if (enabled) ok(`plugin enabled: ${enabled[0]}`);
    else warn("plugin not enabled in .claude/settings.json");
  } catch {
    /* no settings yet */
  }

  return hard ? 0 : 1;
}

function update(root) {
  log(`payload: ${root}`);
  const probe = spawnSync("claude", ["--version"], { stdio: "ignore" });
  if (probe.error || probe.status !== 0) {
    warn0("claude CLI not found — plugin update skipped");
  } else {
    spawnSync("claude", ["plugin", "marketplace", "update", "qa-agent-blueprint-marketplace"], {
      stdio: "inherit",
    });
    const upd = spawnSync("claude", ["plugin", "update", "--scope", "project", "qa-agent-blueprint"], {
      stdio: "inherit",
    });
    if (upd.status !== 0) {
      warn0("plugin update failed — run inside the project: claude plugin update --scope project qa-agent-blueprint");
    }
  }
  log("");
  log("opencode/shared/integrate installs refresh by re-running the installer (idempotent):");
  log(`  npx qa-agent-blueprint@${pkg.version} install --mode opencode --target <dir> --yes`);
  log("Then restart Claude Code / opencode.");
}

function warn0(msg) {
  log(`⚠ ${msg}`);
}

function uninstall(root, args) {
  const mode = flagValue(args, "--mode") || "";
  if (["integrate", "opencode", "shared"].includes(mode)) {
    return runScript(root, "install.sh", ["--uninstall", ...args]);
  }
  // plugin mode: install.sh intentionally refuses --uninstall; the documented
  // rollback is the claude plugin CLI (AGENTS.md → Rollback).
  log("Plugin-mode rollback:");
  log("  claude plugin uninstall qa-agent-blueprint");
  log("  claude plugin marketplace remove qa-agent-blueprint-marketplace");
  if (args.includes("--yes")) {
    const rm1 = spawnSync("claude", ["plugin", "uninstall", "qa-agent-blueprint"], { stdio: "inherit" });
    const rm2 = spawnSync("claude", ["plugin", "marketplace", "remove", "qa-agent-blueprint-marketplace"], {
      stdio: "inherit",
    });
    return rm1.status === 0 && rm2.status === 0 ? 0 : 1;
  }
  log("(re-run with --yes to execute, or run the commands yourself)");
  return 0;
}

function main() {
  const args = process.argv.slice(2);
  const root = resolveRoot(args); // strips --root from args
  const [cmd, ...rest] = args;

  switch (cmd) {
    case undefined:
    case "-h":
    case "--help":
    case "help":
      usage();
      return 0;
    case "-v":
    case "--version":
    case "version":
      log(pkg.version);
      return 0;
    case "setup": {
      const code = runScript(root, "install-wizard.sh", rest);
      if (code === 0) registerMarketplace(root, rest);
      return code;
    }
    case "install": {
      // Wizard-only flags: if any is present, the wizard owns the run.
      const wizardFlags = ["--guided", "--non-interactive", "--quick", "--answer-file", "--project", "--lang", "--json"];
      const toWizard = rest.some(
        (a) => wizardFlags.includes(a) || /^--(answer-file|project|lang)=/.test(a)
      );
      if (toWizard) {
        const wizardArgs = rest.filter((a) => a !== "--guided");
        const code = runScript(root, "install-wizard.sh", wizardArgs);
        if (code === 0) registerMarketplace(root, wizardArgs);
        return code;
      }
      const code = runScript(root, "install.sh", rest);
      if (code === 0) registerMarketplace(root, rest);
      return code;
    }
    case "doctor":
      return doctor(root, rest);
    case "update":
      update(root);
      return 0;
    case "uninstall":
      return uninstall(root, rest);
    default:
      fail(`unknown command '${cmd}' — try: setup | install | doctor | update | uninstall (or --help)`);
  }
}

if (process.platform === "win32") {
  fail("the npm wrapper supports macOS/Linux — on Windows run the bash installers from Git Bash");
}

const major = Number(process.versions.node.split(".")[0]);
if (major < 18) {
  fail(`Node.js ≥ 18 required (found ${process.version})`);
}

process.exit(main());
