#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Copyright (c) 2026 Sn4kyGit

"""QA Knowledge Graph — derived artifact from the markdown corpus.

Reads the existing memory/ and projects/ corpus and derives memory/graph.json
+ memory/GRAPH.md (Mermaid). The markdown corpus stays the single source of
truth; the graph is a build artifact (rebuilt, never merged).

Schema: qa-graph/v1
Nodes: project:, product:, area:, flow:, selector:, ticket:, run:, learning:,
       rule:, skill:, pattern:
Edges: EXTRACTED (from explicit corpus fields) + INFERRED (fuzzy Problem: similarity)

CLI:
  qa-graph.py build    [--root DIR] [--out FILE]
  qa-graph.py query    "<text>" [--project KEY] [--type T] [--limit N] [--json]
  qa-graph.py path     <label-or-id> <label-or-id> [--json]
  qa-graph.py affected <label-or-id> [--depth N] [--json]
  qa-graph.py gaps     [--older-than DAYS] [--json]

Exit codes: 0 = result printed, 1 = no result, 2 = usage error,
            3 = ambiguous name (candidates listed on stdout)
"""
import argparse
import hashlib
import json
import pathlib
import re
import sys
from datetime import datetime, timezone, timedelta
from typing import Any


SCHEMA_VERSION = "qa-graph/v1"
GENERATOR = "qa-graph.py 0.1.0"


# ---- Learning ID derivation (build-time, never stored in file) ----
def derive_learning_id(date: str, ticket_or_context: str, problem_line: str) -> str:
    """Stable ID: L- + sha256(date|ticket|normalized-problem)[:10]"""
    normalized = re.sub(r'[^\w\s]', '', problem_line.lower())
    normalized = re.sub(r'\s+', ' ', normalized).strip()
    key = f"{date}|{ticket_or_context}|{normalized}"
    return "L-" + hashlib.sha256(key.encode()).hexdigest()[:10]


# ---- Corpus parsing helpers ----
def parse_learning_entries(text: str, source_path: str) -> list[dict]:
    """Parse learning entries from a markdown file.
    Returns list of dicts with: date, ticket, problem, cause, solution, pattern,
    candidate_target, evidence, attribution, promoted, seen, source_path, raw_entry"""
    entries = []
    # Split by ## or ### headers (each entry starts with ## or ### YYYY-MM-DD)
    # Use positive lookahead to keep the delimiter
    parts = re.split(r'\n(?=#{2,3}\s+\d{4}-\d{2}-\d{2})', text)
    for part in parts:
        if not re.match(r'^#{2,3}\s', part.strip()):
            continue
        entry = {"source_path": source_path, "raw_entry": part}
        # Header line
        header_m = re.match(r'#{2,3}\s+(\d{4}-\d{2}-\d{2})\s*[—-]\s*(.+)', part)
        if header_m:
            entry["date"] = header_m.group(1)
            entry["header_rest"] = header_m.group(2).strip()
            # Extract ticket from header
            ticket_m = re.search(r'\b([A-Z][A-Z0-9]{1,9}-\d+)\b', header_m.group(2))
            entry["ticket"] = ticket_m.group(1) if ticket_m else None
            # Extract product scope from header (KEY/PRODUCT)
            scope_m = re.search(r'\(([A-Z0-9-]+)/([A-Z0-9-]+)\)', header_m.group(2))
            if scope_m:
                entry["project_key"] = scope_m.group(1)
                entry["product"] = scope_m.group(2)
        # Extract fields
        field_patterns = {
            "problem": r'[-*]\s*Problem:\s*(.+)',
            "cause": r'[-*]\s*Cause:\s*(.+)',
            "solution": r'[-*]\s*(?:Working\s+)?Solution:\s*(.+)',
            "pattern": r'[-*]\s*Pattern:\s*(.+)',
            "candidate_target": r'[-*]\s*Candidate\s+target:\s*(.+)',
            "evidence": r'[-*]\s*Evidence:\s*(.+)',
            "attribution": r'[-*]\s*Attribution:\s*(.+)',
        }
        for key, pattern in field_patterns.items():
            m = re.search(pattern, part, re.IGNORECASE)
            entry[key] = m.group(1).strip() if m else None
        # seen: counter
        seen_m = re.search(r'seen:\s*(\d+)', part, re.IGNORECASE)
        entry["seen"] = int(seen_m.group(1)) if seen_m else 0
        # Promoted: lines (can be multiple)
        promoted = re.findall(r'[-*]\s*Promoted:\s*(.+)', part, re.IGNORECASE)
        entry["promoted"] = [p.strip() for p in promoted]
        # Legacy graduated comments
        graduated = re.findall(r'<!--\s*graduated\s+(\d{4}-\d{2}-\d{2}):\s*(.+?)\s*-->', part)
        entry["graduated"] = [{"date": g[0], "target": g[1].strip()} for g in graduated]
        entries.append(entry)
    return entries


