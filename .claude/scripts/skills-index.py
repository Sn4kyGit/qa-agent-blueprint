#!/usr/bin/env python3
"""
Skills Lazy Index — loads skill metadata at startup, body on-demand.

Usage:
  python skills-index.py --list               # List all skills with metadata
  python skills-index.py <skill-name>         # Load skill (cache if available)
  python skills-index.py --search <keyword>   # Search skills by keyword
  python skills-index.py --all                # Load all skills (for debugging)
  python skills-index.py --build              # Build/rebuild the index
  python skills-index.py --json               # Output as JSON

Index cached in ~/.qa-home/skills-index/
"""

from __future__ import annotations

import json
import os
import sys
import re
from pathlib import Path
from typing import Any, Optional

REPO_ROOT = Path(__file__).resolve().parents[2]
SKILLS_DIR = REPO_ROOT / ".claude" / "skills"
QA_HOME = Path(os.environ.get("QA_HOME", Path.home() / ".qa-home"))
INDEX_DIR = QA_HOME / "skills-index"
INDEX_FILE = INDEX_DIR / "index.json"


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


def estimate_tokens(text: str) -> int:
    """Rough token estimate: ~1.3 tokens per word for English text."""
    words = len(re.findall(r"\b\w+\b", text))
    return int(words * 1.3)


def scan_skills() -> dict[str, dict]:
    """Scan all skills and extract metadata."""
    skills = {}
    if not SKILLS_DIR.exists():
        return skills
    
    for skill_dir in sorted(SKILLS_DIR.iterdir()):
        if not skill_dir.is_dir():
            continue
        skill_md = skill_dir / "SKILL.md"
        if not skill_md.exists():
            continue
        
        content = read_file(skill_md)
        meta, body = extract_frontmatter(content)
        
        name = skill_dir.name
        # Required frontmatter fields
        skill_name = meta.get("name", name)
        description = meta.get("description", "")
        tools = meta.get("tools", "")
        license_ = meta.get("license", "")
        
        # Build metadata record - use only skill name for token efficiency (description in body)
        name_desc = skill_name
        skills[name] = {
            "name": skill_name,
            "dir": name,
            "description": description,
            "tools": tools,
            "license": license_,
            "file": str(skill_md.relative_to(REPO_ROOT)),
            "meta_tokens": estimate_tokens(name_desc),
            "body_tokens": estimate_tokens(body),
        }
    
    return skills


def build_index() -> dict:
    """Build the skills index and save to file."""
    INDEX_DIR.mkdir(parents=True, exist_ok=True)
    skills = scan_skills()
    
    index = {
        "version": 1,
        "skills": skills,
        "total_skills": len(skills),
        "total_meta_tokens": sum(s["meta_tokens"] for s in skills.values()),
        "total_body_tokens": sum(s["body_tokens"] for s in skills.values()),
    }
    
    INDEX_FILE.write_text(json.dumps(index, indent=2))
    return index


def load_index() -> dict:
    """Load the skills index from cache, or build if missing."""
    if INDEX_FILE.exists():
        try:
            return json.loads(INDEX_FILE.read_text(encoding="utf-8"))
        except Exception:
            pass
    return build_index()


def get_skill_dir(skill_name: str) -> Optional[Path]:
    """Get the skill directory path."""
    skill_dir = SKILLS_DIR / skill_name
    if skill_dir.exists() and (skill_dir / "SKILL.md").exists():
        return skill_dir
    return None


def load_skill(skill_name: str, use_cache: bool = True) -> Optional[str]:
    """Load a skill's SKILL.md content. Checks cache first."""
    index = load_index()
    skill = index.get("skills", {}).get(skill_name)
    if not skill:
        return None
    
    # Check cache first
    cache_dir = INDEX_DIR / "cache"
    cache_dir.mkdir(parents=True, exist_ok=True)
    cache_file = cache_dir / f"{skill_name}.md"
    
    if use_cache and cache_file.exists():
        content = cache_file.read_text(encoding="utf-8")
        return f"# {skill_name} (cached)\n{content}"
    
    # Load from source
    skill_dir = get_skill_dir(skill_name)
    if not skill_dir:
        return None
    
    content = read_file(skill_dir / "SKILL.md")
    if not content:
        return None
    
    # Cache it
    if use_cache:
        cache_file.write_text(content, encoding="utf-8")
    
    return f"# {skill_name}\n{content}"


