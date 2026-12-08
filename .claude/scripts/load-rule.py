#!/usr/bin/env python3
"""
Core Rule Loader — loads .claude/rules/core/*.md files on demand.

Usage:
  python load-rule.py <rule-name>          # Load single rule
  python load-rule.py --list               # List available rules
  python load-rule.py --all                # Load all core rules
  python load-rule.py --search <keyword>   # Search rules by keyword

Rules are cached per-session in ~/.qa-home/sessions/<session>/rules-cache/
"""

from __future__ import annotations

import json
import os
import re
import sys
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[2]
CORE_RULES_DIR = REPO_ROOT / ".claude" / "rules" / "core"
QA_HOME = Path(os.environ.get("QA_HOME", Path.home() / ".qa-home"))


def find_session_dir() -> Path | None:
    """Find the current session directory by looking for .qa-home marker."""
    cwd = Path.cwd()
    for parent in [cwd] + list(cwd.parents):
        if (parent / ".qa-home").exists() or (parent / "projects").exists():
            sessions_dir = parent / "sessions"
            if sessions_dir.exists():
                # Find most recently modified session
                sessions = sorted(sessions_dir.iterdir(), key=lambda p: p.stat().st_mtime, reverse=True)
                if sessions:
                    return sessions[0]
    return None


def get_cache_dir() -> Path:
    """Get or create the rules cache directory for current session.
    Uses the same location as the bash hook: ~/.qa-home/rules-cache
    """
    # Primary: ~/.qa-home/rules-cache (matches bash hook)
    cache_dir = QA_HOME / "rules-cache"
    cache_dir.mkdir(parents=True, exist_ok=True)
    return cache_dir


CORE_RULES = {
    "evidence-policy": {
        "file": "evidence-policy.md",
        "triggers": ["evidence", "execution_summary", "gate", "artifact", "verdict", "PASS", "FAIL", "BLOCKED", "NO_TEST", "NEEDS_REVIEW"],
        "description": "Evidence gate enforcement, execution_summary.json schema, capture matrix, verdict rules",
    },
    "security": {
        "file": "security.md",
        "triggers": ["secret", "credential", "shadow", "forbidden", "PII", "keychain", "resolve-secrets", "qa-secrets", "vault", "prod"],
        "description": "Secret handling, shadow mode, forbidden actions, PII, credential flow, vault",
    },
    "token-discipline": {
        "file": "token-discipline.md",
        "triggers": ["token", "context", "lookup", "grep", "subagent", "MCP", "budget", "idle", "wait", "context-capsule"],
        "description": "Token budget, lookup policy, subagent policy, context hygiene, MCP budget",
    },
    "qa-principles": {
        "file": "qa-principles.md",
        "triggers": ["test level", "severity", "P0", "P1", "P2", "P3", "P4", "risk", "AAA", "acceptance criteria", "direct write", "test data"],
        "description": "Test levels, AAA pattern, severity P0-P4, risk-based testing, test-data setup",
    },
    "product-layer": {
        "file": "product-layer.md",
        "triggers": ["product", "routing", "component", "label", "precedence", "override", "project-wide", "secondary signal", "spanning"],
        "description": "Product routing, precedence, overrides, tickets spanning products, naming",
    },
}


def load_rule(rule_name: str) -> str | None:
    """Load a single rule file by name. Checks cache first."""
    rule = CORE_RULES.get(rule_name)
    if not rule:
        return None
    
    # Check cache first
    cache_dir = get_cache_dir()
    cache_file = cache_dir / f"{rule_name}.md"
    if os.environ.get("DEBUG_RULE_LOADER"):
        print(f"DEBUG: cache_dir={cache_dir}", file=sys.stderr)
        print(f"DEBUG: cache_file={cache_file}", file=sys.stderr)
        print(f"DEBUG: exists={cache_file.exists()}", file=sys.stderr)
    if cache_file.exists():
        content = cache_file.read_text(encoding="utf-8")
        return f"# {rule_name} (cached)\n{content}"
    
    # Fallback to source
    path = CORE_RULES_DIR / rule["file"]
    if not path.exists():
        return None
    content = path.read_text(encoding="utf-8")
    return f"# {rule_name}\n{content}"


def load_all_rules() -> str:
    """Load all core rules."""
    parts = []
    for name in CORE_RULES:
        content = load_rule(name)
        if content:
            parts.append(content)
    return "\n\n---\n\n".join(parts)


def search_rules(keyword: str) -> list[str]:
    """Find rules matching a keyword in triggers or description."""
    keyword = keyword.lower()
    matches = []
    for name, rule in CORE_RULES.items():
        if (keyword in rule["description"].lower() or
            any(keyword in t.lower() for t in rule["triggers"])):
            matches.append(name)
    return matches


def get_cached_rule(rule_name: str) -> str | None:
    """Get rule from cache if available."""
    cache_dir = get_cache_dir()
    cache_file = cache_dir / f"{rule_name}.md"
    if cache_file.exists():
        content = cache_file.read_text(encoding="utf-8")
        return f"# {rule_name} (cached)\n{content}"
    return None


def cache_rule(rule_name: str, content: str) -> None:
    """Cache a rule for the session."""
    cache_dir = get_cache_dir()
    cache_file = cache_dir / f"{rule_name}.md"
    cache_file.write_text(content, encoding="utf-8")


def list_rules() -> list[dict]:
    """List all available rules with metadata."""
    return [
        {
            "name": name,
            "file": rule["file"],
            "description": rule["description"],
            "triggers": rule["triggers"][:5],  # First 5 triggers
        }
        for name, rule in CORE_RULES.items()
    ]


def main() -> int:
    import argparse
    parser = argparse.ArgumentParser(description="Load core rules on demand")
    parser.add_argument("rule", nargs="?", help="Rule name to load")
    parser.add_argument("--list", action="store_true", help="List available rules")
    parser.add_argument("--all", action="store_true", help="Load all core rules")
    parser.add_argument("--search", help="Search rules by keyword")
    parser.add_argument("--json", action="store_true", help="Output as JSON")
    parser.add_argument("--no-cache", action="store_true", help="Skip cache")

    args = parser.parse_args()

    if args.list:
        rules = list_rules()
        if args.json:
            print(json.dumps(rules, indent=2))
        else:
            print("Available Core Rules:")
            for r in rules:
                print(f"  {r['name']:20} — {r['description']}")
                print(f"    Triggers: {', '.join(r['triggers'])}")
        return 0

    if args.search:
        matches = search_rules(args.search)
        if args.json:
            print(json.dumps(matches))
        else:
            print(f"Rules matching '{args.search}':")
            for m in matches:
                print(f"  {m}")
        return 0

    if args.all:
        content = load_all_rules()
        print(content)
        return 0

    if not args.rule:
        parser.print_help()
        return 1

    # Check cache first
    if not args.no_cache:
        cached = get_cached_rule(args.rule)
        if cached:
            print(cached)
            return 0

    content = load_rule(args.rule)
    if not content:
        print(f"Error: Rule '{args.rule}' not found", file=sys.stderr)
        return 1

    if not args.no_cache:
        cache_rule(args.rule, content)

    print(content)
    return 0


if __name__ == "__main__":
    import json
    sys.exit(main())