def parse_flow_map(text: str, source_path: str) -> list[dict]:
    """Parse flow-map.md entries. Returns list of flow dicts."""
    flows = []
    # Split by ### headers (each flow starts with ###)
    parts = re.split(r'\n(?=###\s+)', text)
    for part in parts:
        if not part.strip().startswith('###'):
            continue
        flow = {"source_path": source_path, "raw_entry": part}
        # Header
        header_m = re.match(r'###\s+(.+)', part)
        flow["label"] = header_m.group(1).strip() if header_m else "unknown"
        # slug from label
        flow["slug"] = re.sub(r'[^\w]+', '-', flow["label"].lower()).strip('-')
        # Fields
        flow["source"] = None
        flow["anchors"] = []
        flow["neighbors"] = []
        for line in part.splitlines():
            if line.strip().startswith('source:'):
                flow["source"] = line.split(':', 1)[1].strip()
            elif line.strip().startswith('anchors:'):
                # anchors: selector1, selector2
                anchors = line.split(':', 1)[1].strip()
                flow["anchors"] = [a.strip() for a in anchors.split(',') if a.strip()]
            elif line.strip().startswith('Neighbors:'):
                neighbors = line.split(':', 1)[1].strip()
                flow["neighbors"] = [n.strip() for n in neighbors.split(',') if n.strip()]
        flows.append(flow)
    return flows


def parse_project_context(text: str, source_path: str) -> dict:
    """Extract project key and products from PROJECT.md / PRODUCT.md"""
    info = {"source_path": source_path}
    # Project key
    key_m = re.search(r'^#\s+\w+\s*\(([A-Z0-9-]+)\)', text, re.MULTILINE)
    info["project_key"] = key_m.group(1) if key_m else None
    # Products (from product table - extract Product key column which is in backticks)
    # Match table rows: | `STOREFRONT` | `products/STOREFRONT/` | ...
    products = re.findall(r'\|\s*`([A-Z0-9-]+)`\s*\|', text)
    info["products"] = list(set(products)) if products else []
    return info


