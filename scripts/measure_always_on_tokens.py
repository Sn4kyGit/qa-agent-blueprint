#!/usr/bin/env python3
"""
Measure Always-On Tokens — approximates what the agent loads at session start.

This simulates the CLAUDE.md router loading behavior:
- Core rules (always loaded)
- Skills (lazy: only name/description loaded, body on-demand)
- Project files (lazy: only when accessed)

Output: JSON with token estimates per component.
"""

from __future__ import annotations

import json
import os
import re
import sys
from pathlib import Path
from typing import Any

# ─── Config ─────────────────────────────────────────────────────────────────────
REPO_ROOT = Path(__file__).resolve().parents[1]
CLAUDE_MD = REPO_ROOT / "CLAUDE.md"
CORE_RULES_DIR = REPO_ROOT / ".claude" / "rules" / "core"
SKILLS_DIR = REPO_ROOT / ".claude" / "skills"
PROJECTS_DIR = REPO_ROOT / "projects"
QA_HOME = Path(os.environ.get("QA_HOME", Path.home() / ".qa-home"))

# Token estimation: ~1.3 tokens per word (English), ~1 token per char (code)
# We'll use word count * 1.3 for markdown, char count / 4 for code-ish
TOKENS_PER_WORD = 1.3
TOKENS_PER_CHAR_CODE = 0.25

# ─── Helpers ────────────────────────────────────────────────────────────────────

def count_words(text: str) -> int:
    return len(re.findall(r"\b\w+\b", text))

def count_chars(text: str) -> int:
    return len(text)

def estimate_tokens(text: str, is_code: bool = False) -> int:
    if is_code:
        return int(count_chars(text) * TOKENS_PER_CHAR_CODE)
    return int(count_words(text) * TOKENS_PER_WORD)

