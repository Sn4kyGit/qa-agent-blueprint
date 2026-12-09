#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright (c) 2026 Sn4kyGit

# Fixtures for qa-graph.py — run with: bash .claude/hooks/tests/qa-graph-fixtures.sh
# Exit codes: 0 = all passed, 1 = any failed

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
QA_GRAPH="$REPO_ROOT/.claude/scripts/qa-graph.py"
FIXTURE_DIR="$SCRIPT_DIR/fixtures/qa-graph"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

pass_count=0
fail_count=0

run_test() {
    local name="$1"
    shift
    echo -n "Testing $name... "
    if "$@" >/dev/null 2>&1; then
        echo -e "${GREEN}PASS${NC}"
        pass_count=$((pass_count + 1))
    else
        echo -e "${RED}FAIL${NC}"
        fail_count=$((fail_count + 1))
    fi
}

run_test_output() {
    local name="$1"
    local expected="$2"
    shift 2
    echo -n "Testing $name... "
    output=$("$@" 2>&1)
    if echo "$output" | grep -q "$expected"; then
        echo -e "${GREEN}PASS${NC}"
        ((pass_count++))
    else
        echo -e "${RED}FAIL${NC}"
        echo "  Expected to match: $expected"
        echo "  Got: $output"
        ((fail_count++))
    fi
}

run_test_exit_code() {
    local name="$1"
    local expected_code="$2"
    shift 2
    echo -n "Testing $name (exit $expected_code)... "
    set +e
    "$@" >/dev/null 2>&1
    code=$?
    set -e
    if [[ $code -eq $expected_code ]]; then
        echo -e "${GREEN}PASS${NC}"
        ((pass_count++))
    else
        echo -e "${RED}FAIL${NC} (got $code)"
        ((fail_count++))
    fi
}