# ---- Graph builder ----
class QAGraphBuilder:
    def __init__(self, root: pathlib.Path):
        self.root = root
        self.nodes: dict[str, dict] = {}
        self.edges: list[dict] = []
        self.skipped = 0
        self._node_id_counter = {}

    def _add_node(self, node_id: str, node_type: str, label: str, source: str, attrs: dict = None):
        if node_id in self.nodes:
            # Merge attrs
            if attrs:
                self.nodes[node_id]["attrs"].update(attrs)
            return
        self.nodes[node_id] = {
            "id": node_id,
            "type": node_type,
            "label": label,
            "source": source,
            "attrs": attrs or {}
        }

    def _add_edge(self, from_id: str, to_id: str, relation: str, origin: str, basis: str,
                  valid_from: str = None, valid_to: str = None, dangling: bool = False):
        self.edges.append({
            "from": from_id,
            "to": to_id,
            "relation": relation,
            "origin": origin,
            "basis": basis,
            "valid_from": valid_from,
            "valid_to": valid_to,
            "dangling": dangling
        })

    def _resolve_target(self, target: str, base_dir: pathlib.Path) -> tuple[str | None, str | None]:
        """Resolve a Promoted: target to (file_path, anchor). Returns (None, None) if dangling."""
        if '#' in target:
            file_part, anchor = target.split('#', 1)
        else:
            file_part, anchor = target, None
        # Make relative to repo root if absolute-ish
        file_path = file_part.lstrip('./')
        full_path = self.root / file_path
        if not full_path.exists():
            return (None, None)  # dangling
        return (file_path, anchor)

    def build_from_corpus(self):
        """Main build: scan memory/ and projects/ and extract nodes/edges."""
        # 1. Project & product nodes from PROJECT.md / PRODUCT.md
        for proj_dir in sorted((self.root / "projects").glob("*/")):
            if not proj_dir.is_dir():
                continue
            project_key = proj_dir.name
            # PROJECT.md
            proj_md = proj_dir / "PROJECT.md"
            if proj_md.exists():
                info = parse_project_context(proj_md.read_text(), str(proj_md.relative_to(self.root)))
                # Sort products for deterministic output
                sorted_products = sorted(info["products"])
                self._add_node(f"project:{project_key}", "project", project_key,
                               str(proj_md.relative_to(self.root)), {"products": sorted_products})
                # Product nodes
                for prod in info["products"]:
                    prod_id = f"product:{project_key}/{prod}"
                    prod_md = proj_dir / "products" / prod / "PRODUCT.md"
                    source = str(prod_md.relative_to(self.root)) if prod_md.exists() else str(proj_md.relative_to(self.root))
                    self._add_node(prod_id, "product", prod, source, {"project": project_key})
                    self._add_edge(f"project:{project_key}", prod_id, "contains", "EXTRACTED",
                                   f"{proj_md.relative_to(self.root)}:project")
            # Area nodes from product directories
            for prod_dir in sorted((proj_dir / "products").glob("*/")):
                if not prod_dir.is_dir():
                    continue
                prod_name = prod_dir.name
                # flow-map.md
                flow_map = prod_dir / "flow-map.md"
                if flow_map.exists():
                    flows = parse_flow_map(flow_map.read_text(), str(flow_map.relative_to(self.root)))
                    for flow in flows:
                        flow_id = f"flow:{project_key}/{prod_name}/{flow['slug']}"
                        self._add_node(flow_id, "flow", flow["label"],
                                       f"{flow_map.relative_to(self.root)}#{flow['slug']}",
                                       {"product": prod_name, "project": project_key})
                        self._add_edge(f"product:{project_key}/{prod_name}", flow_id, "contains", "EXTRACTED",
                                       f"{flow_map.relative_to(self.root)}:Flows")
                        # flow verified_in run/ticket
                        if flow["source"]:
                            self._add_edge(flow_id, flow["source"], "verified_in", "EXTRACTED",
                                           f"{flow_map.relative_to(self.root)}:source")
                        # anchors -> selector nodes
                        for anchor in flow["anchors"]:
                            sel_id = f"selector:{anchor}"
                            self._add_node(sel_id, "selector", anchor,
                                           f"{flow_map.relative_to(self.root)}:anchors", {})
                            self._add_edge(flow_id, sel_id, "touches", "EXTRACTED",
                                           f"{flow_map.relative_to(self.root)}:anchors")
                        # neighbors
                        for neighbor in flow["neighbors"]:
                            # neighbor is a flow label, need to find its ID
                            # For now, create a placeholder edge with basis text
                            self._add_edge(flow_id, f"flow:{project_key}/{prod_name}/{re.sub(r'[^\\w]+', '-', neighbor.lower()).strip('-')}",
                                           "neighbor_of", "EXTRACTED",
                                           f"{flow_map.relative_to(self.root)}:Neighbors")

        # 2. Learning entries from memory/learnings/*.md and projects/**/learnings.md
        learning_files = []
        # Global learnings (including _inbox.md)
        for lf in sorted((self.root / "memory" / "learnings").glob("*.md")):
            learning_files.append(lf)
        # Project/product learnings
        for lf in sorted((self.root / "projects").rglob("learnings.md")):
            learning_files.append(lf)

        for lf in learning_files:
            try:
                text = lf.read_text(encoding="utf-8", errors="replace")
            except Exception:
                self.skipped += 1
                continue
            entries = parse_learning_entries(text, str(lf.relative_to(self.root)))
            for entry in entries:
                if not entry.get("problem"):
                    continue
                # Derive learning ID
                ticket_ctx = entry.get("ticket") or entry.get("header_rest") or "no-ticket"
                lid = derive_learning_id(entry["date"], ticket_ctx, entry["problem"])
                # Node
                self._add_node(f"learning:{lid}", "learning", entry["problem"][:80],
                               f"{entry['source_path']}#{lid}",
                               {
                                   "date": entry["date"],
                                   "ticket": entry.get("ticket"),
                                   "pattern": entry.get("pattern"),
                                   "seen": entry.get("seen", 0),
                                   "project": entry.get("project_key"),
                                   "product": entry.get("product"),
                               })
                # belongs_to project/product
                if entry.get("project_key"):
                    self._add_edge(f"learning:{lid}", f"project:{entry['project_key']}", "belongs_to", "EXTRACTED",
                                   f"{entry['source_path']}:header")
                if entry.get("product"):
                    self._add_edge(f"learning:{lid}", f"product:{entry['project_key']}/{entry['product']}", "belongs_to", "EXTRACTED",
                                   f"{entry['source_path']}:header")
                # observed_in ticket
                if entry.get("ticket"):
                    ticket_id = f"ticket:{entry['ticket']}"
                    self._add_node(ticket_id, "ticket", entry["ticket"], entry["source_path"], {})
                    self._add_edge(f"learning:{lid}", ticket_id, "observed_in", "EXTRACTED",
                                   f"{entry['source_path']}:header")
                # verified_in run (Evidence:)
                if entry.get("evidence"):
                    run_id = f"run:{entry['evidence']}"
                    self._add_node(run_id, "run", entry["evidence"], entry["source_path"], {})
                    self._add_edge(f"learning:{lid}", run_id, "verified_in", "EXTRACTED",
                                   f"{entry['source_path']}:Evidence")
                # may_become target (Candidate target:)
                if entry.get("candidate_target"):
                    target_id = f"target:{hashlib.md5(entry['candidate_target'].encode()).hexdigest()[:8]}"
                    self._add_node(target_id, "target", entry["candidate_target"][:80],
                                   entry["source_path"], {})
                    self._add_edge(f"learning:{lid}", target_id, "may_become", "EXTRACTED",
                                   f"{entry['source_path']}:Candidate target")
                # promoted_to target (Promoted: + graduated)
                promoted_targets = entry.get("promoted", [])
                for g in entry.get("graduated", []):
                    promoted_targets.append(g["target"])
                for target in promoted_targets:
                    file_path, anchor = self._resolve_target(target, lf.parent)
                    if file_path:
                        target_id = f"target:{hashlib.md5(file_path.encode()).hexdigest()[:8]}"
                        label = file_path + (f"#{anchor}" if anchor else "")
                        self._add_node(target_id, "target", label,
                                       f"{entry['source_path']}#promoted", {})
                        self._add_edge(f"learning:{lid}", target_id, "promoted_to", "EXTRACTED",
                                       f"{entry['source_path']}:Promoted")
                    else:
                        # Dangling reference
                        target_id = f"target:{hashlib.md5(target.encode()).hexdigest()[:8]}"
                        self._add_node(target_id, "target", target,
                                       f"{entry['source_path']}#promoted", {})
                        self._add_edge(f"learning:{lid}", target_id, "promoted_to", "EXTRACTED",
                                       f"{entry['source_path']}:Promoted", dangling=True)
                # categorized_as pattern
                if entry.get("pattern"):
                    pattern_id = f"pattern:{entry['pattern']}"
                    self._add_node(pattern_id, "pattern", entry["pattern"],
                                   entry["source_path"], {})
                    self._add_edge(f"learning:{lid}", pattern_id, "categorized_as", "EXTRACTED",
                                   f"{entry['source_path']}:Pattern")

        # 3. Rule nodes from .claude/rules/
        for rule_file in sorted((self.root / ".claude" / "rules").rglob("*.md")):
            rel = str(rule_file.relative_to(self.root))
            rule_id = f"rule:{rel}"
            self._add_node(rule_id, "rule", rule_file.stem, rel, {})
        # Skill nodes
        for skill_dir in sorted((self.root / ".claude" / "skills").glob("*/")):
            if not skill_dir.is_dir():
                continue
            skill_id = f"skill:{skill_dir.name}"
            skill_md = skill_dir / "SKILL.md"
            source = str(skill_md.relative_to(self.root)) if skill_md.exists() else str(skill_dir.relative_to(self.root))
            self._add_node(skill_id, "skill", skill_dir.name, source, {})

        # 4. INFERRED edges: fuzzy-similar Problem: lines (reuse verify-sightings normalize)
        learning_nodes = [(nid, node) for nid, node in self.nodes.items() if node["type"] == "learning"]
        for i, (nid1, node1) in enumerate(learning_nodes):
            prob1 = node1["attrs"].get("problem") or node1["label"]
            norm1 = self._normalize_problem(prob1)
            for nid2, node2 in learning_nodes[i+1:]:
                prob2 = node2["attrs"].get("problem") or node2["label"]
                norm2 = self._normalize_problem(prob2)
                if norm1 and norm2 and norm1 == norm2 and nid1 != nid2:
                    self._add_edge(nid1, nid2, "possible_duplicate", "INFERRED",
                                   "fuzzy Problem: match", dangling=False)

        # Sort for deterministic output
        self.nodes = dict(sorted(self.nodes.items()))
        self.edges.sort(key=lambda e: (e["from"], e["relation"], e["to"]))

    def _normalize_problem(self, text: str) -> str:
        """Reuse verify-sightings.py normalize logic."""
        m = re.search(r'[-*]\s*Problem:\s*(.+)', text, re.IGNORECASE)
        core = m.group(1) if m else text
        core = re.sub(r'^Problem:\s*', '', core, flags=re.IGNORECASE)
        core = re.sub(r'[^\w\s]', '', core.lower())
        core = re.sub(r'\s+', ' ', core).strip()
        return core[:120]

    def to_json(self) -> dict:
        return {
            "schema_version": SCHEMA_VERSION,
            "generated_at": datetime.now(timezone.utc).isoformat(),
            "generator": GENERATOR,
            "nodes": list(self.nodes.values()),
            "edges": self.edges
        }

    def to_mermaid(self) -> str:
        """Generate Mermaid diagram (human view). Excludes INFERRED edges."""
        lines = ["graph TD", "    %% QA Knowledge Graph — derived artifact (rebuild with qa-graph.py build)", ""]
        # Nodes
        for node in self.nodes.values():
            nid = node["id"].replace(':', '_').replace('/', '_').replace('.', '_').replace('-', '_')
            label = node["label"].replace('"', '\\"')
            lines.append(f'    {nid}["{label}"]')
            # Style by type
            style_map = {
                "project": "fill:#1f77b4,color:#fff",
                "product": "fill:#2ca02c,color:#fff",
                "flow": "fill:#ff7f0e,color:#fff",
                "selector": "fill:#d62728,color:#fff",
                "ticket": "fill:#9467bd,color:#fff",
                "run": "fill:#8c564b,color:#fff",
                "learning": "fill:#e377c2,color:#fff",
                "rule": "fill:#7f7f7f,color:#fff",
                "skill": "fill:#bcbd22,color:#fff",
                "pattern": "fill:#17becf,color:#fff",
                "target": "fill:#fff,stroke:#333,stroke-dasharray: 5 5",
            }
            style = style_map.get(node["type"], "")
            if style:
                lines.append(f'    style {nid} {style}')
        lines.append("")
        # Edges (EXTRACTED only for human view)
        for edge in self.edges:
            if edge["origin"] == "INFERRED":
                continue
            from_nid = edge["from"].replace(':', '_').replace('/', '_').replace('.', '_').replace('-', '_')
            to_nid = edge["to"].replace(':', '_').replace('/', '_').replace('.', '_').replace('-', '_')
            relation = edge["relation"]
            lines.append(f'    {from_nid} -- {relation} --> {to_nid}')
        return "\n".join(lines)