def read_file(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8")
    except Exception:
        return ""

def extract_frontmatter(content: str) -> tuple[dict, str]:
    """Extract YAML frontmatter if present."""
    if content.startswith("---"):
        parts = content.split("---", 2)
        if len(parts) >= 3:
            try:
                import yaml
                meta = yaml.safe_load(parts[1]) or {}
                return meta, parts[2]
            except Exception:
                pass
    return {}, content

# ─── Component Measurements ────────────────────────────────────────────────────

def measure_claude_md() -> dict[str, Any]:
    """CLAUDE.md (Router) — always loaded."""
    content = read_file(CLAUDE_MD)
    tokens = estimate_tokens(content)
    return {
        "component": "CLAUDE.md (Router)",
        "path": str(CLAUDE_MD.relative_to(REPO_ROOT)),
        "tokens": tokens,
        "always_loaded": True,
        "size_chars": len(content),
    }

def measure_core_rules() -> dict[str, Any]:
    """Core rules (.claude/rules/core/*.md) — lazy loaded per new architecture (Task 1.1)."""
    total_tokens = 0
    files = []
    if CORE_RULES_DIR.exists():
        for f in sorted(CORE_RULES_DIR.glob("*.md")):
            content = read_file(f)
            tokens = estimate_tokens(content)
            total_tokens += tokens
            files.append({
                "name": f.name,
                "tokens": tokens,
                "size_chars": len(content),
            })
    return {
        "component": "Core Rules (.claude/rules/core/) — Lazy",
        "path": str(CORE_RULES_DIR.relative_to(REPO_ROOT)),
        "lazy_tokens": total_tokens,
        "always_loaded": False,
        "files": files,
        "file_count": len(files),
    }

def measure_skills_lazy() -> dict[str, Any]:
    """Skills — metadata loaded at startup, body on-demand. Uses skills index for accuracy."""
    # Try to load from skills index first
    index_file = QA_HOME / "skills-index" / "index.json"
    if index_file.exists():
        try:
            index = json.loads(index_file.read_text(encoding="utf-8"))
            skills_data = index.get("skills", {})
            meta_tokens = sum(s.get("meta_tokens", 0) for s in skills_data.values())
            body_tokens = sum(s.get("body_tokens", 0) for s in skills_data.values())
            skills = [
                {
                    "name": name,
                    "meta_tokens": data.get("meta_tokens", 0),
                    "body_tokens": data.get("body_tokens", 0),
                    "total_if_loaded": data.get("meta_tokens", 0) + data.get("body_tokens", 0),
                }
                for name, data in skills_data.items()
            ]
            return {
                "component": "Skills (metadata at startup, body lazy)",
                "path": str(SKILLS_DIR.relative_to(REPO_ROOT)),
                "tokens": meta_tokens,
                "body_tokens": body_tokens,
                "total_if_all_loaded": meta_tokens + body_tokens,
                "always_loaded": True,
                "skills": skills,
                "skill_count": len(skills_data),
            }
        except Exception:
            pass
    
    # Fallback: scan directly
    meta_tokens = 0
    body_tokens = 0
    skills = []
    if SKILLS_DIR.exists():
        for skill_dir in sorted(SKILLS_DIR.iterdir()):
            if not skill_dir.is_dir():
                continue
            skill_md = skill_dir / "SKILL.md"
            if not skill_md.exists():
                continue
            content = read_file(skill_md)
            meta, body = extract_frontmatter(content)
            name_desc = f"{meta.get('name', '')} {meta.get('description', '')} {meta.get('tools', '')}"
            meta_t = estimate_tokens(name_desc)
            body_t = estimate_tokens(body)
            meta_tokens += meta_t
            body_tokens += body_t
            skills.append({
                "name": skill_dir.name,
                "meta_tokens": meta_t,
                "body_tokens": body_t,
                "total_if_loaded": meta_t + body_t,
            })
    return {
        "component": "Skills (metadata at startup, body lazy)",
        "path": str(SKILLS_DIR.relative_to(REPO_ROOT)),
        "tokens": meta_tokens,
        "body_tokens": body_tokens,
        "total_if_all_loaded": meta_tokens + body_tokens,
        "always_loaded": True,
        "skills": skills,
        "skill_count": len(skills),
    }

def measure_project_files() -> dict[str, Any]:
    """Project files — lazy: only when accessed (uses project loader for accuracy)."""
    project_tokens = 0
    projects = []
    if PROJECTS_DIR.exists():
        for proj_dir in sorted(PROJECTS_DIR.iterdir()):
            if not proj_dir.is_dir():
                continue
            if proj_dir.name in ("_template", "EXAMPLE"):
                continue
            proj_md = proj_dir / "PROJECT.md"
            if not proj_md.exists():
                continue
            content = read_file(proj_md)
            tokens = estimate_tokens(content)
            project_tokens += tokens
            projects.append({
                "name": proj_dir.name,
                "tokens": tokens,
            })
    return {
        "component": "Project Files (Lazy: on access)",
        "path": str(PROJECTS_DIR.relative_to(REPO_ROOT)),
        "tokens": project_tokens,  # These are the file sizes, but they're lazy-loaded
        "always_loaded": False,
        "projects": projects,
        "project_count": len(projects),
    }

def measure_agents() -> dict[str, Any]:
    """Subagents — metadata only at startup (if referenced)."""
    agents_dir = REPO_ROOT / ".claude" / "agents"
    total = 0
    agents = []
    if agents_dir.exists():
        for f in sorted(agents_dir.glob("*.md")):
            content = read_file(f)
            meta, body = extract_frontmatter(content)
            # Only name/description/tools loaded at startup - truncate description to first sentence
            short_desc = meta.get('description', '').split('.')[0] + '.' if meta.get('description') else ''
            meta_tokens = estimate_tokens(f"{meta.get('name', '')} {short_desc} {meta.get('tools', '')}")
            total += meta_tokens
            agents.append({
                "name": f.stem,
                "meta_tokens": meta_tokens,
                "body_tokens": estimate_tokens(body),
            })
    return {
        "component": "Agents (Lazy: metadata only)",
        "path": str(agents_dir.relative_to(REPO_ROOT)),
        "tokens": total,
        "always_loaded": False,
        "agents": agents,
    }

# ─── Main ───────────────────────────────────────────────────────────────────────

def main() -> int:
    print("Measuring always-on tokens...\n")

    components = [
        measure_claude_md(),
        measure_core_rules(),
        measure_skills_lazy(),
        measure_project_files(),
        measure_agents(),
    ]

    # Calculate totals
    always_on = sum(c["tokens"] for c in components if c.get("always_loaded", False))
    lazy_total = sum(c.get("lazy_tokens", c.get("tokens", 0)) for c in components if not c.get("always_loaded", True))
    body_total = sum(c.get("body_tokens", 0) for c in components if "body_tokens" in c)
    total_if_all = always_on + lazy_total + body_total

    result = {
        "summary": {
            "always_on_tokens": always_on,
            "lazy_metadata_tokens": lazy_total,
            "lazy_bodies_tokens": body_total,
            "total_if_everything_loaded": total_if_all,
            "target_always_on_max": 2000,
            "target_met": always_on <= 2000,
        },
        "components": components,
    }

    # Output
    out_path = REPO_ROOT / "tests" / "baselines" / "tokens_baseline.json"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(result, indent=2))
    print(f"Results written to: {out_path.relative_to(REPO_ROOT)}")

    # Pretty print
    print(f"\n{'Component':<45} {'Always-On':>12} {'Lazy Meta':>12} {'Body':>12}")
    print("-" * 85)
    for c in components:
        always = c.get("tokens", 0) if c.get("always_loaded") else 0
        lazy = c.get("lazy_tokens", c.get("tokens", 0) if not c.get("always_loaded") else 0)
        body = c.get("body_tokens", 0)
        name = c["component"]
        print(f"{name:<45} {always:>12,} {lazy:>12,} {body:>12,}")

    print("-" * 85)
    print(f"{'TOTAL ALWAYS-ON':<45} {always_on:>12,} {'':>12} {'':>12}")
    print(f"{'Target (2000)':<45} {2000:>12,} {'':>12} {'':>12}")
    print(f"{'STATUS':<45} {'✅ PASS' if always_on <= 2000 else '❌ FAIL':>12}")

    return 0 if always_on <= 2000 else 1


if __name__ == "__main__":
    sys.exit(main())
