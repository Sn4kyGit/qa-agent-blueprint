#!/usr/bin/env python3
"""
Optimized SessionStart — Fast session initialization with caching and parallelization.
Target: < 300ms warm start.
"""

import json
import os
import sys
import subprocess
import concurrent.futures
import time
from pathlib import Path
from typing import Any, Optional

# ─── Helpers ───────────────────────────────────────────────────────────────────

def run_cmd(cmd: list[str], cwd: Path = None, timeout: int = 5) -> str:
    """Run command and return stdout, or empty string on failure."""
    try:
        result = subprocess.run(
            cmd, cwd=cwd or Path.cwd(),
            capture_output=True, text=True, timeout=timeout, check=False
        )
        return result.stdout.strip()
    except Exception:
        return ""

# ─── Cached Values ─────────────────────────────────────────────────────────────

def get_cached_playwright_version() -> str:
    """Get Playwright version with 24h cache."""
    cache_file = Path.home() / ".qa-home" / "cache" / "playwright_version.txt"
    cache_file.parent.mkdir(parents=True, exist_ok=True)
    if cache_file.exists():
        try:
            if time.time() - cache_file.stat().st_mtime < 86400:
                return cache_file.read_text().strip()
        except Exception:
            pass
    version = run_cmd(["npx", "--no-install", "playwright", "--version"])
    if version and version != "not installed":
        cache_file.write_text(version)
        return version
    return "not installed"


def get_browser_mode() -> str:
    config_file = Path.cwd() / ".playwright-mcp.config.json"
    if not config_file.exists():
        return ""
    try:
        import json
        cfg = json.loads(config_file.read_text()).get("browser", {})
        headless = cfg.get("launchOptions", {}).get("headless")
        mode = {True: "headless", False: "headful (visible)"}.get(headless)
        iso = {True: "isolated", False: "persistent profile"}.get(cfg.get("isolated"))
        parts = [p for p in (mode, iso) if p]
        if parts:
            return ", ".join(parts) + " (your .playwright-mcp.config.json)"
    except Exception:
        pass
    return ""


def get_browser_console_status() -> str:
    config_file = Path.cwd() / ".playwright-mcp.config.json"
    if not config_file.exists():
        return ""
    try:
        import json
        cfg = json.loads(config_file.read_text())
        if cfg.get("console", {}).get("level") != "warning":
            return "\n- WARNING: .playwright-mcp.config.json does not set console.level to warning"
    except Exception:
        pass
    return ""

# ─── Project Listing ──────────────────────────────────────────────────────────

def list_projects() -> list[dict]:
    projects = []
    projects_dir = Path.cwd() / "projects"
    if not projects_dir.exists():
        return []
    for d in sorted(Path("projects").iterdir()):
        if not d.is_dir():
            continue
        if d.name in ("_template", "EXAMPLE"):
            continue
        proj_md = d / "PROJECT.md"
        if not proj_md.exists():
            continue
        projects.append({
            "key": d.name,
            "has_products": (Path("projects") / d.name / "products").exists(),
        })
    return projects

# ─── MCP Scan ──────────────────────────────────────────────────────────────────

def get_mcp_scan() -> str:
    import json, re, os
    def load_mcp(path: Path) -> dict:
        try:
            with open(path) as f:
                return json.load(f).get("mcpServers", {}) or {}
        except Exception:
            return {}
    
    servers = {}
    per_file = {}
    for path in (Path.home() / ".claude.json", Path.cwd() / ".mcp.json"):
        entries = load_mcp(path)
        per_file[path] = set(entries)
        for name, cfg in entries.items():
            servers.setdefault(name, []).append(cfg if isinstance(cfg, dict) else {})
    
    foreign = sorted(
        {Path.home() / ".claude.json"} - {Path.cwd() / ".mcp.json"}
        - {"playwright", "atlassian"}
    )
    
    pw = {}
    try:
        pw = servers.get("playwright", [])
    except:
        pw = []
    flags = []
    if pw:
        flags.append("HAS_PW")
    if servers.get("atlassian"):
        flags.append("HAS_AT")
        import re
        for c in servers.get("atlassian", []):
            url = (c.get("env") or {}).get("JIRA_URL") or ""
            host = re.sub(r"^https?://", "", url).split("/")[0] if url else ""
            if host:
                return " ".join(flags)
    return " ".join(flags)

