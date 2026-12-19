from __future__ import annotations

import os
import runpy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

from scripts.ios import prepare_ghif_product_backend as prepare
from scripts.ios import run_ghif_product_backend as backend
from scripts.ios import start_ghif_product_backend as starter


ROOT = Path(__file__).resolve().parents[2]


class GhifProductE2ECIGuardrailTests(unittest.TestCase):
    def test_workflow_limits_pr_events_and_serializes_same_pr_runs(self) -> None:
        workflow = (ROOT / ".github/workflows/ghif-product-e2e.yml").read_text(encoding="utf-8")
        self.assertIn("types: [opened, synchronize, reopened, ready_for_review]", workflow)
        self.assertIn(
            "group: ghif-local-product-ios-e2e-${{ github.event.pull_request.number || github.ref }}\n  cancel-in-progress: true",
            workflow,
        )
        self.assertIn("cancel-in-progress: true", workflow)
        self.assertIn("timeout-minutes: 65", workflow)
        self.assertIn("timeout-minutes: 8", workflow)
        self.assertIn('GHIF_PRODUCT_BUILD_TIMEOUT_SECONDS: "3600"', workflow)
        self.assertIn("GHIF_SOURCE_SHA: b4edef1926510140d1d6d5641a4515c8093386f0", workflow)
        self.assertIn("GHIF_MAIN_SHA: fe500ab164b3009c1d7e498e0084e0048ec56125", workflow)
        self.assertIn("ghcr.io/mojtaba-arvin/ghif-api@sha256:574a663eb01fcb33a4c166ca599a4f9df899c07391af0dce14470236eb8946d5", workflow)
        self.assertIn("ghcr.io/mojtaba-arvin/ghif-worker@sha256:fb2227408f8aff5789a05e504752391731dcbbbe91f3b1fdc937087be5e1bec2", workflow)
        self.assertIn('docker pull "$GHIF_API_IMAGE"', workflow)
        self.assertIn('docker pull "$GHIF_WORKER_IMAGE"', workflow)
        self.assertIn('test "$image_revision" = "$GHIF_SOURCE_SHA"', workflow)
        self.assertIn("ref: ${{ env.GHIF_SOURCE_SHA }}", workflow)
        self.assertIn("ref: ecbd57b7facc2a7249e8ab613c44d72021897cb6", workflow)
        self.assertIn('GHIF_PRODUCT_START_TIMEOUT_SECONDS: "420"', workflow)
        self.assertIn("crazy-max/ghaction-github-runtime@", workflow)
        self.assertIn("docker/setup-buildx-action@", workflow)
        self.assertIn('COMPOSE_BAKE: "true"', workflow)
        self.assertIn('COMPOSE_PARALLEL_LIMIT: "2"', workflow)
        prepare = (ROOT / "scripts/ios/prepare_ghif_product_backend.py").read_text(encoding="utf-8")
        self.assertIn('product_dev.compose("build", *services)', prepare)
        self.assertIn('product_dev.compose("build", "--parallel")', prepare)
        self.assertIn("product_dev.pinned_ghif_images_enabled()", prepare)
        self.assertIn("product_dev.VOXPIPE_BUILD_SERVICES", prepare)
        self.assertNotIn('product_dev.compose("build", "--parallel", "2")', prepare)
        self.assertIn("run_ghif_product_backend.py prepare", workflow)
        self.assertIn("run_ghif_product_backend.py start", workflow)
        self.assertIn("capture_ghif_product_e2e_diagnostics.py", workflow)

    def test_published_ghif_images_build_only_the_exact_voxpipe_services(self) -> None:
        product_dev = Mock()
        product_dev.pinned_ghif_images_enabled.return_value = True
        product_dev.VOXPIPE_BUILD_SERVICES = (
            "voxpipe-postgres",
            "voxpipe-bootstrap",
            "voxpipe-api",
            "voxpipe-worker",
            "voxpipe-model-init",
            "voxpipe-workflow-worker",
        )
        prepare.build_services(product_dev)
        product_dev.compose.assert_called_once_with("build", *product_dev.VOXPIPE_BUILD_SERVICES)

    def test_source_mode_keeps_the_full_product_build(self) -> None:
        product_dev = Mock()
        product_dev.pinned_ghif_images_enabled.return_value = False
        prepare.build_services(product_dev)
        product_dev.compose.assert_called_once_with("build", "--parallel")

    def test_pinned_ghif_dockerfile_keeps_upstream_compiler_settings_unchanged(self) -> None:
        dockerfile_source = (
            "RUN mkdir -p /out/tmp /out/independent && chown 65532:65532 /out/tmp && \\\n"
            "    GOGC=off GOMAXPROCS=1 GOARCH=${TARGETARCH} go build -trimpath -o /out/ghif ./cmd/ghif && \\\n"
            "    GOARCH=${TARGETARCH} go build -trimpath -o /out/ghif-worker ./cmd/ghif-worker && \\\n"
            "    GOARCH=${TARGETARCH} go build -trimpath -o /out/ghif-healthcheck ./cmd/ghif-healthcheck && \\\n"
            "    GOARCH=${TARGETARCH} go build -trimpath -o /out/ghif-tombstones ./cmd/ghif-tombstones\n"
        )
        with tempfile.TemporaryDirectory() as temporary:
            dockerfile = Path(temporary) / "Dockerfile"
            dockerfile.write_text(dockerfile_source, encoding="utf-8")
            prepare.verify_ghif_dockerfile(dockerfile)
            verified = dockerfile.read_text(encoding="utf-8")
            self.assertEqual(verified, dockerfile_source)
            self.assertIn("GOGC=off GOMAXPROCS=1", verified)
            self.assertNotIn("GOMAXPROCS=2", verified)
            self.assertNotIn("go build -p 2", verified)
            dockerfile.write_text(dockerfile_source.replace("GOGC=off GOMAXPROCS=1", "GOGC=100 GOMAXPROCS=2"), encoding="utf-8")
            with self.assertRaises(SystemExit):
                prepare.verify_ghif_dockerfile(dockerfile)

    def test_build_runner_accepts_the_extended_bounded_deadline(self) -> None:
        process = Mock()
        process.wait.return_value = 0
        with patch.dict(os.environ, {"GHIF_PRODUCT_BUILD_TIMEOUT_SECONDS": "3600"}):
            with patch.object(sys, "argv", ["run_ghif_product_backend.py", "prepare"]):
                with patch.object(backend.subprocess, "Popen", return_value=process):
                    self.assertEqual(backend.main(), 0)
        process.wait.assert_called_once_with(timeout=3600)

    def test_build_runner_rejects_deadlines_above_the_hard_bound(self) -> None:
        with patch.dict(os.environ, {"GHIF_PRODUCT_BUILD_TIMEOUT_SECONDS": "3601"}):
            with patch.object(sys, "argv", ["run_ghif_product_backend.py", "prepare"]):
                with self.assertRaises(SystemExit):
                    backend.main()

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


if __name__ == "__main__":
    unittest.main()
