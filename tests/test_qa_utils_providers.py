#!/usr/bin/env python3
"""Unit tests for qa_utils.providers module (converter)."""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from qa_utils.providers import convert, ProviderFormat


def test_provider_format_enum():
    assert ProviderFormat.RESPONSES.value == "openai-responses"
    assert ProviderFormat.ANTHROPIC.value == "anthropic"
    assert ProviderFormat.CHAT.value == "openai-chat"
    print("✅ test_provider_format_enum")


def test_convert_responses_to_anthropic():
    """Convert Responses format to Anthropic format."""
    items = [
        {"type": "message", "role": "developer", "content": [{"type": "input_text", "text": "System prompt"}]},
        {"type": "message", "role": "user", "content": [{"type": "input_text", "text": "Hello"}]},
        {"type": "message", "role": "assistant", "content": [{"type": "output_text", "text": "Hi there!"}]},
        {"type": "function_call", "id": "call_123", "call_id": "call_123", "name": "bash", "arguments": '{"command": "ls"}'},
        {"type": "function_call_output", "call_id": "call_123", "output": "file1.txt\nfile2.txt"},
    ]
    converted = convert(items, "openai-responses", "anthropic")
    # Check roles mapped correctly
    roles = [item.get("role") for item in converted]
    assert "system" in roles  # developer -> system
    assert "user" in roles
    assert "assistant" in roles
    # Tool calls should be in assistant message content
    assistant_msgs = [item for item in converted if item.get("role") == "assistant"]
    tool_uses = []
    for msg in assistant_msgs:
        content = msg.get("content", [])
        if isinstance(content, list):
            for part in content:
                if part.get("type") == "tool_use":
                    tool_uses.append(part)
    assert len(tool_uses) == 1
    assert tool_uses[0]["name"] == "bash"
    print("✅ test_convert_responses_to_anthropic")


def test_convert_anthropic_to_chat():
    """Convert Anthropic format to Chat Completions format."""
    items = [
        {"role": "system", "content": "System prompt"},
        {"role": "user", "content": "Hello"},
        {"role": "assistant", "content": "Hi there!"},
        {"role": "assistant", "content": None, "tool_calls": [{"id": "call_123", "function": {"name": "bash", "arguments": '{"command": "ls"}'}}]},
        {"role": "tool", "tool_call_id": "call_123", "content": "file1.txt\nfile2.txt"},
    ]
    converted = convert(items, "anthropic", "openai-chat")
    roles = [item.get("role") for item in converted]
    assert "system" in roles
    assert "user" in roles
    assert "assistant" in roles
    assert "tool" in roles
    print("✅ test_convert_anthropic_to_chat")


def test_convert_chat_to_responses():
    """Convert Chat Completions format to Responses format."""
    items = [
        {"role": "system", "content": "System prompt"},
        {"role": "user", "content": "Hello"},
        {"role": "assistant", "content": "Hi there!"},
        {"role": "assistant", "content": None, "tool_calls": [{"id": "call_123", "function": {"name": "bash", "arguments": '{"command": "ls"}'}}]},
        {"role": "tool", "tool_call_id": "call_123", "content": "file1.txt\nfile2.txt"},
    ]
    converted = convert(items, "openai-chat", "openai-responses")
    types = [item.get("type") for item in converted]
    assert "message" in types  # system -> developer message
    assert "function_call" in types
    assert "function_call_output" in types
    print("✅ test_convert_chat_to_responses")


def test_convert_roundtrip():
    """Roundtrip conversion should preserve semantic content (except reasoning)."""
    original = [
        {"type": "message", "role": "developer", "content": [{"type": "input_text", "text": "System"}]},
        {"type": "message", "role": "user", "content": [{"type": "input_text", "text": "Hello"}]},
        {"type": "message", "role": "assistant", "content": [{"type": "output_text", "text": "Hi"}]},
        {"type": "function_call", "id": "call_1", "call_id": "call_1", "name": "bash", "arguments": '{"command": "ls"}'},
        {"type": "function_call_output", "call_id": "call_1", "output": "file.txt"},
    ]
    # Responses -> Anthropic -> Responses
    step1 = convert(original, "openai-responses", "anthropic")
    step2 = convert(step1, "anthropic", "openai-responses")
    # Should have same number of tool calls and messages (reasoning dropped)
    orig_tool_calls = [i for i in original if i.get("type") == "function_call"]
    final_tool_calls = [i for i in step2 if i.get("type") == "function_call"]
    assert len(final_tool_calls) == len(orig_tool_calls)
    print("✅ test_convert_roundtrip")


def test_convert_image_parts():
    """Image parts should be converted between formats."""
    items = [
        {"type": "message", "role": "user", "content": [
            {"type": "input_text", "text": "See this:"},
            {"type": "input_image", "image_url": "data:image/png;base64,ABC123"},
        ]},
    ]
    # Responses -> Chat
    converted = convert(items, "openai-responses", "openai-chat")
    # Current behavior: text and image become separate user messages
    assert len(converted) == 2
    assert converted[0]["role"] == "user"
    assert converted[0]["content"] == "See this:"
    assert converted[1]["role"] == "user"
    content = converted[1]["content"]
    assert isinstance(content, list)
    img = next(c for c in content if c["type"] == "image_url")
    assert "image_url" in img
    print("✅ test_convert_image_parts")


def test_convert_preserves_tool_call_ids():
    """Tool call IDs should be preserved/mapped consistently."""
    items = [
        {"type": "function_call", "id": "call_abc", "call_id": "call_abc", "name": "bash", "arguments": '{}'},
        {"type": "function_call_output", "call_id": "call_abc", "output": "ok"},
    ]
    converted = convert(items, "openai-responses", "anthropic")
    # Tool use is inside assistant message content
    assistant_msgs = [i for i in converted if i.get("role") == "assistant"]
    tool_uses = []
    for msg in assistant_msgs:
        content = msg.get("content", [])
        if isinstance(content, list):
            for part in content:
                if part.get("type") == "tool_use":
                    tool_uses.append(part)
    assert len(tool_uses) == 1
    assert tool_uses[0]["id"] == "call_abc"
    tool_results = [i for i in converted if i.get("role") == "tool"]
    assert len(tool_results) == 1
    assert tool_results[0]["tool_call_id"] == "call_abc"
    print("✅ test_convert_preserves_tool_call_ids")


if __name__ == "__main__":
    test_provider_format_enum()
    test_convert_responses_to_anthropic()
    test_convert_anthropic_to_chat()
    test_convert_chat_to_responses()
    test_convert_roundtrip()
    test_convert_image_parts()
    test_convert_preserves_tool_call_ids()
    print("\n✅ ALL PROVIDERS TESTS PASSED")
