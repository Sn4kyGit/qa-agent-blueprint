#!/usr/bin/env python3
"""Provider Transcript Converter — convert between OpenAI Responses, Anthropic, and Chat Completions formats.

Used for mid-run provider switching (FreeHand-style).
"""

from __future__ import annotations

from enum import Enum
from typing import Any


class ProviderFormat(str, Enum):
    RESPONSES = "openai-responses"
    ANTHROPIC = "anthropic"
    CHAT = "openai-chat"


def convert(items: list[dict[str, Any]], from_provider: str, to_provider: str) -> list[dict[str, Any]]:
    """
    Convert transcript items between provider formats.

    Args:
        items: Transcript items in source provider format
        from_provider: Source format ("openai-responses", "anthropic", "openai-chat")
        to_provider: Target format ("openai-responses", "anthropic", "openai-chat")

    Returns:
        New list of items in target format.

    Note: Reasoning items are dropped (model-specific, not portable).
    """
    if from_provider == to_provider:
        return items[:]

    # Normalize to intermediate representation, then emit target format
    intermediate = _to_intermediate(items, from_provider)
    return _from_intermediate(intermediate, to_provider)


# ─── Intermediate Representation ────────────────────────────────────────────────

class IRItem:
    """Universal intermediate representation of a transcript item."""
    def __init__(
        self,
        kind: str,  # "system", "user", "assistant", "tool_call", "tool_result", "image"
        content: str = "",
        tool_name: str | None = None,
        tool_args: str | None = None,
        tool_call_id: str | None = None,
        tool_result: str | None = None,
        image_data: str | None = None,
        image_mime: str | None = None,
    ):
        self.kind = kind
        self.content = content
        self.tool_name = tool_name
        self.tool_args = tool_args
        self.tool_call_id = tool_call_id
        self.tool_result = tool_result
        self.image_data = image_data
        self.image_mime = image_mime


def _to_intermediate(items: list[dict[str, Any]], provider: str) -> list[IRItem]:
    """Convert provider-specific items to intermediate representation."""
    ir = []
    for item in items:
        if provider == ProviderFormat.RESPONSES.value:
            ir.extend(_responses_to_ir(item))
        elif provider == ProviderFormat.ANTHROPIC.value:
            ir.extend(_anthropic_to_ir(item))
        elif provider == ProviderFormat.CHAT.value:
            ir.extend(_chat_to_ir(item))
    return ir


def _from_intermediate(ir_items: list[IRItem], provider: str) -> list[dict[str, Any]]:
    """Convert intermediate representation to provider-specific format."""
    if provider == ProviderFormat.RESPONSES.value:
        return _ir_to_responses(ir_items)
    elif provider == ProviderFormat.ANTHROPIC.value:
        return _ir_to_anthropic(ir_items)
    elif provider == ProviderFormat.CHAT.value:
        return _ir_to_chat(ir_items)
    return []


# ─── Responses → IR ────────────────────────────────────────────────────────────

def _responses_to_ir(item: dict[str, Any]) -> list[IRItem]:
    typ = item.get("type")
    if typ == "message":
        role = item.get("role")
        content = item.get("content", [])
        if role == "developer":
            text = _extract_text(content)
            return [IRItem("system", content=text)]
        elif role == "user":
            ir_items = []
            for part in content:
                if part.get("type") == "input_text":
                    ir_items.append(IRItem("user", content=part.get("text", "")))
                elif part.get("type") == "input_image":
                    url = part.get("image_url", "")
                    mime, b64 = _parse_data_url(url)
                    ir_items.append(IRItem("image", image_data=b64, image_mime=mime))
            return ir_items
        elif role == "assistant":
            text = _extract_text(content)
            return [IRItem("assistant", content=text)]
    elif typ == "function_call":
        return [IRItem("tool_call", tool_name=item.get("name"), tool_args=item.get("arguments", "{}"), tool_call_id=item.get("call_id"))]
    elif typ == "function_call_output":
        return [IRItem("tool_result", tool_call_id=item.get("call_id"), tool_result=item.get("output", ""))]
    # reasoning items are dropped
    return []


# ─── Anthropic → IR ────────────────────────────────────────────────────────────

def _anthropic_to_ir(item: dict[str, Any]) -> list[IRItem]:
    role = item.get("role")
    if role == "system":
        return [IRItem("system", content=item.get("content", ""))]
    elif role == "user":
        content = item.get("content")
        if isinstance(content, str):
            return [IRItem("user", content=content)]
        ir_items = []
        for part in content:
            if part.get("type") == "text":
                ir_items.append(IRItem("user", content=part["text"]))
            elif part.get("type") == "image":
                source = part.get("source", {})
                if source.get("type") == "base64":
                    ir_items.append(IRItem("image", image_data=source["data"], image_mime=source.get("media_type")))
                elif source.get("type") == "url":
                    mime, b64 = _parse_data_url(source["url"])
                    ir_items.append(IRItem("image", image_data=b64, image_mime=mime))
        return ir_items
    elif role == "assistant":
        content = item.get("content")
        if isinstance(content, str):
            return [IRItem("assistant", content=content)]
        if content is None:
            return []  # Tool calls will be handled separately if present in tool_calls
        ir_items = []
        for part in content:
            if part.get("type") == "text":
                ir_items.append(IRItem("assistant", content=part["text"]))
            elif part.get("type") == "tool_use":
                ir_items.append(IRItem("tool_call", tool_name=part["name"], tool_args=part.get("input", "{}"), tool_call_id=part["id"]))
        return ir_items
    elif role == "tool":
        return [IRItem("tool_result", tool_call_id=item.get("tool_call_id"), tool_result=item.get("content", ""))]
    return []


