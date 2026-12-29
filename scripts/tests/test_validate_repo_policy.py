from __future__ import annotations

import shutil
import subprocess
import sys
import tempfile
import unittest
import re
from pathlib import Path


REPOSITORY_ROOT = Path(__file__).resolve().parents[2]
VALID_ACTION_SHA = "a" * 40


class RepositoryPolicyValidatorTests(unittest.TestCase):
    def run_validator(self, workflow: str, filename: str = "test.yml") -> subprocess.CompletedProcess[str]:
        with tempfile.TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory)
            scripts_directory = root / "scripts"
            workflows_directory = root / ".github" / "workflows"
            scripts_directory.mkdir(parents=True)
            workflows_directory.mkdir(parents=True)

            shutil.copy2(
                REPOSITORY_ROOT / "scripts" / "validate_repo_policy.py",
                scripts_directory / "validate_repo_policy.py",
            )
            (workflows_directory / filename).write_text(workflow, encoding="utf-8")

            return subprocess.run(
                [sys.executable, str(scripts_directory / "validate_repo_policy.py")],
                check=False,
                capture_output=True,
                text=True,
            )

    def valid_workflow(self) -> str:
        return f"""name: policy-fixture

on:
  pull_request:

permissions:
  contents: read

concurrency:
  group: policy-fixture-${{{{ github.ref }}}}
  cancel-in-progress: true

jobs:
  checks:
    runs-on: ubuntu-latest
    timeout-minutes: 5
    steps:
      - name: Checkout
        uses: actions/checkout@{VALID_ACTION_SHA}
"""

    def test_accepts_explicit_read_only_permissions_and_pinned_actions(self) -> None:
        result = self.run_validator(self.valid_workflow())
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_rejects_top_level_write_permission(self) -> None:
        workflow = self.valid_workflow().replace(
            "  contents: read",
            "  contents: write",
        )
        result = self.run_validator(workflow)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("write permission (contents)", result.stderr)

    def test_rejects_job_level_write_permission(self) -> None:
        workflow = self.valid_workflow().replace(
            "    runs-on: ubuntu-latest",
            "    permissions:\n      actions: write\n    runs-on: ubuntu-latest",
        )
        result = self.run_validator(workflow)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("write permission (actions)", result.stderr)

    def test_accepts_narrow_oidc_and_non_cancellable_deploy_exception(self) -> None:
        workflow = self.valid_workflow().replace(
            "  contents: read",
            "  contents: read\n  id-token: write",
        ).replace("cancel-in-progress: true", "cancel-in-progress: false")
        result = self.run_validator(workflow, filename="deploy-staging.yml")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_accepts_scoped_trusted_image_attestation_permissions(self) -> None:
        workflow = self.valid_workflow().replace(
            "  checks:\n    runs-on: ubuntu-latest",
            "  attest-voxpipe-images:\n    permissions:\n      contents: read\n      actions: read\n      id-token: write\n      attestations: write\n    runs-on: ubuntu-latest",
        )
        result = self.run_validator(workflow, filename="ghif-product-e2e.yml")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_image_attestation_exception_does_not_apply_to_build_or_other_jobs(self) -> None:
        for job in ("build-voxpipe-images", "another-job"):
            with self.subTest(job=job):
                workflow = self.valid_workflow().replace(
                    "  checks:\\n    runs-on: ubuntu-latest",
                    f"  {job}:\\n    permissions:\\n      id-token: write\\n      attestations: write\\n    runs-on: ubuntu-latest",
                )
                result = self.run_validator(workflow, filename="ghif-product-e2e.yml")
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("write permission (id-token)", result.stderr)

    def test_image_attestation_exception_does_not_apply_to_other_workflows(self) -> None:
        workflow = self.valid_workflow().replace(
            "  checks:\\n    runs-on: ubuntu-latest",
            "  attest-voxpipe-images:\\n    permissions:\\n      id-token: write\\n      attestations: write\\n    runs-on: ubuntu-latest",
        )
        result = self.run_validator(workflow, filename="test.yml")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("write permission (id-token)", result.stderr)

    def test_ghif_pr_build_has_no_signing_permissions_and_attestation_is_main_only(self) -> None:
        workflow = (
            REPOSITORY_ROOT / ".github" / "workflows" / "ghif-product-e2e.yml"
        ).read_text(encoding="utf-8")
        build = re.search(
            r"(?ms)^  build-voxpipe-images:\\n(?P<body>.*?)(?=^  [A-Za-z0-9_-]+:\\n|\\Z)",
            workflow,
        )
        attest = re.search(
            r"(?ms)^  attest-voxpipe-images:\\n(?P<body>.*?)(?=^  [A-Za-z0-9_-]+:\\n|\\Z)",
            workflow,
        )
        live = re.search(
            r"(?ms)^  live-ios-product-e2e:\\n(?P<body>.*?)(?=^  [A-Za-z0-9_-]+:\\n|\\Z)",
            workflow,
        )
        self.assertIsNotNone(build)
        self.assertIsNotNone(attest)
        self.assertIsNotNone(live)
        self.assertNotIn("id-token: write", build.group("body"))
        self.assertNotIn("attestations: write", build.group("body"))
        self.assertIn("if: github.event_name != 'pull_request' && github.ref == 'refs/heads/main'", attest.group("body"))
        self.assertIn("id-token: write", attest.group("body"))
        self.assertIn("attestations: write", attest.group("body"))
        self.assertIn("needs.attest-voxpipe-images.result == 'skipped'", live.group("body"))
        self.assertIn("Signed provenance is intentionally unavailable to pull-request", workflow)

    def test_oidc_write_exception_does_not_apply_to_other_workflows(self) -> None:
        workflow = self.valid_workflow().replace(
            "  contents: read",
            "  contents: read\n  id-token: write",
        )
        result = self.run_validator(workflow)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("write permission (id-token)", result.stderr)

    def test_non_cancellable_exception_requires_explicit_false(self) -> None:
        workflow = self.valid_workflow().replace("cancel-in-progress: true", "cancel-in-progress: false")
        result = self.run_validator(workflow)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("cancel-in-progress must be true", result.stderr)

    def test_accepts_pending_actions_issue_write_exception(self) -> None:
        workflow = self.valid_workflow().replace(
            "concurrency:\n  group: policy-fixture-${{ github.ref }}\n  cancel-in-progress: true\n\n",
            "",
        ).replace(
            "    runs-on: ubuntu-latest",
            "    permissions:\n      issues: write\n"
            "    concurrency:\n      group: pending-actions-${{ github.repository }}\n"
            "      queue: single\n      cancel-in-progress: false\n"
            "    runs-on: ubuntu-latest",
        )
        result = self.run_validator(workflow, filename="pending-actions.yml")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_accepts_closed_pr_actions_write_exception(self) -> None:
        workflow = self.valid_workflow().replace(
            "  contents: read",
            "  contents: read\n  actions: write",
        ).replace("cancel-in-progress: true", "cancel-in-progress: false")
        result = self.run_validator(workflow, filename="bootstrap-cancel-closed-pr-runs.yml")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_rejects_unpinned_actions(self) -> None:
        workflow = self.valid_workflow().replace(
            f"actions/checkout@{VALID_ACTION_SHA}",
            "actions/checkout@v4",
        )
        result = self.run_validator(workflow)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("full 40-character SHA", result.stderr)

    def test_rejects_jobs_without_timeouts(self) -> None:
        workflow = self.valid_workflow().replace("    timeout-minutes: 5\n", "")
        result = self.run_validator(workflow)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("missing timeout-minutes", result.stderr)


    def test_pending_work_refreshes_use_only_the_job_level_serialization_queue(self) -> None:
        for filename in ("pending-actions.yml", "pending-actions-manual.yml"):
            workflow = (
                REPOSITORY_ROOT / ".github" / "workflows" / filename
            ).read_text(encoding="utf-8")
            workflow_header = workflow.split("\njobs:", 1)[0]
            self.assertNotIn("\nconcurrency:", workflow_header, filename)
            self.assertIn(
                "    concurrency:\n      group: pending-actions-${{ github.repository }}\n      queue: single\n      cancel-in-progress: false\n",
                workflow,
                filename,
            )

    def test_release_preflight_exposes_gateway_run_correlation(self) -> None:
        workflow = (
            REPOSITORY_ROOT / ".github" / "workflows" / "release-preflight.yml"
        ).read_text(encoding="utf-8")
        self.assertIn(
            "run-name: Release preflight / ${{ inputs.gateway_request_id || github.event.pull_request.number || github.ref_name }}",
            workflow,
        )
        self.assertIn("      gateway_request_id:", workflow)
        self.assertIn("        required: false", workflow)
        self.assertIn("        type: string", workflow)


if __name__ == "__main__":
    unittest.main()