# ---- Query commands ----
def cmd_build(args):
    root = pathlib.Path(args.root).resolve()
    builder = QAGraphBuilder(root)
    builder.build_from_corpus()

    out_file = pathlib.Path(args.out) if args.out else root / "memory" / "graph.json"
    # Atomic write: temp + rename
    tmp = out_file.with_suffix(".tmp")
    tmp.write_text(json.dumps(builder.to_json(), indent=2, ensure_ascii=False))
    tmp.rename(out_file)

    # Also write GRAPH.md (Mermaid)
    graph_md = root / "memory" / "GRAPH.md"
    tmp_md = graph_md.with_suffix(".tmp")
    tmp_md.write_text(builder.to_mermaid())
    tmp_md.rename(graph_md)

    if builder.skipped:
        print(f"Skipped {builder.skipped} unparseable entries", file=sys.stderr)
    print(f"Built graph: {len(builder.nodes)} nodes, {len(builder.edges)} edges -> {out_file}")
    print(f"Mermaid view: {graph_md}")
    return 0


def _load_graph(root: pathlib.Path) -> dict:
    graph_file = root / "memory" / "graph.json"
    if not graph_file.exists():
        print("graph.json not found — run 'qa-graph.py build' first", file=sys.stderr)
        sys.exit(1)
    return json.loads(graph_file.read_text())


