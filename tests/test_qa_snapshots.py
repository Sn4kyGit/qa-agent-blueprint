#!/usr/bin/env python3
"""Unit tests for qa_snapshots module."""

from __future__ import annotations

import tempfile
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from qa_snapshots import QASnapshots, SnapshotError, SnapshotConflict


def test_basic_checkpoint_finish_undo():
    """Basic checkpoint -> modify -> finish -> undo restores original."""
    with tempfile.TemporaryDirectory() as tmp:
        session_dir = Path(tmp) / "session"
        workdir = Path(tmp) / "work"
        session_dir.mkdir()
        workdir.mkdir()
        (workdir / "hello.txt").write_text("hello")

        snap = QASnapshots(session_dir, workdir)
        commit = snap.checkpoint("before")
        (workdir / "hello.txt").write_text("hello world")
        (workdir / "new.txt").write_text("new file")
        snap.finish(commit, "after")

        entry, changes = snap.undo()
        assert entry["label"] == "before"
        assert (workdir / "hello.txt").read_text() == "hello"
        assert not (workdir / "new.txt").exists()
        print("✅ test_basic_checkpoint_finish_undo")


def test_async_checkpoint():
    """Async checkpoint works and can be finished."""
    with tempfile.TemporaryDirectory() as tmp:
        session_dir = Path(tmp) / "session"
        workdir = Path(tmp) / "work"
        session_dir.mkdir()
        workdir.mkdir()
        (workdir / "hello.txt").write_text("hello")

        snap = QASnapshots(session_dir, workdir)
        done = snap.checkpoint_async("async test", lambda c: None)
        done.wait()
        (workdir / "hello.txt").write_text("hello world")
        snap.finish(done, "async turn")

        entry, changes = snap.undo()
        assert entry["label"] == "async test"
        assert (workdir / "hello.txt").read_text() == "hello"
        print("✅ test_async_checkpoint")


def test_diff_and_preview():
    """diff() and preview_restore_to() work correctly."""
    with tempfile.TemporaryDirectory() as tmp:
        session_dir = Path(tmp) / "session"
        workdir = Path(tmp) / "work"
        session_dir.mkdir()
        workdir.mkdir()
        (workdir / "hello.txt").write_text("hello")

        snap = QASnapshots(session_dir, workdir)
        commit = snap.checkpoint("before")
        (workdir / "hello.txt").write_text("hello world")
        (workdir / "new.txt").write_text("new file")
        snap.finish(commit, "after")

        diff = snap.diff(commit)
        assert len(diff["files"]) == 2
        preview = snap.preview_restore_to(commit)
        assert len(preview) == 2
        print("✅ test_diff_and_preview")


def test_restore_paths():
    """restore_paths() restores only specified files."""
    with tempfile.TemporaryDirectory() as tmp:
        session_dir = Path(tmp) / "session"
        workdir = Path(tmp) / "work"
        session_dir.mkdir()
        workdir.mkdir()
        (workdir / "hello.txt").write_text("hello")

        snap = QASnapshots(session_dir, workdir)
        commit = snap.checkpoint("before")
        (workdir / "hello.txt").write_text("hello world")
        (workdir / "new.txt").write_text("new file")
        snap.finish(commit, "after")

        (workdir / "hello.txt").write_text("modified again")
        (workdir / "another.txt").write_text("another")
        changes = snap.restore_paths(commit, ["hello.txt"])
        assert (workdir / "hello.txt").read_text() == "hello"
        assert (workdir / "another.txt").read_text() == "another"
        print("✅ test_restore_paths")


def test_conflict_detection():
    """Conflict detected when external process modifies same file."""
    with tempfile.TemporaryDirectory() as tmp:
        session_dir = Path(tmp) / "session"
        workdir = Path(tmp) / "work"
        session_dir.mkdir()
        workdir.mkdir()
        (workdir / "hello.txt").write_text("hello")

        snap = QASnapshots(session_dir, workdir)
        commit = snap.checkpoint("before")
        (workdir / "hello.txt").write_text("hello world")
        snap.finish(commit, "after")

        # External modification
        (workdir / "hello.txt").write_text("someone else")

        from qa_snapshots import SnapshotConflict
        try:
            snap.undo()
            assert False, "should have raised SnapshotConflict"
        except SnapshotConflict as e:
            assert e.paths == ["hello.txt"]

        # Force should work
        entry, changes = snap.undo(force=True)
        assert (workdir / "hello.txt").read_text() == "hello"
        print("✅ test_conflict_detection")


def test_overlap_detection():
    """Parallel finished sessions in same workspace detected."""
    with tempfile.TemporaryDirectory() as tmp:
        session_dir1 = Path(tmp) / "session1"
        session_dir2 = Path(tmp) / "session2"
        workdir = Path(tmp) / "work"
        session_dir1.mkdir()
        session_dir2.mkdir()
        workdir.mkdir()
        (workdir / "hello.txt").write_text("hello")

        snap1 = QASnapshots(session_dir1, workdir)
        snap2 = QASnapshots(session_dir2, workdir)

        commit1 = snap1.checkpoint("s1")
        (workdir / "hello.txt").write_text("s1")
        commit2 = snap2.checkpoint("s2")
        (workdir / "hello.txt").write_text("s2")

        snap1.finish(commit1, "s1 done")
        try:
            snap2.finish(commit2, "s2 done")
            assert False, "should have raised SnapshotError"
        except SnapshotError as e:
            assert "overlapped" in str(e)
        print("✅ test_overlap_detection")


if __name__ == "__main__":
    test_basic_checkpoint_finish_undo()
    test_async_checkpoint()
    test_diff_and_preview()
    test_restore_paths()
    test_conflict_detection()
    test_overlap_detection()
    print("\n✅ ALL QA_SNAPSHOTS TESTS PASSED")
