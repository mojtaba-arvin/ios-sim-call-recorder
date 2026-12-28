from __future__ import annotations

import sys
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPTS))
from agent_branch_name_hook import inspect_event, validate_requested_branch  # noqa: E402

REPOSITORY_ROOT = Path(__file__).resolve().parents[2]


class BranchNameHookTests(unittest.TestCase):
    def test_git_branch_move_validates_destination_name(self) -> None:
        creation, name, error = inspect_event({
            "tool_name": "bash",
            "tool_input": {
                "command": "git branch -m old-name fix/issue-123-add-audio-policy",
            },
        })
        self.assertTrue(creation)
        self.assertEqual(name, "fix/issue-123-add-audio-policy")
        self.assertIsNone(error)

    def test_rename_tool_reads_new_branch_name(self) -> None:
        creation, name, error = inspect_event({
            "tool_name": "mcp__GitHub__rename_branch",
            "tool_input": {
                "old_branch": "old-name",
                "new_branch_name": "fix/issue-123-add-audio-policy",
            },
        })
        self.assertTrue(creation)
        self.assertEqual(name, "fix/issue-123-add-audio-policy")
        self.assertIsNone(error)

    def test_invalid_consumer_rename_is_rejected_by_consumer_policy(self) -> None:
        accepted, reason = validate_requested_branch("fix/issue-123", REPOSITORY_ROOT)
        self.assertFalse(accepted)
        self.assertIn("consumer validator scripts/validate_branch_name.py", reason)
        self.assertIn("target repository's branch-naming policy", reason)
        self.assertNotIn("<type>/issue-N", reason)


if __name__ == "__main__":
    unittest.main()
