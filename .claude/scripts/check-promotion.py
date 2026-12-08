#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Copyright (c) 2026 Sn4kyGit

"""Anti-contamination scanner for /retro-learn promotion proposals.

Before a learning is promoted into standing instruction (`.claude/rules/`,
`SKILL.md`, hooks, templates), this scanner checks the proposed text for:

  - ticket keys (task trivia — adapted from Harness²'s "generalize, do not
    memorize" test: a standing rule that cites this task's specifics is
    trivia and stays in `learnings.md`),
  - secret-shaped values (access keys, tokens, private keys, bearer
    credentials, password assignments),
  - PII (email addresses).

Pattern-shaped on purpose: anything a regex can check is fixture territory
(`.claude/hooks/tests/promotion-scanner-fixtures.sh`), never a model judge.
Ticket keys may be legitimate provenance and can be overridden with
`--allow-ticket-key`; secrets and PII always fail.

Usage:
    python3 check-promotion.py <proposal-file> [--allow-ticket-key]

Exit codes: 0 = clean, 1 = findings (listed on stdout), 2 = usage error.
"""
import argparse
import pathlib
import re
import sys

TICKET = re.compile(r"\b[A-Z][A-Z0-9]{1,9}-\d+\b")

EMAIL = re.compile(r"\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b")

# (label, pattern) — every match is a finding named "<label>". Keep this list
# small and value-shaped: prose about secrets is not a secret (the fixtures
# pin both false-positive cases).
SECRETS = [
    ("AWS access key", re.compile(r"\bAKIA[0-9A-Z]{16}\b")),
    ("GitHub token", re.compile(r"\bgh[pousr]_[A-Za-z0-9]{20,}\b")),
    ("Slack token", re.compile(r"\bxox[baprs]-[A-Za-z0-9-]{10,}\b")),
    ("private key block", re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----")),
    ("JWT", re.compile(r"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b")),
    ("bearer credential", re.compile(r"(?i)\bbearer\s+[A-Za-z0-9._-]{20,}")),
    (
        "credential assignment",
        re.compile(
            r"(?i)\b(?:password|passwd|secret|api[_-]?keys?|access[_-]?token|auth[_-]?token|token)"
            r"\s*[:=]\s*['\"]?([A-Za-z0-9/+_.-]{12,})"
        ),
    ),
]


def _value_shaped(match: re.Match) -> bool:
    """The credential-assignment value must look like a value, not like prose:
    at least one letter AND one digit. 'token: never store values in files'
    is guidance; 'password = Sup3rS3cretValue99' is a leak."""
    value = match.group(1)
    return any(c.isalpha() for c in value) and any(c.isdigit() for c in value)


def scan_text(text: str, *, allow_ticket_key: bool = False) -> list[str]:
    """Return one finding line per hit; empty list means clean."""
    findings: list[str] = []
    for lineno, line in enumerate(text.splitlines(), start=1):
        if not allow_ticket_key:
            for m in TICKET.finditer(line):
                findings.append(
                    f"ticket key: {m.group(0)} at line {lineno} "
                    "(task trivia — use --allow-ticket-key for legitimate provenance)"
                )
        for label, pattern in SECRETS:
            for m in pattern.finditer(line):
                if label == "credential assignment" and not _value_shaped(m):
                    continue
                findings.append(f"secret: {label} at line {lineno}")
        for m in EMAIL.finditer(line):
            findings.append(f"pii: email address {m.group(0)} at line {lineno}")
    return findings


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(
        prog="check-promotion.py",
        usage="check-promotion.py <proposal-file> [--allow-ticket-key]",
    )
    parser.add_argument("proposal", help="the promotion proposal file to scan")
    parser.add_argument(
        "--allow-ticket-key",
        action="store_true",
        help="ticket keys are legitimate provenance in this proposal",
    )
    try:
        args = parser.parse_args(argv)
    except SystemExit:
        return 2

    path = pathlib.Path(args.proposal)
    if not path.is_file():
        print(f"usage: proposal file not found: {path}", file=sys.stderr)
        return 2

    findings = scan_text(
        path.read_text(encoding="utf-8", errors="replace"),
        allow_ticket_key=args.allow_ticket_key,
    )
    if findings:
        print(f"{len(findings)} finding(s) in {path}:")
        for line in findings:
            print(f"  {line}")
        return 1
    print(f"clean: {path}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
