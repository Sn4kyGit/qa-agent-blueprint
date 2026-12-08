"""QA Snapshots — per-turn Git snapshots for agent undo and parallel-session safety.

Adapted from Microsoft FreeHand (MIT License, Copyright Microsoft Corporation).
"""

from .qa_snapshots import QASnapshots, SnapshotError, SnapshotConflict

__all__ = ["QASnapshots", "SnapshotError", "SnapshotConflict"]
__version__ = "0.1.0"