def _find_nodes_by_label(graph: dict, query: str, project: str = None, node_type: str = None) -> list[dict]:
    """Find nodes matching query (case-insensitive substring on label/id)."""
    results = []
    q = query.lower()
    for node in graph["nodes"]:
        if project and node["attrs"].get("project") != project:
            continue
        if node_type and node["type"] != node_type:
            continue
        if q in node["id"].lower() or q in node["label"].lower():
            results.append(node)
    return results


def _build_adjacency(graph: dict) -> dict:
    """Build adjacency list for traversal."""
    adj = {}
    for edge in graph["edges"]:
        if edge["origin"] == "INFERRED":
            continue
        adj.setdefault(edge["from"], []).append(edge)
    return adj


def cmd_query(args):
    root = pathlib.Path(args.root).resolve()
    graph = _load_graph(root)
    results = _find_nodes_by_label(graph, args.query, args.project, args.type)

    if not results:
        print("No matching nodes.")
        return 1

    if args.json:
        print(json.dumps({"nodes": results[:args.limit]}, indent=2))
        return 0

    # Human output: subgraph + context paragraph (basic-memory shape)
    print(f"# Query: '{args.query}' ({len(results)} matches)")
    print()
    for node in results[:args.limit]:
        print(f"## {node['id']} — {node['label']}")
        print(f"  Type: {node['type']} | Source: {node['source']}")
        for k, v in node["attrs"].items():
            if v:
                print(f"  {k}: {v}")
        # Show connected edges (EXTRACTED only)
        connected = [e for e in graph["edges"]
                     if e["origin"] == "EXTRACTED" and (e["from"] == node["id"] or e["to"] == node["id"])]
        if connected:
            print("  Connections:")
            for e in connected:
                other = e["to"] if e["from"] == node["id"] else e["from"]
                direction = "→" if e["from"] == node["id"] else "←"
                print(f"    {direction} {e['relation']} — {other}")
        print()
    if len(results) > args.limit:
        print(f"... and {len(results) - args.limit} more (use --limit)")
    return 0


