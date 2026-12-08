#!/usr/bin/env python3
"""Unit tests for qa_utils.pricing module."""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from qa_utils.pricing import get_pricing, estimate_cost, format_cost, get_model_context_window


def test_get_pricing_exact_match():
    p = get_pricing("gpt-6-astra")
    assert p is not None
    assert p["input"] == 10.0
    assert p["cached_input"] == 1.0
    assert p["output"] == 50.0
    assert "long" in p
    print("✅ test_get_pricing_exact_match")


def test_get_pricing_with_prefix():
    # Gateway prefix should be stripped
    p = get_pricing("gw-gpt-6-astra")
    assert p is not None
    assert p["input"] == 10.0
    p2 = get_pricing("deepseek/deepseek-reasoner")
    assert p2 is not None
    assert p2["input"] == 0.28
    print("✅ test_get_pricing_with_prefix")


def test_get_pricing_fuzzy():
    # Should find key ending with our slug
    p = get_pricing("gpt-6-astra")
    assert p is not None
    # Provider defaults
    p = get_pricing("unknown-model", provider="openai-chat")
    assert p is not None
    assert p["input"] == 5.0
    print("✅ test_get_pricing_fuzzy")


def test_estimate_cost_basic():
    cost = estimate_cost("gpt-6-astra", 10000, 2000, 500, 3000)
    assert cost["known"] is True
    assert cost["usd"] > 0
    # 10k input * 10/M + 2k cached * 1/M + 500 cache_write * 12.5/M + 3k output * 50/M
    expected = (10000/1e6)*10 + (2000/1e6)*1 + (500/1e6)*12.5 + (3000/1e6)*50
    assert abs(cost["usd"] - expected) < 0.001
    print("✅ test_estimate_cost_basic")


def test_estimate_cost_long_context():
    # Over long_context_above (272k) should use long rates
    cost = estimate_cost("gpt-6-astra", 300000, 0, 0, 1000)
    assert cost["long_context"] is True
    # Long rates: input 20, output 75
    expected = (300000/1e6)*20 + (1000/1e6)*75
    assert abs(cost["usd"] - expected) < 0.001
    print("✅ test_estimate_cost_long_context")


def test_estimate_cost_with_override():
    override = {"input": 1.0, "cached_input": 0.1, "cache_write": 1.0, "output": 2.0}
    cost = estimate_cost("gpt-6-astra", 1000000, 0, 0, 1000000, pricing_override=override)
    # 1M input * 1/M + 1M output * 2/M = 3
    assert abs(cost["usd"] - 3.0) < 0.001
    print("✅ test_estimate_cost_with_override")


def test_format_cost():
    assert format_cost(0.0005) == "$0.50m"
    assert format_cost(0.005) == "$0.0050"
    assert format_cost(0.05) == "$0.05"
    assert format_cost(1.5) == "$1.50"
    assert format_cost(0.0, known=False) == "cost: unknown"
    print("✅ test_format_cost")


def test_get_model_context_window():
    assert get_model_context_window("gpt-6-astra") == 1_000_000
    assert get_model_context_window("claude-opus-5-5") == 200_000
    assert get_model_context_window("nvidia/nemotron-3-ultra-550b-a55b:free") == 1_000_000
    assert get_model_context_window("unknown-model") is None
    print("✅ test_get_model_context_window")


if __name__ == "__main__":
    test_get_pricing_exact_match()
    test_get_pricing_with_prefix()
    test_get_pricing_fuzzy()
    test_estimate_cost_basic()
    test_estimate_cost_long_context()
    test_estimate_cost_with_override()
    test_format_cost()
    test_get_model_context_window()
    print("\n✅ ALL PRICING TESTS PASSED")