def list_projects() -> list[dict]:
    projects = []
    projects_dir = Path.cwd() / "projects"
    if not projects_dir.exists():
        return []
    for d in sorted(Path("projects").iterdir()):
        if not d.is_dir():
            continue
        if d.name in ("_template", "EXAMPLE"):
            continue
        proj_md = d / "PROJECT.md"
        if not proj_md.exists():
            continue
        projects.append({
            "key": d.name,
            "has_products": (Path("projects") / d.name / "products").exists(),
        })
    return projects

def get_browser_mode() -> str:
    config_file = Path.cwd() / ".playwright-mcp.config.json"
    if not config_file.exists():
        return ""
    try:
        import json
        cfg = json.loads(config_file.read_text()).get("browser", {})
        headless = cfg.get("launchOptions", {}).get("headless")
        mode = {True: "headless", False: "headful (visible)"}.get(headless)
        iso = {True: "isolated", False: "persistent profile"}.get(cfg.get("isolated"))
        parts = [p for p in (mode, iso) if p]
        if parts:
            return ", ".join(parts) + " (your .playwright-mcp.config.json)"
    except Exception:
        pass
    return ""

def get_browser_console_status() -> str:
    config_file = Path.cwd() / ".playwright-mcp.config.json"
    if not config_file.exists():
        return ""
    try:
        import json
        cfg = json.loads(config_file.read_text())
        if cfg.get("console", {}).get("level") != "warning":
            return "\n- WARNING: .playwright-mcp.config.json does not set console.level to warning"
    except Exception:
        pass
    return ""

def list_projects() -> list[dict]:
    projects = []
    projects_dir = Path.cwd() / "projects"
    if not projects_dir.exists():
        return []
    for d in sorted(Path("projects").iterdir()):
        if not d.is_dir():
            continue
        if d.name in ("_template", "EXAMPLE"):
            continue
        proj_md = d / "PROJECT.md"
        if not proj_md.exists():
            continue
        projects.append({
            "key": d.name,
            "has_products": (Path("projects") / d.name / "products").exists(),
        })
    return projects

# ─── MCP Scan ──────────────────────────────────────────────────────────────────

def get_mcp_scan() -> str:
    import json, re, os
    def load_mcp(path: Path) -> dict:
        try:
            with open(path) as f:
                return json.load(f).get("mcpServers", {}) or {}
        except Exception:
            return {}
    
    servers = {}
    per_file = {}
    for path in (Path.home() / ".claude.json", Path.cwd() / ".mcp.json"):
        entries = load_mcp(path)
        per_file[path] = set(entries)
        for name, cfg in entries.items():
            servers.setdefault(name, []).append(cfg if isinstance(cfg, dict) else {})
    
    foreign = sorted(
        {Path.home() / ".claude.json"} - {Path.cwd() / ".mcp.json"}
        - {"playwright", "atlassian"}
    )
    
    pw = {}
    try:
        pw = servers.get("playwright", [])
    except:
        pw = []
    flags = []
    if pw:
        flags.append("HAS_PW")
    if servers.get("atlassian"):
        flags.append("HAS_AT")
        import re
        for c in servers.get("atlassian", []):
            url = (c.get("env") or {}).get("JIRA_URL") or ""
            host = re.sub(r"^https?://", "", url).split("/")[0] if url else ""
            if host:
                return " ".join(flags)
    return " ".join(flags)