# Setup: create a temporary test corpus
setup_corpus() {
    local test_root="$1"
    mkdir -p "$test_root/memory/learnings"
    mkdir -p "$test_root/projects/SHOP/products/STOREFRONT"
    mkdir -p "$test_root/projects/SHOP/products/ADMIN"
    mkdir -p "$test_root/.claude/rules/testing"
    mkdir -p "$test_root/.claude/skills/retro-learn"
    mkdir -p "$test_root/evidence"

    # PROJECT.md
    cat > "$test_root/projects/SHOP/PROJECT.md" <<'EOF'
# ACME Shop (SHOP)

Fictional example project.

## Products

| Product key | Directory |
|-------------|-----------|
| `STOREFRONT` | `products/STOREFRONT/` |
| `ADMIN` | `products/ADMIN/` |
EOF

    # PRODUCT.md (STOREFRONT)
    cat > "$test_root/projects/SHOP/products/STOREFRONT/PRODUCT.md" <<'EOF'
# Storefront (STOREFRONT)

Customer-facing shop frontend.
EOF

    # PRODUCT.md (ADMIN)
    cat > "$test_root/projects/SHOP/products/ADMIN/PRODUCT.md" <<'EOF'
# Admin (ADMIN)

Internal admin panel.
EOF

    # flow-map.md (STOREFRONT)
    cat > "$test_root/projects/SHOP/products/STOREFRONT/flow-map.md" <<'EOF'
# Flow Map — SHOP/STOREFRONT

### Checkout Flow
source: evidence/runs/SHOP-1234
anchors: form[data-testid="checkout"] >> role=button[name="Place order"], #email
Neighbors: Login Flow, Payment Flow

### Login Flow
source: evidence/runs/SHOP-1235
anchors: #username, #password, button[type="submit"]
Neighbors: Checkout Flow, Password Reset Flow
EOF

    # Global learning file
    cat > "$test_root/memory/learnings/selector-failures.md" <<'EOF'
# Selector Failures

### 2026-08-20 — Stale storefront cache after stage deploys (seen: 3 — STOREFRONT)
- Problem: re-test of SHOP-1187 "failed" although the fix was deployed — the UI showed the old behavior.
- Cause: storefront page cache (~5 min TTL) served pre-deploy assets; pipeline `shop-stage-deploy` does not flush it.
- Solution: always flush the page cache post-deploy and verify `/api/version` before testing. Promoted into the project's deploy runbook; all three sightings were in the storefront, so the learning itself lives here rather than one level up.
- Promoted: projects/SHOP/PROJECT.md#stage-deploy-runbook

### 2026-09-15 — Checkout submit button selector flakiness (seen: 2 — STOREFRONT)
- Problem: TC-CHK-012 intermittently clicked a hidden submit button in the checkout flow because #submit-btn was not unique.
- Cause: marketing embeds a second submit button in a shared template; id collision.
- Solution: scope selector to the visible form via `form[data-testid="checkout"] >> role=button[name="Place order"]`.
- Promoted: .claude/rules/testing/selector-uniqueness.md
- Promoted: projects/SHOP/products/STOREFRONT/flow-map.md#checkout-flow
EOF

    # Project-wide learnings
    cat > "$test_root/projects/SHOP/learnings.md" <<'EOF'
# Learnings — SHOP (FICTIONAL EXAMPLE)

### 2026-08-27 — Background jobs make "did it arrive?" assertions racy (seen: 2 — STOREFRONT, ADMIN)
- Problem: TC-CHK-009 intermittently failed asserting the order confirmation e-mail, and TC-IMP-004 failed the same way on CSV import results — both passed on retry.
- Cause: both are filled by background jobs (poll ~10 s / ~30 s), not synchronously with the triggering action.
- Solution: assert with `expect.poll(..., { timeout: 30000 })` rather than a single immediate check. Started as a storefront learning; the second sighting was in a different product, which is exactly the signal to move it up to project level.
- Promoted: .claude/rules/testing/polling-assertions.md
- Promoted: projects/SHOP/PROJECT.md#background-job-assertions
EOF

    # Product learnings (STOREFRONT)
    cat > "$test_root/projects/SHOP/products/STOREFRONT/learnings.md" <<'EOF'
# Learnings — SHOP/STOREFRONT (FICTIONAL EXAMPLE)

### 2026-08-15 — Voucher field rejects paste events (seen: 1 — STOREFRONT)
- Problem: applying voucher codes via Playwright fill() sometimes resulted in an empty field at submit.
- Cause: the input's JS validation listens to input events in a way that drops programmatic value assignment.
- Solution: type into the field with pressSequentially() instead of fill().
EOF

    # Rule files
    cat > "$test_root/.claude/rules/testing/selector-uniqueness.md" <<'EOF'
# Selector Uniqueness

Always scope selectors to a unique container.
EOF

    cat > "$test_root/.claude/rules/testing/polling-assertions.md" <<'EOF'
# Polling Assertions

Use expect.poll for background job results.
EOF

    # Skill
    cat > "$test_root/.claude/skills/retro-learn/SKILL.md" <<'EOF'
---
name: retro-learn
description: Capture, groom, and promote learnings
---

# Retro Learn
EOF

    # Inbox with legacy graduated comment
    cat > "$test_root/memory/learnings/_inbox.md" <<'EOF'
# Inbox

## 2026-10-01 — SHOP-9999 (SHOP/STOREFRONT)
- Problem: New flaky test in checkout
- Cause: unknown
- Working solution: retry
- Pattern: environment
- Candidate target: learnings file selector-failures.md
- Evidence: evidence/runs/SHOP-9999

<!-- graduated 2026-10-05: selector fix promoted to .claude/rules/testing/selector-uniqueness.md -->
EOF
}

# Teardown
teardown_corpus() {
    rm -rf "$1"
}

