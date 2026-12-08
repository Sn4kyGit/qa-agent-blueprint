"""Status line — token/cost/time meter visible to the model.

Adapted from FreeHand: after every turn, the harness appends a line like
  Turn 3 · 42k tokens · $0.23 · 2m14s
to the transcript so the model sees its own burn rate.

Our version: inject_status_line(agent, meta) → developer/note message
that the model sees before its next turn.
"""

from __future__ import annotations
from typing import Any, Optional


def format_status_line(
    turn: int,
    tokens: int,
    cost_usd: float,
    elapsed_s: float,
    context_window: Optional[int] = None,
    model_calls: int = 0,
    cached_tokens: int = 0,
) -> str:
    """
    Format a single-line status summary.
    Example: "Turn 3 · 42k tokens (12k cached) · $0.23 · 2m14s · 3 calls · 42k/1M ctx"
    """
    # Tokens
    if tokens >= 1_000_000:
        tok_str = f"{tokens / 1_000_000:.1f}M"
    elif tokens >= 1_000:
        tok_str = f"{tokens / 1_000:.0f}k"
    else:
        tok_str = str(tokens)

    cached_str = ""
    if cached_tokens:
        if cached_tokens >= 1_000:
            cached_str = f" ({cached_tokens / 1_000:.0f}k cached)"
        else:
            cached_str = f" ({cached_tokens} cached)"

    # Cost
    if cost_usd < 0.001:
        cost_str = f"${cost_usd * 1000:.2f}m"
    elif cost_usd < 0.01:
        cost_str = f"${cost_usd:.4f}"
    else:
        cost_str = f"${cost_usd:.2f}"

    # Time
    if elapsed_s < 60:
        time_str = f"{elapsed_s:.0f}s"
    elif elapsed_s < 3600:
        m, s = divmod(int(elapsed_s), 60)
        time_str = f"{m}m{s:02d}s"
    else:
        h, rem = divmod(int(elapsed_s), 3600)
        m, _ = divmod(rem, 60)
        time_str = f"{h}h{m:02d}m"

    parts = [
        f"Turn {turn}",
        f"{tok_str} tokens{cached_str}",
        cost_str,
        time_str,
        f"{model_calls} calls",
    ]
    if context_window:
        pct = tokens / context_window * 100
        parts.append(f"{tok_str}/{context_window // 1000}k ctx ({pct:.0f}%)")

    return " · ".join(parts)


def inject_status_line(
    agent: Any,
    meta: dict[str, Any],
    provider: str = "openai-responses",
) -> None:
    """
    Append a status line to the agent's transcript as a harness note.
    The agent will see this on its next turn.

    provider: "openai-responses" | "anthropic" | "openai-chat"
    """
    line = format_status_line(
        turn=meta.get("turn", 0),
        tokens=meta.get("last_context_tokens", 0) or meta.get("input_tokens", 0),
        cost_usd=meta.get("cost_usd", 0.0),
        elapsed_s=meta.get("model_latency_s", 0.0) or (meta.get("t0", 0) and __import__("time").time() - meta["t0"]),
        context_window=agent.cfg.get("context_window") if hasattr(agent, "cfg") else None,
        model_calls=meta.get("model_calls", 0),
        cached_tokens=meta.get("cached_tokens", 0),
    )

    # Provider-specific note injection
    if provider == "openai-responses":
        # Responses API: developer message
        agent.items.append({
            "type": "message",
            "role": "developer",
            "content": [{"type": "input_text", "text": f"[meter] {line}"}]
        })
    elif provider == "anthropic":
        # Anthropic: user message with note (they don't have developer role mid-conversation)
        agent.items.append({
            "role": "user",
            "content": f"[meter] {line}"
        })
    else:
        # OpenAI Chat Completions: user message
        agent.items.append({
            "role": "user",
            "content": f"[meter] {line}"
        })


# ─── Convenience for CLI/headless runs ──────────────────────────────────────────

def print_status_line(
    turn: int,
    tokens: int,
    cost_usd: float,
    elapsed_s: float,
    context_window: Optional[int] = None,
    model_calls: int = 0,
    cached_tokens: int = 0,
    file: Any = None,
) -> None:
    """Print status line to stderr (for headless/CLI visibility)."""
    import sys
    line = format_status_line(turn, tokens, cost_usd, elapsed_s, context_window, model_calls, cached_tokens)
    print(f"[meter] {line}", file=file or sys.stderr, flush=True)