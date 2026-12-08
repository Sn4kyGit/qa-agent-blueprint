"""Model pricing lookup — loads docs/pricing.json, resolves model → USD per 1M tokens."""

from __future__ import annotations

import json
import os
from pathlib import Path
from typing import Any, Optional

# ─── Load once ──────────────────────────────────────────────────────────────────
_PRICING_DATA: dict[str, Any] = {}
_LOADED = False


def _load() -> None:
    global _PRICING_DATA, _LOADED
    if _LOADED:
        return
    # Try multiple locations: repo root, installed package, env override
    candidates = [
        Path(os.environ.get("QA_PRICING_FILE", "")),
        Path(__file__).resolve().parents[2] / "docs" / "pricing.json",  # repo root
        Path(__file__).resolve().parent / "pricing.json",               # installed
    ]
    for p in candidates:
        if p and p.exists():
            try:
                _PRICING_DATA = json.loads(p.read_text(encoding="utf-8"))
                _LOADED = True
                return
            except (OSError, ValueError):
                continue
    _PRICING_DATA = {"models": {}, "defaults": {}, "long_context_above": 272000}
    _LOADED = True


def _base_model(model: str) -> str:
    """Strip gateway/provider prefix: gw-gpt-6-astra → gpt-6-astra, deepseek/deepseek-reasoner → deepseek-reasoner."""
    name = str(model or "").split("@", 1)[0]
    slug = name.rsplit("/", 1)[-1].split(":", 1)[0].lower()
    # Strip known gateway prefixes
    for prefix in ("gw-", "gateway-"):
        if slug.startswith(prefix):
            slug = slug[len(prefix):]
            break
    return slug


def get_pricing(model: str, provider: Optional[str] = None) -> Optional[dict[str, Any]]:
    """
    Return pricing dict for a model: {input, cached_input, cache_write, output, long?, long_above?}
    Returns None if model not found.
    """
    _load()
    slug = _base_model(model)

    # 1. Exact match in provider sections
    for section in _PRICING_DATA.get("models", {}).values():
        if isinstance(section, dict) and slug in section:
            return section[slug]

    # 2. Fuzzy: find key that ends with our slug (handles prefix variants)
    for section in _PRICING_DATA.get("models", {}).values():
        if isinstance(section, dict):
            for key in section:
                if key.endswith("-" + slug) or key == slug:
                    return section[key]

    # 3. Provider defaults
    if provider:
        defaults = _PRICING_DATA.get("defaults", {}).get(provider)
        if defaults:
            return defaults

    return None


def estimate_cost(
    model: str,
    input_tokens: int,
    cached_tokens: int = 0,
    cache_write_tokens: int = 0,
    output_tokens: int = 0,
    provider: Optional[str] = None,
    pricing_override: Optional[dict[str, float]] = None,
) -> dict[str, float]:
    """
    Estimate cost in USD for a single request.
    If pricing_override is given (from PROJECT.md → pricing_per_token), it wins.
    """
    if pricing_override:
        p = pricing_override
        long_above = p.get("long_above", 272000)
    else:
        p = get_pricing(model, provider)
        if not p:
            return {"usd": 0.0, "known": False}
        long_above = p.get("long_above", _PRICING_DATA.get("long_context_above", 272000))

    total_input = input_tokens + cached_tokens + cache_write_tokens
    use_long = total_input > long_above and "long" in p
    rates = p.get("long", p) if use_long else p

    usd = (
        (input_tokens / 1_000_000) * rates.get("input", 0) +
        (cached_tokens / 1_000_000) * rates.get("cached_input", 0) +
        (cache_write_tokens / 1_000_000) * rates.get("cache_write", rates.get("input", 0)) +
        (output_tokens / 1_000_000) * rates.get("output", 0)
    )
    return {"usd": round(usd, 6), "known": True, "long_context": use_long, "rates": rates}


def format_cost(usd: float, known: bool = True) -> str:
    """Human-readable cost string."""
    if not known:
        return "cost: unknown"
    if usd < 0.001:
        return f"${usd * 1000:.2f}m"
    if usd < 0.01:
        return f"${usd:.4f}"
    return f"${usd:.2f}"


def get_model_context_window(model: str) -> Optional[int]:
    """Return context window if known (from pricing data or hardcoded)."""
    # Could extend pricing.json with context_window per model
    known = {
        "gpt-6-astra": 1_000_000,
        "gpt-6-sol": 1_000_000,
        "claude-opus-5-5": 200_000,
        "claude-sonnet-5-5": 200_000,
        "gemini-4-carbon": 1_000_000,
        "gemini-2.5-pro": 2_000_000,
        "nemotron-3-ultra-550b-a55b": 1_000_000,
    }
    return known.get(_base_model(model))