#!/usr/bin/env python3
"""
Project Files Lazy Loader — loads PROJECT.md and learnings.md on demand.

Usage:
  python load-project.py <PROJECT_KEY>         # Load project (cache if available)
  python load-project.py <PROJECT_KEY> --product <PRODUCT_KEY>  # Load product file
  python load-project.py --list                # List all projects
  python load-project.py --search <keyword>    # Search projects by keyword
  python load-project.py --all                 # Load all projects
  python load-project.py --json                # Output as JSON

Cache: ~/.qa-home/projects-cache/
"""

from __future__ import annotations

import json
import os
import sys
import re
from pathlib import Path
from typing import Any, Optional

REPO_ROOT = Path(__file__).resolve().parents[2]
PROJECTS_DIR = REPO_ROOT / "projects"
QA_HOME = Path(os.environ.get("QA_HOME", Path.home() / ".qa-home"))
INDEX_DIR = QA_HOME / "projects-cache"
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


def find_project_dir(project_key: str) -> Optional[Path]:
    """Find the project directory by key."""
    # Exact match first
    proj_dir = PROJECTS_DIR / project_key
    if proj_dir.exists() and (proj_dir / "PROJECT.md").exists():
        return proj_dir
    # Case-insensitive fallback
    for d in PROJECTS_DIR.iterdir():
        if d.is_dir() and d.name.lower() == project_key.lower():
            if (d / "PROJECT.md").exists():
                return d
    return None


def find_product_dir(project_key: str, product_key: str) -> Optional[Path]:
    """Find the product directory by key within a project."""
    project_dir = find_project_dir(project_key)
    if not project_dir:
        return None
    products_dir = project_dir / "products"
    if not products_dir.exists():
        return None
    # Exact match
    prod_dir = products_dir / product_key
    if prod_dir.exists() and (prod_dir / "PRODUCT.md").exists():
        return prod_dir
    # Case-insensitive fallback
    for d in (products_dir).iterdir():
        if d.is_dir() and d.name.lower() == product_key.lower():
            if (d / "PRODUCT.md").exists():
                return d
    return None


def load_project_file(project_key: str, file_name: str = "PROJECT.md") -> Optional[str]:
    """Load a project file (PROJECT.md or learnings.md)."""
    project_dir = find_project_dir(project_key)
    if not project_dir:
        return None
    file_path = project_dir / file_name
    if not file_path.exists():
        return None
    content = file_path.read_text(encoding="utf-8")
    return f"# {project_key}/{file_name}\n{content}"


def load_product_file(project_key: str, product_key: str, file_name: str = "PRODUCT.md") -> Optional[str]:
    """Load a product file (PRODUCT.md or learnings.md)."""
    product_dir = find_product_dir(project_key, product_key)
    if not product_dir:
        return None
    file_path = product_dir / file_name
    if not file_path.exists():
        return None
    content = file_path.read_text(encoding="utf-8")
    return f"# {project_key}/{product_key}/{file_name}\n{content}"


def list_projects() -> list[dict]:
    """List all projects with basic metadata."""
    projects = []
    if not PROJECTS_DIR.exists():
        return []
    for d in sorted(PROJECTS_DIR.iterdir()):
        if not d.is_dir():
            continue
        if d.name in ("_template", "EXAMPLE"):
            continue
        proj_md = d / "PROJECT.md"
        if not proj_md.exists():
            continue
        content = read_file(proj_md)
        meta, body = extract_frontmatter(content)
        projects.append({
            "key": d.name,
            "name": meta.get("JIRA project key", d.name),
            "description": meta.get("Basics", {}).get("Name", "") if isinstance(meta.get("Basics"), dict) else "",
            "has_products": (d / "products").exists(),
            "products": [p.name for p in (d / "products").iterdir()] if (d / "products").exists() else [],
        })
    return projects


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


