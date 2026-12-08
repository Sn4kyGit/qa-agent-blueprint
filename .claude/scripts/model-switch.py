#!/usr/bin/env python3
"""
Model Switch — switch model/provider mid-session with transcript conversion.

Usage:
  python3 model-switch.py <model> [--provider <provider>] --cwd <session-directory>

Examples:
  python3 model-switch.py claude-opus-5-5 --cwd /path/to/session
  python3 model-switch.py gpt-6-astra --provider openai-responses --cwd /path/to/session
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from pathlib import Path
from typing import Any, Optional

# Add src to path for qa_utils
SRC_ROOT = Path(__file__).resolve().parents[2] / "src"
sys.path.insert(0, str(SRC_ROOT))

from qa_utils.providers import convert, ProviderFormat
from qa_utils.pricing import get_pricing


# ─── Helpers ────────────────────────────────────────────────────────────────────

def run_cmd(cmd: list[str], cwd: Path = None, timeout: int = 5) -> str:
    """Run command and return stdout, or empty string on failure."""
    import subprocess
    try:
        result = subprocess.run(
            cmd, cwd=cwd or Path.cwd(),
            capture_output=True, text=True, timeout=timeout, check=False
        )
        return result.stdout.strip()
    except Exception:
        return ""

def load_transcript(session_dir: Path) -> list[dict[str, Any]]:
    """Load transcript.json from session directory."""
    transcript_path = session_dir / "transcript.json"
    if not transcript_path.exists():
        raise FileNotFoundError(f"transcript.json not found in {session_dir}")
    with open(transcript_path, "r", encoding="utf-8") as f:
        data = json.load(f)
    return data.get("items", [])

def save_transcript(session_dir: Path, items: list[dict[str, Any]]) -> None:
    """Save transcript.json to session directory."""
    transcript_path = session_dir / "transcript.json"
    # Read existing to preserve other fields
    with open(transcript_path, "r", encoding="utf-8") as f:
        data = json.load(f)
    data["items"] = items
    with open(transcript_path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=1, ensure_ascii=False)
        f.write("\n")

def load_config(session_dir: Path) -> dict[str, Any]:
    """Load config.json from session directory."""
    config_path = session_dir / "config.json"
    if not config_path.exists():
        return {}
    with open(config_path, "r", encoding="utf-8") as f:
        return json.load(f)

def save_config(session_dir: Path, config: dict[str, Any]) -> None:
    """Save config.json to session directory."""
    config_path = session_dir / "config.json"
    with open(config_path, "w", encoding="utf-8") as f:
        json.dump(config, f, indent=1, ensure_ascii=False)
        f.write("\n")

def infer_provider(model: str, current_provider: str = "") -> str:
    """Infer provider from model name."""
    model_lower = model.lower()
    if "claude" in model_lower:
        return ProviderFormat.ANTHROPIC
    elif "gpt-" in model_lower or "gpt-" in model_lower or "o1" in model_lower or "o3" in model_lower or "o4" in model_lower:
        return ProviderFormat.RESPONSES
    elif "gemini" in model_lower:
        return ProviderFormat.CHAT
    elif "deepseek" in model_lower:
        return ProviderFormat.CHAT
    elif "qwen" in model_lower:
        return ProviderFormat.CHAT
    elif "glm-" in model_lower:
        return ProviderFormat.CHAT
    elif "minimax" in model_lower:
        return ProviderFormat.CHAT
    elif "kimi-" in model_lower:
        return ProviderFormat.CHAT
    elif "mistral" in model_lower:
        return ProviderFormat.CHAT
    elif "grok" in model_lower:
        return ProviderFormat.CHAT
    elif "qwen" in model_lower:
        return ProviderFormat.CHAT
    elif "nemotron" in model_lower:
        return ProviderFormat.CHAT
    # Default based on current provider
    if current_provider:
        return current_provider
    return ProviderFormat.RESPONSES


def main():
    parser = argparse.ArgumentParser(description="Switch model/provider mid-session with transcript conversion")
    parser.add_argument("model", help="Target model (e.g., claude-opus-5-5, gpt-6-astra)")
    parser.add_argument("--provider", help="Target provider (openai-responses, anthropic, openai-chat)")
    parser.add_argument("--cwd", required=True, help="Session directory")
    parser.add_argument("--confirm", action="store_true", help="Skip confirmation prompt")
    parser.add_argument("--dry-run", action="store_true", help="Show what would be done without making changes")
    args = parser.parse_args()

    session_dir = Path(args.cwd).resolve()
    if not session_dir.exists():
        print(f"Error: Session directory not found: {session_dir}", file=sys.stderr)
        return 1

    # Load current config
    config = load_config(Path(args.cwd))
    current_model = config.get("model", "")
    current_provider = config.get("provider", ProviderFormat.RESPONSES)

    # Determine target provider
    if args.provider:
        target_provider = args.provider
    else:
        target_provider = infer_provider(args.model, current_provider)

    # Validate provider
    valid_providers = [ProviderFormat.RESPONSES, ProviderFormat.ANTHROPIC, ProviderFormat.CHAT]
    if target_provider not in valid_providers:
        print(f"Error: Invalid provider '{target_provider}'. Valid: {[v.value for v in ProviderFormat]}", file=sys.stderr)
        return 1

    # Check if already the same
    if args.model == current_model and target_provider == current_provider:
        print(f"Already using {current_model} with {current_provider}")
        return 0

    # Load transcript
    try:
        transcript = load_transcript(Path(args.cwd))
    except FileNotFoundError as e:
        print(f"Error: {e}", file=sys.stderr)
        return 1
    except Exception as e:
        print(f"Error loading transcript: {e}", file=sys.stderr)
        return 1

    # Convert transcript
    print(f"Converting transcript from {current_provider} to {target_provider}...")
    try:
        converted = convert(transcript, current_provider, target_provider)
    except Exception as e:
        print(f"Error converting transcript: {e}", file=sys.stderr)
        return 1

    # Show what will change
    print(f"\nModel switch summary:")
    print(f"  Current: {current_model} ({current_provider})")
    print(f"  Target:  {args.model} ({target_provider})")
    print(f"  Transcript items: {len(transcript)} → {len(transcript)} (converted)")

    # Show cost projection
    try:
        pricing = get_pricing(args.model, target_provider)
        if pricing:
            print(f"  Estimated cost per 1M tokens: ${pricing.get('input', 0):.2f} input / ${pricing.get('output', 0):.2f} output")
    except Exception:
        pass

    if args.dry_run:
        print("\nDry run — no changes made.")
        return 0

    # Confirm
    if not args.confirm:
        confirm = input("\nProceed with model switch? [y/N] ").strip().lower()
        if confirm not in ("y", "yes"):
            print("Aborted.")
            return 1

    # Save converted transcript
    try:
        save_transcript(Path(args.cwd), transcript)
    except Exception as e:
        print(f"Error saving transcript: {e}", file=sys.stderr)
        return 1

    # Update config
    config["model"] = args.model
    config["provider"] = target_provider
    try:
        save_config(Path(args.cwd), config)
    except Exception as e:
        print(f"Error saving config: {e}", file=sys.stderr)
        return 1

    print(f"\n✅ Model switched to {args.model} ({target_provider})")
    print(f"   Transcript converted and saved.")
    print(f"   Config updated.")
    return 0


if __name__ == "__main__":
    sys.exit(main())