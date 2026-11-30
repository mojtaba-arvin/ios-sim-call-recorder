#!/usr/bin/env python3
"""Validate the canonical human-authored Git branch naming contract."""
from __future__ import annotations

import re
import sys

BRANCH_NAME_PATTERN = re.compile(
    r"^(main|(feat|fix|test|docs|refactor|perf|ci|build|chore|audit|quality)/"
    r"issue-[0-9]+-[a-z0-9]+(-[a-z0-9]+)*)$"
)


def is_valid_branch_name(branch_name: str) -> bool:
    """Return whether branch_name fully matches the canonical contract."""
    return BRANCH_NAME_PATTERN.fullmatch(branch_name) is not None


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    if len(args) != 1:
        print(
            "usage: python3 scripts/validate_branch_name.py <branch-name>",
            file=sys.stderr,
        )
        return 2

    branch_name = args[0]
    if not is_valid_branch_name(branch_name):
        print(
            f"invalid branch name: {branch_name!r}; expected main or "
            "<type>/issue-<number>-<lowercase-kebab-slug>",
            file=sys.stderr,
        )
        return 1

    print(f"valid branch name: {branch_name}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
