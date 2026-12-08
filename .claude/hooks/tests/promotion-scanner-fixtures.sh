#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright (c) 2026 Sn4kyGit

#
# promotion-scanner-fixtures.sh — fixture test for check-promotion.py, the
# anti-contamination scanner the /retro-learn promote step runs before any
# promotion into rules/skills/hooks/templates is written. Adapted from
# Harness²'s library-write scrubbing (grader-verdict scrub + leak_globs):
# task trivia (ticket keys) and secret/PII patterns never become standing
# rules. The scanner is pattern-shaped on purpose — anything a regex can
# check belongs here, never in a model judge.
#
# Usage:  bash .claude/hooks/tests/promotion-scanner-fixtures.sh
# Exit:   0 = all fixtures pass, otherwise the number of failures.
#
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCAN="$HERE/../../scripts/check-promotion.py"
[ -f "$SCAN" ] || { echo "check-promotion.py not found at $SCAN" >&2; exit 1; }

fails=0
WORK="$(mktemp -d)"
trap 'rm -r "$WORK" 2>/dev/null' EXIT

# scan <name> <expected-exit> <proposal-text> [extra args...]
# Asserts the exit code; on failure prints the scanner output.
scan() {
  local name="$1" want="$2" text="$3"; shift 3
  local f="$WORK/proposal.md"
  printf '%s\n' "$text" > "$f"
  local out rc
  out="$(python3 "$SCAN" "$f" "$@" 2>&1)"
  rc=$?
  if [ "$rc" -eq "$want" ]; then
    printf 'ok    %s\n' "$name"
  else
    printf 'FAIL  %s\n      expected exit %s, got %s\n      output: %s\n' \
      "$name" "$want" "$rc" "$out"
    fails=$((fails + 1))
  fi
}

# finding <name> <expected-exit> <needle> <proposal-text> [extra args...]
# Asserts exit code AND that the output names the finding.
finding() {
  local name="$1" want="$2" needle="$3" text="$4"; shift 4
  local f="$WORK/proposal.md"
  printf '%s\n' "$text" > "$f"
  local out rc
  out="$(python3 "$SCAN" "$f" "$@" 2>&1)"
  rc=$?
  if [ "$rc" -eq "$want" ] && printf '%s' "$out" | grep -qi -- "$needle"; then
    printf 'ok    %s\n' "$name"
  else
    printf 'FAIL  %s\n      expected exit %s and output naming %s, got exit %s\n      output: %s\n' \
      "$name" "$want" "$needle" "$rc" "$out"
    fails=$((fails + 1))
  fi
}

# --- clean proposals pass ----------------------------------------------------
scan "clean generalized rule passes" 0 \
"### Retest build check
Before every retest, compare the stage build from the health endpoint against
the ticket's fix version and refuse the retest on mismatch."

scan "prose mentioning tokens is not a secret" 0 \
"### Secret handling
A token is stored in the keychain and referenced by key name; never write
credential values into files, commands, or chat."

# --- task trivia: ticket keys -------------------------------------------------
finding "ticket key in rule text is flagged" 1 "ticket key" \
"### Retest build check
Before every retest, check the build like we did in SHOP-4711."

scan "ticket key allowed with explicit override" 0 \
"### Provenance example
Origin ticket: SHOP-4711." --allow-ticket-key

# --- secret patterns ----------------------------------------------------------
finding "AWS access key is flagged" 1 "secret" \
"### CI example
The runner uses AKIAIOSFODNN7EXAMPLE for uploads."

finding "GitHub token is flagged" 1 "secret" \
"### Automation note
Call the API with ghp_abcdefghijklmnopqrstuvwx1234 in the header."

finding "private key block is flagged" 1 "secret" \
"### SSH setup
Use this key: -----BEGIN OPENSSH PRIVATE KEY-----
b3BlbnNzaC1rZXkta2V5LXZlcnNpb24tMDAwMDAwMDA=
-----END OPENSSH PRIVATE KEY-----"

finding "bearer credential is flagged" 1 "secret" \
"### Header shape
Authorization: Bearer abcd1234efgh5678ijkl9012mnop"

finding "password assignment with a value is flagged" 1 "secret" \
"### Config shape
password = Sup3rS3cretValue99"

scan "password as a topic, no value, passes" 0 \
"### Credentials
Passwords and API keys are entered by the human via the keychain dialog,
never into the chat."

# --- PII ----------------------------------------------------------------------
finding "email address is flagged" 1 "pii" \
"### Escalation
Report failures to jane.doe@example.com."

# --- usage --------------------------------------------------------------------
out="$(python3 "$SCAN" "$WORK/does-not-exist.md" 2>&1)"
rc=$?
if [ "$rc" -eq 2 ] && printf '%s' "$out" | grep -qi "usage"; then
  printf 'ok    missing file is a usage error\n'
else
  printf 'FAIL  missing file is a usage error\n      expected exit 2 and usage in output, got exit %s\n      output: %s\n' \
    "$rc" "$out"
  fails=$((fails + 1))
fi

# --- summary ------------------------------------------------------------------
if [ "$fails" -eq 0 ]; then
  echo "all fixtures passed"
  exit 0
fi
echo "$fails fixture(s) failed" >&2
exit "$fails"