def search_skills(keyword: str) -> list[str]:
    """Search skills by keyword in name, description, or tools."""
    index = load_index()
    keyword = keyword.lower()
    matches = []
    for name, skill in index.get("skills", {}).items():
        haystack = f"{name} {skill.get('description', '')} {skill.get('tools', '')}".lower()
        if keyword in haystack:
            matches.append(name)
    return matches


def list_skills(json_output: bool = False) -> list[dict]:
    """List all skills with metadata."""
    index = load_index()
    skills_list = []
    for name, skill in index.get("skills", {}).items():
        record = {
            "name": name,
            "display_name": skill.get("name", name),
            "description": skill.get("description", "")[:80],
            "tools": skill.get("tools", ""),
            "license": skill.get("license", ""),
            "meta_tokens": skill.get("meta_tokens", 0),
            "body_tokens": skill.get("body_tokens", 0),
        }
        skills_list.append(record)
    
    if json_output:
        print(json.dumps(skills_list, indent=2))
    return skills_list


def main() -> int:
    import argparse
    parser = argparse.ArgumentParser(description="Skills Lazy Index - metadata at startup, body on-demand")
    parser.add_argument("skill", nargs="?", help="Skill name to load")
    parser.add_argument("--list", action="store_true", help="List all skills with metadata")
    parser.add_argument("--search", help="Search skills by keyword")
    parser.add_argument("--build", action="store_true", help="Build/rebuild the index")
    parser.add_argument("--all", action="store_true", help="Load all skills")
    parser.add_argument("--json", action="store_true", help="Output as JSON")
    parser.add_argument("--no-cache", action="store_true", help="Skip cache")
    parser.add_argument("--rebuild", action="store_true", help="Force rebuild index")
    
    args = parser.parse_args()
    
    if args.rebuild:
        build_index()
        if not args.build:
            return 0
    
    if args.build:
        index = build_index()
        print(f"Built index: {index['total_skills']} skills, {index['total_meta_tokens']} meta tokens, {index['total_body_tokens']} body tokens")
        return 0
    
    if args.list:
        skills = list_skills(json_output=args.json)
        if not args.json:
            print(f"Available Skills ({len(skills)}):")
            for s in skills:
                print(f"  {s['name']:30} — {s['description']}")
                print(f"    Tools: {s['tools']}")
                print(f"    Meta: {s['meta_tokens']} tokens, Body: {s['body_tokens']} tokens")
        return 0
    
    if args.search:
        matches = search_skills(args.search)
        if args.json:
            print(json.dumps(matches))
        else:
            print(f"Skills matching '{args.search}':")
            for m in matches:
                print(f"  {m}")
        return 0
    
    if args.all:
        index = load_index()
        for name in index.get("skills", {}):
            content = load_skill(name, use_cache=not args.no_cache)
            if content:
                print(f"\n=== {name} ===")
                print(content[:500])
                print("..." if len(content) > 500 else "")
        return 0
    
    if not args.skill:
        parser.print_help()
        return 1
    
    # Check cache first
    if not args.no_cache:
        # Try cached
        cache_dir = INDEX_DIR / "cache"
        cache_file = cache_dir / f"{args.skill}.md"
        if cache_file.exists():
            content = cache_file.read_text(encoding="utf-8")
            print(f"# {args.skill} (cached)")
            print(content)
            return 0
    
    content = load_skill(args.skill, use_cache=not args.no_cache)
    if not content:
        print(f"Error: Skill '{args.skill}' not found", file=sys.stderr)
        return 1
    
    print(content)
    return 0


if __name__ == "__main__":
    import re
    sys.exit(main())