#!/usr/bin/env python3
"""
QA Snapshots — per-turn Git snapshots for agent undo and parallel-session safety.

Adapted from Microsoft FreeHand (MIT License, Copyright Microsoft Corporation).
FreeHand source: https://github.com/microsoft/FreeHand/blob/main/src/freehand/snapshots.py

This module gives an agent:
- Automatic checkpoint before each turn (async, non-blocking)
- `undo()` to revert the last turn's file changes with conflict detection
- `restore_to(commit)` to rewind multiple turns
- Safe parallel sessions in the same workspace via shared object store (alternates)
- Never writes to the project's own .git — uses a private repo under ~/.qa-home/snapshots/
"""

from __future__ import annotations

import contextlib
import difflib
import hashlib
import json
import os
import subprocess
import tempfile
import threading
import time
from pathlib import Path
from typing import Any, Callable, Optional

# ─── Configuration ──────────────────────────────────────────────────────────────
TIMEOUT_S = 30
MAX_FILE_BYTES = 1024 * 1024  # 1 MB — larger files left out of snapshots
ALWAYS_LEFT_OUT = [
    "node_modules/", ".venv/", "venv/", "__pycache__/", "*.pyc",
    ".mypy_cache/", ".pytest_cache/", ".ruff_cache/", ".tox/", ".DS_Store",
    "evidence/", ".mcp-out/", "*.log", "*.tmp", "*.bak",
]
GIT = ("git", "-c", "core.fsmonitor=false", "-c", "core.quotePath=false")
IDENTITY = [
    "-c", "user.name=qa-agent",
    "-c", "user.email=qa-agent@localhost",
    "-c", "commit.gpgsign=false",
]

# ─── Exceptions ─────────────────────────────────────────────────────────────────
class SnapshotError(Exception):
    """Snapshot operation failed (git error, timeout, permission, etc.)."""
    pass

class SnapshotConflict(SnapshotError):
    """A file was changed by someone else in the same lines the turn changed.
    Nothing was restored; use force=True to overwrite."""
    def __init__(self, paths: list[str]) -> None:
        self.paths = paths
        shown = ", ".join(paths[:10]) + (f" and {len(paths) - 10} more" if len(paths) > 10 else "")
        super().__init__(
            f"{shown} changed after the agent edited {'them' if len(paths) > 1 else 'it'}, "
            f"in the same places. Nothing was restored; those changes are kept."
        )

# ─── Helpers ────────────────────────────────────────────────────────────────────
def _literal(path: str) -> str:
    """Escape a path for use as a literal gitignore pattern."""
    out = "".join("\\" + ch if ch in "*?[]\\!#" else ch for ch in path)
    return out[:-1] + "\\ " if out.endswith(" ") else out


def _status(now: Any, result: Any) -> str:
    """A=added now, D=deleted now, M=modified."""
    return "D" if now is None else "A" if result is None else "M"


def _counts(old: bytes, new: bytes) -> tuple[int, int]:
    added = deleted = 0
    for op, i1, i2, j1, j2 in difflib.SequenceMatcher(
        None, old.splitlines(), new.splitlines(), autojunk=False
    ).get_opcodes():
        deleted += (i2 - i1) if op in ("replace", "delete") else 0
        added += (j2 - j1) if op in ("replace", "insert") else 0
    return added, deleted


def _git_common_dir(workdir: Path) -> Optional[str]:
    """Return the project's git common dir, or None."""
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    try:
        out = subprocess.run(
            [*GIT, "rev-parse", "--git-common-dir"],
            cwd=workdir, capture_output=True, text=True, timeout=TIMEOUT_S, env=env
        )
        return out.stdout.strip() if out.returncode == 0 else None
    except (OSError, subprocess.SubprocessError):
        return None


