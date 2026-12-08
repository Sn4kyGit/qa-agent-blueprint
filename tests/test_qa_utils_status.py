#!/usr/bin/env python3
"""Unit tests for qa_utils.status module."""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from qa_utils.status import format_status_line, inject_status_line, print_status_line


class MockAgent:
    def __init__(self, provider="openai-responses"):
        self.cfg = {"provider": provider}
        self.items = []


class MockMeta:
    def __init__(self):
        self.data = {
            "turn": 3,
            "last_context_tokens": 42000,
            "cost_usd": 0.23,
            "t0": 0,
            "model_calls": 3,
            "cached_tokens": 12000,
            "model_latency_s": 0,
        }
    def get(self, key, default=None):
        return self.data.get(key, default)


def test_format_status_line_basic():
    line = format_status_line(3, 42000, 0.23, 134, 1000000, 3, 12000)
    assert "Turn 3" in line
    assert "42k tokens" in line
    assert "12k cached" in line
    assert "$0.23" in line
    assert "2m14s" in line
    assert "3 calls" in line
    assert "42k/1000k ctx" in line
    assert "4%" in line
    print("✅ test_format_status_line_basic")


def test_format_status_line_small_numbers():
    line = format_status_line(1, 5000, 0.01, 2.5, 200000, 1, 0)
    assert "Turn 1" in line
    assert "5k tokens" in line
    assert "$0.01" in line
    assert "2s" in line
    assert "1 calls" in line
    assert "5k/200k ctx" in line
    print("✅ test_format_status_line_small_numbers")


def test_format_status_line_milliseconds():
    line = format_status_line(1, 100, 0.001, 0.5, None, 1, 0)
    assert "Turn 1" in line
    assert "100 tokens" in line
    assert "$0.0010" in line  # 4 decimal places for 0.001-0.01
    print("✅ test_format_status_line_milliseconds")


def test_format_status_line_hours():
    line = format_status_line(5, 100000, 5.0, 7200, 200000, 5, 10000)
    assert "2h00m" in line
    print("✅ test_format_status_line_hours")


def test_inject_status_line_responses():
    agent = MockAgent("openai-responses")
    agent.meta = MockMeta()
    inject_status_line(agent, agent.meta.data, provider="openai-responses")
    # Should add a developer message
    assert len(agent.items) == 1
    item = agent.items[0]
    assert item["type"] == "message"
    assert item["role"] == "developer"
    assert "[meter]" in item["content"][0]["text"]
    print("✅ test_inject_status_line_responses")


def test_inject_status_line_anthropic():
    agent = MockAgent("anthropic")
    agent.meta = MockMeta()
    inject_status_line(agent, agent.meta.data, provider="anthropic")
    # Should add a user message
    assert len(agent.items) == 1
    item = agent.items[0]
    assert item["role"] == "user"
    assert "[meter]" in item["content"]
    print("✅ test_inject_status_line_anthropic")


def test_inject_status_line_chat():
    agent = MockAgent("openai-chat")
    agent.meta = MockMeta()
    inject_status_line(agent, agent.meta.data, provider="openai-chat")
    # Should add a user message
    assert len(agent.items) == 1
    item = agent.items[0]
    assert item["role"] == "user"
    assert "[meter]" in item["content"]
    print("✅ test_inject_status_line_chat")


def test_print_status_line():
    # Just verify it runs without error
    print_status_line(1, 5000, 0.01, 2.5, 200000, 1, 0)
    print("✅ test_print_status_line")


if __name__ == "__main__":
    test_format_status_line_basic()
    test_format_status_line_small_numbers()
    test_format_status_line_milliseconds()
    test_format_status_line_hours()
    test_inject_status_line_responses()
    test_inject_status_line_anthropic()
    test_inject_status_line_chat()
    test_print_status_line()
    print("\n✅ ALL STATUS TESTS PASSED")