# ─── Chat Completions → IR ─────────────────────────────────────────────────────

def _chat_to_ir(item: dict[str, Any]) -> list[IRItem]:
    role = item.get("role")
    if role == "system":
        return [IRItem("system", content=item.get("content", ""))]
    elif role == "user":
        content = item.get("content")
        if isinstance(content, str):
            return [IRItem("user", content=content)]
        ir_items = []
        for part in content:
            if part.get("type") == "text":
                ir_items.append(IRItem("user", content=part["text"]))
            elif part.get("type") in ("image_url", "image"):
                url = part.get("image_url", {}).get("url") if isinstance(part.get("image_url"), dict) else part.get("image_url", "")
                mime, b64 = _parse_data_url(url)
                ir_items.append(IRItem("image", image_data=b64, image_mime=mime))
        return ir_items
    elif role == "assistant":
        text = item.get("content") or ""
        if text:
            return [IRItem("assistant", content=text)]
        tool_calls = item.get("tool_calls", [])
        if tool_calls:
            return [IRItem("tool_call", tool_name=tc["function"]["name"], tool_args=tc["function"].get("arguments", "{}"), tool_call_id=tc["id"]) for tc in tool_calls]
        return [IRItem("assistant", content="")]
    elif role == "tool":
        return [IRItem("tool_result", tool_call_id=item.get("tool_call_id"), tool_result=item.get("content", ""))]
    return []


# ─── IR → Responses ────────────────────────────────────────────────────────────

def _ir_to_responses(ir_items: list[IRItem]) -> list[dict[str, Any]]:
    out = []
    for item in ir_items:
        if item.kind == "system":
            out.append({"type": "message", "role": "developer", "content": [{"type": "input_text", "text": item.content}]})
        elif item.kind == "user":
            out.append({"type": "message", "role": "user", "content": [{"type": "input_text", "text": item.content}]})
        elif item.kind == "assistant":
            out.append({"type": "message", "role": "assistant", "content": [{"type": "output_text", "text": item.content}]})
        elif item.kind == "tool_call":
            out.append({"type": "function_call", "id": item.tool_call_id, "call_id": item.tool_call_id, "name": item.tool_name, "arguments": item.tool_args or "{}"})
        elif item.kind == "tool_result":
            out.append({"type": "function_call_output", "call_id": item.tool_call_id, "output": item.tool_result or ""})
        elif item.kind == "image":
            # Find the user message to attach to, or create new
            out.append({"type": "message", "role": "user", "content": [
                {"type": "input_image", "image_url": f"data:{item.image_mime};base64,{item.image_data}"}
            ]})
    return out


# ─── IR → Anthropic ────────────────────────────────────────────────────────────

def _ir_to_anthropic(ir_items: list[IRItem]) -> list[dict[str, Any]]:
    out = []
    for item in ir_items:
        if item.kind == "system":
            out.append({"role": "system", "content": item.content})
        elif item.kind == "user":
            out.append({"role": "user", "content": item.content})
        elif item.kind == "assistant":
            out.append({"role": "assistant", "content": item.content})
        elif item.kind == "tool_call":
            out.append({"role": "assistant", "content": [{"type": "tool_use", "id": item.tool_call_id, "name": item.tool_name, "input": eval(item.tool_args) if item.tool_args else {}}]})
        elif item.kind == "tool_result":
            out.append({"role": "tool", "tool_call_id": item.tool_call_id, "content": item.tool_result or ""})
        elif item.kind == "image":
            out.append({"role": "user", "content": [{"type": "image", "source": {"type": "base64", "media_type": item.image_mime, "data": item.image_data}}]})
    return out


# ─── IR → Chat Completions ─────────────────────────────────────────────────────

def _ir_to_chat(ir_items: list[IRItem]) -> list[dict[str, Any]]:
    out = []
    for item in ir_items:
        if item.kind == "system":
            out.append({"role": "system", "content": item.content})
        elif item.kind == "user":
            out.append({"role": "user", "content": item.content})
        elif item.kind == "assistant":
            out.append({"role": "assistant", "content": item.content})
        elif item.kind == "tool_call":
            out.append({"role": "assistant", "content": None, "tool_calls": [{"id": item.tool_call_id, "type": "function", "function": {"name": item.tool_name, "arguments": item.tool_args or "{}"}}]})
        elif item.kind == "tool_result":
            out.append({"role": "tool", "tool_call_id": item.tool_call_id, "content": item.tool_result or ""})
        elif item.kind == "image":
            out.append({"role": "user", "content": [{"type": "image_url", "image_url": {"url": f"data:{item.image_mime};base64,{item.image_data}"}}]})
    return out


# ─── Helpers ────────────────────────────────────────────────────────────────────

def _extract_text(content: list[dict[str, Any]]) -> str:
    texts = []
    for part in content:
        if isinstance(part, dict):
            texts.append(part.get("text", part.get("content", "")))
    return "".join(texts)


def _parse_data_url(url: str) -> tuple[str, str]:
    """Parse data: URL → (mime, base64)."""
    if not url.startswith("data:") or ";base64," not in url:
        return "image/png", ""
    head, data = url[5:].split(";base64,", 1)
    return head, data
