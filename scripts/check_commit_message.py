#!/usr/bin/env python3
"""Validate repository commit subjects and all commits in a pull request."""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

ALLOWED_TYPES = {
    "build", "chore", "ci", "docs", "feat", "fix", "infra", "perf",
    "merge", "refactor", "research", "revert", "security", "style", "test",
}
HEADER = re.compile(
    r"^(?P<type>[a-z]+)(?:\((?P<scope>[a-z0-9]+(?:-[a-z0-9]+)*)\))?"
    r"(?P<breaking>!)?: (?P<summary>\S(?:.*\S)?)$"
)
GENERIC = {"updates", "work", "misc", "fix stuff", "wip"}
MAX_SUBJECT_LENGTH = 100


def validate_message(message: str, *, merge_commit: bool = False) -> list[str]:
    if not isinstance(message, str) or not message:
        return ["commit message is empty"]
    lines = message.splitlines()
    subject = lines[0] if lines else ""
    if merge_commit and subject.startswith("Merge "):
        return []
    errors: list[str] = []
    if subject != subject.strip():
        errors.append("subject has leading or trailing whitespace")
    if len(subject) > MAX_SUBJECT_LENGTH:
        errors.append(f"subject exceeds {MAX_SUBJECT_LENGTH} characters")
    match = HEADER.fullmatch(subject)
    if not match:
        errors.append("subject must match '<type>(<optional-scope>)!: <summary>'")
        return errors
    if match.group("type") not in ALLOWED_TYPES:
        errors.append(f"unsupported commit type: {match.group('type')}")
    if match.group("type") == "merge" and not merge_commit:
        errors.append("merge type requires verified multi-parent commit metadata")
    summary = match.group("summary")
    if summary.endswith("."):
        errors.append("subject must not end with a period")
    if summary.strip().lower() in GENERIC:
        errors.append("subject summary is too generic")
    if match.group("breaking"):
        footer = next(
            (line.partition(":")[2].strip() for line in lines[1:]
             if line.startswith("BREAKING CHANGE:")),
            "",
        )
        if not footer:
            errors.append("breaking header requires a non-empty BREAKING CHANGE: footer")
    return errors


def get_json(url: str, token: str) -> object:
    request = urllib.request.Request(
        url,
        headers={
            "Accept": "application/vnd.github+json",
            "Authorization": "Bearer " + token,
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "ios-sim-call-recorder-commit-message-policy",
        },
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.loads(response.read().decode("utf-8"))


def fetch_pr_commits(repository: str, pr_number: int, token: str) -> list[dict]:
    base = f"https://api.github.com/repos/{repository}/pulls/{pr_number}/commits"
    commits: list[dict] = []
    page = 1
    while True:
        batch = get_json(f"{base}?per_page=100&page={page}", token)
        if not isinstance(batch, list):
            raise RuntimeError(f"GitHub API page {page} was not a commit list")
        if page == 1 and not batch:
            raise RuntimeError("GitHub API returned no PR commits; refusing to pass")
        for item in batch:
            if not isinstance(item, dict) or not isinstance(item.get("commit"), dict):
                raise RuntimeError(f"GitHub API page {page} contains malformed commit data")
        commits.extend(batch)
        if len(batch) < 100:
            return commits
        page += 1


def validate_pr(title: str, commits: list[dict]) -> list[str]:
    errors: list[str] = []
    errors.extend(f"PR title: {e}" for e in validate_message(title))
    for item in commits:
        sha = str(item.get("sha") or "unknown")[:12]
        commit = item["commit"]
        parents = item.get("parents")
        if not isinstance(parents, list):
            errors.append(f"{sha}: missing parent metadata; cannot classify merge exception")
            continue
        is_merge = len(parents) >= 2
        for error in validate_message(commit.get("message", ""), merge_commit=is_merge):
            errors.append(f"{sha}: {error}")
    return errors


def self_test() -> None:
    valid = [
        "feat(backend): add durable command dispatch",
        "fix: reject malformed payloads",
        "infra(ops): add retention worker alarms",
        "research(product): compare capture pathways",
        "style(git): format validator imports",
        "revert(core): restore prior state transition",
        "feat(api)!: remove legacy response field\n\nBREAKING CHANGE: clients must use the replacement field",
    ]
    for message in valid:
        assert not validate_message(message), (message, validate_message(message))
    invalid = [
        "",
        "Feat(core): use uppercase type",
        "feat(Audio): reject uppercase scope",
        "unknown(core): add behavior",
        "feat(core): ",
        "feat(core): updates",
        "feat(core): add behavior.",
        "feat(core): " + "x" * 100,
        "feat(api)!: remove legacy response field",
    ]
    for message in invalid:
        assert validate_message(message), message
    assert not validate_message("Merge main into feature branch", merge_commit=True)
    assert validate_message("Merge main into feature branch")
    assert not validate_message("merge(main): sync latest local companion acceptance", merge_commit=True)
    assert validate_message("merge(main): sync latest local companion acceptance")
    assert not validate_message("merge: sync latest local companion acceptance", merge_commit=True)
    assert validate_message("merge: sync latest local companion acceptance")
    assert validate_message("merge(main): updates", merge_commit=True)
    # Prove the non-head commit is checked, not just the PR head.
    fake = [
        {"sha": "a" * 40, "parents": [{"sha": "1"}],
         "commit": {"message": "feat(core): add valid feature"}},
        {"sha": "b" * 40, "parents": [{"sha": "1"}],
         "commit": {"message": "updates"}},
    ]
    assert any("bbbbbbbbbbbb" in error for error in validate_pr("chore(git): validate messages", fake))
    print("PASS: commit message policy self-tests")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--message-file")
    parser.add_argument("--check-pr", action="store_true")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        self_test()
    if args.message_file:
        errors = validate_message(Path(args.message_file).read_text(encoding="utf-8"))
        if errors:
            print("\n".join("ERROR: " + error for error in errors), file=sys.stderr)
            return 1
        print("PASS: commit message subject")
        return 0
    if args.check_pr:
        repository = os.environ.get("GITHUB_REPOSITORY", "")
        pr_number = int(os.environ.get("PR_NUMBER", "0"))
        title = os.environ.get("PR_TITLE", "")
        token = os.environ.get("GITHUB_TOKEN", "")
        if not repository or not pr_number or not title or not token:
            print("ERROR: missing repository, PR number, title, or token", file=sys.stderr)
            return 2
        commits = fetch_pr_commits(repository, pr_number, token)
        errors = validate_pr(title, commits)
        print(f"Checked PR title and all {len(commits)} commits in {repository}#{pr_number}")
        if errors:
            print("\n".join("ERROR: " + error for error in errors), file=sys.stderr)
            return 1
        print("PASS: PR title and all commit subjects comply")
        return 0
    if args.self_test:
        return 0
    parser.error("choose --message-file, --check-pr, or --self-test")
    return 2


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except urllib.error.HTTPError as error:
        print(f"ERROR: GitHub API HTTP {error.code}: {error.reason}", file=sys.stderr)
        raise SystemExit(2)
    except (urllib.error.URLError, TimeoutError, ValueError, RuntimeError) as error:
        print(f"ERROR: commit message audit incomplete: {error}", file=sys.stderr)
        raise SystemExit(2)
