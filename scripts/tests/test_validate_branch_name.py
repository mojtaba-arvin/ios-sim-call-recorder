from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from validate_branch_name import is_valid_branch_name
from agent_branch_name_hook import validate_requested_branch
from branch_name_policy import BranchPolicyError, load_branch_name_policy

REPOSITORY_ROOT = Path(__file__).resolve().parents[2]


class BranchNamePolicyTests(unittest.TestCase):
    def test_bootstrap_resolver_selects_consumer_validator(self) -> None:
        policy = load_branch_name_policy(REPOSITORY_ROOT)
        self.assertEqual(
            policy.source,
            "consumer validator scripts/validate_branch_name.py",
        )
        self.assertTrue(
            policy.accepts("fix/issue-367-restore-branch-validator")
        )
        self.assertFalse(policy.accepts("fix/issue-367"))

    def test_hook_rejection_guidance_does_not_impose_bootstrap_pattern(self) -> None:
        accepted, reason = validate_requested_branch("fix/issue-367", REPOSITORY_ROOT)
        self.assertFalse(accepted)
        self.assertIn("consumer validator scripts/validate_branch_name.py", reason)
        self.assertIn("target repository's executable", reason)
        self.assertNotIn("<type>/issue-N", reason)

    def test_branch_name_enforcement_workflow_is_repository_owned(self) -> None:
        manifest = json.loads(
            (REPOSITORY_ROOT / "bootstrap-manifest.json").read_text(encoding="utf-8")
        )
        self.assertEqual(
            manifest["desired_state"]["managed_paths"][
                ".github/workflows/branch-name-enforcement.yml"
            ],
            {"owner": "repository-owned"},
        )

    def test_declared_consumer_policy_never_falls_back_when_validator_missing(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            policy_document = root / "docs" / "governance" / "branch-naming.md"
            policy_document.parent.mkdir(parents=True)
            policy_document.write_text("# Local branch policy\\n", encoding="utf-8")
            with self.assertRaises(BranchPolicyError):
                load_branch_name_policy(root)

    def test_accepts_main(self) -> None:
        self.assertTrue(is_valid_branch_name("main"))

    def test_accepts_every_allowed_type(self) -> None:
        types = (
            "feat", "fix", "test", "docs", "refactor", "perf",
            "ci", "build", "chore", "audit", "quality",
        )
        for branch_type in types:
            with self.subTest(branch_type=branch_type):
                self.assertTrue(
                    is_valid_branch_name(
                        f"{branch_type}/issue-123-add-audio-ingestion"
                    )
                )

    def test_rejects_missing_issue_marker_or_number(self) -> None:
        for branch in ("feat/123-add-audio", "feat/issue-add-audio", "feat/issue--add-audio"):
            with self.subTest(branch=branch):
                self.assertFalse(is_valid_branch_name(branch))

    def test_rejects_missing_slug(self) -> None:
        self.assertFalse(is_valid_branch_name("feat/issue-123"))
        self.assertFalse(is_valid_branch_name("feat/issue-123-"))

    def test_rejects_unsupported_and_legacy_prefixes(self) -> None:
        for branch in (
            "feature/issue-123-add-audio",
            "research/issue-123-carrier-study",
            "work/123-route-resolution",
            "agent/issue-123-task",
            "release/issue-123-cut-release",
            "dependabot/npm/example",
        ):
            with self.subTest(branch=branch):
                self.assertFalse(is_valid_branch_name(branch))

    def test_rejects_uppercase_underscores_and_spaces(self) -> None:
        for branch in (
            "Feat/issue-123-add-audio",
            "feat/issue-123-Add-Audio",
            "feat/issue-123-add_audio",
            "feat/issue-123-add audio",
        ):
            with self.subTest(branch=branch):
                self.assertFalse(is_valid_branch_name(branch))

    def test_rejects_bad_separators_and_extra_segments(self) -> None:
        for branch in (
            "feat//issue-123-add-audio",
            "feat/issue-123--add-audio",
            "feat/issue-123--audio",
            "feat/issue-123-add-audio/",
            "feat/issue-123-add-audio/extra",
            "/feat/issue-123-add-audio",
        ):
            with self.subTest(branch=branch):
                self.assertFalse(is_valid_branch_name(branch))

    def test_rejects_newline_and_whitespace(self) -> None:
        self.assertFalse(is_valid_branch_name("main\n"))
        self.assertFalse(is_valid_branch_name(" main"))

    def test_cli_exit_codes_and_diagnostics(self) -> None:
        script = Path(__file__).resolve().parents[1] / "validate_branch_name.py"
        valid = subprocess.run(
            [sys.executable, str(script), "fix/issue-124-handle-empty-transcript"],
            check=False, capture_output=True, text=True,
        )
        self.assertEqual(valid.returncode, 0, valid.stderr)
        self.assertIn("valid branch name", valid.stdout)

        invalid = subprocess.run(
            [sys.executable, str(script), "fix/handle-empty-transcript"],
            check=False, capture_output=True, text=True,
        )
        self.assertEqual(invalid.returncode, 1)
        self.assertIn("expected main or", invalid.stderr)

        usage = subprocess.run(
            [sys.executable, str(script)],
            check=False, capture_output=True, text=True,
        )
        self.assertEqual(usage.returncode, 2)
        self.assertIn("usage:", usage.stderr)


if __name__ == "__main__":
    unittest.main()
