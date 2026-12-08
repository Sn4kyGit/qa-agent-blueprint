#!/bin/bash
# Record E2E Baselines — runs 5 core workflows and captures their behavior
# Output: JSON files in tests/baselines/e2e/

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASELINE_DIR="$REPO_ROOT/tests/baselines/e2e"
mkdir -p "$BASELINE_DIR"

echo "Recording E2E Baselines..."
echo "=========================="

# We use a mock provider approach - these are the 5 core workflows:
# 1. test-ticket (hybrid mode)
# 2. retest-bug (cli-first)
# 3. deploy-to-stage (with shadow mode)
# 4. onboard-project (new project)
# 5. model-switch (after week 3 - placeholder)

WORKFLOWS=(
    "test-ticket:hybrid"
    "retest-bug:cli-first"
    "deploy-to-stage:shadow"
    "onboard-project:new"
)

TIMESTAMP=$(date -u +"%Y%m%d-%H%M%S")
RUN_DIR="$BASELINE_DIR/$TIMESTAMP"
mkdir -p "$RUN_DIR"

echo "Run directory: $RUN_DIR"
echo ""

# Since we don't have a mock provider set up yet, we create placeholder baselines
# that describe the EXPECTED behavior. Real recording will happen when mock provider is ready.

cat > "$RUN_DIR/metadata.json" <<EOF
{
  "timestamp": "$(date -u +"%Y-%m-%dT%H:%M:%SZ")",
  "git_commit": "$(git rev-parse HEAD)",
  "git_branch": "$(git branch --show-current)",
  "workflows": []
}
EOF

for wf in "${WORKFLOWS[@]}"; do
    IFS=':' read -r name mode <<< "$wf"
    echo "Creating baseline for: $name ($mode)"
    
    cat > "$RUN_DIR/${name}.json" <<EOF
{
  "workflow": "$name",
  "mode": "$mode",
  "status": "placeholder",
  "note": "Real baseline requires mock provider setup. This documents expected behavior.",
  "expected_steps": [
    "preflight",
    "intake",
    "readiness",
    "recon",
    "planning",
    "execution",
    "verification",
    "reporting"
  ],
  "expected_artifacts": [
    "execution_summary.json",
    "run.json",
    "verdict.json",
    "evidence/<KEY>/<TICKET>/<TS>/"
  ],
  "quality_gates": {
    "evidence_required": true,
    "validator_passes": true,
    "court_skipped_fastpath": true
  }
}
EOF
    
    # Update metadata
    python3 -c "
import json, sys
meta = json.load(open('$RUN_DIR/metadata.json'))
meta['workflows'].append('$name')
json.dump(meta, open('$RUN_DIR/metadata.json', 'w'), indent=2)
"
done

echo ""
echo "Placeholder baselines created in: $RUN_DIR"
echo ""
echo "To record REAL baselines when mock provider is ready:"
echo "  1. Set up mock provider (OpenAI-compatible, returns deterministic responses)"
echo "  2. Run each workflow against mock provider"
echo "  3. Capture: duration, token usage, artifacts produced, verdict"
echo "  4. Replace placeholders with real data"
echo ""
echo "Done."
