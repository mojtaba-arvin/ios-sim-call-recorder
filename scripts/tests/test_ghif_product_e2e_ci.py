from __future__ import annotations

import json
import os
import runpy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

from scripts.ios import capture_ghif_product_e2e_diagnostics as diagnostics
from scripts.ios import prepare_ghif_product_backend as prepare
from scripts.ios import run_ghif_product_backend as backend
from scripts.ios import start_ghif_product_backend as starter


ROOT = Path(__file__).resolve().parents[2]


class GhifProductE2ECIGuardrailTests(unittest.TestCase):
    def test_workflow_limits_pr_events_and_uses_stable_pr_concurrency(self) -> None:
        workflow = (ROOT / ".github/workflows/ghif-product-e2e.yml").read_text(encoding="utf-8")
        self.assertIn("types: [opened, synchronize, reopened, ready_for_review]", workflow)
        self.assertIn(
            "group: ghif-local-product-ios-e2e-${{ github.event.pull_request.number || github.ref }}",
            workflow,
        )
        self.assertIn("cancel-in-progress: true", workflow)
        self.assertIn("timeout-minutes: 30", workflow)
        self.assertIn("timeout-minutes: 8", workflow)
        self.assertIn('GHIF_PRODUCT_BUILD_TIMEOUT_SECONDS: "1680"', workflow)
        self.assertIn('GHIF_PRODUCT_START_TIMEOUT_SECONDS: "420"', workflow)
        self.assertIn("crazy-max/ghaction-github-runtime@", workflow)
        self.assertIn("docker/setup-buildx-action@", workflow)
        self.assertIn('COMPOSE_BAKE: "true"', workflow)
        self.assertIn('COMPOSE_PARALLEL_LIMIT: "2"', workflow)
        prepare = (ROOT / "scripts/ios/prepare_ghif_product_backend.py").read_text(encoding="utf-8")
        self.assertIn('product_dev.compose("build", "--parallel")', prepare)
        self.assertNotIn('product_dev.compose("build", "--parallel", "2")', prepare)
        self.assertIn("run_ghif_product_backend.py prepare", workflow)
        self.assertIn("run_ghif_product_backend.py start", workflow)
        self.assertIn("capture_ghif_product_e2e_diagnostics.py", workflow)

    def test_pinned_ghif_dockerfile_uses_bounded_parallel_go_compilation(self) -> None:
        dockerfile_source = (
            "RUN mkdir -p /out/tmp /out/independent && chown 65532:65532 /out/tmp && \\\n"
            "    GOGC=off GOMAXPROCS=1 GOARCH=${TARGETARCH} go build -trimpath -o /out/ghif ./cmd/ghif && \\\n"
            "    GOARCH=${TARGETARCH} go build -trimpath -o /out/ghif-worker ./cmd/ghif-worker && \\\n"
            "    GOARCH=${TARGETARCH} go build -trimpath -o /out/ghif-healthcheck ./cmd/ghif-healthcheck && \\\n"
            "    GOARCH=${TARGETARCH} go build -trimpath -o /out/ghif-tombstones ./cmd/ghif-tombstones\\n"
        )
        with tempfile.TemporaryDirectory() as temporary:
            dockerfile = Path(temporary) / "Dockerfile"
            dockerfile.write_text(dockerfile_source, encoding="utf-8")
            prepare.patch_ghif_dockerfile(dockerfile)
            patched = dockerfile.read_text(encoding="utf-8")
        self.assertIn("export GOGC=100 GOMAXPROCS=2", patched)
        self.assertNotIn("GOGC=off", patched)
        self.assertEqual(patched.count("go build -p 2"), 4)
        self.assertIn("./cmd/ghif-tombstones", patched)

    def test_startup_runner_terminates_process_group_at_inner_deadline(self) -> None:
        process = Mock()
        process.pid = 1234
        process.wait.side_effect = [
            subprocess.TimeoutExpired(["python3", "prepare_ghif_product_backend.py"], 60),
            0,
        ]
        with patch.dict(os.environ, {"GHIF_PRODUCT_BUILD_TIMEOUT_SECONDS": "60"}):
            with patch.object(sys, "argv", ["run_ghif_product_backend.py", "prepare"]):
                with patch.object(backend.subprocess, "Popen", return_value=process) as popen:
                    with patch.object(backend.os, "killpg") as killpg:
                        self.assertEqual(backend.main(), 124)
        popen.assert_called_once()
        self.assertTrue(popen.call_args.kwargs["start_new_session"])
        killpg.assert_called_once_with(1234, backend.signal.SIGTERM)

    def test_startup_runner_returns_real_exit_status(self) -> None:
        process = Mock()
        process.wait.return_value = 7
        with patch.dict(os.environ, {"GHIF_PRODUCT_START_TIMEOUT_SECONDS": "60"}):
            with patch.object(sys, "argv", ["run_ghif_product_backend.py", "start"]):
                with patch.object(backend.subprocess, "Popen", return_value=process):
                    self.assertEqual(backend.main(), 7)

    def test_startup_waits_for_each_critical_service_healthcheck(self) -> None:
        product_dev = Mock()
        product_dev.compose.return_value.stdout = "container-id"
        result = subprocess.CompletedProcess(["docker", "inspect"], 0, stdout="running healthy", stderr="")
        with patch.object(starter.subprocess, "run", return_value=result) as inspect_mock:
            starter.wait_for_compose_health(product_dev, timeout_seconds=30)
        self.assertEqual(product_dev.compose.call_count, len(starter._REQUIRED_HEALTHY_SERVICES))
        self.assertEqual(inspect_mock.call_count, len(starter._REQUIRED_HEALTHY_SERVICES))

    def test_pinned_compose_overlay_gets_idempotent_per_service_gha_caches(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            ghif = root / "ghif"
            ghif.mkdir()
            (ghif / "compose.yaml").write_text(
                '    command: ["until wget -q -O /dev/null http://minio:9000/minio/health/live; do sleep 2; done"]\n',
                encoding="utf-8",
            )
            e2e = ghif / "compose.product.e2e.yaml"
            e2e.write_text(
                "services:\n"
                "  voxpipe-api:\n"
                "  voxpipe-workflow-worker:\n"
                "    environment:\n"
                "      VOXPIPE_WORKFLOW_LEASE_SECONDS: \"60\"\n"
                "  ghif-worker:\n"
                "    environment:\n"
                "      GHIF_PRODUCT_E2E: \"1\"\n",
                encoding="utf-8",
            )
            old = Path.cwd()
            os.chdir(root)
            try:
                runpy.run_path(str(ROOT / "scripts/ios/patch_ghif_minio_readiness.py"))
                first = e2e.read_text(encoding="utf-8")
                runpy.run_path(str(ROOT / "scripts/ios/patch_ghif_minio_readiness.py"))
                second = e2e.read_text(encoding="utf-8")
            finally:
                os.chdir(old)

            self.assertEqual(first, second)
            patched_compose = (ghif / "compose.yaml").read_text(encoding="utf-8")
            self.assertIn("180 seconds", patched_compose)
            dollar_escape = chr(36) * 2
            self.assertIn(dollar_escape + "attempt", patched_compose)
            self.assertIn(dollar_escape + "((" + dollar_escape + "attempt + 1))", patched_compose)
            for service in (
                "ghif-api", "ghif-worker", "voxpipe-postgres", "voxpipe-bootstrap",
                "voxpipe-api", "voxpipe-worker", "voxpipe-model-init", "voxpipe-workflow-worker",
            ):
                self.assertIn(f"  {service}:\n    build:\n", second)
            self.assertEqual(second.count("type=gha,scope="), 16)
            self.assertIn("timeout=3m", second)
            self.assertIn("timeout=5m,ignore-error=true", second)

    def test_failure_diagnostics_capture_and_sanitize_database_logs(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            compose_dir = root / "ghif"
            compose_dir.mkdir()
            fixture = root / "fixture.json"
            fixture.write_text(
                json.dumps({"phone": "+12025550127", "otp": "381624", "challenge_id": "challenge-secret"}),
                encoding="utf-8",
            )
            output = root / "diagnostics.log"
            outputs = [
                "ghif-postgres healthy\\nvoxpipe-postgres restarting\\n",
                "ghif-postgres FATAL password=private-db-pass otp=381624\\n",
                "/ghif-postgres status=running exit=0 oom=false restarts=1\\n",
                "server=28.0 cpus=4 memory=8589934592\\n",
                "Images space usage: 2GB\\n",
                "Filesystem Size Used Avail\\n",
            ]

            def fake_run(command, **kwargs):
                value = outputs.pop(0)
                return subprocess.CompletedProcess(command, 0, stdout=value, stderr="")

            with patch.object(sys, "argv", [
                "capture_ghif_product_e2e_diagnostics.py",
                "--compose-directory", str(compose_dir),
                "--output", str(output),
                "--fixture", str(fixture),
            ]):
                with patch.object(diagnostics.subprocess, "run", side_effect=fake_run) as run:
                    self.assertEqual(diagnostics.main(), 0)

            content = output.read_text(encoding="utf-8")
            self.assertIn("both PostgreSQL services", content)
            self.assertIn("Container lifecycle / restart / OOM state", content)
            self.assertIn("Docker disk usage", content)
            self.assertNotIn("381624", content)
            self.assertNotIn("+12025550127", content)
            self.assertNotIn("private-db-pass", content)
            self.assertEqual(run.call_count, 6)
            self.assertEqual(output.stat().st_mode & 0o777, 0o600)


if __name__ == "__main__":
    unittest.main()