# ─── Main Class ─────────────────────────────────────────────────────────────────
class QASnapshots:
    """
    Per-session snapshot manager.

    Each workspace (project root) gets ONE shared snapshot repo at
    ~/.qa-home/snapshots/<workspace-name>-<hash16>/.
    Sessions in that workspace add checkpoints to it; they don't duplicate objects.
    The project's own .git is borrowed via alternates (read-only).
    """

    def __init__(
        self,
        session_dir: Path,
        workdir: Path,
        qa_home: Optional[Path] = None,
    ) -> None:
        self.session_dir = session_dir
        self.workdir = workdir.resolve()
        self.qa_home = qa_home or self._find_qa_home()
        self.index_file = session_dir / "snapshots.json"
        self.disabled: Optional[str] = None
        self.overwritten: Optional[tuple[str, list[str]]] = None
        self.lock = threading.RLock()
        self._held = 0
        self.left_out = 0

        # Legacy per-session repo (for backwards compat)
        self._legacy_dir = session_dir / "snapshots.git"

        # Disabled for home dir or root
        home = Path.home().resolve()
        if self.workdir in (home, Path("/")):
            self.disabled = f"undo is off when working directly in {self.workdir}"

    # ─── Path Resolution ────────────────────────────────────────────────────────

    def _find_qa_home(self) -> Path:
        """Walk up from workdir to find .qa-home marker or projects/ dir."""
        cur = self.workdir
        while cur != cur.parent:
            if (cur / ".qa-home").exists() or (cur / "projects").exists():
                return cur
            cur = cur.parent
        return Path.home() / ".qa-home"  # fallback

    @property
    def git_dir(self) -> Path:
        """The snapshot repo to use: legacy if exists, else shared."""
        if (self._legacy_dir / "HEAD").exists():
            return self._legacy_dir
        key = hashlib.sha256(str(self.workdir).encode("utf-8")).hexdigest()[:16]
        name = self.workdir.name or "root"
        return self.qa_home / "snapshots" / f"{name}-{key}"

    # ─── Locking ────────────────────────────────────────────────────────────────

    @contextlib.contextmanager
    def _locked(self):
        """One git operation at a time across threads AND processes (flock)."""
        with self.lock:
            if self._held:
                self._held += 1
                try:
                    yield
                finally:
                    self._held -= 1
                return
            self.git_dir.mkdir(parents=True, exist_ok=True)
            lock_file = self.git_dir / "qa_snapshots.lock"
            with open(lock_file, "a+") as f:
                try:
                    import fcntl
                    fcntl.flock(f, fcntl.LOCK_EX)
                except (ImportError, OSError):
                    pass  # thread lock still holds
                self._held = 1
                try:
                    yield
                finally:
                    self._held = 0

    # ─── Git Execution ──────────────────────────────────────────────────────────

    def _git(self, *args: str, check: bool = True) -> str:
        env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        try:
            with self._locked():
                out = subprocess.run(
                    [*GIT, f"--git-dir={self.git_dir}", f"--work-tree={self.workdir}", *IDENTITY, *args],
                    cwd=self.workdir, capture_output=True, encoding="utf-8",
                    errors="replace", timeout=TIMEOUT_S, env=env
                )
        except FileNotFoundError:
            raise SnapshotError("git is not installed") from None
        except subprocess.TimeoutExpired:
            raise SnapshotError(f"snapshot took longer than {TIMEOUT_S}s (too many files?)") from None
        if check and out.returncode != 0:
            raise SnapshotError((out.stderr or out.stdout).strip()[:500])
        return out.stdout

    # ─── Index (per-session list of checkpoints) ────────────────────────────────

    def entries(self) -> list[dict[str, Any]]:
        try:
            return json.loads(self.index_file.read_text(encoding="utf-8"))
        except (FileNotFoundError, ValueError):
            return []

    def _save_index(self, entries: list[dict[str, Any]]) -> None:
        self.index_file.write_text(json.dumps(entries, indent=1) + "\n", encoding="utf-8")

    # ─── Core Operations ────────────────────────────────────────────────────────

    def _borrow_objects(self) -> None:
        """In a git repo: read the project's objects instead of copying them."""
        common = _git_common_dir(self.workdir)
        if not common:
            return
        objects = (self.workdir / common).resolve() / "objects"
        if objects.is_dir() and objects.resolve() != (self.git_dir / "objects").resolve():
            (self.git_dir / "objects" / "info").mkdir(parents=True, exist_ok=True)
            (self.git_dir / "objects" / "info" / "alternates").write_text(
                str(objects) + "\n", encoding="utf-8"
            )

    def _leave_out_large(self) -> list[str]:
        """Exclude files > MAX_FILE_BYTES and nested repos from snapshots."""
        big, nested = [], []
        for path in self._git("ls-files", "--others", "--exclude-standard", "-z").split("\0"):
            if path.endswith("/"):
                nested.append(path)
                continue
            try:
                if path and (self.workdir / path).stat().st_size > MAX_FILE_BYTES:
                    big.append(path)
            except OSError:
                continue
        if big:
            with open(self.git_dir / "info" / "exclude", "a", encoding="utf-8") as f:
                f.write("".join("/" + _literal(p) + "\n" for p in big))
        self.left_out += len(big)
        return nested

    def _has_commit(self, path: str) -> bool:
        env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        try:
            return subprocess.run(
                [*GIT, "rev-parse", "--verify", "-q", "HEAD"],
                cwd=self.workdir / path, capture_output=True, timeout=TIMEOUT_S, env=env
            ).returncode == 0
        except (OSError, subprocess.SubprocessError):
            return False

    def _commit(self, message: str) -> str:
        with self._locked():
            if not (self.git_dir / "HEAD").exists():
                self._git("init", "-q")
                (self.git_dir / "info").mkdir(exist_ok=True)
                with open(self.git_dir / "info" / "exclude", "a", encoding="utf-8") as f:
                    f.write("\n".join(ALWAYS_LEFT_OUT) + "\n")
                (self.git_dir / "workdir").write_text(str(self.workdir) + "\n", encoding="utf-8")
                self._borrow_objects()

            unborn = [p for p in self._leave_out_large() if not self._has_commit(p)]
            self._git("add", "-A", "--", ".", *(f":(exclude,literal){p.rstrip('/')}" for p in unborn))
            self._git("commit", "-q", "--allow-empty", "--no-verify", "-m", message)
            return self._git("rev-parse", "HEAD").strip()

    def checkpoint(self, label: str) -> Optional[str]:
        """Record files as they are before a turn. Returns commit SHA or None if disabled."""
        if self.disabled:
            return None
        try:
            commit = self._commit(f"before: {label[:200]}")
        except SnapshotError as exc:
            self.disabled = f"undo off for this session: {exc}"
            return None
        entries = self.entries()
        entries.append({
            "commit": commit,
            "label": label[:200],
            "time": time.time(),
            "session": self.session_dir.name,
        })
        self._save_index(entries)
        return commit

    def checkpoint_async(self, label: str, callback: Callable[[Optional[str]], Any]) -> threading.Event:
        """Run checkpoint in background thread; callback(commit) when done.
        Returns an Event that is set when both checkpoint and callback complete."""
        done = threading.Event()

        def run() -> None:
            commit = None
            try:
                commit = self.checkpoint(label)
            finally:
                try:
                    callback(commit)
                finally:
                    done.set()
        threading.Thread(target=run, name="qa-snapshot", daemon=True).start()
        return done

    def finish(self, commit: str, end_label: str) -> None:
        """Mark the end of a turn by committing the current state as the turn-end boundary."""
        with self._locked():
            # Check for overlapping sessions before finalizing
            self._check_overlap(commit)
            # Create a commit representing the state at turn end
            end_commit = self._commit(f"after: {end_label[:200]}")
            entries = self.entries()
            for entry in entries:
                if entry["commit"] == commit:
                    entry.update(end=end_commit, end_label=end_label[:200], end_time=time.time())
            self._save_index(entries)

    def _check_overlap(self, commit: str) -> None:
        """Detect if another FINISHED session overlapped this turn in the same workspace."""
        entries = self.entries()
        turn_entry = next((e for e in entries if e["commit"] == commit), None)
        if not turn_entry:
            return
        first_time = turn_entry["time"]
        last_time = time.time()  # current time as turn end

        root = self.index_file.parent.parent
        for index in root.glob("*/snapshots.json"):
            if index == self.index_file:
                continue
            try:
                others = json.loads(index.read_text(encoding="utf-8"))
                # Config may not exist for raw QASnapshots usage; check workdir if available
                cfg_path = index.parent / "config.json"
                if cfg_path.exists():
                    cfg = json.loads(cfg_path.read_text(encoding="utf-8"))
                    if Path(cfg.get("workdir") or "/").resolve() != self.workdir.resolve():
                        continue
            except (OSError, ValueError):
                continue
            for other in others:
                other_owner = other.get("owner") or other.get("session")
                self_owner = self.index_file.parent.name
                if other_owner == self_owner:
                    continue
                if other.get("commit") == commit:
                    continue
                # Only check against FINISHED sessions (those with end_time)
                other_end = other.get("end_time")
                if other_end is None:
                    continue  # other session hasn't finished yet; not a completed turn
                other_start = other.get("time", 0)
                # Overlap if: other started before we ended AND other ended after we started
                if other_start < last_time and other_end > first_time:
                    raise SnapshotError(
                        f"Another session ({other_owner or 'unknown'}) overlapped this turn "
                        f"in the same folder. Authorship is ambiguous; "
                        f"review the diff and restore individual changes in Git, or use "
                        f"separate worktrees for parallel work."
                    )

    # ─── Restore Planning ───────────────────────────────────────────────────────

    def _tree(self, commit: str, paths: list[str]) -> dict[str, tuple[str, str]]:
        """path -> (mode, object-id) in commit for given paths."""
        wanted, found = set(paths), {}
        for i in range(0, len(paths), 200):
            for row in self._git("ls-tree", "-r", "-z", "--full-tree", commit, "--", *paths[i:i+200]).split("\0"):
                meta, _, path = row.partition("\t")
                if path in wanted:
                    mode, _, oid = meta.split(" ")
                    found[path] = (mode, oid)
        return found

    def _blob(self, oid: str) -> bytes:
        env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        out = subprocess.run(
            [*GIT, f"--git-dir={self.git_dir}", "cat-file", "blob", oid],
            capture_output=True, timeout=TIMEOUT_S, env=env
        )
        if out.returncode != 0:
            raise SnapshotError(out.stderr.decode("utf-8", "replace").strip()[:500])
        return out.stdout

    def _text(self, version: Any) -> Optional[bytes]:
        if isinstance(version, tuple):
            version = self._blob(version[1]) if version[0] in ("100644", "100755") else None
        return version if isinstance(version, bytes) and b"\0" not in version else None

    def _merge(self, ours: Any, base: Any, theirs: Any) -> Optional[bytes]:
        """Apply (base→theirs) onto ours. Returns merged bytes or None on conflict."""
        texts = [self._text(v) for v in (ours, base, theirs)]
        if any(t is None for t in texts):
            return None
        with tempfile.TemporaryDirectory(prefix="qa-merge-") as tmp:
            names = []
            for name, data in zip(("current", "turn-end", "turn-start"), texts):
                (Path(tmp) / name).write_bytes(data)
                names.append(str(Path(tmp) / name))
            try:
                out = subprocess.run([*GIT, "merge-file", "-p", *names], capture_output=True, timeout=TIMEOUT_S)
            except (OSError, subprocess.SubprocessError):
                return None
        return out.stdout if out.returncode == 0 else None

    def _pairs(self, out: str) -> list[tuple[str, str]]:
        parts = [p for p in out.split("\0") if p]
        return [(parts[i], parts[i+1]) for i in range(0, len(parts)-1, 2)]

    def plan(self, entries: list[dict[str, Any]]) -> Optional[tuple[str, list[tuple[str, str, Any, str]]]]:
        """Plan a multi-turn restore. Returns (now_commit, steps) where each step is
        (path, how, result, source_commit). how = 'restore' | 'kept' | 'conflict'.
        Returns None if any entry lacks an 'end' boundary (old snapshots)."""
        if not entries or not all(e.get("end") for e in entries):
            return None

        # Check for overlapping sessions in same workspace
        root = self.index_file.parent.parent
        for index in root.glob("*/snapshots.json"):
            if index == self.index_file:
                continue
            try:
                others = json.loads(index.read_text(encoding="utf-8"))
                cfg = json.loads((index.parent / "config.json").read_text(encoding="utf-8"))
            except (OSError, ValueError):
                continue
            if Path(cfg.get("workdir") or "/").resolve() != self.workdir:
                continue
            for other in others:
                if other.get("owner") != index.parent.name or other.get("commit") in {e["commit"] for e in entries}:
                    continue
                if other.get("time", 0) < entries[-1]["end_time"] and other.get("end_time", float("inf")) > entries[0]["time"]:
                    raise SnapshotError(
                        "Another session overlapped this turn in the same folder. "
                        "Authorship ambiguous; use separate worktrees for parallel work."
                    )

        now = self._commit("before safe restore")
        # Only consider entries that have an end boundary
        entries_with_end = [e for e in entries if e.get("end")]
        if not entries_with_end:
            return None
        owned = sorted({
            p for e in entries_with_end
            for _, p in self._pairs(self._git("diff", "--name-status", "--no-renames", "-z", e["commit"], e["end"]))
        })
        trees = {c: self._tree(c, owned) for c in {now, *(e[k] for e in entries_with_end for k in ("commit", "end"))}}
        out = []
        for path in owned:
            result: Any = trees[now].get(path)
            how, source = "restore", now
            for entry in reversed(entries_with_end):
                before, after = trees[entry["commit"]].get(path), trees[entry["end"]].get(path)
                if before == after:
                    continue
                if result == after:
                    result, source = before, entry["commit"]
                    continue
                merged = self._merge(result, after, before)
                if merged is None:
                    how, source = "conflict", entries_with_end[0]["commit"]
                    result = trees[source].get(path)
                    break
                result, how = merged, "kept"
            unchanged = (
                result == trees[now].get(path) or
                isinstance(result, bytes) and result == self._text(trees[now].get(path))
            )
            if not unchanged:
                out.append((path, how, result, source))
        return now, out

    # ─── Public API ─────────────────────────────────────────────────────────────

    def undo(self, require_end: bool = False, force: bool = False) -> Optional[tuple[dict[str, Any], list[tuple[str, str]]]]:
        """Revert the last turn's edits. Returns (checkpoint_entry, changes) or None."""
        entries = self.entries()
        if not entries:
            return None
        last = entries[-1]
        with self._locked():
            planned = self.plan([last])
            if require_end and planned is None:
                raise SnapshotError(
                    "This checkpoint has no recorded turn end. Authorship cannot be established; "
                    "inspect the diff and restore individual files in Git instead."
                )
            changes = self._restore(last["commit"]) if planned is None else self._apply(*planned, force=force)
            self._save_index(entries[:-1])
        return last, changes

    def restore_to(self, commit: str, require_end: bool = False, force: bool = False) -> list[tuple[str, str]]:
        """Rewind all turns from commit onward. Drops those checkpoints."""
        with self._locked():
            entries = self.entries()
            at = next((i for i, e in enumerate(entries) if e["commit"] == commit), len(entries))
            planned = self.plan(entries[at:])
            if require_end and planned is None:
                raise SnapshotError("These checkpoints have no recorded turn end. Use Git to restore reviewed files.")
            changes = self._restore(commit) if planned is None else self._apply(*planned, force=force)
            self._save_index(entries[:at])
        return changes

    def preview_restore_to(self, commit: str) -> list[dict[str, Any]]:
        """What would restore_to(commit) do? Returns list of file status dicts."""
        with self._locked():
            entries = self.entries()
            at = next((i for i, e in enumerate(entries) if e["commit"] == commit), len(entries))
            planned = self.plan(entries[at:])
            if planned is None:
                raise SnapshotError("These checkpoints have no recorded turn end. Use Git to restore reviewed files.")
            now, steps = planned
            current = self._tree(now, [path for path, *_ in steps])
            self._check_restore([(_status(current.get(path), result), path) for path, _, result, _ in steps])
            stats: dict[str, dict[str, Any]] = {}
            for source in {source for _, how, result, source in steps if not isinstance(result, bytes)}:
                paths = [path for path, _, result, s in steps if s == source and not isinstance(result, bytes)]
                stats.update({f["path"]: f for f in self.diff(now, source, max_chars=0, paths=paths)["files"]})
            files = []
            for path, how, result, _ in steps:
                row = {
                    "path": path,
                    "status": _status(current.get(path), result),
                    "kept": how == "kept",
                    "conflict": how == "conflict",
                    "binary": False,
                    "added": 0,
                    "deleted": 0,
                }
                if isinstance(result, bytes):
                    old = self._text(current.get(path)) or b""
                    row.update(zip(("added", "deleted"), _counts(old, result)))
                elif path in stats:
                    row.update({k: stats[path][k] for k in ("binary", "added", "deleted")})
                files.append(row)
            return files

    def restore_paths(self, commit: str, paths: list[str]) -> list[tuple[str, str]]:
        """Restore only specific paths since commit; checkpoint stays."""
        wanted = set(paths)
        with self._locked():
            return self._restore(commit, [c for c in self.changes_since(commit) if c[1] in wanted])

    def diff(
        self,
        commit: str,
        to: Optional[str] = None,
        max_chars: int = 400_000,
        path: str = "",
        paths: Optional[list[str]] = None
    ) -> dict[str, Any]:
        """Diff between commit and to (or current files)."""
        spec = ["--", path] if path else ["--", *(f":(literal){p}" for p in paths)] if paths else []
        with self._locked():
            to = to or self._commit("now")
            status = dict(reversed(pair) for pair in self._pairs(
                self._git("diff", "--name-status", "--no-renames", "-z", commit, to, *spec)))
            files = []
            for row in self._git("diff", "--numstat", "--no-renames", "-z", commit, to, *spec).split("\0"):
                added, _, rest = row.partition("\t")
                deleted, _, path = rest.partition("\t")
                if path:
                    files.append({
                        "path": path,
                        "status": status.get(path, "M"),
                        "binary": added == "-",
                        "added": int(added) if added.isdigit() else 0,
                        "deleted": int(deleted) if deleted.isdigit() else 0,
                    })
            patch = (
                self._git("diff", "--no-renames", "--no-color", "--no-ext-diff", "--unified=3", commit, to, *spec)
                if max_chars else ""
            )
        cut = len(patch) > max_chars
        return {"commit": commit, "to": to, "files": files, "patch": patch[:max_chars], "cut": cut}

    def changes_since(self, commit: str) -> list[tuple[str, str]]:
        """(status, path) for files changed since commit."""
        now = self._commit("now")
        out = self._git("diff", "--name-status", "--no-renames", "-z", commit, now)
        parts = [p for p in out.split("\0") if p]
        return [(parts[i], parts[i+1]) for i in range(0, len(parts)-1, 2)]

    # ─── Internal Restore ───────────────────────────────────────────────────────

    def _check_restore(self, changes: list[tuple[str, str]]) -> None:
        """Prevent restoring into nested git repos (would lose their history)."""
        def check(directory: Path) -> None:
            try:
                (directory / ".git").lstat()
            except (FileNotFoundError, NotADirectoryError):
                return
            path = directory.relative_to(self.workdir).as_posix()
            raise SnapshotError(
                f"Cannot restore files: nested Git repository at {path}. "
                "The checkpoint does not contain its files or history. "
                "No files were changed; checkpoints were kept. "
                "Restore other files individually or use Git for this repository."
            )

        def unreadable(error: OSError) -> None:
            raise error

        checked: set[Path] = set()
        try:
            for _, path in changes:
                target = self.workdir / path
                for parent in target.parents:
                    if parent == self.workdir or parent in checked:
                        break
                    check(parent)
                    checked.add(parent)
                if target.is_dir() and not target.is_symlink():
                    for directory, _, _ in os.walk(target, onerror=unreadable, followlinks=False):
                        check(Path(directory))
        except OSError as exc:
            raise SnapshotError(f"Cannot check restore paths: {exc}. No files were changed.") from None

    def _remove(self, path: str) -> None:
        import shutil
        target = self.workdir / path
        try:
            if target.is_dir() and not target.is_symlink():
                shutil.rmtree(target)
            else:
                target.unlink()
        except FileNotFoundError:
            pass
        parent = target.parent
        while parent != self.workdir and parent.is_dir() and not any(parent.iterdir()):
            parent.rmdir()
            parent = parent.parent

    def _clear_dir(self, path: str) -> None:
        import shutil
        target = self.workdir / path
        if target.is_dir() and not target.is_symlink():
            shutil.rmtree(target)

    def _restore(self, commit: str, changes: Optional[list[tuple[str, str]]] = None) -> list[tuple[str, str]]:
        if changes is None:
            changes = self.changes_since(commit)
        self._check_restore(changes)
        to_checkout = []
        for status, path in changes:
            if status == "A":
                self._remove(path)
            else:
                self._clear_dir(path)
                to_checkout.append(path)
        for i in range(0, len(to_checkout), 200):
            self._git("checkout", commit, "--", *to_checkout[i:i+200])
        return changes

    def _apply(
        self,
        now: str,
        steps: list[tuple[str, str, Any, str]],
        force: bool = False
    ) -> list[tuple[str, str]]:
        conflicts = [path for path, how, _, _ in steps if how == "conflict"]
        if conflicts and not force:
            raise SnapshotConflict(conflicts)
        current = self._tree(now, [path for path, *_ in steps])
        changes = [(_status(current.get(path), result), path) for path, _, result, _ in steps]
        self._check_restore(changes)
        by_source: dict[str, list[str]] = {}
        for path, _, result, source in steps:
            if result is None:
                self._remove(path)
            elif isinstance(result, bytes):
                self._clear_dir(path)
                (self.workdir / path).parent.mkdir(parents=True, exist_ok=True)
                (self.workdir / path).write_bytes(result)
            else:
                self._clear_dir(path)
                by_source.setdefault(source, []).append(path)
        for source, paths in by_source.items():
            for i in range(0, len(paths), 200):
                self._git("checkout", source, "--", *paths[i:i+200])
        self.overwritten = (now, conflicts) if conflicts else None
        return changes