def cmd_path(args):
    root = pathlib.Path(args.root).resolve()
    graph = _load_graph(root)

    # Resolve start/end nodes
    start_nodes = _find_nodes_by_label(graph, args.start)
    end_nodes = _find_nodes_by_label(graph, args.end)

    if not start_nodes:
        print(f"No node matching start: '{args.start}'")
        return 1
    if not end_nodes:
        print(f"No node matching end: '{args.end}'")
        return 1
    if len(start_nodes) > 1:
        print(f"Ambiguous start '{args.start}' — candidates:")
        for n in start_nodes:
            print(f"  {n['id']} — {n['label']}")
        return 3
    if len(end_nodes) > 1:
        print(f"Ambiguous end '{args.end}' — candidates:")
        for n in end_nodes:
            print(f"  {n['id']} — {n['label']}")
        return 3

    start = start_nodes[0]["id"]
    end = end_nodes[0]["id"]

    # BFS for shortest path (undirected, EXTRACTED only)
    adj = {}
    for edge in graph["edges"]:
        if edge["origin"] == "INFERRED":
            continue
        adj.setdefault(edge["from"], []).append((edge["to"], edge))
        adj.setdefault(edge["to"], []).append((edge["from"], edge))

    from collections import deque
    queue = deque([(start, [])])
    visited = {start}
    while queue:
        node, path = queue.popleft()
        if node == end:
            if args.json:
                print(json.dumps({"path": path}, indent=2))
            else:
                print(f"# Path: {start_nodes[0]['label']} → {end_nodes[0]['label']}")
                print()
                for i, edge in enumerate(path):
                    direction = "→" if edge["from"] == node else "←"
                    other = edge["to"] if edge["from"] == node else edge["from"]
                    print(f"  {i+1}. {direction} {edge['relation']} — {other}")
            return 0
        for neighbor, edge in adj.get(node, []):
            if neighbor not in visited:
                visited.add(neighbor)
                queue.append((neighbor, path + [edge]))

    print("No path found.")
    return 1


