#!/bin/bash
# Load Core Rules on Demand — PreToolUse hook
# Detects when agent references core rule topics and loads the relevant rule file

set -euo pipefail

# Read JSON input from stdin
INPUT=$(cat)
TOOL_NAME=$(echo "$INPUT" | jq -r '.tool_name // ""')
TOOL_ARGS=$(echo "$INPUT" | jq -r '.tool_input // {}')

# Only process certain tool calls that might reference rules
case "$TOOL_NAME" in
    "Read"|"Grep"|"Glob"|"Task"|"Bash")
        ;;
    *)
        exit 0
        ;;
esac

# Extract text content to scan for rule triggers
SCAN_TEXT=""

if [ "$TOOL_NAME" = "Read" ]; then
    SCAN_TEXT=$(echo "$TOOL_ARGS" | jq -r '.file_path // ""')
elif [ "$TOOL_NAME" = "Grep" ] || [ "$TOOL_NAME" = "Glob" ]; then
    SCAN_TEXT=$(echo "$TOOL_ARGS" | jq -r '.pattern // ""')
elif [ "$TOOL_NAME" = "Task" ]; then
    SCAN_TEXT=$(echo "$TOOL_ARGS" | jq -r '.prompt // ""')
elif [ "$TOOL_NAME" = "Bash" ]; then
    SCAN_TEXT=$(echo "$TOOL_ARGS" | jq -r '.command // ""')
fi

# Rule triggers mapping (keyword -> rule name)
# Format: "keyword|rule_name"
TRIGGERS=(
    "evidence|evidence-policy"
    "execution_summary|evidence-policy"
    "gate|evidence-policy"
    "artifact|evidence-policy"
    "verdict|evidence-policy"
    "PASS|evidence-policy"
    "FAIL|evidence-policy"
    "BLOCKED|evidence-policy"
    "NO_TEST|evidence-policy"
    "NEEDS_REVIEW|evidence-policy"
    "secret|security"
    "credential|security"
    "shadow|security"
    "forbidden|security"
    "PII|security"
    "keychain|security"
    "resolve-secrets|security"
    "qa-secrets|security"
    "vault|security"
    "prod|security"
    "token|token-discipline"
    "context|token-discipline"
    "lookup|token-discipline"
    "grep|token-discipline"
    "subagent|token-discipline"
    "MCP|token-discipline"
    "budget|token-discipline"
    "idle|token-discipline"
    "wait|token-discipline"
    "test level|qa-principles"
    "severity|qa-principles"
    "P0|qa-principles"
    "P1|qa-principles"
    "P2|qa-principles"
    "P3|qa-principles"
    "P4|qa-principles"
    "risk|qa-principles"
    "AAA|qa-principles"
    "acceptance criteria|qa-principles"
    "direct write|qa-principles"
    "test data|qa-principles"
    "product|product-layer"
    "routing|product-layer"
    "component|product-layer"
    "label|product-layer"
    "precedence|product-layer"
    "override|product-layer"
    "project-wide|product-layer"
    "secondary signal|product-layer"
    "spanning|product-layer"
)

# Check each trigger
LOADED_RULES=""
for trigger in "${TRIGGERS[@]}"; do
    KEYWORD="${trigger%%|*}"
    RULE="${trigger##*|}"

    # Case-insensitive match
    if echo "$SCAN_TEXT" | grep -qi "$KEYWORD"; then
        if [[ ! " $LOADED_RULES " =~ " $RULE " ]]; then
            LOADED_RULES="$LOADED_RULES $RULE"
        fi
    fi
done

# Load detected rules
for RULE in $LOADED_RULES; do
    CACHE_DIR="${HOME}/.qa-home/rules-cache"
    mkdir -p "$CACHE_DIR"
    CACHE_FILE="$CACHE_DIR/${RULE}.md"

    if [ ! -f "$CACHE_FILE" ]; then
        # Load rule from repo
        REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || echo "")"
        if [ -n "$REPO_ROOT" ] && [ -f "$REPO_ROOT/.claude/rules/core/${RULE}.md" ]; then
            cp "$REPO_ROOT/.claude/rules/core/${RULE}.md" "$CACHE_FILE"
            echo "[rule-loader] Loaded rule: $RULE" >&2
        fi
    fi
done

exit 0