# ─── CLI for manual testing ────────────────────────────────────────────────────
if __name__ == "__main__":
    import sys
    if len(sys.argv) < 2:
        print("Usage: qa_snapshots.py <session_dir> <workdir> [checkpoint|undo|diff|restore] [args...]")
        sys.exit(1)
    session_dir = Path(sys.argv[1])
    workdir = Path(sys.argv[2])
    snap = QASnapshots(session_dir, workdir)
    cmd = sys.argv[3] if len(sys.argv) > 3 else "checkpoint"
    if cmd == "checkpoint":
        label = sys.argv[4] if len(sys.argv) > 4 else "manual"
        commit = snap.checkpoint(label)
        print(f"Checkpoint: {commit}")
    elif cmd == "undo":
        res = snap.undo()
        if res:
            entry, changes = res
            print(f"Undid: {entry['label']}")
            for status, path in changes:
                print(f"  {status} {path}")
        else:
            print("Nothing to undo")
    elif cmd == "diff":
        commit = sys.argv[4]
        d = snap.diff(commit)
        print(f"Commit: {d['commit']} → {d['to']}")
        for f in d["files"]:
            print(f"  {f['status']} {f['path']} (+{f['added']}/-{f['deleted']})")
    elif cmd == "restore":
        commit = sys.argv[4]
        changes = snap.restore_to(commit)
        for status, path in changes:
            print(f"  {status} {path}")
    else:
        print(f"Unknown command: {cmd}")
        sys.exit(1)