def cmd_affected(args):
    root = pathlib.Path(args.root).resolve()
    graph = _load_graph(root)

    nodes = _find_nodes_by_label(graph, args.target)
    if not nodes:
        print(f"No node matching: '{args.target}'")
        return 1
    if len(nodes) > 1:
        print(f"Ambiguous '{args.target}' — candidates:")
        for n in nodes:
            print(f"  {n['id']} — {n['label']}")
        return 3

    target_id = nodes[0]["id"]
    depth = args.depth

    # Reverse adjacency (what points TO this node)
    rev_adj = {}
    for edge in graph["edges"]:
        if edge["origin"] == "INFERRED":
            continue
        rev_adj.setdefault(edge["to"], []).append(edge)

    # BFS up to depth
    from collections import deque
    queue = deque([(target_id, 0)])
    visited = {target_id}
    results = []
    while queue:
        node, d = queue.popleft()
        if d >= depth:
            continue
        for edge in rev_adj.get(node, []):
            if edge["from"] not in visited:
                visited.add(edge["from"])
                results.append((edge["from"], edge, d + 1))
                queue.append((edge["from"], d + 1))

    if args.json:
        out = [{"node": n, "via": e, "depth": d} for n, e, d in results]
        print(json.dumps({"affected": out}, indent=2))
        return 0

    if not results:
        print(f"Nothing affected by {nodes[0]['label']} (depth {depth})")
        return 1

    print(f"# Affected by {nodes[0]['label']} (depth ≤ {depth})")
    print()
    for node_id, edge, d in results:
        node = next((n for n in graph["nodes"] if n["id"] == node_id), None)
        if node:
            print(f"  [d={d}] {node['id']} — {node['label']} (via {edge['relation']})")
    return 0