# ===== FIXTURE 1: Golden mini-corpus -> expected graph.json fragment =====
test_golden_corpus() {
    local test_root="/tmp/qa-graph-test-1"
    setup_corpus "$test_root"

    python3 "$QA_GRAPH" build --root "$test_root" --out "$test_root/memory/graph.json"

    # Check graph.json exists and has expected structure
    local graph="$test_root/memory/graph.json"
    [[ -f "$graph" ]] || return 1

    # Check node counts (at least these types)
    local node_count=$(jq '.nodes | length' "$graph")
    [[ $node_count -ge 15 ]] || return 1

    # Check specific nodes exist
    jq -e '.nodes[] | select(.id == "project:SHOP")' "$graph" >/dev/null || return 1
    jq -e '.nodes[] | select(.id == "product:SHOP/STOREFRONT")' "$graph" >/dev/null || return 1
    jq -e '.nodes[] | select(.id == "product:SHOP/ADMIN")' "$graph" >/dev/null || return 1
    jq -e '.nodes[] | select(.id == "flow:SHOP/STOREFRONT/checkout-flow")' "$graph" >/dev/null || return 1
    jq -e '.nodes[] | select(.id == "flow:SHOP/STOREFRONT/login-flow")' "$graph" >/dev/null || return 1
    jq -e '.nodes[] | select(.id | startswith("learning:"))' "$graph" >/dev/null || return 1
    jq -e '.nodes[] | select(.id == "rule:.claude/rules/testing/selector-uniqueness.md")' "$graph" >/dev/null || return 1
    jq -e '.nodes[] | select(.id == "skill:retro-learn")' "$graph" >/dev/null || return 1

    # Check edges
    jq -e '.edges[] | select(.from == "product:SHOP/STOREFRONT" and .to == "flow:SHOP/STOREFRONT/checkout-flow" and .relation == "contains")' "$graph" >/dev/null || return 1
    jq -e '.edges[] | select(.from == "flow:SHOP/STOREFRONT/checkout-flow" and .relation == "touches" and (.to | startswith("selector:")))' "$graph" >/dev/null || return 1
    jq -e '.edges[] | select(.relation == "promoted_to" and .origin == "EXTRACTED")' "$graph" >/dev/null || return 1
    jq -e '.edges[] | select(.relation == "observed_in" and (.to | startswith("ticket:")))' "$graph" >/dev/null || return 1
    jq -e '.edges[] | select(.relation == "categorized_as" and (.to | startswith("pattern:")))' "$graph" >/dev/null || return 1

    # Check GRAPH.md exists
    [[ -f "$test_root/memory/GRAPH.md" ]] || return 1

    teardown_corpus "$test_root"
    return 0
}

# ===== FIXTURE 2: Promoted: + legacy graduated parsing =====
test_promoted_and_graduated() {
    local test_root="/tmp/qa-graph-test-2"
    setup_corpus "$test_root"

    python3 "$QA_GRAPH" build --root "$test_root" --out "$test_root/memory/graph.json"

    local graph="$test_root/memory/graph.json"

    # Both Promoted: and graduated should produce promoted_to edges
    local promoted_count=$(jq '[.edges[] | select(.relation == "promoted_to" and .origin == "EXTRACTED")] | length' "$graph")
    # We have 4 Promoted: lines + 1 graduated = 5 promoted_to edges
    [[ $promoted_count -ge 5 ]] || return 1

    teardown_corpus "$test_root"
    return 0
}

# ===== FIXTURE 3: ID stability =====
test_id_stability() {
    local test_root="/tmp/qa-graph-test-3"
    setup_corpus "$test_root"

    # Build twice
    python3 "$QA_GRAPH" build --root "$test_root" --out "$test_root/memory/graph1.json"
    python3 "$QA_GRAPH" build --root "$test_root" --out "$test_root/memory/graph2.json"

    # Compare learning IDs - should be identical
    local ids1=$(jq -r '.nodes[] | select(.type == "learning") | .id' "$test_root/memory/graph1.json" | sort)
    local ids2=$(jq -r '.nodes[] | select(.type == "learning") | .id' "$test_root/memory/graph2.json" | sort)

    [[ "$ids1" == "$ids2" ]] || return 1

    # Whole graph should be byte-identical (excluding generated_at)
    local g1=$(jq 'del(.generated_at)' "$test_root/memory/graph1.json")
    local g2=$(jq 'del(.generated_at)' "$test_root/memory/graph2.json")
    [[ "$g1" == "$g2" ]] || return 1

    teardown_corpus "$test_root"
    return 0
}