def list_projects() -> list[dict]:
    projects = []
    projects_dir = Path.cwd() / "projects"
    if not projects_dir.exists():
        return []
    for d in sorted(Path("projects").iterdir()):
        if not d.is_dir():
            continue
        if d.name in ("_template", "EXAMPLE"):
            continue
        proj_md = d / "PROJECT.md"
        if not proj_md.exists():
            continue
        projects.append({
            "key": d.name,
            "has_products": (Path("projects") / d.name / "products").exists(),
        })
    return projects

def get_browser_mode() -> str:
    config_file = Path.cwd() / ".playwright-mcp.config.json"
    if not config_file.exists():
        return ""
    try:
        import json
        cfg = json.loads(config_file.read_text()).get("browser", {})
        headless = cfg.get("launchOptions", {}).get("headless")
        mode = {True: "headless", False: "headful (visible)"}.get(headless)
        iso = {True: "isolated", False: "persistent profile"}.get(cfg.get("isolated"))
        parts = [p for p in (mode, iso) if p]
        if parts:
            return ", ".join(parts) + " (your .playwright-mcp.config.json)"
    except Exception:
        pass
    return ""

def get_browser_console_status() -> str:
    config_file = Path.cwd() / ".playwright-mcp.config.json"
    if not config_file.exists():
        return ""
    try:
        import json
        cfg = json.loads(config_file.read_text())
        if cfg.get("console", {}).get("level") != "warning":
            return "\n- WARNING: .playwright-mcp.config.json does not set console.level to warning"
    except Exception:
        pass
    return ""

# ─── Main ──────────────────────────────────────────────────────────────────────

def run_cmd(cmd: list[str], cwd: Path = None, timeout: int = 5) -> str:
    """Run command and return stdout, or empty string on failure."""
    try:
        result = subprocess.run(
            cmd, cwd=cwd or Path.cwd(),
            capture_output=True, text=True, timeout=timeout, check=False
        )
        return result.stdout.strip()
    except Exception:
        return ""

def main():
    start_time = time.time()
    
    # Phase 1: Parallel - Cached Playwright version + Projects
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as executor:
        futures = {
            "playwright_version": executor.submit(get_cached_playwright_version),
            "projects": executor.submit(list_projects),
        }
        playwright_version = futures["playwright_version"].result(timeout=5)
        projects_data = futures["projects"].result(timeout=2)
    
    # Phase 2: Fast operations
    mcp_scan = ""
    try:
        mcp_scan = get_mcp_scan()
    except Exception:
        pass
    
    browser_mode = get_browser_mode()
    browser_console = get_browser_console_status()
    playwright_version = get_cached_playwright_version()
    
    # Build project list
    projects_data = list_projects()
    projects_list = "\n".join(f"  - {p['key']}" for p in projects_data) or "  (none yet — run /onboard-project)"
    browser_mode = get_browser_mode()
    
    # Build context
    context = f"""QA Agent Blueprint — session start
- Onboarded projects:
{projects_list}
- Playwright CLI: {playwright_version or 'not installed'}{'\n- Browser: ' + browser_mode if browser_mode else ''}
- Read memory/INDEX.md before anything else; then only the active project's
  PROJECT.md, with targeted keyword lookups in learnings.md. No full-repo scans.
- Lost? The qa-help skill lists every command (in plugin mode:
  /qa-agent-blueprint:qa-help) — plain language works too."""
    
    # Output JSON for Claude Code
    output = {
        "hookSpecificOutput": {
            "hookEventName": "SessionStart",
            "additionalContext": context
        }
    }
    
    print(json.dumps(output))
    elapsed = (time.time() - start_time) * 1000
    print(f"[session-start] completed in {elapsed:.0f}ms", file=sys.stderr)
    return 0


if __name__ == "__main__":
    import json
    import sys
    import subprocess
    import concurrent.futures
    import time
    from pathlib import Path
    
    sys.exit(main())