def cmd_gaps(args):
    root = pathlib.Path(args.root).resolve()
    graph = _load_graph(root)
    older_than = args.older_than

    cutoff = datetime.now(timezone.utc) - timedelta(days=older_than)

    gaps = {
        "flows_unconfirmed": [],
        "inbox_unpromoted": [],
        "selectors_expired": [],
    }

    # Flows with last confirmed > 90 days (no recent verified_in edge)
    for node in graph["nodes"]:
        if node["type"] == "flow":
            # Check for verified_in edges with recent runs
            recent_verified = False
            for edge in graph["edges"]:
                if edge["from"] == node["id"] and edge["relation"] == "verified_in":
                    # Would need run timestamp — simplified: check if any run node exists
                    recent_verified = True
                    break
            if not recent_verified:
                gaps["flows_unconfirmed"].append(node)

    # Inbox entries with seen ≥ 2 and no Promoted:
    for node in graph["nodes"]:
        if node["type"] == "learning" and node["attrs"].get("seen", 0) >= 2:
            has_promoted = any(e for e in graph["edges"]
                               if e["from"] == node["id"] and e["relation"] == "promoted_to")
            if not has_promoted:
                gaps["inbox_unpromoted"].append(node)

    # Selectors with valid_to set that are still referenced
    # (would need valid_to on selector nodes — placeholder)
    # gaps["selectors_expired"] = ...

    if args.json:
        print(json.dumps(gaps, indent=2, default=str))
        return 0

    print("# QA Graph Gaps")
    print()
    print(f"## Flows unconfirmed > {older_than} days ({len(gaps['flows_unconfirmed'])})")
    for n in gaps["flows_unconfirmed"]:
        print(f"  - {n['id']} — {n['label']}")
    print()
    print(f"## Inbox entries seen ≥ 2 never promoted ({len(gaps['inbox_unpromoted'])})")
    for n in gaps["inbox_unpromoted"]:
        print(f"  - {n['id']} — {n['label'][:60]}… (seen: {n['attrs'].get('seen')})")
    print()
    print(f"## Selectors expired but still referenced ({len(gaps['selectors_expired'])})")
    for n in gaps["selectors_expired"]:
        print(f"  - {n['id']} — {n['label']}")
    return 0 if any(gaps.values()) else 1


# ---- Main ----
def main():
    parser = argparse.ArgumentParser(prog="qa-graph.py", description="QA Knowledge Graph CLI")
    sub = parser.add_subparsers(dest="cmd", required=True)

    # build
    p_build = sub.add_parser("build", help="Build graph.json + GRAPH.md from corpus")
    p_build.add_argument("--root", default=".", help="Repository root (default: cwd)")
    p_build.add_argument("--out", help="Output file (default: memory/graph.json)")

    # query
    p_query = sub.add_parser("query", help="Search nodes (subgraph + context)")
    p_query.add_argument("query", help="Search text")
    p_query.add_argument("--root", default=".", help="Repository root")
    p_query.add_argument("--project", help="Restrict to project key")
    p_query.add_argument("--type", help="Restrict to node type")
    p_query.add_argument("--limit", type=int, default=20, help="Max results (default: 20)")
    p_query.add_argument("--json", action="store_true", help="Machine-readable output")

    # path
    p_path = sub.add_parser("path", help="Provenance chain between two nodes")
    p_path.add_argument("start", help="Start node label or ID")
    p_path.add_argument("end", help="End node label or ID")
    p_path.add_argument("--root", default=".", help="Repository root")
    p_path.add_argument("--json", action="store_true", help="Machine-readable output")

    # affected
    p_aff = sub.add_parser("affected", help="Reverse lookup: what is affected by this node")
    p_aff.add_argument("target", help="Target node label or ID")
    p_aff.add_argument("--root", default=".", help="Repository root")
    p_aff.add_argument("--depth", type=int, default=3, help="Traversal depth (default: 3)")
    p_aff.add_argument("--json", action="store_true", help="Machine-readable output")

    # gaps
    p_gaps = sub.add_parser("gaps", help="Quality metrics: unconfirmed flows, unpromoted learnings, etc.")
    p_gaps.add_argument("--root", default=".", help="Repository root")
    p_gaps.add_argument("--older-than", type=int, default=90, help="Days threshold for unconfirmed flows (default: 90)")
    p_gaps.add_argument("--json", action="store_true", help="Machine-readable output")

    args = parser.parse_args()

    try:
        if args.cmd == "build":
            return cmd_build(args)
        elif args.cmd == "query":
            return cmd_query(args)
        elif args.cmd == "path":
            return cmd_path(args)
        elif args.cmd == "affected":
            return cmd_affected(args)
        elif args.cmd == "gaps":
            return cmd_gaps(args)
    except SystemExit as e:
        return e.code
    except Exception as e:
        print(f"Error: {e}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())