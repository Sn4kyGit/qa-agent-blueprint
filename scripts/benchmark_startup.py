#!/usr/bin/env python3
"""
Startup Latency Benchmark — measures cold/warm session start time.

Runs the session-start hook multiple times and reports statistics.
"""

from __future__ import annotations

import json
import statistics
import subprocess
import sys
import time
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
SESSION_START = REPO_ROOT / ".claude" / "hooks" / "session-start.sh"
SESSION_START_OPTIMIZED = REPO_ROOT / ".claude" / "scripts" / "session_start_optimized.py"

def run_once(cold: bool = True) -> float:
    """Run session-start once, return elapsed seconds."""
    env = os.environ.copy()
    if cold:
        # Clear any caches
        env["QA_RULES_CACHE"] = "0"
        env["QA_SKILLS_CACHE"] = "0"
    else:
        env["QA_RULES_CACHE"] = "1"
        env["QA_SKILLS_CACHE"] = "1"
    
    start = time.perf_counter()
    try:
        subprocess.run(
            ["python3", str(SESSION_START_OPTIMIZED), "test-project"],
            cwd=REPO_ROOT,
            env=env,
            capture_output=True,
            timeout=30,
            check=False,
        )
    except subprocess.TimeoutExpired:
        return 30.0
    return time.perf_counter() - start

import os

def main() -> int:
    print("Startup Latency Benchmark")
    print("=" * 50)
    
    # Warmup runs
    print("\nWarmup (3 runs)...")
    for i in range(3):
        t = run_once(cold=True)
        print(f"  Warmup {i+1}: {t*1000:.0f} ms")
    
    # Cold runs
    print("\nCold starts (10 runs)...")
    cold_times = []
    for i in range(10):
        t = run_once(cold=True)
        cold_times.append(t)
        print(f"  Cold {i+1}: {t*1000:.0f} ms")
    
    # Warm runs
    print("\nWarm starts (10 runs)...")
    warm_times = []
    for i in range(10):
        t = run_once(cold=False)
        warm_times.append(t)
        print(f"  Warm {i+1}: {t*1000:.0f} ms")
    
    # Statistics
    def stats(times: list[float]) -> dict:
        return {
            "count": len(times),
            "mean_ms": statistics.mean(times) * 1000,
            "median_ms": statistics.median(times) * 1000,
            "stdev_ms": statistics.stdev(times) * 1000 if len(times) > 1 else 0,
            "min_ms": min(times) * 1000,
            "max_ms": max(times) * 1000,
            "p95_ms": sorted(times)[int(len(times) * 0.95)] * 1000,
        }
    
    cold_stats = stats(cold_times)
    warm_stats = stats(warm_times)
    
    print("\n" + "=" * 50)
    print("RESULTS")
    print("=" * 50)
    for label, s in [("COLD", cold_stats), ("WARM", warm_stats)]:
        print(f"\n{label} START (n={s['count']}):")
        print(f"  Mean:   {s['mean_ms']:.0f} ms")
        print(f"  Median: {s['median_ms']:.0f} ms")
        print(f"  Stdev:  {s['stdev_ms']:.0f} ms")
        print(f"  Min:    {s['min_ms']:.0f} ms")
        print(f"  Max:    {s['max_ms']:.0f} ms")
        print(f"  P95:    {s['p95_ms']:.0f} ms")
    
    # Targets
    print("\n" + "=" * 50)
    print("TARGETS")
    print("=" * 50)
    cold_ok = cold_stats["mean_ms"] < 1000
    warm_ok = warm_stats["mean_ms"] < 300
    print(f"Cold < 1000ms: {'✅ PASS' if cold_ok else '❌ FAIL'} ({cold_stats['mean_ms']:.0f} ms)")
    print(f"Warm < 300ms:  {'✅ PASS' if warm_ok else '❌ FAIL'} ({warm_stats['mean_ms']:.0f} ms)")
    
    # Output JSON
    out_path = Path(__file__).resolve().parents[1] / "tests" / "baselines" / "startup_baseline.json"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    result = {
        "cold": cold_stats,
        "warm": warm_stats,
        "targets": {"cold_ms": 1000, "warm_ms": 300},
        "passed": cold_ok and warm_ok,
    }
    out_path.write_text(json.dumps(result, indent=2))
    print(f"\nResults written to: {out_path.relative_to(Path(__file__).resolve().parents[1])}")
    
    return 0 if (cold_ok and warm_ok) else 1


if __name__ == "__main__":
    sys.exit(main())
