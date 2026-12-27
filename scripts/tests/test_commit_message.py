from __future__ import annotations

import unittest
from pathlib import Path
from unittest.mock import patch

from scripts.check_commit_message import (
    fetch_pr_commits,
    validate_message,
    validate_pr,
)


class CommitMessagePolicyTests(unittest.TestCase):
    def test_accepts_repository_types_and_optional_scope(self) -> None:
        for subject in (
            "feat(backend): add command dispatch",
            "fix: reject invalid consent",
            "infra(ops): add retention alarms",
            "research(product): compare providers",
            "security(storage): redact private payloads",
            "style(git): format validator",
        ):
            with self.subTest(subject=subject):
                self.assertEqual(validate_message(subject), [])

    def test_rejects_malformed_headers_and_unknown_types(self) -> None:
        for subject in (
            "",
            "Feat(core): uppercase type",
            "feat(Audio): uppercase scope",
            "unknown(core): unsupported type",
            "feat(core):",
            "feat(core): ",
        ):
            with self.subTest(subject=subject):
                self.assertTrue(validate_message(subject))

    def test_rejects_generic_summaries_and_trailing_period(self) -> None:
        self.assertTrue(validate_message("chore(core): updates"))
        self.assertTrue(validate_message("fix(core): repair invalid input."))

    def test_enforces_subject_length(self) -> None:
        self.assertTrue(validate_message("feat(core): " + "x" * 90))

    def test_requires_non_empty_breaking_change_footer(self) -> None:
        self.assertTrue(validate_message("feat(api)!: remove old field"))
        self.assertTrue(validate_message(
            "feat(api)!: remove old field\n\nBREAKING CHANGE: "
        ))
        self.assertEqual(validate_message(
            "feat(api)!: remove old field\n\nBREAKING CHANGE: use new field"
        ), [])

    def test_merge_exception_requires_merge_metadata(self) -> None:
        self.assertEqual(validate_message("Merge main into feature", merge_commit=True), [])
        self.assertTrue(validate_message("Merge main into feature"))
        self.assertEqual(
            validate_message("merge(main): sync latest local companion acceptance", merge_commit=True),
            [],
        )
        self.assertTrue(
            validate_message("merge(main): sync latest local companion acceptance")
        )
        self.assertTrue(validate_message("merge(main): updates", merge_commit=True))
        self.assertEqual(validate_message("merge: sync main", merge_commit=True), [])
        self.assertTrue(validate_message("merge: sync main"))

    def test_custom_unscoped_merge_subject_requires_multi_parent_metadata(self) -> None:
        valid = [{
            "sha": "c" * 40,
            "parents": [{"sha": "1"}, {"sha": "2"}],
            "commit": {"message": "merge: sync current mainline"},
        }]
        self.assertEqual(
            validate_pr("chore(git): validate merge metadata", valid), []
        )
        invalid = [{
            "sha": "d" * 40,
            "parents": [{"sha": "1"}],
            "commit": {"message": "merge: sync current mainline"},
        }]
        errors = validate_pr("chore(git): validate merge metadata", invalid)
        self.assertTrue(any("dddddddddddd" in error for error in errors))

    def test_invalid_non_head_commit_fails_pr_validation(self) -> None:
        commits = [
            {"sha": "a" * 40, "parents": [{"sha": "1"}],
             "commit": {"message": "feat(core): add valid feature"}},
            {"sha": "b" * 40, "parents": [{"sha": "1"}],
             "commit": {"message": "updates"}},
        ]
        errors = validate_pr("chore(git): validate commit messages", commits)
        self.assertTrue(any("bbbbbbbbbbbb" in error for error in errors))

    def test_invalid_pr_title_fails_pr_validation(self) -> None:
        commits = [{"sha": "a" * 40, "parents": [{"sha": "1"}],
                    "commit": {"message": "feat(core): add valid feature"}}]
        self.assertTrue(validate_pr("updates", commits))

    @patch("scripts.check_commit_message.get_json")
    def test_commit_api_pagination_reads_until_short_terminal_page(self, get_json) -> None:
        first = [{"sha": str(i), "commit": {}} for i in range(100)]
        second = [{"sha": "terminal", "commit": {}}]
        get_json.side_effect = [first, second]
        result = fetch_pr_commits("owner/repo", 7, "token")
        self.assertEqual(len(result), 101)
        self.assertEqual(get_json.call_count, 2)
        self.assertIn("page=2", get_json.call_args_list[1].args[0])

    @patch("scripts.check_commit_message.get_json")
    def test_commit_api_fails_closed_on_empty_or_malformed_pages(self, get_json) -> None:
        get_json.return_value = []
        with self.assertRaises(RuntimeError):
            fetch_pr_commits("owner/repo", 7, "token")
        get_json.return_value = {"message": "rate limited"}
        with self.assertRaises(RuntimeError):
            fetch_pr_commits("owner/repo", 7, "token")

    def test_release_preflight_uses_trusted_default_branch_validator(self) -> None:
        workflow = (Path(__file__).resolve().parents[2] /
                    ".github" / "workflows" / "release-preflight.yml").read_text(
                        encoding="utf-8"
                    )
        self.assertIn("  commit-message:", workflow)
        self.assertIn("ref: ${{ github.event.repository.default_branch }}", workflow)
        self.assertNotIn("ref: ${{ github.event.pull_request.head.sha }}", workflow)
        self.assertIn("run: python3 scripts/check_commit_message.py --check-pr", workflow)

    def test_required_aggregate_gate_fails_closed_on_failed_or_skipped_dependency(self) -> None:
        workflow = (Path(__file__).resolve().parents[2] /
                    ".github" / "workflows" / "release-preflight.yml").read_text(
                        encoding="utf-8"
                    )
        self.assertIn(
            """  repository-policy:
    needs: [classify, commit-message, commit-identity]
    if: always()""",
            workflow,
        )
        self.assertIn(
            """  commit-identity:
    if: github.event_name == 'pull_request'""",
            workflow,
        )
        self.assertIn("ref: ${{ github.event.repository.default_branch }}", workflow)
        self.assertIn("run: python3 scripts/check_commit_identity.py", workflow)
        self.assertIn(
            "if: github.event_name == 'pull_request' && needs.commit-message.result != 'success'",
            workflow,
        )
        self.assertIn("Commit message validation failed or was skipped", workflow)
        self.assertIn(
            "if: github.event_name == 'pull_request' && needs.commit-identity.result != 'success'",
            workflow,
        )
        self.assertIn("Commit identity validation failed or was skipped", workflow)
        self.assertIn("          exit 1", workflow)


if __name__ == "__main__":
    unittest.main()
