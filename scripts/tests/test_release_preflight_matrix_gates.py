from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github" / "workflows" / "release-preflight.yml"


def job_block(source: str, job_id: str) -> str:
    match = re.search(
        rf"(?ms)^  {re.escape(job_id)}:\n(?P<body>.*?)(?=^  [A-Za-z0-9_-]+:\n|\Z)",
        source,
    )
    if match is None:
        raise AssertionError(f"missing workflow job: {job_id}")
    return match.group("body")


class StableMatrixCheckTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.workflow = WORKFLOW.read_text(encoding="utf-8")

    def assert_matrix_job_keeps_stable_check_name(self, job_id: str, expected_name: str, key: str) -> None:
        block = job_block(self.workflow, job_id)
        self.assertIn(f"name: {expected_name}", block)
        self.assertNotRegex(block, r"(?m)^    if:")
        self.assertIn(f"if: needs.classify.outputs.{key} != 'true'", block)
        self.assertIn(f"if: needs.classify.outputs.{key} == 'true'", block)
        if job_id == "xctest":
            self.assertIn("runs-on: ${{ needs.classify.outputs.ios_ci == 'true' && 'macos-15-intel' || 'ubuntu-latest' }}", block)

    def test_postgres_matrix_expands_required_contexts_even_when_skipped(self) -> None:
        self.assert_matrix_job_keeps_stable_check_name(
            "backend-postgres",
            "backend-postgres (PostgreSQL ${{ matrix.postgres }})",
            "backend_ci",
        )

    def test_xctest_matrix_expands_required_contexts_even_when_skipped(self) -> None:
        self.assert_matrix_job_keeps_stable_check_name(
            "xctest",
            "xctest (${{ matrix.device }})",
            "ios_ci",
        )
        block = job_block(self.workflow, "xctest")
        self.assertIn("timeout-minutes: 45", block)
        self.assertIn("fail-fast: false", block)
        self.assertIn('device: ["iPhone 16", "iPhone 16 Pro"]', block)

    def test_swift_core_job_has_bounded_timeout(self) -> None:
        block = job_block(self.workflow, "swift-core")
        self.assertIn("name: swift-core", block)
        self.assertIn("timeout-minutes: 30", block)

    def test_xcodegen_install_is_pinned_and_checksum_verified(self) -> None:
        block = job_block(self.workflow, "xctest")
        self.assertIn('archive="$RUNNER_TEMP/xcodegen-2.49.1.zip"', block)
        self.assertIn("https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip", block)
        self.assertIn("85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b", block)
        self.assertIn("shasum -a 256 -c -", block)
        self.assertNotIn("brew install xcodegen", block)

    def test_classifier_and_required_policy_contexts_run_on_metadata_edits(self) -> None:
        classify = job_block(self.workflow, "classify")
        identity = job_block(self.workflow, "commit-identity")
        policy = job_block(self.workflow, "repository-policy")
        self.assertNotRegex(classify, r"(?m)^    if:")
        self.assertIn("if: github.event_name == 'pull_request'", identity)
        self.assertNotIn("github.event.action != 'edited'", identity)
        self.assertIn("if: always()", policy)
        self.assertNotIn("github.event.action != 'edited'", policy)

    def test_xcode_cache_is_runner_versioned_and_discards_sdk_sensitive_modules(self) -> None:
        self.assertIn("macos-15-${{ env.ImageVersion }}-deriveddata-", self.workflow)
        restore = self.workflow.index("Restore Xcode DerivedData")
        discard = self.workflow.index("Discard SDK-sensitive compiler module caches")
        simulator = self.workflow.index("Resolve required simulator destination")
        run_tests = self.workflow.index("Run XCTest on simulator")
        self.assertLess(restore, discard)
        self.assertLess(discard, simulator)
        self.assertLess(simulator, run_tests)
        self.assertIn('rm -rf "$RUNNER_TEMP/DerivedData/ModuleCache.noindex"', self.workflow)
        self.assertIn('rm -rf "$RUNNER_TEMP/DerivedData/Build/Intermediates.noindex/PrecompiledHeaders"', self.workflow)
    def test_required_jobs_remain_fail_safe_on_workflow_changes(self) -> None:
        classifier = (ROOT / "scripts" / "classify_ci.py").read_text(encoding="utf-8")
        self.assertIn('path.startswith(".github/workflows/")', classifier)
        self.assertIn('path=="scripts/classify_ci.py"', classifier)


    def test_swift_core_uses_conditional_runner_and_keeps_stable_check_name(self) -> None:
        block = job_block(self.workflow, "swift-core")
        self.assertIn("name: swift-core", block)
        self.assertNotRegex(block, r"(?m)^    if:")
        self.assertIn("runs-on: ${{ needs.classify.outputs.swift_ci == 'true' && 'macos-15-intel' || 'ubuntu-latest' }}", block)
        self.assertIn("if: needs.classify.outputs.swift_ci != 'true'", block)
        self.assertIn("if: needs.classify.outputs.swift_ci == 'true'", block)


if __name__ == "__main__":
    unittest.main()