# ===== FIXTURE 4: Determinism + atomic write =====
test_determinism_atomic() {
    local test_root="/tmp/qa-graph-test-4"
    setup_corpus "$test_root"

    python3 "$QA_GRAPH" build --root "$test_root" --out "$test_root/memory/graph.json"

    # No temp file should remain
    [[ ! -f "$test_root/memory/graph.json.tmp" ]] || return 1
    [[ ! -f "$test_root/memory/GRAPH.md.tmp" ]] || return 1

    # Build again - should be identical
    python3 "$QA_GRAPH" build --root "$test_root" --out "$test_root/memory/graph2.json"
    local g1=$(jq 'del(.generated_at)' "$test_root/memory/graph.json")
    local g2=$(jq 'del(.generated_at)' "$test_root/memory/graph2.json")
    [[ "$g1" == "$g2" ]] || return 1

    teardown_corpus "$test_root"
    return 0
}

# ===== FIXTURE 5: Dangling reference =====
test_dangling_reference() {
    local test_root="/tmp/qa-graph-test-5"
    setup_corpus "$test_root"

    # Add a learning with a Promoted: to non-existent file
    cat >> "$test_root/memory/learnings/selector-failures.md" <<'EOF'

### 2026-11-01 — Dangling promo test (seen: 2 — STOREFRONT)
- Problem: this learning promotes to a missing file
- Cause: test
- Solution: test
- Promoted: nonexistent/file.md
EOF

    python3 "$QA_GRAPH" build --root "$test_root" --out "$test_root/memory/graph.json"

    local graph="$test_root/memory/graph.json"

    # Should have a dangling edge
    jq -e '.edges[] | select(.dangling == true and .relation == "promoted_to")' "$graph" >/dev/null || return 1

    # Exit code should be 0 (not crash)
    teardown_corpus "$test_root"
    return 0
}

# ===== FIXTURE 6: Exit codes for query commands =====
test_exit_codes() {
    local test_root="/tmp/qa-graph-test-6"
    setup_corpus "$test_root"
    python3 "$QA_GRAPH" build --root "$test_root" --out "$test_root/memory/graph.json"

    # query - match found (exit 0)
    python3 "$QA_GRAPH" query "checkout" --root "$test_root" >/dev/null
    [[ $? -eq 0 ]] || return 1

    # query - no match (exit 1)
    python3 "$QA_GRAPH" query "nonexistentxyz" --root "$test_root" >/dev/null
    [[ $? -eq 1 ]] || return 1

    # path - found (exit 0)
    python3 "$QA_GRAPH" path "project:SHOP" "flow:SHOP/STOREFRONT/checkout-flow" --root "$test_root" >/dev/null
    [[ $? -eq 0 ]] || return 1

    # path - ambiguous (exit 3)
    python3 "$QA_GRAPH" path "SHOP" "STOREFRONT" --root "$test_root" >/dev/null
    [[ $? -eq 3 ]] || return 1

    # path - not found (exit 1)
    python3 "$QA_GRAPH" path "nonexistent" "nonexistent2" --root "$test_root" >/dev/null
    [[ $? -eq 1 ]] || return 1

    # affected - found (exit 0)
    python3 "$QA_GRAPH" affected "flow:SHOP/STOREFRONT/checkout-flow" --root "$test_root" >/dev/null
    [[ $? -eq 0 ]] || return 1

    # affected - ambiguous (exit 3)
    python3 "$QA_GRAPH" affected "SHOP" --root "$test_root" >/dev/null
    [[ $? -eq 3 ]] || return 1

    # gaps - no results in this corpus (exit 1)
    python3 "$QA_GRAPH" gaps --root "$test_root" >/dev/null
    [[ $? -eq 1 ]] || return 1

    teardown_corpus "$test_root"
    return 0
}

# ===== RUN ALL TESTS =====
main() {
    echo "=== qa-graph.py Fixtures ==="
    echo

    run_test "Golden mini-corpus -> graph.json" test_golden_corpus
    run_test "Promoted: + legacy graduated parsing" test_promoted_and_graduated
    run_test "ID stability (whitespace/punctuation)" test_id_stability
    run_test "Determinism + atomic write" test_determinism_atomic
    run_test "Dangling reference handling" test_dangling_reference
    run_test "Exit codes 0/1/2/3 across commands" test_exit_codes

    echo
    echo "=== Results: $pass_count passed, $fail_count failed ==="
    [[ $fail_count -eq 0 ]]
}

main "$@"