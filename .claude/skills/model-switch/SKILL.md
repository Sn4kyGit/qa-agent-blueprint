---
name: model-switch
description: Switch the model/provider mid-session for the current session or a delegated subagent. Use for "/model-switch <model>", "wechsel das Modell", "switch model mid-run". Supports switching between OpenAI Responses, Anthropic, and OpenAI Chat Completions formats with automatic transcript conversion. Not for changing the default model permanently — that's `model-setup`.
license: Apache-2.0
---

# /model-switch — mid-session model/provider switch

Switch the active model and/or provider for the current session or a delegated subagent. The transcript is automatically converted between provider formats (OpenAI Responses ↔ Anthropic ↔ OpenAI Chat Completions). Reasoning items are dropped (model-specific).

## Usage

```bash
# In a running session, switch the model for the current session
/model-switch claude-opus-5-5
/model-switch gpt-6-astra
/model-switch gemini-4-carbon

# With explicit provider (auto-detected if omitted)
/model-switch anthropic/claude-opus-5-5
/model-switch openai-responses/gpt-6-astra
/model-switch openai-chat/gemini-4-carbon

# For a specific subagent (passed via Capsule)
/model-switch test-executor:gpt-6-astra
/model-switch qa-manager:claude-opus-5-5
```

## Implementation

Run the model switch script with the target model/provider:

```bash
# In a running session, with the session directory passed explicitly:
python3 .claude/scripts/model-switch.py <model> [--provider <provider>] --cwd <session-directory>

# Examples:
python3 .claude/scripts/model-switch.py claude-opus-5-5 --cwd "$PWD"
python3 .claude/scripts/model-switch.py gpt-6-astra --provider openai-responses --cwd "$PWD"
python3 .claude/scripts/model-switch.py gemini-4-carbon --provider google-vertex --cwd "$PWD"
```

## What happens

1. **Transcript conversion**: The current session's transcript is converted from the source provider format to the target provider format using `qa_utils.providers.convert()`.
2. **Config update**: `config.json` is updated with the new `model` and `provider` values.
3. **Cost projection**: The status line reflects the new provider's pricing.
4. **Provider switch**: If the provider changes (e.g., OpenAI Responses → Anthropic), the session's provider config is updated.
5. **Transcript conversion**: All existing messages, tool calls, and tool results are converted to the target provider's format. Reasoning items are dropped (model-specific). Tool call IDs are remapped. Image parts are converted between formats.

## Supported provider formats

| Source/Target | Format | Provider string |
|---|---|---|
| OpenAI Responses API | `input`/`output` items, `function_call`/`function_call_output` | `openai-responses` |
| Anthropic Messages API | `role`/`content` with `tool_use`/`tool_result` | `anthropic` |
| OpenAI Chat Completions | `messages` with `tool_calls`/`tool` | `openai-chat` |

## Conversion details

- **Reasoning items**: Dropped (model-specific, not portable)
- **Tool call IDs**: Remapped to maintain consistency
- **Image parts**: `input_image` ↔ `image_url` ↔ `image` (base64)
- **Developer notes** (Responses) → User messages (Anthropic/Chat) or kept (Responses)
- **Tool call IDs**: Remapped to maintain consistency across formats
- **System/Developer messages**: Converted appropriately per format

## Cost projection

After switch, the status line reflects the new provider's pricing:
- `estimate_cost()` uses the new provider's pricing table
- Status line shows updated cost projection for subsequent turns
- `qa_utils.pricing.estimate_cost()` uses the new provider's pricing

## Constraints

- Only between turns (not mid-tool-call)
- Reasoning content is lost (model-specific)
- Some provider-specific features may not translate (e.g., Anthropic's `thinking` blocks)
- User is informed of conversion and any data loss
- Only works for supported provider triplets (Responses ↔ Anthropic ↔ Chat)

## Read-only boundary

This skill only converts the transcript and updates config. It does not:
- Modify the session's evidence or artifacts
- Change the session's project/product routing
- Modify the session's skills or agents
- Access the network (except for reading config)

## Constraints

- Only between turns (not mid-tool-call)
- User must confirm if provider changes
- Cost projection is approximate (uses `qa_utils.pricing` tables)
- Some provider-specific features don't translate (documented in converter)