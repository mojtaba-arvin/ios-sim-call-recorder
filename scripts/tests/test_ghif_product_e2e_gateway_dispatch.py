from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github" / "workflows" / "ghif-product-e2e.yml"


class GhifProductE2EGatewayDispatchTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.workflow = WORKFLOW.read_text(encoding="utf-8")

    def test_gateway_request_id_is_an_optional_workflow_dispatch_input(self):
        self.assertRegex(
            self.workflow,
            r"(?m)^  workflow_dispatch:\n    inputs:\n      gateway_request_id:\n"
            r"        description:.*\n        required: false\n        type: string$",
        )

    def test_run_name_prefers_gateway_request_id_and_keeps_pr_ref_fallback(self):
        self.assertIn(
            "run-name: GHif product E2E / ${{ inputs.gateway_request_id || "
            "github.event.pull_request.number || github.ref_name }} / ${{ github.sha }}",
            self.workflow,
        )

    def test_existing_pull_request_paths_remain_enabled(self):
        match = re.search(
            r"(?ms)^  pull_request:\n(?:    types:.*\n)?    branches:\s*\[main\]\n    paths:\n"
            r"(?P<paths>(?:      - .*\n)+)",
            self.workflow,
        )
        self.assertIsNotNone(match)
        paths = match.group("paths")
        for required_path in (
            '".github/workflows/ghif-product-e2e.yml"',
            '"Apps/CallRecorderApp/Sources/GhifAccountSettingsView.swift"',
            '"Apps/CallRecorderApp/UITests/**"',
            '"Apps/CallRecorderApp/Resources/LiveE2E/**"',
            '"Packages/GhifMobileClient/Sources/**"',
            '"project.yml"',
            '"scripts/ios/**"',
        ):
            self.assertIn(required_path, paths)

    def test_read_only_permissions_and_cancellation_concurrency_are_preserved(self):
        live_job = re.search(
            r"(?ms)^  live-ios-product-e2e:\n(?P<body>.*?)(?=^  [A-Za-z0-9_-]+:\n|\Z)",
            self.workflow,
        )
        self.assertIsNotNone(live_job)
        permissions = re.search(
            r"(?ms)^    permissions:\n(?P<body>(?:      [^\n]*\n)+)",
            live_job.group("body"),
        )
        self.assertIsNotNone(permissions)
        self.assertIn("contents: read", permissions.group("body"))
        self.assertNotRegex(permissions.group("body"), r"\bwrite\b")

        concurrency = re.search(
            r"(?ms)^concurrency:\n(?P<body>(?:  [^\n]*\n)+)",
            self.workflow,
        )
        self.assertIsNotNone(concurrency)
        self.assertIn("cancel-in-progress: true", concurrency.group("body"))

    def test_product_e2e_job_retains_a_bounded_timeout(self):
        timeouts = re.findall(r"(?m)^\s+timeout-minutes:\s*(\d+)\s*$", self.workflow)
        self.assertTrue(timeouts)
        self.assertGreaterEqual(int(timeouts[0]), 30)


if __name__ == "__main__":
    unittest.main()