def read_file(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8")
    except Exception:
        return ""


def get_cache_dir() -> Path:
    """Get or create the projects cache directory."""
    cache_dir = QA_HOME / "projects-cache"
    cache_dir.mkdir(parents=True, exist_ok=True)
    return cache_dir


def get_cached_project(project_key: str, file_name: str = "PROJECT.md") -> Optional[str]:
    """Get project file from cache if available."""
    cache_dir = get_cache_dir()
    cache_file = cache_dir / f"{project_key}_{file_name}.md"
    if cache_file.exists():
        content = cache_file.read_text(encoding="utf-8")
        return f"# {project_key}/{file_name} (cached)\n{content}"
    return None


def cache_project(project_key: str, content: str, file_name: str = "PROJECT.md") -> None:
    """Cache a project file for the session."""
    cache_dir = get_cache_dir()
    cache_file = cache_dir / f"{project_key}_{file_name}.md"
    cache_file.write_text(content, encoding="utf-8")


def load_project(project_key: str, file_name: str = "PROJECT.md", use_cache: bool = True) -> Optional[str]:
    """Load a project file (checks cache first)."""
    if use_cache:
        cached = get_cached_project(project_key, file_name)
        if cached:
            return cached
    
    content = load_project_file(project_key, file_name)
    if not content:
        return None
    
    if use_cache:
        cache_dir = get_cache_dir()
        cache_file = QA_HOME / "projects-cache" / f"{project_key}_{file_name}.md"
        cache_dir.mkdir(parents=True, exist_ok=True)
        cache_file = Path("~/.qa-home/projects-cache").expanduser() / f"{project_key}_{file_name}.md"
        cache_file.parent.mkdir(parents=True, exist_ok=True)
        cache_file.write_text(content.split('\n', 1)[1] if '\n' in content else content, encoding="utf-8")
    
    return content


def load_product(project_key: str, product_key: str, file_name: str = "PRODUCT.md", use_cache: bool = True) -> Optional[str]:
    """Load a product file (checks cache first)."""
    cache_dir = Path("~/.qa-home/projects-cache").expanduser()
    cache_file = cache_dir / f"{project_key}_{product_key}_{file_name}.md"
    
    if use_cache and cache_file.exists():
        content = cache_file.read_text(encoding="utf-8")
        return f"# {project_key}/{product_key}/{file_name} (cached)\n{content}"
    
    content = load_product_file(project_key, product_key, file_name)
    if not content:
        return None
    
    cache_dir.mkdir(parents=True, exist_ok=True)
    cache_file.write_text(content.split('\n', 1)[1] if '\n' in content else content, encoding="utf-8")
    
    return content


def list_projects() -> list[dict]:
    """List all projects with metadata."""
    projects = []
    if not PROJECTS_DIR.exists():
        return []
    for d in sorted(PROJECTS_DIR.iterdir()):
        if not d.is_dir():
            continue
        if d.name in ("_template", "EXAMPLE"):
            continue
        proj_md = d / "PROJECT.md"
        if not proj_md.exists():
            continue
        content = read_file(proj_md)
        meta, body = extract_frontmatter(content)
        # Try to extract JIRA project key from frontmatter or content
        jira_key = None
        for line in body.split('\n'):
            if "JIRA project key" in line or "project key" in line.lower():
                jira_key = line
                break
        projects.append({
            "key": d.name,
            "jira_key": jira_key,
            "has_products": (d / "products").exists(),
            "products": [p.name for p in (d / "products").iterdir()] if (d / "products").exists() else [],
        })
    return projects


def search_projects(keyword: str) -> list[str]:
    """Search projects by keyword in name or content."""
    keyword = keyword.lower()
    matches = []
    if not PROJECTS_DIR.exists():
        return []
    for d in sorted(PROJECTS_DIR.iterdir()):
        if not d.is_dir() or d.name in ("_template", "EXAMPLE"):
            continue
        proj_md = d / "PROJECT.md"
        if not proj_md.exists():
            continue
        content = read_file(proj_md).lower()
        if keyword in content or keyword in d.name.lower():
            matches.append(d.name)
    return matches


def load_learnings(project_key: str, use_cache: bool = True) -> Optional[str]:
    """Load project learnings.md."""
    return load_project(project_key, "learnings.md", use_cache=use_cache)


def load_product_learnings(project_key: str, product_key: str, use_cache: bool = True) -> Optional[str]:
    """Load product learnings.md."""
    return load_product(project_key, product_key, "learnings.md", use_cache=use_cache)


def main() -> int:
    import argparse
    parser = argparse.ArgumentParser(description="Project Files Lazy Loader")
    parser.add_argument("project", nargs="?", help="Project key to load")
    parser.add_argument("--product", help="Product key (for product files)")
    parser.add_argument("--file", default="PROJECT.md", help="File to load (PROJECT.md, learnings.md, etc.)")
    parser.add_argument("--list", action="store_true", help="List all projects")
    parser.add_argument("--search", help="Search projects by keyword")
    parser.add_argument("--all", action="store_true", help="Load all projects")
    parser.add_argument("--json", action="store_true", help="Output as JSON")
    parser.add_argument("--no-cache", action="store_true", help="Skip cache")
    parser.add_argument("--rebuild", action="store_true", help="Force rebuild (no-op, kept for compatibility)")
    
    args = parser.parse_args()
    
    if args.list:
        projects = list_projects()
        if args.json:
            print(json.dumps(projects, indent=2))
        else:
            print(f"Available Projects ({len(projects)}):")
            for p in projects:
                print(f"  {p['key']:20} {p.get('jira_key', '')}")
                if p.get('has_products'):
                    print(f"    Products: {', '.join(p['products'])}")
        return 0
    
    if args.search:
        matches = search_projects(args.search)
        if args.json:
            print(json.dumps(matches))
        else:
            print(f"Projects matching '{args.search}':")
            for m in matches:
                print(f"  {m}")
        return 0
    
    if args.all:
        projects = list_projects()
        for p in projects:
            content = load_project(p['key'], "PROJECT.md", use_cache=not args.no_cache)
            if content:
                print(f"\n=== {p['key']} ===")
                print(content[:500])
                print("..." if len(content) > 500 else "")
        return 0
    
    if not args.project:
        parser.print_help()
        return 1
    
    # Load project file
    if not args.no_cache:
        cached = get_cached_project(args.project, args.file)
        if cached:
            print(cached)
            return 0
    
    if args.product:
        content = load_product(args.project, args.product, args.file, use_cache=not args.no_cache)
    else:
        content = load_project(args.project, args.file, use_cache=not args.no_cache)
    
    if not content:
        print(f"Error: Project '{args.project}' or file '{args.file}' not found", file=sys.stderr)
        return 1
    
    print(content)
    return 0


if __name__ == "__main__":
    import json
    sys.exit(main())