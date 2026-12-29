from __future__ import annotations

import copy
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from validate_agent_tasks import validate_state_transition, validate_task_graph


def make_task(task_id: str, dependencies: list[str] | None = None) -> dict:
    return {
        "id": task_id,
        "title": "Atomic example",
        "outcome": "A measurable result",
        "status": "queued",
        "dependencies": dependencies or [],
        "owner": None,
        "role": "implementer",
        "scope": {
            "in_scope": ["src/example.swift"],
            "out_of_scope": ["backend"],
            "owned_paths": ["src/example.swift"],
        },
        "acceptance_criteria": ["Failure behavior is covered by a regression test"],
        "risk": "medium",
        "required_evidence_tier": "unit",
        "validation": {"commands": ["swift test"], "scenarios": ["failure"]},
        "rollback": "Revert the task-scoped commit",
        "evidence": {
            "exact_head_sha": None,
            "tests_status": "not-run",
            "review_mode": None,
            "reviewer": None,
            "owner_authorization": None,
            "documentation_updated": False,
        },
    }


class AgentTaskValidatorTests(unittest.TestCase):
    def test_state_machine_accepts_documented_transitions(self) -> None:
        for current, target in (
            ("queued", "running"),
            ("queued", "blocked"),
            ("running", "review"),
            ("running", "failed"),
            ("blocked", "queued"),
            ("review", "done"),
            ("review", "running"),
        ):
            with self.subTest(current=current, target=target):
                self.assertTrue(validate_state_transition(current, target))

    def test_state_machine_rejects_reopening_done_tasks(self) -> None:
        with self.assertRaisesRegex(ValueError, "not allowed"):
            validate_state_transition("done", "running")

    def test_resetting_running_or_failed_tasks_requires_reason(self) -> None:
        for current in ("running", "failed"):
            with self.subTest(current=current):
                with self.assertRaisesRegex(ValueError, "reset_reason"):
                    validate_state_transition(current, "queued")
                with self.assertRaisesRegex(ValueError, "reset_reason"):
                    validate_state_transition(current, "queued", reset_reason=[])
                self.assertTrue(validate_state_transition(
                    current, "queued", reset_reason="Reassign after worker timeout"
                ))

    def test_accepts_acyclic_task_graph(self) -> None:
        first = make_task("IOS-1")
        second = make_task("IOS-2", ["IOS-1"])
        self.assertEqual(validate_task_graph([first, second]), [])

    def test_rejects_unknown_dependency(self) -> None:
        task = make_task("IOS-1", ["MISSING"])
        errors = validate_task_graph([task])
        self.assertTrue(any("unknown dependency" in error for error in errors))

    def test_rejects_dependency_cycle(self) -> None:
        first = make_task("IOS-1", ["IOS-2"])
        second = make_task("IOS-2", ["IOS-1"])
        errors = validate_task_graph([first, second])
        self.assertTrue(any("dependency cycle" in error for error in errors))

    def test_rejects_duplicate_task_ids(self) -> None:
        errors = validate_task_graph([make_task("IOS-1"), make_task("IOS-1")])
        self.assertTrue(any("duplicate task id" in error for error in errors))

    def test_done_requires_exact_sha_successful_tests_review_and_docs(self) -> None:
        task = make_task("IOS-1")
        task["status"] = "done"
        errors = validate_task_graph([task])
        self.assertTrue(any("exact_head_sha" in error for error in errors))
        self.assertTrue(any("successful exact-head tests" in error for error in errors))
        self.assertTrue(any("review_mode" in error for error in errors))
        self.assertTrue(any("Actions run URL" in error for error in errors))
        self.assertTrue(any("documentation status" in error for error in errors))

        task["evidence"] = {
            "exact_head_sha": "a" * 40,
            "ci_run_sha": "a" * 40,
            "tests_status": "success",
            "ci_run_url": "https://github.com/example/repo/actions/runs/123",
            "review_mode": "owner_authorized_automated",
            "owner_authorization": "Repository owner explicitly authorized automated review; this is not represented as independent human approval.",
            "documentation_updated": True,
        }
        self.assertEqual(validate_task_graph([task]), [])


    def test_done_supports_independent_human_review_without_claiming_owner_waiver(self) -> None:
        task = make_task("IOS-1")
        task["status"] = "done"
        task["evidence"] = {
            "exact_head_sha": "a" * 40,
            "ci_run_sha": "a" * 40,
            "tests_status": "success",
            "ci_run_url": "https://github.com/example/repo/actions/runs/123",
            "review_mode": "independent_human",
            "reviewer": "second-maintainer",
            "reviewed_head_sha": "a" * 40,
            "security_review_record": "https://github.com/example/repo/pull/123#pullrequestreview-456",
            "findings_disposition": "none",
            "documentation_updated": True,
        }
        self.assertEqual(validate_task_graph([task]), [])

    def test_owner_authorized_automated_review_requires_explicit_authorization(self) -> None:
        task = make_task("IOS-1")
        task["status"] = "done"
        task["evidence"] = {
            "exact_head_sha": "a" * 40,
            "ci_run_sha": "a" * 40,
            "tests_status": "success",
            "ci_run_url": "https://github.com/example/repo/actions/runs/123",
            "review_mode": "owner_authorized_automated",
            "owner_authorization": " ",
            "documentation_updated": True,
        }
        errors = validate_task_graph([task])
        self.assertTrue(any("explicit owner authorization" in error for error in errors))

    def test_done_task_rejects_ci_run_from_a_different_sha(self) -> None:
        task = make_task("IOS-1")
        task["status"] = "done"
        task["evidence"] = {
            "exact_head_sha": "a" * 40,
            "ci_run_sha": "b" * 40,
            "tests_status": "success",
            "ci_run_url": "https://github.com/example/repo/actions/runs/123",
            "review_mode": "owner_authorized_automated",
            "owner_authorization": "Repository owner explicitly authorized automated review; this is not represented as independent human approval.",
            "documentation_updated": True,
        }
        errors = validate_task_graph([task])
        self.assertTrue(any("CI run SHA must match exact_head_sha" in error for error in errors))

    def test_done_task_requires_all_dependencies_to_be_done(self) -> None:
        prerequisite = make_task("IOS-1")
        dependent = make_task("IOS-2", ["IOS-1"])
        dependent["status"] = "done"
        dependent["evidence"] = {
            "exact_head_sha": "a" * 40,
            "ci_run_sha": "a" * 40,
            "tests_status": "success",
            "ci_run_url": "https://github.com/example/repo/actions/runs/123",
            "review_mode": "owner_authorized_automated",
            "owner_authorization": "Repository owner explicitly authorized automated review; this is not represented as independent human approval.",
            "documentation_updated": True,
        }
        errors = validate_task_graph([prerequisite, dependent])
        self.assertTrue(any("dependency 'IOS-1' is not done" in error for error in errors))

        prerequisite["status"] = "done"
        prerequisite["evidence"] = copy.deepcopy(dependent["evidence"])
        self.assertEqual(validate_task_graph([prerequisite, dependent]), [])

    def test_blocked_task_requires_a_blocker(self) -> None:
        task = make_task("IOS-1")
        task["status"] = "blocked"
        errors = validate_task_graph([task])
        self.assertTrue(any("require a blocker" in error for error in errors))

    def test_malformed_classification_types_return_errors_not_exceptions(self) -> None:
        task = make_task("IOS-1")
        task["status"] = ["done"]
        task["risk"] = []
        task["required_evidence_tier"] = {}
        errors = validate_task_graph([task])
        self.assertTrue(any("invalid status" in error for error in errors))
        self.assertTrue(any("invalid risk" in error for error in errors))
        self.assertTrue(any("invalid evidence tier" in error for error in errors))

    def test_rejects_missing_observable_acceptance_criteria(self) -> None:
        task = make_task("IOS-1")
        task["acceptance_criteria"] = []
        errors = validate_task_graph([task])
        self.assertTrue(any("acceptance_criteria" in error for error in errors))

    def test_low_and_medium_risk_accept_owner_authorized_automated_review(self) -> None:
        for risk in ("low", "medium"):
            with self.subTest(risk=risk):
                task = make_task("IOS-1")
                task["status"] = "done"
                task["risk"] = risk
                task["evidence"] = {
                    "exact_head_sha": "a" * 40,
                    "ci_run_sha": "a" * 40,
                    "tests_status": "success",
                    "ci_run_url": "https://github.com/example/repo/actions/runs/123",
                    "review_mode": "owner_authorized_automated",
                    "owner_authorization": "Task scope authorizes automated self-review; not an independent human review.",
                    "documentation_updated": True,
                }
                self.assertEqual(validate_task_graph([task]), [])

    def test_high_and_critical_risk_accept_exact_head_role_separated_security_review(self) -> None:
        for risk in ("high", "critical"):
            with self.subTest(risk=risk):
                task = make_task("IOS-1")
                task["status"] = "done"
                task["risk"] = risk
                task["evidence"] = {
                    "exact_head_sha": "a" * 40,
                    "ci_run_sha": "a" * 40,
                    "tests_status": "success",
                    "ci_run_url": "https://github.com/example/repo/actions/runs/123",
                    "review_mode": "owner_authorized_automated",
                    "owner_authorization": "Automated self-review alone is not sufficient for high-risk work.",
                    "documentation_updated": True,
                }
                errors = validate_task_graph([task])
                self.assertTrue(any("high/critical-risk tasks require an independent_human or role_separated_automated_security review" in error for error in errors))

                task["evidence"].update({
                    "review_mode": "role_separated_automated_security",
                    "reviewer_role": "security-reviewer",
                    "reviewed_head_sha": "a" * 40,
                    "security_review_record": "https://github.com/example/repo/pull/123#issuecomment-456",
                    "findings_disposition": "all_blocking_resolved",
                })
                self.assertEqual(validate_task_graph([task]), [])

    def test_independent_human_security_review_requires_exact_head_record(self) -> None:
        task = make_task("IOS-1")
        task["status"] = "done"
        task["risk"] = "critical"
        task["evidence"] = {
            "exact_head_sha": "a" * 40,
            "ci_run_sha": "a" * 40,
            "tests_status": "success",
            "ci_run_url": "https://github.com/example/repo/actions/runs/123",
            "review_mode": "independent_human",
            "reviewer": "reviewer@example.com",
            "reviewed_head_sha": "a" * 40,
            "security_review_record": "https://github.com/example/repo/pull/123#pullrequestreview-456",
            "findings_disposition": "none",
            "documentation_updated": True,
        }
        self.assertEqual(validate_task_graph([task]), [])

        task["evidence"].pop("reviewed_head_sha")
        errors = validate_task_graph([task])
        self.assertTrue(any("security review SHA must match exact_head_sha" in error for error in errors))

        task["evidence"]["reviewed_head_sha"] = "a" * 40
        task["evidence"].pop("security_review_record")
        errors = validate_task_graph([task])
        self.assertTrue(any("security review requires a GitHub evidence record URL" in error for error in errors))

    def test_role_separated_security_review_rejects_mismatched_sha_or_missing_record(self) -> None:
        task = make_task("IOS-1")
        task["status"] = "done"
        task["risk"] = "critical"
        task["evidence"] = {
            "exact_head_sha": "a" * 40,
            "ci_run_sha": "a" * 40,
            "tests_status": "success",
            "ci_run_url": "https://github.com/example/repo/actions/runs/123",
            "review_mode": "role_separated_automated_security",
            "reviewer_role": "security-reviewer",
            "reviewed_head_sha": "b" * 40,
            "security_review_record": "",
            "findings_disposition": "pending",
            "documentation_updated": True,
        }
        errors = validate_task_graph([task])
        self.assertTrue(any("security review SHA must match exact_head_sha" in error for error in errors))
        self.assertTrue(any("requires a GitHub evidence record URL" in error for error in errors))
        self.assertTrue(any("findings must be none or all_blocking_resolved" in error for error in errors))


if __name__ == "__main__":
    unittest.main()
